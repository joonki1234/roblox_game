--!strict
-- src/server/SeatService.luau
-- 스튜디오 좌석 점유(서버 권위). 2단계 BoothService(단일 MainBooth)를 대체한다.
--  - CenterThrone(대표석) 1석 + LeftWingTable/RightWingTable 각 Config.Seats.WingSeatCount석
--  - 빈 좌석: ProximityPrompt(E) 또는 Seat 접촉으로 착석. 한 플레이어는 한 좌석만.
--  - 대표석만 도전(스틸) 가능: 2단계 메인 부스 스틸 규칙(보호 시간, 쿨타임, 별풍선 앞서면 무료/아니면 코인)을 그대로 유지
--  - 시그 턴 중인 착석자는 자리를 "예약(Away)" 상태로 비워 두고 DanceFloor로 나간다. 턴이 끝나면 다시 앉힌다.
--  - 주인이 일어나거나 죽거나 나가면 좌석은 빈 상태로 돌아간다.
--  - (진행 모드) 대표석 주인이 핸드 마이크(Config.Mic.HandMicToolName)를 손에 든 채 일어나면 자리를 비우지 않고
--    "진행 중" 예약 상태가 된다. 다시 E 또는 좌석을 밟아 복귀하고, Config.Mic.HostingMaxSeconds가 지나면 비워진다.
-- 대표석 위 BillboardGui에 대표 이름·직급·누적 별풍선을 표시한다.
-- (3단계) 대표석 주인의 장착 시그가 Epic 이상이면 "대표석 방어": 보호 시간 추가 + 코인 스틸 비용 배율(Config.SigPerks).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local EconomyService = require(script.Parent.EconomyService)
local ExcelBoardService = require(script.Parent.ExcelBoardService)
local SigGachaService = require(script.Parent.SigGachaService)

local SeatService = {}

export type SeatKind = "Throne" | "Wing"

type SeatRecord = {
	Id: string,
	Kind: SeatKind,
	Order: number, -- 시그 턴 순서 (대표석 1번, 이후 좌->우 날개)
	Seat: Seat,
	Prompt: ProximityPrompt,
	Owner: Player?,
	OwnerSince: number,
	PendingSitUntil: number, -- Seat:Sit 직후 Occupant가 잠시 비는 구간을 무시하기 위한 마감 시각
	Away: boolean, -- 시그 턴/진행 모드로 자리를 비운 상태(좌석 예약 유지)
	Hosting: boolean, -- 대표가 핸드 마이크를 들고 앞으로 나가 진행 중(Away의 한 종류)
	HostingToken: number,
	TablePart: BasePart, -- 좌석이 붙은 책상(대표석 책상 / 날개 테이블)
	LocalX: number, -- 책상 로컬 X 위치 (마이크·명패 배치용)
	Connections: { RBXScriptConnection },
}

export type SeatInfo = {
	Id: string,
	Kind: SeatKind,
	Order: number,
	Seat: Seat,
	TablePart: BasePart,
	LocalX: number,
	Owner: Player?,
	Away: boolean,
}

local seats: { SeatRecord } = {}
local seatOf: { [Player]: SeatRecord } = {}
local challengeReadyAt: { [Player]: number } = {}
local notifyRemote: RemoteEvent
local throne: SeatRecord? = nil

local nameLabel: TextLabel? = nil
local tierLabel: TextLabel? = nil
local balloonLabel: TextLabel? = nil

local seatedChanged = Instance.new("BindableEvent")
-- (player: Player, seated: boolean) 좌석 착석/해제 시 발생
SeatService.SeatedChanged = seatedChanged.Event

local seatOwnerChanged = Instance.new("BindableEvent")
-- (seatId: string, owner: Player?) 좌석 주인이 바뀌었을 때 발생 (마이크·명패 갱신용)
SeatService.SeatOwnerChanged = seatOwnerChanged.Event

-- ============================================================
-- 좌석 부품 (없으면 자동 생성: Fallback Geometry)
-- ============================================================

