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
}

function UIKit.Label(parent: Instance, props: LabelProps): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = props.Name or "Label"
	l.BackgroundTransparency = 1
	l.Position = props.Pos or UDim2.fromScale(0, 0)
	l.Size = props.Size or UDim2.fromScale(1, 1)
	l.AnchorPoint = props.Anchor or Vector2.zero
	l.Font = props.Font or UI.Font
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

function UIKit.Button(parent: Instance, props: ButtonProps): TextButton
	local top, bottom, strokeColor, textColor = palette(props.Style, props.Color)
	local b = Instance.new("TextButton")
	b.Name = props.Name or "Button"
	b.Position = props.Pos or UDim2.fromScale(0, 0)
	b.Size = props.Size or UDim2.fromScale(0.2, 0.08)
	b.AnchorPoint = props.Anchor or Vector2.zero
	b.BackgroundColor3 = WHITE
	b.AutoButtonColor = false
	b.Text = ""
	if props.Z then
		b.ZIndex = props.Z
	end
	b:SetAttribute("UIStyle", props.Style or "Primary")
	b.Parent = parent
	UIKit.Corner(b, 0.28)
	local gradient = UIKit.Gradient(b, { top, bottom }, 90)
	local stroke = UIKit.Stroke(b, props.Stroke or strokeColor, 1.6, 0.2)
	texture(b, "ButtonTexture", 0.88, if props.Style == "Gold" then WHITE else UI.Lavender)
	gloss(b)

	local iconId = UIKit.Asset(props.Icon)
	local textLeft = 0.06
	if iconId ~= "" then
		local icon = Instance.new("ImageLabel")
		icon.Name = "Icon"
		icon.BackgroundTransparency = 1
		icon.AnchorPoint = Vector2.new(0, 0.5)
		icon.Position = UDim2.fromScale(0.05, 0.5)
		icon.Size = UDim2.fromScale(0.66, 0.66)
		icon.Image = iconId
		icon.ImageColor3 = props.IconColor or (if props.Style == "Gold" then WHITE else UI.Gold:Lerp(WHITE, 0.35))
		icon.ScaleType = Enum.ScaleType.Fit
		UIKit.Aspect(icon, 1)
		icon.ZIndex = b.ZIndex + 1
		icon.Parent = b
		textLeft = 0.2
	end
	local text = UIKit.Label(b, {
		Name = "Text",
		Text = props.Text or "",
		Pos = UDim2.fromScale(textLeft, 0.2),
		Size = UDim2.fromScale(1 - textLeft - 0.06, 0.6),
		Color = props.TextColor or textColor,
		Font = props.Font or UI.Font,
		Z = b.ZIndex + 1,
	})
	local textStroke = Instance.new("UIStroke")
	textStroke.Thickness = 1
	textStroke.Transparency = if props.Style == "Gold" then 0.85 else 0.6
	textStroke.Color = UI.DeepPurple
	textStroke.Parent = text

	local scale = Instance.new("UIScale")
	scale.Parent = b
	local function tweenScale(to: number, t: number)
		TweenService:Create(scale, TweenInfo.new(t, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Scale = to }):Play()
	end
	b.MouseEnter:Connect(function()
		if b.Active then
			tweenScale(1.04, 0.12)
			stroke.Transparency = 0
			gradient.Offset = Vector2.new(0, -0.15)
			if not props.Silent then
				UIKit.PlaySound("UIHover")
			end
		end
	end)
	b.MouseLeave:Connect(function()
		tweenScale(1, 0.15)
		stroke.Transparency = 0.2
		gradient.Offset = Vector2.zero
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
	local g = button:FindFirstChildOfClass("UIGradient")
	if g then
		g.Color = ColorSequence.new(top, bottom)
	end
	local s = button:FindFirstChildOfClass("UIStroke")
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
	local top, bottom, strokeColor, textColor = palette(style, nil)
	paint(button, top, bottom, strokeColor)
	local label = button:FindFirstChild("Text")
	if label and label:IsA("TextLabel") then
		label.TextColor3 = textColor
	end
end

-- 선택 상태 (탭·채널·카메라): 선택 = 밝은 바이올렛 + 금테, 해제 = 어두운 유리
function UIKit.SetSelected(button: GuiObject, selected: boolean)
	if selected then
		paint(button, UI.Violet:Lerp(UI.NeonPurple, 0.35), UI.Plum, UI.Gold, 2.2)
	else
		local top, bottom, strokeColor = palette("Ghost", nil)
		paint(button, top, bottom, strokeColor, 1.6)
	end
end

-- 럭셔리 패널: 딥 퍼플 그라데이션 + 보라 틴트 질감 + 라벤더 테두리 + 위쪽 금빛 헤어라인
function UIKit.Panel(parent: Instance, props: { Name: string?, Pos: UDim2?, Size: UDim2?, Anchor: Vector2?, Image: string?, Stroke: Color3?, Dim: number?, Z: number?, Plain: boolean? }): Frame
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
	UIKit.Corner(f, 0, 14)
	UIKit.Gradient(f, { UI.Panel, UI.PanelDark }, 90)
	UIKit.Stroke(f, if props.Stroke then props.Stroke:Lerp(UI.Lavender, 0.5) else UI.Line, 2, 0.1)
	if not props.Plain then
		local slot = props.Image or "PanelTexture"
		if slot ~= "" then
			texture(f, slot, 0.9, UI.Lavender)
		end
		local hair = Instance.new("Frame")
		hair.Name = "GoldLine"
		hair.BorderSizePixel = 0
		hair.AnchorPoint = Vector2.new(0.5, 0)
		hair.Position = UDim2.fromScale(0.5, 0)
		hair.Size = UDim2.new(0.7, 0, 0, 2)
		hair.BackgroundColor3 = WHITE
		hair.ZIndex = f.ZIndex
		hair.Parent = f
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
	UIKit.Corner(f, 0.5)
	UIKit.Gradient(f, { UI.Plum, UI.DeepPurple }, 90)
	UIKit.Stroke(f, UI.Line, 1.5, 0.2)
	local left = 0.08
	if props.Icon then
		local img = UIKit.Image(f, { Image = props.Icon, Pos = UDim2.fromScale(0.05, 0.12), Size = UDim2.fromScale(0.3, 0.76), Scale = Enum.ScaleType.Fit, Color = props.IconColor, Fallback = { UI.Gold }, Z = f.ZIndex })
		UIKit.Aspect(img, 1)
		left = 0.3
	end
	return UIKit.Label(f, { Text = props.Text or "0", Pos = UDim2.fromScale(left, 0.18), Size = UDim2.fromScale(0.94 - left, 0.64), Align = Enum.TextXAlignment.Left, Font = UI.FontBlack, Z = f.ZIndex })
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
		Text = "✦ " .. G.TitleSub .. " ✦",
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

-- Roblox 기본 상단 바 높이(px). IgnoreGuiInset 화면에서 상단 UI를 이만큼 내려 메뉴 버튼과 겹치지 않게 한다.
function UIKit.TopInset(): number
	local ok, inset = pcall(function()
		return GuiService:GetGuiInset()
	end)
	local y = if ok then (inset :: Vector2).Y else 36
	return math.max(36, y)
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

function UIKit.Modal(gui: ScreenGui, props: { Name: string, Title: string, Size: UDim2, Aspect: number?, Image: string?, Stroke: Color3?, CloseText: string? }): Modal
	local root = Instance.new("Frame")
	root.Name = props.Name
	root.Size = UDim2.fromScale(1, 1)
	root.BackgroundColor3 = Color3.fromRGB(6, 2, 12)
	root.BackgroundTransparency = 0.45
	root.Visible = false
	root.Active = true -- 뒤쪽 클릭 막기
	root.ZIndex = 50
	root.Parent = gui

	local panel = UIKit.Panel(root, {
		Name = "Panel",
		Pos = UDim2.fromScale(0.5, 0.5),
		Anchor = Vector2.new(0.5, 0.5),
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
		Pos = UDim2.fromScale(0.035, 0.025),
		Size = UDim2.fromScale(0.6, 0.075),
		Align = Enum.TextXAlignment.Left,
		Font = UI.FontBlack,
		Color = Color3.new(1, 1, 1),
		Z = 53,
	})
	UIKit.Gradient(title, { Color3.fromRGB(255, 246, 220), UI.Gold }, 90)
	local line = Instance.new("Frame")
	line.Name = "TitleLine"
	line.BorderSizePixel = 0
	line.Position = UDim2.fromScale(0.02, 0.115)
	line.Size = UDim2.new(0.96, 0, 0, 2)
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
		Text = props.CloseText or "✕",
		Pos = UDim2.fromScale(0.975, 0.022),
		Anchor = Vector2.new(1, 0),
		Size = UDim2.fromScale(0.075, 0.075),
		Style = "Ghost",
		Z = 54,
	})
	UIKit.Aspect(close, 1)

	local body = Instance.new("Frame")
	body.Name = "Body"
	body.BackgroundTransparency = 1
	body.Position = UDim2.fromScale(0.03, 0.13)
	body.Size = UDim2.fromScale(0.94, 0.85)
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
			TweenService:Create(root, TweenInfo.new(0.2), { BackgroundTransparency = 0.45 }):Play()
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
	f.Position = UDim2.fromScale(0.5, 0.12)
	f.Size = UDim2.fromScale(0.36, 0.055)
	f.BackgroundColor3 = Color3.new(1, 1, 1)
	f.BackgroundTransparency = 0.08
	f.Parent = gui
	UIKit.Corner(f, 0.4)
	UIKit.Gradient(f, { UI.Plum, UI.DeepPurple }, 90)
	UIKit.Stroke(f, (color or UI.Gold):Lerp(UI.Lavender, 0.3), 2)
	UIKit.Label(f, { Text = text, Pos = UDim2.fromScale(0.04, 0.15), Size = UDim2.fromScale(0.92, 0.7), Color = color or UI.Text })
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
