--!strict
-- src/server/ExcelBoardService.luau
-- ExcelBoard SurfaceGui 생성 + leaderstats 기반 실시간 순위표 갱신.
-- Single Main Booth Authority(CLAUDE.md): 순위·직급 계산은 서버 RankService가 하고, 이 모듈은 표시만 한다.
-- 좌석/라운드 등 다른 시스템은 SetPlayerStatus로 상태 칸만 주입한다.
-- 최상단 타이틀 바는 CompanySign 태그를 달아 CompanyBrandService가 "{company} 직급 현황표"로 채운다.
-- 재정렬이 끝날 때마다 Ranked 신호로 순위 결과를 내보낸다(회사명 브랜딩 등).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local RankService = require(script.Parent.RankService)

local ExcelBoardService = {}

type RowState = {
	Row: Frame,
	Cells: { [string]: TextLabel },
}

type PlayerDisplay = {
	Status: string,
}

local playerDisplay: { [Player]: PlayerDisplay } = {}
local rowPool: { RowState } = {}
local refreshScheduled = false

local rankedEvent = Instance.new("BindableEvent")
-- (ranked: { RankService.RankEntry }) 순위표를 다시 그린 직후 발생
ExcelBoardService.Ranked = rankedEvent.Event

-- ============================================================
-- UI 빌더 헬퍼
-- ============================================================

local function applyGrid(cell: TextLabel)
	local stroke = Instance.new("UIStroke")
	stroke.Color = Config.Leaderboard.GridLineColor
	stroke.Thickness = 1
	stroke.Parent = cell
end

local function createCell(name: string, scale: number, parent: Frame): TextLabel
	local cell = Instance.new("TextLabel")
	cell.Name = name
	cell.Size = UDim2.fromScale(scale, 1)
	cell.BackgroundTransparency = 1
	cell.Font = Enum.Font.SourceSansBold
	cell.TextScaled = true
	cell.TextColor3 = Color3.new(0, 0, 0)
	cell.Text = ""
	cell.Parent = parent
	applyGrid(cell)
	return cell
end

local function createHeader(container: Frame)
	local header = Instance.new("Frame")
	header.Name = "Header"
	header.Size = UDim2.fromScale(1, Config.Leaderboard.HeaderScale)
	header.BackgroundColor3 = Config.Leaderboard.HeaderColor
	header.BorderSizePixel = 0
	header.LayoutOrder = 0
	header.Parent = container

	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = header

	for i, col in Config.Leaderboard.Columns do
		local cell = createCell(col.Key, col.Scale, header)
		cell.Text = col.Header
		cell.TextColor3 = Config.Leaderboard.HeaderTextColor
		cell.LayoutOrder = i
	end
end

local function createRow(index: number, container: Frame): RowState
	local row = Instance.new("Frame")
	row.Name = "Row" .. index
	row.Size = UDim2.fromScale(1, Config.Leaderboard.RowScale)
	row.BackgroundColor3 = (index % 2 == 0) and Config.Leaderboard.RowColorB or Config.Leaderboard.RowColorA
	row.BorderSizePixel = 0
	row.LayoutOrder = index
	row.Visible = false
	row.Parent = container

	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = row

	local cells: { [string]: TextLabel } = {}
	for i, col in Config.Leaderboard.Columns do
		local cell = createCell(col.Key, col.Scale, row)
		cell.LayoutOrder = i
		cells[col.Key] = cell
	end

	return { Row = row, Cells = cells }
end

-- 최상단 회사명 타이틀 바
local function createTitle(container: Frame)
	local title = Instance.new("TextLabel")
	title.Name = "CompanyTitle"
	title.Size = UDim2.fromScale(1, Config.Leaderboard.TitleScale)
	title.BackgroundColor3 = Config.Leaderboard.TitleColor
	title.BorderSizePixel = 0
	title.LayoutOrder = -1
	title.Font = Enum.Font.GothamBlack
	title.TextScaled = true
	title.TextColor3 = Config.Leaderboard.TitleTextColor
	title.Text = (Config.Brand.BoardTitleFormat:gsub(Config.Brand.Placeholder, function()
		return Config.Brand.DefaultName
	end))
	title:SetAttribute(Config.Brand.FormatAttribute, Config.Brand.BoardTitleFormat)
	title.Parent = container

	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0.12, 0)
	padding.PaddingBottom = UDim.new(0.12, 0)
	padding.Parent = title

	CollectionService:AddTag(title, Config.Brand.Tag)
end

