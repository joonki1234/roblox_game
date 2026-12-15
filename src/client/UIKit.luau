--!strict
-- src/client/UIKit.luau
-- 코드 UI 공통 키트. 외부 .rbxm 없이 ScreenGui를 바로 그린다 (CLAUDE.md Procedural & Safe UI).
--  - 럭셔리 퍼플 테마: 모든 버튼·패널·모달·칩은 Config.UI 팔레트(딥 퍼플·바이올렛·라벤더·골드)만 쓴다.
--    버튼 Color는 "강조색" 힌트일 뿐이고, 몸통은 항상 보라 계열(밝기만 반영)이라 무지개색 버튼이 나오지 않는다.
--    Style = "Primary"(기본 바이올렛) | "Gold"(핵심 CTA) | "Ghost"(보조) | "Danger"(취소·닫기)
--  - 질감: Config.Assets.Images.ButtonTexture/PanelTexture(보라 틴트 ImageLabel) + UIGradient 광택. 이미지가 없으면 그라데이션만
--  - 버튼 hover/press 애니메이션 + 클릭 효과음, 모달(어두운 배경 + 팝인), 토스트, 화면 파티클 버스트, 금빛 타이틀 로고, 숫자 포맷
--  - TopInset: Roblox 기본 상단 바(메뉴·채팅 버튼) 높이. 로비처럼 IgnoreGuiInset 화면의 상단 UI를 그 아래로 내린다.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local UIKit = {}

local UI = Config.UI
local Images = Config.Assets.Images :: any
local player = Players.LocalPlayer
local rng = Random.new()

UIKit.Colors = UI

-- ============================================================
-- 기본 장식
-- ============================================================

function UIKit.Corner(parent: Instance, scale: number?, offset: number?): UICorner
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(scale or 0, offset or 0)
	c.Parent = parent
	return c
end

