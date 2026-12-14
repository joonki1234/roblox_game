--!strict
-- src/server/DanceExpService.luau
-- 댄스 EXP · 콤보 · 리액션 보너스 · 댄스 레벨(Lv.1~50) (서버 권위).
--  - SigTurnService가 시그 턴 퍼포머를 DanceFloor에 세우면 BeginDance, 턴이 끝나면 EndDance를 부른다.
--  - 춤추는 동안 TickSeconds마다(퍼포머가 실제로 DanceFloor 위에 있을 때만) EXP와 스튜디오 텐션이 오르고,
--    ComboEvery초마다 콤보가 1씩 쌓여 EXP 보너스가 붙는다. 텐션 상승에는 장착 시그 TensionMultiplier가 곱해진다.
--  - 다른 플레이어의 채팅 호응(ChatHypeService.ChatCounted)마다 퍼포머에게 리액션 보너스 EXP + 콤보 +1.
--  - 누적 EXP로 레벨업하면 축하 알림 + 후원 배율 소폭 상승(GetDonationBonus) + 발밑 네온 오라(클라이언트 DanceFxUI).
--  - 모든 연출은 Remotes.DanceFx로 전체 클라이언트에 보내고, 클라이언트가 머리 위 BillboardGui 플로팅 텍스트로 재생한다.
-- 레벨·EXP는 이번 단계에서 세션 단위(서버 메모리 + Player Attribute)로만 유지한다.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local ChatHypeService = require(script.Parent.ChatHypeService)
local SigGachaService = require(script.Parent.SigGachaService)

type DanceState = {
	Combo: number,
	FloorSeconds: number, -- 이번 턴에 DanceFloor 위에서 보낸 시간 (콤보 계산용)
}

local DanceExpService = {}

local Dance = Config.DanceExp

local started = false
local floorPart: BasePart
local fxRemote: RemoteEvent
local notifyRemote: RemoteEvent
local dancers: { [Player]: DanceState } = {}

-- 레벨 L -> L+1 필요 EXP (만렙이면 0)
local function expToNext(level: number): number
	if level >= Dance.MaxLevel then
		return 0
	end
	return Dance.LevelBaseExp + Dance.LevelGrowthExp * (level - 1)
end

local function getLevel(player: Player): number
	local level = player:GetAttribute(Dance.LevelAttribute)
	return if typeof(level) == "number" then level else 1
end

local function getExp(player: Player): number
	local exp = player:GetAttribute(Dance.ExpAttribute)
	return if typeof(exp) == "number" then exp else 0
end

local function setupPlayer(player: Player)
	if player:GetAttribute(Dance.LevelAttribute) == nil then
		player:SetAttribute(Dance.LevelAttribute, 1)
		player:SetAttribute(Dance.ExpAttribute, 0)
		player:SetAttribute(Dance.ExpNextAttribute, expToNext(1))
	end
end

-- EXP 적립 + 레벨업 처리
local function addExp(player: Player, amount: number)
	if amount <= 0 or player.Parent == nil then
		return
	end
	local level = getLevel(player)
	if level >= Dance.MaxLevel then
		return
	end
	local exp = getExp(player) + amount
	local leveled = false
	while level < Dance.MaxLevel and exp >= expToNext(level) do
		exp -= expToNext(level)
		level += 1
		leveled = true
	end
	if level >= Dance.MaxLevel then
		exp = 0
	end
	player:SetAttribute(Dance.LevelAttribute, level)
	player:SetAttribute(Dance.ExpAttribute, exp)
	player:SetAttribute(Dance.ExpNextAttribute, expToNext(level))

	if leveled then
		-- 본인 화면에는 DanceFxUI가 레벨업 축하 배너(후원 배율 상승 안내 포함)를 띄운다
		fxRemote:FireAllClients({ Player = player, Kind = "LevelUp", Level = level })
		notifyRemote:FireAllClients(("🕺 %s님 댄스 Lv.%d 달성!"):format(player.DisplayName, level))
	end
