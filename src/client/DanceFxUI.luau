--!strict
-- src/client/DanceFxUI.luau
-- 댄스 EXP 연출 (클라이언트 전용, 판정은 서버 DanceExpService).
--  1) 플로팅 텍스트: Remotes.DanceFx를 받아 춤추는 플레이어 머리 위 BillboardGui에 "+15 EXP", "+2 텐션", "🔥 콤보 x3",
--     황금색 "+50 리액션 보너스!", "LEVEL UP!"이 위로 떠오르며 사라진다 (TweenService).
--  2) 발밑 네온 오라: 모든 플레이어의 DanceLevel Attribute를 보고 Aura.MinLevel 이상이면 발밑에 회전하는 네온 링을 로컬로 그린다.
--  3) 개인 HUD: 화면 오른쪽 위 "댄스 Lv.N" + EXP 바, 레벨업 축하 배너.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local CollectionService = game:GetService("CollectionService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local Remotes = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Remotes"))
local UIKit = require(script.Parent:WaitForChild("UIKit"))

local DanceFxUI = {}

local Dance = Config.DanceExp
local Popup = Dance.Popup
local Aura = Dance.Aura

type AuraTier = { Level: number, Color: Color3, Size: number, Rainbow: boolean? }
type AuraState = { Ring: Part, Inner: Part, Light: PointLight, Rainbow: boolean, Angle: number }

local localPlayer = Players.LocalPlayer
local started = false
local fxFolder: Folder
local hudGui: ScreenGui
local levelLabel: TextLabel
local expFill: Frame
local expLabel: TextLabel
local levelBanner: TextLabel
local bannerToken = 0
local activePopups: { [Player]: number } = {}
local auras: { [Player]: AuraState } = {}
local rng = Random.new()

local function corner(parent: Instance, scale: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(scale, 0)
	c.Parent = parent
end

local function stroke(parent: Instance, color: Color3, thickness: number)
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	s.Parent = parent
end

-- ============================================================
-- 1) 플로팅 텍스트
-- ============================================================

