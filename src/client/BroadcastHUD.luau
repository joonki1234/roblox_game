--!strict
-- src/client/BroadcastHUD.luau
-- 방송 화면 HUD (시청자/플레이어 공통, 실제 방송 화면처럼 배치).
--  왼쪽 위    : [로비로] + 카메라 버튼 AUTO / 와이드 / 왼쪽 / 오른쪽 / 무대 / 3분할 / 내 시점 (CameraDirector)
--  가운데 위  : LIVE 배지 · N회차 · 라운드 타이머 · 채널 배지 + 회차 진행 바 / 공연·대기 상태 배너 / 시그·피버 게이지
--  오른쪽 위  : 재화 칩 · 회차 별풍선 목표 바(보상 안내) · 큰손 후원 TOP("[팬클럽] 닉네임님 N개")
--  오른쪽     : 실시간 알림·채팅(BroadcastChat) + 시청자 수
--  왼쪽 아래  : 단일 개인 직급 서열표 (순위 · 직급 휘장 · BJ · 누적 별풍선 · 기여도, 1위 = 대표석) + 내 순위 줄
--  오른쪽 아래: 시그 카드 배너 (시그 턴 때 슬라이드)
--  가운데 아래: 무대·대표석 태그 + 액션 바 [코인(충전/교환)] [선물하기] [출연 신청/역할 변경] [내 등급]
--  순위 역전(RankShift): 화면 위쪽 "역전!" 배너 + 서열표 해당 줄 금빛 플래시 (좌석 교체는 서버 RankSeatService)
--  (9차) 블루·레드 팀전 UI는 없앴다: 100% 개인전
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
local Remotes = require(Shared:WaitForChild("Remotes"))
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
local RANK_ROWS = 10 -- 서열표에 보이는 순위 줄 수 (그 아래는 "내 순위" 줄)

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
local coinsLabel: TextLabel
local ticketsLabel: TextLabel
local viewersLabel: TextLabel
local donorRows: { TextLabel } = {}
type RankRow = { Frame: Frame, Rank: TextLabel, Place: ImageLabel, Badge: ImageLabel, Tier: TextLabel, Face: ImageLabel, Name: TextLabel, Balloons: TextLabel, Contribution: TextLabel, Arrow: TextLabel }
local rankRows: { RankRow } = {}
local myRow: RankRow
local rankCountLabel: TextLabel
local lastShownRank: { [Player]: number } = {}
local shiftBanner: Frame
local shiftTitle: TextLabel
local shiftText: TextLabel
local shiftToken = 0
local goalFill: Frame
local goalText: TextLabel
local goalReward: TextLabel
local roundFill: Frame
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
	local lobby = UIKit.Button(root, { Text = "로비로", Pos = UDim2.fromScale(0.01, 0.015), Size = UDim2.fromScale(0.1, 0.055), Style = "Ghost", Icon = "CrownWhite" })
	lobby.Activated:Connect(function()
		ClientState.Do("GoLobby")
	end)
	local camPanel = panel(root, "CameraPanel", UDim2.fromScale(0.01, 0.08), UDim2.fromScale(0.1, 0.36))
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

	-- 회차 진행 바 (남은 시간 비율)
	local roundTrack = Instance.new("Frame")
	roundTrack.Name = "RoundProgress"
	roundTrack.Position = UDim2.fromScale(0.33, 0.075)
	roundTrack.Size = UDim2.fromScale(0.34, 0.007)
	roundTrack.BackgroundColor3 = UI.DeepPurple
	roundTrack.BorderSizePixel = 0
	roundTrack.Parent = root
	UIKit.Corner(roundTrack, 1)
	roundFill = Instance.new("Frame")
	roundFill.Size = UDim2.fromScale(1, 1)
	roundFill.BackgroundColor3 = UI.Gold
	roundFill.BorderSizePixel = 0
	roundFill.Parent = roundTrack
	UIKit.Corner(roundFill, 1)

	local state = panel(root, "StateBanner", UDim2.fromScale(0.29, 0.088), UDim2.fromScale(0.42, 0.04), UI.Lavender)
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
end