-- ExcelBoard 파트에 SurfaceGui + 헤더 + 빈 행 풀을 구성한다 (재실행해도 중복 생성 안 함).
local function ensureGui(boothPart: BasePart): Frame
	-- 이미 ExcelBoardGui가 있으면(플레이스에 저장된 경우 등) 행 풀 참조가 없으므로 제거 후 다시 만든다.
	local existingGui = boothPart:FindFirstChild("ExcelBoardGui")
	if existingGui then
		existingGui:Destroy()
	end
	table.clear(rowPool)

	local gui = Instance.new("SurfaceGui")
	gui.Name = "ExcelBoardGui"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = Config.WallBoards.ExcelPixelsPerStud
	gui.LightInfluence = 0 -- 조명·스포트라이트에 하얗게 날아가지 않게 (2026-12-17)
	gui.Brightness = 1
	gui.Parent = boothPart

	local body = Instance.new("Frame")
	body.Name = "Body"
	body.Size = UDim2.fromScale(1, 1)
	body.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	body.BorderSizePixel = 0
	body.Parent = gui

	local listLayout = Instance.new("UIListLayout")
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Parent = body

	createTitle(body)
	createHeader(body)

	for i = 1, Config.Leaderboard.MaxRows do
		table.insert(rowPool, createRow(i, body))
	end

	return body
end

-- ============================================================
-- 데이터 & 정렬
-- ============================================================

local function refresh()
	refreshScheduled = false

	-- 순위·직급 산정은 RankService(서버 권위)에 위임한다.
	local ranked = RankService.Compute()

	for i, rowState in rowPool do
		local entry = ranked[i]
		if entry then
			local display = playerDisplay[entry.Player]
			local status = display and display.Status or Config.Leaderboard.DefaultStatus

			rowState.Cells.Rank.Text = tostring(entry.Rank)
			rowState.Cells.Tier.Text = entry.Tier
			rowState.Cells.Name.Text = entry.Player.Name
			rowState.Cells.Balloons.Text = Config.Currency.Balloons(entry.Balloons)
			rowState.Cells.Status.Text = status
			rowState.Row.Visible = true
		else
			-- (2026-12-17) 빈 순위도 줄을 남겨 둔다 (한두 명일 때 판 전체가 하얀 빈칸으로 보이지 않게)
			rowState.Cells.Rank.Text = tostring(i)
			rowState.Cells.Tier.Text = ""
			rowState.Cells.Name.Text = "-"
			rowState.Cells.Balloons.Text = ""
			rowState.Cells.Status.Text = ""
			rowState.Row.Visible = true
		end
	end

	rankedEvent:Fire(ranked)
end

-- 짧은 시간 내 여러 스탯 변경(동시 후원 등)을 한 번의 재정렬로 묶어 처리한다.
local function scheduleRefresh()
	if refreshScheduled then
		return
	end
	refreshScheduled = true
	task.delay(Config.Leaderboard.RefreshDebounce, refresh)
end

-- ============================================================
-- Player 라이프사이클
-- ============================================================

local function setupLeaderstats(player: Player)
	local stats = Instance.new("Folder")
	stats.Name = "leaderstats"
	stats.Parent = player

	local balloons = Instance.new("NumberValue")
	balloons.Name = Config.Leaderboard.StatName
	balloons.Value = 0
	balloons.Parent = stats
	balloons.Changed:Connect(scheduleRefresh)

	playerDisplay[player] = {
		Status = Config.Leaderboard.DefaultStatus,
	}

	scheduleRefresh()
end

local function teardownPlayer(player: Player)
	playerDisplay[player] = nil
	scheduleRefresh()
end

-- ============================================================
-- Public API
-- ============================================================

function ExcelBoardService.Init(excelBoardPart: BasePart)
	-- (2026-12-16) 별풍선 후원 순위를 가운데 벽에 크게: 저장된 플레이스의 예전 크기여도 벽 크기로 키운다
	local wb = Config.WallBoards
	local pos = excelBoardPart.Position
	excelBoardPart.Size = wb.ExcelSize
	excelBoardPart.CFrame = CFrame.lookAt(Vector3.new(0, wb.ExcelCenterY, pos.Z), Vector3.new(0, wb.ExcelCenterY, pos.Z + 10))
	ensureGui(excelBoardPart)

	Players.PlayerAdded:Connect(setupLeaderstats)
	Players.PlayerRemoving:Connect(teardownPlayer)

	-- Init 호출 시점에 이미 접속해 있던 플레이어(스튜디오 테스트 등) 보정
	for _, player in Players:GetPlayers() do
		if not playerDisplay[player] then
			setupLeaderstats(player)
		end
	end

	scheduleRefresh()
end

-- 좌석/라운드 등 다른 시스템이 상태 칸(대표석/멤버석/시그 중/대기 등)을 바꿀 때 사용한다.
function ExcelBoardService.SetPlayerStatus(player: Player, status: string)
	local display = playerDisplay[player]
	if display then
		display.Status = status
		scheduleRefresh()
	end
end

return ExcelBoardService
