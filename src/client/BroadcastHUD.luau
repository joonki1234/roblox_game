--!strict
-- src/client/BroadcastHUD.luau
-- 방송 화면 HUD (시청자/플레이어 공통, 시청자 입장의 실제 방송 화면처럼 배치).
--  왼쪽 위    : [로비로] + 카메라 버튼 AUTO / 와이드 / 왼쪽 / 오른쪽 / 무대 / 3분할 / 내 시점 (CameraDirector)
--  왼쪽 아래  : 시그 카드 배너 (시그 이름·등급·별풍선 개수·퍼포머·기여도 배율, 등급 카드 아트 + 이퀄라이저)
--  가운데 위  : LIVE 배지 · N회차 · 라운드 타이머 · 채널 배지 / 공연·대기 상태 배너
--  가운데 아래: 무대 주인공 태그 + [충전/교환 하기] [선물하기] [역할 변경] [참가 대기]
--  오른쪽     : 재화·시청자 수·큰손 후원 TOP("[N단] 닉네임님 N개") / 채팅(BroadcastChat) / 개인 순위표(순위|직급|닉네임|별풍선|기여도)
--  모든 값은 서버가 올린 ReplicatedStorage·Player Attribute와 leaderstats에서 읽는다 (HUD는 표시만).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local TierTable = require(Shared:WaitForChild("TierTable"))
local UIKit = require(script.Parent:WaitForChild("UIKit"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))
local CameraDirector = require(script.Parent:WaitForChild("CameraDirector"))
local BroadcastChat = require(script.Parent:WaitForChild("BroadcastChat"))

local BroadcastHUD = {}

local UI = Config.UI
local B = Config.Broadcast
local BA = B.Attributes
local Gacha = Config.Gacha
local player = Players.LocalPlayer
local RANK_ROWS = 10

local started = false
local gui: ScreenGui
local root: Frame
local camButtons: { [string]: TextButton } = {}
local episodeLabel: TextLabel
local timerLabel: TextLabel
local channelBadge: TextLabel
local stateLabel: TextLabel
local hostLabel: TextLabel
local queueButton: TextButton
local coinsLabel: TextLabel
local ticketsLabel: TextLabel
local viewersLabel: TextLabel
local donorRows: { TextLabel } = {}
local rankRows: { { Frame: Frame, Cells: { TextLabel } } } = {}
local sigCard: Frame
local sigArt: GuiObject? = nil
local sigGrade: TextLabel
local sigName: TextLabel
local sigBalloons: TextLabel
local sigPerformer: TextLabel
local sigMultiplier: TextLabel
local eqBars: { Frame } = {}
local sigColor = UI.Gold
local sigShown = false

local CAMERA_MODES = {
	{ Mode = "Auto", Text = "AUTO" },
	{ Mode = "Wide", Text = "와이드" },
	{ Mode = "Left", Text = "왼쪽" },
	{ Mode = "Right", Text = "오른쪽" },
	{ Mode = "Stage", Text = "무대" },
	{ Mode = "Split", Text = "3분할" },
	{ Mode = "Free", Text = "내 시점" },
}

local function decode(attr: string): any
	local raw = ReplicatedStorage:GetAttribute(attr)
	if typeof(raw) ~= "string" or raw == "" then
		return nil
	end
	local ok, value = pcall(function()
		return HttpService:JSONDecode(raw)
	end)
	return if ok then value else nil
end

local function panel(parent: Instance, name: string, pos: UDim2, size: UDim2, strokeColor: Color3?): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.Position = pos
	f.Size = size
	f.BackgroundColor3 = UI.PanelDark
	f.BackgroundTransparency = 0.25
	f.Parent = parent
	UIKit.Corner(f, 0, 10)
	UIKit.Stroke(f, strokeColor or UI.Line, 1.5, 0.3)
	return f
end

-- ============================================================
-- 왼쪽: 로비로 + 카메라
-- ============================================================

local function refreshCamButtons(mode: string)
	for m, b in camButtons do
		UIKit.SetColor(b, if m == mode then Color3.fromRGB(255, 110, 170) else Color3.fromRGB(40, 30, 60))
	end
end

