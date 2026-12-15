--!strict
-- src/client/ShopUI.luau
-- 방송 HUD 하단 [충전/교환 하기] · [선물하기] 패널 + 선물 연출.
--  - 충전/교환: 코인 -> 시그 뽑기권 교환
--  - VIP 상점(로벅스): 대표석 즉시 착석 · 로벅스 전용 프리미엄 시그 · FD 한정 치장 (Config.Monetization.Products)
--      MarketplaceService:PromptProductPurchase로 Roblox 구매창을 띄우고, 지급은 서버 MonetizationService.ProcessReceipt.
--      ProductId가 0(자리표시)이면 Studio에서만 "테스트 지급" 버튼으로 같은 서버 지급 경로를 실행한다.
--  - 선물하기: [받는 BJ] 좌석에 앉은 BJ를 최대 3명 고른다. 그다음
--      [시그니처] (기본, 2026-12-16): 시그 11종 카드(가격 = 별풍선 개수) 중 하나 → [선물하기]
--          시그 가격 x 인원만큼 내 별풍선을 지불하면 고른 BJ마다 그 시그가 터진다 (서버 ItemService "SigGift")
--      [아이템]: 하트·풍선 다발·불꽃놀이·왕관 중 하나 → 수량 +1/+10/+100 → 코인으로 보내기 (텐션·시그 하이프·기여도)
--  - 판정은 서버 ItemService (Remotes.Functions.ItemRequest), 연출은 GiftFx 이벤트로 모두에게

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local UIKit = require(script.Parent:WaitForChild("UIKit"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))
local SigCatalog = require(Shared:WaitForChild("SigCatalog"))
local GiftUI = require(script.Parent:WaitForChild("GiftUI"))

local ShopUI = {}

local UI = Config.UI
local Items = Config.Items
local player = Players.LocalPlayer

local started = false
local gui: ScreenGui
local modal: UIKit.Modal
local tabs: { [string]: { Button: TextButton, Page: Frame } } = {}
local currentTab = "Exchange"
local walletLabel: TextLabel
local targetLabel: TextLabel
local messageLabel: TextLabel
local fxLayer: Frame
local robuxCards: { [string]: { Button: TextButton, Product: Config.RobuxProduct } } = {}
-- 선물하기 창 상태
local giftTargets: { number } = {} -- 고른 BJ UserId (최대 Items.GiftMaxTargets)
local giftChoice = Items.Gifts[1].Id
local giftCount = 1
local giftChipHolder: Frame
local giftCards: { [string]: GuiObject } = {}
local giftCountLabel: TextLabel
local giftTotalLabel: TextLabel
local giftMode = "Sig" -- "Sig"(시그니처) | "Item"(아이템)
local sigChoice: string? = nil -- 고른 시그 Id
local sigCards: { [string]: GuiObject } = {}
local sigPanel: Frame
local itemPanel: Frame
local modeButtons: { [string]: TextButton } = {}
local countWidgets: { GuiObject } = {}
local sendButton: TextButton
local giftFooter: TextLabel
local giftMessageBox: TextBox -- 후원 멘트 (선택, 서버가 TextService로 거른다)
local refreshGiftTargets: () -> () -- 아래에서 정의 (showTab이 먼저 참조)
local refreshGiftTotal: () -> ()

local function wallet(): (number, number, number)
	local stats = player:FindFirstChild("leaderstats")
	local coins = stats and stats:FindFirstChild(Config.Economy.CoinStatName)
	local balloons = stats and stats:FindFirstChild(Config.Leaderboard.StatName)
	local tickets = player:GetAttribute(Config.Gacha.TicketAttribute)
	return if coins and coins:IsA("NumberValue") then coins.Value else 0,
		if typeof(tickets) == "number" then tickets else 0,
		if balloons and balloons:IsA("NumberValue") then balloons.Value else 0
end

local function refreshHeader()
	local coins, tickets, balloons = wallet()
	local _ = tickets
	walletLabel.Text = ("별풍선 %s   ·   %s"):format(Config.Currency.Balloons(balloons), Config.Currency.Coins(coins))
	local host = ReplicatedStorage:GetAttribute(Config.Broadcast.Attributes.Host)
	targetLabel.Text = ('받는 BJ  <font color="#ffb0d8">여러 명 눌러서 최대 %d명에게 나눠 보내기</font>  ·  지금 무대: %s'):format(
		Items.GiftMaxTargets,
		if typeof(host) == "string" and host ~= "" then UIKit.Escape(host) else "대기 중"
	)
end

local function showTab(id: string)
	-- (2026-12-16) 선물하기는 화면 거의 전체를 덮는 큰 창(GiftUI)으로 연다
	if id == "Gift" then
		if modal.IsOpen() then
			modal.Close()
		end
		GiftUI.Open()
		return
	end
	currentTab = id
	for tabId, t in tabs do
		t.Page.Visible = tabId == id
		UIKit.SetSelected(t.Button, tabId == id)
	end
	targetLabel.Visible = id == "Gift"
	if id == "Gift" then
		refreshGiftTargets()
		refreshGiftTotal()
	end
	refreshHeader()
