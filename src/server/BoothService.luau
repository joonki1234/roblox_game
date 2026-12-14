--!strict
-- src/server/BoothService.luau
-- 단일 MainBooth 점유/스틸(서버 권위).
--  - 빈 부스: ProximityPrompt(E) 또는 Seat 접촉으로 착석 -> 메인 스트리머
--  - 점유 중: 보호 시간이 지나면 도전자가 스틸 가능
--      * 도전자 누적 별풍선 > 주인 누적 별풍선 이면 무료 스틸(후원 격차 조건)
--      * 아니면 Config.Booth.StealCoinCost 코인 소모
--  - 주인이 일어나거나 죽거나 나가면 부스는 빈 상태로 돌아간다.
-- 부스 상단 BillboardGui에 메인 스트리머 이름·직급·누적 별풍선을 표시한다.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local EconomyService = require(script.Parent.EconomyService)
local ExcelBoardService = require(script.Parent.ExcelBoardService)

local BoothService = {}

local seat: Seat
local prompt: ProximityPrompt
local notifyRemote: RemoteEvent

local nameLabel: TextLabel
local tierLabel: TextLabel
local balloonLabel: TextLabel

local owner: Player? = nil
local ownerSince = 0 -- os.clock() 기준 착석 시각 (보호 시간 계산)
local pendingSitUntil = 0 -- Seat:Sit 직후 Occupant가 잠시 비는 구간을 무시하기 위한 마감 시각
local challengeReadyAt: { [Player]: number } = {}
local ownerConnections: { RBXScriptConnection } = {}

-- ============================================================
-- 부스 부품 (없으면 자동 생성: Fallback Geometry)
-- ============================================================

local function ensureSeat(boothPart: BasePart): Seat
	local existing = boothPart:FindFirstChildWhichIsA("Seat", true)
	if existing then
		return existing
	end

	local newSeat = Instance.new("Seat")
	newSeat.Name = "Seat"
	newSeat.Size = Vector3.new(2, 1, 2)
	local topCenter = boothPart.CFrame * CFrame.new(0, boothPart.Size.Y / 2 + 0.5, 0)
	-- 스트리머가 ExcelBoard(-Z)를 등지고 관객(+Z) 쪽을 바라보게 배치
	newSeat.CFrame = CFrame.lookAt(topCenter.Position, topCenter.Position + Vector3.new(0, 0, 1))
	newSeat.Color = Color3.fromRGB(40, 40, 40)
	newSeat.Anchored = true
	newSeat.Parent = boothPart
	return newSeat
end

local function ensurePrompt(boothPart: BasePart): ProximityPrompt
	local existing = boothPart:FindFirstChild("BoothPrompt")
	if existing and existing:IsA("ProximityPrompt") then
		return existing
	end

	local newPrompt = Instance.new("ProximityPrompt")
	newPrompt.Name = "BoothPrompt"
	newPrompt.KeyboardKeyCode = Enum.KeyCode.E
	newPrompt.ObjectText = "메인 부스"
	newPrompt.HoldDuration = 0.3
	newPrompt.MaxActivationDistance = Config.Booth.PromptDistance
	newPrompt.RequiresLineOfSight = false
	newPrompt.Parent = boothPart
	return newPrompt
end

local function createLabel(name: string, order: number, heightScale: number, parent: Frame): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.LayoutOrder = order
	label.Size = UDim2.fromScale(1, heightScale)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.SourceSansBold
	label.TextScaled = true
	label.TextColor3 = Config.Booth.BillboardTextColor
	label.Text = ""
	label.Parent = parent
	return label
end

local function ensureBillboard(boothPart: BasePart)
	-- 플레이스에 저장된 기존 빌보드는 라벨 참조가 없으므로 다시 만든다.
	local existing = boothPart:FindFirstChild("BoothBillboard")
	if existing then
		existing:Destroy()
	end

	local gui = Instance.new("BillboardGui")
	gui.Name = "BoothBillboard"
	gui.Size = UDim2.fromScale(Config.Booth.BillboardSize.X, Config.Booth.BillboardSize.Y)
	gui.StudsOffset = Config.Booth.BillboardOffset
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.Parent = boothPart

	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.Size = UDim2.fromScale(1, 1)
	panel.BackgroundColor3 = Config.Booth.BillboardColor
	panel.BackgroundTransparency = 0.1
	panel.Parent = gui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.15, 0)
	corner.Parent = panel

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(255, 255, 255)
	stroke.Thickness = 2
	stroke.Parent = panel

	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0.06, 0)
	padding.PaddingBottom = UDim.new(0.06, 0)
	padding.PaddingLeft = UDim.new(0.04, 0)
	padding.PaddingRight = UDim.new(0.04, 0)
	padding.Parent = panel

	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = panel

	nameLabel = createLabel("StreamerName", 1, 0.44, panel)
	tierLabel = createLabel("Tier", 2, 0.28, panel)
	balloonLabel = createLabel("Balloons", 3, 0.28, panel)
