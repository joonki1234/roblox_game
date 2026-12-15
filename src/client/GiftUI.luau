--!strict
-- src/client/GiftUI.luau
-- [선물하기] 큰 창 (2026-12-16). 방송 HUD [선물하기]를 누르면 화면 거의 전체를 덮는 창이 뜬다.
--  - 왼쪽: 시그 지목 BJ 목록 (좌석에 앉은 BJ, 세로 스크롤, 최대 Config.SigGift.MaxTargets명 선택)
--  - 오른쪽 위: [시그니처] / [아이템] 탭
--  - 오른쪽 가운데: 큰 카드 그리드 (3열, 세로 스크롤). 시그 카드 = 시그 이름 + ❤ 가격, 아래 "이름 - ❤ x N개"
--  - 아래: 후원 멘트 입력칸 · 고른 시그와 합계 · [선물하기]
-- 판정·차감은 서버 ItemService ("SigGift" / "Gift"). 이 모듈은 고르고 보내기만 한다.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SigCatalog = require(Shared:WaitForChild("SigCatalog"))
local UIKit = require(script.Parent:WaitForChild("UIKit"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))

local GiftUI = {}

local UI = Config.UI
local Items = Config.Items
local Cur = Config.Currency
local player = Players.LocalPlayer

local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)
local HEART = Color3.fromRGB(255, 120, 150)

local built = false
local gui: ScreenGui
local root: Frame
local panel: Frame
local walletLabel: TextLabel
local bjList: ScrollingFrame
local sigGrid: ScrollingFrame
local itemGrid: ScrollingFrame
local tabButtons: { [string]: TextButton } = {}
local messageBox: TextBox
local countBar: Frame
local countLabel: TextLabel
local summaryLabel: TextLabel
local hintLabel: TextLabel
local resultLabel: TextLabel

local mode = "Sig" -- "Sig" | "Item"
local targets: { number } = {}
local sigChoice: string? = nil
local itemChoice = Items.Gifts[1].Id
local itemCount = 1
local sigCards: { [string]: Frame } = {}
local itemCards: { [string]: Frame } = {}
local openToken = 0
local bjKey = "" -- 지난번 그린 BJ 목록 (바뀔 때만 다시 그린다)

-- ============================================================
-- 작은 헬퍼
-- ============================================================

local function text(parent: Instance, props: { Text: string, Pos: UDim2, Size: UDim2, Font: Enum.Font?, Color: Color3?, Align: Enum.TextXAlignment?, Z: number?, Stroke: number? }): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Position = props.Pos
	l.Size = props.Size
	l.Font = props.Font or UI.FontBody
	l.Text = props.Text
	l.TextScaled = true
	l.TextColor3 = props.Color or WHITE
	l.TextXAlignment = props.Align or Enum.TextXAlignment.Center
	l.ZIndex = props.Z or 3
	l.Parent = parent
	if props.Stroke then
		local s = Instance.new("UIStroke")
		s.Thickness = props.Stroke
		s.Color = Color3.fromRGB(30, 6, 40)
		s.Parent = l
	end
	return l
end

local function scroller(parent: Instance, name: string, pos: UDim2, size: UDim2): ScrollingFrame
	local s = Instance.new("ScrollingFrame")
	s.Name = name
	s.Position = pos
	s.Size = size
	s.BackgroundTransparency = 1
	s.BorderSizePixel = 0
	s.ScrollBarThickness = 8
	s.ScrollBarImageColor3 = UI.Lavender
	s.ScrollingDirection = Enum.ScrollingDirection.Y
	s.AutomaticCanvasSize = Enum.AutomaticSize.Y
	s.CanvasSize = UDim2.new(0, 0, 0, 0)
	s.ZIndex = 3
	s.Parent = parent
	local pad = Instance.new("UIPadding")
	pad.PaddingRight = UDim.new(0, 12)
	pad.PaddingTop = UDim.new(0, 4)
	pad.PaddingBottom = UDim.new(0, 4)
	pad.Parent = s
	return s
