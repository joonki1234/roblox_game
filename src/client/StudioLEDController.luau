--!strict
-- src/client/StudioLEDController.luau
-- 5면 LED 스튜디오 연출 재생 (클라이언트 전용, 표시만 한다).
-- 서버 StageThemeService가 ReplicatedStorage Attribute로 알려 주는 테마(Default / Common / Rare / Epic / Mythic)에 맞춰
--  - 바닥·좌우 벽·천장 네온 LED(Tags.LED): 팔레트 색 + 패턴(Wave/Pulse/Chase/Strobe/Rainbow) + 속도
--  - 뒤쪽 벽 세로 이퀄라이저(Tags.Equalizer), 좌우 스크린 이퀄라이저 막대(Tags.ScreenEq)
--  - 천장 스포트라이트·빔 색/밝기/스윕 속도(Tags.Spot)
--  - LED 스크린 배경 그라데이션(Tags.Screen), 리액션 이모지(Tags.Reaction), 서버 랙 LED 점멸(Tags.RackLED)
--  - Lighting Bloom 세기 / ColorCorrection 색조
-- 를 애니메이션한다. 테마가 바뀌면 TransitionTime 동안 색을 블렌드해 부드럽게 전환·복귀한다.
-- 서버 파트는 StreamingEnabled로 늦게 들어올 수 있으므로 태그 추가/제거 신호로 목록을 유지한다.

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local StudioLEDController = {}

local Tags = Config.Studio.Tags
local Themes = Config.StageThemes
local Attrs = Themes.Attributes
local TAU = math.pi * 2
local DARK = Color3.fromRGB(10, 8, 16)
local Comfort = Config.Studio.Comfort

type ThemeSpec = typeof(Themes.Themes.Default)

type Palette = {
	Primary: Color3,
	Secondary: Color3,
	Accent: Color3,
	Tint: Color3,
	Bloom: number,
	SpotBrightness: number,
	EqEnergy: number,
}

type LedInfo = { U: number, Slot: string }
type EqInfo = { U: number, Level: number }

type SpotState = {
	Light: SpotLight?,
	Beam: Beam?,
	EndAttachment: Attachment?,
	Sign: number,
	Index: number,
}

local started = false

-- 태그별 대상 목록
local ledParts: { [BasePart]: LedInfo } = {}
local eqSegments: { [BasePart]: EqInfo } = {}
local spots: { [BasePart]: SpotState } = {}
local screens: { [GuiObject]: UIGradient } = {}
local screenBars: { [GuiObject]: number } = {} -- 막대 -> EqU
local reactionLayers: { [GuiObject]: boolean } = {}
local rackLeds: { [BasePart]: boolean } = {}

-- 테마 상태
local fromPalette: Palette
local toPalette: Palette
local blendStart = 0
local themeName = Themes.DefaultTheme
local theme: ThemeSpec = Themes.Themes[Themes.DefaultTheme]
local patternPhase = 0
local beamPhase = 0
local gradientRotation = 0
local lastHype = 0
local boost = 1 -- 장착 시그 등급 화려함 배율 (Attrs.Boost)
local nextAmbientReaction = 0
local accumulator = 0

local rng = Random.new()
local currentPattern = theme.Pattern -- 시그 전용 LED 패턴(SigPattern)이 있으면 덮어쓴다
local channelMood: { Primary: Color3, Secondary: Color3, Tint: Color3 }? = nil -- 내가 고른 방송 채널 무드 (로컬)
local CHANNEL_MOOD_WEIGHT = 0.55 -- 기본 테마에 채널 무드를 섞는 비율

local function paletteOf(t: ThemeSpec): Palette
	return {
		Primary = t.Primary,
		Secondary = t.Secondary,
		Accent = t.Accent,
		Tint = t.Tint,
		Bloom = t.BloomIntensity,
		SpotBrightness = t.SpotBrightness,
		EqEnergy = t.EqEnergy,
	}
end

local function lerpPalette(a: Palette, b: Palette, alpha: number): Palette
	return {
		Primary = a.Primary:Lerp(b.Primary, alpha),
		Secondary = a.Secondary:Lerp(b.Secondary, alpha),
		Accent = a.Accent:Lerp(b.Accent, alpha),
		Tint = a.Tint:Lerp(b.Tint, alpha),
		Bloom = a.Bloom + (b.Bloom - a.Bloom) * alpha,
		SpotBrightness = a.SpotBrightness + (b.SpotBrightness - a.SpotBrightness) * alpha,
		EqEnergy = a.EqEnergy + (b.EqEnergy - a.EqEnergy) * alpha,
	}
