--!strict
-- src/server/BroadcastService.luau
-- 방송 진행 상태 (서버 권위) — 방송 HUD가 읽는 값을 ReplicatedStorage Attribute(Config.Broadcast.Attributes)로 공개한다.
--  - 회차(N회차) + 라운드 남은 시간(EndsAt = 서버 시각). 회차가 끝나면 다음 회차로 넘어가고 회차별 큰손 순위를 새로 시작한다.
--    (라운드 정산·벌칙은 4단계. 지금은 누적 별풍선·직급을 그대로 유지한다.)
--  - 공연/대기 안내 문구, 지금 무대 주인공 닉네임, 공연 중 시그 카드(JSON)
--  - 가상 시청자 수 (접속자·텐션·시그 여부에 따라 흔들림)
--  - 시청자 AI 페르소나: "[팬클럽] 닉네임". 큰 후원은 단골 큰손이 자주 쏜다. 회차별 큰손 후원 순위 TOP N (JSON)
--  - 명예의 전당: 대표석 최장 재임 기록. 내 스탯 패널(Remotes.Functions.Profile)
-- DonationService가 PickViewer/RecordDonation을, SigTurnService가 SetStage/ClearStage를 부른다.

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local EconomyService = require(script.Parent.EconomyService)
local SeatService = require(script.Parent.SeatService)
local SigGachaService = require(script.Parent.SigGachaService)

local BroadcastService = {}

export type Viewer = { Name: string, Club: string, Regular: boolean }
type Reign = { Name: string, Seconds: number, Episode: number }

local B = Config.Broadcast
local Attrs = B.Attributes
local rng = Random.new()
local started = false
local notifyRemote: RemoteEvent

local episode = B.StartEpisode
local endsAt = 0
local regulars: { Viewer } = {}
local donorTotals: { [string]: { Club: string, Name: string, Amount: number } } = {}
local hallOfFame: { Reign } = {}
local bestReignOf: { [number]: number } = {} -- UserId -> 최장 재임(초)
local throneOwner: Player? = nil
local throneSince = 0
local stageActive = false
local attendanceProvider: ((Player) -> any)? = nil
local goalCurrent = 0
local goalTarget = 0
local goalDone = false

local function publishGoal()
	ReplicatedStorage:SetAttribute(Attrs.GoalCurrent, goalCurrent)
	ReplicatedStorage:SetAttribute(Attrs.GoalTarget, goalTarget)
	ReplicatedStorage:SetAttribute(Attrs.GoalDone, goalDone)
end