end

-- 퍼포머가 DanceFloor 위(가장자리 여유 포함)에 서 있는지
local function isOnFloor(player: Player): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return false
	end
	local localPos = floorPart.CFrame:PointToObjectSpace(root.Position)
	local half = floorPart.Size / 2
	local margin = Dance.FloorMargin
	return math.abs(localPos.X) <= half.X + margin
		and math.abs(localPos.Z) <= half.Z + margin
		and localPos.Y >= -half.Y
		and localPos.Y <= half.Y + 12
end

local function comboMultiplier(combo: number): number
	return 1 + math.max(0, combo - 1) * Dance.ComboExpBonus
end

local function tick(player: Player, state: DanceState)
	if not isOnFloor(player) then
		-- 플로어를 벗어나면 콤보가 끊긴다
		state.Combo = 1
		state.FloorSeconds = 0
		return
	end
	state.FloorSeconds += Dance.TickSeconds
	local combo = math.min(Dance.MaxCombo, 1 + math.floor(state.FloorSeconds / Dance.ComboEvery))
	local comboUp = combo > state.Combo
	state.Combo = math.max(state.Combo, combo)

	local exp = math.floor(Dance.ExpPerTick * comboMultiplier(state.Combo) + 0.5)
	local tension = Dance.TensionPerTick * SigGachaService.GetPerks(player).TensionMultiplier
	ChatHypeService.AddTension(tension)
	addExp(player, exp)

	fxRemote:FireAllClients({
		Player = player,
		Kind = "Tick",
		Exp = exp,
		Tension = math.floor(tension * 10 + 0.5) / 10,
		Combo = state.Combo,
		ComboUp = comboUp,
	})
end

-- 다른 플레이어의 채팅 호응 -> 춤추는 모든 퍼포머에게 리액션 보너스
local function onChatCounted(chatter: Player)
	for performer, state in dancers do
		if performer ~= chatter and performer.Parent ~= nil then
			state.Combo = math.min(Dance.MaxCombo, state.Combo + 1)
			addExp(performer, Dance.ReactionBonusExp)
			fxRemote:FireAllClients({
				Player = performer,
				Kind = "Reaction",
				Exp = Dance.ReactionBonusExp,
				Combo = state.Combo,
			})
		end
	end
end

-- ============================================================
-- Public API
-- ============================================================

function DanceExpService.Init(danceFloor: BasePart)
	if started then
		return
	end
	started = true
	floorPart = danceFloor
	fxRemote = Remotes.GetEvent(Remotes.Names.DanceFx)
	notifyRemote = Remotes.GetEvent(Remotes.Names.Notify)

	Players.PlayerAdded:Connect(setupPlayer)
	Players.PlayerRemoving:Connect(function(player)
		dancers[player] = nil
	end)
	for _, player in Players:GetPlayers() do
		setupPlayer(player)
	end

	ChatHypeService.ChatCounted:Connect(onChatCounted)

	task.spawn(function()
		while true do
			task.wait(Dance.TickSeconds)
			for player, state in dancers do
				if player.Parent ~= nil then
					tick(player, state)
				end
			end
		end
	end)
end

-- 시그 턴 시작 (퍼포머가 DanceFloor에 선 뒤)
function DanceExpService.BeginDance(player: Player)
	dancers[player] = { Combo = 1, FloorSeconds = 0 }
end

function DanceExpService.EndDance(player: Player)
	dancers[player] = nil
end

function DanceExpService.GetLevel(player: Player): number
	return getLevel(player)
end

-- 댄스 레벨 후원 보너스 배율 (Lv.1 = 1.0, 레벨당 +DonationBonusPerLevel)
function DanceExpService.GetDonationBonus(player: Player): number
	return 1 + (getLevel(player) - 1) * Dance.DonationBonusPerLevel
end

return DanceExpService
