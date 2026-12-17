--!strict
-- src/server/WorldSetup.luau
-- 5면 풀 LED 방송 스튜디오를 준비한다.
--  1) Config.PartOrder의 필수 파트가 Workspace에 없을 때만 테스트용 파트를 생성 (CLAUDE.md "Fallback Geometry", idempotent)
--  2) 어두운 실내 조명(Lighting) + BloomEffect + ColorCorrectionEffect
--  3) LED 장식(StudioDecor 폴더). 폴더가 이미 있으면(수동 배치 등) 건드리지 않는다.
--     - 바닥: FloorLEDStage·MainStage 네온 격자 라인, 단상 테두리, 앞쪽 계단, DanceFloor 테두리·시그 마크
--     - 뒤쪽 벽: (예전 네온 프레임·이퀄라이저는 더 이상 만들지 않는다)
--     - 좌우 벽: 위/아래 네온 라인 (벽 전체 스크린 SurfaceGui는 StudioScreenService)
--     - 천장: LED 패널 그리드 + 다중 컬러 SpotLight 빔 배열
--     - 좌석 테이블: 네온 테두리
--     - 카메라 존·통제실 쪽 스튜디오 외벽/천장, 작업등
--  4) SpawnLocation이 하나도 없으면 카메라 존에 스폰 생성
-- LED 색·패턴·점멸 속도는 서버가 정하지 않는다. CollectionService 태그(Config.Studio.Tags)만 붙여 두면
-- 클라이언트 StudioLEDController가 현재 시그 테마에 맞춰 애니메이션한다.

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local FloorUtil = require(script.Parent.FloorUtil)

local WorldSetup = {}

local Tags = Config.Studio.Tags

local function createPart(name: string, spec: Config.PartSpec): BasePart
	local part = Instance.new("Part")
	part.Name = name
	part.Shape = spec.Shape or Enum.PartType.Block
	part.Size = spec.Size
	part.CFrame = spec.CFrame
	part.Color = spec.Color
	part.Material = spec.Material
	part.Reflectance = spec.Reflectance or 0
	part.Anchored = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = Workspace
	return part
end

local function decorPart(name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material, parent: Instance): Part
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

-- 테마 애니메이션 대상 네온 파트. u = 패턴 위상(0~1), slot = 테마 팔레트 칸
local function ledPart(name: string, size: Vector3, cframe: CFrame, slot: string, u: number, parent: Instance): Part
	local part = decorPart(name, size, cframe, Config.Studio.TableTrimColor, Enum.Material.Neon, parent)
	part:SetAttribute("LEDSlot", slot)
	part:SetAttribute("LEDU", math.clamp(u, 0, 1))
	CollectionService:AddTag(part, Tags.LED)
	return part
end

local function solidPart(name: string, size: Vector3, cframe: CFrame, color: Color3, parent: Instance): Part
	local part = decorPart(name, size, cframe, color, Enum.Material.SmoothPlastic, parent)
	part.CanCollide = true
	part.CanQuery = true
	return part
end

-- ============================================================
-- 조명
-- ============================================================

local function ensureEffect(className: string, name: string): Instance
	local existing = Lighting:FindFirstChild(name)
	if existing and existing.ClassName == className then
		return existing
	end
	local effect = Instance.new(className)
	effect.Name = name
	effect.Parent = Lighting
	return effect
end