function UIKit.Stroke(parent: Instance, color: Color3, thickness: number?, transparency: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness or 1.5
	s.Transparency = transparency or 0
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
	return s
end

function UIKit.Gradient(parent: Instance, colors: { Color3 }, rotation: number?, transparency: NumberSequence?): UIGradient
	local g = Instance.new("UIGradient")
	local keys = {}
	for i, c in colors do
		table.insert(keys, ColorSequenceKeypoint.new(if #colors == 1 then 0 else (i - 1) / (#colors - 1), c))
	end
	if #keys == 1 then
		table.insert(keys, ColorSequenceKeypoint.new(1, colors[1]))
	end
	g.Color = ColorSequence.new(keys)
	g.Rotation = rotation or 90
	if transparency then
		g.Transparency = transparency
	end
	g.Parent = parent
	return g
end

function UIKit.Padding(parent: Instance, scale: number)
	local p = Instance.new("UIPadding")
	p.PaddingLeft = UDim.new(scale, 0)
	p.PaddingRight = UDim.new(scale, 0)
	p.PaddingTop = UDim.new(scale, 0)
	p.PaddingBottom = UDim.new(scale, 0)
	p.Parent = parent
end

function UIKit.Aspect(parent: Instance, ratio: number)
	local a = Instance.new("UIAspectRatioConstraint")
	a.AspectRatio = ratio
	a.Parent = parent
end

-- 이미지 슬롯 이름(Config.Assets.Images 키) 또는 rbxassetid 문자열 -> 실제 이미지 ("" = 없음)
function UIKit.Asset(nameOrId: string?): string
	if not nameOrId or nameOrId == "" then
		return ""
	end
	if string.find(nameOrId, "://", 1, true) then
		return nameOrId
	end
	local v = Images[nameOrId]
	return if typeof(v) == "string" then v else ""
end

-- ============================================================
-- 위젯
-- ============================================================

export type LabelProps = {
	Name: string?,
	Text: string?,
	Pos: UDim2?,
	Size: UDim2?,
	Color: Color3?,
	Font: Enum.Font?,
	Align: Enum.TextXAlignment?,
	Rich: boolean?,
	Z: number?,
	Anchor: Vector2?,
	Wrap: boolean?,
	Face: string?, -- "Script"(Parisienne) | "ScriptBold"(Dancing Script Bold): 영문·숫자 전용 필기체
}

-- 필기체 적용 (영문·숫자 전용). bold = Dancing Script Bold, 아니면 Parisienne
-- 필기체(Parisienne·Dancing Script)에는 한글 글리프가 없어 □로 깨진다.
-- 글자에 ASCII 밖 문자(한글 등)가 하나라도 있으면 한글 지원 폰트(원래 Font)로, 영문·숫자만이면 필기체로 자동 분기한다.
-- 글자가 나중에 바뀌어도(Text 변경) 다시 판정한다.
local function isAscii(text: string): boolean
	return string.find(text, "[\128-\255]") == nil
end

local function bindScriptFace(label: TextLabel | TextButton, face: Font, fallback: Enum.Font)
	local function apply()
		if isAscii(label.Text) then
			label.FontFace = face
		else
			label.Font = fallback
		end
	end
	apply()
	if not label:GetAttribute("ScriptFaceBound") then
		label:SetAttribute("ScriptFaceBound", true)
		label:GetPropertyChangedSignal("Text"):Connect(apply)
	end
end

function UIKit.Script(label: TextLabel | TextButton, bold: boolean?)
	bindScriptFace(label, if bold == false then UI.FaceScript else UI.FaceScriptBold, UI.FontBlack)
end

function UIKit.Label(parent: Instance, props: LabelProps): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = props.Name or "Label"
	l.BackgroundTransparency = 1
	l.Position = props.Pos or UDim2.fromScale(0, 0)
	l.Size = props.Size or UDim2.fromScale(1, 1)
	l.AnchorPoint = props.Anchor or Vector2.zero
	l.Font = props.Font or UI.Font
	l.Text = props.Text or ""
	if props.Face == "Script" then
		bindScriptFace(l, UI.FaceScript, UI.FontBlack)
	elseif props.Face == "ScriptBold" or props.Font == UI.FontAccent then
		bindScriptFace(l, UI.FaceScriptBold, UI.FontBlack)
	end
	l.TextScaled = true
	l.TextWrapped = props.Wrap ~= false
	l.TextColor3 = props.Color or UI.Text
	l.TextXAlignment = props.Align or Enum.TextXAlignment.Center
	l.RichText = props.Rich == true
	l.Text = props.Text or ""
	if props.Z then
		l.ZIndex = props.Z
	end
	l.Parent = parent
	return l
end

export type ImageProps = {
	Name: string?,
	Image: string?, -- 슬롯 이름 또는 rbxassetid
	Pos: UDim2?,
	Size: UDim2?,
	Color: Color3?,
	Transparency: number?,
	Scale: Enum.ScaleType?,
	Anchor: Vector2?,
	Fallback: { Color3 }?, -- 이미지가 없을 때 그라데이션 색
	Z: number?,
}

-- 이미지가 비어 있으면 그라데이션 프레임으로 대신 그린다.
function UIKit.Image(parent: Instance, props: ImageProps): GuiObject
	local id = UIKit.Asset(props.Image)
	if id == "" then
		local f = Instance.new("Frame")
		f.Name = props.Name or "Image"
		f.BorderSizePixel = 0
		f.Position = props.Pos or UDim2.fromScale(0, 0)
		f.Size = props.Size or UDim2.fromScale(1, 1)
		f.AnchorPoint = props.Anchor or Vector2.zero
		f.BackgroundColor3 = Color3.new(1, 1, 1)
		f.BackgroundTransparency = props.Transparency or 0
		if props.Z then
			f.ZIndex = props.Z
		end
		UIKit.Gradient(f, props.Fallback or { UI.Purple, UI.PanelDark }, 45)
		f.Parent = parent
		return f
	end
	local img = Instance.new("ImageLabel")
	img.Name = props.Name or "Image"
	img.BackgroundTransparency = 1
	img.Position = props.Pos or UDim2.fromScale(0, 0)
	img.Size = props.Size or UDim2.fromScale(1, 1)
	img.AnchorPoint = props.Anchor or Vector2.zero
	img.Image = id
	img.ImageColor3 = props.Color or Color3.new(1, 1, 1)
	img.ImageTransparency = props.Transparency or 0
	img.ScaleType = props.Scale or Enum.ScaleType.Crop
	if props.Z then
		img.ZIndex = props.Z
	end
	img.Parent = parent
	return img
end

export type ButtonProps = {
	Name: string?,
	Text: string?,
	Pos: UDim2?,
	Size: UDim2?,
	Style: string?, -- "Primary" | "Gold" | "Ghost" | "Danger"
	Color: Color3?, -- 강조색 힌트 (몸통 밝기·테두리에만 반영)
	Color2: Color3?, -- (호환용, 무시)
	TextColor: Color3?,
	Icon: string?, -- 왼쪽 아이콘 이미지 슬롯
	IconColor: Color3?,
	Stroke: Color3?,
	Anchor: Vector2?,
	Font: Enum.Font?,
	Z: number?,
	Silent: boolean?,
	Skin: string?, -- UI 키트 버튼 이미지 직접 지정 ("Premium" | "Aggro" | "Disabled" | "Main" | "Secondary"). 없으면 Style로 고른다
}

local BLACK = Color3.new(0, 0, 0)
local WHITE = Color3.new(1, 1, 1)

-- 스타일/강조색 -> (위 색, 아래 색, 테두리, 글자)
local function palette(style: string?, accent: Color3?): (Color3, Color3, Color3, Color3)
	if style == "Gold" then
		return UI.Gold, UI.GoldDeep, Color3.fromRGB(255, 240, 200), UI.DeepPurple
	elseif style == "Danger" then
		return UI.Danger, UI.Danger:Lerp(BLACK, 0.5), UI.Pink:Lerp(UI.Lavender, 0.5), UI.Text
	elseif style == "Ghost" then
		return UI.Plum:Lerp(UI.DeepPurple, 0.35), UI.DeepPurple, UI.Line, UI.Text
	end
	local top = UI.Violet
	if accent then
		-- 강조색의 밝기만 가져와 보라 계열 안에서 진하기를 정한다 (색상은 버린다)
		local _, _, v = accent:ToHSV()
		top = UI.Plum:Lerp(UI.Violet, math.clamp((v - 0.2) / 0.7, 0, 1))
	end
	local stroke = if accent then accent:Lerp(UI.Lavender, 0.65) else UI.Lavender
	return top, top:Lerp(UI.DeepPurple, 0.7), stroke, UI.Text
end

-- 버튼/패널 위에 보라 틴트 질감 이미지 (없으면 생략)
local function texture(parent: GuiObject, slot: string, transparency: number, color: Color3?)
	local id = UIKit.Asset(slot)
	if id == "" then
		return
	end
	local img = Instance.new("ImageLabel")
	img.Name = "Texture"
	img.BackgroundTransparency = 1
	img.Size = UDim2.fromScale(1, 1)
	img.Image = id
	img.ImageColor3 = color or UI.Lavender
	img.ImageTransparency = transparency
	img.ScaleType = Enum.ScaleType.Crop
	img.ZIndex = parent.ZIndex
	img.Parent = parent
	local c = parent:FindFirstChildOfClass("UICorner")
	if c then
		local cc = Instance.new("UICorner")
		cc.CornerRadius = c.CornerRadius
		cc.Parent = img
	end
end

-- ============================================================
-- 럭셔리 장식 프레임 (Config.Assets.Images.OrnateFrame: 보라 석재 + 금빛 장식 테두리, 420x420 9-slice)
-- 부모 크기에 맞춰 SliceScale을 자동 조절하고, 안쪽에 색 채움(Fill) 프레임을 둔다.
-- 이미지 슬롯이 비어 있으면 nil (호출한 쪽이 그라데이션 Fallback을 쓴다).
-- ============================================================

local ORNATE_SLICE = Rect.new(96, 96, 324, 324) -- 장식 모서리 = 96px
local ORNATE_BORDER = 40 -- 금빛 테두리 안쪽 끝 (px, 420 기준)

local function ornateTint(style: string?): Color3
	if style == "Gold" then
		return Color3.fromRGB(255, 232, 186)
	elseif style == "Danger" then
		return Color3.fromRGB(255, 196, 222)
	elseif style == "Ghost" then
		return Color3.fromRGB(214, 204, 236)
	end
	return WHITE
end

function UIKit.Ornate(parent: GuiObject, props: { MaxScale: number?, FillTransparency: number?, Tint: Color3?, Transparency: number? }): (ImageLabel?, Frame?)
	local id = UIKit.Asset("OrnateFrame")
	if id == "" then
		return nil, nil
	end
	local maxScale = props.MaxScale or 0.5
	local img = Instance.new("ImageLabel")
	img.Name = "Ornate"
	img.BackgroundTransparency = 1
	img.Size = UDim2.fromScale(1, 1)
	img.Image = id
	img.ImageColor3 = props.Tint or WHITE
	img.ImageTransparency = props.Transparency or 0
	img.ScaleType = Enum.ScaleType.Slice
	img.SliceCenter = ORNATE_SLICE
	img.ZIndex = parent.ZIndex
	img.Parent = parent

	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.BorderSizePixel = 0
	fill.BackgroundColor3 = WHITE
	fill.BackgroundTransparency = props.FillTransparency or 0.08
	fill.ZIndex = parent.ZIndex
	fill.Parent = img
	local corner = UIKit.Corner(fill, 0, 4)

	local function fit()
		local size = parent.AbsoluteSize
		local minSide = math.min(size.X, size.Y)
		if minSide <= 1 then
			return
		end
		local s = math.clamp(minSide * 0.5 / 96 * 0.85, 0.06, maxScale)
		img.SliceScale = s
		local inset = math.max(2, math.floor(ORNATE_BORDER * s + 0.5))
		fill.Position = UDim2.fromOffset(inset, inset)
		fill.Size = UDim2.new(1, -inset * 2, 1, -inset * 2)
		corner.CornerRadius = UDim.new(0, math.max(2, math.floor(inset * 0.8)))
	end
	parent:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	fit()
	return img, fill
end

-- 버튼/패널의 색 채움 대상 (장식 프레임이 있으면 그 안의 Fill, 없으면 자기 자신)
local function fillOf(obj: GuiObject): GuiObject
	local ornate = obj:FindFirstChild("Ornate")
	local fill = ornate and ornate:FindFirstChild("Fill")
	if fill and fill:IsA("GuiObject") then
		return fill
	end
	return obj
end
UIKit.FillOf = fillOf

-- 얇은 금빛 덩굴 장식 액자 (Config.Assets.Images.GoldFrame). 카드 위에 겹쳐 테두리를 장식한다.
-- 420x420 썸네일에서 액자선 영역(52,32)-(368,390)만 잘라(ImageRect) 부모 크기에 맞춘다 (여백 때문에 늘어나 보이지 않게).
function UIKit.GoldFrame(parent: GuiObject, transparency: number?): ImageLabel?
	local id = UIKit.Asset("GoldFrame")
	if id == "" then
		return nil
	end
	local img = Instance.new("ImageLabel")
	img.Name = "GoldFrame"
	img.BackgroundTransparency = 1
	img.AnchorPoint = Vector2.new(0.5, 0.5)
	img.Position = UDim2.fromScale(0.5, 0.5)
	img.Size = UDim2.fromScale(1.02, 1.02)
	img.Image = id
	img.ImageRectOffset = Vector2.new(52, 32)
	img.ImageRectSize = Vector2.new(316, 358)
	img.ImageTransparency = transparency or 0.1
	img.ScaleType = Enum.ScaleType.Stretch
	img.ZIndex = parent.ZIndex + 1
	img.Parent = parent
	return img
end

-- 위쪽 유리 광택
local function gloss(parent: GuiObject)
	local g = Instance.new("Frame")
	g.Name = "Gloss"
	g.BorderSizePixel = 0
	g.BackgroundColor3 = WHITE
	g.Size = UDim2.fromScale(1, 0.5)
	g.ZIndex = parent.ZIndex
	g.Parent = parent
	local c = parent:FindFirstChildOfClass("UICorner")
	if c then
		local cc = Instance.new("UICorner")
		cc.CornerRadius = c.CornerRadius
		cc.Parent = g
	end
	UIKit.Gradient(g, { WHITE, WHITE }, 90, NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.78),
		NumberSequenceKeypoint.new(1, 1),
	}))