-- 테이블 뒤편(로컬 +Z)에 좌석을 만들고, 테이블과 같은 방향(댄스 플로어 쪽)을 바라보게 한다.
local function ensureSeatPart(tablePart: BasePart, seatName: string, localX: number, color: Color3): Seat
	local existing = tablePart:FindFirstChild(seatName)
	if existing and existing:IsA("Seat") then
		return existing
	end

	local stageTop = Config.StageTop
	local behind = tablePart.CFrame * CFrame.new(localX, 0, Config.Seats.SeatBackOffset)
	local seatPos = Vector3.new(behind.Position.X, stageTop + 0.5, behind.Position.Z)
	local look = tablePart.CFrame.LookVector

	local seat = Instance.new("Seat")
	seat.Name = seatName
	seat.Size = Vector3.new(2, 1, 2)
	seat.CFrame = CFrame.lookAt(seatPos, seatPos + Vector3.new(look.X, 0, look.Z))
	seat.Color = color
	seat.Material = Enum.Material.SmoothPlastic
	seat.TopSurface = Enum.SurfaceType.Smooth
	seat.Anchored = true
	seat.Parent = tablePart

	-- 등받이 (장식, 충돌 없음)
	local back = Instance.new("Part")
	back.Name = "Backrest"
	back.Size = Vector3.new(2, 2.5, 0.3)
	back.CFrame = seat.CFrame * CFrame.new(0, 1.75, 0.85)
	back.Color = color
	back.Material = Enum.Material.SmoothPlastic
	back.Anchored = true
	back.CanCollide = false
	back.Parent = seat

	return seat
end

local function ensurePrompt(seat: Seat, objectText: string): ProximityPrompt
	local existing = seat:FindFirstChild("SeatPrompt")
	if existing and existing:IsA("ProximityPrompt") then
		return existing
	end

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "SeatPrompt"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.ObjectText = objectText
	prompt.HoldDuration = 0.3
	prompt.MaxActivationDistance = Config.Seats.PromptDistance
	prompt.RequiresLineOfSight = false
	prompt.Parent = seat
	return prompt
end

local function createLabel(name: string, order: number, heightScale: number, parent: Frame): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.LayoutOrder = order
	label.Size = UDim2.fromScale(1, heightScale)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.SourceSansBold
	label.TextScaled = true
	label.TextColor3 = Config.Seats.BillboardTextColor
	label.Text = ""
	label.Parent = parent
	return label
end

local function ensureThroneBillboard(thronePart: BasePart)
	-- 플레이스에 저장된 기존 빌보드는 라벨 참조가 없으므로 다시 만든다.
	local existing = thronePart:FindFirstChild("ThroneBillboard")
	if existing then
		existing:Destroy()
	end

	local gui = Instance.new("BillboardGui")
	gui.Name = "ThroneBillboard"
	gui.Size = UDim2.fromScale(Config.Seats.BillboardSize.X, Config.Seats.BillboardSize.Y)
	gui.StudsOffset = Config.Seats.BillboardOffset
	gui.LightInfluence = 0
	gui.MaxDistance = 120
	gui.Parent = thronePart

	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.Size = UDim2.fromScale(1, 1)
	panel.BackgroundColor3 = Config.Seats.BillboardColor
	panel.BackgroundTransparency = 0.1
	panel.Parent = gui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.15, 0)
	corner.Parent = panel

	local stroke = Instance.new("UIStroke")
	stroke.Color = Config.Seats.ThroneColor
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

	nameLabel = createLabel("OwnerName", 1, 0.44, panel)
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

local function refreshThroneBillboard()
	local record = throne
	if not record or not nameLabel or not tierLabel or not balloonLabel then
		return
	end
	local current = record.Owner
	if current then
		local tier = current:GetAttribute("Tier")
		nameLabel.Text = "👑 " .. current.DisplayName
		tierLabel.Text = ("직급: %s"):format(if typeof(tier) == "string" then tier else "-")
		balloonLabel.Text = ("별풍선 %d개"):format(EconomyService.GetBalloons(current))
	else
		nameLabel.Text = Config.Seats.ThroneEmptyName
		tierLabel.Text = Config.Seats.ThroneEmptyHint
		balloonLabel.Text = ""
	end
end