local function applyLighting()
	local spec = Config.Studio.Lighting
	Lighting.ClockTime = spec.ClockTime
	Lighting.Brightness = spec.Brightness
	Lighting.Ambient = spec.Ambient
	Lighting.OutdoorAmbient = spec.OutdoorAmbient
	Lighting.FogColor = spec.FogColor
	Lighting.FogEnd = spec.FogEnd
	Lighting.EnvironmentDiffuseScale = spec.EnvironmentDiffuseScale
	Lighting.EnvironmentSpecularScale = spec.EnvironmentSpecularScale
	Lighting.ExposureCompensation = spec.ExposureCompensation

	-- 기본값만 넣는다. 시그 테마에 따른 세기/색조 변화는 클라이언트 StudioLEDController가 로컬로 조정한다.
	local bloom = ensureEffect("BloomEffect", Config.Studio.BloomName) :: BloomEffect
	bloom.Intensity = Config.Studio.Bloom.Intensity
	bloom.Size = Config.Studio.Bloom.Size
	bloom.Threshold = Config.Studio.Bloom.Threshold

	local cc = ensureEffect("ColorCorrectionEffect", Config.Studio.ColorCorrectionName) :: ColorCorrectionEffect
	cc.Brightness = Config.Studio.ColorCorrection.Brightness
	cc.Contrast = Config.Studio.ColorCorrection.Contrast
	cc.Saturation = Config.Studio.ColorCorrection.Saturation
	cc.TintColor = Config.Studio.ColorCorrection.TintColor
end

-- ============================================================
-- 바닥 (FloorLEDStage + MainStage + DanceFloor)
-- ============================================================

-- 무대 중앙(DanceFloor)에서 멀어질수록 u가 커져, Wave 패턴이 중앙에서 바깥으로 퍼진다.
local function radialU(x: number, z: number): number
	return math.sqrt(x * x + (z - 9) * (z - 9)) / 70
end

local function addFloorGrid(floor: BasePart, folder: Folder)
	local room = Config.Studio.Room
	local spacing = Config.Studio.FloorGridSpacing
	local y = floor.Position.Y + floor.Size.Y / 2 + 0.03
	local minX, maxX = floor.Position.X - floor.Size.X / 2, floor.Position.X + floor.Size.X / 2
	-- 격자는 LED 구역 + 카메라 존까지만 (통제실 바닥 제외)
	local minZ, maxZ = room.BackZ, Config.Crew.ControlRoom.FrontZ
	local lenZ = maxZ - minZ

	local i = 0
	local z = minZ + spacing / 2
	while z < maxZ do
		i += 1
		ledPart(("FloorLineX%d"):format(i), Vector3.new(maxX - minX, 0.06, 0.25), CFrame.new((minX + maxX) / 2, y, z), "Primary", radialU(0, z), folder)
		z += spacing
	end
	local x = minX + spacing / 2
	while x < maxX do
		i += 1
		ledPart(("FloorLineZ%d"):format(i), Vector3.new(0.25, 0.06, lenZ), CFrame.new(x, y, (minZ + maxZ) / 2), "Secondary", radialU(x, 0), folder)
		x += spacing
	end
end