end

-- 글자 키워드로 UI 키트 아이콘 이름 찾기 (Config.UIKitMap.AutoIcons). 없으면 nil
function UIKit.AutoIcon(text: string?): string?
	if not text or text == "" then
		return nil
	end
	for _, pair in Config.UIKitMap.AutoIcons do
		if string.find(text, pair[1], 1, true) then
			return pair[2]
		end
	end
	return nil
end

-- UI 키트 버튼 이미지 (Config.UIKitMap.ButtonSkins). 없으면 ""
local function skinImage(skin: string?): string
	local map = Config.UIKitMap.ButtonSkins
	local key = skin and map[skin] or map.Primary
	return UIKit.Asset(key)
end

-- 이미지 버튼 몸통: 사용자 UI 키트 이미지를 버튼 전체에 깐다 (글자는 그 위 정중앙)
local function addSkin(b: GuiObject, id: string): ImageLabel
	local img = Instance.new("ImageLabel")
	img.Name = "Skin"
	img.BackgroundTransparency = 1
	img.Size = UDim2.fromScale(1, 1)
	img.Image = id
	img.ScaleType = Enum.ScaleType.Stretch
	img.ZIndex = b.ZIndex
	img.Parent = b
	return img
end

function UIKit.Button(parent: Instance, props: ButtonProps): TextButton
	local top, bottom, strokeColor, textColor = palette(props.Style, props.Color)
	-- 화면(ScreenGui)에 DefaultSkin Attribute가 있으면 Style 대신 그 스킨 (로비 = 실버 buttons_6)
	local screen = if parent:IsA("LayerCollector") then parent else parent:FindFirstAncestorWhichIsA("LayerCollector")
	local screenSkin = screen and screen:GetAttribute("DefaultSkin")
	local baseSkin: string? = props.Skin or (if typeof(screenSkin) == "string" then screenSkin else nil)
	local skinId = skinImage(baseSkin or props.Style)
	if skinId ~= "" then
		textColor = WHITE
	end
	local b = Instance.new("TextButton")
	b.Name = props.Name or "Button"
	b.Position = props.Pos or UDim2.fromScale(0, 0)
	b.Size = props.Size or UDim2.fromScale(0.2, 0.08)
	b.AnchorPoint = props.Anchor or Vector2.zero
	b.BackgroundColor3 = WHITE
	b.AutoButtonColor = false
	b.Selectable = false -- 클릭 후 네모난 선택(포커스) 테두리가 생기지 않게
	b.BorderSizePixel = 0
	b.Text = ""
	if props.Z then
		b.ZIndex = props.Z
	end
	b:SetAttribute("UIStyle", props.Style or "Primary")
	if baseSkin then
		b:SetAttribute("UISkin", baseSkin)
	end
	b.Parent = parent
	local skin: ImageLabel? = nil
	local gradient: UIGradient? = nil
	local stroke: UIStroke? = nil
	local restStroke = 0.2
	if skinId ~= "" then
		-- UI 키트 이미지 버튼 (도형 그라데이션·장식 프레임 대신)
		b.BackgroundTransparency = 1
		skin = addSkin(b, skinId)
	else
		local ornate, fill = UIKit.Ornate(b, {
			MaxScale = 0.3,
			FillTransparency = if props.Style == "Ghost" then 0.2 else 0.04,
			Tint = ornateTint(props.Style),
		})
		local body: GuiObject = fill or b
		if ornate then
			b.BackgroundTransparency = 1
			UIKit.Corner(b, 0, 6)
		else
			UIKit.Corner(b, 0.28)
		end
		gradient = UIKit.Gradient(body, { top, bottom }, 90)
		-- 테두리 선은 안쪽 채움(Fill)에만 둔다. 바깥 버튼에 UIStroke를 두면 장식 프레임 밖으로 네모난 선이 보인다.
		restStroke = if ornate then 0.55 else 0.2
		stroke = UIKit.Stroke(body, props.Stroke or strokeColor, if ornate then 1.2 else 1.6, restStroke)
		texture(body, "ButtonTexture", 0.88, if props.Style == "Gold" then WHITE else UI.Lavender)
		gloss(body)
	end

	local iconName = props.Icon or UIKit.AutoIcon(props.Text)
	local iconId = UIKit.Asset(iconName)
	local hasIcon = false
	if iconId ~= "" then
		local icon = Instance.new("ImageLabel")
		icon.Name = "Icon"
		icon.BackgroundTransparency = 1
		icon.AnchorPoint = Vector2.new(0, 0.5)
		icon.Position = UDim2.fromScale(0.05, 0.5)
		icon.Size = UDim2.fromScale(0.66, 0.66)
		icon.Image = iconId
		-- UI 키트 컬러 아이콘(Icon*/Grade*/Rank*/Tier*)은 원래 색 그대로
		local kitIcon = typeof(iconName) == "string" and (string.match(iconName, "^Icon") or string.match(iconName, "^Grade") or string.match(iconName, "^Rank") or string.match(iconName, "^Tier")) ~= nil
		icon.ImageColor3 = props.IconColor or (if kitIcon or skinId ~= "" or props.Style == "Gold" then WHITE else UI.Gold:Lerp(WHITE, 0.35))
		icon.ScaleType = Enum.ScaleType.Fit
		UIKit.Aspect(icon, 1)
		icon.ZIndex = b.ZIndex + 1
		icon.Parent = b
		hasIcon = true
	end
	-- 글자는 버튼 정중앙 (AnchorPoint 0.5 / Position 0.5 / 가로·세로 가운데 정렬).
	-- 아이콘이 있으면 좌우 여백을 똑같이 넓혀(대칭) 글자가 아이콘과 겹치지 않으면서도 정확히 가운데에 온다.
	local text = UIKit.Label(b, {
		Name = "Text",
		Text = props.Text or "",
		Anchor = Vector2.new(0.5, 0.5),
		Pos = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(if hasIcon then 0.6 else 0.88, 0.6),
		Color = props.TextColor or textColor,
		Font = props.Font or UI.Font,
		Z = b.ZIndex + 1,
	})
	text.TextXAlignment = Enum.TextXAlignment.Center
	text.TextYAlignment = Enum.TextYAlignment.Center
	local textStroke = Instance.new("UIStroke")
	-- 이미지 스킨(특히 실버 buttons_6) 위 흰 글자는 진한 외곽선으로 또렷하게
	textStroke.Thickness = if skin then 2.2 else 1
	textStroke.Transparency = if skin then 0 elseif props.Style == "Gold" then 0.85 else 0.6
	textStroke.Color = if skin then Color3.fromRGB(20, 8, 36) else UI.DeepPurple
	textStroke.LineJoinMode = Enum.LineJoinMode.Round
	textStroke.Parent = text

	local scale = Instance.new("UIScale")
	scale.Parent = b
	local function tweenScale(to: number, t: number)
		TweenService:Create(scale, TweenInfo.new(t, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Scale = to }):Play()
	end
	b.MouseEnter:Connect(function()
		if b.Active then
			tweenScale(1.04, 0.12)
			if stroke then
				stroke.Transparency = 0
			end
			if gradient then
				gradient.Offset = Vector2.new(0, -0.15)
			end
			if skin then
				skin.ImageColor3 = Color3.fromRGB(255, 240, 255)
			end
			if not props.Silent then
				UIKit.PlaySound("UIHover")
			end
		end
	end)
	b.MouseLeave:Connect(function()
		tweenScale(1, 0.15)
		if stroke then
			stroke.Transparency = restStroke
		end
		if gradient then
			gradient.Offset = Vector2.zero
		end
	end)
	b.MouseButton1Down:Connect(function()
		tweenScale(0.95, 0.06)
	end)
	b.MouseButton1Up:Connect(function()
		tweenScale(1.04, 0.1)
	end)
	b.Activated:Connect(function()
		if not props.Silent then
			UIKit.PlaySound("UIClick")
		end
	end)
	-- 스킨·아이콘·광택 오버레이가 버튼 클릭을 가로채지 않게 (자식 장식은 전부 입력 통과)
	for _, d in b:GetDescendants() do
		if d:IsA("GuiObject") and not d:IsA("GuiButton") then
			d.Active = false
		end
	end
	return b
