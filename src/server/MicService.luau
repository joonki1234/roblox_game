--!strict
-- src/server/MicService.luau
-- 책상 마이크 & 대표 마이크 제어 (서버 권위).
--  - 대표석 + 날개 테이블 전 좌석 앞 책상에 구즈넥 책상 마이크를 세운다. LED 링 색: 켜짐 민트 / 음소거 빨강 / 빈 자리 어두운 민트
--  - 대표 = 대표석 착석자 또는 누적 별풍선 1위(0개 제외). Player Attribute(Config.Mic.CeoAttribute)로 알린다.
--    대표에게는 개인 핸드 마이크 Tool을 지급하고(앞으로 나와 진행 가능, SeatService 진행 모드), 대표가 아니게 되면 회수한다.
--  - 대표는 Remotes.MicControl로 좌석별 ON/OFF, 전체 음소거/해제를 요청한다. 서버가 권한·대상을 다시 검증한다.
--  - 음소거된 플레이어: Player Attribute(MutedAttribute) = true
--      · TextChatService의 그 플레이어 TextSource.CanSend = false (채팅·말풍선 전송 차단)
--      · 새 Audio API 보이스(AudioDeviceInput)가 있으면 Muted = true
--      · 클라이언트 MicControlUI가 "대표에 의해 마이크가 음소거되었습니다" 알림을 띄운다
--  - 대표 패널용 좌석 상태는 ReplicatedStorage.MicBoard(Config.Mic.StateFolderName)의 좌석별 Attribute로 동기화한다.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextChatService = game:GetService("TextChatService")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local SeatService = require(script.Parent.SeatService)
local EconomyService = require(script.Parent.EconomyService)

local MicService = {}

local Mic = Config.Mic

type MicRecord = {
	Info: SeatService.SeatInfo,
	Label: string,
	Rings: { BasePart },
	State: Configuration,
}

local started = false
local mics: { [string]: MicRecord } = {}
local micOrder: { MicRecord } = {}
local mutedUntil: { [Player]: number } = {} -- 0 = 무제한
local lastControlAt: { [Player]: number } = {}
local notifyRemote: RemoteEvent
local stateFolder: Folder

-- ============================================================
-- 책상 마이크 모델
-- ============================================================

local function micPart(name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material, parent: Instance): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.CFrame = cframe
	part.Color = color
	part.Material = material
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
	return part
end

-- from -> to 를 잇는 원기둥 (원기둥은 X축이 길이 방향)
local function cylinderBetween(name: string, from: Vector3, to: Vector3, thickness: number, color: Color3, material: Enum.Material, parent: Instance): Part
	local length = (to - from).Magnitude
	local cf = CFrame.lookAt((from + to) / 2, to) * CFrame.Angles(0, math.rad(90), 0)
	local part = micPart(name, Vector3.new(length, thickness, thickness), cf, color, material, parent)
	part.Shape = Enum.PartType.Cylinder
	return part
end

