--!strict
-- src/server/StudioScreenService.luau
-- 좌우 네온 비주얼 스크린(LeftScreen / RightScreen) SurfaceGui.
--  - LeftScreen: 스튜디오 텐션 게이지 (ChatHypeService)
--  - RightScreen: 현재 시그 턴 / 다음 순서 안내 (SigTurnService)
-- 중앙 ExcelBoard 순위표는 ExcelBoardService가 담당한다. 이 모듈은 표시만 한다.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)

local StudioScreenService = {}

local tensionFill: Frame? = nil
local tensionText: TextLabel? = nil
local turnTitle: TextLabel? = nil
local turnBody: TextLabel? = nil

local NEON_A = Config.Studio.BeamColors[1]
local NEON_B = Config.Studio.BeamColors[2]

local function makeSurface(part: BasePart, name: string): Frame
	local existing = part:FindFirstChild(name)
	if existing then
		existing:Destroy()
	end

	local gui = Instance.new("SurfaceGui")
	gui.Name = name
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 30
	gui.LightInfluence = 0
	gui.Brightness = 1.5
	gui.Parent = part

	local bg = Instance.new("Frame")
	bg.Name = "Background"
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	bg.BorderSizePixel = 0
	bg.Parent = gui

	-- 보라 <-> 노랑 네온 그라데이션이 천천히 회전
	local gradient = Instance.new("UIGradient")
	gradient.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(20, 8, 40)),
		ColorSequenceKeypoint.new(0.5, NEON_A),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(40, 20, 8)),
	})
	gradient.Rotation = 0
	gradient.Parent = bg
	TweenService:Create(gradient, TweenInfo.new(8, Enum.EasingStyle.Linear, Enum.EasingDirection.In, -1), { Rotation = 360 }):Play()

	local stroke = Instance.new("UIStroke")
	stroke.Color = NEON_B
	stroke.Thickness = 6
	stroke.Parent = bg

	return bg
end

local function makeLabel(parent: Frame, name: string, pos: UDim2, size: UDim2, text: string): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.Position = pos
	label.Size = size
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBlack
	label.TextScaled = true
	label.TextColor3 = Color3.fromRGB(255, 255, 255)
	label.Text = text
	label.Parent = parent

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(0, 0, 0)
	stroke.Thickness = 2
	stroke.Parent = label
	return label
end

local function buildTensionScreen(part: BasePart)
	local bg = makeSurface(part, "TensionScreen")
	makeLabel(bg, "Title", UDim2.fromScale(0.05, 0.08), UDim2.fromScale(0.9, 0.22), "STUDIO TENSION")

	local bar = Instance.new("Frame")
	bar.Name = "Bar"
	bar.Position = UDim2.fromScale(0.08, 0.42)
	bar.Size = UDim2.fromScale(0.84, 0.2)
	bar.BackgroundColor3 = Color3.fromRGB(15, 10, 25)
	bar.Parent = bg
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.3, 0)
	corner.Parent = bar
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(255, 255, 255)
	stroke.Thickness = 3
	stroke.Parent = bar

	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(0, 1)
	fill.BackgroundColor3 = NEON_B
	fill.Parent = bar
	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(0.3, 0)
	fillCorner.Parent = fill

	tensionFill = fill
	tensionText = makeLabel(bg, "Hint", UDim2.fromScale(0.05, 0.7), UDim2.fromScale(0.9, 0.2), "채팅으로 텐션을 올려요! 0%")
end

local function buildTurnScreen(part: BasePart)
	local bg = makeSurface(part, "SigTurnScreen")
	turnTitle = makeLabel(bg, "Title", UDim2.fromScale(0.05, 0.1), UDim2.fromScale(0.9, 0.3), "SIG STAGE")
	turnBody = makeLabel(bg, "Body", UDim2.fromScale(0.05, 0.48), UDim2.fromScale(0.9, 0.4), "테이블에 앉으면 시그 턴이 와요")
end

-- ============================================================
-- Public API
-- ============================================================

function StudioScreenService.Init(parts: { [string]: BasePart })
	if parts.LeftScreen then
		buildTensionScreen(parts.LeftScreen)
	end
	if parts.RightScreen then
		buildTurnScreen(parts.RightScreen)
	end
end

function StudioScreenService.SetTension(value: number, max: number)
	local ratio = if max > 0 then math.clamp(value / max, 0, 1) else 0
	if tensionFill then
		tensionFill.Size = UDim2.fromScale(ratio, 1)
		tensionFill.BackgroundColor3 = if ratio >= 1 then Color3.fromRGB(255, 70, 120) else NEON_B
	end
	if tensionText then
		tensionText.Text = if ratio >= 1
			then "텐션 MAX! 시그 폭발 대기"
			else ("채팅으로 텐션을 올려요! %d%%"):format(math.floor(ratio * 100))
	end
end

function StudioScreenService.SetTurnText(title: string, body: string)
	if turnTitle then
		turnTitle.Text = title
	end
	if turnBody then
		turnBody.Text = body
	end
end

return StudioScreenService
