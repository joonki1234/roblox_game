--!strict
-- src/server/StudioScreenService.luau
-- 5면 LED 스튜디오의 대형 스크린 SurfaceGui (서버가 만들고 글자만 바꾼다).
--  - BackLEDWall: 벽 전체 LED 배경 (ExcelBoard는 그 앞에 따로 있다)
--  - LeftLEDWall / RightLEDWall: 벽 전체 면적 대형 스크린
--      평소(IdlePanel): 왼쪽 = 스튜디오 텐션 게이지, 오른쪽 = 현재/다음 시그 턴 안내
--      시그 중(SigPanel): 양쪽 모두 퍼포머 닉네임 + 시그 이름/등급 배너 + 이퀄라이저 + 리액션 + 호응/남은 시간
-- (9차 수정 3) 지금은 ㄷ자 벽 3면 스크린 파트(Config.SigScreens)만 세운다. 그림은 클라이언트 SigScreenController.
--  아래 좌우 벽 패널 코드는 legacySidePanels = false로 꺼져 있다.
-- 배경 그라데이션 색·회전, 이퀄라이저 막대 높이, 리액션 이모지는 클라이언트 StudioLEDController가 태그
-- (Config.Studio.Tags.Screen / ScreenEq / Reaction)를 보고 테마에 맞춰 로컬로 애니메이션한다.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local StudioScreenService = {}

local Tags = Config.Studio.Tags
local SCREEN_EQ_BARS = 24

type SigPanelRefs = {
	Idle: Frame,
	Sig: Frame,
	Banner: Frame,
	BannerText: TextLabel,
	Performer: TextLabel,
	SigName: TextLabel,
	Status: TextLabel,
}

local panels: { SigPanelRefs } = {}
local tensionFill: Frame? = nil
local tensionText: TextLabel? = nil
local turnTitle: TextLabel? = nil
local turnBody: TextLabel? = nil

local function getTheme(name: string): Config.StageTheme
	return Config.StageThemes.Themes[name] or Config.StageThemes.Themes[Config.StageThemes.DefaultTheme]
end

-- 파트 Front면 전체를 덮는 LED 스크린. 배경 Frame(태그)을 돌려준다.
local function makeSurface(part: BasePart, name: string, pixelsPerStud: number): Frame
	local existing = part:FindFirstChild(name)
	if existing then
		existing:Destroy()
	end

	local gui = Instance.new("SurfaceGui")
	gui.Name = name
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = pixelsPerStud
	gui.LightInfluence = 0
	gui.Brightness = Config.Studio.Comfort.ScreenGuiBrightness
	gui.Parent = part

	local bg = Instance.new("Frame")
	bg.Name = "LEDBackground"
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	bg.BorderSizePixel = 0
	bg.Parent = gui

	local defaultTheme = getTheme(Config.StageThemes.DefaultTheme)
	local gradient = Instance.new("UIGradient")
	gradient.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(14, 6, 28)),
		ColorSequenceKeypoint.new(0.5, defaultTheme.Primary),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(30, 14, 6)),
	})
	gradient.Parent = bg

	local stroke = Instance.new("UIStroke")
	stroke.Color = defaultTheme.Secondary
	stroke.Thickness = 8
	stroke.Parent = bg

	CollectionService:AddTag(bg, Tags.Screen)
	return bg
end

local function makeLabel(parent: Instance, name: string, pos: UDim2, size: UDim2, text: string): TextLabel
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
	stroke.Thickness = 3
	stroke.Parent = label
	return label
end

local function makeLayer(parent: Instance, name: string): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundTransparency = 1
	frame.Parent = parent
	return frame
end

-- ============================================================
-- 평소 화면
-- ============================================================

local function buildTensionIdle(idle: Frame)
	makeLabel(idle, "Title", UDim2.fromScale(0.08, 0.12), UDim2.fromScale(0.84, 0.18), "STUDIO TENSION")

	local bar = Instance.new("Frame")
	bar.Name = "Bar"
	bar.Position = UDim2.fromScale(0.1, 0.42)
	bar.Size = UDim2.fromScale(0.8, 0.16)
	bar.BackgroundColor3 = Color3.fromRGB(15, 10, 25)
	bar.Parent = idle
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.3, 0)
	corner.Parent = bar
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(255, 255, 255)
	stroke.Thickness = 4
	stroke.Parent = bar

	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(0, 1)
	fill.BackgroundColor3 = Config.Studio.BeamColors[2]
	fill.Parent = bar
	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(0.3, 0)
	fillCorner.Parent = fill

	tensionFill = fill
	tensionText = makeLabel(idle, "Hint", UDim2.fromScale(0.08, 0.66), UDim2.fromScale(0.84, 0.14), "채팅으로 텐션을 올려요! 0%")
end

local function buildTurnIdle(idle: Frame)
	turnTitle = makeLabel(idle, "Title", UDim2.fromScale(0.08, 0.14), UDim2.fromScale(0.84, 0.24), "SIG STAGE")
	turnBody = makeLabel(idle, "Body", UDim2.fromScale(0.08, 0.46), UDim2.fromScale(0.84, 0.34), "테이블에 앉으면 시그 턴이 와요")