end

-- 버튼 글자 바꾸기
function UIKit.SetText(button: GuiObject, text: string)
	local label = button:FindFirstChild("Text")
	if label and label:IsA("TextLabel") then
		label.Text = text
	end
end

local function paint(button: GuiObject, top: Color3, bottom: Color3, strokeColor: Color3, strokeThickness: number?)
	local g = fillOf(button):FindFirstChildOfClass("UIGradient")
	if g then
		g.Color = ColorSequence.new(top, bottom)
	end
	local s = fillOf(button):FindFirstChildOfClass("UIStroke")
	if s then
		s.Color = strokeColor
		if strokeThickness then
			s.Thickness = strokeThickness
		end
	end
end

-- 버튼 진하기 바꾸기 (색상은 버리고 밝기만 보라 계열에 반영)
function UIKit.SetColor(button: GuiObject, color: Color3, _color2: Color3?)
	local top, bottom, strokeColor = palette(nil, color)
	paint(button, top, bottom, strokeColor)
end

-- 버튼 스타일 바꾸기 ("Primary" | "Gold" | "Ghost" | "Danger")
function UIKit.SetStyle(button: GuiObject, style: string)
	local skin = button:FindFirstChild("Skin")
	if skin and skin:IsA("ImageLabel") then
		-- 직접 지정한 스킨(Premium/Aggro)은 Disabled로 바꿀 때만 덮어쓴다
		local fixed = button:GetAttribute("UISkin")
		local id = skinImage(if typeof(fixed) == "string" and style ~= "Disabled" then fixed else style)
		if id ~= "" then
			skin.Image = id
		end
		button:SetAttribute("UIStyle", style)
		return
	end
	local top, bottom, strokeColor, textColor = palette(style, nil)
	paint(button, top, bottom, strokeColor)
	button:SetAttribute("UIStyle", style)
	local ornate = button:FindFirstChild("Ornate")
	if ornate and ornate:IsA("ImageLabel") then
		ornate.ImageColor3 = ornateTint(style)
	end
	local label = button:FindFirstChild("Text")
	if label and label:IsA("TextLabel") then
		label.TextColor3 = textColor
	end
end

-- 선택 상태 (탭·채널·카메라): 선택 = 밝은 바이올렛 + 금테, 해제 = 어두운 유리
function UIKit.SetSelected(button: GuiObject, selected: boolean)
	local skin = button:FindFirstChild("Skin")
	if skin and skin:IsA("ImageLabel") then
		local base = button:GetAttribute("UISkin")
		skin.Image = skinImage(if selected then "Main" elseif typeof(base) == "string" then base else "Secondary")
		skin.ImageColor3 = if selected then WHITE else Color3.fromRGB(200, 195, 215)
		return
	end
	local ornate = button:FindFirstChild("Ornate")
	if ornate and ornate:IsA("ImageLabel") then
		ornate.ImageColor3 = if selected then ornateTint("Gold") else ornateTint("Ghost")
	end
	if selected then
		paint(button, UI.Violet:Lerp(UI.NeonPurple, 0.35), UI.Plum, UI.Gold, 2.2)
	else
		local top, bottom, strokeColor = palette("Ghost", nil)
		paint(button, top, bottom, strokeColor, 1.6)
	end
end

-- 럭셔리 패널: 딥 퍼플 그라데이션 + 보라 틴트 질감 + 라벤더 테두리 + 위쪽 금빛 헤어라인
function UIKit.Panel(parent: Instance, props: { Name: string?, Pos: UDim2?, Size: UDim2?, Anchor: Vector2?, Image: string?, Stroke: Color3?, Dim: number?, Z: number?, Plain: boolean?, FrameScale: number? }): Frame
	local f = Instance.new("Frame")
	f.Name = props.Name or "Panel"
	f.Position = props.Pos or UDim2.fromScale(0, 0)
	f.Size = props.Size or UDim2.fromScale(1, 1)
	f.AnchorPoint = props.Anchor or Vector2.zero
	f.BackgroundColor3 = WHITE
	f.BackgroundTransparency = props.Dim or 0.06
	f.ClipsDescendants = true
	if props.Z then
		f.ZIndex = props.Z
	end
	f.Parent = parent
	local dim = props.Dim or 0.06
	local ornate: ImageLabel?, fill: Frame? = nil, nil
	if not props.Plain then
		-- 보라 석재 + 금빛 장식 테두리 프레임 위에 반투명 보라 채움
		ornate, fill = UIKit.Ornate(f, { MaxScale = props.FrameScale or 0.4, FillTransparency = math.clamp(0.3 + dim * 0.6, 0.3, 0.9), Transparency = math.clamp(dim - 0.06, 0, 0.6) })
	end
	if ornate then
		f.BackgroundTransparency = 1
		f.ClipsDescendants = false
		UIKit.Corner(f, 0, 8)
	else
		UIKit.Corner(f, 0, 14)
	end
	local body: GuiObject = fill or f
	UIKit.Gradient(body, { UI.Panel, UI.PanelDark }, 90)
	if not ornate then
		UIKit.Stroke(f, if props.Stroke then props.Stroke:Lerp(UI.Lavender, 0.5) else UI.Line, 2, 0.1)
	end
	if not props.Plain then
		local slot = props.Image or "PanelTexture"
		if slot ~= "" then
			texture(body, slot, 0.9, UI.Lavender)
		end
		local hair = Instance.new("Frame")
		hair.Name = "GoldLine"
		hair.BorderSizePixel = 0
		hair.AnchorPoint = Vector2.new(0.5, 0)
		hair.Position = UDim2.fromScale(0.5, 0)
		hair.Size = UDim2.new(0.7, 0, 0, 2)
		hair.BackgroundColor3 = WHITE
		hair.ZIndex = f.ZIndex
		hair.Parent = body
		UIKit.Gradient(hair, { UI.Gold, UI.Gold }, 0, NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.5, 0.1),
			NumberSequenceKeypoint.new(1, 1),
		}))
	end
	return f