local function pick<T>(list: { T }): T
	return list[rng:NextInteger(1, #list)]
end

local function makeViewer(regular: boolean): Viewer
	return { Name = pick(B.ViewerNames), Club = pick(B.FanClubs), Regular = regular }
end

local function publishTopDonors()
	local list = {}
	for _, entry in donorTotals do
		table.insert(list, entry)
	end
	table.sort(list, function(a, b)
		return a.Amount > b.Amount
	end)
	local top = {}
	for i = 1, math.min(B.TopDonorCount, #list) do
		table.insert(top, list[i])
	end
	ReplicatedStorage:SetAttribute(Attrs.TopDonors, HttpService:JSONEncode(top))
end

local function startEpisode()
	endsAt = Workspace:GetServerTimeNow() + B.RoundSeconds
	table.clear(donorTotals)
	goalCurrent = 0
	goalDone = false
	goalTarget = B.Goal.Base + B.Goal.PerPlayer * math.max(1, #Players:GetPlayers())
	publishGoal()
	ReplicatedStorage:SetAttribute(Attrs.Episode, episode)
	ReplicatedStorage:SetAttribute(Attrs.EndsAt, endsAt)
	publishTopDonors()
end

local function recordReign(player: Player, seconds: number)
	if seconds < 3 then
		return
	end
	local userId = player.UserId
	bestReignOf[userId] = math.max(bestReignOf[userId] or 0, seconds)
	table.insert(hallOfFame, { Name = player.DisplayName, Seconds = math.floor(seconds), Episode = episode })
	table.sort(hallOfFame, function(a, b)
		return a.Seconds > b.Seconds
	end)
	while #hallOfFame > B.HallOfFameSize do
		table.remove(hallOfFame)
	end
end

local function onThroneChanged(owner: Player?)
	local previous = throneOwner
	if previous and previous ~= owner then
		recordReign(previous, os.clock() - throneSince)
	end
	if owner ~= previous then
		throneOwner = owner
		throneSince = os.clock()
	end
	if not stageActive then
		ReplicatedStorage:SetAttribute(Attrs.Host, if owner then owner.DisplayName else "")
	end
end

local function updateViewers(tension: number)
	local count = B.ViewersBase + #Players:GetPlayers() * B.ViewersPerPlayer + tension * B.ViewersPerTension
	if stageActive then
		count += B.ViewersSigBonus
	end
	count *= 1 + (rng:NextNumber() * 2 - 1) * B.ViewersJitter
	ReplicatedStorage:SetAttribute(Attrs.Viewers, math.floor(count))
end

local function profileOf(player: Player): any
	local tier = player:GetAttribute("Tier")
	local rank = player:GetAttribute("Rank")
	local level = player:GetAttribute(Config.DanceExp.LevelAttribute)
	local best = bestReignOf[player.UserId] or 0
	if throneOwner == player then
		best = math.max(best, os.clock() - throneSince)
	end
	local fame = {}
	for _, r in hallOfFame do
		table.insert(fame, { Name = r.Name, Seconds = r.Seconds, Episode = r.Episode })
	end
	local provider = attendanceProvider
	return {
		Balloons = EconomyService.GetBalloons(player),
		Contribution = EconomyService.GetContribution(player),
		Coins = EconomyService.GetCoins(player),
		Tickets = EconomyService.GetTickets(player),
		Rank = if typeof(rank) == "number" then rank else 0,
		Tier = if typeof(tier) == "string" then tier else "인턴",
		DanceLevel = if typeof(level) == "number" then level else 1,
		SigCount = SigGachaService.GetOwnedCount(player),
		SigTotal = 0,
		Episode = episode,
		BestReign = math.floor(best),
		IsCeo = throneOwner == player,
		Attendance = if provider then provider(player) else nil,
		HallOfFame = fame,
	}
end

-- ============================================================
-- Public API
-- ============================================================

function BroadcastService.Init()
	if started then
		return
	end
	started = true
	notifyRemote = Remotes.GetEvent(Remotes.Names.Notify)

	for _ = 1, B.RegularCount do
		table.insert(regulars, makeViewer(true))
	end

	ReplicatedStorage:SetAttribute(Attrs.State, "방송 준비 중 · 좌석에 앉으면 시그 턴이 시작돼요")
	ReplicatedStorage:SetAttribute(Attrs.Host, "")
	ReplicatedStorage:SetAttribute(Attrs.Sig, "")
	startEpisode()
	updateViewers(0)

	SeatService.SeatOwnerChanged:Connect(function(seatId: string, owner: Player?)
		if seatId == "Throne" then
			onThroneChanged(owner)
		end
	end)

	Remotes.GetFunction(Remotes.Functions.Profile).OnServerInvoke = function(player: Player, action: any)
		if action ~= "Get" then
			return { Ok = false }
		end
		return profileOf(player)
	end

	task.spawn(function()
		while true do
			task.wait(B.ViewersUpdateSeconds)
			local tension = ReplicatedStorage:GetAttribute(Config.Hype.TensionAttributeName)
			updateViewers(if typeof(tension) == "number" then tension else 0)
			if Workspace:GetServerTimeNow() >= endsAt then
				notifyRemote:FireAllClients(B.EpisodeEndNotice:format(episode))
				-- 대표 재임 기록은 회차를 넘어가도 이어지되, 회차 경계에서 한 번 기록해 둔다
				local owner = throneOwner
				if owner then
					recordReign(owner, os.clock() - throneSince)
					throneSince = os.clock()
				end
				episode += 1
				startEpisode()
			end
		end
	end)
end

-- 후원할 가상 시청자 (big = 큰 후원이면 단골 큰손일 확률이 높다)
function BroadcastService.PickViewer(big: boolean): Viewer
	if big and #regulars > 0 and rng:NextNumber() < B.RegularChance then
		return pick(regulars)
	end
	return makeViewer(false)
end

-- 회차별 큰손 순위에 후원 기록
function BroadcastService.RecordDonation(viewer: Viewer, amount: number)
	local key = viewer.Club .. "|" .. viewer.Name
	local entry = donorTotals[key]
	if not entry then
		entry = { Club = viewer.Club, Name = viewer.Name, Amount = 0 }
		donorTotals[key] = entry
	end
	entry.Amount += math.floor(amount)
	publishTopDonors()
	-- 회차 별풍선 목표: 다 채우면 접속한 모두에게 코인 보상 (회차당 1회)
	goalCurrent += math.floor(amount)
	if not goalDone and goalTarget > 0 and goalCurrent >= goalTarget then
		goalDone = true
		for _, p in Players:GetPlayers() do
			EconomyService.AddCoins(p, B.Goal.RewardCoins)
		end
		if notifyRemote then
			notifyRemote:FireAllClients(B.Goal.DoneNotice:format(episode, B.Goal.RewardCoins))
		end
	end
	publishGoal()
end

-- 공연 시작: 무대 주인공·안내 문구·시그 카드
function BroadcastService.SetStage(performer: Player, card: { [string]: any })
	stageActive = true
	ReplicatedStorage:SetAttribute(Attrs.Host, performer.DisplayName)
	ReplicatedStorage:SetAttribute(Attrs.Sig, HttpService:JSONEncode(card))
end

function BroadcastService.ClearStage()
	stageActive = false
	ReplicatedStorage:SetAttribute(Attrs.Sig, "")
	local owner = throneOwner
	ReplicatedStorage:SetAttribute(Attrs.Host, if owner then owner.DisplayName else "")
end

function BroadcastService.SetState(text: string)
	if ReplicatedStorage:GetAttribute(Attrs.State) ~= text then
		ReplicatedStorage:SetAttribute(Attrs.State, text)
	end
end

function BroadcastService.GetEpisode(): number
	return episode
end

-- 접속 보상 서비스가 프로필에 출석 정보를 붙일 수 있게 한다 (순환 require 방지)
function BroadcastService.SetAttendanceProvider(fn: (Player) -> any)
	attendanceProvider = fn
end

return BroadcastService
