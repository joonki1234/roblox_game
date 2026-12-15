--!strict
-- src/client/LoadingScreen.luau
-- 1단계 로딩 화면 (첫인상 기선제압):
--  - 배경: 타이틀 로고가 박힌 스타트 씬 일러스트(Config.Assets.Images.StartScene)를 화면 꽉 차게 (코드 타이틀 없음)
--  - 프로그레스 바: 보라 석재·금테 장식 프레임 안에서 차오르는 금빛 바 → 다 차면 [GAME START] 버튼으로 바뀐다
--  - 로비 BGM은 StudioSoundController가 로딩 시작과 함께 튼다.
--  - ContentProvider:PreloadAsync로 Config.Assets의 이미지·사운드를 미리 받아 진행률로 쓴다(최소 Config.UI.LoadingMinSeconds).
--  - [GAME START]를 누르면 페이드 아웃하고 onDone()을 부른다(다음: 접속 보상 모달).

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
	-- 음악은 첫 로비 곡과 후원 효과음만 미리 받는다 (나머지 곡은 StudioSoundController가 재생 직전에 받는다)
	add(Config.Audio.LobbyPlaylist[1])
	add(Config.Audio.AirHorn)
	add(Config.Audio.Fanfare)
	add(Config.Audio.Ding)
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

	-- 스타트 씬: 타이틀 로고가 박힌 전체 화면 일러스트(StartScene)를 꽉 차게. 코드 타이틀은 겹치지 않는다.
	local scene = UIKit.Image(root, { Name = "StartScene", Image = "StartScene", Transparency = 0, Scale = Enum.ScaleType.Crop, Fallback = { UI.Plum, UI.PanelDark } })
	scene.ZIndex = 1
	-- 아래쪽만 살짝 어둡게 (버튼·진행 바 가독성)
	local shade = Instance.new("Frame")
	shade.Name = "BottomShade"
	shade.Size = UDim2.fromScale(1, 1)
	shade.BackgroundColor3 = Color3.new(0, 0, 0)
	shade.BorderSizePixel = 0
	shade.ZIndex = 2
	shade.Parent = root
	UIKit.Gradient(shade, { Color3.new(0, 0, 0), Color3.new(0, 0, 0) }, 90, NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.7, 1),
		NumberSequenceKeypoint.new(1, 0.35),
	}))
	local twinkling = true

	-- 프로그레스 바
	local barBack = Instance.new("Frame")
	barBack.Name = "Bar"
	barBack.AnchorPoint = Vector2.new(0.5, 0.5)
	barBack.Position = UDim2.fromScale(0.5, 0.86)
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
	barFrame.Position = UDim2.fromScale(0.5, 0.87)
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
	if UIKit.Asset("GaugeFillGrowth") ~= "" then
		fillGradient.Enabled = false
		UIKit.SkinGauge(barBack, fill, "Growth")
	end
	local sparkle = UIKit.Image(fill, { Name = "Spark", Image = "Sparkle", Anchor = Vector2.new(0.5, 0.5), Pos = UDim2.fromScale(1, 0.5), Size = UDim2.fromScale(0.08, 3), Scale = Enum.ScaleType.Fit, Fallback = { Color3.new(1, 1, 1) } })
	UIKit.Aspect(sparkle, 1)
	local percent = UIKit.Label(root, { Name = "Percent", Text = "0%", Pos = UDim2.fromScale(0.5, 0.895), Anchor = Vector2.new(0.5, 0), Size = UDim2.fromScale(0.2, 0.03), Color = UI.SubText, Z = 5 })
	local tip = UIKit.Label(root, { Name = "Tip", Text = UI.LoadingTips[1], Pos = UDim2.fromScale(0.5, 0.94), Anchor = Vector2.new(0.5, 0), Size = UDim2.fromScale(0.6, 0.032), Color = UI.SubText, Font = UI.FontBody, Z = 5 })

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
			-- 로딩 완료: 진행 바 대신 [GAME START] 버튼 (눌러야 다음 화면으로)
			barBack.Visible = false
			barFrame.Visible = false
			percent.Visible = false
			tip.Visible = false
			local start = UIKit.Button(root, { Name = "GameStart", Text = "GAME START", Pos = UDim2.fromScale(0.5, 0.915), Anchor = Vector2.new(0.5, 0.5), Size = UDim2.fromScale(0.24, 0.085), Style = "Gold", Skin = "Main", Icon = "IconStar", Z = 10 })
			local pulse = start:FindFirstChild("Skin")
			if pulse and pulse:IsA("ImageLabel") then
				TweenService:Create(pulse, TweenInfo.new(0.8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { ImageColor3 = Color3.fromRGB(255, 225, 150) }):Play()
			end
			local scale = Instance.new("UIScale")
			scale.Parent = start
			TweenService:Create(scale, TweenInfo.new(0.9, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Scale = 1.05 }):Play()
			start.Activated:Once(function()
			start.Active = false
			UIKit.PlaySound("Magic")
			task.delay(0.1, function()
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
			end)
		end
	end)
end

return LoadingScreen