-- ============================================================
-- 왼쪽 아래: 시그 카드
-- ============================================================

local function buildSigCard()
	sigCard = Instance.new("Frame")
	sigCard.Name = "SigCard"
	sigCard.Position = UDim2.fromScale(1.05, 0.66)
	sigCard.Size = UDim2.fromScale(0.245, 0.19)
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
	local t = TweenService:Create(sigCard, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Position = UDim2.fromScale(1.05, 0.66) })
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
		sigCard.Position = UDim2.fromScale(1.05, 0.66)
		TweenService:Create(sigCard, TweenInfo.new(0.5, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Position = UDim2.fromScale(0.745, 0.66) }):Play()
	end
	if rarity == "Mythic" or rarity == "Epic" then
		UIKit.Burst(sigCard, "Sparkle", if rarity == "Mythic" then 14 else 8, Vector2.new(0.5, 0.4), { gradeColor, Color3.new(1, 1, 1) })
	end
end

-- ============================================================
-- 가운데 아래: 무대 태그 + 팀 점수 바 + 액션 바
-- ============================================================

local function refreshQueue()
	local pos = player:GetAttribute(Config.Role.QueueAttribute)
	local n = if typeof(pos) == "number" then pos else 0
	if n > 0 then
		UIKit.SetText(roleButton, ("대기 %d번"):format(n))
		UIKit.SetStyle(roleButton, "Gold")
	else
		UIKit.SetText(roleButton, if ClientState.GetRole() == "Player" then "역할 변경" else "출연 신청")
		UIKit.SetStyle(roleButton, "Ghost")
	end
end

local function buildBottom()
	local tag = panel(root, "HostTag", UDim2.fromScale(0.34, 0.848), UDim2.fromScale(0.32, 0.042), UI.Gold)
	hostLabel = UIKit.Label(tag, { Text = "", Pos = UDim2.fromScale(0.03, 0.12), Size = UDim2.fromScale(0.94, 0.76), Font = UI.FontBlack, Rich = true })

	-- 액션 바: [코인 → 충전/교환] [선물하기] [출연 신청 / 역할 변경] [내 등급]
	local bar = panel(root, "ActionBar", UDim2.fromScale(0.34, 0.9), UDim2.fromScale(0.32, 0.08), UI.Lavender)
	local coinButton = UIKit.Button(bar, { Text = "0", Pos = UDim2.fromScale(0.02, 0.14), Size = UDim2.fromScale(0.25, 0.72), Style = "Ghost", Icon = "Coin" })
	coinButton.Activated:Connect(function()
		ClientState.Do("OpenShop", "Exchange")
	end)
	coinsLabel = coinButton:FindFirstChild("Text") :: TextLabel
	UIKit.Script(coinsLabel)
	local giftButton = UIKit.Button(bar, { Text = "선물하기", Pos = UDim2.fromScale(0.29, 0.1), Size = UDim2.fromScale(0.24, 0.8), Style = "Gold", Skin = "Main", Icon = "Gift" })
	giftButton.Activated:Connect(function()
		ClientState.Do("OpenShop", "Gift")
	end)
	roleButton = UIKit.Button(bar, { Text = "출연 신청", Pos = UDim2.fromScale(0.55, 0.14), Size = UDim2.fromScale(0.22, 0.72), Style = "Ghost", Icon = "Mic" })
	roleButton.Activated:Connect(function()
		ClientState.Do("OpenRoleSelect")
	end)
	local gradeButton = UIKit.Button(bar, { Text = "내 등급", Pos = UDim2.fromScale(0.79, 0.14), Size = UDim2.fromScale(0.19, 0.72), Style = "Ghost", Icon = "Trophy" })
	gradeButton.Activated:Connect(function()
		ClientState.Do("OpenProfile")
	end)
end

-- ============================================================
-- 왼쪽 아래: 단일 개인 직급 서열표 (퍼플·골드)
-- ============================================================