end

local function handle(result: any)
	if typeof(result) ~= "table" then
		return
	end
	local msg = tostring(result.Message or "")
	messageLabel.Text = msg
	messageLabel.TextColor3 = if result.Ok then Color3.fromRGB(150, 255, 190) else UI.Pink
	if result.Ok then
		UIKit.PlaySound("Reward")
	end
	refreshHeader()
end

-- 카드 그리드 (4열). 상품 카드 공통 모양: 아이콘 · 이름 · 설명 · 버튼
local function cardGrid(page: Frame, count: number, columns: number, heightScale: number?): Frame
	local list = Instance.new("Frame")
	list.Name = "Grid"
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.Size = UDim2.fromScale(1, heightScale or 1)
	list.Parent = page
	local rows = math.max(1, math.ceil(count / columns))
	local grid = Instance.new("UIGridLayout")
	grid.CellSize = UDim2.fromScale(1 / columns - 0.012, 1 / rows - 0.03)
	grid.CellPadding = UDim2.fromScale(0.012, 0.03)
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.HorizontalAlignment = Enum.HorizontalAlignment.Center
	grid.Parent = list
	return list
end

local function productCard(list: Frame, order: number, image: string, color: Color3, title: string, desc: string, buttonText: string, style: string?, skin: string?): TextButton
	local card = UIKit.Panel(list, { Name = "Card" .. order, Size = UDim2.fromScale(0.2, 0.6), Stroke = color, Dim = 0.2 })
	card.LayoutOrder = order
	local icon = UIKit.Image(card, { Image = image, Pos = UDim2.fromScale(0.5, 0.24), Anchor = Vector2.new(0.5, 0.5), Size = UDim2.fromScale(0.5, 0.3), Scale = Enum.ScaleType.Fit, Color = color:Lerp(Color3.new(1, 1, 1), 0.35), Fallback = { color } })
	UIKit.Aspect(icon, 1)
	UIKit.Label(card, { Text = title, Anchor = Vector2.new(0.5, 0.5), Pos = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.88, 0.11), Font = UI.FontBlack })
	UIKit.Label(card, { Text = desc, Anchor = Vector2.new(0.5, 0.5), Pos = UDim2.fromScale(0.5, 0.65), Size = UDim2.fromScale(0.86, 0.14), Font = UI.FontBody, Color = UI.SubText })
	return UIKit.Button(card, { Text = buttonText, Pos = UDim2.fromScale(0.5, 0.86), Anchor = Vector2.new(0.5, 0.5), Size = UDim2.fromScale(0.8, 0.14), Style = style or "Gold", Skin = skin })
end

-- [충전/교환]: 뽑기권 교환 + 등급 확정 뽑기 (희귀 이상 / 영웅 이상 / 신화)
local function buildExchange(page: Frame)
	local total = #Items.Exchange + #Config.Gacha.GuaranteedRolls
	local list = cardGrid(page, total, total, 0.78)
	local order = 0
	for _, option in Items.Exchange do
		order += 1
		local b = productCard(list, order, "Ticket", Color3.fromRGB(255, 220, 120), option.Label, ("%s 코인"):format(UIKit.Comma(option.Coins)), "교환하기")
		local id = option.Id
		b.Activated:Connect(function()
			handle(ClientState.Item("Exchange", id))
		end)
	end
	local gradeColors = { Rare = Color3.fromRGB(80, 200, 255), Epic = Color3.fromRGB(200, 110, 255), Mythic = Color3.fromRGB(255, 205, 60) }
	for _, roll in Config.Gacha.GuaranteedRolls do
		order += 1
		local color = (gradeColors :: any)[roll.Grade] or UI.Gold
		local b = productCard(list, order, "StarBurst", color, roll.Label, ("%s · 1회"):format(Config.Currency.Coins(roll.Coins)), "뽑기")
		local id = roll.Id
		b.Activated:Connect(function()
			modal.Close()
			ClientState.Do("GachaRollAtLeast", id)
		end)
	end
	UIKit.Label(page, {
		Text = "화폐는 2가지: 코인(상점·뽑기) / 별풍선 ❤(후원·시그). 코인은 접속·채팅·시그 턴·출석으로 모여요.",
		Pos = UDim2.fromScale(0.02, 0.82),
		Size = UDim2.fromScale(0.96, 0.14),
		Color = UI.SubText,
		Font = UI.FontBody,
	})
end