local function addStageGrid(stage: BasePart, folder: Folder)
	local spacing = Config.Studio.FloorGridSpacing
	local top = stage.Position.Y + stage.Size.Y / 2
	local y = top + 0.03
	local cx, cz = stage.Position.X, stage.Position.Z
	local hx, hz = stage.Size.X / 2, stage.Size.Z / 2

	local i = 0
	local z = cz - hz + spacing / 2
	while z < cz + hz do
		i += 1
		ledPart(("StageLineX%d"):format(i), Vector3.new(stage.Size.X, 0.06, 0.2), CFrame.new(cx, y, z), "Primary", radialU(0, z), folder)
		z += spacing
	end
	local x = cx - hx + spacing / 2
	while x < cx + hx do
		i += 1
		ledPart(("StageLineZ%d"):format(i), Vector3.new(0.2, 0.06, stage.Size.Z), CFrame.new(x, y, cz), "Secondary", radialU(x, 0), folder)
		x += spacing
	end

	-- 단상 가장자리 네온 테두리 (윗면 + 앞면 띠)
	local edges: { { Name: string, Size: Vector3, Pos: Vector3 } } = {
		{ Name = "StageEdgeFront", Size = Vector3.new(stage.Size.X, 0.3, 0.3), Pos = Vector3.new(cx, top - 0.1, cz + hz) },
		{ Name = "StageEdgeBack", Size = Vector3.new(stage.Size.X, 0.3, 0.3), Pos = Vector3.new(cx, top - 0.1, cz - hz) },
		{ Name = "StageEdgeLeft", Size = Vector3.new(0.3, 0.3, stage.Size.Z), Pos = Vector3.new(cx - hx, top - 0.1, cz) },
		{ Name = "StageEdgeRight", Size = Vector3.new(0.3, 0.3, stage.Size.Z), Pos = Vector3.new(cx + hx, top - 0.1, cz) },
		{ Name = "StageFaceFront", Size = Vector3.new(stage.Size.X, 0.25, 0.2), Pos = Vector3.new(cx, top - stage.Size.Y / 2, cz + hz + 0.05) },
	}
	for idx, edge in edges do
		ledPart(edge.Name, edge.Size, CFrame.new(edge.Pos), "Accent", (idx - 1) / #edges, folder)
	end

	-- 바닥 -> 단상 앞 계단 (높이 1씩 두 단: 바닥 -> 계단 -> 단상)
	local floorTop = Config.Studio.Room.FloorTop
	local stepHeight = (top - floorTop) / 2
	for idx, stepX in Config.Studio.StageStepXs do
		local stepCF = CFrame.new(stepX, floorTop + stepHeight / 2, cz + hz + 1)
		solidPart(("StageStep%d"):format(idx), Vector3.new(8, stepHeight, 2), stepCF, Color3.fromRGB(22, 20, 30), folder)
		ledPart(("StageStepNose%d"):format(idx), Vector3.new(8, 0.15, 0.15), stepCF * CFrame.new(0, stepHeight / 2, 1), "Accent", 0.5, folder)
	end
end

-- 댄스 플로어 테두리 네온 + 중앙 시그 마크(원판)
local function addDanceFloorDecor(floor: BasePart, folder: Folder)
	local size = floor.Size
	local topY = size.Y / 2 + 0.05
	local edges: { { Size: Vector3, Offset: CFrame } } = {
		{ Size = Vector3.new(size.X, 0.1, 0.4), Offset = CFrame.new(0, topY, -size.Z / 2 + 0.2) },
		{ Size = Vector3.new(0.4, 0.1, size.Z), Offset = CFrame.new(size.X / 2 - 0.2, topY, 0) },
		{ Size = Vector3.new(size.X, 0.1, 0.4), Offset = CFrame.new(0, topY, size.Z / 2 - 0.2) },
		{ Size = Vector3.new(0.4, 0.1, size.Z), Offset = CFrame.new(-size.X / 2 + 0.2, topY, 0) },
	}
	for i, edge in edges do
		ledPart("FloorEdge" .. i, edge.Size, floor.CFrame * edge.Offset, "Primary", (i - 1) / #edges, folder)
	end

	-- 원기둥은 X축이 높이축이므로 Z축 기준 90도 눕힌다.
	local mark = ledPart(
		"SigMark",
		Vector3.new(0.1, 6, 6),
		floor.CFrame * CFrame.new(0, topY, 0) * CFrame.Angles(0, 0, math.rad(90)),
		"Secondary",
		0,
		folder
	)
	mark.Shape = Enum.PartType.Cylinder
	mark.Transparency = 0.35
end

-- 테이블 윗면 네 모서리 네온 테두리
local function addTableOutline(tablePart: BasePart, tableIndex: number, folder: Folder)
	local size = tablePart.Size
	local y = size.Y / 2 - 0.1
	local edges: { { Size: Vector3, Offset: CFrame } } = {
		{ Size = Vector3.new(size.X + 0.3, 0.25, 0.25), Offset = CFrame.new(0, y, -size.Z / 2 - 0.05) },
		{ Size = Vector3.new(size.X + 0.3, 0.25, 0.25), Offset = CFrame.new(0, y, size.Z / 2 + 0.05) },
		{ Size = Vector3.new(0.25, 0.25, size.Z), Offset = CFrame.new(-size.X / 2 - 0.05, y, 0) },
		{ Size = Vector3.new(0.25, 0.25, size.Z), Offset = CFrame.new(size.X / 2 + 0.05, y, 0) },
		-- 앞면(댄스 플로어 쪽) 가로 네온 띠
		{ Size = Vector3.new(size.X, 0.2, 0.15), Offset = CFrame.new(0, 0, -size.Z / 2 - 0.08) },
	}
	for i, edge in edges do
		ledPart(("%sTrim%d"):format(tablePart.Name, i), edge.Size, tablePart.CFrame * edge.Offset, "Accent", tableIndex * 0.25 + i * 0.04, folder)
	end
end

-- ============================================================
-- 뒤쪽 벽 (BackLEDWall + ExcelBoard)
-- ============================================================

local function addBackWallDecor(wall: BasePart, board: BasePart?, folder: Folder)
	local eq = Config.Studio.Equalizer
	local hw, hh = wall.Size.X / 2, wall.Size.Y / 2
	local frontZ = -wall.Size.Z / 2 - 0.25 -- 벽 앞면(로컬 -Z) 바로 앞

	-- (9차) 뒤쪽 벽은 무대 뒤 대형 스크린 3개(Config.SigScreens)가 덮는다: 이퀄라이저·가로 네온 라인은 만들지 않는다
	local legacyBackWallLED = false
	for _, side in (if legacyBackWallLED then { -1, 1 } else {}) :: { number } do
		for c = 1, eq.Columns do
			local x = side * (eq.InnerX + (c - 1) * (eq.ColumnWidth + eq.ColumnGap) + eq.ColumnWidth / 2)
			if math.abs(x) + eq.ColumnWidth / 2 > hw then
				break
			end
			local u = if eq.Columns > 1 then (c - 1) / (eq.Columns - 1) else 0
			for s = 1, eq.Segments do
				local y = -hh + eq.BaseY + (s - 1) * (eq.SegmentHeight + eq.SegmentGap) + eq.SegmentHeight / 2
				local seg = decorPart(
					("Eq%s%d_%d"):format(if side < 0 then "L" else "R", c, s),
					Vector3.new(eq.ColumnWidth, eq.SegmentHeight, 0.3),
					wall.CFrame * CFrame.new(x, y, frontZ),
					Config.Studio.BeamColors[1],
					Enum.Material.Neon,
					folder
				)
				seg:SetAttribute("EqU", u)
				seg:SetAttribute("EqLevel", if eq.Segments > 1 then (s - 1) / (eq.Segments - 1) else 0)
				CollectionService:AddTag(seg, Tags.Equalizer)
			end
		end
	end

	-- 벽 위/아래 가로 네온 라인
	if legacyBackWallLED then
		ledPart("BackWallTopLine", Vector3.new(wall.Size.X, 0.4, 0.3), wall.CFrame * CFrame.new(0, hh - 0.6, frontZ), "Primary", 0, folder)
		ledPart("BackWallBottomLine", Vector3.new(wall.Size.X, 0.4, 0.3), wall.CFrame * CFrame.new(0, -hh + 1.2, frontZ), "Primary", 0.5, folder)
	end

	-- ExcelBoard 네온 프레임: (2026-12-17) 만들지 않는다. 순위판 크기가 바뀌면(ExcelBoardService) 예전 크기 테두리가
	-- 순위판 앞에 다른 박스처럼 겹쳐 보였다. 저장된 플레이스의 BoardFrame1~4는 StudioScreenService가 지운다.
	local _ = board
end

-- 좌우 벽 위/아래 네온 라인 (벽 전체 스크린은 StudioScreenService의 SurfaceGui)
local function addSideWallDecor(wall: BasePart, folder: Folder)
	local hh = wall.Size.Y / 2
	local frontZ = -wall.Size.Z / 2 - 0.2
	ledPart(wall.Name .. "TopLine", Vector3.new(wall.Size.X, 0.4, 0.3), wall.CFrame * CFrame.new(0, hh - 0.6, frontZ), "Accent", 0.2, folder)
	ledPart(wall.Name .. "BottomLine", Vector3.new(wall.Size.X, 0.4, 0.3), wall.CFrame * CFrame.new(0, -hh + 0.6, frontZ), "Accent", 0.7, folder)
end

-- ============================================================
-- 천장 (CeilingLEDRig): LED 패널 그리드 + 스포트라이트 빔 배열
-- ============================================================

local function addCeilingPanels(rig: BasePart, folder: Folder)
	local spec = Config.Studio.CeilingPanels
	local cellX = rig.Size.X / spec.Cols
	local cellZ = rig.Size.Z / spec.Rows
	local y = -rig.Size.Y / 2 - 0.2
	for r = 1, spec.Rows do
		for c = 1, spec.Cols do
			local lx = -rig.Size.X / 2 + cellX * (c - 0.5)
			local lz = -rig.Size.Z / 2 + cellZ * (r - 0.5)
			local world = rig.CFrame * CFrame.new(lx, y, lz)
			local slot = if (r + c) % 2 == 0 then "Primary" else "Secondary"
			local panel = ledPart(
				("CeilingPanel%d_%d"):format(r, c),
				Vector3.new(cellX - spec.Gap, 0.25, cellZ - spec.Gap),
				world,
				slot,
				radialU(world.Position.X, world.Position.Z),
				folder
			)
			panel.Transparency = Config.Studio.Comfort.CeilingPanelTransparency
		end
	end
end

-- 천장에 매단 조명기 + SpotLight + Beam. 빔 끝점 스윕/색은 클라이언트가 테마에 맞춰 움직인다.
local function addLightRig(rig: BasePart, floor: BasePart, folder: Folder)
	local studio = Config.Studio
	local rigY = studio.RigHeight
	local ceilingBottom = rig.Position.Y - rig.Size.Y / 2
	local metal = Color3.fromRGB(40, 40, 46)

	-- 트러스 바 두 줄
	decorPart("TrussBack", Vector3.new(72, 1, 1), CFrame.new(0, rigY + 1.2, -18), metal, Enum.Material.DiamondPlate, folder)
	decorPart("TrussFront", Vector3.new(72, 1, 1), CFrame.new(0, rigY + 1.2, 21), metal, Enum.Material.DiamondPlate, folder)

	local floorTop = floor.Position.Y + floor.Size.Y / 2
	for i, xz in studio.BeamFixtures do
		local color = studio.BeamColors[(i - 1) % #studio.BeamColors + 1]
		local origin = Vector3.new(xz.X, rigY, xz.Y)
		-- 조명기마다 플로어 위 서로 다른 지점을 겨냥해 빔이 교차하게 한다.
		local aimOffset = if i % 2 == 0 then -4 else 4
		local target = Vector3.new(floor.Position.X + xz.X * 0.25 + aimOffset, floorTop, floor.Position.Z + (i % 3 - 1) * 4)

		-- 천장에서 내려오는 행거 봉
		local hangLength = math.max(0.5, ceilingBottom - rigY)
		local hanger = decorPart("Hanger" .. i, Vector3.new(0.3, hangLength, 0.3), CFrame.new(origin + Vector3.new(0, hangLength / 2, 0)), metal, Enum.Material.Metal, folder)
		if Config.Studio.HideCeiling then
			hanger:Destroy() -- 천장을 열었으니 천장에 매단 봉도 뺀다
		end

		local fixture = decorPart("Fixture" .. i, Vector3.new(1.4, 1.4, 2), CFrame.lookAt(origin, target), Color3.fromRGB(25, 25, 30), Enum.Material.Metal, folder)
		fixture:SetAttribute("SweepSign", if i % 2 == 0 then 1 else -1)
		fixture:SetAttribute("SpotIndex", i)
		CollectionService:AddTag(fixture, Tags.Spot)

		local spot = Instance.new("SpotLight")
		spot.Face = Enum.NormalId.Front
		spot.Color = color
		spot.Brightness = studio.SpotBrightness
		spot.Range = studio.SpotRange
		spot.Angle = studio.SpotAngle
		spot.Shadows = false
		spot.Parent = fixture

		local a0 = Instance.new("Attachment")
		a0.Name = "BeamStart"
		a0.Position = Vector3.new(0, 0, -1)
		a0.Parent = fixture

		-- 끝점 앵커는 보이지 않는 파트에 둔다(플로어 파트를 건드리지 않기 위해).
		local anchor = decorPart("BeamTarget" .. i, Vector3.new(0.2, 0.2, 0.2), CFrame.new(target), color, Enum.Material.SmoothPlastic, folder)
		anchor.Transparency = 1
		local a1 = Instance.new("Attachment")
		a1.Name = "BeamEnd"
		a1.Parent = anchor

		local beam = Instance.new("Beam")
		beam.Attachment0 = a0
		beam.Attachment1 = a1
		beam.Color = ColorSequence.new(color)
		beam.LightEmission = 1
		beam.LightInfluence = 0
		beam.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, Config.Studio.Comfort.BeamTransparency[1]),
			NumberSequenceKeypoint.new(1, Config.Studio.Comfort.BeamTransparency[2]),
		})
		beam.Width0 = 0.8
		beam.Width1 = Config.Studio.Comfort.BeamWidth
		beam.FaceCamera = true
		beam.Segments = 1
		beam.Parent = fixture
	end
