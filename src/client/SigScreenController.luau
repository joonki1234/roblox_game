--!strict
-- src/client/SigScreenController.luau
-- 무대 뒤 3분할 대형 시그 스크린 (9차 수정).
--  - 서버 StudioScreenService가 BackLEDWall 앞에 세운 투명 파트 3개(Workspace.<Config.SigScreens.FolderName>)에
--    로컬 SurfaceGui(PlayerGui + Adornee)를 붙인다. 평소에는 꺼져 있어 기본 무대 화면(LED 벽·ExcelBoard)이 그대로 보인다.
--  - SigTurn "Start": 서버가 무작위로 고른 이미지(info.Backdrop: 핑크/골드/블루)를 세 스크린에 동시에 띄우고
--    천천히 확대·살짝 흔들리는 애니메이션 + 금색 테두리. "End"(시그 시간 끝)에 페이드 아웃하고 원래 화면으로 돌아간다.
--  - 화면 전체를 덮는 2D UI는 쓰지 않는다. 카메라 연출은 CameraDirector가 그대로 맡는다.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local SigScreenController = {}

local SS = Config.SigScreens
local player = Players.LocalPlayer

type Screen = { Gui: SurfaceGui, Image: ImageLabel, Scale: UIScale, Stroke: UIStroke }
local screens: { Screen } = {}
local tweens: { Tween } = {}
local token = 0
local started = false

local function stopTweens()
	for _, t in tweens do
		t:Cancel()
	end
	table.clear(tweens)
end

local function play(t: Tween)
	table.insert(tweens, t)
	t:Play()
end

local function mount(part: BasePart)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "SigScreen_" .. part.Name
	gui.Adornee = part
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = SS.PixelsPerStud
	gui.LightInfluence = 0
	gui.ZOffset = 10 -- 겹치는 SurfaceGui(가운데 뒤 ExcelBoard 전광판)보다 앞에 그린다
	gui.Brightness = 1.4
	gui.ClipsDescendants = true
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ResetOnSpawn = false
	gui.Enabled = false

	local holder = Instance.new("Frame")
	holder.Name = "Holder"
	holder.Size = UDim2.fromScale(1, 1)
	holder.BackgroundColor3 = Color3.new(0, 0, 0)
	holder.BackgroundTransparency = 1
	holder.BorderSizePixel = 0
	holder.ClipsDescendants = true
	holder.Parent = gui

	local image = Instance.new("ImageLabel")
	image.Name = "Backdrop"
	image.BackgroundTransparency = 1
	image.AnchorPoint = Vector2.new(0.5, 0.5)
	image.Position = UDim2.fromScale(0.5, 0.5)
	-- 살짝 크게 깔아 흔들리거나 확대돼도 가장자리가 비지 않게
	image.Size = UDim2.fromScale(1.12, 1.12)
	image.ScaleType = Enum.ScaleType.Crop
	image.ImageTransparency = 1
	image.Parent = holder
	local scale = Instance.new("UIScale")
	scale.Parent = image

	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = SS.FrameColor
	stroke.Thickness = 10
	stroke.Transparency = 1
	stroke.Parent = holder

	gui.Parent = player:WaitForChild("PlayerGui")
	table.insert(screens, { Gui = gui, Image = image, Scale = scale, Stroke = stroke })
end

local function show(image: string)
	token += 1
	stopTweens()
	local fade = TweenInfo.new(SS.FadeSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	for i, s in screens do
		s.Image.Image = image
		s.Image.ImageTransparency = 1
		s.Image.Rotation = 0
		s.Scale.Scale = 1
		s.Stroke.Transparency = 1
		s.Gui.Enabled = true
		play(TweenService:Create(s.Image, fade, { ImageTransparency = 0 }))
		play(TweenService:Create(s.Stroke, fade, { Transparency = 0.1 }))
		-- 천천히 확대 ↔ 원래 크기, 좌우 스크린은 서로 반대로 살짝 흔들림
		play(TweenService:Create(s.Scale, TweenInfo.new(SS.ZoomSeconds, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Scale = SS.ZoomScale }))
		local sway = if i % 2 == 0 then -SS.SwayDegrees else SS.SwayDegrees
		play(TweenService:Create(s.Image, TweenInfo.new(SS.SwaySeconds, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Rotation = sway }))
		-- 테두리 네온 점멸
		play(TweenService:Create(s.Stroke, TweenInfo.new(0.45, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true, SS.FadeSeconds), { Transparency = 0.55 }))
	end
end

local function hide()
	token += 1
	local my = token
	stopTweens()
	local fade = TweenInfo.new(SS.FadeSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	for _, s in screens do
		TweenService:Create(s.Image, fade, { ImageTransparency = 1 }):Play()
		TweenService:Create(s.Stroke, fade, { Transparency = 1 }):Play()
	end
	task.delay(SS.FadeSeconds, function()
		if token == my then
			for _, s in screens do
				s.Gui.Enabled = false
			end
		end
	end)
end

function SigScreenController.OnSigTurn(phase: string, _performer: Player?, info: any)
	if phase == "Start" then
		local image = if typeof(info) == "table" and typeof(info.Backdrop) == "string" then info.Backdrop else SS.Images[math.random(1, #SS.Images)]
		show(image)
	elseif phase == "End" then
		hide()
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
			warn("[SigScreenController] 무대 뒤 시그 스크린 폴더를 찾지 못했어요: " .. SS.FolderName)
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
