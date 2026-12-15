--!strict
-- src/client/SigBackdropUI.luau
-- 시그 발동 풀스크린 배경 (9차).
--  - 시그 턴이 시작되면 핑크/골드/블루 일러스트(Config.SigBackdrop) 중 하나가 화면 전체를 덮는다.
--    등급 매칭: Mythic=골드, Epic=핑크, Rare=블루, Common=세 장 순환.
--  - 배경은 천천히 회전·확대(줌 인/아웃)하고, 은은한 빛 펄스가 돈다.
--  - 그 위에 시그 댄스를 추는 BJ를 ViewportFrame(WorldModel)으로 크게 그린다:
--    퍼포머 캐릭터를 한 번 복제하고, 매 프레임 원본 Motor6D.Transform을 복제본에 옮겨 춤 동작을 그대로 따라 한다.
--  - 자막(시그 이름·퍼포머)도 이 화면에 그린다. DisplayOrder가 낮아 방송 HUD(순위·게이지·채팅)는 항상 위에 보인다.
--  - 턴이 끝나면("End") 페이드 아웃. 카메라 연출은 CameraDirector가 그대로 맡는다(이 모듈은 화면 UI만).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local UIKit = require(script.Parent:WaitForChild("UIKit"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))

local SigBackdropUI = {}

local UI = Config.UI
local SB = Config.SigBackdrop

local gui: ScreenGui
local root: Frame
local bgImage: ImageLabel
local bgScale: UIScale
local pulse: Frame
local viewport: ViewportFrame
local world: WorldModel
local vpCamera: Camera
local titleLabel: TextLabel
local performerLabel: TextLabel
local cycleIndex = 0
local token = 0
local mirrorConn: RBXScriptConnection? = nil
local tweens: { Tween } = {}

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

local function pickImage(grade: string): string
	local byGrade = SB.ByGrade[grade]
	if byGrade then
		return byGrade
	end
	cycleIndex = cycleIndex % #SB.Cycle + 1
	return SB.Cycle[cycleIndex]
end

local function clearDancer()
	if mirrorConn then
		mirrorConn:Disconnect()
		mirrorConn = nil
	end
	world:ClearAllChildren()
end

-- 퍼포머 복제본을 만들고 매 프레임 관절(Motor6D.Transform)을 원본과 맞춘다
local function mountDancer(performer: Player?)
	clearDancer()
	local character = performer and performer.Character
	if not character then
		return
	end
	local wasArchivable = character.Archivable
	character.Archivable = true
	local ok, copy = pcall(function()
		return character:Clone()
	end)
	character.Archivable = wasArchivable
	if not ok or not copy then
		return
	end
	local clone = copy :: Model
	for _, d in clone:GetDescendants() do
		if d:IsA("LuaSourceContainer") or d:IsA("Sound") or d:IsA("BillboardGui") or d:IsA("ProximityPrompt") then
			d:Destroy()
		elseif d:IsA("BasePart") then
			d.CanCollide = false
			d.Anchored = false
		end
	end
	local root = clone:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		clone:Destroy()
		return
	end
	root.Anchored = true
	root.Transparency = 1
	clone:PivotTo(CFrame.new())
	clone.Parent = world

	-- 원본 ↔ 복제 관절 짝 (부모 파트 이름 + 관절 이름으로 매칭)
	local pairsList: { { From: Motor6D, To: Motor6D } } = {}
	for _, m in character:GetDescendants() do
		if m:IsA("Motor6D") and m.Parent then
			local part = clone:FindFirstChild(m.Parent.Name, true)
			local target = part and part:FindFirstChild(m.Name)
			if target and target:IsA("Motor6D") then
				table.insert(pairsList, { From = m, To = target })
			end
		end
	end

	-- 카메라: 정면(복제본 LookVector 쪽)에서 전신이 화면 높이의 약 80%를 차지하게
	local _, size = clone:GetBoundingBox()
	local height = math.max(size.Y, 4)
	local fov = math.rad(vpCamera.FieldOfView)
	local dist = (height * 0.62) / math.tan(fov / 2)
	vpCamera.CFrame = CFrame.lookAt(Vector3.new(0, height * 0.02, -dist), Vector3.new(0, height * 0.02, 0))

	local spin = 0
	mirrorConn = RunService.RenderStepped:Connect(function(dt)
		for _, pair in pairsList do
			if pair.From.Parent then
				pair.To.Transform = pair.From.Transform
			end
		end
		-- 아주 살짝 좌우로 흔들며 도는 무대 느낌
		spin += dt
		root.CFrame = CFrame.Angles(0, math.sin(spin * 0.6) * math.rad(SB.DancerSwayDegrees), 0)
	end)
