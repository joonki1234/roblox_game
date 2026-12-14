--!strict
-- src/client/LoadingScreen.luau
-- 1단계 로딩 화면: 어두운 네온 스튜디오 배경(Config.Assets.Images.LoadingBackground) + 게임 로고 타이틀 + 부드럽게 차오르는 프로그레스 바.
--  - ContentProvider:PreloadAsync로 Config.Assets의 이미지·사운드를 미리 받아 진행률로 쓴다(최소 Config.UI.LoadingMinSeconds).
--  - 끝나면 페이드 아웃하고 onDone()을 부른다(다음: 접속 보상 모달).

local ContentProvider = game:GetService("ContentProvider")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local UIKit = require(script.Parent:WaitForChild("UIKit"))

local LoadingScreen = {}

local UI = Config.UI

local function collectAssets(): { string }
	local list: { string } = {}
	local function add(v: any)
		if typeof(v) == "string" and string.find(v, "rbxassetid://", 1, true) then
			table.insert(list, v)
		elseif typeof(v) == "table" then
			for _, inner in v do
				add(inner)
			end
		end
	end
	add(Config.Assets.Images)
	add(Config.Assets.Sounds)
	return list
end

function LoadingScreen.Run(onDone: () -> ())
	pcall(function()
		ReplicatedFirst:RemoveDefaultLoadingScreen()
	end)

	local gui = UIKit.Screen("LoadingScreen", 200, true)

	local root = Instance.new("Frame")
	root.Name = "Root"
	root.Size = UDim2.fromScale(1, 1)
	root.BackgroundColor3 = Color3.fromRGB(6, 3, 12)
	root.Parent = gui

	local bg = UIKit.Image(root, { Name = "Background", Image = "LoadingBackground", Transparency = 0.25, Fallback = { Color3.fromRGB(60, 20, 110), Color3.fromRGB(8, 4, 16) } })
	local bgScale = Instance.new("UIScale")
	bgScale.Scale = 1.08
	bgScale.Parent = bg
	TweenService:Create(bgScale, TweenInfo.new(8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Scale = 1.0 }):Play()

	local vignette = Instance.new("Frame")
	vignette.Size = UDim2.fromScale(1, 1)
	vignette.BackgroundColor3 = Color3.new(0, 0, 0)
	vignette.BackgroundTransparency = 0
	vignette.BorderSizePixel = 0
	vignette.Parent = root
	UIKit.Gradient(vignette, { Color3.new(0, 0, 0), Color3.new(0, 0, 0) }, 90, NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.2),
		NumberSequenceKeypoint.new(0.45, 0.85),
		NumberSequenceKeypoint.new(1, 0.1),
	}))

	-- 무대 조명 빔 (LightCone 에셋, 좌우로 흔들림)
	for i, x in { 0.18, 0.5, 0.82 } do
		local cone = UIKit.Image(root, {
			Name = "Beam" .. i,
			Image = "LightCone",
			Pos = UDim2.fromScale(x, -0.05),
			Anchor = Vector2.new(0.5, 0),
			Size = UDim2.fromScale(0.22, 0.9),
			Transparency = 0.55,
			Color = if i == 2 then Color3.fromRGB(255, 200, 255) else Color3.fromRGB(150, 120, 255),
			Scale = Enum.ScaleType.Stretch,
			Fallback = { Color3.fromRGB(150, 120, 255), Color3.fromRGB(8, 4, 16) },
		})
		cone.Rotation = (i - 2) * 12
		TweenService:Create(cone, TweenInfo.new(2.2 + i * 0.4, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Rotation = (i - 2) * 12 + (if i % 2 == 0 then 10 else -10) }):Play()
	end

	-- 로고
	local logoId = UIKit.Asset("GameLogo")
	local title: GuiObject
	if logoId ~= "" then
		title = UIKit.Image(root, { Name = "Logo", Image = "GameLogo", Pos = UDim2.fromScale(0.5, 0.36), Anchor = Vector2.new(0.5, 0.5), Size = UDim2.fromScale(0.5, 0.3), Scale = Enum.ScaleType.Fit })
	else
		local t = UIKit.Label(root, {
			Name = "Logo",
			Text = "엑셀 방송 직급전",
			Pos = UDim2.fromScale(0.5, 0.33),
			Anchor = Vector2.new(0.5, 0.5),
			Size = UDim2.fromScale(0.62, 0.14),
			Font = UI.FontBlack,
			Color = Color3.new(1, 1, 1),
		})
		UIKit.Gradient(t, { Color3.fromRGB(255, 120, 220), Color3.fromRGB(255, 220, 120), Color3.fromRGB(120, 220, 255) }, 0)
		local glow = Instance.new("UIStroke")
		glow.Color = Color3.fromRGB(200, 80, 255)
		glow.Thickness = 3
		glow.Transparency = 0.2
		glow.Parent = t
		TweenService:Create(glow, TweenInfo.new(0.9, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Thickness = 6, Transparency = 0.5 }):Play()
		title = t
	end
	UIKit.Label(root, {
		Name = "Subtitle",
		Text = "STUDIO LIVE · 스튜디오 무대 직급전",
		Pos = UDim2.fromScale(0.5, 0.45),
		Anchor = Vector2.new(0.5, 0.5),
		Size = UDim2.fromScale(0.4, 0.045),
		Color = Color3.fromRGB(220, 200, 255),
		Font = UI.Font,
	})

	local liveBadge = Instance.new("Frame")
	liveBadge.AnchorPoint = Vector2.new(0.5, 0.5)
	liveBadge.Position = UDim2.fromScale(0.5, 0.2)
	liveBadge.Size = UDim2.fromScale(0.08, 0.045)
	liveBadge.BackgroundColor3 = Color3.fromRGB(230, 30, 50)
	liveBadge.Parent = root
	UIKit.Corner(liveBadge, 0.3)
	UIKit.Label(liveBadge, { Text = "● LIVE", Pos = UDim2.fromScale(0.1, 0.15), Size = UDim2.fromScale(0.8, 0.7), Font = UI.FontBlack })
	TweenService:Create(liveBadge, TweenInfo.new(0.7, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { BackgroundColor3 = Color3.fromRGB(150, 10, 30) }):Play()

	-- 프로그레스 바
	local barBack = Instance.new("Frame")
	barBack.Name = "Bar"
	barBack.AnchorPoint = Vector2.new(0.5, 0.5)
	barBack.Position = UDim2.fromScale(0.5, 0.78)
	barBack.Size = UDim2.fromScale(0.46, 0.022)
	barBack.BackgroundColor3 = Color3.fromRGB(30, 18, 45)
	barBack.Parent = root
	UIKit.Corner(barBack, 1)
	UIKit.Stroke(barBack, Color3.fromRGB(170, 110, 255), 1.5, 0.2)
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(0, 1)
	fill.BackgroundColor3 = Color3.new(1, 1, 1)
	fill.Parent = barBack
	UIKit.Corner(fill, 1)
	local fillGradient = UIKit.Gradient(fill, { Color3.fromRGB(255, 90, 200), Color3.fromRGB(150, 90, 255), Color3.fromRGB(80, 220, 255) }, 0)
	local sparkle = UIKit.Image(fill, { Name = "Spark", Image = "Sparkle", Anchor = Vector2.new(0.5, 0.5), Pos = UDim2.fromScale(1, 0.5), Size = UDim2.fromScale(0.08, 3), Scale = Enum.ScaleType.Fit, Fallback = { Color3.new(1, 1, 1) } })
	UIKit.Aspect(sparkle, 1)
	local percent = UIKit.Label(root, { Name = "Percent", Text = "0%", Pos = UDim2.fromScale(0.5, 0.815), Anchor = Vector2.new(0.5, 0), Size = UDim2.fromScale(0.2, 0.03), Color = UI.SubText })
	local tip = UIKit.Label(root, { Name = "Tip", Text = UI.LoadingTips[1], Pos = UDim2.fromScale(0.5, 0.88), Anchor = Vector2.new(0.5, 0), Size = UDim2.fromScale(0.6, 0.032), Color = Color3.fromRGB(200, 190, 220), Font = UI.FontBody })

	-- 진행률: 실제 프리로드 + 최소 시간 중 느린 쪽
	local assets = collectAssets()
	local loaded = 0
	task.spawn(function()
		for _, id in assets do
			pcall(function()
				ContentProvider:PreloadAsync({ id })
			end)
			loaded += 1
		end
	end)

	local startAt = os.clock()
	local shown = 0
	local tipIndex = 1
	local nextTip = startAt + 1.6
	local conn: RBXScriptConnection
	local finished = false
	conn = RunService.RenderStepped:Connect(function(dt)
		local timeRatio = math.clamp((os.clock() - startAt) / UI.LoadingMinSeconds, 0, 1)
		local loadRatio = if #assets > 0 then loaded / #assets else 1
		-- 프리로드가 오래 걸려도 최대 8초 뒤에는 넘어간다
		if os.clock() - startAt > 8 then
			loadRatio = 1
		end
		local target = math.min(timeRatio, loadRatio)
		shown += (target - shown) * math.min(1, dt * 6)
		if target >= 1 and shown > 0.995 then
			shown = 1
		end
		fill.Size = UDim2.fromScale(shown, 1)
		fillGradient.Offset = Vector2.new(math.sin(os.clock() * 2) * 0.2, 0)
		percent.Text = ("%d%%"):format(math.floor(shown * 100))
		if os.clock() >= nextTip then
			nextTip = os.clock() + 1.8
			tipIndex = tipIndex % #UI.LoadingTips + 1
			tip.Text = UI.LoadingTips[tipIndex]
		end
		if shown >= 1 and not finished then
			finished = true
			conn:Disconnect()
			task.delay(0.25, function()
				local fade = Instance.new("Frame")
				fade.Size = UDim2.fromScale(1, 1)
				fade.BackgroundColor3 = Color3.new(0, 0, 0)
				fade.BackgroundTransparency = 1
				fade.ZIndex = 100
				fade.Parent = root
				local t = TweenService:Create(fade, TweenInfo.new(0.45), { BackgroundTransparency = 0 })
				t:Play()
				t.Completed:Wait()
				onDone()
				local t2 = TweenService:Create(fade, TweenInfo.new(0.5), { BackgroundTransparency = 1 })
				root.BackgroundTransparency = 1
				for _, d in root:GetChildren() do
					if d ~= fade and d:IsA("GuiObject") then
						d.Visible = false
					end
				end
				t2:Play()
				t2.Completed:Wait()
				gui:Destroy()
			end)
		end
	end)
end

return LoadingScreen
