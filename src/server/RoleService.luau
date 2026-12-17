--!strict
-- src/server/RoleService.luau
-- 역할(시청자 / 플레이어) · 방송 채널(혼성 / 남자 / 여자) · 참가 대기 큐 (서버 권위).
--  - 역할은 착석 여부로 정한다: 좌석에 앉아 있으면 "Player"(BJ), 아니면 "Viewer". (Player Attribute Config.Role.Attribute)
--  - 좌석 배치도 UI(RoleSelectUI)의 요청을 Remotes.Functions.SeatRequest로 받는다:
--      Claim(번호) / Quick(첫 빈 좌석) / Viewer(시청자 전환) / SetChannel / QueueJoin / QueueLeave / AcceptOffer / DeclineOffer / Get
--  - 참가 대기: 좌석이 꽉 찼을 때 줄을 선다. 빈 좌석이 생기면 1순위에게 Remotes.QueueOffer로 자리를 제안하고
--    Config.Seats.ReserveSeconds 동안 그 자리를 예약해 둔다. 수락하면 바로 착석(플레이어 전환), 거절·시간 초과면 다음 순번.
--  - 채널은 같은 서버·같은 스튜디오 안의 태그다. 채널별 인원은 ReplicatedStorage Attribute(JSON)로 공개한다.

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local SeatService = require(script.Parent.SeatService)

local RoleService = {}

type Offer = { Player: Player, Number: number, ExpiresAt: number }

local RoleCfg = Config.Role
local started = false
local queue: { Player } = {}
local offer: Offer? = nil
local lastRequestAt: { [Player]: number } = {}
local lastChannelAt: { [Player]: number } = {}
local notifyRemote: RemoteEvent
local offerRemote: RemoteEvent

local function notify(player: Player, text: string)
	notifyRemote:FireClient(player, text)
end

local function isChannel(id: string): boolean
	for _, ch in Config.Channels.List do
		if ch.Id == id then
			return true
		end
	end
	return false
end

local function channelLabel(id: string): string
	for _, ch in Config.Channels.List do
		if ch.Id == id then
			return ch.Label
		end
	end
	return id
end

local function getChannel(player: Player): string
	local value = player:GetAttribute(Config.Channels.Attribute)
	return if typeof(value) == "string" and isChannel(value) then value else Config.Channels.Default
end

local function publishChannelCounts()
	local counts: { [string]: number } = {}
	for _, ch in Config.Channels.List do
		counts[ch.Id] = 0
	end
	for _, player in Players:GetPlayers() do
		local id = getChannel(player)
		counts[id] = (counts[id] or 0) + 1
	end
	ReplicatedStorage:SetAttribute(Config.Broadcast.Attributes.ChannelCounts, HttpService:JSONEncode(counts))
end

-- ============================================================
-- 참가 대기 큐
-- ============================================================

local function refreshQueueAttributes()
	for _, player in Players:GetPlayers() do
		local idx = table.find(queue, player) or 0
		if player:GetAttribute(RoleCfg.QueueAttribute) ~= idx then
			player:SetAttribute(RoleCfg.QueueAttribute, idx)
		end
	end
end

local function removeFromQueue(player: Player)
	local idx = table.find(queue, player)
	if idx then
		table.remove(queue, idx)
		refreshQueueAttributes()
	end
end

local function clearOffer(reason: string?)
	local current = offer
	if not current then
		return
	end
	offer = nil
	SeatService.Reserve(current.Number, nil, 0)
	if current.Player.Parent ~= nil then
		current.Player:SetAttribute(RoleCfg.OfferAttribute, 0)
		if reason then
			notify(current.Player, reason)
		end
	end
end

-- 빈 좌석이 있고 제안 중이 아니면 대기 1순위에게 자리를 제안한다.
local function processQueue()
	local current = offer
	if current then
		if os.clock() < current.ExpiresAt and current.Player.Parent ~= nil and SeatService.IsSeatFree(current.Number) then
			return
		end
		-- 시간 초과 / 퇴장 / 그 사이 누가 앉음: 1순위를 줄에서 빼고 다음으로
		local timedOut = os.clock() >= current.ExpiresAt
		removeFromQueue(current.Player)
		clearOffer(if timedOut then "좌석 제안 시간이 지나 대기열에서 빠졌어요. 다시 [참가 대기]를 눌러 주세요." else nil)
	end

	-- 이미 앉아 있거나 나간 사람은 정리
	for i = #queue, 1, -1 do
		local p = queue[i]
		if p.Parent == nil or SeatService.GetSeatNumber(p) ~= nil then
			table.remove(queue, i)
		end
	end
	refreshQueueAttributes()

	local head = queue[1]
	if not head then
		return
	end
	local free = SeatService.GetFreeSeatNumbers(head)
	local number = free[1]
	if number == nil then
		return
	end
	local seconds = Config.Seats.ReserveSeconds
	offer = { Player = head, Number = number, ExpiresAt = os.clock() + seconds }
	SeatService.Reserve(number, head, seconds)
	head:SetAttribute(RoleCfg.OfferAttribute, number)
	offerRemote:FireClient(head, number, seconds)