end

local function build()
	gui = UIKit.Screen("SigBackdrop", SB.DisplayOrder, true)
	gui.Enabled = false
	root = Instance.new("Frame")
	root.Name = "Root"
	root.Size = UDim2.fromScale(1, 1)
	root.BackgroundColor3 = Color3.new(0, 0, 0)
	root.BackgroundTransparency = 1
	root.ClipsDescendants = true
	root.Parent = gui

	-- 배경: 화면보다 크게(대각선까지 덮도록) 깔고 회전·확대
	bgImage = Instance.new("ImageLabel")
	bgImage.Name = "Background"
	bgImage.BackgroundTransparency = 1
	bgImage.AnchorPoint = Vector2.new(0.5, 0.5)
	bgImage.Position = UDim2.fromScale(0.5, 0.5)
	bgImage.Size = UDim2.fromScale(1.9, 1.9)
	bgImage.ScaleType = Enum.ScaleType.Crop
	bgImage.ImageTransparency = 1
	bgImage.ZIndex = 1
	bgImage.Parent = root
	local aspect = Instance.new("UIAspectRatioConstraint")
	aspect.AspectRatio = 1
	aspect.DominantAxis = Enum.DominantAxis.Width
	aspect.Parent = bgImage
	bgScale = Instance.new("UIScale")
	bgScale.Parent = bgImage

	-- 빛 펄스 (가운데 밝게)
	pulse = Instance.new("Frame")
	pulse.Name = "Pulse"
	pulse.Size = UDim2.fromScale(1, 1)
	pulse.BackgroundColor3 = Color3.new(1, 1, 1)
	pulse.BackgroundTransparency = 1
	pulse.BorderSizePixel = 0
	pulse.ZIndex = 2
	pulse.Parent = root
	UIKit.Gradient(pulse, { Color3.new(1, 1, 1), Color3.new(1, 1, 1) }, 90, NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.5, 0.75),
		NumberSequenceKeypoint.new(1, 1),
	}))

	-- 아래쪽 어둡게 (HUD·자막 가독성)
	local shade = Instance.new("Frame")
	shade.Name = "Shade"
	shade.Size = UDim2.fromScale(1, 1)
	shade.BackgroundColor3 = Color3.new(0, 0, 0)
	shade.BorderSizePixel = 0
	shade.ZIndex = 3
	shade.Parent = root
	UIKit.Gradient(shade, { Color3.new(0, 0, 0), Color3.new(0, 0, 0) }, 90, NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.75),
		NumberSequenceKeypoint.new(0.55, 1),
		NumberSequenceKeypoint.new(1, 0.45),
	}))

	-- 시그 댄서 (ViewportFrame, 배경 위)
	viewport = Instance.new("ViewportFrame")
	viewport.Name = "Dancer"
	viewport.BackgroundTransparency = 1
	viewport.AnchorPoint = Vector2.new(0.5, 1)
	viewport.Position = UDim2.fromScale(0.5, 1)
	viewport.Size = UDim2.fromScale(0.42, 0.62)
	viewport.Ambient = Color3.fromRGB(210, 200, 230)
	viewport.LightColor = Color3.fromRGB(255, 248, 240)
	viewport.LightDirection = Vector3.new(-0.3, -0.55, 1)
	viewport.ZIndex = 5
	viewport.Parent = root
	world = Instance.new("WorldModel")
	world.Parent = viewport
	vpCamera = Instance.new("Camera")
	vpCamera.FieldOfView = 30
	vpCamera.Parent = viewport
	viewport.CurrentCamera = vpCamera

	-- 자막: 시그 이름 + 퍼포머 (상단 HUD 아래)
	titleLabel = UIKit.Label(root, { Name = "SigTitle", Text = "", Anchor = Vector2.new(0.5, 0), Pos = UDim2.fromScale(0.5, 0.315), Size = UDim2.fromScale(0.5, 0.062), Font = UI.FontBlack, Color = Color3.new(1, 1, 1), Z = 8 })
	local st = titleLabel:FindFirstChildOfClass("UIStroke") or Instance.new("UIStroke")
	st.Thickness = 4
	st.Transparency = 0
	st.Color = Color3.fromRGB(40, 8, 60)
	st.Parent = titleLabel
	performerLabel = UIKit.Label(root, { Name = "Performer", Text = "", Anchor = Vector2.new(0.5, 0), Pos = UDim2.fromScale(0.5, 0.38), Size = UDim2.fromScale(0.36, 0.032), Font = UI.FontBlack, Color = UI.Gold, Z = 8 })
	local st2 = performerLabel:FindFirstChildOfClass("UIStroke") or Instance.new("UIStroke")
	st2.Thickness = 2.5
	st2.Transparency = 0
	st2.Color = Color3.fromRGB(40, 8, 60)
	st2.Parent = performerLabel