local function refreshPrompt(record: SeatRecord)
	if record.Owner == nil then
		record.Prompt.ActionText = "착석"
	elseif record.Hosting then
		record.Prompt.ActionText = "예약석 (대표 진행 중)"
	elseif record.Away then
		record.Prompt.ActionText = "예약석 (시그 중)"
	elseif record.Kind == "Throne" then
		record.Prompt.ActionText = ("대표석 도전 (%d코인 / 별풍선 앞서면 무료)"):format(Config.Seats.ThroneStealCoinCost)
	else
		record.Prompt.ActionText = "사용 중"
	end
end

local function seatedStatus(record: SeatRecord): string
	return if record.Kind == "Throne" then Config.Seats.ThroneStatus else Config.Seats.WingStatus
end

-- ============================================================
-- 점유 상태 전환
-- ============================================================

local function getHumanoid(player: Player): Humanoid?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.Health > 0 then
		return humanoid
	end
	return nil
end

local function ejectOccupant(record: SeatRecord)
	local occupant = record.Seat.Occupant
	local weld = record.Seat:FindFirstChild("SeatWeld")
	if weld then
		weld:Destroy()
	end
	if occupant then
		occupant.Sit = false
		occupant.Jump = true
	end
end

local function disconnectOwner(record: SeatRecord)
	for _, conn in record.Connections do
		conn:Disconnect()
	end
	table.clear(record.Connections)
end

local function releaseSeat(record: SeatRecord, reason: string?)
	local previous = record.Owner
	if not previous then
		return
	end

	record.Owner = nil
	record.Away = false
	record.Hosting = false
	record.PendingSitUntil = 0
	disconnectOwner(record)
	if seatOf[previous] == record then
		seatOf[previous] = nil
	end
	ExcelBoardService.SetPlayerStatus(previous, Config.Leaderboard.DefaultStatus)
	refreshPrompt(record)
	if record.Kind == "Throne" then
		refreshThroneBillboard()
	end
	seatedChanged:Fire(previous, false)
	seatOwnerChanged:Fire(record.Id, nil)

	if reason then
		notifyAll(reason)
	end
end

-- 일정 시간 안에 실제로 앉지 못했다면(캐릭터 소실 등) 좌석을 비운다.
local function verifySitLater(record: SeatRecord, player: Player)
	task.delay(Config.Seats.SitTimeout, function()
		if record.Owner == player and not record.Away then
			local h = getHumanoid(player)
			if not h or record.Seat.Occupant ~= h then
				releaseSeat(record, ("%s님이 자리를 비워 좌석이 비었어요."):format(player.DisplayName))
			end
		end
	end)
end

-- player를 record의 주인으로 지정하고 앉힌다. 기존 주인(대표석 스틸)은 일으켜 세운다.
local function assignSeat(record: SeatRecord, player: Player): boolean
	local humanoid = getHumanoid(player)
	if not humanoid then
		notify(player, "캐릭터가 준비되지 않아 착석할 수 없어요.")
		return false
	end

	-- 다른 좌석에 앉아 있었다면 그 좌석은 비운다(한 사람 한 좌석).
	local mine = seatOf[player]
	if mine and mine ~= record then
		releaseSeat(mine, nil)
	end

	local previous = record.Owner
	if previous and previous ~= player then
		disconnectOwner(record)
		seatOf[previous] = nil
		ExcelBoardService.SetPlayerStatus(previous, Config.Leaderboard.DefaultStatus)
		-- 밀려난 직전 주인도 곧바로 되찾지 못하게 쿨타임 부여
		challengeReadyAt[previous] = os.clock() + Config.Seats.ThroneChallengeCooldown
		seatedChanged:Fire(previous, false)
	end

	record.Owner = player
	record.OwnerSince = os.clock()
	record.Away = false
	record.Hosting = false
	seatOf[player] = record

	-- 빈 좌석을 직접 밟아 이미 앉아 있는 경우가 아니면, 기존 착석자를 내리고 새 주인을 앉힌다.
	if record.Seat.Occupant ~= humanoid then
		record.PendingSitUntil = os.clock() + Config.Seats.SitTimeout
		ejectOccupant(record)
		record.Seat:Sit(humanoid)
	else
		record.PendingSitUntil = 0
	end

	ExcelBoardService.SetPlayerStatus(player, seatedStatus(record))

	if record.Kind == "Throne" then
		local stats = player:FindFirstChild("leaderstats")
		local balloonStat = stats and stats:FindFirstChild(Config.Leaderboard.StatName)
		if balloonStat and balloonStat:IsA("NumberValue") then
			table.insert(record.Connections, balloonStat.Changed:Connect(refreshThroneBillboard))
		end
		table.insert(record.Connections, player:GetAttributeChangedSignal("Tier"):Connect(refreshThroneBillboard))
		refreshThroneBillboard()
	end

	refreshPrompt(record)
	if previous ~= player then
		seatedChanged:Fire(player, true)
		seatOwnerChanged:Fire(record.Id, player)
	end
	verifySitLater(record, player)
	return true