end

-- 재화·상태 칩 (아이콘 + 값). 반환: 값 라벨
function UIKit.Chip(parent: Instance, props: { Pos: UDim2, Size: UDim2, Icon: string?, IconColor: Color3?, Text: string?, Anchor: Vector2?, Z: number? }): TextLabel
	local f = Instance.new("Frame")
	f.Name = "Chip"
	f.Position = props.Pos
	f.Size = props.Size
	f.AnchorPoint = props.Anchor or Vector2.zero
	f.BackgroundColor3 = WHITE
	f.BackgroundTransparency = 0.12
	if props.Z then
		f.ZIndex = props.Z
	end
	f.Parent = parent
	local ornate, fill = UIKit.Ornate(f, { MaxScale = 0.25, FillTransparency = 0.1 })
	if ornate then
		f.BackgroundTransparency = 1
		UIKit.Gradient(fill :: Frame, { UI.Plum, UI.DeepPurple }, 90)
	else
		UIKit.Corner(f, 0.5)
		UIKit.Gradient(f, { UI.Plum, UI.DeepPurple }, 90)
		UIKit.Stroke(f, UI.Line, 1.5, 0.2)
	end
	local left = 0.08
	if props.Icon then
		local img = UIKit.Image(f, { Image = props.Icon, Pos = UDim2.fromScale(0.05, 0.12), Size = UDim2.fromScale(0.3, 0.76), Scale = Enum.ScaleType.Fit, Color = props.IconColor, Fallback = { UI.Gold }, Z = f.ZIndex })
		UIKit.Aspect(img, 1)
		left = 0.3
	end
	-- 값 글자: 아이콘 오른쪽 남은 칸의 정중앙
	local width = 0.94 - left
	local value = UIKit.Label(f, { Text = props.Text or "0", Anchor = Vector2.new(0.5, 0.5), Pos = UDim2.fromScale(left + width / 2, 0.5), Size = UDim2.fromScale(width, 0.62), Font = UI.FontBlack, Z = f.ZIndex })
	value.TextYAlignment = Enum.TextYAlignment.Center
	return value
end

-- 금빛 타이틀 로고 ("엑셀 직급전" + "시그의 신" + 영문 태그라인). GameLogo 이미지가 있으면 그 이미지를 쓴다.
-- 반환: 로고 컨테이너 Frame (크기·위치는 호출한 쪽이 정한다)
function UIKit.TitleLogo(parent: Instance, props: { Pos: UDim2, Size: UDim2, Anchor: Vector2?, Compact: boolean?, Z: number? }): Frame
	local G = Config.Game
	local holder = Instance.new("Frame")
	holder.Name = "TitleLogo"
	holder.BackgroundTransparency = 1
	holder.Position = props.Pos
	holder.Size = props.Size
	holder.AnchorPoint = props.Anchor or Vector2.zero
	if props.Z then
		holder.ZIndex = props.Z
	end
	holder.Parent = parent
	local z = holder.ZIndex

	local logoId = UIKit.Asset("GameLogo")
	if logoId ~= "" then
		UIKit.Image(holder, { Name = "Logo", Image = "GameLogo", Scale = Enum.ScaleType.Fit, Z = z })
		return holder
	end

	if not props.Compact then
		local glow = UIKit.Image(holder, { Name = "Glow", Image = "LogoGlow", Pos = UDim2.fromScale(0.5, 0.42), Anchor = Vector2.new(0.5, 0.5), Size = UDim2.fromScale(1.2, 1.6), Color = UI.NeonPurple, Transparency = 0.45, Scale = Enum.ScaleType.Fit, Fallback = { UI.Plum }, Z = z })
		if glow:IsA("Frame") then
			glow.BackgroundTransparency = 1
		end
	end

	local main = UIKit.Label(holder, {
		Name = "Main",
		Text = G.TitleMain,
		Pos = UDim2.fromScale(0, 0),
		Size = UDim2.fromScale(1, if props.Compact then 0.58 else 0.5),
		Font = UI.FontBlack,
		Color = WHITE,
		Z = z + 1,
	})
	UIKit.Gradient(main, { Color3.fromRGB(255, 246, 220), UI.Gold, UI.GoldDeep }, 90)
	local mainStroke = Instance.new("UIStroke")
	mainStroke.Color = UI.DeepPurple
	mainStroke.Thickness = if props.Compact then 2 else 4
	mainStroke.Parent = main

	local sub = UIKit.Label(holder, {
		Name = "Sub",
		Text = G.TitleSub,
		Pos = UDim2.fromScale(0.15, if props.Compact then 0.6 else 0.5),
		Size = UDim2.fromScale(0.7, if props.Compact then 0.4 else 0.3),
		Font = UI.FontBlack,
		Color = WHITE,
		Z = z + 1,
	})
	UIKit.Gradient(sub, { UI.Lavender, UI.NeonPurple, UI.Lavender }, 0)
	local subStroke = Instance.new("UIStroke")
	subStroke.Color = UI.DeepPurple
	subStroke.Thickness = if props.Compact then 1.5 else 3
	subStroke.Parent = sub

	if not props.Compact then
		UIKit.Label(holder, {
			Name = "Tagline",
			Text = G.Tagline,
			Pos = UDim2.fromScale(0.2, 0.82),
			Size = UDim2.fromScale(0.6, 0.14),
			Font = UI.FontAccent,
			Color = UI.Gold:Lerp(WHITE, 0.3),
			Z = z + 1,
		})
		-- 금빛 광택이 글자 위를 주기적으로 훑고 지나간다
		local mainGradient = main:FindFirstChildOfClass("UIGradient")
		if mainGradient then
			mainGradient.Rotation = 100
			TweenService:Create(mainGradient, TweenInfo.new(2.4, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Offset = Vector2.new(0, 0.25) }):Play()
		end
		TweenService:Create(mainStroke, TweenInfo.new(1.1, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Color = UI.Plum }):Play()
	end
	return holder
end

-- 럭셔리 엠블럼: 이미지 + 뒤쪽 빛 번짐 + 숨쉬는 크기 + 대각선 광택이 주기적으로 훑고 지나감
-- 장식용 GuiObject(엠블럼·광택·아이콘 오버레이)가 클릭을 먹지 않게 한다. 버튼 자신은 건드리지 않는다.
function UIKit.PassThrough(root: GuiObject)
	local function clear(o: Instance)
		if o:IsA("GuiObject") and not o:IsA("GuiButton") and not o:IsA("TextBox") then
			o.Active = false
			o.Selectable = false
		end
	end
	clear(root)
	for _, d in root:GetDescendants() do
		clear(d)
	end
end

