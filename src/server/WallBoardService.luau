--!strict
-- src/server/WallBoardService.luau
-- ㄷ자 좌우 벽 순위판 (2026-12-16, 서버 권위 표시).
--  - 왼쪽 벽(SigScreenLeft): 직급 서열표. 대표(대표석 주인) > 부대표(1위) > … > 사원(9위) > 인턴(그 외 / 별풍선 0개)
--    직급마다 지금 그 자리에 있는 사람 이름과 누적 별풍선을 보여 준다. 순위·직급 산정은 RankService(ExcelBoardService.Ranked).
--  - 오른쪽 벽(SigScreenRight): 방송 참여 순위 (접속 시간, LeaderboardService.Ranked("Playtime")) 상위 10명.
--  - 가운데 벽 별풍선 후원 순위는 ExcelBoard(ExcelBoardService)를 벽 크기로 키운 것.
-- 벽 파트는 StudioScreenService가 만든 SigScreens 모델 안에 있다. 벽 그림(클라이언트 SigScreenController, ZOffset 10) 위에 뜨도록 ZOffset 20.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local TierTable = require(ReplicatedStorage.Shared.TierTable)
local ExcelBoardService = require(script.Parent.ExcelBoardService)
local SeatService = require(script.Parent.SeatService)
local LeaderboardService = require(script.Parent.LeaderboardService)
local RankService = require(script.Parent.RankService)

local WallBoardService = {}

local WB = Config.WallBoards
local WHITE = Color3.new(1, 1, 1)

type Row = { Frame: Frame, Left: TextLabel, Name: TextLabel, Value: TextLabel }

local started = false
local tierRows: { Row } = {}
local playRows: { Row } = {}
local lastRanked: { RankService.RankEntry } = {}

local function label(parent: Instance, text: string, pos: UDim2, size: UDim2, font: Enum.Font, color: Color3, align: Enum.TextXAlignment?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Position = pos
	l.Size = size
	l.Font = font
	l.Text = text
	l.TextScaled = true
	l.TextColor3 = color
	l.TextXAlignment = align or Enum.TextXAlignment.Center
	l.Parent = parent
	local s = Instance.new("UIStroke")
	s.Thickness = 2
	s.Color = Color3.fromRGB(20, 4, 30)
	s.Parent = l
	return l
end

-- 벽 파트 앞면에 반투명 순위판 패널을 세우고 행 count개를 만든다
local function buildBoard(wall: BasePart, title: string, headers: { string }, count: number): { Row }
	local old = wall:FindFirstChild("WallBoardGui")
	if old then
		old:Destroy()
	end
	local gui = Instance.new("SurfaceGui")
	gui.Name = "WallBoardGui"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = WB.SidePixelsPerStud
	gui.ZOffset = 20
	gui.LightInfluence = 0
	gui.Brightness = 1.6
	gui.Parent = wall

	local panel = Instance.new("Frame")
	panel.Name = "Board"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.fromScale(0.5, WB.SideCenterYScale)
	panel.Size = UDim2.fromScale(WB.SideWidthScale, WB.SideHeightScale)
	panel.BackgroundColor3 = WB.PanelColor
	panel.BackgroundTransparency = WB.PanelTransparency
	panel.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.03, 0)
	corner.Parent = panel
	local stroke = Instance.new("UIStroke")
	stroke.Color = WB.AccentColor
	stroke.Thickness = 6
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = panel

	label(panel, title, UDim2.fromScale(0.04, 0.02), UDim2.fromScale(0.92, 0.1), Enum.Font.GothamBlack, WB.AccentColor)
	local header = Instance.new("Frame")
	header.BackgroundColor3 = Color3.fromRGB(80, 30, 100)
	header.BorderSizePixel = 0
	header.Position = UDim2.fromScale(0.03, 0.13)
	header.Size = UDim2.fromScale(0.94, 0.065)
	header.Parent = panel
	local hc = Instance.new("UICorner")
	hc.CornerRadius = UDim.new(0.3, 0)
	hc.Parent = header
	label(header, headers[1], UDim2.fromScale(0.02, 0.1), UDim2.fromScale(0.2, 0.8), Enum.Font.GothamBold, WHITE)
	label(header, headers[2], UDim2.fromScale(0.24, 0.1), UDim2.fromScale(0.44, 0.8), Enum.Font.GothamBold, WHITE)
	label(header, headers[3], UDim2.fromScale(0.7, 0.1), UDim2.fromScale(0.28, 0.8), Enum.Font.GothamBold, WHITE)

	local rows: { Row } = {}
	local top, bottom = 0.21, 0.97
	local h = (bottom - top) / count
	for i = 1, count do
		local row = Instance.new("Frame")
		row.BackgroundColor3 = if i % 2 == 0 then Color3.fromRGB(60, 24, 80) else Color3.fromRGB(42, 16, 58)
		row.BackgroundTransparency = 0.15
		row.BorderSizePixel = 0
		row.Position = UDim2.fromScale(0.03, top + (i - 1) * h)
		row.Size = UDim2.fromScale(0.94, h * 0.9)
		row.Parent = panel
		local rc = Instance.new("UICorner")
		rc.CornerRadius = UDim.new(0.25, 0)
		rc.Parent = row
		table.insert(rows, {
			Frame = row,
			Left = label(row, "", UDim2.fromScale(0.02, 0.1), UDim2.fromScale(0.2, 0.8), Enum.Font.GothamBlack, WB.AccentColor),
			Name = label(row, "", UDim2.fromScale(0.25, 0.12), UDim2.fromScale(0.43, 0.76), Enum.Font.GothamBold, WHITE, Enum.TextXAlignment.Left),
			Value = label(row, "", UDim2.fromScale(0.7, 0.12), UDim2.fromScale(0.28, 0.76), Enum.Font.GothamBold, Color3.fromRGB(255, 170, 200)),
		})
	end
	return rows
