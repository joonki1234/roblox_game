--!strict
-- 무대 좌우에 사용자 리더보드 모델 2종을 세우고 우리 게임 데이터로 실시간 갱신한다.
--  1번(ActiveBoards): 별풍선 후원 순위 (EconomyService 별풍선) / 2번(TimePlayedLeaderboard): 방송 참여(접속 시간) 순위
-- 모델 안의 원래 스크립트(DataStore·InsertService 로더)는 Workspace에 들어가기 전에 전부 지운다.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local EconomyService = require(script.Parent.EconomyService)

local LeaderboardService = {}

local LB = Config.Leaderboards
local Images = Config.Assets.Images :: any
local joinedAt: { [Player]: number } = {}

type Row = { Name: TextLabel, Score: TextLabel, Photo: ImageLabel?, Badge: ImageLabel? }
type Board = { Kind: string, Rows: { Row }, Npc: Model?, LastTop: number? }
local boards: { Board } = {}

local function stripScripts(root: Instance)
	for _, d in root:GetDescendants() do
		if d:IsA("LuaSourceContainer") then
			d:Destroy()
		end
	end
end

-- 화면 파트의 앞면이 FaceToward를 보게 하고 바닥에 내려놓는다
local function place(model: Model, screen: BasePart, position: Vector3)
	-- 1) 화면 파트를 목표 위치로 옮긴다
	model:PivotTo(model:GetPivot() + (position - screen.Position))
	-- 2) 화면 앞면(LookVector)의 수평 방향이 관객석을 보도록 화면 중심 기준으로 Y축 회전 (두 번 보정)
	for _ = 1, 2 do
		local look = screen.CFrame.LookVector
		local current = math.atan2(look.X, look.Z)
		local want = LB.FaceToward - screen.Position
		local target = math.atan2(want.X, want.Z)
		local delta = target - current
		local around = CFrame.new(screen.Position)
		model:PivotTo(around * CFrame.Angles(0, delta, 0) * around:Inverse() * model:GetPivot())
	end
	local cf, size = model:GetBoundingBox()
	local bottom = cf.Position.Y - size.Y / 2
	model:PivotTo(model:GetPivot() + Vector3.new(0, position.Y - bottom, 0))
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
		end
	end
end

