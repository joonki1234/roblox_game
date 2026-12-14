--!strict
-- src/server/SeatNameplateService.luau
-- 좌석별 직급 명패 (서버 권위 표시).
--  - 대표석 책상과 좌우 날개 테이블 모든 자리 앞(관객 쪽 책상 가장자리)에 3D 네온 명패를 세운다.
--  - 앞면(관객·카메라 쪽)과 뒷면(착석자 쪽)에 SurfaceGui로 직급을 크게, 닉네임을 작게 표시한다.
--  - 대표석은 항상 "대표", 멤버석은 착석자의 직급(Player Attribute "Tier", RankService 산정), 빈 자리는 "공석".
--  - 착석자가 바뀌거나 직급이 바뀌면 즉시 갱신한다. 직급별 네온 색은 Config.Nameplate.TierColors.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local SeatService = require(script.Parent.SeatService)

local SeatNameplateService = {}

local NP = Config.Nameplate

type Face = { Title: TextLabel, Name: TextLabel, Stroke: UIStroke }

type Plate = {
	Info: SeatService.SeatInfo,
	Trim: BasePart,
	Faces: { Face },
	TierConn: RBXScriptConnection?,
}

local started = false
local plates: { [string]: Plate } = {}

local function plainPart(name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material, parent: Instance): Part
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

local function makeFace(plate: BasePart, face: Enum.NormalId): Face
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Nameplate" .. face.Name
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = NP.PixelsPerStud
	gui.LightInfluence = 0
	gui.Brightness = Config.Studio.Comfort.SignGuiBrightness
	gui.Parent = plate

	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.Size = UDim2.fromScale(1, 1)
	panel.BackgroundColor3 = NP.PanelColor
	panel.BorderSizePixel = 0
	panel.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.18, 0)
	corner.Parent = panel
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 4
	stroke.Color = NP.EmptyColor
	stroke.Parent = panel

	local title = Instance.new("TextLabel")
	title.Name = "Tier"
	title.BackgroundTransparency = 1
	title.Position = UDim2.fromScale(0.04, 0.04)
	title.Size = UDim2.fromScale(0.92, 0.62)
	title.Font = Enum.Font.GothamBlack
	title.TextScaled = true
	title.TextColor3 = NP.EmptyColor
	title.Text = NP.EmptyTitle
	title.Parent = panel
	local glow = Instance.new("UIStroke")
	glow.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	glow.Thickness = 1.5
	glow.Transparency = 0.5
	glow.Color = Color3.fromRGB(0, 0, 0)
	glow.Parent = title

	local name = Instance.new("TextLabel")
	name.Name = "Nickname"
	name.BackgroundTransparency = 1
	name.Position = UDim2.fromScale(0.06, 0.66)
	name.Size = UDim2.fromScale(0.88, 0.28)
	name.Font = Enum.Font.GothamBold
	name.TextScaled = true
	name.TextColor3 = NP.NameColor
	name.Text = NP.EmptyName
	name.Parent = panel

	return { Title = title, Name = name, Stroke = stroke }
end

local function buildPlate(info: SeatService.SeatInfo): Plate
	local tablePart = info.TablePart
	local modelName = "Nameplate_" .. info.Id
	local existing = tablePart:FindFirstChild(modelName)
	if existing then
		existing:Destroy()
	end
	local model = Instance.new("Model")
	model.Name = modelName
	model.Parent = tablePart

	local size = NP.Size
	local top = tablePart.Size.Y / 2
	local z = -tablePart.Size.Z / 2 + NP.FrontInset -- 관객 쪽 가장자리
	-- 명패 Front면이 책상 LookVector(댄스 플로어·카메라 쪽)를 향한다. 위쪽을 착석자 쪽으로 살짝 눕힌다.
	local cf = tablePart.CFrame * CFrame.new(info.LocalX, top + size.Y / 2 + 0.05, z) * CFrame.Angles(math.rad(NP.TiltDegrees), 0, 0)
	local plate = plainPart("Plate", size, cf, NP.PanelColor, Enum.Material.SmoothPlastic, model)
	-- 받침대 + 윗변 네온 라인
	plainPart("Stand", Vector3.new(size.X * 0.9, 0.1, 0.5), tablePart.CFrame * CFrame.new(info.LocalX, top + 0.05, z), Color3.fromRGB(30, 30, 36), Enum.Material.Metal, model)
	local trim = plainPart("NeonTrim", Vector3.new(size.X, 0.08, size.Z + 0.04), cf * CFrame.new(0, size.Y / 2 + 0.04, 0), NP.EmptyColor, Enum.Material.Neon, model)
	trim.Transparency = Config.Mic.RingTransparency

	return {
		Info = info,
		Trim = trim,
		Faces = { makeFace(plate, Enum.NormalId.Front), makeFace(plate, Enum.NormalId.Back) },
		TierConn = nil,
	}
end

local function refreshPlate(plate: Plate)
	local owner = SeatService.GetSeatOwner(plate.Info.Id)
	local title: string
	local nameText: string
	local color: Color3
	if not owner then
		title = NP.EmptyTitle
		nameText = NP.EmptyName
		color = NP.EmptyColor
	elseif plate.Info.Kind == "Throne" then
		title = NP.ThroneTitle
		nameText = "👑 " .. owner.DisplayName
		color = NP.ThroneColor
	else
		local tier = owner:GetAttribute("Tier")
		title = if typeof(tier) == "string" and tier ~= "" then tier else "-"
		nameText = owner.DisplayName
		color = NP.TierColors[title] or NP.DefaultColor
	end
	plate.Trim.Color = color
	for _, face in plate.Faces do
		face.Title.Text = title
		face.Title.TextColor3 = color
		face.Name.Text = nameText
		face.Stroke.Color = color
	end
end

local function watchOwner(plate: Plate)
	if plate.TierConn then
		plate.TierConn:Disconnect()
		plate.TierConn = nil
	end
	local owner = SeatService.GetSeatOwner(plate.Info.Id)
	if owner then
		plate.TierConn = owner:GetAttributeChangedSignal("Tier"):Connect(function()
			refreshPlate(plate)
		end)
	end
	refreshPlate(plate)
end

function SeatNameplateService.Init()
	if started then
		return
	end
	started = true
	for _, info in SeatService.GetSeatInfos() do
		local plate = buildPlate(info)
		plates[info.Id] = plate
		watchOwner(plate)
	end
	SeatService.SeatOwnerChanged:Connect(function(seatId: string)
		local plate = plates[seatId]
		if plate then
			watchOwner(plate)
		end
	end)
end

return SeatNameplateService
