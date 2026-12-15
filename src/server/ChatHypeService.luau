--!strict
-- src/server/ChatHypeService.luau
-- 채팅 참여도 & 스튜디오 텐션 (서버 권위).
--  - Player.Chatted(서버)는 TextChatService에서도 발생한다. 도배·같은 문구 반복은 참여도로 인정하지 않는다.
--  - 인정된 채팅 1개 = 개인 참여도 포인트(시청자 후원 재원) + 스튜디오 텐션 상승
--  - 텐션은 시간이 지나면 조금씩 식고, 가득 차면 SigTurnService가 "텐션 폭발" 시그 턴을 연다.
-- 텐션 값은 ReplicatedStorage Attribute로도 노출해 이후 HUD가 읽을 수 있게 한다.
-- (3단계) 채팅한 사람의 장착 시그 등급 TensionMultiplier만큼 텐션이 더 빨리 찬다. 댄스 틱 텐션은 AddTension으로 들어온다.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local SigGachaService = require(script.Parent.SigGachaService)

local ChatHypeService = {}

type ChatState = {
	LastCountedAt: number,
	LastText: string,
	LastTextAt: number,
	Points: number,
}

local states: { [Player]: ChatState } = {}
local tension = 0
local started = false

local chatCounted = Instance.new("BindableEvent")
-- (player: Player) 참여도로 인정된 채팅이 들어왔을 때 발생 (시그 턴 호응 집계용)
ChatHypeService.ChatCounted = chatCounted.Event

local tensionChanged = Instance.new("BindableEvent")
-- (tension: number, max: number)
ChatHypeService.TensionChanged = tensionChanged.Event

local function setTension(value: number)
	local clamped = math.clamp(value, 0, Config.Hype.TensionMax)
	if clamped == tension then
		return
	end
	tension = clamped
	ReplicatedStorage:SetAttribute(Config.Hype.TensionAttributeName, math.floor(tension))
	tensionChanged:Fire(tension, Config.Hype.TensionMax)
end

local function normalize(text: string): string
	return (string.lower(text):gsub("%s+", ""))
end

local function onChatted(player: Player, message: string)
	local state = states[player]
	if not state then
		return
	end
	-- 대표에게 음소거된 멤버의 채팅은 참여도로 인정하지 않는다 (MicService가 전송 자체도 막는다)
	if player:GetAttribute(Config.Mic.MutedAttribute) == true then
		return
	end
	-- 시스템 명령(/e dance 등)은 참여도에서 제외
	if string.sub(message, 1, 1) == "/" or #normalize(message) == 0 then
		return
	end

	local now = os.clock()
	if now - state.LastCountedAt < Config.Hype.MinChatInterval then
		return
	end
	local key = normalize(message)
	if key == state.LastText and now - state.LastTextAt < Config.Hype.RepeatWindow then
		return
	end

	state.LastCountedAt = now
	state.LastText = key
	state.LastTextAt = now
	state.Points = math.min(state.Points + Config.Hype.ChatPointsPerMessage, Config.Hype.MaxStoredPoints)

	setTension(tension + Config.Hype.TensionPerChat * SigGachaService.GetPerks(player).TensionMultiplier)
	chatCounted:Fire(player)
end

local function setupPlayer(player: Player)
	if states[player] then
		return
	end
	states[player] = { LastCountedAt = 0, LastText = "", LastTextAt = 0, Points = 0 }
	player.Chatted:Connect(function(message)
		onChatted(player, message)
	end)
end

-- ============================================================
-- Public API
-- ============================================================

function ChatHypeService.Init()
	if started then
		return
	end
	started = true

	ReplicatedStorage:SetAttribute(Config.Hype.TensionAttributeName, 0)

	Players.PlayerAdded:Connect(setupPlayer)
	Players.PlayerRemoving:Connect(function(player)
		states[player] = nil
	end)
	for _, player in Players:GetPlayers() do
		setupPlayer(player)
	end

	-- 텐션 자연 감소
	task.spawn(function()
		while true do
			local dt = task.wait(1)
			if tension > 0 then
				setTension(tension - Config.Hype.TensionDecayPerSecond * dt)
			end
		end
	end)
end

-- 아직 후원으로 바뀌지 않은 참여도 포인트를 최대 maxPoints만큼 꺼내 간다.
function ChatHypeService.TakePoints(player: Player, maxPoints: number): number
	local state = states[player]
	if not state or state.Points <= 0 then
		return 0
	end
	local taken = math.min(state.Points, maxPoints)
	state.Points -= taken
	return taken
end

-- 참여도 포인트가 남아 있는 플레이어를 많은 순으로 돌려준다.
function ChatHypeService.GetPendingPlayers(): { Player }
	local list: { Player } = {}
	for player, state in states do
		if state.Points > 0 then
			table.insert(list, player)
		end
	end
	table.sort(list, function(a, b)
		local pa, pb = states[a].Points, states[b].Points
		if pa ~= pb then
			return pa > pb
		end
		return a.UserId < b.UserId
	end)
	return list
end

-- 아이템(마이크 난입권 등)으로 참여도 포인트를 더한다. 상한은 MaxStoredPoints
function ChatHypeService.AddPoints(player: Player, amount: number)
	local state = states[player]
	if state and amount > 0 then
		state.Points = math.min(Config.Hype.MaxStoredPoints, state.Points + amount)
	end
end

function ChatHypeService.GetTension(): number
	return tension
end

function ChatHypeService.IsTensionFull(): boolean
	return tension >= Config.Hype.TensionMax
end

-- 채팅 외 경로(댄스 틱 등)로 텐션을 올린다.
function ChatHypeService.AddTension(amount: number)
	if amount > 0 then
		setTension(tension + amount)
	end
end

function ChatHypeService.SpendTension(amount: number)
	setTension(tension - amount)
end

return ChatHypeService
