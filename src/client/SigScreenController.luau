--!strict
-- src/client/SigScreenController.luau
-- 무대 뒤 좌·중·우 대형 스크린 3개 (9차 수정 2).
--  - 서버 StudioScreenService가 BackLEDWall 바로 앞(ExcelBoard 뒤)에 세운 파트 3개(Workspace.<Config.SigScreens.FolderName>)에
--    로컬 SurfaceGui(PlayerGui + Adornee)를 붙이고, 스크린마다 이미지 1장을 UDim2.fromScale(1, 1) Crop으로 빈틈없이 채운다.
--  - 평소: 세 스크린 모두 Config.SigScreens.Default (문구 없는 보라·골드 무대). 엑셀 순위판은 가운데 스크린 앞에 보인다.
--  - SigTurn "Start": 서버가 무작위로 고른 info.Backdrop(핑크/골드/블루)으로 세 스크린을 동시에 크로스페이드 + 금색 테두리.
--  - SigTurn "End": 세 스크린 모두 Default로 되돌린다.
--  - 화면 전체를 덮는 2D UI는 쓰지 않는다. 카메라 연출은 CameraDirector가 맡는다.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local SigScreenController = {}

local SS = Config.SigScreens
local player = Players.LocalPlayer

-- Base = 지금 보이는 그림, Over = 전환할 때 위에서 페이드 인되는 그림
type Screen = { Base: ImageLabel, Over: ImageLabel, Stroke: UIStroke }
local screens: { Screen } = {}
local current = SS.Default
local token = 0
local started = false
local strokeTweens: { Tween } = {}

local function makeImage(parent: Instance, name: string, z: number): ImageLabel
	local image = Instance.new("ImageLabel")
	image.Name = name
	image.BackgroundTransparency = 1
	image.Position = UDim2.fromScale(0, 0)
	image.Size = UDim2.fromScale(1, 1) -- 스크린 하나에 그림 1장, 100% 꽉 채움
	image.ScaleType = Enum.ScaleType.Crop
	image.ZIndex = z
	image.Parent = parent
	return image
end

local function mount(part: BasePart)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "SigScreen_" .. part.Name
	gui.Adornee = part
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = SS.PixelsPerStud
	gui.LightInfluence = 0
	gui.Brightness = 1.2
	gui.ClipsDescendants = true
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ResetOnSpawn = false

	local base = makeImage(gui, "Base", 1)
	base.Image = current
	local over = makeImage(gui, "Over", 2)
	over.ImageTransparency = 1

	local frame = Instance.new("Frame")
	frame.Name = "Border"
	frame.BackgroundTransparency = 1
	frame.Size = UDim2.fromScale(1, 1)
	frame.ZIndex = 3
	frame.Parent = gui
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = SS.FrameColor
	stroke.Thickness = 12
	stroke.Transparency = 1
	stroke.Parent = frame

	gui.Parent = player:WaitForChild("PlayerGui")
	table.insert(screens, { Base = base, Over = over, Stroke = stroke })
end

-- 세 스크린을 동시에 image로 바꾼다 (위 그림을 페이드 인한 뒤 아래 그림과 교체)
local function switchTo(image: string, sig: boolean)
	token += 1
	local my = token
	current = image
	for _, t in strokeTweens do
		t:Cancel()
	end
	table.clear(strokeTweens)
	local fade = TweenInfo.new(SS.FadeSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	for _, s in screens do
		s.Over.Image = image
		s.Over.ImageTransparency = 1
		TweenService:Create(s.Over, fade, { ImageTransparency = 0 }):Play()
		TweenService:Create(s.Stroke, fade, { Transparency = if sig then 0.1 else 1 }):Play()
	end
	task.delay(SS.FadeSeconds, function()
		if token ~= my then
			return
		end
		for _, s in screens do
			s.Base.Image = image
			s.Over.ImageTransparency = 1
			-- 시그 중에는 금색 테두리가 반짝인다
			if sig then
				local t = TweenService:Create(s.Stroke, TweenInfo.new(0.45, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Transparency = 0.55 })
				t:Play()
				table.insert(strokeTweens, t)
			end
		end
	end)
end

function SigScreenController.OnSigTurn(phase: string, _performer: Player?, info: any)
	if phase == "Start" then
		local image = if typeof(info) == "table" and typeof(info.Backdrop) == "string" then info.Backdrop else SS.Images[math.random(1, #SS.Images)]
		switchTo(image, true)
	elseif phase == "End" then
		switchTo(SS.Default, false)
	end
end

function SigScreenController.Init()
	if started then
		return
	end
	started = true
	task.spawn(function()
		local folder = Workspace:WaitForChild(SS.FolderName, 30)
		if not folder then
			warn("[SigScreenController] 무대 뒤 스크린 폴더를 찾지 못했어요: " .. SS.FolderName)
			return
		end
		-- 스트리밍으로 파트가 늦게 들어와도 붙도록 지금 있는 것 + 나중에 들어오는 것 모두 처리
		local mounted: { [BasePart]: boolean } = {}
		local function tryMount(d: Instance)
			if d:IsA("BasePart") and not mounted[d] then
				mounted[d] = true
				mount(d)
			end
		end
		for _, d in folder:GetDescendants() do
			tryMount(d)
		end
		folder.DescendantAdded:Connect(tryMount)
	end)
end

return SigScreenController