local function spawnPopup(player: Player, text: string, color: Color3, big: boolean, delaySeconds: number)
	task.delay(delaySeconds, function()
		local character = player.Character
		local head = character and character:FindFirstChild("Head")
		if not head or not head:IsA("BasePart") then
			return
		end
		local count = activePopups[player] or 0
		if count >= Popup.MaxActivePerPlayer then
			return
		end
		activePopups[player] = count + 1

		local scale = if big then 1.35 else 1
		local x = rng:NextNumber(-1.2, 1.2)
		local gui = Instance.new("BillboardGui")
		gui.Name = "DancePopup"
		gui.Adornee = head
		gui.AlwaysOnTop = true
		gui.LightInfluence = 0
		gui.MaxDistance = 140
		gui.Size = UDim2.fromScale(Popup.SizeStuds.X * scale, Popup.SizeStuds.Y * scale)
		gui.StudsOffset = Vector3.new(x, Popup.StartOffsetY, 0)

		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Size = UDim2.fromScale(1, 1)
		label.Font = Config.UI.FontBlack
		label.TextScaled = true
		label.Text = text
		label.TextColor3 = color
		label.TextStrokeColor3 = Color3.fromRGB(20, 10, 30)
		label.TextStrokeTransparency = 0.2
		label.Parent = gui
		local s = Instance.new("UIScale")
		s.Scale = 0.4
		s.Parent = label
		gui.Parent = fxFolder

		local info = TweenInfo.new(Popup.Duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		TweenService:Create(s, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		TweenService:Create(gui, info, { StudsOffset = Vector3.new(x, Popup.StartOffsetY + Popup.RiseStuds, 0) }):Play()
		local fade = TweenService:Create(
			label,
			TweenInfo.new(Popup.Duration * 0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, Popup.Duration * 0.55),
			{ TextTransparency = 1, TextStrokeTransparency = 1 }
		)
		fade:Play()
		fade.Completed:Once(function()
			gui:Destroy()
			activePopups[player] = math.max(0, (activePopups[player] or 1) - 1)
		end)
	end)
end

local function showLevelBanner(level: number)
	bannerToken += 1
	local token = bannerToken
	levelBanner.Text = ("댄스 Lv.%d 달성! \n시청자 후원 배율 +%d%%"):format(
		level,
		math.floor((level - 1) * Dance.DonationBonusPerLevel * 100 + 0.5)
	)
	levelBanner.Visible = true
	levelBanner.TextTransparency = 0
	levelBanner.TextStrokeTransparency = 0
	local s = levelBanner:FindFirstChildOfClass("UIScale")
	if s then
		s.Scale = 0.5
		TweenService:Create(s, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end
	task.delay(2.6, function()
		if token ~= bannerToken then
			return
		end
		local tween = TweenService:Create(levelBanner, TweenInfo.new(0.5), { TextTransparency = 1, TextStrokeTransparency = 1 })
		tween:Play()
		tween.Completed:Once(function()
			if token == bannerToken then
				levelBanner.Visible = false
			end
		end)
	end)
end

local function onDanceFx(raw: any)
	if typeof(raw) ~= "table" then
		return
	end
	local player = raw.Player
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return
	end
	local kind = tostring(raw.Kind)
	if kind == "Tick" then
		local exp = tonumber(raw.Exp) or 0
		local tension = tonumber(raw.Tension) or 0
		local combo = tonumber(raw.Combo) or 1
		spawnPopup(player, ("+%d EXP"):format(exp), Popup.ExpColor, false, 0)
		if tension > 0 then
			local tensionText = if tension == math.floor(tension) then ("%d"):format(tension) else ("%.1f"):format(tension)
			spawnPopup(player, ("+%s 텐션"):format(tensionText), Popup.TensionColor, false, 0.18)
		end
		if raw.ComboUp == true and combo >= 2 then
			spawnPopup(player, ("콤보 x%d"):format(combo), Popup.ComboColor, true, 0.34)
		end
	elseif kind == "Reaction" then
		local exp = tonumber(raw.Exp) or 0
		spawnPopup(player, ("+%d 리액션 보너스!"):format(exp), Popup.ReactionColor, true, 0)
	elseif kind == "LevelUp" then
		local level = tonumber(raw.Level) or 1
		spawnPopup(player, ("LEVEL UP! Lv.%d"):format(level), Popup.LevelUpColor, true, 0)
		if player == localPlayer then
			showLevelBanner(level)
		end
	end
end

-- ============================================================
-- 2) 발밑 네온 오라
-- ============================================================

local function auraTier(level: number): AuraTier?
	local best: AuraTier? = nil
	for _, tier in Aura.Tiers do
		if level >= tier.Level then
			best = tier
		end
	end
	return best
end

local function makeRing(name: string, size: number, thickness: number, color: Color3): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = Enum.PartType.Cylinder
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Transparency = Aura.Transparency
	p.Size = Vector3.new(thickness, size, size)
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Parent = fxFolder
	return p
end

local function removeAura(player: Player)
	local state = auras[player]
	if state then
		state.Ring:Destroy()
		state.Inner:Destroy()
		auras[player] = nil
	end
end

local function refreshAura(player: Player)
	local level = player:GetAttribute(Dance.LevelAttribute)
	local tier = if typeof(level) == "number" and level >= Aura.MinLevel then auraTier(level) else nil
	if not tier then
		removeAura(player)
		return
	end
	removeAura(player)
	local ring = makeRing("DanceAura_" .. player.Name, tier.Size, 0.12, tier.Color)
	local inner = makeRing("DanceAuraInner_" .. player.Name, tier.Size * 0.6, 0.08, tier.Color)
	inner.Transparency = math.min(0.9, Aura.Transparency + 0.25)
	local light = Instance.new("PointLight")
	light.Color = tier.Color
	light.Range = Aura.LightRange
	light.Brightness = Aura.LightBrightness
	light.Shadows = false
	light.Parent = ring
	auras[player] = { Ring = ring, Inner = inner, Light = light, Rainbow = tier.Rainbow == true, Angle = 0 }
end

local function updateAuras(dt: number)
	local now = os.clock()
	for player, state in auras do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if root and root:IsA("BasePart") and humanoid and humanoid.Health > 0 then
			state.Angle = (state.Angle + dt * Aura.SpinSpeed) % 360
			-- 발밑 높이 = 루트 중심 - (루트 절반 + HipHeight)
			local footY = root.Position.Y - root.Size.Y / 2 - humanoid.HipHeight + 0.08
			local base = CFrame.new(root.Position.X, footY, root.Position.Z)
				* CFrame.Angles(0, math.rad(state.Angle), math.rad(90))
			state.Ring.CFrame = base
			state.Inner.CFrame = CFrame.new(root.Position.X, footY + 0.02, root.Position.Z)
				* CFrame.Angles(0, -math.rad(state.Angle * 1.5), math.rad(90))
			state.Ring.Transparency = Aura.Transparency
			state.Inner.Transparency = math.min(0.9, Aura.Transparency + 0.25)
			local pulse = 0.5 + 0.5 * math.sin(now * 4)
			state.Light.Brightness = Aura.LightBrightness * (0.6 + 0.4 * pulse)
			if state.Rainbow then
				local color = Color3.fromHSV((now * 0.25) % 1, 0.8, 1)
				state.Ring.Color = color
				state.Inner.Color = color
				state.Light.Color = color
			end
		else
			-- 캐릭터가 없으면 숨긴다
			state.Ring.Transparency = 1
			state.Inner.Transparency = 1
		end
	end
end

local function trackPlayer(player: Player)
	refreshAura(player)
	player:GetAttributeChangedSignal(Dance.LevelAttribute):Connect(function()
		refreshAura(player)
	end)
	player.CharacterAdded:Connect(function()
		refreshAura(player)
	end)
end

-- ============================================================
-- 3) 개인 HUD (댄스 레벨 / EXP 바)
-- ============================================================

local function buildHud()
	hudGui = Instance.new("ScreenGui")
	hudGui.Name = "DanceLevelHUD"
	hudGui.ResetOnSpawn = false
	hudGui.IgnoreGuiInset = false
	hudGui.Parent = localPlayer:WaitForChild("PlayerGui")

	local box = Instance.new("Frame")
	box.Name = "LevelBox"
	box.AnchorPoint = Vector2.new(0, 0)
	box.Position = UDim2.fromScale(0.115, 0.015) -- 방송 HUD 왼쪽 위 [로비로] 옆 (왼쪽 아래는 직급 서열표)
	box.Size = UDim2.fromScale(0.12, 0.055)
	box.BackgroundColor3 = Color3.fromRGB(18, 12, 28)
	box.BackgroundTransparency = 0.15
	box.Parent = hudGui
	-- 퍼플·골드 장식 프레임 (이미지가 없으면 단색 + 민트 테두리)
	local ornate, fill = UIKit.Ornate(box, { MaxScale = 0.3, FillTransparency = 0.12 })
	if ornate and fill then
		box.BackgroundTransparency = 1
		UIKit.Gradient(fill, { Config.UI.Plum, Config.UI.DeepPurple }, 90)
	else
		corner(box, 0.2)
		stroke(box, Color3.fromRGB(120, 255, 170), 1.5)
	end
	local ratio = Instance.new("UISizeConstraint")
	ratio.MinSize = Vector2.new(150, 44)
	ratio.Parent = box

	levelLabel = Instance.new("TextLabel")
	levelLabel.BackgroundTransparency = 1
	levelLabel.Position = UDim2.fromScale(0.06, 0.05)
	levelLabel.Size = UDim2.fromScale(0.88, 0.5)
	levelLabel.Font = Config.UI.Font
	levelLabel.TextScaled = true
	levelLabel.TextXAlignment = Enum.TextXAlignment.Left
	levelLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	levelLabel.Text = "댄스 Lv.1"
	levelLabel.Parent = box

	local bar = Instance.new("Frame")
	bar.Position = UDim2.fromScale(0.06, 0.6)
	bar.Size = UDim2.fromScale(0.88, 0.28)
	bar.BackgroundColor3 = Color3.fromRGB(40, 35, 55)
	bar.Parent = box
	corner(bar, 0.5)

	expFill = Instance.new("Frame")
	expFill.Size = UDim2.fromScale(0, 1)
	expFill.BackgroundColor3 = Color3.fromRGB(120, 255, 170)
	expFill.Parent = bar
	corner(expFill, 0.5)
	UIKit.SkinGauge(bar, expFill, "Growth")

	expLabel = Instance.new("TextLabel")
	expLabel.BackgroundTransparency = 1
	expLabel.Size = UDim2.fromScale(1, 1)
	expLabel.Font = Config.UI.Font
	expLabel.TextScaled = true
	expLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	expLabel.TextStrokeTransparency = 0.4
	expLabel.ZIndex = 2
	expLabel.Parent = bar

	levelBanner = Instance.new("TextLabel")
	levelBanner.Name = "LevelUpBanner"
	levelBanner.AnchorPoint = Vector2.new(0.5, 0.5)
	levelBanner.Position = UDim2.fromScale(0.5, 0.24)
	levelBanner.Size = UDim2.fromScale(0.5, 0.12)
	levelBanner.BackgroundTransparency = 1
	levelBanner.Font = Config.UI.FontBlack
	levelBanner.TextScaled = true
	levelBanner.TextColor3 = Popup.LevelUpColor
	levelBanner.TextStrokeColor3 = Color3.fromRGB(60, 20, 80)
	levelBanner.TextStrokeTransparency = 0
	levelBanner.Visible = false
	levelBanner.Parent = hudGui
	local s = Instance.new("UIScale")
	s.Parent = levelBanner
end

local function refreshHud()
	local level = localPlayer:GetAttribute(Dance.LevelAttribute)
	local exp = localPlayer:GetAttribute(Dance.ExpAttribute)
	local nextExp = localPlayer:GetAttribute(Dance.ExpNextAttribute)
	local lv = if typeof(level) == "number" then level else 1
	local e = if typeof(exp) == "number" then exp else 0
	local n = if typeof(nextExp) == "number" then nextExp else 0
	levelLabel.Text = ("댄스 Lv.%d"):format(lv)
	if n <= 0 then
		expFill.Size = UDim2.fromScale(1, 1)
		expLabel.Text = "MAX"
	else
		TweenService:Create(expFill, TweenInfo.new(0.25), { Size = UDim2.fromScale(math.clamp(e / n, 0, 1), 1) }):Play()
		expLabel.Text = ("%d / %d EXP"):format(e, n)
	end
	local tier = auraTier(lv)
	local color = if tier and lv >= Aura.MinLevel then tier.Color else Color3.fromRGB(120, 255, 170)
	expFill.BackgroundColor3 = color
end

-- ============================================================
-- Public API
-- ============================================================

function DanceFxUI.Init()
	if started then
		return
	end
	started = true

	fxFolder = Instance.new("Folder")
	fxFolder.Name = "DanceFxLocal"
	fxFolder.Parent = workspace

	buildHud()
	refreshHud()
	for _, name in { Dance.LevelAttribute, Dance.ExpAttribute, Dance.ExpNextAttribute } do
		localPlayer:GetAttributeChangedSignal(name):Connect(refreshHud)
	end

	Players.PlayerAdded:Connect(trackPlayer)
	Players.PlayerRemoving:Connect(function(player)
		removeAura(player)
		activePopups[player] = nil
	end)
	for _, player in Players:GetPlayers() do
		trackPlayer(player)
	end

	Remotes.GetEvent(Remotes.Names.DanceFx).OnClientEvent:Connect(onDanceFx)
	RunService.RenderStepped:Connect(updateAuras)

	-- 무지개 네온 머리띠 (서버 ItemService가 "RainbowCosmetic" 태그 + RainbowOffset 속성을 붙인다): 로컬에서 색 순환
	local rainbowParts: { [BasePart]: number } = {}
	local function addRainbow(inst: Instance)
		if inst:IsA("BasePart") then
			local offset = inst:GetAttribute("RainbowOffset")
			rainbowParts[inst] = if typeof(offset) == "number" then offset else 0
		end
	end
	for _, inst in CollectionService:GetTagged("RainbowCosmetic") do
		addRainbow(inst)
	end
	CollectionService:GetInstanceAddedSignal("RainbowCosmetic"):Connect(addRainbow)
	CollectionService:GetInstanceRemovedSignal("RainbowCosmetic"):Connect(function(inst)
		if inst:IsA("BasePart") then
			rainbowParts[inst] = nil
		end
	end)
	local rainbowAccum = 0
	RunService.Heartbeat:Connect(function(dt)
		rainbowAccum += dt
		if rainbowAccum < 1 / 20 then
			return
		end
		rainbowAccum = 0
		local t = os.clock() * 0.35
		for part, offset in rainbowParts do
			part.Color = Color3.fromHSV((t + offset) % 1, 0.85, 1)
		end
	end)
end

return DanceFxUI
