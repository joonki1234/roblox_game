--!strict
-- src/server/SigTurnService.luau
-- 시그 턴 로테이션 (서버 권위) — 3·4단계 시그 시스템의 기반.
--  - 대표석/멤버석 착석자에게 순서대로(대표석 -> 왼쪽 날개 -> 오른쪽 날개) DanceFloor 시그 턴을 준다.
--  - 턴 시작 조건: TurnInterval(90초) 경과. 그때 스튜디오 텐션이 100%면 텐션 폭발 턴(후원 배율 상승). 선물 시그는 대기열로 바로.
--  - 턴 중 "다른" 플레이어들의 채팅 호응을 집계하고, 턴이 끝나면 호응에 비례해 시청자 후원이 크게 터진다.
--  - 턴 동안 자리는 예약(SeatService.SetAway)되고, 끝나면 원래 자리로 돌아간다.
--  - 턴 동안 5면 LED 무대 테마(StageThemeService)를 시그 등급 테마로 바꾸고, 채팅 호응이 쌓이면 등급 테마가 한 단계씩
--    달아오른다(Config.SigTurn.HypeGradeSteps, 연출 전용). 턴이 끝나면 기본 네온 루프로 돌아간다.
-- (3단계) 퍼포머의 장착 시그(SigGachaService)가 기본 테마 등급·시그 이름·턴 길이·LED 화려함(ThemeBoost)을 정하고,
--   턴 동안 DanceExpService가 EXP·텐션·콤보를 쌓는다. 클라이언트는 SigTurn "Start"의 SigId로 시그 전용 댄스 모션을 재생한다.
--   (2026-12-16) AI 시그는 정확히 90초 주기라 Mythic TurnIntervalScale 쿨타임 단축은 쓰지 않는다.
-- 카메라·SigQueue 연출(4단계)은 이 턴 신호(Remotes.SigTurn) 위에 얹는다.
-- (방송 HUD 단계) 턴 시작 정보에 시그 개수·BPM·기여도 배율·시그 전용 LED 색을 실어 보내고(CameraDirector 비트 컷, HUD 시그 카드),
--   BroadcastService에 무대 주인공/공연·대기 안내/시그 카드를 알린다. 선물(ItemService)은 AddHype로 호응 점수에 더해진다.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local UserAssetService = require(script.Parent.UserAssetService)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local SeatService = require(script.Parent.SeatService)
local ChatHypeService = require(script.Parent.ChatHypeService)
local DonationService = require(script.Parent.DonationService)
local StudioScreenService = require(script.Parent.StudioScreenService)
local StageThemeService = require(script.Parent.StageThemeService)
local SigGachaService = require(script.Parent.SigGachaService)
local SigAudioService = require(script.Parent.SigAudioService)
local DanceExpService = require(script.Parent.DanceExpService)
local BroadcastService = require(script.Parent.BroadcastService)
local SigCatalog = require(ReplicatedStorage.Shared.SigCatalog)

local SigTurnService = {}

local notifyRemote: RemoteEvent
local sigTurnRemote: RemoteEvent
local floorPart: BasePart

local started = false
local currentPerformer: Player? = nil
local lastPerformer: Player? = nil
local nextTurnAt = 0
local addHype: ((number) -> ())? = nil -- 진행 중인 턴에 호응 점수를 더하는 함수 (선물용)

-- 시그 선물 대기열 (플레이어가 별풍선을 지불해 예약한 시그). 자동 로테이션보다 먼저, 받은 순서대로 춘다.
type GiftTurn = { Target: Player, Sig: SigCatalog.SigDef, Sender: string, Price: number, Message: string? }
local giftQueue: { GiftTurn } = {}

local function isAlive(player: Player): boolean
	if player.Parent == nil then
		return false
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health > 0
end

-- 착석자 중 지난 퍼포머 다음 순서를 고른다.
local priority: Player? = nil -- 황금 큐시트: 다음 시그 턴 우선권