-- 칸: 순위 | 직급 휘장 + 직급 | BJ(얼굴 + 이름) | 누적 별풍선 | 기여도
local RANK_COLS = {
	{ "순위", 0.01, 0.1 },
	{ "직급", 0.115, 0.2 },
	{ "BJ", 0.33, 0.3 },
	{ "별풍선", 0.64, 0.18 },
	{ "기여도", 0.82, 0.17 },
}

local function makeRankRow(parent: Frame, y: number, h: number): RankRow
	local row = Instance.new("Frame")
	row.Position = UDim2.fromScale(0.02, y)
	row.Size = UDim2.fromScale(0.96, h)
	row.BackgroundColor3 = UI.Card
	row.BackgroundTransparency = 0.4
	row.Parent = parent
	UIKit.Corner(row, 0.25)
	local rank = UIKit.Label(row, { Text = "", Pos = UDim2.fromScale(0.01, 0.1), Size = UDim2.fromScale(0.1, 0.8), Font = UI.FontBlack })
	-- 1~5위 순위 휘장 (UI 키트 ranks), 그 밖은 숫자만
	local place = Instance.new("ImageLabel")
	place.Name = "Place"
	place.BackgroundTransparency = 1
	place.AnchorPoint = Vector2.new(0.5, 0.5)
	place.Position = UDim2.fromScale(0.06, 0.5)
	place.Size = UDim2.fromScale(1.2, 1.2)
	place.SizeConstraint = Enum.SizeConstraint.RelativeYY
	place.ScaleType = Enum.ScaleType.Fit
	place.ZIndex = row.ZIndex + 2
	place.Visible = false
	place.Parent = row
	-- 직급 휘장
	local badge = Instance.new("ImageLabel")
	badge.Name = "TierBadge"
	badge.BackgroundTransparency = 1
	badge.AnchorPoint = Vector2.new(0, 0.5)
	badge.Position = UDim2.fromScale(0.115, 0.5)
	badge.Size = UDim2.fromScale(0.95, 0.95)
	badge.SizeConstraint = Enum.SizeConstraint.RelativeYY
	badge.ScaleType = Enum.ScaleType.Fit
	badge.Parent = row
	local tier = UIKit.Label(row, { Text = "", Pos = UDim2.fromScale(0.19, 0.12), Size = UDim2.fromScale(0.13, 0.76), Align = Enum.TextXAlignment.Left, Font = UI.FontBlack, Color = UI.Gold })
	local face = Instance.new("ImageLabel")
	face.Name = "Face"
	face.BackgroundColor3 = UI.Plum
	face.BorderSizePixel = 0
	face.AnchorPoint = Vector2.new(0, 0.5)
	face.Position = UDim2.fromScale(0.33, 0.5)
	face.Size = UDim2.fromScale(0.85, 0.85)
	face.SizeConstraint = Enum.SizeConstraint.RelativeYY
	face.ScaleType = Enum.ScaleType.Crop
	face.Parent = row
	UIKit.Corner(face, 1)
	UIKit.Stroke(face, UI.Gold, 1.2, 0.3)
	local name = UIKit.Label(row, { Text = "", Pos = UDim2.fromScale(0.4, 0.1), Size = UDim2.fromScale(0.23, 0.8), Align = Enum.TextXAlignment.Left, Font = UI.Font })
	local balloons = UIKit.Label(row, { Text = "", Pos = UDim2.fromScale(0.64, 0.1), Size = UDim2.fromScale(0.18, 0.8), Font = UI.FontBlack, Color = UI.Gold })
	local contribution = UIKit.Label(row, { Text = "", Pos = UDim2.fromScale(0.82, 0.1), Size = UDim2.fromScale(0.17, 0.8), Font = UI.Font, Color = UI.Lavender })
	-- 순위가 오르면 잠깐 뜨는 ▲
	local arrow = UIKit.Label(row, { Text = "▲", Pos = UDim2.fromScale(0.0, 0.0), Size = UDim2.fromScale(0.05, 0.5), Font = UI.FontBlack, Color = Color3.fromRGB(120, 255, 170), Z = row.ZIndex + 3 })
	arrow.Visible = false
	return { Frame = row, Rank = rank, Place = place, Badge = badge, Tier = tier, Face = face, Name = name, Balloons = balloons, Contribution = contribution, Arrow = arrow }