-- [방송 아이템]: 소모품·어그로/버프 (사는 즉시 사용)
local function buildItems(page: Frame)
	local list = cardGrid(page, #Items.Consumables, 4, 1)
	for i, def in Items.Consumables do
		-- 어그로 아이템(마이크 난입·방송 방해)은 마젠타 테두리 버튼
		local aggro = def.Kind == "Intrude" or def.Kind == "Jam"
		local b = productCard(list, i, def.Image, def.Color, def.Name, def.Desc, ("%s코인"):format(UIKit.Comma(def.Coins)), nil, if aggro then "Aggro" else nil)
		local id = def.Id
		b.Activated:Connect(function()
			handle(ClientState.Item("UseItem", id))
		end)
	end
end

-- 로벅스 상품 카드 상태 (영구 상품은 보유 시 "보유 중")
local function refreshRobux(result: any)
	local owned = if typeof(result) == "table" and typeof(result.Owned) == "table" then result.Owned else {}
	local studio = typeof(result) == "table" and result.Studio == true
	for key, card in robuxCards do
		local product = card.Product
		if product.Kind ~= "CeoSeat" and owned[key] then
			UIKit.SetText(card.Button, "보유 중")
			UIKit.SetStyle(card.Button, "Disabled")
		elseif product.ProductId == 0 then
			UIKit.SetText(card.Button, if studio then ("테스트 R$%d"):format(product.Robux) else "준비 중")
			UIKit.SetStyle(card.Button, if studio then "Gold" else "Ghost")
		else
			UIKit.SetText(card.Button, ("R$ %d"):format(product.Robux))
			UIKit.SetStyle(card.Button, "Gold")
		end
	end
end

local function buyRobux(product: Config.RobuxProduct)
	if product.ProductId ~= 0 then
		local ok, err = pcall(function()
			MarketplaceService:PromptProductPurchase(player, product.ProductId)
		end)
		if not ok then
			handle({ Ok = false, Message = "구매창을 열지 못했어요: " .. tostring(err) })
		end
		return
	end
	local result = ClientState.Monetization("TestBuy", product.Key)
	handle(result)
	refreshRobux(result)
end

local function buildRobux(page: Frame)
	-- 4열 x 2줄 (상품 8개). 상품이 늘면 Config.Monetization.Products 순서대로 이어 붙는다
	local list = Instance.new("Frame")
	list.Name = "List"
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.Size = UDim2.fromScale(1, 1)
	list.Parent = page
	local rows = math.max(2, math.ceil(#Config.Monetization.Products / 4))
	local grid = Instance.new("UIGridLayout")
	grid.CellSize = UDim2.fromScale(0.24, 1 / rows - 0.02)
	grid.CellPadding = UDim2.fromScale(0.0133, 0.02)
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.Parent = list
	local kindLabel = { CeoSeat = "대표석 특권", PremiumSig = "프리미엄 시그", Cosmetic = "FD 한정 치장" }
	for i, product in Config.Monetization.Products do
		local card = UIKit.Panel(list, { Name = product.Key, Size = UDim2.fromScale(0.2, 0.6), Stroke = product.Color, Dim = 0.2 })
		card.LayoutOrder = i
		local icon = UIKit.Image(card, { Image = product.Image, Pos = UDim2.fromScale(0.5, 0.24), Anchor = Vector2.new(0.5, 0.5), Size = UDim2.fromScale(0.5, 0.3), Scale = Enum.ScaleType.Fit, Color = product.Color:Lerp(Color3.new(1, 1, 1), 0.35), Fallback = { product.Color } })
		UIKit.Aspect(icon, 1)
		UIKit.Label(card, { Text = (kindLabel :: any)[product.Kind] or "", Anchor = Vector2.new(0.5, 0.5), Pos = UDim2.fromScale(0.5, 0.44), Size = UDim2.fromScale(0.86, 0.07), Font = UI.FontBody, Color = product.Color })
		UIKit.Label(card, { Text = product.Name, Anchor = Vector2.new(0.5, 0.5), Pos = UDim2.fromScale(0.5, 0.54), Size = UDim2.fromScale(0.88, 0.1), Font = UI.FontBlack })
		UIKit.Label(card, { Text = product.Desc, Anchor = Vector2.new(0.5, 0.5), Pos = UDim2.fromScale(0.5, 0.67), Size = UDim2.fromScale(0.86, 0.12), Font = UI.FontBody, Color = UI.SubText })
		local b = UIKit.Button(card, { Text = ("R$ %d"):format(product.Robux), Pos = UDim2.fromScale(0.5, 0.86), Anchor = Vector2.new(0.5, 0.5), Size = UDim2.fromScale(0.8, 0.14), Style = "Gold", Skin = "Premium" })
		robuxCards[product.Key] = { Button = b, Product = product }
		b.Activated:Connect(function()
			buyRobux(product)
		end)
	end
end

local function giftDef(id: string): any
	for _, g in Items.Gifts do
		if g.Id == id then
			return g
		end
	end
	return Items.Gifts[1]
end

function refreshGiftTotal()
	local def = giftDef(giftChoice)
	local people = math.max(1, #giftTargets)
	local sigMode = giftMode == "Sig"
	if sigPanel then
		sigPanel.Visible = sigMode
		itemPanel.Visible = not sigMode
		for mode, b in modeButtons do
			UIKit.SetSelected(b, mode == giftMode)
		end
		for _, w in countWidgets do
			w.Visible = not sigMode
		end
		if giftMessageBox then
			giftMessageBox.Visible = sigMode
		end
		sendButton.Text = if sigMode then "선물하기" else "보내기"
		giftFooter.Text = if sigMode
			then "시그 가격(❤)만큼 내 별풍선을 지불하면 고른 BJ마다 그 시그가 터지고, 후원 멘트가 화면에 크게 떠요."
			else "아이템 선물은 코인으로 보내고, 무대 텐션·시그 하이프·내 기여도를 올려요."
	end
	for id, card in sigCards do
		local st = card:FindFirstChildOfClass("UIStroke")
		local on = id == sigChoice
		if st then
			st.Thickness = if on then 4 else 1.5
			st.Color = if on then UI.Gold else (Config.Gacha.GradeColors[card:GetAttribute("Grade") :: string] or UI.Line)
		end
		local check = card:FindFirstChild("Check")
		if check and check:IsA("GuiObject") then
			check.Visible = on
		end
	end
	if sigMode then
		local sig = if sigChoice then SigCatalog.Get(sigChoice) else nil
		giftTotalLabel.Size = UDim2.fromScale(0.4, 0.7)
		giftTotalLabel.Position = UDim2.fromScale(0.015, 0.15)
		giftTotalLabel.Text = if sig
			then ("%s  x %d명  =  %s"):format(Config.Currency.SigPrice(sig.Name, sig.Balloons), people, Config.Currency.Balloons(sig.Balloons * people))
			else "시그를 고르세요"
	else
		giftTotalLabel.Size = UDim2.fromScale(0.3, 0.7)
		giftTotalLabel.Position = UDim2.fromScale(0.5, 0.15)
	end
	giftCountLabel.Text = ("%d개"):format(giftCount)
	if not sigMode then
		giftTotalLabel.Text = ("%s x %d개 x %d명 = %s"):format(def.Name, giftCount, people, Config.Currency.Coins(def.Cost * giftCount * people))
	end
	for id, card in giftCards do
		local st = card:FindFirstChildOfClass("UIStroke")
		local on = id == giftChoice
		if st then
			st.Thickness = if on then 4 else 1.5
			st.Color = if on then UI.Gold else UI.Line
		end
		local check = card:FindFirstChild("Check")
		if check and check:IsA("GuiObject") then
			check.Visible = on
		end
	end
end

-- 받는 BJ 칩: 좌석(대표석 포함)에 앉은 플레이어. 나 자신은 뺀다
function refreshGiftTargets()
	if not giftChipHolder then
		return
	end
	for _, c in giftChipHolder:GetChildren() do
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
	-- 자리를 떠난 BJ는 선택에서 뺀다
	for i = #giftTargets, 1, -1 do
		local still = false
		for _, s in list do
			if s.Player.UserId == giftTargets[i] then
				still = true
			end
		end
		if not still then
			table.remove(giftTargets, i)
		end
	end
	if #list == 0 then
		UIKit.Label(giftChipHolder, { Text = "지금 좌석에 앉은 BJ가 없어요", Pos = UDim2.fromScale(0, 0.3), Size = UDim2.fromScale(1, 0.4), Color = UI.SubText, Font = UI.FontBody })
	end
	for idx, s in list do
		local col = (idx - 1) % 6
		local rowIdx = math.floor((idx - 1) / 6)
		-- 개인전: 대표석은 금색, 날개석은 라벤더 테두리
		local teamColor = if s.Number == 0 then UI.Gold else UI.Lavender
		local selected = table.find(giftTargets, s.Player.UserId) ~= nil
		local chip = Instance.new("TextButton")
		chip.Name = "BJ_" .. s.Player.UserId
		chip.Text = ""
		chip.AutoButtonColor = false
		chip.Position = UDim2.fromScale(col * 0.166, rowIdx * 0.52)
		chip.Size = UDim2.fromScale(0.158, 0.46)
		chip.BackgroundColor3 = if selected then teamColor else teamColor:Lerp(UI.DeepPurple, 0.65)
		chip.Parent = giftChipHolder
		UIKit.Corner(chip, 0.3)
		UIKit.Stroke(chip, if selected then UI.Gold else teamColor, if selected then 3 else 1.5, 0)
		local face = Instance.new("ImageLabel")
		face.BackgroundColor3 = UI.Plum
		face.AnchorPoint = Vector2.new(0, 0.5)
		face.Position = UDim2.fromScale(0.04, 0.5)
		face.Size = UDim2.fromScale(0.8, 0.8)
		face.SizeConstraint = Enum.SizeConstraint.RelativeYY
		face.Image = ("rbxthumb://type=AvatarHeadShot&id=%d&w=48&h=48"):format(s.Player.UserId)
		face.Active = false
		face.Parent = chip
		UIKit.Corner(face, 1)
		local label = UIKit.Label(chip, { Text = (if s.Number == 0 then "대표 " else "") .. s.Player.DisplayName, Pos = UDim2.fromScale(0.4, 0.15), Size = UDim2.fromScale(0.57, 0.7), Align = Enum.TextXAlignment.Left, Font = UI.FontBlack })
		label.Active = false
		local uid = s.Player.UserId
		chip.Activated:Connect(function()
			local at = table.find(giftTargets, uid)
			if at then
				table.remove(giftTargets, at)
			elseif #giftTargets < Items.GiftMaxTargets then
				table.insert(giftTargets, uid)
			else
				UIKit.Toast(("최대 %d명까지 고를 수 있어요"):format(Items.GiftMaxTargets), UI.Pink)
			end
			UIKit.PlaySound("UIClick")
			refreshGiftTargets()
			refreshGiftTotal()
		end)
	end
end

local function buildGift(page: Frame)
	targetLabel.RichText = true
	giftChipHolder = Instance.new("Frame")
	giftChipHolder.Name = "Targets"
	giftChipHolder.BackgroundTransparency = 1
	giftChipHolder.Position = UDim2.fromScale(0.02, 0.09)
	giftChipHolder.Size = UDim2.fromScale(0.96, 0.22)
	giftChipHolder.Parent = page

	-- [시그니처] / [아이템] 전환
	for i, mode in { { "Sig", "시그니처" }, { "Item", "아이템" } } do
		local b = UIKit.Button(page, { Text = mode[2], Pos = UDim2.fromScale(0.02 + (i - 1) * 0.17, 0.315), Size = UDim2.fromScale(0.16, 0.055), Style = "Ghost", Icon = "" })
		modeButtons[mode[1]] = b
		local id = mode[1]
		b.Activated:Connect(function()
			giftMode = id
			UIKit.PlaySound("UIClick")
			refreshGiftTotal()
		end)
	end
	sigPanel = Instance.new("Frame")
	sigPanel.Name = "SigCards"
	sigPanel.BackgroundTransparency = 1
	sigPanel.Position = UDim2.fromScale(0.02, 0.38)
	sigPanel.Size = UDim2.fromScale(0.96, 0.37)
	sigPanel.Parent = page
	itemPanel = Instance.new("Frame")
	itemPanel.Name = "ItemCards"
	itemPanel.BackgroundTransparency = 1
	itemPanel.Position = UDim2.fromScale(0, 0.38)
	itemPanel.Size = UDim2.fromScale(1, 0.37)
	itemPanel.Visible = false
	itemPanel.Parent = page

	-- 시그 카드 11종 (6열 x 2줄): 이름 크게 + "N개 · 등급"
	local sigList = {}
	for _, def in SigCatalog.List do
		if not def.Premium and def.Balloons and def.Balloons > 0 then
			table.insert(sigList, def)
		end
	end
	table.sort(sigList, function(a, b)
		return a.Balloons < b.Balloons
	end)
	for i, def in sigList do
		local col = (i - 1) % 6
		local rowIdx = math.floor((i - 1) / 6)
		local gradeColor = Config.Gacha.GradeColors[def.Rarity] or UI.Gold
		local card = UIKit.Panel(sigPanel, { Name = "Sig_" .. def.Id, Pos = UDim2.fromScale(col * 0.1667 + 0.003, rowIdx * 0.5 + 0.01), Size = UDim2.fromScale(0.16, 0.47), Stroke = gradeColor, Dim = 0.15 })
		card:SetAttribute("Grade", def.Rarity)
		local tint = def.ThemeColor or gradeColor
		UIKit.Gradient(card, { tint:Lerp(Color3.new(0, 0, 0), 0.35), (def.ThemeColor2 or gradeColor):Lerp(Color3.new(0, 0, 0), 0.7) }, 90)
		UIKit.Label(card, { Text = def.Name, Pos = UDim2.fromScale(0.05, 0.1), Size = UDim2.fromScale(0.9, 0.36), Font = UI.FontBlack })
		UIKit.Label(card, { Text = Config.Currency.Balloons(def.Balloons), Pos = UDim2.fromScale(0.05, 0.47), Size = UDim2.fromScale(0.9, 0.22), Font = UI.FontBlack, Color = Color3.fromRGB(255, 120, 150) })
		UIKit.Label(card, { Text = Config.Gacha.GradeLabels[def.Rarity] or def.Rarity, Pos = UDim2.fromScale(0.05, 0.74), Size = UDim2.fromScale(0.9, 0.18), Font = UI.FontBody, Color = gradeColor:Lerp(Color3.new(1, 1, 1), 0.4) })
		local check = UIKit.Image(card, { Name = "Check", Image = "IconCheck", Pos = UDim2.fromScale(0.04, 0.04), Size = UDim2.fromScale(0.22, 0.22), Scale = Enum.ScaleType.Fit, Fallback = { UI.Gold } })
		UIKit.Aspect(check, 1)
		check.Visible = false
		local hit = Instance.new("TextButton")
		hit.Name = "Hit"
		hit.Text = ""
		hit.BackgroundTransparency = 1
		hit.Size = UDim2.fromScale(1, 1)
		hit.ZIndex = card.ZIndex + 5
		hit.Parent = card
		sigCards[def.Id] = card
		local id = def.Id
		hit.Activated:Connect(function()
			sigChoice = id
			UIKit.PlaySound("UIClick")
			refreshGiftTotal()
		end)
	end

	-- 아이템 선물 카드 (하나 선택)
	for i, g in Items.Gifts do
		local card = UIKit.Panel(itemPanel, { Name = "Gift_" .. g.Id, Pos = UDim2.fromScale((i - 1) * 0.245 + 0.02, 0), Size = UDim2.fromScale(0.225, 1), Stroke = g.Color, Dim = 0.2 })
		local icon = UIKit.Image(card, { Image = g.Image, Pos = UDim2.fromScale(0.5, 0.36), Anchor = Vector2.new(0.5, 0.5), Size = UDim2.fromScale(0.6, 0.56), Scale = Enum.ScaleType.Fit, Fallback = { g.Color } })
		UIKit.Aspect(icon, 1)
		UIKit.Label(card, { Text = ("%s · %s코인"):format(g.Name, UIKit.Comma(g.Cost)), Pos = UDim2.fromScale(0.04, 0.68), Size = UDim2.fromScale(0.92, 0.15), Font = UI.FontBlack, Color = g.Color })
		UIKit.Label(card, { Text = ("텐션 +%d · 기여도 +%d"):format(g.Tension, g.Contribution), Pos = UDim2.fromScale(0.04, 0.84), Size = UDim2.fromScale(0.92, 0.12), Color = UI.SubText, Font = UI.FontBody })
		local check = UIKit.Image(card, { Name = "Check", Image = "IconCheck", Pos = UDim2.fromScale(0.04, 0.04), Size = UDim2.fromScale(0.2, 0.2), Scale = Enum.ScaleType.Fit, Fallback = { UI.Gold } })
		UIKit.Aspect(check, 1)
		local hit = Instance.new("TextButton")
		hit.Name = "Hit"
		hit.Text = ""
		hit.BackgroundTransparency = 1
		hit.Size = UDim2.fromScale(1, 1)
		hit.ZIndex = card.ZIndex + 5
		hit.Parent = card
		giftCards[g.Id] = card
		local id = g.Id
		hit.Activated:Connect(function()
			giftChoice = id
			UIKit.PlaySound("UIClick")
			refreshGiftTotal()
		end)
	end

	-- 수량 · 합계 · 보내기
	local bar = UIKit.Panel(page, { Name = "SendBar", Pos = UDim2.fromScale(0.02, 0.76), Size = UDim2.fromScale(0.96, 0.15), Dim = 0.2 })
	for i, n in Items.GiftQuickCounts do
		local b = UIKit.Button(bar, { Text = ("+%d"):format(n), Pos = UDim2.fromScale(0.015 + (i - 1) * 0.095, 0.15), Size = UDim2.fromScale(0.085, 0.7), Style = "Ghost" })
		b.Activated:Connect(function()
			giftCount = if giftCount == 1 and n > 1 then n else math.clamp(giftCount + n, 1, Items.GiftMaxCount)
			refreshGiftTotal()
		end)
		table.insert(countWidgets, b)
	end
	local reset = UIKit.Button(bar, { Text = "1개로", Pos = UDim2.fromScale(0.3, 0.15), Size = UDim2.fromScale(0.09, 0.7), Style = "Ghost", Icon = "" })
	reset.Activated:Connect(function()
		giftCount = 1
		refreshGiftTotal()
	end)
	table.insert(countWidgets, reset)
	giftCountLabel = UIKit.Label(bar, { Text = "1개", Pos = UDim2.fromScale(0.4, 0.15), Size = UDim2.fromScale(0.1, 0.7), Font = UI.FontBlack, Color = UI.Gold })
	table.insert(countWidgets, giftCountLabel)
	giftTotalLabel = UIKit.Label(bar, { Text = "", Pos = UDim2.fromScale(0.5, 0.15), Size = UDim2.fromScale(0.3, 0.7), Font = UI.FontBody, Color = UI.SubText })
	-- 후원 멘트 입력칸 (시그니처 탭). 시그가 터질 때 화면 가운데에 크게 뜬다
	giftMessageBox = Instance.new("TextBox")
	giftMessageBox.Name = "GiftMessage"
	giftMessageBox.Position = UDim2.fromScale(0.42, 0.14)
	giftMessageBox.Size = UDim2.fromScale(0.38, 0.72)
	giftMessageBox.BackgroundColor3 = UI.DeepPurple
	giftMessageBox.BackgroundTransparency = 0.15
	giftMessageBox.ClearTextOnFocus = false
	giftMessageBox.Text = ""
	giftMessageBox.PlaceholderText = ("후원 멘트 (선택 · %d자)"):format(Config.SigGift.MessageMaxLength)
	giftMessageBox.PlaceholderColor3 = UI.SubText
	giftMessageBox.TextColor3 = Color3.new(1, 1, 1)
	giftMessageBox.Font = UI.FontBody
	giftMessageBox.TextScaled = true
	giftMessageBox.TextXAlignment = Enum.TextXAlignment.Left
	giftMessageBox.Parent = bar
	UIKit.Corner(giftMessageBox, 0.25)
	UIKit.Stroke(giftMessageBox, UI.Lavender, 1.5, 0)
	local msgPad = Instance.new("UIPadding")
	msgPad.PaddingLeft = UDim.new(0.04, 0)
	msgPad.PaddingRight = UDim.new(0.04, 0)
	msgPad.PaddingTop = UDim.new(0.18, 0)
	msgPad.PaddingBottom = UDim.new(0.18, 0)
	msgPad.Parent = giftMessageBox
	giftMessageBox:GetPropertyChangedSignal("Text"):Connect(function()
		local text = giftMessageBox.Text
		local len = utf8.len(text)
		local maxLen = Config.SigGift.MessageMaxLength
		if len and len > maxLen then
			giftMessageBox.Text = string.sub(text, 1, (utf8.offset(text, maxLen + 1) or (#text + 1)) - 1)
		end
	end)

	local send = UIKit.Button(bar, { Text = "선물하기", Pos = UDim2.fromScale(0.81, 0.1), Size = UDim2.fromScale(0.18, 0.8), Style = "Gold", Skin = "Main", Icon = "Gift" })
	sendButton = send
	send.Activated:Connect(function()
		if #giftTargets == 0 then
			messageLabel.Text = "받는 BJ를 먼저 골라 주세요"
			messageLabel.TextColor3 = UI.Pink
			return
		end
		if giftMode == "Sig" then
			if not sigChoice then
				messageLabel.Text = "선물할 시그를 골라 주세요"
				messageLabel.TextColor3 = UI.Pink
				return
			end
			local result = ClientState.Item("SigGift", { SigId = sigChoice, Targets = giftTargets, Message = giftMessageBox.Text })
			if typeof(result) == "table" and result.Ok then
				giftMessageBox.Text = ""
			end
			handle(result)
			return
		end
		handle(ClientState.Item("Gift", { Id = giftChoice, Targets = giftTargets, Count = giftCount }))
	end)
	giftFooter = UIKit.Label(page, {
		Text = "",
		Pos = UDim2.fromScale(0.02, 0.92),
		Size = UDim2.fromScale(0.96, 0.07),
		Color = UI.SubText,
		Font = UI.FontBody,
	})
	refreshGiftTotal()
end

-- 선물 연출: 화면 아래에서 선물 아이콘이 날아올라 터지고 "보낸 사람 -> 받은 사람" 배너
local function playGiftFx(raw: any)
	if typeof(raw) ~= "table" or ClientState.Get() ~= "Broadcast" then
		return
	end
	local def = nil
	for _, g in Items.Gifts do
		if g.Id == raw.GiftId then
			def = g
		end
	end
	if not def then
		return
	end
	local big = def.Cost >= 500
	local icon = UIKit.Image(fxLayer, {
		Image = def.Image,
		Pos = UDim2.fromScale(0.5, 1.05),
		Anchor = Vector2.new(0.5, 0.5),
		Size = UDim2.fromScale(0.12, 0.12),
		Scale = Enum.ScaleType.Fit,
		Fallback = { def.Color },
	})
	UIKit.Aspect(icon, 1)
	TweenService:Create(icon, TweenInfo.new(0.7, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Position = UDim2.fromScale(0.5, 0.45),
		Size = UDim2.fromScale(if big then 0.24 else 0.16, if big then 0.24 else 0.16),
	}):Play()
	local banner = UIKit.Label(fxLayer, {
		Text = ("%s님 > %s님  %s%s!"):format(tostring(raw.Sender or ""), tostring(raw.Target or ""), def.Name, if (tonumber(raw.Count) or 1) > 1 then (" x%d"):format(tonumber(raw.Count) or 1) else ""),
		Pos = UDim2.fromScale(0.5, 0.6),
		Anchor = Vector2.new(0.5, 0.5),
		Size = UDim2.fromScale(0.5, 0.06),
		Color = def.Color,
		Font = UI.FontBlack,
	})
	local s = Instance.new("UIStroke")
	s.Thickness = 3
	s.Parent = banner
	UIKit.PlaySound("Magic")
	task.delay(0.7, function()
		UIKit.Burst(fxLayer, def.Image, if big then 16 else 8, Vector2.new(0.5, 0.45), { def.Color, Color3.new(1, 1, 1) })
		if big then
			UIKit.Burst(fxLayer, "Sparkle", 10, Vector2.new(0.5, 0.45), nil)
		end
	end)
	task.delay(1.8, function()
		local fade = TweenInfo.new(0.5)
		if icon:IsA("ImageLabel") then
			TweenService:Create(icon, fade, { ImageTransparency = 1 }):Play()
		else
			TweenService:Create(icon, fade, { BackgroundTransparency = 1 }):Play()
		end
		TweenService:Create(banner, fade, { TextTransparency = 1 }):Play()
		TweenService:Create(s, fade, { Transparency = 1 }):Play()
		task.delay(0.55, function()
			icon:Destroy()
			banner:Destroy()
		end)
	end)
end

local function build()
	gui = UIKit.Screen("ShopUI", 55, true)
	fxLayer = Instance.new("Frame")
	fxLayer.Name = "GiftFx"
	fxLayer.BackgroundTransparency = 1
	fxLayer.Size = UDim2.fromScale(1, 1)
	fxLayer.Parent = gui

	modal = UIKit.Modal(gui, { Name = "Shop", Title = "상점", Size = UDim2.fromScale(0.62, 0.7), Aspect = 1.6 })
	local body = modal.Body
	walletLabel = UIKit.Label(body, { Text = "", Pos = UDim2.fromScale(0.62, 0), Size = UDim2.fromScale(0.38, 0.07), Align = Enum.TextXAlignment.Right, Color = UI.Gold })
	local tabDefs = { { Id = "Exchange", Text = "충전 / 교환" }, { Id = "Gift", Text = "선물하기" }, { Id = "Items", Text = "방송 아이템" }, { Id = "Robux", Text = "VIP 상점" } }
	for i, t in tabDefs do
		local b = UIKit.Button(body, { Text = t.Text, Pos = UDim2.fromScale((i - 1) * 0.15, 0), Size = UDim2.fromScale(0.14, 0.08), Style = "Ghost" })
		local page = Instance.new("Frame")
		page.Name = t.Id
		page.BackgroundTransparency = 1
		page.Position = UDim2.fromScale(0, 0.1)
		page.Size = UDim2.fromScale(1, 0.8)
		page.Visible = false
		page.Parent = body
		tabs[t.Id] = { Button = b, Page = page }
		local id = t.Id
		b.Activated:Connect(function()
			showTab(id)
		end)
	end
	targetLabel = UIKit.Label(tabs.Gift.Page, { Text = "", Pos = UDim2.fromScale(0.02, 0), Size = UDim2.fromScale(0.96, 0.08), Align = Enum.TextXAlignment.Left, Color = Color3.fromRGB(255, 170, 220) })
	buildExchange(tabs.Exchange.Page)
	buildGift(tabs.Gift.Page)
	buildRobux(tabs.Robux.Page)
	buildItems(tabs.Items.Page)
	messageLabel = UIKit.Label(body, { Text = "", Pos = UDim2.fromScale(0, 0.92), Size = UDim2.fromScale(1, 0.07), Font = UI.FontBody })
end

function ShopUI.Open(tab: string?)
	if not started then
		return
	end
	messageLabel.Text = ""
	if tab == "Gift" then
		GiftUI.Open()
		return
	end
	modal.Open()
	local pick = if tab == "Exchange" or tab == "Robux" or tab == "Items" then tab else currentTab
	showTab(pick)
	if pick == "Robux" then
		task.spawn(function()
			refreshRobux(ClientState.Monetization("Get", nil))
		end)
	end
end

-- 로벅스 구매 연출 (전체 공지 배너): 화면 위쪽 황금 띠 + 반짝이. 카메라 쉐이크는 init.client가 CameraDirector로 따로 건다.
function ShopUI.PlayPremiumFx(raw: any)
	if typeof(raw) ~= "table" or not fxLayer then
		return
	end
	local color = if typeof(raw.Color) == "Color3" then raw.Color else UI.Gold
	local band = UIKit.Panel(fxLayer, { Name = "PremiumBanner", Pos = UDim2.fromScale(0.5, 0.2), Anchor = Vector2.new(0.5, 0.5), Size = UDim2.fromScale(0.56, 0.12), Stroke = color, Dim = 0.15 })
	UIKit.Label(band, { Text = tostring(raw.Title or ""), Anchor = Vector2.new(0.5, 0.5), Pos = UDim2.fromScale(0.5, 0.3), Size = UDim2.fromScale(0.88, 0.32), Font = UI.FontBlack, Color = color })
	UIKit.Label(band, { Text = tostring(raw.Text or ""), Anchor = Vector2.new(0.5, 0.5), Pos = UDim2.fromScale(0.5, 0.68), Size = UDim2.fromScale(0.88, 0.34), Font = UI.FontBlack })
	UIKit.PlaySound("Magic")
	UIKit.Burst(fxLayer, "Sparkle", 24, Vector2.new(0.5, 0.2), { color, Color3.new(1, 1, 1), UI.Lavender })
	UIKit.Burst(fxLayer, "Crown", 6, Vector2.new(0.5, 0.2), { color })
	task.delay(4.5, function()
		band:Destroy()
	end)
	if raw.Buyer == player then
		task.spawn(function()
			if modal.IsOpen() and currentTab == "Robux" then
				refreshRobux(ClientState.Monetization("Get", nil))
			end
		end)
	end
end

function ShopUI.Init()
	if started then
		return
	end
	started = true
	build()
	ClientState.Register("OpenShop", function(tab: any)
		ShopUI.Open(if typeof(tab) == "string" then tab else nil)
	end)
	ClientState.Changed:Connect(function(screen: string)
		if screen ~= "Broadcast" then
			modal.Close()
		end
	end)
	player:GetAttributeChangedSignal(Config.Gacha.TicketAttribute):Connect(function()
		if modal.IsOpen() then
			refreshHeader()
		end
	end)
	ReplicatedStorage:GetAttributeChangedSignal(Config.Broadcast.Attributes.Host):Connect(function()
		if modal.IsOpen() then
			refreshHeader()
		end
	end)
	Remotes.GetEvent(Remotes.Names.GiftFx).OnClientEvent:Connect(playGiftFx)
	-- 선물하기 창이 열려 있으면 좌석 변동을 따라 받는 BJ 칩을 갱신
	task.spawn(function()
		while true do
			task.wait(2)
			if modal.IsOpen() and currentTab == "Gift" then
				refreshGiftTargets()
				refreshGiftTotal()
			end
		end
	end)
end

return ShopUI