end

local function hitButton(parent: GuiObject): TextButton
	local hit = Instance.new("TextButton")
	hit.Name = "Hit"
	hit.Text = ""
	hit.BackgroundTransparency = 1
	hit.Size = UDim2.fromScale(1, 1)
	hit.ZIndex = 20
	hit.Parent = parent
	return hit
end

local function balloonsOf(): number
	local stats = player:FindFirstChild("leaderstats")
	local v = stats and stats:FindFirstChild(Config.Leaderboard.StatName)
	return if v and v:IsA("NumberValue") then v.Value else 0
end

local function coinsOf(): number
	local stats = player:FindFirstChild("leaderstats")
	local v = stats and stats:FindFirstChild(Config.Economy.CoinStatName)
	return if v and v:IsA("NumberValue") then v.Value else 0
end

local function giftDef(id: string): any
	for _, g in Items.Gifts do
		if g.Id == id then
			return g
		end
	end
	return Items.Gifts[1]
end

-- ============================================================
-- 갱신
-- ============================================================

local function refreshSummary()
	walletLabel.Text = ("내 별풍선 %s   ·   %s"):format(Cur.Balloons(balloonsOf()), Cur.Coins(coinsOf()))
	local people = #targets
	local sigMode = mode == "Sig"
	sigGrid.Visible = sigMode
	itemGrid.Visible = not sigMode
	messageBox.Visible = sigMode
	countBar.Visible = not sigMode
	for id, b in tabButtons do
		UIKit.SetSelected(b, id == mode)
	end
	for id, card in sigCards do
		local on = id == sigChoice
		local st = card:FindFirstChild("Sel")
		if st and st:IsA("UIStroke") then
			st.Enabled = on
		end
		local check = card:FindFirstChild("Check")
		if check and check:IsA("GuiObject") then
			check.Visible = on
		end
	end
	for id, card in itemCards do
		local on = id == itemChoice
		local st = card:FindFirstChild("Sel")
		if st and st:IsA("UIStroke") then
			st.Enabled = on
		end
	end
	countLabel.Text = ("%d개"):format(itemCount)
	if sigMode then
		local sig = if sigChoice then SigCatalog.Get(sigChoice) else nil
		if sig then
			summaryLabel.Text = if people > 0
				then ("%s  x %d명\n= %s"):format(Cur.SigPrice(sig.Name, sig.Balloons), people, Cur.Balloons(sig.Balloons * people))
				else Cur.SigPrice(sig.Name, sig.Balloons)
		else
			summaryLabel.Text = "시그를 고르세요"
		end
		hintLabel.Text = ("시그 가격(❤)만큼 내 별풍선을 내면 지목한 BJ마다 그 시그가 터져요 · 지목 %d / %d명"):format(people, Config.SigGift.MaxTargets)
	else
		local def = giftDef(itemChoice)
		summaryLabel.Text = ("%s x %d개 x %d명\n= %s"):format(def.Name, itemCount, math.max(1, people), Cur.Coins(def.Cost * itemCount * math.max(1, people)))
		hintLabel.Text = ("아이템 선물은 코인으로 보내고 텐션·시그 하이프·기여도를 올려요 · 지목 %d / %d명"):format(people, Config.SigGift.MaxTargets)
	end
end

