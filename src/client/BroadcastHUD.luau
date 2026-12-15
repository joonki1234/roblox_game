--!strict
-- src/client/BroadcastHUD.luau
-- 방송 화면 HUD (시청자/플레이어 공통, 시청자 입장의 실제 방송 화면처럼 배치).
--  왼쪽 위    : [로비로] + 카메라 버튼 AUTO / 와이드 / 왼쪽 / 오른쪽 / 무대 / 3분할 / 내 시점 (CameraDirector)
--  왼쪽 아래  : 시그 카드 배너 (시그 이름·등급·별풍선 개수·퍼포머·기여도 배율, 등급 카드 아트 + 이퀄라이저)
--  가운데 위  : LIVE 배지 · N회차 · 라운드 타이머 · 채널 배지 / 공연·대기 상태 배너
--  가운데 아래: 무대 주인공 태그 + [충전/교환] [선물하기] [좌석 · 역할] (BJ(플레이어)에게는 [좌석 · 역할]만 보인다) (참가 대기 중이면 "대기 N번"으로 표시, 대기 신청·취소는 좌석 창에서)
--  오른쪽     : 재화·시청자 수·큰손 후원 TOP("[N단] 닉네임님 N개") / 채팅(BroadcastChat) / 개인 순위표(순위|직급|닉네임|별풍선|기여도)
--               순위표 직급 칸은 순위 슬롯별 고정 직급(TierTable.ByRank, 대표석 주인은 "대표")으로 표시한다
--  테마: 럭셔리 퍼플(UIKit 스타일 버튼·패널). Roblox 기본 순위표는 init.client에서 숨긴다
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
local roleButton: TextButton
local viewerOnlyButtons: { TextButton } = {} -- [충전/교환] [선물하기]: 시청자 전용 (BJ(플레이어)는 숨긴다)
local vipButton: TextButton? -- [VIP 상점] (로벅스: 대표석 즉시 착석·프리미엄 시그·한정 치장): BJ(플레이어) 전용
local coinsLabel: TextLabel
local ticketsLabel: TextLabel
local viewersLabel: TextLabel
local donorRows: { TextLabel } = {}
local rankRows: { { Frame: Frame, Cells: { TextLabel }, Face: ImageLabel?, Badge: ImageLabel? } } = {}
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
	-- 보라 석재 + 금빛 장식 테두리 패널 (UIKit.Panel). 방송 화면을 가리지 않게 살짝 투명하다.
	return UIKit.Panel(parent, { Name = name, Pos = pos, Size = size, Stroke = strokeColor, Dim = 0.18, Image = "", FrameScale = 0.22 })
end

-- ============================================================
-- 왼쪽: 로비로 + 카메라
-- ============================================================

local function refreshCamButtons(mode: string)
	for m, b in camButtons do
		UIKit.SetSelected(b, m == mode)
	end
end

