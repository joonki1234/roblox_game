--!strict
-- src/server/StudioCrewSetup.luau
-- 방송 카메라 리그·촬영 크루 NPC·유리벽 뒤 방송 통제실/사무실 (Fallback Geometry).
--  - Workspace에 Config.Crew.FolderName 폴더가 이미 있으면(Studio에서 Creator Store 에셋으로 직접 꾸민 경우) 아무것도 만들지 않는다.
--  - 카메라 리그: 받침대 + 기둥 + 바디 + 렌즈 + 뷰파인더 + 탈리 램프(빨간 불빛)
--  - 크루 NPC: R15 기본 몸(Players:CreateHumanoidModelFromDescription)에 옷 색·직함만 입힌다. 실패하면 블록 NPC로 대체.
--  - 통제실: 유리벽(프레임 포함, 출입구) + 벽/지붕 + 듀얼 모니터 책상·PC·의자 + LED 서버 랙 + 직원 NPC + 회사 간판
--    간판 TextLabel에는 CompanySign 태그를 달아 CompanyBrandService가 "OO상사"를 채운다.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)

local StudioCrewSetup = {}

local Crew = Config.Crew
local Room = Crew.ControlRoom
local FLOOR_TOP = Config.Studio.Room.FloorTop
local FloorUtil = require(script.Parent.FloorUtil)

local DARK = Color3.fromRGB(28, 28, 34)
local METAL = Color3.fromRGB(60, 62, 70)
local BLACK = Color3.fromRGB(12, 12, 14)