end

local function currentPalette(now: number): Palette
	local alpha = math.clamp((now - blendStart) / Themes.TransitionTime, 0, 1)
	-- 부드러운 감속 블렌드
	alpha = 1 - (1 - alpha) * (1 - alpha)
	return lerpPalette(fromPalette, toPalette, alpha)
end

local function frac(x: number): number
	return x - math.floor(x)
end

-- 패턴 밝기(0~1). u = LED 위치 위상, phase = 누적 패턴 위상
local function intensity(pattern: string, phase: number, u: number): number
	if pattern == "Pulse" then
		local beat = frac(phase)
		return 1 - beat * 0.85
	elseif pattern == "Chase" then
		return if frac(phase - u * 2) < 0.3 then 1 else 0.18
	elseif pattern == "Strobe" then
		local flash = if frac(phase * 2) < 0.5 then 1 else 0.15
		return flash * (0.55 + 0.45 * math.sin(TAU * (phase - u)))
	elseif pattern == "Rainbow" then
		return 0.6 + 0.4 * math.sin(TAU * (phase * 1.5 - u))
	elseif pattern == "Royal" then
		-- 프리미엄(로벅스) 전용: 5면 전체를 빠르게 훑는 황금 광택 + 박자마다 번쩍이는 하이라이트
		local sweep = 0.5 + 0.5 * math.sin(TAU * (phase * 1.3 - u * 3))
		local flash = if frac(phase) < 0.12 then 1 else 0
		return math.max(0.35 + 0.65 * sweep * sweep, flash)
	end
	-- Wave (기본)
	return 0.5 + 0.5 * math.sin(TAU * (phase - u))
end

local function slotColor(palette: Palette, slot: string): Color3
	if slot == "Secondary" then
		return palette.Secondary
	elseif slot == "Accent" then
		return palette.Accent
	end
	return palette.Primary
end

local function eqLevel(u: number, energy: number): number
	local n = math.noise(u * 3.1, patternPhase * 0.9, 0.5) -- -0.5~0.5 근처
	local wave = 0.5 + 0.5 * math.sin(TAU * (patternPhase * 0.7 + u * 1.3))
	return math.clamp(0.08 + energy * (0.55 * wave + 0.45 + n), 0.05, 1)
end

-- ============================================================
-- 태그 추적
-- ============================================================

local function numberAttr(inst: Instance, name: string, default: number): number
	local value = inst:GetAttribute(name)
	return if typeof(value) == "number" then value else default
end

local function trackTag(tag: string, onAdd: (Instance) -> (), onRemove: (Instance) -> ())
	for _, inst in CollectionService:GetTagged(tag) do
		onAdd(inst)
	end
	CollectionService:GetInstanceAddedSignal(tag):Connect(onAdd)
	CollectionService:GetInstanceRemovedSignal(tag):Connect(onRemove)
end

local function setupTracking()
	trackTag(Tags.LED, function(inst)
		if inst:IsA("BasePart") then
			local slot = inst:GetAttribute("LEDSlot")
			ledParts[inst] = {
				U = numberAttr(inst, "LEDU", 0),
				Slot = if typeof(slot) == "string" then slot else "Primary",
			}
		end
	end, function(inst)
		ledParts[inst :: any] = nil
	end)

	trackTag(Tags.Equalizer, function(inst)
		if inst:IsA("BasePart") then
			eqSegments[inst] = { U = numberAttr(inst, "EqU", 0), Level = numberAttr(inst, "EqLevel", 0) }
		end
	end, function(inst)
		eqSegments[inst :: any] = nil
	end)

	trackTag(Tags.Spot, function(inst)
		if not inst:IsA("BasePart") then
			return
		end
		local beam = inst:FindFirstChildOfClass("Beam")
		spots[inst] = {
			Light = inst:FindFirstChildOfClass("SpotLight"),
			Beam = beam,
			EndAttachment = if beam then beam.Attachment1 else nil,
			Sign = numberAttr(inst, "SweepSign", 1),
			Index = numberAttr(inst, "SpotIndex", 1),
		}
	end, function(inst)
		spots[inst :: any] = nil
	end)

	trackTag(Tags.Screen, function(inst)
		if inst:IsA("GuiObject") then
			local gradient = inst:FindFirstChildOfClass("UIGradient")
			if not gradient then
				gradient = Instance.new("UIGradient")
				gradient.Parent = inst
			end
			screens[inst] = gradient :: UIGradient
		end
	end, function(inst)
		screens[inst :: any] = nil
	end)

	trackTag(Tags.ScreenEq, function(inst)
		if inst:IsA("GuiObject") then
			screenBars[inst] = numberAttr(inst, "EqU", 0)
		end
	end, function(inst)
		screenBars[inst :: any] = nil
	end)

	trackTag(Tags.Reaction, function(inst)
		if inst:IsA("GuiObject") then
			reactionLayers[inst] = true
		end
	end, function(inst)
		reactionLayers[inst :: any] = nil
	end)

	trackTag(Tags.RackLED, function(inst)
		if inst:IsA("BasePart") then
			rackLeds[inst] = true
		end
	end, function(inst)
		rackLeds[inst :: any] = nil
	end)
