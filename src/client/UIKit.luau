--!strict
-- src/client/UIKit.luau
-- 코드 UI 공통 키트. 외부 .rbxm 없이 ScreenGui를 바로 그린다 (CLAUDE.md Procedural & Safe UI).
--  - UDim2.fromScale + UICorner + UIStroke + UIGradient 기본, Config.Assets 이미지가 있으면 배경·아이콘에 깔고 없으면 그라데이션 Fallback
--  - 버튼 hover/press 애니메이션 + 클릭 효과음, 모달(어두운 배경 + 팝인), 토스트, 화면 파티클 버스트, 숫자 포맷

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
	Color: Color3?, -- 주 색 (그라데이션 위쪽)
	Color2: Color3?, -- 그라데이션 아래쪽 (없으면 어둡게)
	TextColor: Color3?,
	Icon: string?, -- 왼쪽 아이콘 이미지 슬롯
	IconColor: Color3?,
	Stroke: Color3?,
	Anchor: Vector2?,
	Font: Enum.Font?,
	Z: number?,
	Silent: boolean?,
}

function UIKit.Button(parent: Instance, props: ButtonProps): TextButton
	local base = props.Color or UI.Purple
	local b = Instance.new("TextButton")
	b.Name = props.Name or "Button"
	b.Position = props.Pos or UDim2.fromScale(0, 0)
	b.Size = props.Size or UDim2.fromScale(0.2, 0.08)
	b.AnchorPoint = props.Anchor or Vector2.zero
	b.BackgroundColor3 = Color3.new(1, 1, 1)
	b.AutoButtonColor = false
	b.Text = ""
	if props.Z then
		b.ZIndex = props.Z
	end
	b.Parent = parent
	UIKit.Corner(b, 0.22)
	local gradient = UIKit.Gradient(b, { base, props.Color2 or base:Lerp(Color3.new(0, 0, 0), 0.35) }, 90)
	local stroke = UIKit.Stroke(b, props.Stroke or base:Lerp(Color3.new(1, 1, 1), 0.35), 1.5, 0.15)

	local iconId = UIKit.Asset(props.Icon)
	local textLeft = 0.06
	if iconId ~= "" then
		local icon = Instance.new("ImageLabel")
		icon.Name = "Icon"
		icon.BackgroundTransparency = 1
		icon.AnchorPoint = Vector2.new(0, 0.5)
		icon.Position = UDim2.fromScale(0.05, 0.5)
		icon.Size = UDim2.fromScale(0.7, 0.7)
		icon.Image = iconId
		icon.ImageColor3 = props.IconColor or Color3.new(1, 1, 1)
		icon.ScaleType = Enum.ScaleType.Fit
		UIKit.Aspect(icon, 1)
		icon.ZIndex = b.ZIndex + 1
		icon.Parent = b
		textLeft = 0.2
	end
	local text = UIKit.Label(b, {
		Name = "Text",
		Text = props.Text or "",
		Pos = UDim2.fromScale(textLeft, 0.16),
		Size = UDim2.fromScale(1 - textLeft - 0.06, 0.68),
		Color = props.TextColor or UI.Text,
		Font = props.Font or UI.FontBlack,
		Z = b.ZIndex + 1,
	})
	local textStroke = Instance.new("UIStroke")
	textStroke.Thickness = 1
	textStroke.Transparency = 0.55
	textStroke.Color = Color3.new(0, 0, 0)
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
		stroke.Transparency = 0.15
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

-- 버튼 색 바꾸기
function UIKit.SetColor(button: GuiObject, color: Color3, color2: Color3?)
	local g = button:FindFirstChildOfClass("UIGradient")
	if g then
		g.Color = ColorSequence.new(color, color2 or color:Lerp(Color3.new(0, 0, 0), 0.35))
	end
	local s = button:FindFirstChildOfClass("UIStroke")
	if s then
		s.Color = color:Lerp(Color3.new(1, 1, 1), 0.35)
	end
end

-- 네온 패널: 배경 이미지(있으면) + 어두운 반투명 덮개 + 테두리
function UIKit.Panel(parent: Instance, props: { Name: string?, Pos: UDim2?, Size: UDim2?, Anchor: Vector2?, Image: string?, Stroke: Color3?, Dim: number?, Z: number? }): Frame
	local f = Instance.new("Frame")
	f.Name = props.Name or "Panel"
	f.Position = props.Pos or UDim2.fromScale(0, 0)
	f.Size = props.Size or UDim2.fromScale(1, 1)
	f.AnchorPoint = props.Anchor or Vector2.zero
	f.BackgroundColor3 = UI.PanelDark
	f.BackgroundTransparency = 0.08
	f.ClipsDescendants = true
	if props.Z then
		f.ZIndex = props.Z
	end
	f.Parent = parent
	UIKit.Corner(f, 0, 14)
	UIKit.Stroke(f, props.Stroke or UI.Line, 2, 0.1)
	if props.Image then
		local bg = UIKit.Image(f, { Name = "Bg", Image = props.Image, Transparency = 0.45, Z = f.ZIndex })
		UIKit.Corner(bg, 0, 14)
		local dim = Instance.new("Frame")
		dim.Name = "Dim"
		dim.Size = UDim2.fromScale(1, 1)
		dim.BorderSizePixel = 0
		dim.BackgroundColor3 = UI.PanelDark
		dim.BackgroundTransparency = props.Dim or 0.35
		dim.ZIndex = f.ZIndex
		dim.Parent = f
		UIKit.Gradient(dim, { Color3.fromRGB(40, 20, 60), Color3.fromRGB(8, 4, 14) }, 90)
	end
	return f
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
	root.BackgroundColor3 = Color3.new(0, 0, 0)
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
		Image = props.Image or "PanelBackground",
		Stroke = props.Stroke or Color3.fromRGB(200, 120, 255),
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
		Z = 53,
	})
	local line = Instance.new("Frame")
	line.Name = "TitleLine"
	line.BorderSizePixel = 0
	line.Position = UDim2.fromScale(0.02, 0.115)
	line.Size = UDim2.new(0.96, 0, 0, 2)
	line.BackgroundColor3 = Color3.new(1, 1, 1)
	line.ZIndex = 53
	line.Parent = panel
	UIKit.Gradient(line, { Color3.fromRGB(255, 120, 200), Color3.fromRGB(150, 90, 255), Color3.fromRGB(80, 200, 255) }, 0)

	local close = UIKit.Button(panel, {
		Name = "Close",
		Text = props.CloseText or "닫기",
		Pos = UDim2.fromScale(0.965, 0.022),
		Anchor = Vector2.new(1, 0),
		Size = UDim2.fromScale(0.12, 0.075),
		Color = Color3.fromRGB(240, 100, 120),
		Z = 54,
	})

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
	f.BackgroundColor3 = UI.PanelDark
	f.BackgroundTransparency = 0.1
	f.Parent = gui
	UIKit.Corner(f, 0.4)
	UIKit.Stroke(f, color or UI.Gold, 2)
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