local function buildLeft()
	local lobby = UIKit.Button(root, { Text = "로비로", Pos = UDim2.fromScale(0.01, 0.015), Size = UDim2.fromScale(0.11, 0.06), Color = Color3.fromRGB(90, 70, 140), Icon = "Mic" })
	lobby.Activated:Connect(function()
		ClientState.Do("GoLobby")
	end)
	local camPanel = panel(root, "CameraPanel", UDim2.fromScale(0.01, 0.09), UDim2.fromScale(0.11, 0.43))
	UIKit.Label(camPanel, { Text = "🎥 카메라", Pos = UDim2.fromScale(0.08, 0.01), Size = UDim2.fromScale(0.84, 0.09), Font = UI.FontBlack, Color = UI.Gold })
	for i, c in CAMERA_MODES do
		local b = UIKit.Button(camPanel, {
			Name = "Cam" .. c.Mode,
			Text = c.Text,
			Pos = UDim2.fromScale(0.08, 0.115 + (i - 1) * 0.125),
			Size = UDim2.fromScale(0.84, 0.11),
			Color = Color3.fromRGB(40, 30, 60),
		})
		camButtons[c.Mode] = b
		local mode = c.Mode
		b.Activated:Connect(function()
			CameraDirector.SetMode(mode :: any)
		end)
	end
	CameraDirector.ModeChanged:Connect(refreshCamButtons)
	refreshCamButtons(CameraDirector.GetMode())
end

-- ============================================================
-- 가운데 위: LIVE · 회차 · 타이머 · 채널 / 상태
-- ============================================================