local function buildLeft()
	local lobby = UIKit.Button(root, { Text = "로비로", Pos = UDim2.fromScale(0.01, 0.015), Size = UDim2.fromScale(0.11, 0.06), Style = "Ghost", Icon = "CrownWhite" })
	lobby.Activated:Connect(function()
		ClientState.Do("GoLobby")
	end)
	local camPanel = panel(root, "CameraPanel", UDim2.fromScale(0.01, 0.09), UDim2.fromScale(0.11, 0.43))
	UIKit.Label(camPanel, { Text = "CAMERA", Pos = UDim2.fromScale(0.08, 0.015), Size = UDim2.fromScale(0.84, 0.08), Font = UI.FontAccent, Color = UI.Gold })
	for i, c in CAMERA_MODES do
		local b = UIKit.Button(camPanel, {
			Name = "Cam" .. c.Mode,
			Text = c.Text,
			Pos = UDim2.fromScale(0.08, 0.115 + (i - 1) * 0.125),
			Size = UDim2.fromScale(0.84, 0.11),
			Style = "Ghost",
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
	local bar = panel(root, "LiveBar", UDim2.fromScale(0.31, 0.012), UDim2.fromScale(0.38, 0.06), UI.Gold)
	bar.BackgroundTransparency = 0.1
	local live = Instance.new("Frame")
	live.Position = UDim2.fromScale(0.015, 0.16)
	live.Size = UDim2.fromScale(0.16, 0.68)
	live.BackgroundColor3 = Color3.new(1, 1, 1)
	live.Parent = bar
	UIKit.Corner(live, 0.4)
	UIKit.Gradient(live, { UI.Danger, UI.Plum }, 0)
	UIKit.Label(live, { Text = "LIVE", Pos = UDim2.fromScale(0.06, 0.14), Size = UDim2.fromScale(0.88, 0.72), Font = UI.FontAccent })
	local liveScale = Instance.new("UIScale")
	liveScale.Parent = live
	TweenService:Create(liveScale, TweenInfo.new(0.8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Scale = 1.06 }):Play()
	episodeLabel = UIKit.Label(bar, { Text = "1회차", Pos = UDim2.fromScale(0.19, 0.14), Size = UDim2.fromScale(0.2, 0.72), Font = UI.FontBlack, Color = UI.Gold })
	timerLabel = UIKit.Label(bar, { Text = "05:00", Pos = UDim2.fromScale(0.4, 0.14), Size = UDim2.fromScale(0.2, 0.72), Font = UI.FontBlack })
	local chFrame = Instance.new("Frame")
	chFrame.Position = UDim2.fromScale(0.62, 0.16)
	chFrame.Size = UDim2.fromScale(0.36, 0.68)
	chFrame.BackgroundColor3 = UI.DeepPurple
	chFrame.Parent = bar
	UIKit.Corner(chFrame, 0.3)
	channelBadge = UIKit.Label(chFrame, { Text = "채널 · 혼성", Pos = UDim2.fromScale(0.05, 0.12), Size = UDim2.fromScale(0.9, 0.76), Font = UI.FontBlack })

	local state = panel(root, "StateBanner", UDim2.fromScale(0.27, 0.08), UDim2.fromScale(0.46, 0.042), UI.Lavender)
	state.BackgroundTransparency = 0.35
	stateLabel = UIKit.Label(state, { Text = "", Pos = UDim2.fromScale(0.03, 0.12), Size = UDim2.fromScale(0.94, 0.76), Font = UI.FontBody, Color = UI.Lavender })
end

local function refreshTop()
	local ep = ReplicatedStorage:GetAttribute(BA.Episode)
	episodeLabel.Text = ("%d회차"):format(if typeof(ep) == "number" then ep else 1)
	local state = ReplicatedStorage:GetAttribute(BA.State)
	stateLabel.Text = if typeof(state) == "string" then state else ""
	local spec = ClientState.ChannelSpec(ClientState.GetChannel())
	channelBadge.Text = spec.Label
	channelBadge.TextColor3 = spec.Color:Lerp(UI.Lavender, 0.5)
	local host = ReplicatedStorage:GetAttribute(BA.Host)
	hostLabel.Text = if typeof(host) == "string" and host ~= "" then ("%s"):format(host) else "대기 중"
end

-- ============================================================
-- 왼쪽 아래: 시그 카드
-- ============================================================

local function buildSigCard()
	sigCard = Instance.new("Frame")
	sigCard.Name = "SigCard"
	sigCard.Position = UDim2.fromScale(-0.3, 0.68)
	sigCard.Size = UDim2.fromScale(0.26, 0.25)
	sigCard.BackgroundColor3 = UI.PanelDark
	sigCard.ClipsDescendants = true
	sigCard.Visible = false
	sigCard.Parent = root
	UIKit.Corner(sigCard, 0, 12)
	UIKit.Stroke(sigCard, UI.Gold, 2.5)

	local shade = Instance.new("Frame")
	shade.Size = UDim2.fromScale(1, 1)
	shade.BackgroundColor3 = UI.PanelDark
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
	sigMultiplier = UIKit.Label(sigCard, { Text = "", Pos = UDim2.fromScale(0.05, 0.76), Size = UDim2.fromScale(0.9, 0.1), Align = Enum.TextXAlignment.Left, Color = UI.Lavender, Font = UI.FontBody, Z = 3 })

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
	local art = UIKit.Image(sigCard, { Name = "Art", Image = cardImage, Transparency = 0.05, Fallback = { gradeColor, UI.PanelDark } })
	art.ZIndex = 1
	sigArt = art
	local strokeObj = sigCard:FindFirstChildOfClass("UIStroke")
	if strokeObj then
		strokeObj.Color = gradeColor
	end
	sigGrade.Text = ("%s 시그"):format(Gacha.GradeLabels[rarity] or rarity)
	sigGrade.TextColor3 = gradeColor
	sigName.Text = tostring(card.SigName)
	local nameStroke = sigName:FindFirstChildOfClass("UIStroke")
	if nameStroke then
		nameStroke.Color = gradeColor:Lerp(Color3.new(0, 0, 0), 0.4)
	end
	sigBalloons.Text = ("별풍선 %s개"):format(UIKit.Comma(tonumber(card.Balloons) or 0))
	sigPerformer.Text = ("%s"):format(tostring(card.Performer or ""))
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

-- 버튼 3칸 배치: 시청자 = [충전/교환][선물하기][출연 신청], BJ(플레이어) = [좌석 · 역할] 하나만 가운데
local BOTTOM_Y, BOTTOM_W, BOTTOM_GAP = 0.885, 0.118, 0.126
local function layoutBottom()
	local isPlayer = ClientState.GetRole() == "Player"
	for _, b in viewerOnlyButtons do
		b.Visible = not isPlayer
	end
	if roleButton then
		roleButton.Position = if isPlayer
			then UDim2.fromScale(0.5 - BOTTOM_W - 0.005, BOTTOM_Y)
			else UDim2.fromScale(0.315 + 2 * BOTTOM_GAP, BOTTOM_Y)
	end
	local vip = vipButton
	if vip then
		vip.Visible = isPlayer
		vip.Position = UDim2.fromScale(0.5 + 0.005, BOTTOM_Y)
	end
end

local function refreshQueue()
	layoutBottom()
	local pos = player:GetAttribute(Config.Role.QueueAttribute)
	local n = if typeof(pos) == "number" then pos else 0
	if n > 0 then
		UIKit.SetText(roleButton, ("대기 %d번"):format(n))
		UIKit.SetStyle(roleButton, "Gold")
	else
		UIKit.SetText(roleButton, if ClientState.GetRole() == "Player" then "좌석 · 역할" else "출연 신청")
		UIKit.SetStyle(roleButton, "Primary")
	end
end

local function buildBottom()
	local tag = panel(root, "HostTag", UDim2.fromScale(0.33, 0.82), UDim2.fromScale(0.34, 0.05), UI.Gold)
	hostLabel = UIKit.Label(tag, { Text = "", Pos = UDim2.fromScale(0.03, 0.12), Size = UDim2.fromScale(0.94, 0.76), Font = UI.FontBlack })
	local defs = {
		{ Text = "충전/교환", Style = "Primary", Skin = "Premium", Icon = "Coin", Action = function()
			ClientState.Do("OpenShop", "Exchange")
		end },
		{ Text = "선물하기", Style = "Gold", Skin = "Aggro", Icon = "Gift", Action = function()
			ClientState.Do("OpenShop", "Gift")
		end },
		{ Text = "좌석 · 역할", Style = "Ghost", Icon = "Mic", Action = function()
			ClientState.Do("OpenRoleSelect")
		end },
	}
	for i, d in defs do
		local b = UIKit.Button(root, { Text = d.Text, Pos = UDim2.fromScale(0.315 + (i - 1) * BOTTOM_GAP, BOTTOM_Y), Size = UDim2.fromScale(BOTTOM_W, 0.065), Style = d.Style, Skin = (d :: any).Skin, Icon = d.Icon })
		b.Activated:Connect(d.Action)
		if i == 3 then
			roleButton = b
		else
			table.insert(viewerOnlyButtons, b)
		end
	end
	local vip = UIKit.Button(root, { Text = "VIP 상점", Pos = UDim2.fromScale(0.5, BOTTOM_Y), Size = UDim2.fromScale(BOTTOM_W, 0.065), Style = "Gold", Skin = "Premium", Icon = "Crown" })
	vip.Activated:Connect(function()
		ClientState.Do("OpenShop", "Robux")
	end)
	vipButton = vip
	layoutBottom()
end

-- ============================================================
-- 오른쪽: 재화 · 큰손 · 채팅 · 순위표
-- ============================================================

local function buildRight()
	local x, w = 0.745, 0.245
	-- 아이콘 + 재화
	local gacha = UIKit.Button(root, { Text = "", Pos = UDim2.fromScale(x, 0.012), Size = UDim2.fromScale(0.035, 0.055), Style = "Ghost", Icon = "Ticket" })
	gacha.Activated:Connect(function()
		ClientState.Do("OpenGacha")
	end)
	local profile = UIKit.Button(root, { Text = "", Pos = UDim2.fromScale(x + 0.04, 0.012), Size = UDim2.fromScale(0.035, 0.055), Style = "Ghost", Icon = "Trophy" })
	profile.Activated:Connect(function()
		ClientState.Do("OpenProfile")
	end)
	coinsLabel = UIKit.Chip(root, { Pos = UDim2.fromScale(x + 0.08, 0.012), Size = UDim2.fromScale(0.095, 0.055), Icon = "Coin" })
	ticketsLabel = UIKit.Chip(root, { Pos = UDim2.fromScale(x + 0.18, 0.012), Size = UDim2.fromScale(w - 0.18, 0.055), Icon = "Ticket", IconColor = UI.Gold })
	UIKit.Script(coinsLabel)
	UIKit.Script(ticketsLabel)

	-- 큰손 후원 TOP + 시청자 수
	local donors = panel(root, "Donors", UDim2.fromScale(x, 0.075), UDim2.fromScale(w, 0.185), UI.Gold)
	UIKit.Label(donors, { Text = "이번 회차 큰손", Pos = UDim2.fromScale(0.04, 0.03), Size = UDim2.fromScale(0.55, 0.16), Align = Enum.TextXAlignment.Left, Font = UI.FontBlack, Color = UI.Gold })
	viewersLabel = UIKit.Label(donors, { Text = "0", Pos = UDim2.fromScale(0.55, 0.03), Size = UDim2.fromScale(0.41, 0.16), Align = Enum.TextXAlignment.Right, Color = UI.Lavender, Font = UI.FontBlack })
	for i = 1, B.TopDonorCount do
		local row = UIKit.Label(donors, { Text = "", Pos = UDim2.fromScale(0.04, 0.2 + (i - 1) * 0.158), Size = UDim2.fromScale(0.92, 0.145), Align = Enum.TextXAlignment.Left, Rich = true, Font = UI.Font })
		table.insert(donorRows, row)
	end

	-- 채팅
	local chat = panel(root, "Chat", UDim2.fromScale(x, 0.27), UDim2.fromScale(w, 0.36))
	BroadcastChat.Mount(chat)

	-- 개인 순위표
	local rank = panel(root, "Rank", UDim2.fromScale(x, 0.64), UDim2.fromScale(w, 0.35), UI.Lavender)
	local cols = { { "순위", 0.02, 0.12 }, { "직급", 0.14, 0.17 }, { "닉네임", 0.31, 0.3 }, { "별풍선", 0.61, 0.2 }, { "기여도", 0.81, 0.17 } }
	local header = Instance.new("Frame")
	header.Position = UDim2.fromScale(0.02, 0.02)
	header.Size = UDim2.fromScale(0.96, 0.08)
	header.BackgroundColor3 = UI.Plum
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
		-- 닉네임 왼쪽 아바타 얼굴 썸네일 (원형, 금빛 테두리)
		cells[3].Position = UDim2.fromScale(0.375, 0.08)
		cells[3].Size = UDim2.fromScale(0.235, 0.84)
		local face = Instance.new("ImageLabel")
		face.Name = "Face"
		face.BackgroundColor3 = UI.Plum
		face.BorderSizePixel = 0
		face.AnchorPoint = Vector2.new(0, 0.5)
		face.Position = UDim2.fromScale(0.31, 0.5)
		face.Size = UDim2.fromScale(0.9, 0.9)
		face.SizeConstraint = Enum.SizeConstraint.RelativeYY
		face.ScaleType = Enum.ScaleType.Crop
		face.Parent = row
		UIKit.Corner(face, 1)
		UIKit.Stroke(face, UI.Gold, 1.2, 0.2)
		-- 순위 휘장 (1위 왕관+날개, 2~3위 왕관+월계수, 4~5위 블랙골드 방패). 6위부터는 숫자
		local badge = Instance.new("ImageLabel")
		badge.Name = "RankBadge"
		badge.BackgroundTransparency = 1
		badge.AnchorPoint = Vector2.new(0.5, 0.5)
		badge.Position = UDim2.fromScale((cols[1][2] :: number) + (cols[1][3] :: number) / 2, 0.5)
		badge.Size = UDim2.fromScale(1.15, 1.15)
		badge.SizeConstraint = Enum.SizeConstraint.RelativeYY
		badge.ScaleType = Enum.ScaleType.Fit
		badge.ZIndex = row.ZIndex + 2
		badge.Visible = false
		badge.Parent = row
		table.insert(rankRows, { Frame = row, Cells = cells, Face = face, Badge = badge })
	end
end

local function statValue(p: Player, name: string): number
	local stats = p:FindFirstChild("leaderstats")
	local v = stats and stats:FindFirstChild(name)
	return if v and v:IsA("NumberValue") then v.Value elseif v and v:IsA("IntValue") then v.Value else 0
end

local function refreshWallet()
	coinsLabel.Text = UIKit.Comma(statValue(player, Config.Economy.CoinStatName))
	local t = player:GetAttribute(Gacha.TicketAttribute)
	ticketsLabel.Text = tostring(if typeof(t) == "number" then t else 0)
	local viewers = ReplicatedStorage:GetAttribute(BA.Viewers)
	viewersLabel.Text = ("시청자 %s"):format(UIKit.Comma(if typeof(viewers) == "number" then viewers else 0))
end

local function refreshDonors()
	local top = decode(BA.TopDonors)
	local medals = { "1", "2", "3", "4", "5", "6", "7", "8" }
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
			row.Text = if i == 1 then '<font color="#beb0de">아직 후원 없음</font>' else ""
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
		-- 순위 슬롯마다 고정 직급 (1위 부대표, 2위 이사 ... 표 밖은 인턴). 대표석 주인은 "대표"
		local tierText = if isCeo then "대표" else (TierTable.ByRank[i] or TierTable.DefaultTier)
		local contrib = p:GetAttribute(Config.Contribution.Attribute)
		local otherChannel = ClientState.GetChannel(p) ~= mine
		local dim = otherChannel and ClientState.CastFilter == "Mine"
		row.Frame.BackgroundColor3 = if isMe then UI.Violet elseif isCeo then UI.GoldDeep:Lerp(UI.Plum, 0.4) else UI.Card
		row.Frame.BackgroundTransparency = if dim then 0.8 else 0.4
		local spec = ClientState.ChannelSpec(ClientState.GetChannel(p))
		local cells = row.Cells
		cells[1].Text = tostring(i)
		UIKit.Script(cells[1])
		cells[1].TextColor3 = if i <= 3 then UI.Gold else UI.Text
		local badgeName = UIKit.PlaceRank(i)
		local badgeId = UIKit.Asset(badgeName)
		local badge = row.Badge
		if badge then
			badge.Image = badgeId
			badge.Visible = badgeId ~= ""
			cells[1].TextTransparency = if badgeId ~= "" then 1 else 0
		end
		cells[2].Text = tierText
		cells[2].TextColor3 = if isCeo then UI.Gold else UI.Gold:Lerp(UI.Lavender, 0.45)
		cells[3].Text = p.DisplayName
		local face = row.Face
		if face then
			face.Image = ("rbxthumb://type=AvatarHeadShot&id=%d&w=48&h=48"):format(p.UserId)
		end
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

-- 카운트다운 게이지 (네이비 트랙 + 청록·골드 채움). 반환: 갱신 함수
local function buildCountdownGauge(name: string, icon: string, title: string, y: number, endsAttr: string, durAttr: string): () -> ()
	local holder = Instance.new("Frame")
	holder.Name = name
	holder.BackgroundTransparency = 1
	holder.AnchorPoint = Vector2.new(0.5, 0)
	holder.Position = UDim2.fromScale(0.5, y)
	holder.Size = UDim2.fromScale(0.3, 0.038)
	holder.Visible = false
	holder.Parent = root
	local iconImg = Instance.new("ImageLabel")
	iconImg.BackgroundTransparency = 1
	iconImg.Size = UDim2.fromScale(1.4, 1.4)
	iconImg.AnchorPoint = Vector2.new(0, 0.5)
	iconImg.Position = UDim2.fromScale(0, 0.5)
	iconImg.SizeConstraint = Enum.SizeConstraint.RelativeYY
	iconImg.ScaleType = Enum.ScaleType.Fit
	iconImg.Image = UIKit.Asset(icon)
	iconImg.ZIndex = 4
	iconImg.Parent = holder
	local track = Instance.new("Frame")
	track.Name = "Track"
	track.Position = UDim2.fromScale(0.09, 0.1)
	track.Size = UDim2.fromScale(0.91, 0.8)
	track.BackgroundColor3 = UI.DeepPurple
	track.BorderSizePixel = 0
	track.ZIndex = 2
	track.Parent = holder
	UIKit.Corner(track, 1)
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = Color3.fromRGB(60, 230, 210)
	fill.BorderSizePixel = 0
	fill.ZIndex = 3
	fill.Parent = track
	UIKit.Corner(fill, 1)
	UIKit.SkinGauge(track, fill, "Timer")
	local text = UIKit.Label(track, { Text = title, Anchor = Vector2.new(0.5, 0.5), Pos = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.9, 0.9), Font = UI.FontBlack, Z = 6 })
	return function()
		local endsAt = ReplicatedStorage:GetAttribute(endsAttr)
		local duration = ReplicatedStorage:GetAttribute(durAttr)
		if typeof(endsAt) ~= "number" or typeof(duration) ~= "number" or duration <= 0 then
			holder.Visible = false
			return
		end
		local left = math.max(0, endsAt - Workspace:GetServerTimeNow())
		holder.Visible = left > 0
		fill.Size = UDim2.fromScale(math.clamp(left / duration, 0, 1), 1)
		text.Text = ("%s  %.1f"):format(title, left)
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
	local gaugeAttrs = Config.UIKitMap.Gauges
	local updateSigGauge = buildCountdownGauge("SigTimeGauge", "GradeEpic", "시그 남은 시간", 0.085, gaugeAttrs.SigEndsAt, gaugeAttrs.SigDuration)
	local updateFeverGauge = buildCountdownGauge("FeverGauge", "IconFire", "피버 타임", 0.13, gaugeAttrs.FeverEndsAt, gaugeAttrs.FeverDuration)
	RunService.Heartbeat:Connect(function()
		if root.Visible then
			updateSigGauge()
			updateFeverGauge()
		end
	end)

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