end

-- ============================================================
-- 표시 갱신
-- ============================================================

local function notify(player: Player, text: string)
	notifyRemote:FireClient(player, text)
end

local function notifyAll(text: string)
	notifyRemote:FireAllClients(text)
end

local function refreshBillboard()
	local current = owner
	if current then
		local tier = current:GetAttribute("Tier")
		nameLabel.Text = current.DisplayName
		tierLabel.Text = ("직급: %s"):format(if typeof(tier) == "string" then tier else "-")
		balloonLabel.Text = ("별풍선 %d개"):format(EconomyService.GetBalloons(current))
	else
		nameLabel.Text = Config.Booth.EmptyName
		tierLabel.Text = Config.Booth.EmptyHint
		balloonLabel.Text = ""
	end
end

local function refreshPrompt()
	if owner then
		prompt.ActionText = ("스틸 도전 (%d코인 / 별풍선 앞서면 무료)"):format(Config.Booth.StealCoinCost)
	else
		prompt.ActionText = "착석"
	end
end

-- ============================================================
-- 점유 상태 전환
-- ============================================================

local function disconnectOwner()
	for _, conn in ownerConnections do
		conn:Disconnect()
	end
	table.clear(ownerConnections)
end

local function getHumanoid(player: Player): Humanoid?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.Health > 0 then
		return humanoid
	end
	return nil
end

local function ejectOccupant()
	local occupant = seat.Occupant
	local weld = seat:FindFirstChild("SeatWeld")
	if weld then
		weld:Destroy()
	end
	if occupant then
		occupant.Sit = false
		occupant.Jump = true
	end
end

local function releaseOwner(reason: string?)
	local previous = owner
	if not previous then
		return
	end

	owner = nil
	pendingSitUntil = 0
	disconnectOwner()
	ExcelBoardService.SetPlayerStatus(previous, Config.Leaderboard.DefaultStatus)
	refreshBillboard()
	refreshPrompt()

	if reason then
		notifyAll(reason)
	end
end

-- player를 새 주인으로 지정하고 좌석에 앉힌다. 기존 주인은 일으켜 세운다(스틸).
local function seatOwner(player: Player): boolean
	local humanoid = getHumanoid(player)
	if not humanoid then
		notify(player, "캐릭터가 준비되지 않아 착석할 수 없어요.")
		return false
	end

	local previous = owner
	if previous then
		disconnectOwner()
		ExcelBoardService.SetPlayerStatus(previous, Config.Leaderboard.DefaultStatus)
		-- 스틸당한 직전 주인도 곧바로 되찾지 못하게 쿨타임 부여
		challengeReadyAt[previous] = os.clock() + Config.Booth.ChallengeCooldown
	end

	owner = player
	ownerSince = os.clock()

	-- 빈 좌석을 직접 밟아 이미 앉아 있는 경우가 아니면, 기존 착석자를 내리고 새 주인을 앉힌다.
	if seat.Occupant ~= humanoid then
		pendingSitUntil = os.clock() + Config.Booth.SitTimeout
		ejectOccupant()
		seat:Sit(humanoid)
	else
		pendingSitUntil = 0
	end

	ExcelBoardService.SetPlayerStatus(player, Config.Booth.OwnerStatus)

	-- 주인 스탯/직급이 바뀌면 빌보드 갱신
	local stats = player:FindFirstChild("leaderstats")
	local balloonStat = stats and stats:FindFirstChild(Config.Leaderboard.StatName)
	if balloonStat and balloonStat:IsA("NumberValue") then
		table.insert(ownerConnections, balloonStat.Changed:Connect(refreshBillboard))
	end
	table.insert(ownerConnections, player:GetAttributeChangedSignal("Tier"):Connect(refreshBillboard))

	refreshBillboard()
	refreshPrompt()

	-- 일정 시간 안에 실제로 앉지 못했다면(캐릭터 소실 등) 부스를 비운다.
	task.delay(Config.Booth.SitTimeout, function()
		if owner == player then
			local h = getHumanoid(player)
			if not h or seat.Occupant ~= h then
				releaseOwner(("%s님이 자리를 비워 메인 부스가 비었어요."):format(player.DisplayName))
			end
		end
	end)

	return true