end

-- ============================================================
-- 시그 화면 (양쪽 벽 공통)
-- ============================================================

local function buildSigPanel(bg: Frame, idle: Frame): SigPanelRefs
	local sig = makeLayer(bg, "SigPanel")
	sig.Visible = false

	-- 리액션 이모지가 떠오르는 레이어 (클라이언트가 채운다). 글자보다 뒤에 깔린다.
	local reactions = makeLayer(sig, "Reactions")
	reactions.ClipsDescendants = true
	reactions.ZIndex = 1
	CollectionService:AddTag(reactions, Tags.Reaction)

	local banner = Instance.new("Frame")
	banner.Name = "GradeBanner"
	banner.Position = UDim2.fromScale(0.15, 0.05)
	banner.Size = UDim2.fromScale(0.7, 0.16)
	banner.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	banner.BackgroundTransparency = 0.2
	banner.ZIndex = 2
	banner.Parent = sig
	local bannerCorner = Instance.new("UICorner")
	bannerCorner.CornerRadius = UDim.new(0.25, 0)
	bannerCorner.Parent = banner
	local bannerStroke = Instance.new("UIStroke")
	bannerStroke.Name = "BannerStroke"
	bannerStroke.Thickness = 6
	bannerStroke.Color = Color3.fromRGB(255, 255, 255)
	bannerStroke.Parent = banner
	local bannerText = makeLabel(banner, "Text", UDim2.fromScale(0.04, 0.12), UDim2.fromScale(0.92, 0.76), "")
	bannerText.ZIndex = 3

	local performer = makeLabel(sig, "Performer", UDim2.fromScale(0.06, 0.25), UDim2.fromScale(0.88, 0.24), "")
	performer.ZIndex = 2
	local sigName = makeLabel(sig, "SigName", UDim2.fromScale(0.1, 0.5), UDim2.fromScale(0.8, 0.11), "")
	sigName.ZIndex = 2

	-- 이퀄라이저 막대 (바닥 정렬, 높이는 클라이언트가 애니메이션)
	local eq = Instance.new("Frame")
	eq.Name = "Equalizer"
	eq.Position = UDim2.fromScale(0.06, 0.63)
	eq.Size = UDim2.fromScale(0.88, 0.24)
	eq.BackgroundTransparency = 1
	eq.ZIndex = 2
	eq.Parent = sig
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Bottom
	layout.Padding = UDim.new(0.008, 0)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = eq
	local barWidth = (1 - 0.008 * (SCREEN_EQ_BARS - 1)) / SCREEN_EQ_BARS
	for i = 1, SCREEN_EQ_BARS do
		local barFrame = Instance.new("Frame")
		barFrame.Name = "Bar" .. i
		barFrame.LayoutOrder = i
		barFrame.Size = UDim2.fromScale(barWidth, 0.2)
		barFrame.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
		barFrame.BorderSizePixel = 0
		barFrame.ZIndex = 2
		barFrame:SetAttribute("EqU", (i - 1) / (SCREEN_EQ_BARS - 1))
		barFrame.Parent = eq
		CollectionService:AddTag(barFrame, Tags.ScreenEq)
	end

	local status = makeLabel(sig, "Status", UDim2.fromScale(0.15, 0.88), UDim2.fromScale(0.7, 0.09), "")
	status.ZIndex = 2

	return {
		Idle = idle,
		Sig = sig,
		Banner = banner,
		BannerText = bannerText,
		Performer = performer,
		SigName = sigName,
		Status = status,
	}
end

local function buildSideWall(part: BasePart, buildIdle: (Frame) -> ())
	local bg = makeSurface(part, "LEDWallScreen", 16)
	local idle = makeLayer(bg, "IdlePanel")
	buildIdle(idle)
	table.insert(panels, buildSigPanel(bg, idle))
end

-- ============================================================
-- Public API
-- ============================================================

-- 무대 뒤 3분할 대형 시그 스크린 (Config.SigScreens). Workspace에 같은 이름 폴더가 있으면 그대로 둔다.
-- 파트 자체는 투명, 그림(평소 = 보라·골드 무대, 시그 = 핑크/골드/블루)은 클라이언트 SigScreenController가 SurfaceGui로 띄운다.
local function ensureSigScreens()
	local cfg = Config.SigScreens
	local folder = workspace:FindFirstChild(cfg.FolderName)
	if folder then
		return
	end
	-- StreamingEnabled에서도 클라이언트가 항상 받도록 Persistent 모델로 묶는다
	local created = Instance.new("Model")
	created.Name = cfg.FolderName
	created.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	for i, spec in cfg.Screens do
		local pos = spec.Center
		local part = Instance.new("Part")
		part.Name = spec.Name
		part.Size = Vector3.new(spec.Width, spec.Height, cfg.Depth)
		-- 앞면(Front)이 무대 쪽을 향하게
		part.CFrame = CFrame.lookAt(pos, pos + spec.Facing)
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.Transparency = 1
		part:SetAttribute("Order", i)
		part.Parent = created
	end
	created.Parent = workspace