end

local function buildRankTable()
	local t = panel(root, "RankTable", UDim2.fromScale(0.005, 0.455), UDim2.fromScale(0.3, 0.535), UI.Gold)
	local title = UIKit.Label(t, { Text = "직급 서열표", Pos = UDim2.fromScale(0.04, 0.012), Size = UDim2.fromScale(0.5, 0.058), Align = Enum.TextXAlignment.Left, Font = UI.FontBlack, Color = UI.Gold })
	local st = title:FindFirstChildOfClass("UIStroke") or Instance.new("UIStroke")
	st.Color = Color3.fromRGB(20, 8, 36)
	st.Thickness = 2
	st.Transparency = 0
	st.Parent = title
	local crown = UIKit.Image(t, { Image = "Crown", Pos = UDim2.fromScale(0.005, 0.014), Size = UDim2.fromScale(0.055, 0.055), Scale = Enum.ScaleType.Fit, Fallback = { UI.Gold } })
	if crown:IsA("Frame") then
		crown.BackgroundTransparency = 1
	end
	UIKit.Aspect(crown, 1)
	title.Position = UDim2.fromScale(0.07, 0.012)
	rankCountLabel = UIKit.Label(t, { Text = "", Pos = UDim2.fromScale(0.5, 0.018), Size = UDim2.fromScale(0.47, 0.045), Align = Enum.TextXAlignment.Right, Font = UI.FontBody, Color = UI.SubText })

	local header = Instance.new("Frame")
	header.Position = UDim2.fromScale(0.02, 0.078)
	header.Size = UDim2.fromScale(0.96, 0.055)
	header.BackgroundColor3 = UI.Plum
	header.Parent = t
	UIKit.Corner(header, 0.3)
	UIKit.Gradient(header, { UI.Plum, UI.DeepPurple }, 0)
	for _, c in RANK_COLS do
		UIKit.Label(header, { Text = c[1] :: string, Pos = UDim2.fromScale(c[2] :: number, 0.1), Size = UDim2.fromScale(c[3] :: number, 0.8), Font = UI.FontBlack, Color = UI.Gold })
	end
	for i = 1, RANK_ROWS do
		table.insert(rankRows, makeRankRow(t, 0.14 + (i - 1) * 0.076, 0.068))
	end
	-- 내 순위 줄 (금테)
	myRow = makeRankRow(t, 0.912, 0.074)
	myRow.Frame.BackgroundColor3 = UI.Violet
	myRow.Frame.BackgroundTransparency = 0.15
	UIKit.Stroke(myRow.Frame, UI.Gold, 1.5, 0.1)
end