local function buildTop()
	local bar = panel(root, "LiveBar", UDim2.fromScale(0.31, 0.012), UDim2.fromScale(0.38, 0.06), Color3.fromRGB(255, 80, 110))
	bar.BackgroundTransparency = 0.15
	local live = Instance.new("Frame")
	live.Position = UDim2.fromScale(0.015, 0.16)
	live.Size = UDim2.fromScale(0.16, 0.68)
	live.BackgroundColor3 = Color3.fromRGB(235, 30, 60)
	live.Parent = bar
	UIKit.Corner(live, 0.3)
	UIKit.Label(live, { Text = "● LIVE", Pos = UDim2.fromScale(0.06, 0.12), Size = UDim2.fromScale(0.88, 0.76), Font = UI.FontBlack })
	TweenService:Create(live, TweenInfo.new(0.8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { BackgroundColor3 = Color3.fromRGB(150, 10, 40) }):Play()
	episodeLabel = UIKit.Label(bar, { Text = "1회차", Pos = UDim2.fromScale(0.19, 0.14), Size = UDim2.fromScale(0.2, 0.72), Font = UI.FontBlack, Color = UI.Gold })
	timerLabel = UIKit.Label(bar, { Text = "05:00", Pos = UDim2.fromScale(0.4, 0.14), Size = UDim2.fromScale(0.2, 0.72), Font = UI.FontBlack })
	local chFrame = Instance.new("Frame")
	chFrame.Position = UDim2.fromScale(0.62, 0.16)
	chFrame.Size = UDim2.fromScale(0.36, 0.68)
	chFrame.BackgroundColor3 = Color3.fromRGB(30, 22, 44)
	chFrame.Parent = bar
	UIKit.Corner(chFrame, 0.3)
	channelBadge = UIKit.Label(chFrame, { Text = "채널 · 혼성", Pos = UDim2.fromScale(0.05, 0.12), Size = UDim2.fromScale(0.9, 0.76), Font = UI.FontBlack })

	local state = panel(root, "StateBanner", UDim2.fromScale(0.27, 0.08), UDim2.fromScale(0.46, 0.042), Color3.fromRGB(150, 110, 255))
	state.BackgroundTransparency = 0.35
	stateLabel = UIKit.Label(state, { Text = "", Pos = UDim2.fromScale(0.03, 0.1), Size = UDim2.fromScale(0.94, 0.8), Font = UI.Font, Color = Color3.fromRGB(230, 220, 255) })
end

local function refreshTop()
	local ep = ReplicatedStorage:GetAttribute(BA.Episode)
	episodeLabel.Text = ("%d회차"):format(if typeof(ep) == "number" then ep else 1)
	local state = ReplicatedStorage:GetAttribute(BA.State)
	stateLabel.Text = if typeof(state) == "string" then state else ""
	local spec = ClientState.ChannelSpec(ClientState.GetChannel())
	channelBadge.Text = "채널 · " .. spec.Label
	channelBadge.TextColor3 = spec.Color
	local host = ReplicatedStorage:GetAttribute(BA.Host)
	hostLabel.Text = if typeof(host) == "string" and host ~= "" then ("🎤 무대 주인공  %s"):format(host) else "🎤 무대 주인공을 기다리는 중"
end

-- ============================================================
-- 왼쪽 아래: 시그 카드
-- ============================================================

local function buildSigCard()
	sigCard = Instance.new("Frame")
	sigCard.Name = "SigCard"
	sigCard.Position = UDim2.fromScale(-0.3, 0.68)
	sigCard.Size = UDim2.fromScale(0.26, 0.25)
	sigCard.BackgroundColor3 = Color3.fromRGB(10, 6, 18)
	sigCard.ClipsDescendants = true
	sigCard.Visible = false
	sigCard.Parent = root
	UIKit.Corner(sigCard, 0, 12)
	UIKit.Stroke(sigCard, UI.Gold, 2.5)

	local shade = Instance.new("Frame")
	shade.Size = UDim2.fromScale(1, 1)
	shade.BackgroundColor3 = Color3.new(0, 0, 0)
	shade.BorderSizePixel = 0
	shade.ZIndex = 2
	shade.Parent = sigCard
	UIKit.Gradient(shade, { Color3.new(0, 0, 0), Color3.new(0, 0, 0) }, 0, NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.15),
		NumberSequenceKeypoint.new(0.6, 0.55),
		NumberSequenceKeypoint.new(1, 0.85),
	}))

	sigGrade = UIKit.Label(sigCard, { Text = "", Pos = UDim2.fromScale(0.05, 0.05), Size = UDim2.fromScale(0.6, 0.13), Align = Enum.TextXAlignment.Left, Font = UI.FontBlack, Z = 3 })
	sigName = UIKit.Label(sigCard, { Text = "", Pos = UDim2.fromScale(0.05, 0.19), Size = UDim2.fromScale(0.9, 0.26), Align = Enum.TextXAlignment.Left, Font = UI.FontBlack, Z = 3 })
	local nameStroke = Instance.new("UIStroke")
	nameStroke.Thickness = 2.5
	nameStroke.Parent = sigName
	sigBalloons = UIKit.Label(sigCard, { Text = "", Pos = UDim2.fromScale(0.05, 0.47), Size = UDim2.fromScale(0.9, 0.15), Align = Enum.TextXAlignment.Left, Font = UI.FontBlack, Color = UI.Gold, Z = 3 })
	sigPerformer = UIKit.Label(sigCard, { Text = "", Pos = UDim2.fromScale(0.05, 0.63), Size = UDim2.fromScale(0.9, 0.12), Align = Enum.TextXAlignment.Left, Z = 3 })
	sigMultiplier = UIKit.Label(sigCard, { Text = "", Pos = UDim2.fromScale(0.05, 0.76), Size = UDim2.fromScale(0.9, 0.1), Align = Enum.TextXAlignment.Left, Color = Color3.fromRGB(150, 255, 200), Font = UI.FontBody, Z = 3 })

	-- 미니 이퀄라이저 (시그 테마색)
	for i = 1, 14 do
		local bar = Instance.new("Frame")
		bar.AnchorPoint = Vector2.new(0, 1)
		bar.Position = UDim2.fromScale(0.05 + (i - 1) * 0.065, 0.98)
		bar.Size = UDim2.fromScale(0.05, 0.05)
		bar.BorderSizePixel = 0
		bar.ZIndex = 3
		bar.Parent = sigCard
		UIKit.Corner(bar, 0.3)
		table.insert(eqBars, bar)
	end
end

local function hideSigCard()
	if not sigShown then
		return
	end
	sigShown = false
	local t = TweenService:Create(sigCard, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Position = UDim2.fromScale(-0.3, 0.68) })
	t:Play()
	t.Completed:Once(function()
		if not sigShown then
			sigCard.Visible = false
		end
	end)
end