end

-- ============================================================
-- 스튜디오 외벽 (카메라 존·통제실 구역) + 작업등
-- ============================================================

local function addStudioShell(folder: Folder)
	local room = Config.Studio.Room
	local color = Color3.fromRGB(16, 16, 22)
	local depth = room.FrontZ - room.LEDFrontZ
	local midZ = (room.FrontZ + room.LEDFrontZ) / 2

	solidPart("ShellLeftWall", Vector3.new(1, room.Height, depth), CFrame.new(-room.HalfWidth - 0.5, room.Height / 2, midZ), color, folder)
	solidPart("ShellRightWall", Vector3.new(1, room.Height, depth), CFrame.new(room.HalfWidth + 0.5, room.Height / 2, midZ), color, folder)
	solidPart("ShellFrontWall", Vector3.new(room.HalfWidth * 2 + 2, room.Height, 1), CFrame.new(0, room.Height / 2, room.FrontZ + 0.5), color, folder)
	solidPart("ShellCeiling", Vector3.new(room.HalfWidth * 2 + 2, 1, depth), CFrame.new(0, room.Height + 0.5, midZ), color, folder)

	-- 카메라 존 작업등 (어두운 스튜디오에서 길을 찾을 정도로만)
	for i, x in { -24, 0, 24 } do
		local lamp = decorPart(("WorkLamp%d"):format(i), Vector3.new(4, 0.3, 1), CFrame.new(x, room.Height - 0.2, 38), Color3.fromRGB(255, 240, 220), Enum.Material.Neon, folder)
		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(255, 235, 215)
		light.Brightness = 0.8
		light.Range = 40
		light.Shadows = false
		light.Parent = lamp
	end