-- 책상 위 구즈넥 마이크. LED 링 파트 목록을 돌려준다.
local function buildDeskMic(info: SeatService.SeatInfo): { BasePart }
	local tablePart = info.TablePart
	local modelName = "DeskMic_" .. info.Id
	local existing = tablePart:FindFirstChild(modelName)
	if existing then
		existing:Destroy() -- 런타임 생성물. 링 참조를 다시 잡기 위해 새로 만든다.
	end

	local model = Instance.new("Model")
	model.Name = modelName
	model.Parent = tablePart

	local top = tablePart.Size.Y / 2
	local z0 = tablePart.Size.Z / 2 - Mic.DeskMicInset -- 착석자 쪽 가장자리 근처
	local x = info.LocalX + Mic.DeskMicSideOffset
	local cf = tablePart.CFrame
	local up = cf.UpVector
	local body = Mic.BodyColor

	local basePos = (cf * CFrame.new(x, top + 0.08, z0)).Position
	-- 받침(원판) + 받침 둘레 LED 링
	local base = micPart("Base", Vector3.new(0.16, 1, 1), CFrame.new(basePos) * CFrame.Angles(0, 0, math.rad(90)), body, Enum.Material.Metal, model)
	base.Shape = Enum.PartType.Cylinder
	local baseRing = micPart("LEDRingBase", Vector3.new(0.06, 1.2, 1.2), CFrame.new(basePos - up * 0.05) * CFrame.Angles(0, 0, math.rad(90)), Mic.OnColor, Enum.Material.Neon, model)
	baseRing.Shape = Enum.PartType.Cylinder
	baseRing.Transparency = Mic.RingTransparency

	-- 곧은 기둥 -> 착석자 쪽으로 휘는 구즈넥 2마디 -> 헤드
	local stemTop = basePos + up * 0.9
	cylinderBetween("Stem", basePos, stemTop, 0.14, body, Enum.Material.Metal, model)
	local bendA = (cf * CFrame.new(x, top + 1.45, z0 + 0.25)).Position
	local bendB = (cf * CFrame.new(x - 0.15, top + 1.7, z0 + 0.65)).Position
	cylinderBetween("NeckA", stemTop, bendA, 0.12, body, Enum.Material.Metal, model)
	cylinderBetween("NeckB", bendA, bendB, 0.12, body, Enum.Material.Metal, model)
	local dir = (bendB - bendA).Unit
	local headEnd = bendB + dir * 0.55
	cylinderBetween("Head", bendB, headEnd, 0.32, Color3.fromRGB(45, 45, 52), Enum.Material.Metal, model)
	cylinderBetween("Grille", headEnd - dir * 0.08, headEnd + dir * 0.04, 0.3, Color3.fromRGB(90, 90, 100), Enum.Material.DiamondPlate, model)
	-- 헤드 뒤쪽 LED 링
	local headRing = cylinderBetween("LEDRingHead", bendB + dir * 0.06, bendB + dir * 0.16, 0.38, Mic.OnColor, Enum.Material.Neon, model)
	headRing.Transparency = Mic.RingTransparency

	return { baseRing, headRing }
end

local function seatLabel(info: SeatService.SeatInfo): string
	if info.Kind == "Throne" then
		return "대표석"
	end
	local side = if string.sub(info.Id, 1, 4) == "Left" then "왼쪽" else "오른쪽"
	local num = string.match(info.Id, "(%d+)$") or "?"
	return ("%s %s번"):format(side, num)
end

-- ============================================================
-- 대표 판정
-- ============================================================

local function computeCeo(player: Player): boolean
	if SeatService.GetThroneOwner() == player then
		return true
	end
	return player:GetAttribute("Rank") == 1 and EconomyService.GetBalloons(player) > 0
end

function MicService.IsCeo(player: Player): boolean
	return player:GetAttribute(Mic.CeoAttribute) == true
end

function MicService.IsMuted(player: Player): boolean
	return player:GetAttribute(Mic.MutedAttribute) == true
end

-- ============================================================
-- 핸드 마이크 Tool
-- ============================================================

local function findHandMic(player: Player): Instance?
	local backpack = player:FindFirstChildOfClass("Backpack")
	local inPack = backpack and backpack:FindFirstChild(Mic.HandMicToolName)
	if inPack then
		return inPack
	end
	local character = player.Character
	return character and character:FindFirstChild(Mic.HandMicToolName)
end

local function giveHandMic(player: Player)
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not backpack or findHandMic(player) then
		return
	end
	local tool = Instance.new("Tool")
	tool.Name = Mic.HandMicToolName
	tool.ToolTip = "대표 핸드 마이크: 들고 일어나면 대표석을 비우지 않고 앞으로 나와 진행할 수 있어요"
	tool.CanBeDropped = false
	tool.RequiresHandle = true
	tool.Grip = CFrame.new(0, 0, -0.1) * CFrame.Angles(math.rad(-80), 0, 0)

	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Shape = Enum.PartType.Cylinder
	handle.Size = Vector3.new(1.1, 0.26, 0.26)
	handle.Color = Color3.fromRGB(25, 25, 30)
	handle.Material = Enum.Material.Metal
	handle.CanCollide = false
	handle.Massless = true
	handle.Parent = tool
	-- 원기둥 X축을 도구의 앞(-Z)으로 돌린다
	handle.CFrame = CFrame.Angles(0, math.rad(90), 0)

	local head = Instance.new("Part")
	head.Name = "MicHead"
	head.Shape = Enum.PartType.Ball
	head.Size = Vector3.new(0.45, 0.45, 0.45)
	head.Color = Color3.fromRGB(120, 120, 130)
	head.Material = Enum.Material.DiamondPlate
	head.CanCollide = false
	head.Massless = true
	head.CFrame = handle.CFrame * CFrame.new(0.65, 0, 0)
	head.Parent = tool

	local ring = Instance.new("Part")
	ring.Name = "LEDRing"
	ring.Shape = Enum.PartType.Cylinder
	ring.Size = Vector3.new(0.08, 0.32, 0.32)
	ring.Color = Mic.OnColor
	ring.Material = Enum.Material.Neon
	ring.CanCollide = false
	ring.Massless = true
	ring.CFrame = handle.CFrame * CFrame.new(0.4, 0, 0)
	ring.Parent = tool

	for _, part in { head, ring } do
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = handle
		weld.Part1 = part
		weld.Parent = part
	end
	tool.Parent = backpack