function UIKit.Emblem(parent: Instance, props: { Image: string, Pos: UDim2, Size: UDim2, Anchor: Vector2?, Z: number?, GlowColor: Color3? }): ImageLabel?
	local id = UIKit.Asset(props.Image)
	if id == "" then
		return nil
	end
	local z = props.Z or 1
	local holder = Instance.new("Frame")
	holder.Name = "Emblem_" .. props.Image
	holder.BackgroundTransparency = 1
	holder.AnchorPoint = props.Anchor or Vector2.new(0.5, 0.5)
	holder.Position = props.Pos
	holder.Size = props.Size
	holder.ZIndex = z
	holder.Parent = parent
	UIKit.Aspect(holder, 1)
	local glow = UIKit.Image(holder, { Name = "Glow", Image = "LogoGlow", Pos = UDim2.fromScale(0.5, 0.5), Anchor = Vector2.new(0.5, 0.5), Size = UDim2.fromScale(1.9, 1.9), Color = props.GlowColor or UI.NeonPurple, Transparency = 0.35, Scale = Enum.ScaleType.Fit, Fallback = { UI.Plum }, Z = z })
	if glow:IsA("Frame") then
		glow.BackgroundTransparency = 1
	end
	local img = Instance.new("ImageLabel")
	img.Name = "Image"
	img.BackgroundTransparency = 1
	img.AnchorPoint = Vector2.new(0.5, 0.5)
	img.Position = UDim2.fromScale(0.5, 0.5)
	img.Size = UDim2.fromScale(1, 1)
	img.Image = id
	img.ScaleType = Enum.ScaleType.Fit
	img.ZIndex = z + 1
	img.Parent = holder
	-- 광택: 흰 대각선 그라데이션이 이미지 위를 지나간다 (같은 이미지를 한 장 더 겹쳐 마스크처럼 사용)
	local shine = img:Clone()
	shine.Name = "Shine"
	shine.ZIndex = z + 2
	shine.ImageColor3 = WHITE
	shine.Parent = holder
	local sg = UIKit.Gradient(shine, { WHITE, WHITE, WHITE }, 30, NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.45, 1),
		NumberSequenceKeypoint.new(0.5, 0.35),
		NumberSequenceKeypoint.new(0.55, 1),
		NumberSequenceKeypoint.new(1, 1),
	}))
	sg.Offset = Vector2.new(-1, 0)
	task.spawn(function()
		while holder.Parent do
			sg.Offset = Vector2.new(-1, 0)
			TweenService:Create(sg, TweenInfo.new(1.1, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut), { Offset = Vector2.new(1, 0) }):Play()
			task.wait(3)
		end
	end)
	local scale = Instance.new("UIScale")
	scale.Parent = holder
	TweenService:Create(scale, TweenInfo.new(1.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Scale = 1.05 }):Play()
	if glow:IsA("ImageLabel") then
		TweenService:Create(glow, TweenInfo.new(1.3, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { ImageTransparency = 0.6 }):Play()
	end
	UIKit.PassThrough(holder) -- 장식이 아래 카드·버튼 클릭을 가로막지 않게
	return img
end

-- Roblox 기본 상단 바 높이(px). IgnoreGuiInset 화면에서 상단 UI를 이만큼 내려 메뉴 버튼과 겹치지 않게 한다.
function UIKit.TopInset(): number
	local ok, inset = pcall(function()
		return GuiService:GetGuiInset()
	end)
	local y = if ok then (inset :: Vector2).Y else 36
	return math.max(36, y)
end

-- 닫기 버튼 꾸미기: 글자 대신 선명한 X 이미지(CloseIcon). 이미지가 없으면 굵은 "X" 글자.
function UIKit.CloseIcon(button: GuiObject)
	local label = button:FindFirstChild("Text")
	local id = UIKit.Asset("CloseIcon")
	-- UI 키트 원형 골드 X: 버튼 자체를 X 이미지로 (정사각형으로 맞춤)
	local skin = button:FindFirstChild("Skin")
	if skin and skin:IsA("ImageLabel") and id ~= "" then
		skin.Image = id
		skin.ScaleType = Enum.ScaleType.Fit
		button:SetAttribute("UISkin", "Close")
		if label and label:IsA("TextLabel") then
			label.Text = ""
		end
		return
	end
	if id == "" then
		if label and label:IsA("TextLabel") then
			label.Text = "X"
			label.Font = UI.FontBlack
		elseif button:IsA("TextButton") then
			button.Text = "X"
			button.Font = UI.FontBlack
		end
		return
	end
	if label and label:IsA("TextLabel") then
		label.Text = ""
	elseif button:IsA("TextButton") then
		button.Text = ""
	end
	local icon = Instance.new("ImageLabel")
	icon.Name = "CloseIcon"
	icon.BackgroundTransparency = 1
	icon.AnchorPoint = Vector2.new(0.5, 0.5)
	icon.Position = UDim2.fromScale(0.5, 0.5)
	icon.Size = UDim2.fromScale(0.62, 0.62)
	icon.Image = id
	icon.ImageColor3 = Color3.fromRGB(255, 244, 222)
	icon.ScaleType = Enum.ScaleType.Fit
	icon.ZIndex = button.ZIndex + 2
	icon.Parent = button
end

-- 이미지 원본 해상도 (EditableImage로 한 번 읽고 캐시, 실패하면 Config 가정값)
local imageSizes: { [string]: Vector2 } = {}
local function kitFrameSize(id: string): Vector2
	local cached = imageSizes[id]
	if cached then
		return cached
	end
	local size = Config.UIKitMap.KitFrame.AssumedSize
	local ok, result = pcall(function()
		local AssetService = game:GetService("AssetService")
		local editable = (AssetService :: any):CreateEditableImageAsync(Content.fromUri(id))
		local s = editable.Size
		editable:Destroy()
		return s
	end)
	if ok and typeof(result) == "Vector2" and result.X > 0 then
		size = result
	end
	imageSizes[id] = size
	return size
end

-- UI 키트 보라 네온 + 금빛 코너 프레임 (후원 배너·시그 카드·채널/역할 카드 배경). 9-slice
function UIKit.KitFrame(parent: GuiObject, transparency: number?): ImageLabel?
	local id = UIKit.Asset("KitFrame")
	if id == "" then
		return nil
	end
	local img = Instance.new("ImageLabel")
	img.Name = "KitFrame"
	img.BackgroundTransparency = 1
	img.Size = UDim2.fromScale(1, 1)
	img.Image = id
	img.ImageTransparency = transparency or 0
	img.ScaleType = Enum.ScaleType.Slice
	img.ZIndex = parent.ZIndex
	img.Parent = parent
	local cfg = Config.UIKitMap.KitFrame
	local size = kitFrameSize(id)
	local margin = cfg.Margin
	img.SliceCenter = Rect.new(size.X * margin, size.Y * margin, size.X * (1 - margin), size.Y * (1 - margin))
	local function fit()
		local minSide = math.min(parent.AbsoluteSize.X, parent.AbsoluteSize.Y)
		if minSide > 1 then
			-- 화면에 보이는 모서리 크기 = 짧은 변 x CornerScreen (원본 모서리 픽셀 대비 배율)
			img.SliceScale = math.clamp(minSide * cfg.CornerScreen / (math.min(size.X, size.Y) * margin), 0.01, 4)
		end
	end
	parent:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	fit()
	return img
end

-- 게이지 스킨: track = 네이비 빈 트랙, fill = 채움 바 ("Growth" 피지컬·목표 / "Timer" 시그 시간·피버)
function UIKit.SkinGauge(track: GuiObject, fill: GuiObject, kind: string?)
	local trackId = UIKit.Asset("GaugeTrack")
	local fillId = UIKit.Asset(if kind == "Timer" then "GaugeFillTimer" else "GaugeFillGrowth")
	if trackId ~= "" then
		track.BackgroundTransparency = 1
		local t = Instance.new("ImageLabel")
		t.Name = "TrackSkin"
		t.BackgroundTransparency = 1
		t.Size = UDim2.fromScale(1, 1)
		t.Image = trackId
		t.ScaleType = Enum.ScaleType.Stretch
		t.ZIndex = track.ZIndex
		t.Parent = track
	end
	if fillId ~= "" then
		fill.BackgroundTransparency = 1
		for _, c in fill:GetChildren() do
			if c:IsA("UIGradient") or c:IsA("UIStroke") then
				c:Destroy()
			end
		end
		local f = Instance.new("ImageLabel")
		f.Name = "FillSkin"
		f.BackgroundTransparency = 1
		f.Size = UDim2.fromScale(1, 1)
		f.Image = fillId
		f.ScaleType = Enum.ScaleType.Stretch
		f.ZIndex = fill.ZIndex + 1
		f.Parent = fill
	end
end

-- 시그 등급 아이콘 이름 / 순위 휘장 이름 / 피지컬 티어 휘장 이름
function UIKit.GradeIcon(grade: string): string
	return Config.UIKitMap.GradeIcons[grade] or "GradeCommon"
end

function UIKit.PlaceRank(place: number): string?
	return Config.UIKitMap.PlaceRanks[place]
end

-- ============================================================
-- 모달
-- ============================================================

export type Modal = {
	Root: Frame,
	Panel: Frame,
	Body: Frame,
	Title: TextLabel,
	CloseButton: TextButton,
	Open: () -> (),
	Close: () -> (),
	IsOpen: () -> boolean,
	Closed: BindableEvent,
}

function UIKit.Modal(gui: ScreenGui, props: { Name: string, Title: string, Size: UDim2, Aspect: number?, Image: string?, Stroke: Color3?, CloseText: string?, Dim: number?, Pos: UDim2?, Anchor: Vector2? }): Modal
	local root = Instance.new("Frame")
	root.Name = props.Name
	root.Size = UDim2.fromScale(1, 1)
	root.BackgroundColor3 = Color3.fromRGB(6, 2, 12)
	root.BackgroundTransparency = 0.45
	root.Visible = false
	root.Active = true -- 뒤쪽 클릭 막기
	root.ZIndex = 50
	root.Parent = gui

	local dimTarget = props.Dim or 0.45
	local panel = UIKit.Panel(root, {
		Name = "Panel",
		Pos = props.Pos or UDim2.fromScale(0.5, 0.5),
		Anchor = props.Anchor or Vector2.new(0.5, 0.5),
		Size = props.Size,
		Image = props.Image,
		Stroke = props.Stroke or UI.Lavender,
		Z = 51,
	})
	if props.Aspect then
		UIKit.Aspect(panel, props.Aspect)
	end
	local scale = Instance.new("UIScale")
	scale.Parent = panel

	local title = UIKit.Label(panel, {
		Name = "Title",
		Text = props.Title,
		Anchor = Vector2.new(0.5, 0),
		Pos = UDim2.fromScale(0.5, 0.04),
		Size = UDim2.fromScale(0.6, 0.07),
		Font = UI.FontBlack,
		Color = Color3.new(1, 1, 1),
		Z = 53,
	})
	UIKit.Gradient(title, { Color3.fromRGB(255, 246, 220), UI.Gold }, 90)
	-- 모달 제목 양옆 UI 키트 아이콘 (제목 키워드로 고름)
	local titleIcon = UIKit.Asset(UIKit.AutoIcon(props.Title) or "RankThrone")
	if titleIcon ~= "" then
		for _, side in { -1, 1 } do
			local icon = Instance.new("ImageLabel")
			icon.Name = "TitleIcon"
			icon.BackgroundTransparency = 1
			icon.AnchorPoint = Vector2.new(0.5, 0.5)
			icon.Position = UDim2.fromScale(0.5 + side * 0.33, 0.075)
			icon.Size = UDim2.fromScale(0.09, 0.09)
			icon.SizeConstraint = Enum.SizeConstraint.RelativeYY
			icon.ScaleType = Enum.ScaleType.Fit
			icon.Image = titleIcon
			icon.ZIndex = 53
			icon.Parent = panel
		end
	end
	local line = Instance.new("Frame")
	line.Name = "TitleLine"
	line.BorderSizePixel = 0
	line.Position = UDim2.fromScale(0.05, 0.12)
	line.Size = UDim2.new(0.9, 0, 0, 2)
	line.BackgroundColor3 = Color3.new(1, 1, 1)
	line.ZIndex = 53
	line.Parent = panel
	UIKit.Gradient(line, { UI.Violet, UI.Gold, UI.Violet }, 0, NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.6),
		NumberSequenceKeypoint.new(0.5, 0),
		NumberSequenceKeypoint.new(1, 0.6),
	}))

	local close = UIKit.Button(panel, {
		Name = "Close",
		Text = props.CloseText or "",
		Pos = UDim2.fromScale(0.955, 0.035),
		Anchor = Vector2.new(1, 0),
		Size = UDim2.fromScale(0.072, 0.072),
		Style = "Danger",
		Z = 54,
	})
	UIKit.Aspect(close, 1)
	if not props.CloseText then
		UIKit.CloseIcon(close)
	end

	local body = Instance.new("Frame")
	body.Name = "Body"
	body.BackgroundTransparency = 1
	body.Position = UDim2.fromScale(0.045, 0.14)
	body.Size = UDim2.fromScale(0.91, 0.82)
	body.ZIndex = 52
	body.Parent = panel

	local closed = Instance.new("BindableEvent")
	local isOpen = false
	local modal: Modal
	modal = {
		Root = root,
		Panel = panel,
		Body = body,
		Title = title,
		CloseButton = close,
		Closed = closed,
		IsOpen = function()
			return isOpen
		end,
		Open = function()
			if isOpen then
				return
			end
			isOpen = true
			root.Visible = true
			scale.Scale = 0.85
			root.BackgroundTransparency = 1
			TweenService:Create(scale, TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
			TweenService:Create(root, TweenInfo.new(0.2), { BackgroundTransparency = dimTarget }):Play()
			UIKit.PlaySound("PanelOpen")
		end,
		Close = function()
			if not isOpen then
				return
			end
			isOpen = false
			UIKit.PlaySound("PanelClose")
			local t = TweenService:Create(scale, TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Scale = 0.9 })
			t:Play()
			t.Completed:Once(function()
				if not isOpen then
					root.Visible = false
				end
			end)
			closed:Fire()
		end,
	}
	close.Activated:Connect(modal.Close)
	return modal