end

-- ============================================================
-- 상호작용 처리
-- ============================================================

local function seatLabel(record: SeatRecord): string
	return if record.Kind == "Throne" then "대표석" else "멤버석"
end

local function tryClaim(record: SeatRecord, player: Player)
	if assignSeat(record, player) then
		notifyAll(("%s님이 %s에 착석했어요!"):format(player.DisplayName, seatLabel(record)))
	end
end

local function tryStealThrone(record: SeatRecord, challenger: Player, current: Player)
	local now = os.clock()

	if record.Away then
		local doing = if record.Hosting then "진행" else "시그"
		notify(challenger, ("%s님이 %s 중이라 지금은 도전할 수 없어요."):format(current.DisplayName, doing))
		return
	end

	local readyAt = challengeReadyAt[challenger]
	if readyAt and now < readyAt then
		notify(challenger, ("도전 쿨타임 %.0f초 남았어요."):format(readyAt - now))
		return
	end

	-- 대표석 주인의 장착 시그 등급 방어 혜택
	local defense = SigGachaService.GetPerks(current)
	local protectLeft = (record.OwnerSince + Config.Seats.ThroneProtectSeconds + defense.ThroneProtectBonus) - now
	if protectLeft > 0 then
		local shield = if defense.ThroneProtectBonus > 0 then " (희귀 시그 방어)" else ""
		notify(challenger, ("%s님은 보호 중이에요%s. %.0f초 뒤 도전 가능!"):format(current.DisplayName, shield, protectLeft))
		return
	end

	if not getHumanoid(challenger) then
		notify(challenger, "캐릭터가 준비되지 않아 도전할 수 없어요.")
		return
	end

	local cost = math.floor(Config.Seats.ThroneStealCoinCost * defense.ThroneStealCostMultiplier + 0.5)
	local free = Config.Seats.FreeStealOnBalloonLead
		and EconomyService.GetBalloons(challenger) > EconomyService.GetBalloons(current)
	if not free and not EconomyService.TrySpendCoins(challenger, cost) then
		notify(challenger, ("코인이 부족해요. 대표석 도전에는 %d코인이 필요해요."):format(cost))
		challengeReadyAt[challenger] = now + 1 -- 연타 스팸만 짧게 막는다
		return
	end

	challengeReadyAt[challenger] = now + Config.Seats.ThroneChallengeCooldown

	if assignSeat(record, challenger) then
		local how = if free then "별풍선 격차로" else ("%d코인으로"):format(cost)
		notifyAll(("%s님이 %s %s님의 대표석을 차지했어요!"):format(challenger.DisplayName, how, current.DisplayName))
	elseif not free then
		EconomyService.AddCoins(challenger, cost) -- 착석 자체가 실패하면 환불
	end
end

-- 대표가 핸드 마이크를 손에 들고(장착) 있는지
local function holdsHandMic(player: Player): boolean
	local character = player.Character
	local tool = character and character:FindFirstChild(Config.Mic.HandMicToolName)
	return tool ~= nil and tool:IsA("Tool")
end

