--!strict
-- src/server/DonationService.luau
-- 시청자 AI 자동 후원 (서버 권위).
-- 유저가 F키·코인으로 남에게 직접 별풍선을 쏘는 기능은 없다. 모든 별풍선은 시스템(가상 시청자)이 준다.
--  1) 채팅 참여도 후원: ViewerTick마다 참여도 포인트가 많은 순으로 PayoutsPerTick명에게 순차 지급
--     - 대표석 > 멤버석 > 서 있는 관람객 순으로 배율이 높다(무대에 앉을수록 시청자가 많이 붙는다).
--  2) 시그 턴 후원: SigTurnService가 턴 시작 직전 GrantSigCallDonation(시그 출격 요청 후원)을,
--     턴 종료 시 GrantSigDonation(호응 비례 큰 후원)을 요청한다.
-- 모든 후원은 Config.DonationLines에서 상황별 멘트를 골라 Remotes.DonationFx로 연출 신호를 보낸다
-- (클라이언트: BGM 덕킹 -> 에어혼/빵빠레 -> 전자음성 + 후원 멘트 -> 시그 출격 안내).
-- 적립된 별풍선은 leaderstats.Balloons에 쌓이고, 순위·직급은 RankService가 다시 산정한다.
-- (3단계) 시그 출격·시그 턴 후원에는 장착 시그 등급 배율(Config.SigPerks.DonationMultiplier)을,
--        모든 후원에는 댄스 레벨 보너스(DanceExpService.GetDonationBonus)를 곱한다.
-- (방송 HUD 단계) 후원자는 BroadcastService의 "[팬클럽] 닉네임" 가상 시청자(큰 후원은 단골 큰손)이고 회차별 큰손 순위에 기록된다.
--   시그 출격 후원은 장착 시그의 개수(SigCatalog Balloons, 예: 라라리라라 4,472개) 그대로 터지고,
--   기여도(별풍선 x 시그 등급 카드 배율, Config.Contribution)가 함께 쌓인다.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local EconomyService = require(script.Parent.EconomyService)
local SeatService = require(script.Parent.SeatService)
local ChatHypeService = require(script.Parent.ChatHypeService)
local SigGachaService = require(script.Parent.SigGachaService)
local DanceExpService = require(script.Parent.DanceExpService)
local BroadcastService = require(script.Parent.BroadcastService)

local DonationService = {}

local fxRemote: RemoteEvent
local started = false
local rng = Random.new()


-- 좌석 종류에 따른 시청자 후원 배율
function DonationService.GetSeatMultiplier(player: Player): number
	local kind = SeatService.GetSeatKind(player)
	if kind == "Throne" then
		return Config.Donation.ThroneMultiplier
	elseif kind == "Wing" then
		return Config.Donation.WingMultiplier
	end
	return Config.Donation.StandingMultiplier
end

-- 개인 후원 배율: 좌석 x 댄스 레벨 (sig = true면 장착 시그 등급 배율까지)
-- 후원 부스터(소모품): Player Attribute DonationBoost가 살아 있으면 곱한다
local function boostMultiplier(player: Player): number
	local items = Config.Items
	local value = player:GetAttribute(items.BoostAttribute)
	local untilAt = player:GetAttribute(items.BoostUntilAttribute)
	if typeof(value) == "number" and typeof(untilAt) == "number" and workspace:GetServerTimeNow() < untilAt then
		return value
	end
	return 1
end

local function personalMultiplier(player: Player, sig: boolean): number
	local mult = DonationService.GetSeatMultiplier(player) * DanceExpService.GetDonationBonus(player) * boostMultiplier(player)
	if sig then
		mult *= SigGachaService.GetPerks(player).DonationMultiplier
	end
	return mult
end