end

-- ============================================================
-- 요청 처리
-- ============================================================

local function response(player: Player, ok: boolean, message: string?): any
	return {
		Ok = ok,
		Message = message,
		Role = player:GetAttribute(RoleCfg.Attribute) or "Viewer",
		Channel = getChannel(player),
		Queue = table.find(queue, player) or 0,
		Seat = SeatService.GetSeatNumber(player),
	}
end

local function moveToViewerStand(player: Player)
	local character = player.Character
	if character then
		task.delay(0.15, function()
			if character.Parent then
				character:PivotTo(RoleCfg.ViewerStandCFrame)
			end
		end)
	end
end

local function claim(player: Player, number: number): any
	local ok, message = SeatService.ClaimByNumber(player, number)
	if ok then
		removeFromQueue(player)
		local current = offer
		if current and current.Player == player then
			offer = nil
			player:SetAttribute(RoleCfg.OfferAttribute, 0)
		end
	end
	return response(player, ok, message or (if ok then "착석 완료! 플레이어(BJ)로 출연해요." else nil))
end

local function onInvoke(player: Player, action: any, arg: any): any
	if typeof(action) ~= "string" then
		return response(player, false, "잘못된 요청이에요.")
	end
	if action == "Get" then
		return response(player, true, nil)
	end
	local now = os.clock()
	if now - (lastRequestAt[player] or 0) < RoleCfg.RequestCooldown then
		return response(player, false, "조금 천천히 눌러 주세요.")
	end
	lastRequestAt[player] = now

	if action == "Claim" then
		local number = tonumber(arg)
		if not number then
			return response(player, false, "좌석 번호가 잘못됐어요.")
		end
		return claim(player, math.floor(number))
	elseif action == "Quick" then
		if SeatService.GetSeatNumber(player) ~= nil then
			return response(player, false, "이미 출연 중이에요.")
		end
		local free = SeatService.GetFreeSeatNumbers(player)
		if #free == 0 then
			if not table.find(queue, player) then
				table.insert(queue, player)
				refreshQueueAttributes()
			end
			return response(player, false, ("빈 좌석이 없어 참가 대기에 등록했어요. (현재 대기 %d번째)"):format(table.find(queue, player) or 0))
		end
		return claim(player, free[1])
	elseif action == "Viewer" then
		removeFromQueue(player)
		local current = offer
		if current and current.Player == player then
			clearOffer(nil)
		end
		local left = SeatService.Leave(player)
		player:SetAttribute(RoleCfg.Attribute, "Viewer")
		if left then
			moveToViewerStand(player)
		end
		task.defer(processQueue)
		return response(player, true, "시청자 모드로 전환했어요. 관전·채팅·선물로 방송에 참여해 보세요!")
	elseif action == "SetChannel" then
		if typeof(arg) ~= "string" or not isChannel(arg) then
			return response(player, false, "없는 채널이에요.")
		end
		if now - (lastChannelAt[player] or 0) < Config.Channels.ChangeCooldown then
			return response(player, false, "채널 전환은 잠시 후 다시 해 주세요.")
		end
		lastChannelAt[player] = now
		player:SetAttribute(Config.Channels.Attribute, arg)
		publishChannelCounts()
		return response(player, true, ("[%s] 채널로 전환했어요."):format(channelLabel(arg)))
	elseif action == "QueueJoin" then
		if SeatService.GetSeatNumber(player) ~= nil then
			return response(player, false, "이미 출연 중이에요.")
		end
		if not table.find(queue, player) then
			table.insert(queue, player)
			refreshQueueAttributes()
		end
		task.defer(processQueue)
		return response(player, true, ("참가 대기 등록! 현재 대기 %d번째"):format(table.find(queue, player) or 0))
	elseif action == "QueueLeave" then
		local current = offer
		if current and current.Player == player then
			clearOffer(nil)
		end
		removeFromQueue(player)
		task.defer(processQueue)
		return response(player, true, "참가 대기를 취소했어요.")
	elseif action == "AcceptOffer" then
		local current = offer
		if not current or current.Player ~= player then
			return response(player, false, "제안받은 좌석이 없어요.")
		end
		return claim(player, current.Number)
	elseif action == "DeclineOffer" then
		local current = offer
		if current and current.Player == player then
			removeFromQueue(player)
			clearOffer("좌석 제안을 넘겼어요. 대기열에서 빠졌어요.")
			task.defer(processQueue)
		end
		return response(player, true, nil)
	end
	return response(player, false, "잘못된 요청이에요.")
end

-- ============================================================
-- 시청자 캐릭터 숨김 (시청자는 모니터로 방송을 보는 사람: 무대·객석에 아바타가 보이면 안 된다)
--  Viewer: 모든 파트·데칼 Transparency = 1 (원래 값은 Attribute로 보관), 이름표 숨김, 시청자 대기 구역(ViewerStandCFrame)으로 이동
--  Player(BJ): 원래 Transparency로 되돌리고 이름표를 다시 보인다
-- ============================================================