end

-- ============================================================
-- 사운드 (Config.Assets.Sounds, 로컬 재생)
-- ============================================================

local soundCache: { [string]: Sound } = {}

function UIKit.GetSound(name: string): Sound?
	local cached = soundCache[name]
	if cached then
		return cached
	end
	local id = (Config.Assets.Sounds :: any)[name]
	if typeof(id) ~= "string" or id == "" then
		return nil
	end
	local s = Instance.new("Sound")
	s.Name = "UI_" .. name
	s.SoundId = id
	s.Volume = Config.Assets.SoundVolumes[name] or 0.4
	s.Parent = SoundService
	soundCache[name] = s
	return s
end

function UIKit.PlaySound(name: string)
	if Players.LocalPlayer and Players.LocalPlayer:GetAttribute("SettingSfx") == false then
		return -- 설정에서 효과음 끔
	end
	local s = UIKit.GetSound(name)
	if s then
		s.TimePosition = 0
		s:Play()
	end
end

function UIKit.StopSound(name: string)
	local s = soundCache[name]
	if s then
		s:Stop()
	end
end

-- ============================================================
-- 토스트 & 버스트
-- ============================================================

local toastGui: ScreenGui? = nil

local function getToastGui(): ScreenGui
	local existing = toastGui
	if existing then
		return existing
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = "UIKitToast"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 100
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = player:WaitForChild("PlayerGui")
	toastGui = gui
	return gui
end