end

-- ============================================================
-- 상호작용 처리
-- ============================================================

local function tryClaim(player: Player)
	if seatOwner(player) then
		notifyAll(("%s님이 메인 부스에 착석했어요!"):format(player.DisplayName))
	end
end

local function trySteal(challenger: Player, current: Player)
	local now = os.clock()

	local readyAt = challengeReadyAt[challenger]
	if readyAt and now < readyAt then
		notify(challenger, ("도전 쿨타임 %.0f초 남았어요."):format(readyAt - now))
		return
	end

	local protectLeft = (ownerSince + Config.Booth.ProtectSeconds) - now
	if protectLeft > 0 then
		notify(challenger, ("%s님은 보호 중이에요. %.0f초 뒤 도전 가능!"):format(current.DisplayName, protectLeft))
		return
	end

	if not getHumanoid(challenger) then
		notify(challenger, "캐릭터가 준비되지 않아 도전할 수 없어요.")
		return
	end

	-- 비용 판정: 후원 격차(누적 별풍선 앞섬)면 무료, 아니면 코인 소모
	local free = Config.Booth.FreeStealOnBalloonLead
		and EconomyService.GetBalloons(challenger) > EconomyService.GetBalloons(current)
	if not free and not EconomyService.TrySpendCoins(challenger, Config.Booth.StealCoinCost) then
		notify(challenger, ("코인이 부족해요. 스틸에는 %d코인이 필요해요."):format(Config.Booth.StealCoinCost))
		challengeReadyAt[challenger] = now + 1 -- 연타 스팸만 짧게 막는다
		return
	end

	challengeReadyAt[challenger] = now + Config.Booth.ChallengeCooldown

	if seatOwner(challenger) then
		local how = if free then "별풍선 격차로" else ("%d코인으로"):format(Config.Booth.StealCoinCost)
		notifyAll(("%s님이 %s %s님의 메인 부스를 스틸했어요!"):format(challenger.DisplayName, how, current.DisplayName))
	elseif not free then
		-- 착석 자체가 실패하면 코인을 돌려준다.
		EconomyService.AddCoins(challenger, Config.Booth.StealCoinCost)
	end
end

local function onPromptTriggered(player: Player)
	local current = owner
	if current == nil then
		tryClaim(player)
	elseif current == player then
		notify(player, "이미 메인 스트리머예요. 점프하면 부스에서 내려와요.")
	else
		trySteal(player, current)
	end
end

-- Seat를 직접 밟아 앉거나 내려오는 경우도 서버 상태와 맞춘다.
local function onOccupantChanged()
	local occupant = seat.Occupant
	if occupant then
		local player = Players:GetPlayerFromCharacter(occupant.Parent :: any)
		if player and player == owner then
			pendingSitUntil = 0
			return
		end
		if owner == nil and player then
			-- 빈 부스를 직접 밟아 앉은 경우: 착석으로 인정
			tryClaim(player)
			return
		end
		-- 권한 없는 착석(점유 중인 부스를 밟음 / NPC 등)은 즉시 내린다.
		ejectOccupant()
		return
	end

	-- 좌석이 비었음: 스틸 전환 중(새 주인이 앉기 직전)이면 무시
	if owner and os.clock() >= pendingSitUntil then
		releaseOwner(("%s님이 메인 부스에서 내려왔어요."):format(owner.DisplayName))
	end
end

-- ============================================================
-- Public API
-- ============================================================

function BoothService.GetOwner(): Player?
	return owner
end

function BoothService.Init(boothPart: BasePart)
	notifyRemote = Remotes.GetEvent(Remotes.Names.Notify)

	seat = ensureSeat(boothPart)
	prompt = ensurePrompt(boothPart)
	ensureBillboard(boothPart)

	prompt.Triggered:Connect(onPromptTriggered)
	seat:GetPropertyChangedSignal("Occupant"):Connect(onOccupantChanged)

	Players.PlayerRemoving:Connect(function(player)
		challengeReadyAt[player] = nil
		if owner == player then
			releaseOwner(("%s님이 퇴장해 메인 부스가 비었어요."):format(player.DisplayName))
		end
	end)

	refreshBillboard()
	refreshPrompt()
end

return BoothService
