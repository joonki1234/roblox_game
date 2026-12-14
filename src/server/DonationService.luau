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

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local EconomyService = require(script.Parent.EconomyService)
local SeatService = require(script.Parent.SeatService)
local ChatHypeService = require(script.Parent.ChatHypeService)

local DonationService = {}

local fxRemote: RemoteEvent
local started = false
local rng = Random.new()

local function viewerName(): string
	return ("%s%04d"):format(Config.Donation.ViewerNamePrefix, rng:NextInteger(1, 9999))
end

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

-- 멘트 그룹에서 하나 골라 {name}을 닉네임으로 바꾼다.
local function pickLine(group: string, player: Player): string
	local lines = (Config.DonationLines :: any)[group] :: { string }?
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
local function grant(player: Player, balloons: number, kind: string, group: string, grade: string?, big: boolean): number
	local amount = math.max(0, math.floor(balloons))
	if amount <= 0 or player.Parent == nil then
		return 0
	end
	EconomyService.AddBalloons(player, amount)
	fxRemote:FireAllClients({
		Kind = kind,
		Performer = player,
		PerformerName = player.DisplayName,
		Viewer = viewerName(),
		Amount = amount,
		Line = pickLine(group, player),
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
		local balloons = points * Config.Donation.BalloonsPerPoint * DonationService.GetSeatMultiplier(player)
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

-- 시그 출격 요청 후원: 턴 시작 직전 시청자가 "시그 가자!" 멘트와 함께 먼저 쏜다(등급별 멘트 그룹).
function DonationService.GrantSigCallDonation(performer: Player, grade: string, burst: boolean): number
	local balloons = Config.SigTurn.CallBalloons * DonationService.GetSeatMultiplier(performer)
	if burst then
		balloons *= Config.SigTurn.TensionBurstMultiplier
	end
	return grant(performer, math.max(1, balloons), "SigCall", grade, grade, true)
end

-- 시그 턴 종료 후원. hype = 턴 중 다른 플레이어 채팅 호응 점수, burst = 텐션 폭발 턴 여부, grade = 최종 무대 테마 등급.
-- 3단계에서 장착 시그 등급 배율을 이 계산에 곱한다.
function DonationService.GrantSigDonation(performer: Player, hype: number, burst: boolean, grade: string): number
	local cfg = Config.SigTurn
	local clampedHype = math.clamp(hype, 0, cfg.MaxHype)
	local balloons = cfg.BaseBalloons + clampedHype * cfg.BalloonsPerHype
	balloons *= DonationService.GetSeatMultiplier(performer)
	if burst then
		balloons *= cfg.TensionBurstMultiplier
	end
	-- 고액 시그 폭발: 별풍선이 많거나 무대가 Epic 이상으로 달아올랐을 때
	local jackpot = math.floor(balloons) >= cfg.JackpotBalloons or grade == "Epic" or grade == "Mythic"
	return grant(performer, balloons, "SigPayout", if jackpot then "Jackpot" else grade, grade, jackpot)
end

return DonationService