end

local function takeHandMic(player: Player)
	local tool = findHandMic(player)
	while tool do
		tool:Destroy()
		tool = findHandMic(player)
	end
end

-- ============================================================
-- 음소거 적용
-- ============================================================

local function applyTextSource(source: TextSource)
	local player = Players:GetPlayerByUserId(source.UserId)
	if player then
		source.CanSend = not MicService.IsMuted(player)
	end
end

local function applyChat(player: Player)
	local canSend = not MicService.IsMuted(player)
	for _, inst in TextChatService:GetDescendants() do
		if inst:IsA("TextSource") and inst.UserId == player.UserId then
			inst.CanSend = canSend
		end
	end
end

-- 새 Audio API 보이스: Player 아래 AudioDeviceInput. 기존(레거시) 보이스는 서버에서 끌 수 없어 건너뛴다.
local function applyVoice(player: Player)
	if not Mic.MuteVoice then
		return
	end
	local muted = MicService.IsMuted(player)
	for _, inst in player:GetDescendants() do
		if inst:IsA("AudioDeviceInput") then
			pcall(function()
				(inst :: any).Muted = muted
			end)
		end
	end
end

local function refreshBoard()
	for _, record in micOrder do
		local owner = SeatService.GetSeatOwner(record.Info.Id)
		local muted = owner ~= nil and MicService.IsMuted(owner)
		local color = if owner == nil then Mic.EmptyColor elseif muted then Mic.MutedColor else Mic.OnColor
		for _, ring in record.Rings do
			ring.Color = color
		end

		local state = record.State
		local tier = owner and owner:GetAttribute("Tier")
		state:SetAttribute("OwnerName", if owner then owner.DisplayName else "")
		state:SetAttribute("OwnerUserId", if owner then owner.UserId else 0)
		state:SetAttribute("Tier", if typeof(tier) == "string" then tier else "")
		state:SetAttribute("Muted", muted)
		state:SetAttribute("IsCEO", owner ~= nil and MicService.IsCeo(owner))
	end
end

local function setMuted(player: Player, muted: boolean, quiet: boolean?)
	if MicService.IsMuted(player) == muted then
		return
	end
	if muted then
		mutedUntil[player] = if Mic.MaxMuteSeconds > 0 then os.clock() + Mic.MaxMuteSeconds else 0
	else
		mutedUntil[player] = nil
	end
	player:SetAttribute(Mic.MutedAttribute, muted)
	applyChat(player)
	applyVoice(player)
	refreshBoard()
	if not quiet and not muted then
		notifyRemote:FireClient(player, Mic.UnmuteNotice)
	end
	-- 음소거 알림은 클라이언트 MicControlUI가 Attribute 변화를 보고 띄운다.
end

-- ============================================================
-- 대표 조작
-- ============================================================

