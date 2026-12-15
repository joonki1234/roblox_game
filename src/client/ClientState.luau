--!strict
-- src/client/ClientState.luau
-- 클라이언트 화면 흐름 + 모듈 간 연결 허브.
--  화면 흐름: Loading(로딩) -> Attendance(접속 보상) -> Lobby(3D 로비 대기창) -> Broadcast(방송 HUD)
--  각 UI 모듈은 Changed 신호를 보고 자기 화면을 켜고 끈다.
--  모듈끼리 서로 require하지 않도록 동작을 이름으로 등록/호출한다(Register/Do). 예: Do("OpenRoleSelect")
--  서버 RemoteFunction 호출 래퍼(pcall)도 여기에 모은다.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local ClientState = {}

export type Screen = "Loading" | "Attendance" | "Lobby" | "Broadcast"

local player = Players.LocalPlayer
local current: Screen = "Loading"
local changed = Instance.new("BindableEvent")
local actions: { [string]: (...any) -> () } = {}

-- (screen: Screen, previous: Screen)
ClientState.Changed = changed.Event

function ClientState.Get(): Screen
	return current
end

function ClientState.Set(screen: Screen)
	if screen == current then
		return
	end
	local previous = current
	current = screen
	changed:Fire(screen, previous)
end

function ClientState.Register(name: string, fn: (...any) -> ())
	actions[name] = fn
end

function ClientState.Do(name: string, ...: any)
	local fn = actions[name]
	if fn then
		fn(...)
	else
		warn("[ClientState] 등록되지 않은 동작: " .. name)
	end
end

-- ============================================================
-- 서버 요청 (RemoteFunction, 실패해도 UI가 멈추지 않게 pcall)
-- ============================================================

local function invoke(fnName: string, ...: any): any
	local remote = Remotes.GetFunction(fnName)
	local args = table.pack(...)
	local ok, result = pcall(function()
		return remote:InvokeServer(table.unpack(args, 1, args.n))
	end)
	if not ok then
		return { Ok = false, Message = "서버 응답이 없어요. 잠시 후 다시 시도해 주세요." }
	end
	return result
end

function ClientState.Seat(action: string, arg: any?): any
	return invoke(Remotes.Functions.SeatRequest, action, arg)
end

function ClientState.Item(action: string, arg: any?): any
	return invoke(Remotes.Functions.ItemRequest, action, arg)
end

function ClientState.Attendance(action: string): any
	return invoke(Remotes.Functions.Attendance, action)
end

function ClientState.Physique(action: string, arg: any?): any
	return invoke(Remotes.Functions.Physique, action, arg)
end

function ClientState.Monetization(action: string, arg: any?): any
	return invoke(Remotes.Functions.Monetization, action, arg)
end

function ClientState.Profile(): any
	return invoke(Remotes.Functions.Profile, "Get")
end

-- ============================================================
-- 역할·채널 헬퍼
-- ============================================================

function ClientState.GetRole(): string
	local role = player:GetAttribute(Config.Role.Attribute)
	return if typeof(role) == "string" then role else "Viewer"
end

function ClientState.GetChannel(target: Player?): string
	local who = target or player
	local value = who:GetAttribute(Config.Channels.Attribute)
	return if typeof(value) == "string" then value else Config.Channels.Default
end

function ClientState.ChannelSpec(id: string): Config.ChannelSpec
	for _, ch in Config.Channels.List do
		if ch.Id == id then
			return ch
		end
	end
	return Config.Channels.List[1]
end

-- 방송에 들어간 뒤 HUD가 고른 출연진 필터 ("All" | 채널 Id)
ClientState.CastFilter = "All"

-- 좌석 배치판(SeatBoard)에서 지금 앉아 있는 BJ 목록. Team = "Throne" | "Left" | "Right" (자리 구역, 팀 아님), Number = 0~10
export type SeatedBJ = { Number: number, Team: string, Player: Player }
function ClientState.SeatedBJs(): { SeatedBJ }
	local list: { SeatedBJ } = {}
	local board = ReplicatedStorage:FindFirstChild(Config.Seats.BoardFolderName)
	if not board then
		return list
	end
	for _, v in board:GetChildren() do
		if v:IsA("ObjectValue") and v.Value and v.Value:IsA("Player") then
			local number = tonumber(v.Name) or 0
			local team = v:GetAttribute("Team")
			table.insert(list, {
				Number = number,
				Team = if typeof(team) == "string" then team elseif number == 0 then "Throne" elseif number <= 5 then "Left" else "Right",
				Player = v.Value,
			})
		end
	end
	table.sort(list, function(a, b)
		return a.Number < b.Number
	end)
	return list
end

return ClientState