local function part(name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material, parent: Instance, collide: boolean?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = material
	p.Anchored = true
	p.CanCollide = collide == true
	p.CanQuery = collide == true
	p.CanTouch = false
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

-- 원기둥 (X축이 길이축). axisCFrame의 LookVector 방향으로 눕힌다.
local function cylinder(name: string, length: number, diameter: number, axisCFrame: CFrame, color: Color3, material: Enum.Material, parent: Instance): Part
	local p = part(name, Vector3.new(length, diameter, diameter), axisCFrame * CFrame.Angles(0, math.rad(90), 0), color, material, parent)
	p.Shape = Enum.PartType.Cylinder
	return p
end

local function signLabel(parent: Part, face: Enum.NormalId, format: string, pixelsPerStud: number)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "SignGui"
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = pixelsPerStud
	gui.LightInfluence = 0
	gui.Brightness = Config.Studio.Comfort.ScreenGuiBrightness
	gui.Parent = parent

	local panel = Instance.new("Frame")
	panel.Size = UDim2.fromScale(1, 1)
	panel.BackgroundColor3 = Color3.fromRGB(14, 10, 20)
	panel.Parent = gui
	local stroke = Instance.new("UIStroke")
	stroke.Color = Config.Brand.SignColor
	stroke.Thickness = 5
	stroke.Parent = panel

	local label = Instance.new("TextLabel")
	label.Name = "CompanyName"
	label.Position = UDim2.fromScale(0.03, 0.12)
	label.Size = UDim2.fromScale(0.94, 0.76)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBlack
	label.TextScaled = true
	label.TextColor3 = Config.Brand.SignTextColor
	label.Text = ""
	label:SetAttribute(Config.Brand.FormatAttribute, format)
	label.Parent = panel
	local textStroke = Instance.new("UIStroke")
	textStroke.Color = Config.Brand.SignColor
	textStroke.Thickness = 2
	textStroke.Parent = label

	CollectionService:AddTag(label, Config.Brand.Tag)
end

-- ============================================================
-- 방송 카메라 리그
-- ============================================================

local function buildCamera(index: number, spec: Config.CameraSpec, parent: Instance)
	local model = Instance.new("Model")
	model.Name = ("BroadcastCamera%d"):format(index)

	local base = spec.Position
	-- 받침대(바퀴 달린 페데스탈)
	-- 세운 원기둥: X축(길이축)을 Z축 기준 90도 돌려 위로 세운다.
	local pedestal = part("Pedestal", Vector3.new(0.6, 3.2, 3.2), CFrame.new(base + Vector3.new(0, 0.3, 0)) * CFrame.Angles(0, 0, math.rad(90)), DARK, Enum.Material.Metal, model, true)
	pedestal.Shape = Enum.PartType.Cylinder
	for k = 0, 2 do
		local angle = math.rad(k * 120)
		local leg = Vector3.new(math.cos(angle) * 1.8, 0.2, math.sin(angle) * 1.8)
		part("Wheel" .. k, Vector3.new(0.5, 0.4, 0.5), CFrame.new(base + leg), BLACK, Enum.Material.SmoothPlastic, model)
	end
	local columnHeight = 4.2
	part("Column", Vector3.new(0.6, columnHeight, 0.6), CFrame.new(base + Vector3.new(0, 0.6 + columnHeight / 2, 0)), METAL, Enum.Material.Metal, model)

	-- 바디는 Target을 향한다
	local headPos = base + Vector3.new(0, 0.6 + columnHeight + 0.9, 0)
	local aim = CFrame.lookAt(headPos, spec.Target)
	part("Body", Vector3.new(1.6, 1.6, 3), aim, Color3.fromRGB(45, 46, 52), Enum.Material.SmoothPlastic, model, true)
	cylinder("Lens", 1.8, 1.2, aim * CFrame.new(0, 0, -2.3), BLACK, Enum.Material.SmoothPlastic, model)
	local glass = cylinder("LensGlass", 0.1, 1, aim * CFrame.new(0, 0, -3.25), Color3.fromRGB(80, 140, 255), Enum.Material.Glass, model)
	glass.Reflectance = 0.5
	part("Viewfinder", Vector3.new(1, 0.8, 1.2), aim * CFrame.new(-1.2, 0.4, 0.6), BLACK, Enum.Material.SmoothPlastic, model)
	part("PanHandleL", Vector3.new(0.15, 0.15, 2.2), aim * CFrame.new(-0.7, -0.5, 2.3), METAL, Enum.Material.Metal, model)
	part("PanHandleR", Vector3.new(0.15, 0.15, 2.2), aim * CFrame.new(0.7, -0.5, 2.3), METAL, Enum.Material.Metal, model)

	-- 탈리 램프 (ON AIR 빨간 불빛, 앞/위)
	local tally = part("TallyLamp", Vector3.new(0.5, 0.3, 0.3), aim * CFrame.new(0, 0.95, -1.3), Crew.TallyColor, Enum.Material.Neon, model)
	local glow = Instance.new("PointLight")
	glow.Color = Crew.TallyColor
	glow.Brightness = 1.5
	glow.Range = 6
	glow.Shadows = false
	glow.Parent = tally
	part("TallyLampBack", Vector3.new(0.35, 0.25, 0.1), aim * CFrame.new(0, 0.5, 1.55), Crew.TallyColor, Enum.Material.Neon, model)

	model.Parent = parent
end

-- ============================================================
-- 크루 NPC
-- ============================================================

local function nameTag(adornee: BasePart, role: string)
	local gui = Instance.new("BillboardGui")
	gui.Name = "RoleTag"
	gui.Size = UDim2.fromScale(4, 1)
	gui.StudsOffset = Vector3.new(0, 2.2, 0)
	gui.MaxDistance = Crew.NpcNameDistance
	gui.LightInfluence = 0
	gui.Adornee = adornee
	gui.Parent = adornee

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundColor3 = Color3.fromRGB(20, 20, 26)
	label.BackgroundTransparency = 0.3
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.TextColor3 = Color3.fromRGB(255, 255, 255)
	label.Text = role
	label.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.3, 0)
	corner.Parent = label
end

-- 헤드셋 (스태프 느낌)
local function addHeadset(head: BasePart, parent: Instance)
	local band = part("Headset", Vector3.new(head.Size.X + 0.15, 0.15, 0.3), head.CFrame * CFrame.new(0, head.Size.Y / 2, 0), BLACK, Enum.Material.SmoothPlastic, parent)
	local mic = part("HeadsetMic", Vector3.new(0.1, 0.1, 0.6), head.CFrame * CFrame.new(head.Size.X / 2 + 0.05, -0.2, -0.3), BLACK, Enum.Material.SmoothPlastic, parent)
	for _, p in { band, mic } do
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = head
		weld.Part1 = p
		weld.Parent = p
		p.Anchored = false
	end