-- 대표석 주인이 핸드 마이크를 들고 일어남: 자리를 예약한 채 "진행 중" 상태로 둔다.
local function beginHosting(record: SeatRecord, owner: Player)
	record.Away = true
	record.Hosting = true
	record.HostingToken += 1
	local token = record.HostingToken
	disconnectOwner(record)
	ExcelBoardService.SetPlayerStatus(owner, Config.Mic.HostingStatus)
	refreshPrompt(record)
	notifyAll(("%s 대표님이 핸드 마이크를 들고 앞으로 나와 진행 중이에요! (%d초 안에 복귀)"):format(owner.DisplayName, Config.Mic.HostingMaxSeconds))
	task.delay(Config.Mic.HostingMaxSeconds, function()
		if record.Owner == owner and record.Hosting and record.HostingToken == token then
			releaseSeat(record, ("%s 대표님이 진행 시간 안에 돌아오지 않아 대표석이 비었어요."):format(owner.DisplayName))
		end
	end)
end

local function endHosting(record: SeatRecord, owner: Player)
	record.Hosting = false
	record.Away = false
	if getHumanoid(owner) then
		assignSeat(record, owner)
	else
		releaseSeat(record, ("%s님이 자리를 비워 %s이 비었어요."):format(owner.DisplayName, seatLabel(record)))
	end
end

local function onPromptTriggered(record: SeatRecord, player: Player)
	local current = record.Owner
	if current == nil then
		tryClaim(record, player)
	elseif current == player and record.Hosting then
		endHosting(record, player)
	elseif current == player then
		notify(player, "이미 앉아 있는 자리예요. 점프하면 일어나요.")
	elseif record.Kind == "Throne" then
		tryStealThrone(record, player, current)
	else
		notify(player, "이미 다른 멤버가 앉아 있는 자리예요.")
	end
end

-- Seat를 직접 밟아 앉거나 내려오는 경우도 서버 상태와 맞춘다.
local function onOccupantChanged(record: SeatRecord)
	local occupant = record.Seat.Occupant
	if occupant then
		local player = Players:GetPlayerFromCharacter(occupant.Parent :: any)
		if player and player == record.Owner then
			record.PendingSitUntil = 0
			if record.Hosting then
				endHosting(record, player) -- 진행을 마치고 대표석을 직접 밟아 복귀
			end
			return
		end
		if record.Owner == nil and player and getHumanoid(player) then
			tryClaim(record, player) -- 빈 좌석을 직접 밟아 앉음: 착석 인정
			return
		end
		ejectOccupant(record) -- 점유/예약 중인 좌석을 밟음, NPC 등
		return
	end

	-- 좌석이 비었음: 착석 전환 중이거나 시그 턴으로 자리 비움이면 유지
	local owner = record.Owner
	if owner and not record.Away and os.clock() >= record.PendingSitUntil then
		if record.Kind == "Throne" and holdsHandMic(owner) and getHumanoid(owner) then
			beginHosting(record, owner)
			return
		end
		releaseSeat(record, ("%s님이 %s에서 일어났어요."):format(owner.DisplayName, seatLabel(record)))
	end
end

-- ============================================================
-- 초기화
-- ============================================================

local function registerSeat(id: string, kind: SeatKind, seat: Seat, objectText: string, tablePart: BasePart, localX: number)
	local record: SeatRecord = {
		Id = id,
		Kind = kind,
		Order = #seats + 1,
		Seat = seat,
		Prompt = ensurePrompt(seat, objectText),
		Owner = nil,
		OwnerSince = 0,
		PendingSitUntil = 0,
		Away = false,
		Hosting = false,
		HostingToken = 0,
		TablePart = tablePart,
		LocalX = localX,
		Connections = {},
	}
	table.insert(seats, record)
	if kind == "Throne" then
		throne = record
	end

	record.Prompt.Triggered:Connect(function(player)
		onPromptTriggered(record, player)
	end)
	seat:GetPropertyChangedSignal("Occupant"):Connect(function()
		onOccupantChanged(record)
	end)
	refreshPrompt(record)
end

local function buildWing(tablePart: BasePart, prefix: string)
	local count = Config.Seats.WingSeatCount
	local usable = tablePart.Size.X - Config.Seats.SeatSpacingMargin * 2
	local step = if count > 1 then usable / (count - 1) else 0
	for i = 1, count do
		local localX = if count > 1 then -usable / 2 + step * (i - 1) else 0
		local seatName = ("Seat%d"):format(i)
		local seat = ensureSeatPart(tablePart, seatName, localX, Config.Seats.WingSeatColor)
		registerSeat(prefix .. seatName, "Wing", seat, "멤버석", tablePart, localX)
	end