-- 순위 역전 배너 (화면 위쪽 가운데)
local function buildShiftBanner()
	shiftBanner = Instance.new("Frame")
	shiftBanner.Name = "RankShiftBanner"
	shiftBanner.AnchorPoint = Vector2.new(0.5, 0.5)
	shiftBanner.Position = UDim2.fromScale(0.5, 0.31)
	shiftBanner.Size = UDim2.fromScale(0.42, 0.095)
	shiftBanner.BackgroundColor3 = Color3.new(1, 1, 1)
	shiftBanner.Visible = false
	shiftBanner.ZIndex = 20
	shiftBanner.Parent = root
	UIKit.Corner(shiftBanner, 0.3)
	UIKit.Gradient(shiftBanner, { UI.DeepPurple, UI.Plum, UI.DeepPurple }, 0)
	UIKit.Stroke(shiftBanner, UI.Gold, 3, 0)
	local icon = UIKit.Image(shiftBanner, { Image = "RankThrone", Pos = UDim2.fromScale(0.015, 0.5), Anchor = Vector2.new(0, 0.5), Size = UDim2.fromScale(0.2, 1.25), Scale = Enum.ScaleType.Fit, Fallback = { UI.Gold }, Z = 22 })
	if icon:IsA("Frame") then
		icon.BackgroundTransparency = 1
	end
	UIKit.Aspect(icon, 1)
	shiftTitle = UIKit.Label(shiftBanner, { Text = "순위 역전!", Pos = UDim2.fromScale(0.16, 0.06), Size = UDim2.fromScale(0.8, 0.46), Font = UI.FontBlack, Color = UI.Gold, Z = 22 })
	shiftText = UIKit.Label(shiftBanner, { Text = "", Pos = UDim2.fromScale(0.16, 0.52), Size = UDim2.fromScale(0.8, 0.38), Font = UI.FontBlack, Rich = true, Z = 22 })
	for _, l in { shiftTitle, shiftText } do
		local st = l:FindFirstChildOfClass("UIStroke") or Instance.new("UIStroke")
		st.Color = Color3.fromRGB(20, 8, 36)
		st.Thickness = 2.5
		st.Transparency = 0
		st.Parent = l
	end
	local scale = Instance.new("UIScale")
	scale.Name = "Pop"
	scale.Parent = shiftBanner
end

local function showRankShift(fx: any)
	if typeof(fx) ~= "table" then
		return
	end
	local name = UIKit.Escape(tostring(fx.Name or ""))
	local rank = tonumber(fx.Rank) or 1
	if fx.SeatOnly then
		shiftTitle.Text = "대표석 교체!"
		shiftText.Text = ('<font color="#ffe08a">%s</font>님이 %d위로 대표석에 올랐어요'):format(name, rank)
	else
		shiftTitle.Text = if rank == 1 then "1위 역전! 새 대표 탄생" else "순위 역전!"
		local tail = if fx.Seated then " · 서열 좌석 교체" else ""
		shiftText.Text = ('<font color="#ffe08a">%s</font>님이 %s님을 제치고 <font color="#ffe08a">%d위</font>!%s'):format(
			name,
			UIKit.Escape(tostring(fx.Passed or "")),
			rank,
			tail
		)
	end
	shiftToken += 1
	local my = shiftToken
	shiftBanner.Visible = true
	local pop = shiftBanner:FindFirstChild("Pop") :: UIScale
	pop.Scale = 0.6
	TweenService:Create(pop, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	UIKit.PlaySound("Magic")
	UIKit.Burst(shiftBanner, "Sparkle", 12, Vector2.new(0.5, 0.5), { UI.Gold, Color3.new(1, 1, 1), UI.Lavender })
	task.delay(3.2, function()
		if shiftToken == my then
			local t = TweenService:Create(pop, TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Scale = 0 })
			t:Play()
			t.Completed:Wait()
			if shiftToken == my then
				shiftBanner.Visible = false
			end
		end
	end)
end

-- ============================================================
-- 오른쪽: 재화 · 별풍선 목표 · 큰손 · 실시간 알림/채팅
-- ============================================================