local function refreshSigCard()
	local card = decode(BA.Sig)
	if typeof(card) ~= "table" or card.SigName == nil then
		hideSigCard()
		return
	end
	local rarity = tostring(card.Rarity or "Common")
	local gradeColor = Gacha.GradeColors[rarity] or UI.Gold
	sigColor = gradeColor
	local cardImage = Config.Assets.Images.SigCard[rarity] or ""
	local old = sigArt
	if old then
		old:Destroy()
	end
	local art = UIKit.Image(sigCard, { Name = "Art", Image = cardImage, Transparency = 0.05, Fallback = { gradeColor, Color3.fromRGB(10, 6, 20) } })
	art.ZIndex = 1
	sigArt = art
	local strokeObj = sigCard:FindFirstChildOfClass("UIStroke")
	if strokeObj then
		strokeObj.Color = gradeColor
	end
	sigGrade.Text = ("★ %s 시그"):format(Gacha.GradeLabels[rarity] or rarity)
	sigGrade.TextColor3 = gradeColor
	sigName.Text = tostring(card.SigName)
	local nameStroke = sigName:FindFirstChildOfClass("UIStroke")
	if nameStroke then
		nameStroke.Color = gradeColor:Lerp(Color3.new(0, 0, 0), 0.4)
	end
	sigBalloons.Text = ("🎈 별풍선 %s개"):format(UIKit.Comma(tonumber(card.Balloons) or 0))
	sigPerformer.Text = ("💃 %s"):format(tostring(card.Performer or ""))
	sigMultiplier.Text = ("기여도 x%.2g · +%s"):format(tonumber(card.Multiplier) or 1, UIKit.Comma(tonumber(card.Contribution) or 0))
	sigCard.Visible = true
	if not sigShown then
		sigShown = true
		sigCard.Position = UDim2.fromScale(-0.3, 0.68)
		TweenService:Create(sigCard, TweenInfo.new(0.5, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Position = UDim2.fromScale(0.01, 0.68) }):Play()
	end
	if rarity == "Mythic" or rarity == "Epic" then
		UIKit.Burst(sigCard, "Sparkle", if rarity == "Mythic" then 14 else 8, Vector2.new(0.5, 0.4), { gradeColor, Color3.new(1, 1, 1) })
	end
end

-- ============================================================
-- 가운데 아래: 주인공 태그 + 방송 버튼
-- ============================================================

local function refreshQueue()
	local role = ClientState.GetRole()
	local pos = player:GetAttribute(Config.Role.QueueAttribute)
	local n = if typeof(pos) == "number" then pos else 0
	queueButton.Visible = role ~= "Player"
	if n > 0 then
		UIKit.SetText(queueButton, ("대기 %d번째 · 취소"):format(n))
		UIKit.SetColor(queueButton, Color3.fromRGB(230, 150, 40))
	else
		UIKit.SetText(queueButton, "참가 대기")
		UIKit.SetColor(queueButton, Color3.fromRGB(60, 160, 110))
	end
end

local function buildBottom()
	local tag = panel(root, "HostTag", UDim2.fromScale(0.3, 0.82), UDim2.fromScale(0.4, 0.05), Color3.fromRGB(255, 150, 210))
	hostLabel = UIKit.Label(tag, { Text = "", Pos = UDim2.fromScale(0.03, 0.12), Size = UDim2.fromScale(0.94, 0.76), Font = UI.FontBlack })
	local defs = {
		{ Text = "충전/교환 하기", Color = Color3.fromRGB(70, 140, 230), Icon = "Coin", Action = function()
			ClientState.Do("OpenShop", "Exchange")
		end },
		{ Text = "선물하기", Color = Color3.fromRGB(255, 100, 160), Icon = "Gift", Action = function()
			ClientState.Do("OpenShop", "Gift")
		end },
		{ Text = "역할 변경", Color = Color3.fromRGB(150, 90, 230), Icon = "Mic", Action = function()
			ClientState.Do("OpenRoleSelect")
		end },
	}
	for i, d in defs do
		local b = UIKit.Button(root, { Text = d.Text, Pos = UDim2.fromScale(0.27 + (i - 1) * 0.118, 0.885), Size = UDim2.fromScale(0.11, 0.065), Color = d.Color, Icon = d.Icon })
		b.Activated:Connect(d.Action)
	end
	queueButton = UIKit.Button(root, { Text = "참가 대기", Pos = UDim2.fromScale(0.27 + 3 * 0.118, 0.885), Size = UDim2.fromScale(0.11, 0.065), Color = Color3.fromRGB(60, 160, 110) })
	queueButton.Activated:Connect(function()
		local pos = player:GetAttribute(Config.Role.QueueAttribute)
		local queued = typeof(pos) == "number" and pos > 0
		local result = ClientState.Seat(if queued then "QueueLeave" else "QueueJoin", nil)
		if typeof(result) == "table" and result.Message then
			UIKit.Toast(tostring(result.Message), if result.Ok then Color3.fromRGB(150, 255, 190) else UI.Pink)
		end
		refreshQueue()
	end)