end

local function setRow(row: Row, left: string, name: string, value: string, highlight: boolean?)
	row.Left.Text = left
	row.Name.Text = name
	row.Value.Text = value
	row.Name.TextColor3 = if highlight then WB.AccentColor else WHITE
end

-- 직급 서열표: [대표] + TierTable.ByRank(순위 1~9) + [인턴]
local function refreshTiers()
	if #tierRows == 0 then
		return
	end
	local throne = SeatService.GetThroneOwner()
	setRow(tierRows[1], WB.ThroneTitle, if throne then throne.DisplayName else "공석", "대표석", throne ~= nil)
	local byRank: { [number]: RankService.RankEntry } = {}
	local interns = 0
	for _, entry in lastRanked do
		if entry.Player.Parent ~= nil then
			if entry.Balloons > 0 and TierTable.ByRank[entry.Rank] then
				byRank[entry.Rank] = entry
			else
				interns += 1
			end
		end
	end
	for i, tier in TierTable.ByRank do
		local row = tierRows[i + 1]
		if row then
			local e = byRank[i]
			setRow(row, tier, if e then e.Player.DisplayName else "-", if e then Config.Currency.Balloons(e.Balloons) else "", e ~= nil)
		end
	end
	local last = tierRows[#TierTable.ByRank + 2]
	if last then
		setRow(last, TierTable.DefaultTier, if interns > 0 then ("%d명"):format(interns) else "-", "그 외 / ❤ 0개")
	end
end

local function refreshPlaytime()
	if #playRows == 0 then
		return
	end
	local list = LeaderboardService.Ranked("Playtime")
	for i, row in playRows do
		local e = list[i]
		if e then
			setRow(row, ("%d위"):format(i), e.Player.DisplayName, ("%d분"):format(math.floor(e.Value)), i == 1)
		else
			setRow(row, ("%d위"):format(i), "-", "")
		end
	end
end

local function findWall(name: string): BasePart?
	local folder = workspace:FindFirstChild(Config.SigScreens.FolderName)
	local part = folder and folder:FindFirstChild(name)
	return if part and part:IsA("BasePart") then part else nil
end

function WallBoardService.Init()
	if started then
		return
	end
	started = true
	local screens = Config.SigScreens.Screens
	local leftWall = findWall(screens[1].Name)
	local rightWall = findWall(screens[3].Name)
	if leftWall then
		tierRows = buildBoard(leftWall, WB.TierTitle, { "직급", "이름", "별풍선" }, #TierTable.ByRank + 2)
	else
		warn("[WallBoardService] 왼쪽 벽 스크린이 없어 직급 서열표를 건너뜀")
	end
	if rightWall then
		playRows = buildBoard(rightWall, WB.PlaytimeTitle, { "순위", "이름", "참여 시간" }, WB.PlaytimeRows)
	else
		warn("[WallBoardService] 오른쪽 벽 스크린이 없어 참여 순위를 건너뜀")
	end
	ExcelBoardService.Ranked:Connect(function(ranked: { RankService.RankEntry })
		lastRanked = ranked
		refreshTiers()
	end)
	Players.PlayerRemoving:Connect(function()
		task.defer(refreshTiers)
	end)
	task.spawn(function()
		while true do
			refreshTiers()
			refreshPlaytime()
			task.wait(WB.RefreshSeconds)
		end
	end)
end

return WallBoardService