end

-- ============================================================
-- 리액션 이모지
-- ============================================================

local function spawnReaction(layer: GuiObject, big: boolean)
	if not layer.Visible or not layer:IsDescendantOf(game) then
		return
	end
	local emojis = Themes.ReactionEmojis
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Font = Config.UI.FontBlack
	label.TextScaled = true
	label.Text = emojis[rng:NextInteger(1, #emojis)]
	label.TextColor3 = slotColor(toPalette, if rng:NextNumber() < 0.5 then "Accent" else "Secondary")
	local size = if big then rng:NextNumber(0.1, 0.16) else rng:NextNumber(0.06, 0.1)
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Size = UDim2.fromScale(size * 1.6, size)
	local x = rng:NextNumber(0.05, 0.95)
	label.Position = UDim2.fromScale(x, 1.05)
	label.ZIndex = 1
	label.Parent = layer

	local duration = rng:NextNumber(1.6, 2.6)
	local tween = TweenService:Create(label, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Position = UDim2.fromScale(x + rng:NextNumber(-0.08, 0.08), rng:NextNumber(0.05, 0.4)),
		TextTransparency = 1,
		Rotation = rng:NextNumber(-25, 25),
	})
	tween:Play()
	tween.Completed:Once(function()
		label:Destroy()
	end)
end

local function burstReactions(count: number, big: boolean)
	for layer in reactionLayers do
		for _ = 1, count do
			spawnReaction(layer, big)
		end
	end
end

-- ============================================================
-- 테마 전환
-- ============================================================

local function colorAttr(name: string): Color3?
	local v = ReplicatedStorage:GetAttribute(name)
	return if typeof(v) == "Color3" then v else nil
end

-- 목표 팔레트: 시그 중이면 시그 전용 색(SigPrimary/SigSecondary), 평소에는 채널 무드를 섞은 기본 테마
local function targetPalette(name: string, spec: ThemeSpec): Palette
	local palette = paletteOf(spec)
	if name ~= Themes.DefaultTheme then
		local p1 = colorAttr(Attrs.SigPrimary)
		local p2 = colorAttr(Attrs.SigSecondary)
		if p1 then
			palette.Primary = p1
			palette.Accent = palette.Accent:Lerp(p1:Lerp(Color3.new(1, 1, 1), 0.35), 0.5)
		end
		if p2 then
			palette.Secondary = p2
		end
	else
		local mood = channelMood
		if mood then
			palette.Primary = palette.Primary:Lerp(mood.Primary, CHANNEL_MOOD_WEIGHT)
			palette.Secondary = palette.Secondary:Lerp(mood.Secondary, CHANNEL_MOOD_WEIGHT)
			palette.Tint = palette.Tint:Lerp(mood.Tint, CHANNEL_MOOD_WEIGHT)
		end
	end
	return palette
end

local function applyTheme(name: string)
	local nextTheme = Themes.Themes[name] or Themes.Themes[Themes.DefaultTheme]
	local now = os.clock()
	fromPalette = currentPalette(now) -- 블렌드 도중 바뀌어도 튀지 않게 현재 색에서 출발
	toPalette = targetPalette(name, nextTheme)
	blendStart = now
	local sigPattern = ReplicatedStorage:GetAttribute(Attrs.SigPattern)
	currentPattern = if name ~= Themes.DefaultTheme and typeof(sigPattern) == "string" and sigPattern ~= ""
		then sigPattern
		else nextTheme.Pattern
	if name ~= themeName and name ~= Themes.DefaultTheme then
		-- 시그 발동/등급 상승 순간 리액션 폭발
		burstReactions(6, true)
	end
	themeName = name
	theme = nextTheme
	lastHype = 0
	if boost > 1.01 and name ~= Themes.DefaultTheme then
		-- 희귀 시그: 등급 전환 순간 리액션을 더 터뜨린다
		burstReactions(math.floor((boost - 1) * 10), true)
	end
end

local function readTheme()
	local rawBoost = ReplicatedStorage:GetAttribute(Attrs.Boost)
	boost = if typeof(rawBoost) == "number" then math.max(1, rawBoost) else 1
	local grade = ReplicatedStorage:GetAttribute(Attrs.Grade)
	applyTheme(if typeof(grade) == "string" then grade else Themes.DefaultTheme)
end

-- ============================================================
-- 프레임 업데이트
-- ============================================================

-- 로벅스 연출(대표석 즉시 착석 등): 서버 StageThemeService.Flash가 알린 색·패턴으로 잠깐 5면 전체를 덮는다
local FlashAttrs = Config.Monetization.FlashAttributes
local flashUntil = 0
local flashPrimary = Color3.fromRGB(255, 200, 50)
local flashSecondary = Color3.fromRGB(255, 245, 210)
local flashPattern = "Royal"

local function readFlash()
	local seconds = ReplicatedStorage:GetAttribute(FlashAttrs.Until)
	local p1 = ReplicatedStorage:GetAttribute(FlashAttrs.Primary)
	local p2 = ReplicatedStorage:GetAttribute(FlashAttrs.Secondary)
	local pattern = ReplicatedStorage:GetAttribute(FlashAttrs.Pattern)
	if typeof(p1) == "Color3" then
		flashPrimary = p1
	end
	if typeof(p2) == "Color3" then
		flashSecondary = p2
	end
	flashPattern = if typeof(pattern) == "string" and pattern ~= "" then pattern else "Royal"
	flashUntil = os.clock() + (if typeof(seconds) == "number" then seconds else 6)
	burstReactions(12, true)
end

local function update(dt: number)
	local now = os.clock()
	local palette = currentPalette(now)
	local pattern = currentPattern
	if now < flashUntil then
		palette.Primary = flashPrimary
		palette.Secondary = flashSecondary
		palette.Accent = flashPrimary:Lerp(Color3.new(1, 1, 1), 0.4)
		palette.EqEnergy = 1
		palette.Bloom = math.max(palette.Bloom, 0.8)
		pattern = flashPattern
	end
	local fx = if themeName ~= Themes.DefaultTheme then boost else 1
	if fx > 1 then
		-- 희귀 시그 ThemeBoost: 이퀄라이저·Bloom·스포트라이트를 조금 더 키운다 (Bloom은 눈부심 완화 상한 1 안에서)
		palette.EqEnergy = math.min(1, palette.EqEnergy * fx)
		palette.Bloom = math.min(1, palette.Bloom * (1 + (fx - 1) * 0.5))
		palette.SpotBrightness *= 1 + (fx - 1) * 0.4
	end
	patternPhase += dt * theme.Speed * fx
	beamPhase += dt * TAU / math.max(0.2, theme.BeamSweepTime / fx)
	gradientRotation = (gradientRotation + dt * (20 + theme.Speed * fx * 40)) % 360
	local rainbow = pattern == "Rainbow"

	-- 네온 LED
	for p, info in ledParts do
		local u = info.U
		local base = if rainbow then Color3.fromHSV(frac(patternPhase * 0.25 + u), 0.85, 1) else slotColor(palette, info.Slot)
		local b = intensity(pattern, patternPhase, u)
		-- 눈부심 완화: 원색까지 올리지 않고 Comfort.LEDPeak까지만 밝힌다.
		p.Color = DARK:Lerp(base, (Comfort.LEDFloor + (1 - Comfort.LEDFloor) * b) * Comfort.LEDPeak)
	end

	-- 뒤쪽 벽 이퀄라이저
	local columnLevels: { [number]: number } = {}
	for seg, info in eqSegments do
		local level = info.Level
		local columnLevel = columnLevels[info.U]
		if not columnLevel then
			columnLevel = eqLevel(info.U, palette.EqEnergy)
			columnLevels[info.U] = columnLevel
		end
		if level <= columnLevel then
			seg.Color = if rainbow
				then Color3.fromHSV(frac(patternPhase * 0.25 + level * 0.5), 0.9, 1)
				else palette.Primary:Lerp(palette.Accent, level)
			seg.Transparency = 0
		else
			seg.Color = DARK
			seg.Transparency = 0.55
		end
	end

	-- 스포트라이트 & 빔
	local strobeOn = pattern ~= "Strobe" or frac(patternPhase * 2) < 0.5
	for _, s in spots do
		local color = if rainbow
			then Color3.fromHSV(frac(patternPhase * 0.25 + s.Index * 0.1), 0.85, 1)
			else (if s.Index % 2 == 0 then palette.Secondary else palette.Primary)
		if s.Light then
			s.Light.Color = color
			s.Light.Brightness = if strobeOn then palette.SpotBrightness else palette.SpotBrightness * Comfort.StrobeOffRatio
		end
		if s.Beam then
			s.Beam.Color = ColorSequence.new(color)
		end
		if s.EndAttachment then
			local sweep = Config.Studio.BeamSweep * s.Sign
			local t = beamPhase + s.Index * 0.7
			s.EndAttachment.Position = Vector3.new(math.sin(t) * sweep, 0, math.cos(t * 0.5) * sweep * 0.4)
		end
	end

	-- LED 스크린 배경 그라데이션
	local gradientColors = ColorSequence.new({
		ColorSequenceKeypoint.new(0, DARK),
		ColorSequenceKeypoint.new(0.35, palette.Primary),
		ColorSequenceKeypoint.new(0.65, palette.Secondary),
		ColorSequenceKeypoint.new(1, DARK),
	})
	for frame, gradient in screens do
		gradient.Color = gradientColors
		gradient.Rotation = gradientRotation
		local stroke = frame:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Color = palette.Accent:Lerp(DARK, 1 - intensity(pattern, patternPhase, 0))
		end
	end

	-- 스크린 이퀄라이저 막대
	for bar, u in screenBars do
		local level = eqLevel(u, math.max(0.4, palette.EqEnergy))
		bar.Size = UDim2.fromScale(bar.Size.X.Scale, level)
		bar.BackgroundColor3 = if rainbow then Color3.fromHSV(frac(patternPhase * 0.25 + u), 0.85, 1) else palette.Primary:Lerp(palette.Accent, level)
	end

	-- 서버 랙 LED 무작위 점멸
	for led in rackLeds do
		if rng:NextNumber() < 0.06 then
			led.Transparency = if led.Transparency > 0.3 then 0 else 0.75
		end
	end

	-- 조명 효과 (로컬)
	local bloom = Lighting:FindFirstChild(Config.Studio.BloomName)
	if bloom and bloom:IsA("BloomEffect") then
		bloom.Intensity = palette.Bloom
	end
	local cc = Lighting:FindFirstChild(Config.Studio.ColorCorrectionName)
	if cc and cc:IsA("ColorCorrectionEffect") then
		cc.TintColor = palette.Tint
	end

	-- 시그 중 잔잔한 리액션
	if themeName ~= Themes.DefaultTheme and now >= nextAmbientReaction then
		nextAmbientReaction = now + Themes.AmbientReactionInterval / fx
		burstReactions(1, false)
	end
end

-- ============================================================
-- Public API
-- ============================================================

-- 방송 채널(혼성/남자/여자) 무드: 평소 LED·색보정에 채널 색을 섞는다 (내 화면에서만, 서버 무대 테마는 그대로)
function StudioLEDController.SetChannelMood(channelId: string)
	local spec = nil
	for _, ch in Config.Channels.List do
		if ch.Id == channelId then
			spec = ch
		end
	end
	if spec then
		channelMood = { Primary = spec.MoodPrimary, Secondary = spec.MoodSecondary, Tint = spec.MoodTint }
	else
		channelMood = nil
	end
	if started and themeName == Themes.DefaultTheme then
		local now = os.clock()
		fromPalette = currentPalette(now)
		toPalette = targetPalette(themeName, theme)
		blendStart = now
	end
end

function StudioLEDController.Init()
	if started then
		return
	end
	started = true

	local defaultPalette = paletteOf(Themes.Themes[Themes.DefaultTheme])
	fromPalette = defaultPalette
	toPalette = defaultPalette

	setupTracking()
	readTheme()

	-- Seq는 서버가 테마 값을 모두 쓴 뒤 마지막에 올린다.
	ReplicatedStorage:GetAttributeChangedSignal(Attrs.Seq):Connect(readTheme)
	ReplicatedStorage:GetAttributeChangedSignal(FlashAttrs.Seq):Connect(readFlash)
	ReplicatedStorage:GetAttributeChangedSignal(Attrs.Hype):Connect(function()
		local hype = ReplicatedStorage:GetAttribute(Attrs.Hype)
		if typeof(hype) ~= "number" then
			return
		end
		if hype > lastHype and themeName ~= Themes.DefaultTheme then
			burstReactions(math.min(3, hype - lastHype + 1), true)
		end
		lastHype = hype
	end)

	local step = 1 / Themes.UpdateRate
	RunService.Heartbeat:Connect(function(dt)
		accumulator += dt
		if accumulator < step then
			return
		end
		local elapsed = accumulator
		accumulator = 0
		update(elapsed)
	end)
end

return StudioLEDController