end

local function show(performer: Player?, info: any)
	token += 1
	stopTweens()
	local grade = if typeof(info) == "table" and typeof(info.Grade) == "string" then info.Grade else "Common"
	local sigName = if typeof(info) == "table" and typeof(info.SigName) == "string" then info.SigName else ""
	bgImage.Image = pickImage(grade)
	bgImage.Rotation = 0
	bgScale.Scale = 1
	bgImage.ImageTransparency = 1
	titleLabel.Text = sigName
	performerLabel.Text = if performer then ("%s의 시그 타임!"):format(performer.DisplayName) else ""
	titleLabel.TextTransparency = 1
	performerLabel.TextTransparency = 1
	gui.Enabled = ClientState.Get() == "Broadcast"
	mountDancer(performer)

	local fadeIn = TweenInfo.new(SB.FadeSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	play(TweenService:Create(bgImage, fadeIn, { ImageTransparency = SB.ImageTransparency }))
	play(TweenService:Create(titleLabel, fadeIn, { TextTransparency = 0 }))
	play(TweenService:Create(performerLabel, fadeIn, { TextTransparency = 0 }))
	-- 천천히 회전 + 확대/축소 반복
	play(TweenService:Create(bgImage, TweenInfo.new(SB.RotateSeconds, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1), { Rotation = 360 }))
	play(TweenService:Create(bgScale, TweenInfo.new(SB.ZoomSeconds, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Scale = SB.ZoomScale }))
	play(TweenService:Create(pulse, TweenInfo.new(0.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { BackgroundTransparency = 0.82 }))
	UIKit.Burst(root, "Sparkle", 18, Vector2.new(0.5, 0.33), { UI.Gold, Color3.new(1, 1, 1), UI.Lavender })
end

local function hide()
	token += 1
	local myToken = token
	stopTweens()
	local fadeOut = TweenInfo.new(SB.FadeSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	TweenService:Create(bgImage, fadeOut, { ImageTransparency = 1 }):Play()
	TweenService:Create(titleLabel, fadeOut, { TextTransparency = 1 }):Play()
	TweenService:Create(performerLabel, fadeOut, { TextTransparency = 1 }):Play()
	pulse.BackgroundTransparency = 1
	task.delay(SB.FadeSeconds, function()
		if token == myToken then
			clearDancer()
			gui.Enabled = false
		end
	end)
end

function SigBackdropUI.OnSigTurn(phase: string, performer: Player?, info: any)
	if not gui then
		return
	end
	if phase == "Start" then
		show(performer, info)
	elseif phase == "End" then
		hide()
	end
end

function SigBackdropUI.Init()
	if gui then
		return
	end
	build()
	ClientState.Changed:Connect(function(screen: string)
		if screen ~= "Broadcast" then
			gui.Enabled = false
		elseif mirrorConn then
			gui.Enabled = true
		end
	end)
	Players.PlayerRemoving:Connect(function()
		-- 퍼포머가 나가면 다음 End에서 정리된다 (복제본은 원본이 사라져도 안전)
	end)
end

return SigBackdropUI
