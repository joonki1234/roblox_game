--!strict
-- src/client/ShopUI.luau
-- 방송 HUD 하단 [충전/교환 하기] · [선물하기] 패널 + 선물 연출.
--  - 충전/교환: 코인 -> 시그 뽑기권 교환
--  - VIP 상점(로벅스): 대표석 즉시 착석 · 로벅스 전용 프리미엄 시그 · FD 한정 치장 (Config.Monetization.Products)
--      MarketplaceService:PromptProductPurchase로 Roblox 구매창을 띄우고, 지급은 서버 MonetizationService.ProcessReceipt.
--      ProductId가 0(자리표시)이면 Studio에서만 "테스트 지급" 버튼으로 같은 서버 지급 경로를 실행한다.
--  - 선물하기: 지금 무대 주인공(시그 퍼포머, 없으면 대표석 주인)에게 하트·풍선 다발·불꽃놀이·왕관
--      코인을 쓰고 스튜디오 텐션·시그 하이프·내 기여도가 오른다. 별풍선은 옮기지 않는다 (별풍선은 시스템 후원만)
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

local function wallet(): (number, number)
	local stats = player:FindFirstChild("leaderstats")
	local coins = stats and stats:FindFirstChild(Config.Economy.CoinStatName)
	local tickets = player:GetAttribute(Config.Gacha.TicketAttribute)
	return if coins and coins:IsA("NumberValue") then coins.Value else 0, if typeof(tickets) == "number" then tickets else 0
end

local function refreshHeader()
	local coins, tickets = wallet()
	walletLabel.Text = ("%s 코인   뽑기권 %d장"):format(UIKit.Comma(coins), tickets)
	local host = ReplicatedStorage:GetAttribute(Config.Broadcast.Attributes.Host)
	targetLabel.Text = if typeof(host) == "string" and host ~= ""
		then ("선물 받을 무대 주인공: %s"):format(host)
		else "지금 무대 주인공이 없어요 (시그 턴·대표석 착석 시 선물 가능)"
end

local function showTab(id: string)
	currentTab = id
	for tabId, t in tabs do
		t.Page.Visible = tabId == id
		UIKit.SetSelected(t.Button, tabId == id)
	end
	targetLabel.Visible = id == "Gift"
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
		local b = productCard(list, order, "StarBurst", color, roll.Label, ("%s 코인 · 1장"):format(UIKit.Comma(roll.Coins)), "뽑기")
		local id = roll.Id
		b.Activated:Connect(function()
			modal.Close()
			ClientState.Do("GachaRollAtLeast", id)
		end)
	end
	UIKit.Label(page, {
		Text = "코인은 천천히 모여요(접속·채팅·시그 턴·출석). 뽑기권은 [시그 가챠]에서 코인보다 먼저 사용돼요.",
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

local function buildGift(page: Frame)
	for i, g in Items.Gifts do
		local card = UIKit.Panel(page, { Pos = UDim2.fromScale((i - 1) * 0.25 + 0.005, 0.1), Size = UDim2.fromScale(0.24, 0.72), Stroke = g.Color, Dim = 0.2 })
		local icon = UIKit.Image(card, { Image = g.Image, Pos = UDim2.fromScale(0.5, 0.26), Anchor = Vector2.new(0.5, 0.5), Size = UDim2.fromScale(0.62, 0.38), Scale = Enum.ScaleType.Fit, Fallback = { g.Color } })
		UIKit.Aspect(icon, 1)
		UIKit.Label(card, { Text = g.Name, Pos = UDim2.fromScale(0.05, 0.48), Size = UDim2.fromScale(0.9, 0.11), Font = UI.FontBlack, Color = g.Color })
		UIKit.Label(card, { Text = ("텐션 +%d · 기여도 +%d"):format(g.Tension, g.Contribution), Pos = UDim2.fromScale(0.05, 0.6), Size = UDim2.fromScale(0.9, 0.09), Color = UI.SubText, Font = UI.FontBody })
		local b = UIKit.Button(card, { Text = ("%s코인"):format(UIKit.Comma(g.Cost)), Pos = UDim2.fromScale(0.5, 0.85), Anchor = Vector2.new(0.5, 0.5), Size = UDim2.fromScale(0.8, 0.15), Color = g.Color, Icon = "Coin", Skin = "Aggro" })
		local id = g.Id
		b.Activated:Connect(function()
			handle(ClientState.Item("Gift", id))
		end)
	end
	UIKit.Label(page, {
		Text = "선물은 무대 분위기(텐션)와 시그 하이프를 올려 시청자 AI 별풍선을 더 불러와요. (별풍선을 직접 주고받지는 않아요)",
		Pos = UDim2.fromScale(0.02, 0.85),
		Size = UDim2.fromScale(0.96, 0.13),
		Color = UI.SubText,
		Font = UI.FontBody,
	})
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
		Text = ("%s님 > %s님  %s!"):format(tostring(raw.Sender or ""), tostring(raw.Target or ""), def.Name),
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
	modal.Open()
	local pick = if tab == "Gift" or tab == "Exchange" or tab == "Robux" or tab == "Items" then tab else currentTab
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
end

return ShopUI
