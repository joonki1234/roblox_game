--!strict
-- src/server/ExcelBoardService.luau
-- ExcelBoard SurfaceGui 생성 + leaderstats 기반 실시간 순위표 갱신.
-- Single Main Booth Authority(CLAUDE.md): 순위 계산은 전적으로 서버(이 모듈)에서만 한다.
-- 직급/가챠/부스 시스템(Step3~5)은 SetPlayerTier/SetPlayerStatus로 결과만 주입한다.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local ExcelBoardService = {}

type RowState = {
	Row: Frame,
	Cells: { [string]: TextLabel },
}

type PlayerDisplay = {
	Tier: string,
	Status: string,
}

local playerDisplay: { [Player]: PlayerDisplay } = {}
local rowPool: { RowState } = {}
local refreshScheduled = false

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
	header.Size = UDim2.new(1, 0, 0, 36)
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
	row.Size = UDim2.new(1, 0, 0, 30)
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
	gui.PixelsPerStud = 36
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

	createHeader(body)

	for i = 1, Config.Leaderboard.MaxRows do
		table.insert(rowPool, createRow(i, body))
	end

	return body
end

-- ============================================================
-- 데이터 & 정렬
-- ============================================================

local function getBalloons(player: Player): number
	local stats = player:FindFirstChild("leaderstats")
	local stat = stats and stats:FindFirstChild(Config.Leaderboard.StatName)
	if stat and stat:IsA("NumberValue") then
		return stat.Value
	end
	return 0
end

local function refresh()
	refreshScheduled = false

	local ranked: { { Player: Player, Balloons: number } } = {}
	for _, player in Players:GetPlayers() do
		table.insert(ranked, { Player = player, Balloons = getBalloons(player) })
	end

	-- 별풍선 내림차순, 동점이면 이름 -> UserId 오름차순으로 고정해 갱신마다 순서가 흔들리지 않게 한다.
	table.sort(ranked, function(a, b)
		if a.Balloons ~= b.Balloons then
			return a.Balloons > b.Balloons
		end
		if a.Player.Name ~= b.Player.Name then
			return a.Player.Name < b.Player.Name
		end
		return a.Player.UserId < b.Player.UserId
	end)

	for i, rowState in rowPool do
		local entry = ranked[i]
		if entry then
			local display = playerDisplay[entry.Player]
			local tier = display and display.Tier or Config.Leaderboard.DefaultTier
			local status = display and display.Status or Config.Leaderboard.DefaultStatus

			rowState.Cells.Rank.Text = tostring(i)
			rowState.Cells.Tier.Text = tier
			rowState.Cells.Name.Text = entry.Player.Name
			rowState.Cells.Balloons.Text = tostring(entry.Balloons)
			rowState.Cells.Status.Text = status
			rowState.Row.Visible = true
		else
			rowState.Row.Visible = false
		end
	end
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
		Tier = Config.Leaderboard.DefaultTier,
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

-- Step3~5(가챠/부스/라운드) 시스템이 직급/상태를 반영할 때 사용한다.
function ExcelBoardService.SetPlayerTier(player: Player, tier: string)
	local display = playerDisplay[player]
	if display then
		display.Tier = tier
		scheduleRefresh()
	end
end

function ExcelBoardService.SetPlayerStatus(player: Player, status: string)
	local display = playerDisplay[player]
	if display then
		display.Status = status
		scheduleRefresh()
	end
end

return ExcelBoardService