local function refreshBJs(force: boolean?)
	local keyParts = {}
	for _, s in ClientState.SeatedBJs() do
		table.insert(keyParts, ("%d:%d"):format(s.Number, s.Player.UserId))
	end
	for _, uid in targets do
		table.insert(keyParts, "t" .. uid)
	end
	local key = table.concat(keyParts, ",")
	if not force and key == bjKey then
		return
	end
	bjKey = key
	for _, c in bjList:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
	local list = {}
	for _, s in ClientState.SeatedBJs() do
		if s.Player ~= player then
			table.insert(list, s)
		end
	end
	for i = #targets, 1, -1 do
		local still = false
		for _, s in list do
			if s.Player.UserId == targets[i] then
				still = true
			end
		end
		if not still then
			table.remove(targets, i)
		end
	end
	if #list == 0 then
		local empty = text(bjList, { Text = "지금 좌석에 앉은 BJ가 없어요", Pos = UDim2.fromScale(0, 0), Size = UDim2.new(1, 0, 0, 40), Color = UI.SubText })
		empty.Name = "Empty"
	end
	for idx, s in list do
		local uid = s.Player.UserId
		local selected = table.find(targets, uid) ~= nil
		local row = Instance.new("Frame")
		row.Name = "BJ_" .. uid
		row.LayoutOrder = idx
		row.Size = UDim2.new(1, 0, 0, 0)
		row.BackgroundColor3 = if selected then Color3.fromRGB(120, 50, 140) else Color3.fromRGB(46, 22, 60)
		row.ZIndex = 4
		row.Parent = bjList
		local aspect = Instance.new("UIAspectRatioConstraint")
		aspect.AspectRatio = 3.4
		aspect.DominantAxis = Enum.DominantAxis.Width
		aspect.Parent = row
		UIKit.Corner(row, 0.18)
		local st = Instance.new("UIStroke")
		st.Color = if selected then UI.Gold else Color3.fromRGB(110, 70, 140)
		st.Thickness = if selected then 3 else 1.5
		st.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		st.Parent = row
		local face = Instance.new("ImageLabel")
		face.BackgroundColor3 = UI.Plum
		face.AnchorPoint = Vector2.new(0, 0.5)
		face.Position = UDim2.fromScale(0.04, 0.5)
		face.Size = UDim2.fromScale(0.78, 0.78)
		face.SizeConstraint = Enum.SizeConstraint.RelativeYY
		face.Image = ("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150"):format(uid)
		face.ZIndex = 5
		face.Parent = row
		UIKit.Corner(face, 1)
		text(row, { Text = s.Player.DisplayName, Pos = UDim2.fromScale(0.33, 0.14), Size = UDim2.fromScale(0.6, 0.4), Font = UI.FontBlack, Align = Enum.TextXAlignment.Left, Z = 5 })
		text(row, {
			Text = if s.Number == 0 then "대표" else ("%02d번 BJ"):format(s.Number),
			Pos = UDim2.fromScale(0.33, 0.56),
			Size = UDim2.fromScale(0.5, 0.3),
			Color = if s.Number == 0 then UI.Gold else UI.Lavender,
			Align = Enum.TextXAlignment.Left,
			Z = 5,
		})
		local check = text(row, { Text = "✓", Pos = UDim2.fromScale(0.82, 0.2), Size = UDim2.fromScale(0.14, 0.6), Font = UI.FontBlack, Color = UI.Gold, Z = 6 })
		check.Visible = selected
		hitButton(row).Activated:Connect(function()
			local at = table.find(targets, uid)
			if at then
				table.remove(targets, at)
			elseif #targets < Config.SigGift.MaxTargets then
				table.insert(targets, uid)
			else
				UIKit.Toast(("최대 %d명까지 지목할 수 있어요"):format(Config.SigGift.MaxTargets), UI.Pink)
			end
			UIKit.PlaySound("UIClick")
			refreshBJs(true)
			refreshSummary()
		end)
	end
end

-- ============================================================
-- 카드
-- ============================================================

local function gridLayout(parent: ScrollingFrame, aspect: number)
	local grid = Instance.new("UIGridLayout")
	grid.CellSize = UDim2.new(1 / 3, -10, 0, 100)
	grid.CellPadding = UDim2.new(0, 10, 0, 10)
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.Parent = parent
	local ratio = Instance.new("UIAspectRatioConstraint")
	ratio.AspectRatio = aspect
	ratio.Parent = grid
end

local function selectStroke(card: Frame)
	local sel = Instance.new("UIStroke")
	sel.Name = "Sel"
	sel.Color = UI.Gold
	sel.Thickness = 5
	sel.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	sel.Enabled = false
	sel.Parent = card
end