end

-- R15 기본 몸이 안 만들어질 때 쓰는 블록 NPC
local function buildBlockNpc(spec: Config.NpcSpec, parent: Instance): Model
	local model = Instance.new("Model")
	model.Name = spec.Name
	local feet = Vector3.new(spec.Position.X, FloorUtil.TopAt(spec.Position.X, spec.Position.Z), spec.Position.Z)
	local facing = CFrame.lookAt(feet, Vector3.new(spec.LookAt.X, feet.Y, spec.LookAt.Z))
	local skin = Color3.fromRGB(234, 196, 160)
	part("LeftLeg", Vector3.new(0.9, 2, 0.9), facing * CFrame.new(-0.5, 1, 0), spec.Pants, Enum.Material.SmoothPlastic, model, true)
	part("RightLeg", Vector3.new(0.9, 2, 0.9), facing * CFrame.new(0.5, 1, 0), spec.Pants, Enum.Material.SmoothPlastic, model, true)
	local torso = part("Torso", Vector3.new(2, 2, 1), facing * CFrame.new(0, 3, 0), spec.Shirt, Enum.Material.SmoothPlastic, model, true)
	part("LeftArm", Vector3.new(0.8, 2, 0.8), facing * CFrame.new(-1.4, 3, 0), spec.Shirt, Enum.Material.SmoothPlastic, model)
	part("RightArm", Vector3.new(0.8, 2, 0.8), facing * CFrame.new(1.4, 3, 0), spec.Shirt, Enum.Material.SmoothPlastic, model)
	local head = part("Head", Vector3.new(1.2, 1.2, 1.2), facing * CFrame.new(0, 4.6, 0), skin, Enum.Material.SmoothPlastic, model)
	model.PrimaryPart = torso
	nameTag(head, spec.Role)
	model.Parent = parent
	return model
end

local function buildHumanNpc(spec: Config.NpcSpec, parent: Instance)
	local ok, result = pcall(function(): Model
		local desc = Instance.new("HumanoidDescription")
		local skin = Color3.fromRGB(234, 196, 160)
		desc.HeadColor = skin
		desc.LeftArmColor = skin
		desc.RightArmColor = skin
		desc.TorsoColor = spec.Shirt
		desc.LeftLegColor = spec.Pants
		desc.RightLegColor = spec.Pants
		return Players:CreateHumanoidModelFromDescription(desc, Enum.HumanoidRigType.R15)
	end)
	if not ok or not result then
		warn(("[StudioCrewSetup] %s R15 생성 실패, 블록 NPC로 대체: %s"):format(spec.Name, tostring(result)))
		buildBlockNpc(spec, parent)
		return
	end

	local model = result
	model.Name = spec.Name
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local root = model:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root or not root:IsA("BasePart") then
		model:Destroy()
		buildBlockNpc(spec, parent)
		return
	end

	-- 이름표는 직함으로, 서 있는 자리에 고정
	humanoid.DisplayName = spec.Role
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.Viewer
	humanoid.NameDisplayDistance = Crew.NpcNameDistance
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Seated, false) -- 근처 좌석에 앉지 않게
	root.Anchored = true

	-- 발 높이 = 그 자리의 실제 바닥 윗면 (레이캐스트). 루트 = 발 + HipHeight + 루트 높이 절반 (R15 기준 약 +3)
	local feet = Vector3.new(spec.Position.X, FloorUtil.TopAt(spec.Position.X, spec.Position.Z, { model }), spec.Position.Z)
	local rootY = feet.Y + humanoid.HipHeight + root.Size.Y / 2
	-- 모든 몸 파트·악세서리를 보이게 (루트만 숨김)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Transparency = if d == root then 1 else 0
			d.LocalTransparencyModifier = 0
		end
	end
	local rootPos = Vector3.new(feet.X, rootY, feet.Z)
	model:PivotTo(CFrame.lookAt(rootPos, Vector3.new(spec.LookAt.X, rootY, spec.LookAt.Z)))
	model.Parent = parent

	local head = model:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		addHeadset(head, model)
	end
end

-- ============================================================
-- 유리벽 뒤 방송 통제실 / 사무실
-- ============================================================

