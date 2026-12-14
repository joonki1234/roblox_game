--!strict
-- src/server/WorldSetup.luau
-- 어두운 방송 스튜디오 무대를 준비한다.
--  1) Config.PartOrder의 필수 파트가 Workspace에 없을 때만 테스트용 파트를 생성 (CLAUDE.md "Fallback Geometry", idempotent)
--  2) 스튜디오 조명(Lighting) 적용
--  3) 장식(StudioDecor 폴더): 천장 트러스 + 보라/노랑 스포트라이트 빔, 테이블 네온 트림, 댄스 플로어 테두리·시그 마크
--     장식 폴더가 이미 있으면(수동 배치 등) 건드리지 않는다.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)

local WorldSetup = {}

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
	part.CastShadow = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
	return part
end

-- ============================================================
-- 조명
-- ============================================================

local function applyLighting()
	local spec = Config.Studio.Lighting
	Lighting.ClockTime = spec.ClockTime
	Lighting.Brightness = spec.Brightness
	Lighting.Ambient = spec.Ambient
	Lighting.OutdoorAmbient = spec.OutdoorAmbient
	Lighting.FogColor = spec.FogColor
	Lighting.FogEnd = spec.FogEnd
end

-- ============================================================
-- 장식
-- ============================================================

-- 테이블 앞 모서리(댄스 플로어 쪽 윗면)에 핑크 네온 띠
local function addTableTrim(tablePart: BasePart, folder: Folder)
	local size = tablePart.Size
	local trimCFrame = tablePart.CFrame * CFrame.new(0, size.Y / 2 - 0.15, -size.Z / 2 - 0.1)
	decorPart(tablePart.Name .. "Trim", Vector3.new(size.X, 0.3, 0.2), trimCFrame, Config.Studio.TableTrimColor, Enum.Material.Neon, folder)
end

-- 댄스 플로어 테두리 네온 + 중앙 시그 마크(원판)
local function addFloorDecor(floor: BasePart, folder: Folder)
	local size = floor.Size
	local topY = size.Y / 2 + 0.05
	local color = Config.Studio.FloorEdgeColor
	local edges: { { Size: Vector3, Offset: CFrame } } = {
		{ Size = Vector3.new(size.X, 0.1, 0.4), Offset = CFrame.new(0, topY, -size.Z / 2 + 0.2) },
		{ Size = Vector3.new(size.X, 0.1, 0.4), Offset = CFrame.new(0, topY, size.Z / 2 - 0.2) },
		{ Size = Vector3.new(0.4, 0.1, size.Z), Offset = CFrame.new(-size.X / 2 + 0.2, topY, 0) },
		{ Size = Vector3.new(0.4, 0.1, size.Z), Offset = CFrame.new(size.X / 2 - 0.2, topY, 0) },
	}
	for i, edge in edges do
		decorPart("FloorEdge" .. i, edge.Size, floor.CFrame * edge.Offset, color, Enum.Material.Neon, folder)
	end

	-- 원기둥은 X축이 높이축이므로 Z축 기준 90도 눕힌다.
	local mark = decorPart(
		"SigMark",
		Vector3.new(0.1, 6, 6),
		floor.CFrame * CFrame.new(0, topY, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Config.Studio.SigMarkColor,
		Enum.Material.Neon,
		folder
	)
	mark.Shape = Enum.PartType.Cylinder
	mark.Transparency = 0.35
end

-- 천장 트러스 + 스포트라이트 빔. 빔 끝점은 댄스 플로어 위에서 천천히 좌우로 흔들린다.
local function addLightRig(floor: BasePart, folder: Folder)
	local studio = Config.Studio
	local rigY = studio.RigHeight

	decorPart("TrussBack", Vector3.new(56, 1, 1), CFrame.new(0, rigY + 1, -16), Color3.fromRGB(40, 40, 46), Enum.Material.DiamondPlate, folder)
	decorPart("TrussFront", Vector3.new(56, 1, 1), CFrame.new(0, rigY + 1, 24), Color3.fromRGB(40, 40, 46), Enum.Material.DiamondPlate, folder)

	local floorTop = floor.Position.Y + floor.Size.Y / 2
	for i, xz in studio.BeamFixtures do
		local color = studio.BeamColors[(i - 1) % #studio.BeamColors + 1]
		local origin = Vector3.new(xz.X, rigY, xz.Y)
		-- 조명기마다 플로어 위 서로 다른 지점을 겨냥해 빔이 교차하게 한다.
		local aimOffset = (i % 2 == 0) and -4 or 4
		local target = Vector3.new(floor.Position.X + xz.X * 0.25 + aimOffset, floorTop, floor.Position.Z + (i % 3 - 1) * 4)

		local fixture = decorPart("Fixture" .. i, Vector3.new(1.4, 1.4, 2), CFrame.lookAt(origin, target), Color3.fromRGB(25, 25, 30), Enum.Material.Metal, folder)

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
			NumberSequenceKeypoint.new(0, 0.35),
			NumberSequenceKeypoint.new(1, 0.85),
		})
		beam.Width0 = 0.8
		beam.Width1 = 7
		beam.FaceCamera = true
		beam.Segments = 1
		beam.Parent = fixture

		-- 끝점 좌우 스윕 (조명기마다 반대 방향으로 시작)
		local sweep = studio.BeamSweep * (if i % 2 == 0 then 1 else -1)
		a1.Position = Vector3.new(-sweep, 0, 0)
		local tween = TweenService:Create(
			a1,
			TweenInfo.new(studio.BeamSweepTime, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
			{ Position = Vector3.new(sweep, 0, 0) }
		)
		tween:Play()
	end
end

local function ensureDecor(parts: { [string]: BasePart })
	if Workspace:FindFirstChild(Config.Studio.DecorFolderName) then
		return
	end

	local folder = Instance.new("Folder")
	folder.Name = Config.Studio.DecorFolderName

	for _, name in { "CenterThrone", "LeftWingTable", "RightWingTable" } do
		local tablePart = parts[name]
		if tablePart then
			addTableTrim(tablePart, folder)
		end
	end

	local floor = parts.DanceFloor
	if floor then
		addFloorDecor(floor, folder)
		addLightRig(floor, folder)
	end

	folder.Parent = Workspace
	print("[WorldSetup] 스튜디오 장식 생성됨: " .. Config.Studio.DecorFolderName)
end

-- ============================================================
-- Public API
-- ============================================================

-- 누락된 파트만 생성하고 장식/조명을 적용한 뒤, Name -> Part 매핑을 돌려준다.
function WorldSetup.EnsureParts(): { [string]: BasePart }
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

	-- 2단계의 단일 MainBooth는 더 이상 쓰지 않는다. 자동 생성된 잔여물이 있으면 무대 한가운데를 막으므로 치운다.
	local oldBooth = Workspace:FindFirstChild("MainBooth")
	if oldBooth then
		warn("[WorldSetup] 더 이상 쓰지 않는 Workspace.MainBooth를 제거합니다 (CenterThrone + 날개 테이블로 대체).")
		oldBooth:Destroy()
	end

	applyLighting()
	ensureDecor(parts)

	return parts
end

return WorldSetup