end

-- ============================================================
-- 오른쪽: 재화 · 큰손 · 채팅 · 순위표
-- ============================================================

local function buildRight()
	local x, w = 0.745, 0.245
	-- 아이콘 + 재화
	local gacha = UIKit.Button(root, { Text = "", Pos = UDim2.fromScale(x, 0.012), Size = UDim2.fromScale(0.035, 0.055), Color = Color3.fromRGB(150, 70, 230), Icon = "Ticket" })
	gacha.Activated:Connect(function()
		ClientState.Do("OpenGacha")
	end)
	local profile = UIKit.Button(root, { Text = "", Pos = UDim2.fromScale(x + 0.04, 0.012), Size = UDim2.fromScale(0.035, 0.055), Color = Color3.fromRGB(90, 80, 150), Icon = "Trophy" })
	profile.Activated:Connect(function()
		ClientState.Do("OpenProfile")
	end)
	local wallet = panel(root, "Wallet", UDim2.fromScale(x + 0.08, 0.012), UDim2.fromScale(w - 0.08, 0.055))
	coinsLabel = UIKit.Label(wallet, { Text = "💰 0", Pos = UDim2.fromScale(0.04, 0.15), Size = UDim2.fromScale(0.55, 0.7), Align = Enum.TextXAlignment.Left, Color = UI.Gold, Font = UI.FontBlack })
	ticketsLabel = UIKit.Label(wallet, { Text = "🎟 0", Pos = UDim2.fromScale(0.6, 0.15), Size = UDim2.fromScale(0.36, 0.7), Align = Enum.TextXAlignment.Right, Font = UI.FontBlack })

	-- 큰손 후원 TOP + 시청자 수
	local donors = panel(root, "Donors", UDim2.fromScale(x, 0.075), UDim2.fromScale(w, 0.185), Color3.fromRGB(255, 200, 90))
	UIKit.Label(donors, { Text = "💎 이번 회차 큰손", Pos = UDim2.fromScale(0.04, 0.03), Size = UDim2.fromScale(0.55, 0.16), Align = Enum.TextXAlignment.Left, Font = UI.FontBlack, Color = UI.Gold })
	viewersLabel = UIKit.Label(donors, { Text = "👁 0명", Pos = UDim2.fromScale(0.55, 0.03), Size = UDim2.fromScale(0.41, 0.16), Align = Enum.TextXAlignment.Right, Color = Color3.fromRGB(255, 120, 140), Font = UI.FontBlack })
	for i = 1, B.TopDonorCount do
		local row = UIKit.Label(donors, { Text = "", Pos = UDim2.fromScale(0.04, 0.2 + (i - 1) * 0.158), Size = UDim2.fromScale(0.92, 0.145), Align = Enum.TextXAlignment.Left, Rich = true, Font = UI.Font })
		table.insert(donorRows, row)
	end

	-- 채팅
	local chat = panel(root, "Chat", UDim2.fromScale(x, 0.27), UDim2.fromScale(w, 0.36))
	BroadcastChat.Mount(chat)

	-- 개인 순위표
	local rank = panel(root, "Rank", UDim2.fromScale(x, 0.64), UDim2.fromScale(w, 0.35), Color3.fromRGB(180, 130, 255))
	local cols = { { "순위", 0.02, 0.12 }, { "직급", 0.14, 0.17 }, { "닉네임", 0.31, 0.3 }, { "별풍선", 0.61, 0.2 }, { "기여도", 0.81, 0.17 } }
	local header = Instance.new("Frame")
	header.Position = UDim2.fromScale(0.02, 0.02)
	header.Size = UDim2.fromScale(0.96, 0.08)
	header.BackgroundColor3 = Color3.fromRGB(70, 45, 110)
	header.Parent = rank
	UIKit.Corner(header, 0.3)
	for _, c in cols do
		UIKit.Label(header, { Text = c[1] :: string, Pos = UDim2.fromScale(c[2] :: number, 0.1), Size = UDim2.fromScale(c[3] :: number, 0.8), Font = UI.FontBlack, Color = UI.Gold })
	end
	for i = 1, RANK_ROWS do
		local row = Instance.new("Frame")
		row.Position = UDim2.fromScale(0.02, 0.11 + (i - 1) * 0.088)
		row.Size = UDim2.fromScale(0.96, 0.082)
		row.BackgroundColor3 = UI.Card
		row.BackgroundTransparency = 0.4
		row.Visible = false
		row.Parent = rank
		UIKit.Corner(row, 0.25)
		local cells = {}
		for _, c in cols do
			table.insert(cells, UIKit.Label(row, { Text = "", Pos = UDim2.fromScale(c[2] :: number, 0.08), Size = UDim2.fromScale(c[3] :: number, 0.84), Font = UI.Font }))
		end
		cells[3].TextXAlignment = Enum.TextXAlignment.Left
		table.insert(rankRows, { Frame = row, Cells = cells })
	end