local function buildRight()
	local x, w = 0.745, 0.245
	-- 아이콘 + 재화
	local gacha = UIKit.Button(root, { Text = "", Pos = UDim2.fromScale(x, 0.012), Size = UDim2.fromScale(0.035, 0.055), Style = "Ghost", Icon = "Ticket" })
	gacha.Activated:Connect(function()
		ClientState.Do("OpenGacha")
	end)
	local vip = UIKit.Button(root, { Text = "", Pos = UDim2.fromScale(x + 0.04, 0.012), Size = UDim2.fromScale(0.035, 0.055), Style = "Gold", Skin = "Premium", Icon = "Crown" })
	vip.Activated:Connect(function()
		ClientState.Do("OpenShop", "Robux")
	end)
	viewersLabel = UIKit.Chip(root, { Pos = UDim2.fromScale(x + 0.08, 0.012), Size = UDim2.fromScale(0.095, 0.055), Icon = "IconHeart" })
	ticketsLabel = UIKit.Chip(root, { Pos = UDim2.fromScale(x + 0.18, 0.012), Size = UDim2.fromScale(w - 0.18, 0.055), Icon = "Ticket", IconColor = UI.Gold })
	UIKit.Script(ticketsLabel)

	-- 회차 별풍선 목표 바
	local goal = panel(root, "Goal", UDim2.fromScale(x, 0.075), UDim2.fromScale(w, 0.05), UI.Gold)
	local goalIcon = UIKit.Image(goal, { Image = "Balloon", Pos = UDim2.fromScale(0.01, 0.05), Size = UDim2.fromScale(0.12, 0.9), Scale = Enum.ScaleType.Fit, Fallback = { UI.Gold } })
	UIKit.Aspect(goalIcon, 1)
	local goalTrack = Instance.new("Frame")
	goalTrack.Position = UDim2.fromScale(0.13, 0.2)
	goalTrack.Size = UDim2.fromScale(0.85, 0.6)
	goalTrack.BackgroundColor3 = UI.DeepPurple
	goalTrack.BorderSizePixel = 0
	goalTrack.Parent = goal
	UIKit.Corner(goalTrack, 1)
	goalFill = Instance.new("Frame")
	goalFill.Size = UDim2.fromScale(0, 1)
	goalFill.BackgroundColor3 = UI.Gold
	goalFill.BorderSizePixel = 0
	goalFill.Parent = goalTrack
	UIKit.Corner(goalFill, 1)
	UIKit.SkinGauge(goalTrack, goalFill, "Growth")
	goalText = UIKit.Label(goalTrack, { Text = "별풍선 0 / 0개", Anchor = Vector2.new(0.5, 0.5), Pos = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.94, 0.9), Font = UI.FontBlack, Z = 6 })
	goalReward = UIKit.Label(root, { Text = "", Pos = UDim2.fromScale(x, 0.128), Size = UDim2.fromScale(w, 0.026), Align = Enum.TextXAlignment.Left, Font = UI.FontBlack, Color = UI.Gold, Rich = true })

	-- 큰손 후원 TOP (방송 화면 위에 글자만, 진한 외곽선)
	UIKit.Label(root, { Text = "이번 회차 큰손", Pos = UDim2.fromScale(x, 0.158), Size = UDim2.fromScale(w, 0.026), Align = Enum.TextXAlignment.Left, Font = UI.FontBlack, Color = UI.Lavender })
	for i = 1, B.TopDonorCount do
		local row = UIKit.Label(root, { Text = "", Pos = UDim2.fromScale(x, 0.186 + (i - 1) * 0.029), Size = UDim2.fromScale(w, 0.027), Align = Enum.TextXAlignment.Left, Rich = true, Font = UI.FontBlack })
		local st = row:FindFirstChildOfClass("UIStroke") or Instance.new("UIStroke")
		st.Color = Color3.fromRGB(20, 8, 36)
		st.Thickness = 2
		st.Transparency = 0
		st.Parent = row
		table.insert(donorRows, row)
	end

	-- 실시간 알림 · 채팅
	local chat = panel(root, "Chat", UDim2.fromScale(x, 0.335), UDim2.fromScale(w, 0.31))
	BroadcastChat.Mount(chat)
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
	viewersLabel.Text = UIKit.Comma(if typeof(viewers) == "number" then viewers else 0)
end

local function refreshGoal()
	local cur = ReplicatedStorage:GetAttribute(BA.GoalCurrent)
	local target = ReplicatedStorage:GetAttribute(BA.GoalTarget)
	local done = ReplicatedStorage:GetAttribute(BA.GoalDone) == true
	local c = if typeof(cur) == "number" then cur else 0
	local tgt = if typeof(target) == "number" and target > 0 then target else 1
	goalFill.Size = UDim2.fromScale(math.clamp(c / tgt, 0, 1), 1)
	goalText.Text = ("별풍선 %s / %s개"):format(UIKit.Comma(c), UIKit.Comma(tgt))
	goalReward.Text = if done
		then '<font color="#9cffc4">목표 달성! 보상 지급 완료</font>'
		else ('보상  <font color="#ffffff">%s</font>'):format(B.Goal.RewardText:format(B.Goal.RewardCoins))