end

local function ensureDecor(parts: { [string]: BasePart })
	if Workspace:FindFirstChild(Config.Studio.DecorFolderName) then
		return
	end

	local folder = Instance.new("Folder")
	folder.Name = Config.Studio.DecorFolderName

	if parts.FloorLEDStage then
		addFloorGrid(parts.FloorLEDStage, folder)
	end
	if parts.MainStage then
		addStageGrid(parts.MainStage, folder)
	end

	for i, name in { "CenterThrone", "LeftWingTable", "RightWingTable" } do
		local tablePart = parts[name]
		if tablePart then
			addTableOutline(tablePart, i - 1, folder)
		end
	end

	local danceFloor = parts.DanceFloor
	if danceFloor then
		addDanceFloorDecor(danceFloor, folder)
	end

	if parts.BackLEDWall then
		addBackWallDecor(parts.BackLEDWall, parts.ExcelBoard, folder)
	end
	-- (9차 수정 3) 좌우 벽은 ㄷ자 3면 스크린(Config.SigScreens)이 덮는다: 위아래 네온 라인은 만들지 않는다
	local legacySideWallDecor = false
	for _, name in (if legacySideWallDecor then { "LeftLEDWall", "RightLEDWall" } else {}) :: { string } do
		local wall = parts[name]
		if wall then
			addSideWallDecor(wall, folder)
		end
	end

	local rig = parts.CeilingLEDRig
	if rig then
		if not Config.Studio.HideCeiling then
			addCeilingPanels(rig, folder)
		end
		if danceFloor then
			addLightRig(rig, danceFloor, folder)
		end
	end

	addStudioShell(folder)

	folder.Parent = Workspace
	print("[WorldSetup] 5면 LED 스튜디오 장식 생성됨: " .. Config.Studio.DecorFolderName)