local function buildSigCard(def: SigCatalog.SigDef, order: number)
	local grade = Config.Gacha.GradeColors[def.Rarity] or UI.Gold
	local c1 = def.ThemeColor or grade
	local c2 = def.ThemeColor2 or grade:Lerp(BLACK, 0.5)
	local card = Instance.new("Frame")
	card.Name = "Sig_" .. def.Id
	card.LayoutOrder = order
	card.BackgroundColor3 = WHITE
	card.ZIndex = 4
	card.Parent = sigGrid
	UIKit.Corner(card, 0.07)
	UIKit.Gradient(card, { c1:Lerp(BLACK, 0.2), c2:Lerp(BLACK, 0.55) }, 120)
	local edge = Instance.new("UIStroke")
	edge.Color = grade:Lerp(WHITE, 0.2)
	edge.Thickness = 2
	edge.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	edge.Parent = card
	selectStroke(card)

	-- 반짝이는 대각 광택
	local shine = Instance.new("Frame")
	shine.BackgroundColor3 = WHITE
	shine.BackgroundTransparency = 0.85
	shine.BorderSizePixel = 0
	shine.Rotation = -18
	shine.Position = UDim2.fromScale(-0.2, -0.3)
	shine.Size = UDim2.fromScale(1.4, 0.35)
	shine.ZIndex = 4
	shine.Parent = card

	text(card, { Text = Config.Gacha.GradeLabels[def.Rarity] or def.Rarity, Pos = UDim2.fromScale(0.04, 0.04), Size = UDim2.fromScale(0.3, 0.12), Font = UI.FontBlack, Color = grade:Lerp(WHITE, 0.45), Align = Enum.TextXAlignment.Left, Z = 6 })
	text(card, { Text = def.Name, Pos = UDim2.fromScale(0.05, 0.14), Size = UDim2.fromScale(0.9, 0.34), Font = UI.FontBlack, Z = 6, Stroke = 3 })
	text(card, { Text = UIKit.Comma(def.Balloons), Pos = UDim2.fromScale(0.08, 0.46), Size = UDim2.fromScale(0.84, 0.3), Font = UI.FontBlack, Color = Color3.fromRGB(255, 232, 140), Z = 6, Stroke = 3 })

	local strip = Instance.new("Frame")
	strip.BackgroundColor3 = BLACK
	strip.BackgroundTransparency = 0.35
	strip.BorderSizePixel = 0
	strip.Position = UDim2.fromScale(0, 0.8)
	strip.Size = UDim2.fromScale(1, 0.2)
	strip.ZIndex = 5
	strip.Parent = card
	text(strip, { Text = Cur.SigPrice(def.Name, def.Balloons), Pos = UDim2.fromScale(0.04, 0.12), Size = UDim2.fromScale(0.92, 0.76), Font = UI.FontBlack, Color = HEART:Lerp(WHITE, 0.35), Z = 6 })

	local check = text(card, { Text = "✓", Pos = UDim2.fromScale(0.8, 0.02), Size = UDim2.fromScale(0.18, 0.2), Font = UI.FontBlack, Color = UI.Gold, Z = 7, Stroke = 2 })
	check.Name = "Check"
	check.Visible = false

	sigCards[def.Id] = card
	local id = def.Id
	hitButton(card).Activated:Connect(function()
		sigChoice = id
		UIKit.PlaySound("UIClick")
		refreshSummary()
	end)
end