end

local function refreshDonors()
	local top = decode(BA.TopDonors)
	for i, row in donorRows do
		local entry = if typeof(top) == "table" then top[i] else nil
		if typeof(entry) == "table" then
			row.Text = ('<font color="#ffc850">[%s]</font> %s님 <font color="#ffe08a">%s개</font>'):format(
				UIKit.Escape(tostring(entry.Club or "")),
				UIKit.Escape(tostring(entry.Name or "")),
				UIKit.Comma(tonumber(entry.Amount) or 0)
			)
		else
			row.Text = if i == 1 then '<font color="#beb0de">아직 후원 없음</font>' else ""
		end
	end
end

-- 개인 직급 서열표 + 무대 태그. 순위는 서버 RankService가 매긴 Player Attribute "Rank"(별풍선 순) 그대로 쓴다.
local function fillRankRow(row: RankRow, p: Player?, rank: number, throneOwner: Player?)
	local cells = row
	if not p then
		row.Frame.BackgroundTransparency = 0.75
		cells.Rank.Text = tostring(rank)
		cells.Rank.TextTransparency = 0.5
		cells.Place.Visible = false
		cells.Badge.Image = ""
		cells.Tier.Text = ""
		cells.Face.Image = ""
		cells.Face.Visible = false
		cells.Name.Text = "-"
		cells.Name.TextColor3 = UI.SubText
		cells.Balloons.Text = ""
		cells.Contribution.Text = ""
		cells.Arrow.Visible = false
		return
	end
	local isMe = p == player
	if row ~= myRow then
		row.Frame.BackgroundColor3 = if isMe then UI.Violet elseif rank == 1 then UI.GoldDeep:Lerp(UI.Plum, 0.45) else UI.Card
		row.Frame.BackgroundTransparency = if rank == 1 or isMe then 0.2 else 0.4
	end
	cells.Rank.Text = tostring(rank)
	local placeId = UIKit.Asset(UIKit.PlaceRank(rank))
	cells.Place.Image = placeId
	cells.Place.Visible = placeId ~= ""
	cells.Rank.TextTransparency = if placeId ~= "" then 1 else 0
	local tierAttr = p:GetAttribute("Tier")
	local tier = if p == throneOwner then "대표" elseif typeof(tierAttr) == "string" then tierAttr else TierTable.DefaultTier
	cells.Tier.Text = tier
	cells.Badge.Image = UIKit.Asset(Config.UIKitMap.TierBadges[tier] or "TierIntern")
	cells.Face.Visible = true
	cells.Face.Image = ("rbxthumb://type=AvatarHeadShot&id=%d&w=48&h=48"):format(p.UserId)
	cells.Name.Text = p.DisplayName
	cells.Name.TextColor3 = if isMe then UI.Gold else Color3.new(1, 1, 1)
	cells.Balloons.Text = UIKit.Comma(statValue(p, Config.Leaderboard.StatName))
	local contrib = p:GetAttribute(Config.Contribution.Attribute)
	cells.Contribution.Text = UIKit.Comma(if typeof(contrib) == "number" then math.floor(contrib) else 0)
end

