--!strict
-- src/server/AttendanceService.luau
-- 접속 보상 (서버 권위): 일일 출석 7일 주기 + 누적 출석 보너스.
--  - 기록 { LastDay, Streak, Total }을 DataStore(Config.Attendance.DataStoreName)에 저장한다. 날짜는 UTC 기준 일 번호.
--  - 어제 출석했으면 연속(Streak)+1, 하루 이상 비면 1일차부터 다시. 7일차 다음은 1일차로 돌아간다.
--  - DataStore를 못 쓰는 환경(Studio에서 API 접근 꺼짐 등)에서는 세션 단위로만 동작한다(매 접속 1일차 보상 가능).
--  - 클라이언트 AttendanceUI가 Remotes.Functions.Attendance("Get" | "Claim")로 조회·수령한다.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local EconomyService = require(script.Parent.EconomyService)

local AttendanceService = {}

type Record = { LastDay: number, Streak: number, Total: number }
type State = { Record: Record, Claimable: boolean, Loaded: boolean, Persistent: boolean, Busy: boolean }

local A = Config.Attendance
local started = false
local store: DataStore? = nil
local states: { [Player]: State } = {}

local function today(): number
	return math.floor(os.time() / 86400)
end

local function key(player: Player): string
	return "u_" .. tostring(player.UserId)
end

local function sanitize(raw: any): Record
	if typeof(raw) == "table" then
		return {
			LastDay = tonumber(raw.LastDay) or 0,
			Streak = tonumber(raw.Streak) or 0,
			Total = tonumber(raw.Total) or 0,
		}
	end
	return { LastDay = 0, Streak = 0, Total = 0 }
end

-- 오늘 받을 보상의 일차 (1~7)
local function nextStreak(record: Record): number
	local day = today()
	if record.LastDay == day - 1 then
		return record.Streak + 1
	end
	return 1
end

local function cycleDay(streak: number): number
	return ((math.max(1, streak) - 1) % #A.Days) + 1
end

local function snapshot(state: State, ok: boolean, message: string?, milestone: any?): any
	local record = state.Record
	local streak = if state.Claimable then nextStreak(record) else record.Streak
	return {
		Ok = ok,
		Message = message,
		Loaded = state.Loaded,
		Persistent = state.Persistent,
		Claimable = state.Claimable,
		Day = cycleDay(streak),
		Streak = streak,
		Total = record.Total,
		Days = A.Days,
		Milestones = A.Milestones,
		Milestone = milestone,
	}
end

local function load(player: Player)
	local state: State = {
		Record = { LastDay = 0, Streak = 0, Total = 0 },
		Claimable = true,
		Loaded = false,
		Persistent = false,
		Busy = false,
	}
	states[player] = state
	local ds = store
	if ds then
		local ok, raw = pcall(function()
			return ds:GetAsync(key(player))
		end)
		if ok then
			state.Record = sanitize(raw)
			state.Persistent = true
		else
			warn("[AttendanceService] 출석 기록을 불러오지 못해 세션 단위로 진행합니다: " .. tostring(raw))
		end
	end
	state.Claimable = state.Record.LastDay ~= today()
	state.Loaded = true
end

local function claim(player: Player, state: State): any
	if not state.Claimable then
		return snapshot(state, false, "오늘 접속 보상은 이미 받았어요. 내일 또 만나요!")
	end
	if state.Busy then
		return snapshot(state, false, "처리 중이에요.")
	end
	state.Busy = true
	local record = state.Record
	local streak = nextStreak(record)
	local newRecord: Record = { LastDay = today(), Streak = streak, Total = record.Total + 1 }

	-- 저장이 되는 환경이면 먼저 저장(UpdateAsync로 중복 수령 방지)한 뒤 지급
	local ds = store
	if ds and state.Persistent then
		local okSave, err = pcall(function()
			ds:UpdateAsync(key(player), function(old: any)
				local current = sanitize(old)
				if current.LastDay == today() then
					return nil -- 다른 서버에서 이미 받음: 저장 취소
				end
				return newRecord
			end)
		end)
		if not okSave then
			warn("[AttendanceService] 출석 저장 실패: " .. tostring(err))
		end
	end

	state.Record = newRecord
	state.Claimable = false
	local reward = A.Days[cycleDay(streak)]
	EconomyService.AddCoins(player, reward.Coins)
	EconomyService.AddTickets(player, reward.Tickets)

	local milestone = nil
	for _, m in A.Milestones do
		if m.Total == newRecord.Total then
			milestone = m
			EconomyService.AddCoins(player, m.Coins)
			EconomyService.AddTickets(player, m.Tickets)
		end
	end
	state.Busy = false

	local msg = ("%d일차 접속 보상! 코인 %d%s"):format(
		cycleDay(streak),
		reward.Coins,
		if reward.Tickets > 0 then (" · 뽑기권 %d장"):format(reward.Tickets) else ""
	)
	if milestone then
		msg ..= (" + 누적 %d일 보너스!"):format(milestone.Total)
	end
	return snapshot(state, true, msg, milestone)
end

-- ============================================================
-- Public API
-- ============================================================

function AttendanceService.Init()
	if started then
		return
	end
	started = true
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(A.DataStoreName)
	end)
	if ok then
		store = result
	else
		warn("[AttendanceService] DataStore를 쓸 수 없어 접속 보상을 세션 단위로 운영합니다.")
	end

	Remotes.GetFunction(Remotes.Functions.Attendance).OnServerInvoke = function(player: Player, action: any)
		local state = states[player]
		if not state or not state.Loaded then
			return { Ok = false, Loaded = false, Message = "출석 정보를 불러오는 중이에요." }
		end
		if action == "Claim" then
			return claim(player, state)
		end
		return snapshot(state, true, nil)
	end

	Players.PlayerAdded:Connect(function(player)
		task.spawn(load, player)
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(load, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		states[player] = nil
	end)
end

-- 프로필/치장 해금용 (총 출석일, 연속 출석)
function AttendanceService.GetInfo(player: Player): any
	local state = states[player]
	if not state then
		return { Total = 0, Streak = 0 }
	end
	return { Total = state.Record.Total, Streak = state.Record.Streak }
end

return AttendanceService