end

-- 예전 ㄷ자 벽(뒤·왼쪽·오른쪽) LED 화면·패널·장식(이퀄라이저 기둥, 위아래 네온 라인)을 치운다. 3면 스크린이 그 자리를 채운다.
-- (저장된 플레이스에 이미 만들어진 StudioDecor가 있어도 지운다. 2026-12-17부터 ExcelBoard 네온 프레임도 지운다)
local OLD_WALL_DECOR = {
	BoardFrame1 = true,
	BoardFrame2 = true,
	BoardFrame3 = true,
	BoardFrame4 = true,
	BackWallTopLine = true,
	BackWallBottomLine = true,
	LeftLEDWallTopLine = true,
	LeftLEDWallBottomLine = true,
	RightLEDWallTopLine = true,
	RightLEDWallBottomLine = true,
}
local function clearWallLED(parts: { [string]: BasePart })
	for _, name in { "BackLEDWall", "LeftLEDWall", "RightLEDWall" } do
		local wall = parts[name]
		if wall then
			for _, child in wall:GetChildren() do
				if child:IsA("SurfaceGui") or child:IsA("Decal") or child:IsA("Texture") then
					child:Destroy()
				end
			end
		end
	end
	local decor = workspace:FindFirstChild(Config.Studio.DecorFolderName)
	if decor then
		for _, d in decor:GetDescendants() do
			if d:IsA("BasePart") and (string.match(d.Name, "^Eq[LR]%d+_%d+$") or OLD_WALL_DECOR[d.Name]) then
				d:Destroy()
			end
		end
	end
end

function StudioScreenService.Init(parts: { [string]: BasePart })
	table.clear(panels)
	clearWallLED(parts)
	ensureSigScreens()
	-- (9차 수정 3) 좌우 벽의 텐션/다음 시그/퍼포머 패널은 만들지 않는다. 3면 모두 SigScreens 그림만.
	-- SetTension / SetTurnText / SetSigGrade 등은 패널이 없으면 아무것도 하지 않는다.
	local legacySidePanels = false
	if legacySidePanels and parts.LeftLEDWall then
		buildSideWall(parts.LeftLEDWall, buildTensionIdle)
	end
	if legacySidePanels and parts.RightLEDWall then
		buildSideWall(parts.RightLEDWall, buildTurnIdle)
	end
end

function StudioScreenService.SetTension(value: number, max: number)
	local ratio = if max > 0 then math.clamp(value / max, 0, 1) else 0
	if tensionFill then
		tensionFill.Size = UDim2.fromScale(ratio, 1)
		tensionFill.BackgroundColor3 = if ratio >= 1 then Color3.fromRGB(255, 70, 120) else Config.Studio.BeamColors[2]
	end
	if tensionText then
		tensionText.Text = if ratio >= 1
			then "텐션 MAX! 시그 폭발 대기"
			else ("채팅으로 텐션을 올려요! %d%%"):format(math.floor(ratio * 100))
	end
end

-- 오른쪽 벽 평소 화면 (다음 시그 순서 안내)
function StudioScreenService.SetTurnText(title: string, body: string)
	if turnTitle then
		turnTitle.Text = title
	end
	if turnBody then
		turnBody.Text = body
	end
end

-- 시그 등급 배너만 바꾼다 (턴 중 등급이 달아오를 때)
function StudioScreenService.SetSigGrade(grade: string, sigName: string)
	local theme = getTheme(grade)
	for _, refs in panels do
		refs.BannerText.Text = theme.Banner
		refs.BannerText.TextColor3 = theme.Accent
		refs.Banner.BackgroundColor3 = theme.Primary:Lerp(Color3.new(0, 0, 0), 0.55)
		local stroke = refs.Banner:FindFirstChild("BannerStroke")
		if stroke and stroke:IsA("UIStroke") then
			stroke.Color = theme.Secondary
		end
		refs.SigName.Text = sigName
	end
end

-- 시그 발동: 양쪽 벽을 시그 화면으로 전환
function StudioScreenService.ShowSig(performerName: string, grade: string, sigName: string)
	StudioScreenService.SetSigGrade(grade, sigName)
	for _, refs in panels do
		refs.Performer.Text = performerName
		refs.Status.Text = ""
		refs.Idle.Visible = false
		refs.Sig.Visible = true
	end
end

-- 시그 중 하단 상태줄 (호응 점수·남은 시간 등)
function StudioScreenService.SetSigStatus(text: string)
	for _, refs in panels do
		refs.Status.Text = text
	end
end

-- 시그 종료: 평소 화면으로 복귀 (배경 색 복귀는 클라이언트가 부드럽게 블렌드)
function StudioScreenService.HideSig()
	for _, refs in panels do
		refs.Sig.Visible = false
		refs.Idle.Visible = true
	end
end

return StudioScreenService