end

local function statValue(p: Player, name: string): number
	local stats = p:FindFirstChild("leaderstats")
	local v = stats and stats:FindFirstChild(name)
	return if v and v:IsA("NumberValue") then v.Value elseif v and v:IsA("IntValue") then v.Value else 0
end

local function refreshWallet()
	coinsLabel.Text = "💰 " .. UIKit.Comma(statValue(player, Config.Economy.CoinStatName))
	local t = player:GetAttribute(Gacha.TicketAttribute)
	ticketsLabel.Text = ("🎟 %d"):format(if typeof(t) == "number" then t else 0)
	local viewers = ReplicatedStorage:GetAttribute(BA.Viewers)
	viewersLabel.Text = ("👁 %s명"):format(UIKit.Comma(if typeof(viewers) == "number" then viewers else 0))
end

local function refreshDonors()
	local top = decode(BA.TopDonors)
	local medals = { "🥇", "🥈", "🥉", "4", "5", "6", "7", "8" }
	for i, row in donorRows do
		local entry = if typeof(top) == "table" then top[i] else nil
		if typeof(entry) == "table" then
			row.Text = ('%s <font color="#ffc850">[%s]</font> %s님 <b><font color="#ffe08a">%s개</font></b>'):format(
				medals[i] or tostring(i),
				UIKit.Escape(tostring(entry.Club or "")),
				UIKit.Escape(tostring(entry.Name or "")),
				UIKit.Comma(tonumber(entry.Amount) or 0)
			)
		else
			row.Text = if i == 1 then '<font color="#a090c0">아직 후원이 없어요. 채팅으로 분위기를 띄워 보세요!</font>' else ""
		end
	end
end