local function label(parent: Instance, text: string, pos: UDim2, size: UDim2, color: Color3, align: Enum.TextXAlignment?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Position = pos
	l.Size = size
	l.Font = Enum.Font.GothamBlack
	l.TextScaled = true
	l.TextColor3 = color
	l.TextXAlignment = align or Enum.TextXAlignment.Center
	l.Text = text
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(20, 8, 36)
	stroke.Thickness = 2
	stroke.Parent = l
	l.Parent = parent
	return l
end

-- 1번 보드: 원래 UI는 런타임 로더가 만들던 것이라 없으므로 직접 그린다
local function buildOwnBoard(screen: BasePart, title: string): { Row }
	local gui = Instance.new("SurfaceGui")
	gui.Name = "ExcelLeaderboard"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 60
	gui.LightInfluence = 0
	gui.Brightness = 1.6
	gui.Parent = screen
	local bg = Instance.new("ImageLabel")
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = Color3.fromRGB(24, 10, 40)
	bg.Image = Images.KitFrame or ""
	bg.ScaleType = Enum.ScaleType.Stretch
	bg.Parent = gui
	label(bg, title, UDim2.fromScale(0.08, 0.04), UDim2.fromScale(0.84, 0.08), Color3.fromRGB(255, 215, 90))
	local rows: { Row } = {}
	for i = 1, 10 do
		local y = 0.15 + (i - 1) * 0.08
		local rowBg = Instance.new("ImageLabel")
		rowBg.BackgroundTransparency = 1
		rowBg.Position = UDim2.fromScale(0.07, y)
		rowBg.Size = UDim2.fromScale(0.86, 0.07)
		rowBg.Image = Images.GaugeTrack or ""
		rowBg.ScaleType = Enum.ScaleType.Stretch
		rowBg.Parent = bg
		local badge = Instance.new("ImageLabel")
		badge.BackgroundTransparency = 1
		badge.Position = UDim2.fromScale(0.01, 0.05)
		badge.Size = UDim2.fromScale(0.12, 0.9)
		badge.ScaleType = Enum.ScaleType.Fit
		badge.Image = (Config.UIKitMap.PlaceRanks[i] and Images[Config.UIKitMap.PlaceRanks[i]]) or ""
		badge.Parent = rowBg
		label(rowBg, tostring(i), UDim2.fromScale(0.01, 0.15), UDim2.fromScale(0.12, 0.7), Color3.new(1, 1, 1)).Visible = badge.Image == ""
		local photo = Instance.new("ImageLabel")
		photo.BackgroundColor3 = Color3.fromRGB(60, 30, 90)
		photo.Position = UDim2.fromScale(0.15, 0.08)
		photo.Size = UDim2.fromScale(0.84, 0.84)
		photo.SizeConstraint = Enum.SizeConstraint.RelativeYY
		photo.Parent = rowBg
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(1, 0)
		c.Parent = photo
		local name = label(rowBg, "-", UDim2.fromScale(0.27, 0.15), UDim2.fromScale(0.45, 0.7), Color3.new(1, 1, 1), Enum.TextXAlignment.Left)
		local score = label(rowBg, "", UDim2.fromScale(0.72, 0.15), UDim2.fromScale(0.25, 0.7), Color3.fromRGB(255, 215, 90), Enum.TextXAlignment.Right)
		table.insert(rows, { Name = name, Score = score, Photo = photo, Badge = badge })
	end
	return rows
end

-- 2번 보드: 모델에 들어 있는 SurfaceGui "Leaderboard"의 Name1~10 / Score1~10 / Photo1~10을 그대로 쓴다
local function bindExistingBoard(model: Instance, title: string): { Row }
	local rows: { Row } = {}
	for _, gui in model:GetDescendants() do
		if gui:IsA("SurfaceGui") then
			gui.Enabled = gui.Name == "Leaderboard"
		end
	end
	local board = model:FindFirstChild("Leaderboard", true)
	if not board then
		return rows
	end
	for _, d in board:GetDescendants() do
		if d:IsA("TextLabel") and d.Name == "DataLabel" then
			d.Text = title
			d.Font = Enum.Font.GothamBlack
		end
	end
	for i = 1, 10 do
		local name = board:FindFirstChild("Name" .. i, true)
		local score = board:FindFirstChild("Score" .. i, true)
		local photo = board:FindFirstChild("Photo" .. i, true)
		if name and name:IsA("TextLabel") and score and score:IsA("TextLabel") then
			name.Font = Enum.Font.GothamBold -- 한글 닉네임이 깨지지 않게
			score.Font = Enum.Font.GothamBold
			name.Text = "-"
			score.Text = ""
			table.insert(rows, { Name = name, Score = score, Photo = if photo and photo:IsA("ImageLabel") then photo else nil })
		end
	end
	return rows
end

local function ranked(kind: string): { { Player: Player, Value: number } }
	local list = {}
	local now = os.clock()
	for _, p in Players:GetPlayers() do
		local value = if kind == "Balloons" then EconomyService.GetBalloons(p) else (now - (joinedAt[p] or now)) / 60
		table.insert(list, { Player = p, Value = value })
	end
	table.sort(list, function(a, b)
		if a.Value ~= b.Value then
			return a.Value > b.Value
		end
		return a.Player.UserId < b.Player.UserId
	end)
	return list
end

local function refresh(board: Board)
	local list = ranked(board.Kind)
	for i, row in board.Rows do
		local entry = list[i]
		if entry then
			row.Name.Text = entry.Player.DisplayName
			row.Score.Text = if board.Kind == "Balloons" then ("%d개"):format(math.floor(entry.Value)) else ("%d분"):format(math.floor(entry.Value))
			if row.Photo then
				row.Photo.Image = ("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150"):format(entry.Player.UserId)
			end
		else
			row.Name.Text = "-"
			row.Score.Text = ""
			if row.Photo then
				row.Photo.Image = ""
			end
		end
	end
	-- 1번 보드 옆 NPC는 1위 아바타로
	local top = list[1]
	local npc = board.Npc
	if npc and top and board.LastTop ~= top.Player.UserId then
		board.LastTop = top.Player.UserId
		local humanoid = npc:FindFirstChildOfClass("Humanoid")
		if humanoid then
			task.spawn(function()
				pcall(function()
					humanoid:ApplyDescription(Players:GetHumanoidDescriptionFromUserId(top.Player.UserId))
				end)
			end)
		end
		-- 머리 위 태그(원래 "Alltime Most Active" 문구)를 우리 문구로
		local tag = npc:FindFirstChild("Tag", true)
		if tag then
			for _, d in tag:GetDescendants() do
				if d:IsA("TextLabel") then
					d.Font = Enum.Font.GothamBlack
					local holder = d.Parent and d.Parent.Name or ""
					if holder == "TagFrame" then
						d.Text = if board.Kind == "Balloons" then "별풍선 후원 1위" else "방송 참여 1위"
					elseif holder == "NameFrame" then
						d.Text = top.Player.DisplayName
					else
						d.Text = ("@%s"):format(top.Player.Name)
					end
				end
			end
		end
	end
end

-- 별풍선("Balloons") / 접속 시간 분("Playtime") 순위 (WallBoardService 오른쪽 벽 참여 순위)
function LeaderboardService.Ranked(kind: string): { { Player: Player, Value: number } }
	return ranked(kind)
end

function LeaderboardService.Init()
	-- 접속 시간은 스탠드 보드가 없어도 잰다 (벽 참여 순위)
	for _, p in Players:GetPlayers() do
		joinedAt[p] = joinedAt[p] or os.clock()
	end
	Players.PlayerAdded:Connect(function(p)
		joinedAt[p] = os.clock()
	end)
	Players.PlayerRemoving:Connect(function(p)
		joinedAt[p] = nil
	end)

	local folder = ServerStorage:FindFirstChild(Config.UserAssets.Folder)
	for _, def in (if LB.ShowStands then LB.Boards else {}) do
		-- 사용자가 Workspace에 직접 꺼내 둔 사본은 원래 스크립트가 돌고 있으므로 지우고 새로 세운다
		local placed = workspace:FindFirstChild(def.Model)
		if placed then
			placed:Destroy()
		end
		local source = folder and folder:FindFirstChild(def.Model)
		if source then
			local copy = source:Clone()
			stripScripts(copy)
			for _, d in copy:GetDescendants() do
				if d:IsA("Camera") or (d:IsA("BasePart") and d.Name == "Delete") then
					d:Destroy()
				end
			end
			local model: Model
			if copy:IsA("Model") then
				model = copy
			else
				model = Instance.new("Model")
				model.Name = def.Model
				for _, child in copy:GetChildren() do
					child.Parent = model
				end
				copy:Destroy()
			end
			local screen = model:FindFirstChild(def.Screen, true)
			if screen and screen:IsA("BasePart") then
				place(model, screen, def.Position)
				model.Parent = workspace
				local rows = if def.Kind == "Balloons" then buildOwnBoard(screen, def.Title) else bindExistingBoard(model, def.Title)
				-- 보드 옆 NPC(폴더 NPCLoader 안의 Humanoid 모델)를 1위 아바타로 쓴다
				local npc: Model? = nil
				for _, d in model:GetDescendants() do
					if d:IsA("Model") and d:FindFirstChildOfClass("Humanoid") then
						npc = d
						break
					end
				end
				table.insert(boards, { Kind = def.Kind, Rows = rows, Npc = npc })
			else
				warn(("[Leaderboard] %s 안에 화면 파트 %s가 없어 건너뜀"):format(def.Model, def.Screen))
				model:Destroy()
			end
		end
	end
	if #boards == 0 then
		-- 스탠드를 세우지 않았으면 Workspace에 남은 예전 스탠드 사본만 치운다
		for _, def in LB.Boards do
			local placed = workspace:FindFirstChild(def.Model)
			if placed then
				placed:Destroy()
			end
		end
		return
	end
	task.spawn(function()
		while true do
			for _, board in boards do
				refresh(board)
			end
			task.wait(LB.RefreshSeconds)
		end
	end)
end

return LeaderboardService