end

-- 천장이 막혀 있으므로 SpawnLocation이 없으면 기본 스폰(원점 상공)에서 천장 위로 떨어진다. 카메라 존에 스폰을 둔다.
local function ensureSpawn()
	for _, inst in Workspace:GetDescendants() do
		if inst:IsA("SpawnLocation") then
			return
		end
	end
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = Config.Studio.SpawnName
	spawn.Size = Vector3.new(6, 0.2, 6)
	-- 실제 바닥 윗면 위에 스폰 판을 얹는다 (캐릭터 루트는 판 위 약 +3에 생긴다)
	local spawnPos = Config.Studio.SpawnCFrame.Position
	local top = FloorUtil.TopAt(spawnPos.X, spawnPos.Z)
	spawn.CFrame = CFrame.new(spawnPos.X, top + spawn.Size.Y / 2, spawnPos.Z)
	spawn.Anchored = true
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.Color = Color3.fromRGB(60, 50, 90)
	spawn.Material = Enum.Material.SmoothPlastic
	spawn.TopSurface = Enum.SurfaceType.Smooth
	spawn.Parent = Workspace
	print("[WorldSetup] SpawnLocation이 없어 카메라 존에 스폰 생성됨")
end

-- ============================================================
-- Public API
-- ============================================================

-- 누락된 파트만 생성하고 장식/조명을 적용한 뒤, Name -> Part 매핑을 돌려준다.
-- 천장을 열어 둔다: 천장판·외벽 천장·LED 패널이 카메라와 인물 사이를 덮지 않게 (저장된 장식이 있어도 적용)
local function openCeiling(parts: { [string]: BasePart })
	if not Config.Studio.HideCeiling then
		return
	end
	local function hide(part: BasePart)
		part.Transparency = 1
		part.CastShadow = false
		part.CanCollide = false
		part.CanQuery = false
		for _, d in part:GetDescendants() do
			if d:IsA("SurfaceGui") or d:IsA("Decal") or d:IsA("Texture") then
				d:Destroy()
			end
		end
	end
	if parts.CeilingLEDRig then
		hide(parts.CeilingLEDRig)
	end
	local decor = Workspace:FindFirstChild(Config.Studio.DecorFolderName)
	if decor then
		for _, d in decor:GetDescendants() do
			if d:IsA("BasePart") and (d.Name == "ShellCeiling" or string.match(d.Name, "^CeilingPanel%d+_%d+$") or string.match(d.Name, "^Hanger%d+$")) then
				if d.Name == "ShellCeiling" then
					hide(d)
				else
					d:Destroy()
				end
			end
		end
	end