local function buildItemCard(g: any, order: number)
	local card = Instance.new("Frame")
	card.Name = "Item_" .. g.Id
	card.LayoutOrder = order
	card.BackgroundColor3 = WHITE
	card.ZIndex = 4
	card.Parent = itemGrid
	UIKit.Corner(card, 0.07)
	UIKit.Gradient(card, { g.Color:Lerp(BLACK, 0.45), Color3.fromRGB(30, 10, 40) }, 120)
	local edge = Instance.new("UIStroke")
	edge.Color = g.Color
	edge.Thickness = 2
	edge.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	edge.Parent = card
	selectStroke(card)
	local icon = UIKit.Image(card, { Image = g.Image, Pos = UDim2.fromScale(0.5, 0.38), Anchor = Vector2.new(0.5, 0.5), Size = UDim2.fromScale(0.5, 0.6), Scale = Enum.ScaleType.Fit, Fallback = { g.Color } })
	icon.ZIndex = 5
	text(card, { Text = ("%s - %s"):format(g.Name, Cur.Coins(g.Cost)), Pos = UDim2.fromScale(0.04, 0.78), Size = UDim2.fromScale(0.92, 0.18), Font = UI.FontBlack, Color = g.Color:Lerp(WHITE, 0.4), Z = 6 })
	itemCards[g.Id] = card
	local id = g.Id
	hitButton(card).Activated:Connect(function()
		itemChoice = id
		UIKit.PlaySound("UIClick")
		refreshSummary()
	end)
end

-- ============================================================
-- 보내기
-- ============================================================

local function showResult(result: any)
	if typeof(result) ~= "table" then
		return
	end
	resultLabel.Text = tostring(result.Message or "")
	resultLabel.TextColor3 = if result.Ok then Color3.fromRGB(150, 255, 190) else UI.Pink
	if result.Ok then
		UIKit.PlaySound("Reward")
	end
	refreshSummary()
end

local function send()
	if #targets == 0 then
		showResult({ Ok = false, Message = "왼쪽에서 시그를 받을 BJ를 먼저 지목해 주세요" })
		return
	end
	if mode == "Sig" then
		if not sigChoice then
			showResult({ Ok = false, Message = "선물할 시그를 골라 주세요" })
			return
		end
		local result = ClientState.Item("SigGift", { SigId = sigChoice, Targets = targets, Message = messageBox.Text })
		if typeof(result) == "table" and result.Ok then
			messageBox.Text = ""
		end
		showResult(result)
	else
		showResult(ClientState.Item("Gift", { Id = itemChoice, Targets = targets, Count = itemCount }))
	end
end

-- ============================================================
-- 화면 만들기
-- ============================================================