local function buildControlRoom(folder: Folder)
	local room = Instance.new("Model")
	room.Name = "ControlRoom"

	local width = Room.MaxX - Room.MinX
	local depth = Room.BackZ - Room.FrontZ
	local midX = (Room.MinX + Room.MaxX) / 2
	local midZ = (Room.FrontZ + Room.BackZ) / 2
	local h = Room.Height
	local glassHeight = h - 2 -- 위쪽 2스터드는 간판 헤더

	-- 바닥(카펫), 벽, 지붕
	part("Carpet", Vector3.new(width, 0.1, depth), CFrame.new(midX, FLOOR_TOP + 0.05, midZ), Color3.fromRGB(34, 36, 48), Enum.Material.Fabric, room, true)
	part("WallLeft", Vector3.new(0.6, h, depth), CFrame.new(Room.MinX, FLOOR_TOP + h / 2, midZ), Room.WallColor, Enum.Material.SmoothPlastic, room, true)
	part("WallRight", Vector3.new(0.6, h, depth), CFrame.new(Room.MaxX, FLOOR_TOP + h / 2, midZ), Room.WallColor, Enum.Material.SmoothPlastic, room, true)
	local backWall = part("WallBack", Vector3.new(width, h, 0.6), CFrame.new(midX, FLOOR_TOP + h / 2, Room.BackZ), Room.WallColor, Enum.Material.SmoothPlastic, room, true)
	part("Roof", Vector3.new(width + 0.6, 0.6, depth + 0.6), CFrame.new(midX, FLOOR_TOP + h + 0.3, midZ), Room.WallColor, Enum.Material.SmoothPlastic, room, true)

	-- 천장 조명
	for i, x in { midX - width / 4, midX + width / 4 } do
		local lamp = part(("CeilingLamp%d"):format(i), Vector3.new(6, 0.2, 2), CFrame.new(x, FLOOR_TOP + h - 0.15, midZ), Color3.fromRGB(235, 245, 255), Enum.Material.Neon, room)
		local light = Instance.new("SurfaceLight")
		light.Face = Enum.NormalId.Bottom
		light.Color = Color3.fromRGB(225, 235, 255)
		light.Brightness = 1.2
		light.Range = 16
		light.Angle = 120
		light.Parent = lamp
	end

	-- 유리벽 (투명 유리 + 금속 프레임, 출입구는 비워 둔다)
	local glassFolder = Instance.new("Model")
	glassFolder.Name = "GlassWall"
	glassFolder.Parent = room
	local function glassSpan(fromX: number, toX: number)
		local span = toX - fromX
		if span <= 0.5 then
			return
		end
		local panes = math.max(1, math.floor(span / Room.PaneWidth + 0.5))
		local paneWidth = span / panes
		for i = 1, panes do
			local cx = fromX + paneWidth * (i - 0.5)
			local glass = part("Glass", Vector3.new(paneWidth - 0.3, glassHeight, 0.2), CFrame.new(cx, FLOOR_TOP + glassHeight / 2, Room.FrontZ), Room.GlassColor, Enum.Material.Glass, glassFolder, true)
			glass.Transparency = Room.GlassTransparency
			glass.Reflectance = 0.15
		end
		for i = 0, panes do
			local x = fromX + paneWidth * i
			part("Mullion", Vector3.new(0.35, glassHeight, 0.4), CFrame.new(x, FLOOR_TOP + glassHeight / 2, Room.FrontZ), Room.FrameColor, Enum.Material.Metal, glassFolder, true)
		end
		part("SillFrame", Vector3.new(span, 0.4, 0.45), CFrame.new((fromX + toX) / 2, FLOOR_TOP + 0.2, Room.FrontZ), Room.FrameColor, Enum.Material.Metal, glassFolder, true)
	end
	glassSpan(Room.MinX, Room.DoorMinX)
	glassSpan(Room.DoorMaxX, Room.MaxX)
	-- 출입구 위 상인방
	part("DoorLintel", Vector3.new(Room.DoorMaxX - Room.DoorMinX, 0.6, 0.45), CFrame.new((Room.DoorMinX + Room.DoorMaxX) / 2, FLOOR_TOP + glassHeight - 0.3, Room.FrontZ), Room.FrameColor, Enum.Material.Metal, glassFolder, true)

	-- 유리벽 위 간판 헤더 (무대 쪽을 향한다: Front = -Z)
	local header = part("HeaderSign", Vector3.new(width, 2, 0.5), CFrame.new(midX, FLOOR_TOP + glassHeight + 1, Room.FrontZ), Room.FrameColor, Enum.Material.SmoothPlastic, room, true)
	signLabel(header, Enum.NormalId.Front, Config.Brand.OfficeSignFormat, 24)
	-- 안쪽 뒤 벽 간판 (통제실 안을 향한다: Front = -Z)
	local inner = part("InnerSign", Vector3.new(16, 2.4, 0.2), backWall.CFrame * CFrame.new(-6, 2.5, -0.4), Room.FrameColor, Enum.Material.SmoothPlastic, room)
	signLabel(inner, Enum.NormalId.Front, Config.Brand.OfficeSignFormat, 32)

	-- 듀얼 모니터 책상 (직원이 책상 뒤(+Z)에 서서 유리벽 너머 무대를 본다)
	for i, x in Room.DeskXs do
		local deskTopY = FLOOR_TOP + 3
		local deskCF = CFrame.new(x, deskTopY, Room.DeskZ)
		part(("Desk%d"):format(i), Vector3.new(8, 0.3, 3), deskCF, Color3.fromRGB(70, 60, 52), Enum.Material.Wood, room, true)
		for _, lx in { -3.7, 3.7 } do
			part("DeskLeg", Vector3.new(0.3, 3, 2.6), CFrame.new(x + lx, FLOOR_TOP + 1.5, Room.DeskZ), METAL, Enum.Material.Metal, room, true)
		end
		-- 듀얼 모니터 (화면은 +Z쪽 직원을 향한다)
		for m, mx in { -1.45, 1.45 } do
			local monitorPos = Vector3.new(x + mx, deskTopY + 1.3, Room.DeskZ - 0.6)
			local yaw = if m == 1 then math.rad(-12) else math.rad(12)
			local monitorCF = CFrame.lookAt(monitorPos, monitorPos + Vector3.new(0, 0, 1)) * CFrame.Angles(0, yaw, 0)
			local monitor = part("Monitor", Vector3.new(2.7, 1.6, 0.15), monitorCF, BLACK, Enum.Material.SmoothPlastic, room)
			part("MonitorStand", Vector3.new(0.2, 0.9, 0.2), CFrame.new(monitorPos - Vector3.new(0, 1.15, -0.1)), METAL, Enum.Material.Metal, room)

			local gui = Instance.new("SurfaceGui")
			gui.Face = Enum.NormalId.Front
			gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
			gui.PixelsPerStud = 50
			gui.LightInfluence = 0
			gui.Brightness = Config.Studio.Comfort.ScreenGuiBrightness
			gui.Parent = monitor
			local screen = Instance.new("Frame")
			screen.Size = UDim2.fromScale(1, 1)
			screen.BackgroundColor3 = if m == 1 then Color3.fromRGB(16, 40, 26) else Color3.fromRGB(14, 16, 36)
			screen.Parent = gui
			local title = Instance.new("TextLabel")
			title.Size = UDim2.fromScale(1, 0.25)
			title.BackgroundColor3 = if m == 1 then Config.Leaderboard.HeaderColor else Color3.fromRGB(200, 30, 50)
			title.Font = Enum.Font.GothamBold
			title.TextScaled = true
			title.TextColor3 = Color3.fromRGB(255, 255, 255)
			title.Text = if m == 1 then "후원 집계" else "ON AIR"
			title.Parent = screen
			-- 간단한 막대 그래프
			for b = 1, 6 do
				local bar = Instance.new("Frame")
				local height = 0.2 + ((b * 37 + i * 13) % 50) / 100
				bar.AnchorPoint = Vector2.new(0, 1)
				bar.Position = UDim2.fromScale(0.06 + (b - 1) * 0.15, 0.95)
				bar.Size = UDim2.fromScale(0.1, height)
				bar.BackgroundColor3 = if m == 1 then Color3.fromRGB(90, 220, 140) else Color3.fromRGB(120, 160, 255)
				bar.BorderSizePixel = 0
				bar.Parent = screen
			end
		end
		-- 키보드, PC 본체 (전원 LED)
		part("Keyboard", Vector3.new(2.2, 0.1, 0.7), CFrame.new(x, deskTopY + 0.2, Room.DeskZ + 0.7), BLACK, Enum.Material.SmoothPlastic, room)
		local tower = part("PCTower", Vector3.new(1, 2.2, 2.2), CFrame.new(x + 2.6, FLOOR_TOP + 1.1, Room.DeskZ), BLACK, Enum.Material.SmoothPlastic, room, true)
		local power = part("PowerLED", Vector3.new(0.12, 0.12, 0.05), tower.CFrame * CFrame.new(0, 0.8, 1.12), Color3.fromRGB(60, 160, 255), Enum.Material.Neon, room)
		CollectionService:AddTag(power, Config.Studio.Tags.RackLED)

		-- 사무용 의자 (장식: 앉지 않는 Part)
		local chairPos = Vector3.new(x - 2.6, FLOOR_TOP, Room.DeskZ + 2.6)
		part("ChairBase", Vector3.new(1.6, 0.2, 1.6), CFrame.new(chairPos + Vector3.new(0, 0.2, 0)), BLACK, Enum.Material.SmoothPlastic, room)
		part("ChairPole", Vector3.new(0.25, 1.4, 0.25), CFrame.new(chairPos + Vector3.new(0, 1, 0)), METAL, Enum.Material.Metal, room)
		part("ChairSeat", Vector3.new(1.8, 0.35, 1.8), CFrame.new(chairPos + Vector3.new(0, 1.8, 0)), Color3.fromRGB(30, 30, 40), Enum.Material.Fabric, room, true)
		part("ChairBack", Vector3.new(1.8, 2, 0.3), CFrame.new(chairPos + Vector3.new(0, 3, 0.85)), Color3.fromRGB(30, 30, 40), Enum.Material.Fabric, room)
	end

	-- LED 서버 랙 (뒤쪽 벽, 앞면이 방 안(-Z)을 향한다)
	local rackColors = { Color3.fromRGB(60, 255, 120), Color3.fromRGB(60, 160, 255), Color3.fromRGB(255, 180, 40) }
	for i, x in Room.RackXs do
		local rackCF = CFrame.new(x, FLOOR_TOP + 4, Room.RackZ)
		part(("ServerRack%d"):format(i), Vector3.new(3, 8, 3), rackCF, Color3.fromRGB(20, 20, 24), Enum.Material.DiamondPlate, room, true)
		for row = 1, 8 do
			for col = 1, 3 do
				local led = part(
					"RackLED",
					Vector3.new(0.25, 0.2, 0.05),
					rackCF * CFrame.new(-0.8 + (col - 1) * 0.8, 3.3 - (row - 1) * 0.9, -1.53),
					rackColors[(row + col + i) % #rackColors + 1],
					Enum.Material.Neon,
					room
				)
				CollectionService:AddTag(led, Config.Studio.Tags.RackLED)
			end
		end
	end

	room.Parent = folder
end

-- ============================================================
-- Public API
-- ============================================================

function StudioCrewSetup.Build()
	if Workspace:FindFirstChild(Crew.FolderName) then
		return
	end

	local folder = Instance.new("Folder")
	folder.Name = Crew.FolderName
	folder.Parent = Workspace

	local cameras = Instance.new("Folder")
	cameras.Name = "Cameras"
	cameras.Parent = folder
	for i, spec in Crew.Cameras do
		buildCamera(i, spec, cameras)
	end

	buildControlRoom(folder)

	local npcs = Instance.new("Folder")
	npcs.Name = "Npcs"
	npcs.Parent = folder
	-- R15 생성은 에셋 로딩으로 잠시 멈출 수 있으므로 서버 초기화를 막지 않게 따로 돌린다.
	for _, spec in Crew.Npcs do
		task.spawn(buildHumanNpc, spec, npcs)
	end

	print(("[StudioCrewSetup] 카메라 %d대 + 통제실 + 크루 NPC %d명 생성"):format(#Crew.Cameras, #Crew.Npcs))
end

return StudioCrewSetup