local function flashRow(row: RankRow)
	row.Arrow.Visible = true
	local glow = Instance.new("Frame")
	glow.Name = "Flash"
	glow.Size = UDim2.fromScale(1, 1)
	glow.BackgroundColor3 = UI.Gold
	glow.BackgroundTransparency = 0.25
	glow.ZIndex = row.Frame.ZIndex + 4
	glow.Parent = row.Frame
	UIKit.Corner(glow, 0.25)
	TweenService:Create(glow, TweenInfo.new(1.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { BackgroundTransparency = 1 }):Play()
	task.delay(1.2, function()
		glow:Destroy()
	end)
	task.delay(2.5, function()
		row.Arrow.Visible = false
	end)
end

local function refreshRanks()
	local throneOwner: Player? = nil
	for _, s in ClientState.SeatedBJs() do
		if s.Number == 0 then
			throneOwner = s.Player
		end
	end
	local list = Players:GetPlayers()
	table.sort(list, function(a, b)
		local ra, rb = a:GetAttribute("Rank"), b:GetAttribute("Rank")
		local na = if typeof(ra) == "number" then ra else math.huge
		local nb = if typeof(rb) == "number" then rb else math.huge
		if na ~= nb then
			return na < nb
		end
		return a.UserId < b.UserId
	end)
	for i, row in rankRows do
		local p = list[i]
		fillRankRow(row, p, i, throneOwner)
		if p then
			local before = lastShownRank[p]
			if before and i < before then
				flashRow(row)
			end
		end
	end
	local myIndex = table.find(list, player) or #list
	fillRankRow(myRow, player, myIndex, throneOwner)
	myRow.Rank.TextTransparency = 0
	myRow.Place.Visible = false
	myRow.Rank.Text = ("%d위"):format(myIndex)
	myRow.Name.Text = "나 · " .. player.DisplayName
	table.clear(lastShownRank)
	for i, p in list do
		lastShownRank[p] = i
	end
	rankCountLabel.Text = ("BJ %d명 · 별풍선 순"):format(#list)
	-- 무대 태그: 지금 무대 주인공 + 대표석 주인
	local host = ReplicatedStorage:GetAttribute(BA.Host)
	local hostText = if typeof(host) == "string" and host ~= "" then host else "대기 중"
	local throneText = if throneOwner then throneOwner.DisplayName else "공석"
	hostLabel.Text = ('무대 <font color="#ffe08a">%s</font>   ·   대표석 <font color="#ffe08a">%s</font>'):format(UIKit.Escape(hostText), UIKit.Escape(throneText))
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
		refreshGoal()
		refreshRanks()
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
	buildRankTable()
	buildShiftBanner()
	buildRight()
	local gaugeAttrs = Config.UIKitMap.Gauges
	local updateSigGauge = buildCountdownGauge("SigTimeGauge", "GradeEpic", "시그 남은 시간", 0.138, gaugeAttrs.SigEndsAt, gaugeAttrs.SigDuration)
	local updateFeverGauge = buildCountdownGauge("FeverGauge", "IconFire", "피버 타임", 0.183, gaugeAttrs.FeverEndsAt, gaugeAttrs.FeverDuration)
	RunService.Heartbeat:Connect(function()
		if root.Visible then
			updateSigGauge()
			updateFeverGauge()
		end
	end)

	ClientState.Changed:Connect(function(screen: string)
		BroadcastHUD.SetVisible(screen == "Broadcast")
	end)
	ClientState.Register("RefreshCastFilter", refreshRanks)
	task.spawn(function()
		Remotes.GetEvent(Remotes.Names.RankShift).OnClientEvent:Connect(function(fx: any)
			refreshRanks()
			if root.Visible then
				showRankShift(fx)
			end
		end)
	end)

	for _, attr in { BA.Episode, BA.State, BA.Host } do
		ReplicatedStorage:GetAttributeChangedSignal(attr):Connect(refreshTop)
	end
	for _, attr in { BA.GoalCurrent, BA.GoalTarget, BA.GoalDone } do
		ReplicatedStorage:GetAttributeChangedSignal(attr):Connect(refreshGoal)
	end
	ReplicatedStorage:GetAttributeChangedSignal(BA.Viewers):Connect(refreshWallet)
	ReplicatedStorage:GetAttributeChangedSignal(BA.TopDonors):Connect(refreshDonors)
	ReplicatedStorage:GetAttributeChangedSignal(BA.Sig):Connect(refreshSigCard)
	player:GetAttributeChangedSignal(Config.Channels.Attribute):Connect(function()
		refreshTop()
		refreshRanks()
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
					roundFill.Size = UDim2.fromScale(math.clamp(left / B.RoundSeconds, 0, 1), 1)
				end
				refreshRanks()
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