end

-- 템플릿 Baseplate(격자 Texture)가 스튜디오 바닥 위로 비치지 않게 텍스처를 떼고 어둡게 칠한다
local function tameBaseplate()
	local spec = Config.Studio.Baseplate
	local base = Workspace:FindFirstChild(spec.Name)
	if base and base:IsA("BasePart") then
		for _, child in base:GetChildren() do
			if child:IsA("Texture") or child:IsA("Decal") then
				child:Destroy()
			end
		end
		-- (2026-12-17) Rojo는 project.json의 Position을 무시해 Baseplate(높이 20)가 원점에 놓였다:
		-- 윗면이 y = 10이 되어 무대·바닥을 덮고 "검은 층"처럼 보였다. 윗면이 바닥(y = 0)에 오게 내려 둔다.
		base.CFrame = CFrame.new(base.Position.X, -base.Size.Y / 2, base.Position.Z)
		base.Color = spec.Color
		base.Material = spec.Material
		base.TopSurface = Enum.SurfaceType.Smooth
		base.BottomSurface = Enum.SurfaceType.Smooth
	end
end

-- 캐릭터 보조광 + 최대 줌 거리 (아바타가 시커멓게 보이지 않게, 줌아웃으로 스튜디오 밖이 보이지 않게)
local function setupPlayerView()
	local fill = Config.Studio.CharacterFillLight
	local function onCharacter(character: Model)
		local root = character:WaitForChild("HumanoidRootPart", 10)
		if not (root and root:IsA("BasePart")) or root:FindFirstChild(fill.Name) then
			return
		end
		local att = Instance.new("Attachment")
		att.Name = fill.Name
		att.Position = Vector3.new(0, 1.5, -2.5) -- 얼굴 앞쪽 위
		att.Parent = root
		local light = Instance.new("PointLight")
		light.Brightness = fill.Brightness
		light.Range = fill.Range
		light.Color = fill.Color
		light.Shadows = false
		light.Parent = att
	end
	local function onPlayer(player: Player)
		player.CameraMaxZoomDistance = Config.Studio.CameraMaxZoom
		player.CharacterAdded:Connect(onCharacter)
		if player.Character then
			task.spawn(onCharacter, player.Character)
		end
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, p in Players:GetPlayers() do
		onPlayer(p)
	end