local function build()
	built = true
	gui = UIKit.Screen("GiftUI", 80, true)
	root = Instance.new("Frame")
	root.Name = "Root"
	root.Size = UDim2.fromScale(1, 1)
	root.BackgroundColor3 = Color3.fromRGB(6, 2, 12)
	root.BackgroundTransparency = 0.35
	root.Active = true
	root.Visible = false
	root.Parent = gui

	panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.Size = UDim2.fromScale(0.94, 0.92)
	panel.BackgroundColor3 = WHITE
	panel.ZIndex = 2
	panel.Parent = root
	UIKit.Corner(panel, 0.025)
	UIKit.Gradient(panel, { Color3.fromRGB(58, 26, 74), Color3.fromRGB(22, 8, 32) }, 90)
	local border = Instance.new("UIStroke")
	border.Color = UI.Gold
	border.Thickness = 2.5
	border.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	border.Parent = panel
	local scale = Instance.new("UIScale")
	scale.Name = "Pop"
	scale.Parent = panel

	-- 머리줄
	text(panel, { Text = "선물하기", Pos = UDim2.fromScale(0.02, 0.015), Size = UDim2.fromScale(0.2, 0.06), Font = UI.FontBlack, Align = Enum.TextXAlignment.Left })
	walletLabel = text(panel, { Text = "", Pos = UDim2.fromScale(0.3, 0.025), Size = UDim2.fromScale(0.45, 0.04), Font = UI.FontBlack, Color = HEART:Lerp(WHITE, 0.3) })
	local close = UIKit.Button(panel, { Text = "닫기", Pos = UDim2.fromScale(0.885, 0.015), Size = UDim2.fromScale(0.1, 0.06), Style = "Danger", Z = 5 })
	close.Activated:Connect(GiftUI.Close)
	local line = Instance.new("Frame")
	line.BorderSizePixel = 0
	line.BackgroundColor3 = UI.Gold
	line.BackgroundTransparency = 0.6
	line.Position = UDim2.fromScale(0.015, 0.085)
	line.Size = UDim2.new(0.97, 0, 0, 2)
	line.ZIndex = 3
	line.Parent = panel

	-- 왼쪽: 시그 지목
	text(panel, { Text = ("시그 지목 (최대 %d명)"):format(Config.SigGift.MaxTargets), Pos = UDim2.fromScale(0.02, 0.1), Size = UDim2.fromScale(0.21, 0.035), Color = UI.SubText, Align = Enum.TextXAlignment.Left })
	bjList = scroller(panel, "BJList", UDim2.fromScale(0.015, 0.145), UDim2.fromScale(0.225, 0.835))
	local list = Instance.new("UIListLayout")
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, 8)
	list.Parent = bjList

	-- 오른쪽 위: 탭
	for i, t in { { "Sig", "시그니처" }, { "Item", "아이템" } } do
		local b = UIKit.Button(panel, { Text = t[2], Pos = UDim2.fromScale(0.255 + (i - 1) * 0.245, 0.1), Size = UDim2.fromScale(0.235, 0.065), Style = if i == 1 then "Gold" else "Ghost", Z = 5 })
		tabButtons[t[1]] = b
		local id = t[1]
		b.Activated:Connect(function()
			mode = id
			UIKit.PlaySound("UIClick")
			refreshSummary()
		end)
	end

	-- 오른쪽 가운데: 카드 그리드 (스크롤)
	sigGrid = scroller(panel, "SigGrid", UDim2.fromScale(0.255, 0.18), UDim2.fromScale(0.73, 0.58))
	gridLayout(sigGrid, 1.5)
	local sigs = {}
	for _, def in SigCatalog.List do
		if not def.Premium and def.Balloons and def.Balloons > 0 then
			table.insert(sigs, def)
		end
	end
	table.sort(sigs, function(a, b)
		return a.Balloons < b.Balloons
	end)
	for i, def in sigs do
		buildSigCard(def, i)
	end

	itemGrid = scroller(panel, "ItemGrid", UDim2.fromScale(0.255, 0.18), UDim2.fromScale(0.73, 0.58))
	gridLayout(itemGrid, 1.5)
	for i, g in Items.Gifts do
		buildItemCard(g, i)
	end

	-- 아래: 멘트 / 수량 · 합계 · 안내 · 보내기
	messageBox = Instance.new("TextBox")
	messageBox.Name = "Message"
	messageBox.Position = UDim2.fromScale(0.255, 0.775)
	messageBox.Size = UDim2.fromScale(0.42, 0.075)
	messageBox.BackgroundColor3 = Color3.fromRGB(14, 6, 20)
	messageBox.BackgroundTransparency = 0.1
	messageBox.ClearTextOnFocus = false
	messageBox.Text = ""
	messageBox.PlaceholderText = ("후원 멘트 (선택 · %d자) - 시그가 터질 때 화면에 크게 떠요"):format(Config.SigGift.MessageMaxLength)
	messageBox.PlaceholderColor3 = UI.SubText
	messageBox.TextColor3 = WHITE
	messageBox.Font = UI.FontBody
	messageBox.TextScaled = true
	messageBox.TextXAlignment = Enum.TextXAlignment.Left
	messageBox.ZIndex = 4
	messageBox.Parent = panel
	UIKit.Corner(messageBox, 0.2)
	UIKit.Stroke(messageBox, UI.Lavender, 1.5, 0)
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0.03, 0)
	pad.PaddingRight = UDim.new(0.03, 0)
	pad.PaddingTop = UDim.new(0.22, 0)
	pad.PaddingBottom = UDim.new(0.22, 0)
	pad.Parent = messageBox
	messageBox:GetPropertyChangedSignal("Text"):Connect(function()
		local t = messageBox.Text
		local maxLen = Config.SigGift.MessageMaxLength
		local len = utf8.len(t)
		if len and len > maxLen then
			messageBox.Text = string.sub(t, 1, (utf8.offset(t, maxLen + 1) or (#t + 1)) - 1)
		end
	end)

	countBar = Instance.new("Frame")
	countBar.Name = "Count"
	countBar.BackgroundTransparency = 1
	countBar.Position = UDim2.fromScale(0.255, 0.775)
	countBar.Size = UDim2.fromScale(0.42, 0.075)
	countBar.ZIndex = 4
	countBar.Parent = panel
	for i, n in Items.GiftQuickCounts do
		local b = UIKit.Button(countBar, { Text = ("+%d"):format(n), Pos = UDim2.fromScale((i - 1) * 0.2, 0), Size = UDim2.fromScale(0.18, 1), Style = "Ghost", Z = 5 })
		b.Activated:Connect(function()
			itemCount = if itemCount == 1 and n > 1 then n else math.clamp(itemCount + n, 1, Items.GiftMaxCount)
			refreshSummary()
		end)
	end
	local reset = UIKit.Button(countBar, { Text = "1개로", Pos = UDim2.fromScale(0.6, 0), Size = UDim2.fromScale(0.18, 1), Style = "Ghost", Z = 5 })
	reset.Activated:Connect(function()
		itemCount = 1
		refreshSummary()
	end)
	countLabel = text(countBar, { Text = "1개", Pos = UDim2.fromScale(0.8, 0.1), Size = UDim2.fromScale(0.2, 0.8), Font = UI.FontBlack, Color = UI.Gold, Z = 5 })

	local summary = Instance.new("Frame")
	summary.BackgroundColor3 = Color3.fromRGB(14, 6, 20)
	summary.BackgroundTransparency = 0.1
	summary.Position = UDim2.fromScale(0.685, 0.775)
	summary.Size = UDim2.fromScale(0.3, 0.075)
	summary.ZIndex = 4
	summary.Parent = panel
	UIKit.Corner(summary, 0.2)
	UIKit.Stroke(summary, UI.Gold, 1.5, 0.3)
	summaryLabel = text(summary, { Text = "시그를 고르세요", Pos = UDim2.fromScale(0.04, 0.08), Size = UDim2.fromScale(0.92, 0.84), Font = UI.FontBlack, Color = UI.Gold, Z = 5 })

	hintLabel = text(panel, { Text = "", Pos = UDim2.fromScale(0.255, 0.855), Size = UDim2.fromScale(0.73, 0.03), Color = UI.SubText, Align = Enum.TextXAlignment.Left })
	resultLabel = text(panel, { Text = "", Pos = UDim2.fromScale(0.255, 0.958), Size = UDim2.fromScale(0.73, 0.03), Font = UI.FontBlack })

	local sendButton = UIKit.Button(panel, { Text = "선물하기", Pos = UDim2.fromScale(0.255, 0.892), Size = UDim2.fromScale(0.73, 0.065), Style = "Gold", Skin = "Main", Icon = "Gift", Z = 5 })
	sendButton.Activated:Connect(send)

	refreshSummary()
end

-- ============================================================
-- Public API
-- ============================================================

function GiftUI.Open()
	if not built then
		build()
	end
	resultLabel.Text = ""
	refreshBJs(true)
	refreshSummary()
	root.Visible = true
	local pop = panel:FindFirstChild("Pop")
	if pop and pop:IsA("UIScale") then
		pop.Scale = 0.9
		TweenService:Create(pop, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end
	UIKit.PlaySound("PanelOpen")
	openToken += 1
	local token = openToken
	-- 열려 있는 동안 좌석·잔액을 주기적으로 갱신
	task.spawn(function()
		while token == openToken and root.Visible do
			task.wait(1)
			if token == openToken and root.Visible then
				refreshBJs()
				refreshSummary()
			end
		end
	end)
end

function GiftUI.Close()
	if not built or not root.Visible then
		return
	end
	openToken += 1
	root.Visible = false
	UIKit.PlaySound("PanelClose")
end

function GiftUI.IsOpen(): boolean
	return built and root.Visible
end

return GiftUI