function UIKit.Toast(text: string, color: Color3?)
	local gui = getToastGui()
	local f = Instance.new("Frame")
	f.AnchorPoint = Vector2.new(0.5, 0)
	f.Position = UDim2.fromScale(0.5, 0.235) -- 방송 HUD 상단(LIVE·상태·시그/피버 게이지) 아래
	f.Size = UDim2.fromScale(0.36, 0.055)
	f.BackgroundColor3 = Color3.new(1, 1, 1)
	f.BackgroundTransparency = 0.08
	f.Parent = gui
	local ornate, fill = UIKit.Ornate(f, { MaxScale = 0.3, FillTransparency = 0.1 })
	if ornate then
		f.BackgroundTransparency = 1
		UIKit.Gradient(fill :: Frame, { UI.Plum, UI.DeepPurple }, 90)
	else
		UIKit.Corner(f, 0.4)
		UIKit.Gradient(f, { UI.Plum, UI.DeepPurple }, 90)
		UIKit.Stroke(f, (color or UI.Gold):Lerp(UI.Lavender, 0.3), 2)
	end
	-- 알림 아이콘: 글자 키워드로 고르고, 없으면 사이렌
	local toastIcon = UIKit.Asset(UIKit.AutoIcon(text) or "IconSiren")
	if toastIcon ~= "" then
		local icon = Instance.new("ImageLabel")
		icon.Name = "Icon"
		icon.BackgroundTransparency = 1
		icon.AnchorPoint = Vector2.new(0, 0.5)
		icon.Position = UDim2.fromScale(0.025, 0.5)
		icon.Size = UDim2.fromScale(0.95, 0.95)
		icon.SizeConstraint = Enum.SizeConstraint.RelativeYY
		icon.ScaleType = Enum.ScaleType.Fit
		icon.Image = toastIcon
		icon.ZIndex = f.ZIndex + 2
		icon.Parent = f
	end
	UIKit.Label(f, { Text = text, Pos = UDim2.fromScale(if toastIcon ~= "" then 0.11 else 0.04, 0.15), Size = UDim2.fromScale(if toastIcon ~= "" then 0.85 else 0.92, 0.7), Color = color or UI.Text })
	local scale = Instance.new("UIScale")
	scale.Scale = 0.6
	scale.Parent = f
	TweenService:Create(scale, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	task.delay(2.4, function()
		local t = TweenService:Create(f, TweenInfo.new(0.3), { BackgroundTransparency = 1, Position = UDim2.fromScale(0.5, 0.09) })
		t:Play()
		for _, d in f:GetDescendants() do
			if d:IsA("TextLabel") then
				TweenService:Create(d, TweenInfo.new(0.3), { TextTransparency = 1 }):Play()
			elseif d:IsA("ImageLabel") then
				TweenService:Create(d, TweenInfo.new(0.3), { ImageTransparency = 1 }):Play()
			elseif d:IsA("Frame") then
				TweenService:Create(d, TweenInfo.new(0.3), { BackgroundTransparency = 1 }):Play()
			elseif d:IsA("UIStroke") then
				TweenService:Create(d, TweenInfo.new(0.3), { Transparency = 1 }):Play()
			end
		end
		t.Completed:Wait()
		f:Destroy()
	end)
end

-- 화면 UI 파티클: 이미지(슬롯)들을 origin(Scale 좌표)에서 사방으로 흩뿌린다.
function UIKit.Burst(parent: GuiObject, imageName: string, count: number, origin: Vector2?, colors: { Color3 }?)
	local id = UIKit.Asset(imageName)
	local o = origin or Vector2.new(0.5, 0.5)
	for _ = 1, count do
		local piece: GuiObject
		if id ~= "" then
			local img = Instance.new("ImageLabel")
			img.BackgroundTransparency = 1
			img.Image = id
			img.ScaleType = Enum.ScaleType.Fit
			if colors then
				img.ImageColor3 = colors[rng:NextInteger(1, #colors)]
			end
			piece = img
		else
			local fr = Instance.new("Frame")
			fr.BorderSizePixel = 0
			fr.BackgroundColor3 = if colors then colors[rng:NextInteger(1, #colors)] else UI.Gold
			UIKit.Corner(fr, 0.5)
			piece = fr
		end
		local size = rng:NextNumber(0.025, 0.06)
		piece.AnchorPoint = Vector2.new(0.5, 0.5)
		piece.Size = UDim2.fromScale(size, size)
		piece.Position = UDim2.fromScale(o.X, o.Y)
		piece.Rotation = rng:NextNumber(0, 360)
		piece.ZIndex = 90
		UIKit.Aspect(piece, 1)
		piece.Parent = parent
		local angle = rng:NextNumber(0, math.pi * 2)
		local dist = rng:NextNumber(0.15, 0.45)
		local target = UDim2.fromScale(o.X + math.cos(angle) * dist, o.Y + math.sin(angle) * dist * 0.8 + 0.1)
		local life = rng:NextNumber(0.7, 1.3)
		TweenService:Create(piece, TweenInfo.new(life, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Position = target,
			Rotation = piece.Rotation + rng:NextNumber(-220, 220),
		}):Play()
		local prop = if piece:IsA("ImageLabel") then "ImageTransparency" else "BackgroundTransparency"
		TweenService:Create(piece, TweenInfo.new(life * 0.5, Enum.EasingStyle.Linear, Enum.EasingDirection.In, 0, false, life * 0.5), {
			[prop] = 1,
		}):Play()
		task.delay(life + 0.05, function()
			piece:Destroy()
		end)
	end
end

-- ============================================================
-- 포맷
-- ============================================================

-- 1234567 -> "1,234,567"
function UIKit.Comma(n: number): string
	local s = tostring(math.floor(n))
	local negative = string.sub(s, 1, 1) == "-"
	if negative then
		s = string.sub(s, 2)
	end
	local out = string.reverse((string.gsub(string.reverse(s), "(%d%d%d)", "%1,")))
	if string.sub(out, 1, 1) == "," then
		out = string.sub(out, 2)
	end
	return (if negative then "-" else "") .. out
end

function UIKit.Clock(seconds: number): string
	local s = math.max(0, math.floor(seconds))
	return ("%02d:%02d"):format(s // 60, s % 60)
end

function UIKit.Hex(color: Color3): string
	return color:ToHex()
end

-- RichText용 이스케이프
function UIKit.Escape(text: string): string
	return (text:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;"))
end

-- 클릭 시 네모난 선택(포커스) 테두리 제거:
--  - PlayerGui.SelectionImageObject를 보이지 않는 프레임으로 바꿔 선택 하이라이트 자체를 그리지 않는다
--  - 모든 버튼: Selectable = false, AutoButtonColor = false (배경 사각형 깜빡임 방지), 모든 GuiObject: BorderSizePixel = 0
--  - 배경이 보여야 하는 패널은 BackgroundTransparency를 건드리지 않는다 (장식 프레임 버튼·패널은 이미 1)
local noSelectionInstalled = false
function UIKit.InstallNoSelection()
	if noSelectionInstalled then
		return
	end
	noSelectionInstalled = true
	local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui
	local blank = Instance.new("Frame")
	blank.Name = "NoSelectionImage"
	blank.BackgroundTransparency = 1
	blank.BorderSizePixel = 0
	blank.Size = UDim2.fromScale(1, 1)
	playerGui.SelectionImageObject = blank
	local function fix(d: Instance)
		if d:IsA("GuiButton") then
			d.Selectable = false
			d.AutoButtonColor = false
			d.BorderSizePixel = 0
		elseif d:IsA("GuiObject") then
			d.Selectable = false
			d.BorderSizePixel = 0
		end
	end
	for _, d in playerGui:GetDescendants() do
		fix(d)
	end
	playerGui.DescendantAdded:Connect(fix)
end

function UIKit.Screen(name: string, displayOrder: number, ignoreInset: boolean?): ScreenGui
	local gui = Instance.new("ScreenGui")
	gui.Name = name
	gui.ResetOnSpawn = false
	gui.DisplayOrder = displayOrder
	gui.IgnoreGuiInset = ignoreInset == true
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = player:WaitForChild("PlayerGui")
	return gui
end

return UIKit