local function pickNext(): Player?
	local first = priority
	if first and (first.Parent == nil or not SeatService.GetSeatNumber(first)) then
		priority = nil
		first = nil
	end
	if first and isAlive(first) and not SeatService.IsAway(first) then
		return first
	end
	local list = SeatService.GetSeatedInOrder()
	if #list == 0 then
		return nil
	end
	local startIndex = 1
	if lastPerformer then
		local idx = table.find(list, lastPerformer)
		if idx then
			startIndex = idx % #list + 1
		end
	end
	for offset = 0, #list - 1 do
		local candidate = list[(startIndex - 1 + offset) % #list + 1]
		-- 핸드 마이크로 진행 중(자리 예약)인 대표는 이번 순서를 건너뛴다
		if isAlive(candidate) and not SeatService.IsAway(candidate) then
			return candidate
		end
	end
	return nil
end

local function floorMarkCFrame(): CFrame
	local top = floorPart.Position + Vector3.new(0, floorPart.Size.Y / 2 + Config.SigTurn.FloorMarkHeight, 0)
	-- 관객(+Z)을 바라보게 세운다.
	return CFrame.lookAt(top, top + Vector3.new(0, 0, 1))
end

-- 호응 점수에 맞는 테마 등급 (baseGrade 아래로는 내려가지 않는다)
local function gradeForHype(baseGrade: string, hype: number): string
	local best = baseGrade
	for _, step in Config.SigTurn.HypeGradeSteps do
		if hype >= step.Hype and StageThemeService.GradeRank(step.Grade) > StageThemeService.GradeRank(best) then
			best = step.Grade
		end
	end
	return best
end

local function runTurn(performer: Player, burst: boolean, gift: GiftTurn?)
	local cfg = Config.SigTurn
	currentPerformer = performer
	if priority == performer then
		priority = nil -- 큐시트 사용 완료
	end
	if burst then
		ChatHypeService.SpendTension(cfg.TensionSpendOnBurst)
	end
	-- 장착 시그 등급이 기본 테마 등급. 텐션 폭발 턴은 최소 BurstGrade.
	-- 선물 시그면 보낸 사람이 고른 시그, 아니면 장착 시그
	local sig = if gift then gift.Sig else SigGachaService.GetEquippedSig(performer)
	local perks = SigGachaService.GetPerks(performer)
	local baseGrade = sig.Rarity
	if burst and StageThemeService.GradeRank(cfg.BurstGrade) > StageThemeService.GradeRank(baseGrade) then
		baseGrade = cfg.BurstGrade
	end

	-- 사용자 지정 VFX: 등급별 출격 이펙트 (에셋 없으면 건너뜀)
	local ua = Config.UserAssets
	UserAssetService.Burst(if sig.Premium then ua.PremiumBurst else ua.SigBurst[baseGrade], floorMarkCFrame())
	-- 시그 출격 시퀀스: 시청자 후원(에어혼·전자음성·멘트, 정확히 시그 가격만큼) -> 플로어로 이동 -> 시그(곡·LED 전환)
	-- ("앞으로 나와서 춤을 추세요" 안내 배너는 없앴다)
	-- 선물 시그는 보낸 사람이 이미 별풍선을 지불했다(DonationService.GrantGiftSig). 자동 턴만 시청자 AI가 시그 가격만큼 쏜다.
	local callBalloons = if gift then gift.Price else DonationService.GrantSigCallDonation(performer, baseGrade, burst)
	local premium = Config.Monetization.PremiumSig
	local multiplier = DonationService.GetContributionMultiplier(sig.Rarity) * (if sig.Premium then premium.ContributionBonus else 1)
	StudioScreenService.SetTurnText("SIG CALL!", ("%s\n앞으로 나와 주세요!"):format(performer.DisplayName))
	BroadcastService.SetState(("시그 요청 · %s  %s"):format(performer.DisplayName, Config.Currency.SigPrice(sig.Name, callBalloons)))
	task.wait(if gift then Config.SigGift.CallSeconds else Config.Audio.DanceCallSeconds)
	if not isAlive(performer) then
		currentPerformer = nil
		if not gift then
			nextTurnAt = os.clock() + cfg.TurnInterval
		end
		return
	end

	if not SeatService.SetAway(performer) then
		currentPerformer = nil
		if not gift then
			nextTurnAt = os.clock() + cfg.TurnInterval
		end
		return
	end
	task.wait(0.2) -- SeatWeld가 풀린 뒤 이동
	local character = performer.Character
	if character then
		character:PivotTo(floorMarkCFrame())
	end

	-- 시그 재생 시간 = math.min(곡 길이, Config.SigAudio.MaxDuration). 곡·게이지·3면 스크린·3분할 카메라가 모두 이 길이로 끝난다.
	local soundId, duration = SigAudioService.Get(sig.Id)
	-- 프리미엄 시그: 전용 Royal 5면 LED + 더 큰 ThemeBoost
	local boost = if sig.Premium then math.max(perks.ThemeBoost, premium.ThemeBoost) else perks.ThemeBoost
	StageThemeService.BeginSig(performer.DisplayName, baseGrade, sig.Name, boost, {
		Primary = sig.ThemeColor,
		Secondary = sig.ThemeColor2,
		Pattern = sig.LedPattern,
	})
	local card = {
		SigId = sig.Id,
		SigName = sig.Name,
		Grade = baseGrade,
		Rarity = sig.Rarity,
		Premium = sig.Premium,
		Performer = performer.DisplayName,
		Balloons = callBalloons,
		Multiplier = multiplier,
		Contribution = math.floor(callBalloons * multiplier),
		Announce = (string.gsub(sig.Announce, "{name}", function()
			return performer.DisplayName
		end)),
	}
	BroadcastService.SetStage(performer, card)
	-- 무대 뒤 3분할 스크린에 띄울 시그 배경 (핑크/골드/블루 중 무작위, 모든 클라이언트가 같은 그림)
	local backdrops = Config.SigScreens.Images
	sigTurnRemote:FireAllClients("Start", performer, {
		Backdrop = backdrops[math.random(1, #backdrops)],
		Duration = duration,
		SoundId = soundId, -- nil이면 클라이언트가 등급별 기본 곡을 쓴다
		Burst = burst,
		Grade = baseGrade,
		SigId = sig.Id,
		SigName = sig.Name,
		Bpm = sig.Bpm,
		Balloons = callBalloons,
		Multiplier = multiplier,
		Premium = sig.Premium,
		-- 선물 시그: 보낸 사람과 필터를 거친 후원 멘트 (시그 시작과 함께 화면 가운데 크게)
		GiftSender = if gift then gift.Sender else nil,
		GiftMessage = if gift then gift.Message else nil,
	})
	DanceExpService.BeginDance(performer)
	notifyRemote:FireAllClients(
		if burst
			then ("텐션 폭발! %s님의 시그 타임! 채팅으로 호응해 주세요!"):format(performer.DisplayName)
			else ("%s님의 시그 턴! 채팅 호응이 많을수록 후원이 커져요!"):format(performer.DisplayName)
	)

	-- 퍼포머 본인 채팅은 호응에서 제외
	local hype = 0
	local function bump(amount: number)
		hype = math.max(0, hype + amount)
		StageThemeService.SetHype(hype)
		StageThemeService.SetGrade(gradeForHype(baseGrade, hype))
	end
	addHype = bump
	local conn = ChatHypeService.ChatCounted:Connect(function(chatter: Player)
		if chatter ~= performer then
			bump(cfg.ChatHypePerMessage)
		end
	end)

	local label = if burst then "텐션 폭발" else "채팅 호응"
	local deadline = os.clock() + duration
	-- HUD 게이지: 시그 남은 시간 / 피버(텐션 폭발) 카운트다운
	local gaugeAttrs = Config.UIKitMap.Gauges
	local endsAt = workspace:GetServerTimeNow() + duration
	ReplicatedStorage:SetAttribute(gaugeAttrs.SigEndsAt, endsAt)
	ReplicatedStorage:SetAttribute(gaugeAttrs.SigDuration, duration)
	if burst then
		ReplicatedStorage:SetAttribute(gaugeAttrs.FeverEndsAt, endsAt)
		ReplicatedStorage:SetAttribute(gaugeAttrs.FeverDuration, duration)
	end
	while os.clock() < deadline and isAlive(performer) do
		StageThemeService.SetStatus(("%s %d점 · %d초 남음"):format(label, hype, math.ceil(deadline - os.clock())))
		BroadcastService.SetState(("공연 중 %s · %s (%s %d점)"):format(sig.Name, performer.DisplayName, label, hype))
		task.wait(0.5)
	end
	conn:Disconnect()
	addHype = nil
	ReplicatedStorage:SetAttribute(gaugeAttrs.SigEndsAt, nil)
	ReplicatedStorage:SetAttribute(gaugeAttrs.FeverEndsAt, nil)
	DanceExpService.EndDance(performer)

	local completed = isAlive(performer)
	local balloons = 0
	if completed then
		balloons = DonationService.GrantSigDonation(performer, hype, burst, StageThemeService.GetGrade())
	elseif performer.Parent ~= nil then
		notifyRemote:FireAllClients(("%s님의 시그 턴이 중단됐어요."):format(performer.DisplayName))
	end

	-- 캐릭터가 없으면 ReturnToSeat가 좌석을 비운다. 퇴장한 경우 SeatService가 이미 정리했다.
	local finalGrade = StageThemeService.GetGrade()
	StageThemeService.EndSig()
	BroadcastService.ClearStage()
	SeatService.ReturnToSeat(performer)
	sigTurnRemote:FireAllClients("End", performer, { Balloons = balloons, Grade = finalGrade })

	lastPerformer = performer
	currentPerformer = nil
	-- AI 시그 타이머는 AI 턴이 끝날 때만 다시 건다 (선물 시그는 AI 주기를 미루지 않는다)
	if not gift then
		nextTurnAt = os.clock() + cfg.TurnInterval
	end
end

local function updateIdleScreen()
	local nextPlayer = pickNext()
	if not nextPlayer then
		StudioScreenService.SetTurnText("SIG STAGE", "테이블에 앉으면\n시그 턴이 와요")
		BroadcastService.SetState("대기 중 · 좌석에 앉으면 시그 턴이 시작돼요")
		return
	end
	local left = math.max(0, math.ceil(nextTurnAt - os.clock()))
	StudioScreenService.SetTurnText("NEXT SIG", ("%s\n%d초 뒤"):format(nextPlayer.DisplayName, left))
	local nextSig = SigGachaService.GetEquippedSig(nextPlayer)
	BroadcastService.SetState(("대기 중 · 다음 %s [%s] %d초"):format(nextPlayer.DisplayName, nextSig.Name, left))
end

-- ============================================================
-- Public API
-- ============================================================

function SigTurnService.Init(danceFloor: BasePart)
	if started then
		return
	end
	started = true
	floorPart = danceFloor
	notifyRemote = Remotes.GetEvent(Remotes.Names.Notify)
	sigTurnRemote = Remotes.GetEvent(Remotes.Names.SigTurn)
	nextTurnAt = os.clock() + Config.SigTurn.TurnInterval

	Players.PlayerRemoving:Connect(function(player)
		if lastPerformer == player then
			lastPerformer = nil
		end
	end)

	task.spawn(function()
		while true do
			task.wait(0.5)
			-- 선물 시그가 먼저: 받은 BJ가 아직 좌석에 있으면 바로 그 시그를 춘다
			while currentPerformer == nil and #giftQueue > 0 do
				local entry = table.remove(giftQueue, 1) :: GiftTurn
				if entry.Target.Parent ~= nil and SeatService.GetSeatNumber(entry.Target) and isAlive(entry.Target) and not SeatService.IsAway(entry.Target) then
					runTurn(entry.Target, false, entry)
				elseif entry.Target.Parent ~= nil then
					notifyRemote:FireAllClients(("%s님이 자리에 없어서 [%s] 선물 시그를 건너뛰었어요."):format(entry.Target.DisplayName, entry.Sig.Name))
				end
			end
			if currentPerformer == nil then
				if os.clock() >= nextTurnAt then
					local burst = ChatHypeService.IsTensionFull()
					local performer = pickNext()
					if performer then
						runTurn(performer, burst)
					else
						-- 착석자가 없으면 타이머만 다시 건다(텐션 MAX는 유지되어 첫 착석자가 바로 폭발 턴을 받는다).
						nextTurnAt = os.clock() + Config.SigTurn.TurnInterval
					end
				end
				if currentPerformer == nil then
					updateIdleScreen()
				end
			end
		end
	end)
end

-- 진행 중인 시그 턴 호응 점수 추가 (선물). 턴이 없으면 false
function SigTurnService.AddHype(amount: number): boolean
	local fn = addHype
	if fn and amount > 0 then
		fn(amount)
		return true
	end
	return false
end

-- 방송 방해 폭죽: 진행 중 시그 호응을 깎는다 (0 아래로는 안 내려감, 등급 테마는 그대로 유지)
function SigTurnService.ReduceHype(amount: number): boolean
	local fn = addHype
	if fn and amount > 0 then
		fn(-amount)
		return true
	end
	return false
end

-- 황금 큐시트: 다음 시그 턴을 player에게 (이미 누가 잡았거나 지금 공연 중이면 false)
function SigTurnService.Prioritize(player: Player): boolean
	if priority ~= nil and priority ~= player and priority.Parent ~= nil then
		return false
	end
	if currentPerformer == player then
		return false
	end
	priority = player
	return true
end

-- 시그 선물 예약 (ItemService "SigGift"). 대기열이 꽉 찼으면 false
-- message: ItemService가 TextService로 이미 거른 후원 멘트 (선택)
function SigTurnService.QueueGiftSig(target: Player, sig: SigCatalog.SigDef, senderName: string, message: string?): boolean
	if #giftQueue >= Config.SigGift.QueueMax then
		return false
	end
	table.insert(giftQueue, { Target = target, Sig = sig, Sender = senderName, Price = sig.Balloons, Message = message })
	return true
end

-- 지금 대기 중인 선물 시그 수
function SigTurnService.GetGiftQueueLength(): number
	return #giftQueue
end

function SigTurnService.GetCurrentPerformer(): Player?
	return currentPerformer
end

return SigTurnService