local hideConns: { [Player]: RBXScriptConnection } = {}
local HIDE_ATTR = RoleCfg.HiddenTransparencyAttribute

local function hideInstance(d: Instance)
	if d:IsA("BasePart") or d:IsA("Decal") then
		if d:GetAttribute(HIDE_ATTR) == nil then
			d:SetAttribute(HIDE_ATTR, d.Transparency)
		end
		d.Transparency = 1
	end
end

local function showInstance(d: Instance)
	if d:IsA("BasePart") or d:IsA("Decal") then
		local original = d:GetAttribute(HIDE_ATTR)
		if typeof(original) == "number" then
			d.Transparency = original
			d:SetAttribute(HIDE_ATTR, nil)
		end
	end
end

local function applyViewerVisibility(player: Player)
	if not RoleCfg.HideViewerCharacter then
		return
	end
	local character = player.Character
	local old = hideConns[player]
	if old then
		old:Disconnect()
		hideConns[player] = nil
	end
	if not character then
		return
	end
	local hidden = player:GetAttribute(RoleCfg.Attribute) ~= "Player"
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if hidden then
		for _, d in character:GetDescendants() do
			hideInstance(d)
		end
		-- 외형이 늦게 로딩되거나 액세서리가 새로 붙어도 계속 숨긴다
		hideConns[player] = character.DescendantAdded:Connect(hideInstance)
		if humanoid then
			humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		end
		-- 무대·좌석 근처에 서 있지 않게 시청자 대기 구역(카메라 존 뒤)으로 격리
		task.delay(0.15, function()
			if character.Parent and player:GetAttribute(RoleCfg.Attribute) ~= "Player" then
				character:PivotTo(RoleCfg.ViewerStandCFrame)
			end
		end)
	else
		for _, d in character:GetDescendants() do
			showInstance(d)
		end
		if humanoid then
			humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.Viewer
		end
	end
end

local function setupPlayer(player: Player)
	player:GetAttributeChangedSignal(RoleCfg.Attribute):Connect(function()
		applyViewerVisibility(player)
	end)
	player.CharacterAdded:Connect(function()
		task.defer(applyViewerVisibility, player)
	end)
	if player.Character then
		task.defer(applyViewerVisibility, player)
	end
	player:SetAttribute(RoleCfg.Attribute, "Viewer")
	player:SetAttribute(RoleCfg.QueueAttribute, 0)
	player:SetAttribute(RoleCfg.OfferAttribute, 0)
	if player:GetAttribute(Config.Channels.Attribute) == nil then
		player:SetAttribute(Config.Channels.Attribute, Config.Channels.Default)
	end
	publishChannelCounts()
end

-- ============================================================
-- Public API
-- ============================================================

function RoleService.Init()
	if started then
		return
	end
	started = true
	notifyRemote = Remotes.GetEvent(Remotes.Names.Notify)
	offerRemote = Remotes.GetEvent(Remotes.Names.QueueOffer)
	Remotes.GetFunction(Remotes.Functions.SeatRequest).OnServerInvoke = onInvoke

	SeatService.SeatedChanged:Connect(function(player: Player, seated: boolean)
		if player.Parent == nil then
			return
		end
		-- (2026-12-18) 자리에서 일어났다고(점프·대표석 스틸) 시청자로 바꾸지 않는다: 시청자 전환은 캐릭터를 숨기고
		-- 시청자 구역으로 옮기므로, 점프로 일어날 때마다 내 캐릭터가 사라졌다. 시청자 전환은 [시청자] 버튼("Viewer")만 한다.
		if seated then
			player:SetAttribute(RoleCfg.Attribute, "Player")
			removeFromQueue(player)
		end
	end)
	-- 자리가 비면 바로 대기 1순위에게 제안
	SeatService.SeatOwnerChanged:Connect(function(_seatId: string, owner: Player?)
		if owner == nil then
			task.defer(processQueue)
		end
	end)

	Players.PlayerAdded:Connect(setupPlayer)
	for _, player in Players:GetPlayers() do
		setupPlayer(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		local hideConn = hideConns[player]
		if hideConn then
			hideConn:Disconnect()
			hideConns[player] = nil
		end
		lastRequestAt[player] = nil
		lastChannelAt[player] = nil
		local current = offer
		if current and current.Player == player then
			clearOffer(nil)
		end
		local idx = table.find(queue, player)
		if idx then
			table.remove(queue, idx)
		end
		task.defer(function()
			refreshQueueAttributes()
			publishChannelCounts()
			processQueue()
		end)
	end)

	-- 제안 시간 초과·놓친 빈자리 확인
	task.spawn(function()
		while true do
			task.wait(1)
			processQueue()
		end
	end)
end

-- 대표석에서 밀려났는데 빈 멤버석이 없을 때: 참가 대기 1순위로 넣는다 (자리가 나면 가장 먼저 제안)
function RoleService.EnqueueFront(player: Player)
	removeFromQueue(player)
	table.insert(queue, 1, player)
	refreshQueueAttributes()
	task.defer(processQueue)
end

function RoleService.GetChannel(player: Player): string
	return getChannel(player)
end

return RoleService
