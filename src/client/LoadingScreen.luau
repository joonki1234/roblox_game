--!strict
-- src/client/LoadingScreen.luau
-- 1단계 로딩 화면 (첫인상 기선제압):
--  - 배경: 보라 실크 럭셔리 배경(LuxuryBackground) + 네온 무대(LoadingBackground) 겹침 + 무대 조명 빔
--  - 로고: 회전하는 보라 문장 엠블럼(Emblem) + 금빛 덩굴 액자(GoldFrame) + 공식 타이틀 "엑셀 직급전: 시그의 신"
--      (UIKit.TitleLogo, 팝인 + 금빛 광택 + 반짝이 버스트 + 주기적으로 반짝이는 별빛)
--  - 프로그레스 바: 보라 석재·금테 장식 프레임 안에서 차오르는 금빛 바
--  - 로비 BGM은 StudioSoundController가 로딩 시작과 함께 튼다.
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
		if typeof(v) == "string" and (string.find(v, "rbxassetid://", 1, true) or string.find(v, "rbxthumb://", 1, true)) then
			table.insert(list, v)
		elseif typeof(v) == "table" then
			for _, inner in v do
				add(inner)
			end
		end
	end
	add(Config.Assets.Images)
	add(Config.Assets.Sounds)
	add(Config.Audio)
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
	root.BackgroundColor3 = UI.PanelDark
	root.Parent = gui

	local lux = UIKit.Image(root, { Name = "Luxury", Image = "LuxuryBackground", Pos = UDim2.fromScale(0.5, 0.42), Anchor = Vector2.new(0.5, 0.5), Size = UDim2.fromScale(1.15, 1.3), Transparency = 0, Fallback = { UI.Plum, UI.PanelDark } })
	local luxScale = Instance.new("UIScale")
	luxScale.Parent = lux
	TweenService:Create(luxScale, TweenInfo.new(12, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Scale = 1.06 }):Play()
	local bg = UIKit.Image(root, { Name = "Background", Image = "LoadingBackground", Transparency = 0.72, Color = UI.Lavender, Fallback = { UI.Plum, UI.PanelDark } })
	if bg:IsA("Frame") then
		bg.BackgroundTransparency = 0.7
	end
	local bgScale = Instance.new("UIScale")
	bgScale.Scale = 1.08
	bgScale.Parent = bg
	TweenService:Create(bgScale, TweenInfo.new(8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Scale = 1.0 }):Play()

	local vignette = Instance.new("Frame")
	vignette.Size = UDim2.fromScale(1, 1)
	vignette.BackgroundColor3 = UI.DeepPurple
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
			Color = if i == 2 then UI.Gold:Lerp(UI.Lavender, 0.4) else UI.NeonPurple,
			Scale = Enum.ScaleType.Stretch,
			Fallback = { UI.NeonPurple, UI.PanelDark },
		})
		cone.Rotation = (i - 2) * 12
		TweenService:Create(cone, TweenInfo.new(2.2 + i * 0.4, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Rotation = (i - 2) * 12 + (if i % 2 == 0 then 10 else -10) }):Play()
	end

	-- 로고 뒤 보라 문장 엠블럼 (천천히 회전 + 맥동) + 빛 번짐
	local halo = UIKit.Image(root, { Name = "Halo", Image = "LogoGlow", Pos = UDim2.fromScale(0.5, 0.4), Anchor = Vector2.new(0.5, 0.5), Size = UDim2.fromScale(0.7, 0.7), Transparency = 0.35, Scale = Enum.ScaleType.Fit, Color = UI.NeonPurple, Fallback = { UI.Plum }, Z = 2 })
	if halo:IsA("Frame") then
		halo.BackgroundTransparency = 1
	end
	UIKit.Aspect(halo, 1)
	TweenService:Create(halo, TweenInfo.new(14, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1), { Rotation = 360 }):Play()
	local emblem = UIKit.Image(root, { Name = "Emblem", Image = "Emblem", Pos = UDim2.fromScale(0.5, 0.4), Anchor = Vector2.new(0.5, 0.5), Size = UDim2.fromScale(0.42, 0.42), Transparency = 0.25, Scale = Enum.ScaleType.Fit, Fallback = { UI.Plum }, Z = 3 })
	if emblem:IsA("Frame") then
		emblem.BackgroundTransparency = 1
	end
	UIKit.Aspect(emblem, 1)
	local emblemScale = Instance.new("UIScale")
	emblemScale.Scale = 0.2
	emblemScale.Parent = emblem
	TweenService:Create(emblemScale, TweenInfo.new(1.1, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	task.delay(1.2, function()
		TweenService:Create(emblemScale, TweenInfo.new(1.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Scale = 1.05 }):Play()
	end)
	-- 금빛 덩굴 장식 액자 (로고를 감싼다)
	local frameHolder = Instance.new("Frame")
	frameHolder.Name = "LogoFrame"
	frameHolder.BackgroundTransparency = 1
	frameHolder.AnchorPoint = Vector2.new(0.5, 0.5)
	frameHolder.Position = UDim2.fromScale(0.5, 0.4)
	frameHolder.Size = UDim2.fromScale(0.62, 0.36)
	frameHolder.ZIndex = 4
	frameHolder.Parent = root
	local goldFrame = UIKit.GoldFrame(frameHolder, 0.05)
	if goldFrame then
		goldFrame.ImageTransparency = 1
		TweenService:Create(goldFrame, TweenInfo.new(0.8, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, false, 0.5), { ImageTransparency = 0.05 }):Play()
	end

	-- 공식 타이틀 로고: 작게 시작해 튀어 오르고, 등장 순간 반짝이·별빛이 터진다
	local logo = UIKit.TitleLogo(root, { Pos = UDim2.fromScale(0.5, 0.4), Anchor = Vector2.new(0.5, 0.5), Size = UDim2.fromScale(0.56, 0.32), Z = 5 })
	UIKit.Aspect(logo, 3.2)
	local logoScale = Instance.new("UIScale")
	logoScale.Scale = 0.4
	logoScale.Parent = logo
	TweenService:Create(logoScale, TweenInfo.new(0.9, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	task.delay(0.45, function()
		UIKit.PlaySound("Magic")
		UIKit.Burst(root, "Sparkle", 22, Vector2.new(0.5, 0.4), { UI.Gold, UI.Lavender, Color3.new(1, 1, 1) })
		UIKit.Burst(root, "StarBurst", 8, Vector2.new(0.5, 0.4), { UI.NeonPurple, UI.Gold })
	end)
	task.delay(1.2, function()
		TweenService:Create(logoScale, TweenInfo.new(1.8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Scale = 1.03 }):Play()
	end)
	-- 로고 주변에서 계속 반짝이는 별빛 (로딩이 끝날 때까지)
	local twinkling = true
	task.spawn(function()
		task.wait(1)
		local rng = Random.new()
		while twinkling and root.Parent do
			local star = UIKit.Image(root, {
				Name = "Twinkle",
				Image = "Sparkle",
				Pos = UDim2.fromScale(0.5 + rng:NextNumber(-0.3, 0.3), 0.4 + rng:NextNumber(-0.17, 0.17)),
				Anchor = Vector2.new(0.5, 0.5),
				Size = UDim2.fromScale(0.035, 0.035),
				Scale = Enum.ScaleType.Fit,
				Color = if rng:NextNumber() < 0.6 then UI.Gold:Lerp(Color3.new(1, 1, 1), 0.4) else UI.Lavender,
				Transparency = 1,
				Fallback = { UI.Gold },
				Z = 7,
			})
			UIKit.Aspect(star, 1)
			local sc = Instance.new("UIScale")
			sc.Scale = 0.3
			sc.Parent = star
			local prop = if star:IsA("ImageLabel") then "ImageTransparency" else "BackgroundTransparency"
			TweenService:Create(star, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, true), { [prop] = 0 }):Play()
			TweenService:Create(sc, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out, 0, true), { Scale = 1.3 }):Play()
			TweenService:Create(star, TweenInfo.new(0.7), { Rotation = 90 }):Play()
			task.delay(0.75, function()
				star:Destroy()
			end)
			task.wait(rng:NextNumber(0.08, 0.2))
		end
	end)

	local liveBadge = Instance.new("Frame")
	liveBadge.AnchorPoint = Vector2.new(0.5, 0.5)
	liveBadge.Position = UDim2.fromScale(0.5, 0.15)
	liveBadge.Size = UDim2.fromScale(0.09, 0.042)
	liveBadge.BackgroundColor3 = Color3.new(1, 1, 1)
	liveBadge.Parent = root
	UIKit.Corner(liveBadge, 0.5)
	UIKit.Gradient(liveBadge, { UI.Danger, UI.Plum }, 0)
	UIKit.Stroke(liveBadge, UI.Gold, 1.5, 0.2)
	UIKit.Label(liveBadge, { Text = "ON AIR", Pos = UDim2.fromScale(0.1, 0.18), Size = UDim2.fromScale(0.8, 0.64), Font = UI.FontAccent })
	local liveScale = Instance.new("UIScale")
	liveScale.Parent = liveBadge
	TweenService:Create(liveScale, TweenInfo.new(0.8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Scale = 1.08 }):Play()

	-- 프로그레스 바
	local barBack = Instance.new("Frame")
	barBack.Name = "Bar"
	barBack.AnchorPoint = Vector2.new(0.5, 0.5)
	barBack.Position = UDim2.fromScale(0.5, 0.78)
	barBack.Size = UDim2.fromScale(0.46, 0.022)
	barBack.BackgroundColor3 = UI.DeepPurple
	barBack.Parent = root
	UIKit.Corner(barBack, 1)
	UIKit.Stroke(barBack, UI.Gold, 1.5, 0.2)
	-- 바를 감싸는 보라 석재·금테 장식 프레임
	local barFrame = Instance.new("Frame")
	barFrame.Name = "BarFrame"
	barFrame.BackgroundTransparency = 1
	barFrame.AnchorPoint = Vector2.new(0.5, 0.5)
	barFrame.Position = UDim2.fromScale(0.5, 0.79)
	barFrame.Size = UDim2.fromScale(0.5, 0.1)
	barFrame.ZIndex = 0
	barFrame.Parent = root
	local ornate, ornateFill = UIKit.Ornate(barFrame, { MaxScale = 0.35, FillTransparency = 0.25 })
	if ornate and ornateFill then
		UIKit.Gradient(ornateFill, { UI.Plum, UI.DeepPurple }, 90)
		ornate.ZIndex = 0
		ornateFill.ZIndex = 0
	end
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(0, 1)
	fill.BackgroundColor3 = Color3.new(1, 1, 1)
	fill.Parent = barBack
	UIKit.Corner(fill, 1)
	local fillGradient = UIKit.Gradient(fill, { UI.Violet, UI.NeonPurple, UI.Gold }, 0)
	local sparkle = UIKit.Image(fill, { Name = "Spark", Image = "Sparkle", Anchor = Vector2.new(0.5, 0.5), Pos = UDim2.fromScale(1, 0.5), Size = UDim2.fromScale(0.08, 3), Scale = Enum.ScaleType.Fit, Fallback = { Color3.new(1, 1, 1) } })
	UIKit.Aspect(sparkle, 1)
	local percent = UIKit.Label(root, { Name = "Percent", Text = "0%", Pos = UDim2.fromScale(0.5, 0.815), Anchor = Vector2.new(0.5, 0), Size = UDim2.fromScale(0.2, 0.03), Color = UI.SubText })
	local tip = UIKit.Label(root, { Name = "Tip", Text = UI.LoadingTips[1], Pos = UDim2.fromScale(0.5, 0.88), Anchor = Vector2.new(0.5, 0), Size = UDim2.fromScale(0.6, 0.032), Color = UI.SubText, Font = UI.FontBody })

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
			twinkling = false
			conn:Disconnect()
			task.delay(0.25, function()
				local fade = Instance.new("Frame")
				fade.Size = UDim2.fromScale(1, 1)
				fade.BackgroundColor3 = UI.PanelDark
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