end

-- ============================================================
-- Public API
-- ============================================================

function SeatService.Init(parts: { [string]: BasePart })
	notifyRemote = Remotes.GetEvent(Remotes.Names.Notify)

	local thronePart = parts.CenterThrone
	if thronePart then
		local seat = ensureSeatPart(thronePart, "ThroneSeat", 0, Config.Seats.ThroneColor)
		registerSeat("Throne", "Throne", seat, "대표석", thronePart, 0)
		ensureThroneBillboard(thronePart)
	else
		warn("[SeatService] CenterThrone이 없어 대표석을 만들지 않습니다.")
	end

	-- 턴 순서: 대표석 -> 왼쪽 날개(안쪽부터) -> 오른쪽 날개
	if parts.LeftWingTable then
		buildWing(parts.LeftWingTable, "Left")
	end
	if parts.RightWingTable then
		buildWing(parts.RightWingTable, "Right")
	end

	Players.PlayerRemoving:Connect(function(player)
		challengeReadyAt[player] = nil
		local record = seatOf[player]
		if record then
			releaseSeat(record, ("%s님이 퇴장해 %s이 비었어요."):format(player.DisplayName, seatLabel(record)))
		end
	end)

	refreshThroneBillboard()
	print(("[SeatService] 좌석 %d개 준비 (대표석 1 + 멤버석 %d)"):format(#seats, #seats - (if throne then 1 else 0)))
end

function SeatService.GetSeatKind(player: Player): SeatKind?
	local record = seatOf[player]
	return record and record.Kind
end

function SeatService.GetThroneOwner(): Player?
	return throne and throne.Owner
end

-- 착석자(예약 중 포함)를 시그 턴 순서대로 돌려준다.
function SeatService.GetSeatedInOrder(): { Player }
	local list: { Player } = {}
	for _, record in seats do
		if record.Owner then
			table.insert(list, record.Owner)
		end
	end
	return list
end

-- 좌석 목록(턴 순서) 스냅샷. 마이크·명패 서비스가 배치·표시에 쓴다.
function SeatService.GetSeatInfos(): { SeatInfo }
	local list: { SeatInfo } = {}
	for _, record in seats do
		table.insert(list, {
			Id = record.Id,
			Kind = record.Kind,
			Order = record.Order,
			Seat = record.Seat,
			TablePart = record.TablePart,
			LocalX = record.LocalX,
			Owner = record.Owner,
			Away = record.Away,
		})
	end
	return list
end

function SeatService.GetSeatOwner(seatId: string): Player?
	for _, record in seats do
		if record.Id == seatId then
			return record.Owner
		end
	end
	return nil
end

-- 시그 턴·진행 모드로 자리를 비운(예약) 상태인지
function SeatService.IsAway(player: Player): boolean
	local record = seatOf[player]
	return record ~= nil and record.Away
end

-- 시그 턴: 좌석을 예약 상태로 두고 일으켜 세운다. 성공하면 true.
function SeatService.SetAway(player: Player): boolean
	local record = seatOf[player]
	if not record or record.Away then
		return false
	end
	record.Away = true
	disconnectOwner(record) -- 대표석 빌보드 연결은 복귀 시 다시 잇는다
	ejectOccupant(record)
	ExcelBoardService.SetPlayerStatus(player, Config.Seats.AwayStatus)
	refreshPrompt(record)
	return true
end

-- 시그 턴 종료: 예약해 둔 자리로 되돌려 앉힌다. 캐릭터가 없으면 좌석을 비운다.
function SeatService.ReturnToSeat(player: Player)
	local record = seatOf[player]
	if not record or not record.Away then
		return
	end
	record.Away = false
	if getHumanoid(player) then
		assignSeat(record, player)
	else
		releaseSeat(record, ("%s님이 자리를 비워 %s이 비었어요."):format(player.DisplayName, seatLabel(record)))
	end
end

return SeatService