local function refreshRank()
	local throneValue = nil
	local board = ReplicatedStorage:FindFirstChild(Config.Seats.BoardFolderName)
	local throne = board and board:FindFirstChild("00")
	if throne and throne:IsA("ObjectValue") then
		throneValue = throne.Value
	end
	local list = {}
	for _, p in Players:GetPlayers() do
		table.insert(list, { Player = p, Balloons = statValue(p, Config.Leaderboard.StatName) })
	end
	table.sort(list, function(a, b)
		if a.Balloons ~= b.Balloons then
			return a.Balloons > b.Balloons
		end
		return a.Player.UserId < b.Player.UserId
	end)
	local mine = ClientState.GetChannel()
	for i, row in rankRows do
		local entry = list[i]
		if not entry then
			row.Frame.Visible = false
			continue
		end
		local p: Player = entry.Player
		row.Frame.Visible = true
		local isMe = p == player
		local isCeo = throneValue == p
		local tier = p:GetAttribute("Tier")
		local tierText = if isCeo then "대표" elseif typeof(tier) == "string" then tier else TierTable.DefaultTier
		local contrib = p:GetAttribute(Config.Contribution.Attribute)
		local otherChannel = ClientState.GetChannel(p) ~= mine
		local dim = otherChannel and ClientState.CastFilter == "Mine"
		row.Frame.BackgroundColor3 = if isMe then Color3.fromRGB(120, 60, 150) elseif isCeo then Color3.fromRGB(110, 85, 30) else UI.Card
		row.Frame.BackgroundTransparency = if dim then 0.8 else 0.4
		local spec = ClientState.ChannelSpec(ClientState.GetChannel(p))
		local cells = row.Cells
		cells[1].Text = tostring(i)
		cells[1].TextColor3 = if i <= 3 then UI.Gold else UI.Text
		cells[2].Text = tierText
		cells[2].TextColor3 = if isCeo then UI.Gold else Color3.fromRGB(255, 170, 220)
		cells[3].Text = p.DisplayName
		cells[3].TextColor3 = spec.Color:Lerp(Color3.new(1, 1, 1), 0.4)
		cells[4].Text = UIKit.Comma(entry.Balloons)
		cells[5].Text = UIKit.Comma(if typeof(contrib) == "number" then contrib else 0)
		for _, c in cells do
			c.TextTransparency = if dim then 0.6 else 0
		end
	end
end

-- ============================================================
-- Public API
-- ============================================================

function BroadcastHUD.SetVisible(visible: boolean)
	root.Visible = visible
	if visible then
		refreshTop()
		refreshWallet()
		refreshDonors()
		refreshRank()
		refreshSigCard()
		refreshQueue()
	end
end

function BroadcastHUD.Init()
	if started then
		return
	end
	started = true
	gui = UIKit.Screen("BroadcastHUD", 10, false)
	root = Instance.new("Frame")
	root.Name = "Root"
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.Visible = false
	root.Parent = gui

	buildLeft()
	buildTop()
	buildSigCard()
	buildBottom()
	buildRight()

	ClientState.Changed:Connect(function(screen: string)
		BroadcastHUD.SetVisible(screen == "Broadcast")
	end)
	ClientState.Register("RefreshCastFilter", refreshRank)

	for _, attr in { BA.Episode, BA.State, BA.Host } do
		ReplicatedStorage:GetAttributeChangedSignal(attr):Connect(refreshTop)
	end
	ReplicatedStorage:GetAttributeChangedSignal(BA.Viewers):Connect(refreshWallet)
	ReplicatedStorage:GetAttributeChangedSignal(BA.TopDonors):Connect(refreshDonors)
	ReplicatedStorage:GetAttributeChangedSignal(BA.Sig):Connect(refreshSigCard)
	player:GetAttributeChangedSignal(Config.Channels.Attribute):Connect(function()
		refreshTop()
		refreshRank()
	end)
	player:GetAttributeChangedSignal(Gacha.TicketAttribute):Connect(refreshWallet)
	player:GetAttributeChangedSignal(Config.Role.QueueAttribute):Connect(refreshQueue)
	player:GetAttributeChangedSignal(Config.Role.Attribute):Connect(refreshQueue)

	-- 타이머 · 순위표 · 재화는 가볍게 주기 갱신, 이퀄라이저는 매 프레임
	task.spawn(function()
		while true do
			if root.Visible then
				local endsAt = ReplicatedStorage:GetAttribute(BA.EndsAt)
				if typeof(endsAt) == "number" then
					local left = endsAt - Workspace:GetServerTimeNow()
					timerLabel.Text = UIKit.Clock(left)
					timerLabel.TextColor3 = if left <= 30 then UI.Pink else UI.Text
				end
				refreshRank()
				refreshWallet()
			end
			task.wait(0.5)
		end
	end)
	RunService.RenderStepped:Connect(function()
		if not (root.Visible and sigShown) then
			return
		end
		local t = os.clock()
		for i, bar in eqBars do
			local level = 0.15 + 0.85 * math.abs(math.noise(i * 0.37, t * 2.2))
			level = math.clamp(level * 1.6, 0.08, 1)
			bar.Size = UDim2.fromScale(0.05, 0.3 * level)
			bar.BackgroundColor3 = sigColor:Lerp(Color3.new(1, 1, 1), level * 0.4)
		end
	end)
end

return BroadcastHUD