local function onMicControl(player: Player, action: unknown, seatId: unknown)
	if not MicService.IsCeo(player) then
		notifyRemote:FireClient(player, "마이크 관리는 대표만 할 수 있어요.")
		return
	end
	local now = os.clock()
	if now - (lastControlAt[player] or 0) < Mic.ControlCooldown then
		return
	end
	lastControlAt[player] = now

	if action == "Toggle" and typeof(seatId) == "string" then
		local record = mics[seatId]
		local target = record and SeatService.GetSeatOwner(seatId)
		if not record or not target then
			notifyRemote:FireClient(player, "빈 자리라 끌 마이크가 없어요.")
			return
		end
		if MicService.IsCeo(target) then
			notifyRemote:FireClient(player, "대표 마이크는 끌 수 없어요.")
			return
		end
		local mute = not MicService.IsMuted(target)
		setMuted(target, mute)
		notifyRemote:FireAllClients(
			("%s 대표님이 %s(%s) 마이크를 %s"):format(
				player.DisplayName,
				target.DisplayName,
				record.Label,
				if mute then "껐어요 🔇" else "켰어요 🎤"
			)
		)
	elseif action == "MuteAll" or action == "UnmuteAll" then
		local mute = action == "MuteAll"
		local count = 0
		for _, record in micOrder do
			local target = SeatService.GetSeatOwner(record.Info.Id)
			if target and not MicService.IsCeo(target) and MicService.IsMuted(target) ~= mute then
				setMuted(target, mute, true)
				count += 1
			end
		end
		if not mute then
			-- 자리를 떠난 음소거 멤버도 같이 풀어 준다
			for target in mutedUntil do
				setMuted(target, false, true)
				count += 1
			end
		end
		notifyRemote:FireAllClients(
			("%s 대표님이 멤버 마이크 %d개를 전체 %s"):format(player.DisplayName, count, if mute then "음소거했어요 🔇" else "해제했어요 🎤")
		)
	end
end

-- ============================================================
-- 주기 갱신: 대표 판정, 핸드 마이크 지급/회수, 음소거 자동 해제
-- ============================================================

local function refreshRoles()
	local now = os.clock()
	for _, player in Players:GetPlayers() do
		local ceo = computeCeo(player)
		if (player:GetAttribute(Mic.CeoAttribute) == true) ~= ceo then
			player:SetAttribute(Mic.CeoAttribute, ceo)
			if ceo then
				notifyRemote:FireClient(player, Mic.CeoNotice)
				if MicService.IsMuted(player) then
					setMuted(player, false, true) -- 대표가 되면 마이크는 항상 켜진다
				end
			end
		end
		if ceo then
			giveHandMic(player) -- 리스폰으로 Backpack이 비면 다시 지급
		else
			takeHandMic(player)
		end

		local untilAt = mutedUntil[player]
		if untilAt and untilAt > 0 and now >= untilAt then
			setMuted(player, false)
		end
	end
	refreshBoard()
end

-- ============================================================
-- Public API
-- ============================================================

function MicService.Init()
	if started then
		return
	end
	started = true
	notifyRemote = Remotes.GetEvent(Remotes.Names.Notify)
	local controlRemote = Remotes.GetEvent(Remotes.Names.MicControl)

	local existing = ReplicatedStorage:FindFirstChild(Mic.StateFolderName)
	if existing then
		existing:Destroy()
	end
	stateFolder = Instance.new("Folder")
	stateFolder.Name = Mic.StateFolderName
	stateFolder.Parent = ReplicatedStorage

	for _, info in SeatService.GetSeatInfos() do
		local state = Instance.new("Configuration")
		state.Name = info.Id
		state:SetAttribute("Order", info.Order)
		state:SetAttribute("Label", seatLabel(info))
		state.Parent = stateFolder
		local record: MicRecord = { Info = info, Label = seatLabel(info), Rings = buildDeskMic(info), State = state }
		mics[info.Id] = record
		table.insert(micOrder, record)
	end

	-- 나중에 만들어지는 TextSource(채널 입장)에도 음소거 상태를 적용
	TextChatService.DescendantAdded:Connect(function(inst)
		if inst:IsA("TextSource") then
			applyTextSource(inst)
		end
	end)

	local function hookPlayer(player: Player)
		player:SetAttribute(Mic.MutedAttribute, false)
		player:SetAttribute(Mic.CeoAttribute, false)
		player.DescendantAdded:Connect(function(inst)
			if inst:IsA("AudioDeviceInput") then
				applyVoice(player)
			end
		end)
		player:GetAttributeChangedSignal("Tier"):Connect(refreshBoard)
	end
	Players.PlayerAdded:Connect(hookPlayer)
	for _, player in Players:GetPlayers() do
		hookPlayer(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		mutedUntil[player] = nil
		lastControlAt[player] = nil
	end)

	SeatService.SeatOwnerChanged:Connect(function()
		refreshRoles()
	end)
	controlRemote.OnServerEvent:Connect(onMicControl)

	refreshRoles()
	task.spawn(function()
		while true do
			task.wait(Mic.RefreshInterval)
			refreshRoles()
		end
	end)
	print(("[MicService] 책상 마이크 %d개 준비"):format(#micOrder))
end

return MicService