-- 멘트 그룹에서 하나 골라 {name}을 닉네임으로 바꾼다.
local function pickLine(group: string, player: Player, extraLines: { string }?): string
	local lines = (Config.DonationLines :: any)[group] :: { string }?
	-- 장착 시그 전용 멘트(SigCatalog ChatLines)가 있으면 절반 확률로 그쪽을 쓴다
	if extraLines and #extraLines > 0 and rng:NextNumber() < 0.5 then
		lines = extraLines
	end
	if not lines or #lines == 0 then
		lines = Config.DonationLines.Chat
	end
	local list = lines :: { string }
	local line = list[rng:NextInteger(1, #list)]
	return (string.gsub(line, "{name}", function()
		return player.DisplayName
	end))
end

-- 시스템 후원 적립 + 연출 신호. 실제 지급한 별풍선 수를 돌려준다.
local function grant(
	player: Player,
	balloons: number,
	kind: string,
	group: string,
	grade: string?,
	big: boolean,
	extraLines: { string }?,
	multiplier: number?
): number
	local amount = math.max(0, math.floor(balloons))
	if amount <= 0 or player.Parent == nil then
		return 0
	end
	local mult = multiplier or Config.Contribution.ChatMultiplier
	EconomyService.AddBalloons(player, amount, amount * mult)
	local viewer = BroadcastService.PickViewer(big)
	BroadcastService.RecordDonation(viewer, amount)
	fxRemote:FireAllClients({
		Kind = kind,
		Performer = player,
		PerformerName = player.DisplayName,
		Viewer = viewer.Name,
		FanClub = viewer.Club,
		Amount = amount,
		Multiplier = mult,
		Line = pickLine(group, player, extraLines),
		Grade = grade,
		Big = big,
	})
	return amount
end

local function payoutTick()
	local pending = ChatHypeService.GetPendingPlayers()
	for i = 1, math.min(#pending, Config.Donation.PayoutsPerTick) do
		local player = pending[i]
		local points = ChatHypeService.TakePoints(player, Config.Donation.PointsPerPayout)
		local balloons = points * Config.Donation.BalloonsPerPoint * personalMultiplier(player, false)
		local amount = math.max(1, math.floor(balloons))
		grant(player, amount, "Chat", "Chat", nil, amount >= Config.Audio.BigDonationThreshold)
		-- 같은 주기 안에서도 한 명씩 순차적으로 터지게 약간 간격을 둔다.
		if i < Config.Donation.PayoutsPerTick then
			task.wait(0.4)
		end
	end
end

-- ============================================================
-- Public API
-- ============================================================

function DonationService.Init()
	if started then
		return
	end
	started = true
	fxRemote = Remotes.GetEvent(Remotes.Names.DonationFx)

	task.spawn(function()
		while true do
			task.wait(Config.Donation.ViewerTick)
			payoutTick()
		end
	end)
end

-- 시그 출격 요청 후원: 턴 시작 직전 시청자가 "시그 가자!" 멘트와 함께 먼저 쏜다(등급별 멘트 그룹 + 장착 시그 멘트).
-- 시그 출격 후원: 장착 시그의 개수(Balloons)가 기준이다.
-- 로벅스 전용 프리미엄 시그 보너스 (별풍선 배율, 기여도 배율). 일반 시그는 (1, 1)
local function premiumBonus(performer: Player): (number, number)
	local sig = SigGachaService.GetEquippedSig(performer)
	if sig.Premium then
		local p = Config.Monetization.PremiumSig
		return p.BalloonMultiplier, p.ContributionBonus
	end
	return 1, 1
end

-- (2026-12-15) 시그 출격 후원은 정확히 시그 가격(SigCatalog Balloons: 100 ~ 5,000개)이다. 시청자 AI가 그 가격만큼 쏘면 시그가 발동한다.
--  좌석·댄스 레벨·부스터·텐션 폭발·프리미엄 보너스는 별풍선 개수 대신 기여도 배율에 곱한다.
function DonationService.GrantSigCallDonation(performer: Player, grade: string, burst: boolean): number
	local sig = SigGachaService.GetEquippedSig(performer)
	local price = if sig.Balloons and sig.Balloons > 0 then sig.Balloons else Config.SigTurn.CallBalloons
	local balloonBonus, contributionBonus = premiumBonus(performer)
	local bonus = personalMultiplier(performer, true) * balloonBonus
	if burst then
		bonus *= Config.SigTurn.TensionBurstMultiplier
	end
	return grant(
		performer,
		price,
		"SigCall",
		grade,
		grade,
		true,
		sig.ChatLines,
		DonationService.GetContributionMultiplier(sig.Rarity) * contributionBonus * bonus
	)
end

-- 시그 선물 (플레이어가 별풍선을 지불): 받는 BJ에게 시그 가격만큼 별풍선 적립 + 모두에게 후원 연출.
-- 보낸 사람 이름이 후원자 자리에 뜬다. 지급한 별풍선 수를 돌려준다.
function DonationService.GrantGiftSig(sender: Player, target: Player, sig: any, message: string?): number
	local price = math.max(1, math.floor(sig.Balloons or 0))
	if target.Parent == nil then
		return 0
	end
	local mult = DonationService.GetContributionMultiplier(sig.Rarity)
	EconomyService.AddBalloons(target, price, price * mult)
	EconomyService.AddContribution(sender, price)
	local line = (string.gsub(sig.Announce or "", "{name}", function()
		return target.DisplayName
	end))
	fxRemote:FireAllClients({
		Kind = "SigGift",
		Performer = target,
		PerformerName = target.DisplayName,
		Viewer = sender.DisplayName,
		FanClub = nil,
		Amount = price,
		Multiplier = mult,
		Line = if message then ("“%s”"):format(message) elseif line ~= "" then line else ("%s님 [%s] 시그!"):format(target.DisplayName, sig.Name),
		Message = message, -- 필터를 거친 후원 멘트 (없으면 nil)
		Grade = sig.Rarity,
		Big = true,
	})
	return price
end

-- 시그 카드 기여도 배율 (등급별)
function DonationService.GetContributionMultiplier(grade: string): number
	return Config.Contribution.SigMultiplier[grade] or 1
end

-- 시그 출격 후원 예상치 (HUD 시그 카드 표시용)
function DonationService.PreviewSigCall(performer: Player, burst: boolean): number
	local _ = burst
	local sig = SigGachaService.GetEquippedSig(performer)
	return if sig.Balloons and sig.Balloons > 0 then sig.Balloons else Config.SigTurn.CallBalloons
end

-- 시그 턴 종료 후원. hype = 턴 중 다른 플레이어 채팅 호응 점수, burst = 텐션 폭발 턴 여부, grade = 최종 무대 테마 등급.
-- 장착 시그 등급 배율과 댄스 레벨 보너스가 곱해진다.
function DonationService.GrantSigDonation(performer: Player, hype: number, burst: boolean, grade: string): number
	local cfg = Config.SigTurn
	local clampedHype = math.clamp(hype, 0, cfg.MaxHype)
	local balloons = cfg.BaseBalloons + clampedHype * cfg.BalloonsPerHype
	local balloonBonus, contributionBonus = premiumBonus(performer)
	balloons *= personalMultiplier(performer, true) * balloonBonus
	if burst then
		balloons *= cfg.TensionBurstMultiplier
	end
	-- 고액 시그 폭발: 별풍선이 많거나 무대가 Epic 이상으로 달아올랐을 때
	local jackpot = math.floor(balloons) >= cfg.JackpotBalloons or grade == "Epic" or grade == "Mythic"
	return grant(
		performer,
		balloons,
		"SigPayout",
		if jackpot then "Jackpot" else grade,
		grade,
		jackpot,
		nil,
		DonationService.GetContributionMultiplier(grade) * contributionBonus
	)
end

return DonationService