end

function WorldSetup.EnsureParts(): { [string]: BasePart }
	-- 예전 단계에서 자동 생성하던 파트(MainBooth, 뒤편 3면 스크린 시절의 LeftScreen/RightScreen)는 새 LED 벽과 겹치므로 치운다.
	for _, retired in Config.RetiredParts do
		local old = Workspace:FindFirstChild(retired)
		if old then
			warn(("[WorldSetup] 더 이상 쓰지 않는 Workspace.%s를 제거합니다 (5면 LED 스튜디오로 대체)."):format(retired))
			old:Destroy()
		end
	end

	local parts: { [string]: BasePart } = {}

	for _, name in Config.PartOrder do
		local existing = Workspace:FindFirstChild(name)
		if existing and existing:IsA("BasePart") then
			parts[name] = existing
		else
			if existing then
				warn(("[WorldSetup] Workspace.%s가 BasePart가 아니라서 교체합니다."):format(name))
				existing:Destroy()
			end
			local spec = Config.Parts[name]
			if spec then
				parts[name] = createPart(name, spec)
				print(("[WorldSetup] 테스트 파트 생성됨: %s"):format(name))
			else
				warn(("[WorldSetup] Config.Parts에 %s 스펙이 없습니다."):format(name))
			end
		end
	end

	applyLighting()
	tameBaseplate()
	setupPlayerView()
	ensureDecor(parts)
	openCeiling(parts)
	ensureSpawn()

	return parts
end

return WorldSetup
