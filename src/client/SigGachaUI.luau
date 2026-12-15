--!strict
-- src/client/SigGachaUI.luau
-- 시그 가챠 · 보유 시그 · 대표 시그 장착 UI (클라이언트 전용, 추첨·차감·장착 판정은 서버 SigGachaService).
--  - 로비 메뉴 [시그 가챠 & 장착] / 방송 HUD 아이콘 -> ClientState.Do("OpenGacha") -> 가운데 패널
--  - 뽑기권(GachaTickets)이 있으면 먼저 쓰고, 없으면 코인으로 뽑는다 (서버 판정)
--  - 패널: 보유 코인, 확률표, 장착 시그와 등급 혜택, [1회 뽑기] / [10회 뽑기], 뽑기 결과 카드, 보유 시그 목록 + [장착]
--  - 요청은 Remotes.Functions.SigGacha(RemoteFunction)로 보내고, 서버가 돌려준 인벤토리 스냅샷으로 화면을 다시 그린다.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local SigCatalog = require(Shared:WaitForChild("SigCatalog"))
local UIKit = require(script.Parent:WaitForChild("UIKit"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))

local SigGachaUI = {}

local Gacha = Config.Gacha
local PANEL = Config.UI.PanelDark
local CARD = Config.UI.Card
local WHITE = Color3.fromRGB(255, 255, 255)

type Snapshot = {
	Ok: boolean,
	Message: string?,
	Results: { { Id: string, New: boolean, Refund: number } }?,
	Inventory: { [string]: number },
	Equipped: string,
	Coins: number,
	Tickets: number,
}

local player = Players.LocalPlayer
local started = false
local gachaRemote: RemoteFunction
local gui: ScreenGui
local panel: Frame
local coinsLabel: TextLabel
local equippedLabel: TextLabel
local perkLabel: TextLabel
local messageLabel: TextLabel
local resultsFrame: Frame
local inventoryList: ScrollingFrame
local roll1Button: TextButton
local roll10Button: TextButton
local busy = false
local lastSnapshot: Snapshot? = nil

local function corner(parent: Instance, scale: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(scale, 0)
	c.Parent = parent
end

local function stroke(parent: Instance, color: Color3, thickness: number)
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
end

local function label(parent: Instance, name: string, text: string, pos: UDim2, size: UDim2, color: Color3): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.Position = pos
	l.Size = size
	l.Font = Config.UI.Font
	l.TextScaled = true
	l.TextColor3 = color
	l.Text = text
	l.Parent = parent
	return l
end

-- 퍼플·골드 장식 프레임 버튼 (UIKit.Button: 보라 석재 + 금빛 테두리 9-slice)
local function button(parent: Instance, name: string, text: string, pos: UDim2, size: UDim2, color: Color3): TextButton
	return UIKit.Button(parent, {
		Name = name,
		Text = text,
		Pos = pos,
		Size = size,
		Color = color,
		Z = if parent:IsA("GuiObject") then parent.ZIndex + 1 else nil,
	})
end

local function gradeColor(grade: string): Color3
	return Gacha.GradeColors[grade] or WHITE
end

local function gradeLabel(grade: string): string
	return Gacha.GradeLabels[grade] or grade
end

local function ratesText(): string
	local total = 0
	for _, rate in Gacha.Rates do
		total += rate.Weight
	end
	local parts: { string } = {}
	for _, rate in Gacha.Rates do
		table.insert(parts, ("%s %.0f%%"):format(gradeLabel(rate.Grade), rate.Weight / total * 100))
	end
	return "확률  " .. table.concat(parts, " · ") .. ("  |  10연차 %s 이상 1장 보장"):format(gradeLabel(Gacha.TenPullGuarantee))
end

local function showMessage(text: string?, isError: boolean)
	messageLabel.Text = text or ""
	messageLabel.TextColor3 = if isError then Color3.fromRGB(255, 110, 110) else Color3.fromRGB(150, 255, 190)
end

-- ============================================================
-- 그리기
-- ============================================================

local function renderEquipped(snapshot: Snapshot)
	local def = SigCatalog.Get(snapshot.Equipped)
	if not def then
		equippedLabel.Text = "대표 시그: 없음"
		perkLabel.Text = ""
		return
	end
	local perk = Config.SigPerks[def.Rarity]
	equippedLabel.Text = ("대표 시그: [%s] %s"):format(gradeLabel(def.Rarity), def.Name)
	equippedLabel.TextColor3 = gradeColor(def.Rarity)
	perkLabel.Text = if perk then "혜택: " .. perk.Summary else ""
end

local function renderInventory(snapshot: Snapshot)
	for _, child in inventoryList:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	local order = 0
	-- 로벅스 전용 프리미엄 시그를 맨 위에, 그다음 높은 등급부터
	local premium = Config.Monetization.PremiumSig
	local groups: { { Grade: string, List: { SigCatalog.SigDef } } } = { { Grade = "Mythic", List = SigCatalog.ListPremium() } }
	for gi = #Config.StageThemes.GradeOrder, 1, -1 do
		local g = Config.StageThemes.GradeOrder[gi]
		table.insert(groups, { Grade = g, List = SigCatalog.ListGachaByRarity(g) })
	end
	for _, group in groups do
		local grade = group.Grade
		for _, def in group.List do
			local count = snapshot.Inventory[def.Id] or 0
			local tint = if def.Premium then premium.Color else gradeColor(grade)
			local tagText = if def.Premium then premium.Label else gradeLabel(grade)
			order += 1
			local row = Instance.new("Frame")
			row.Name = def.Id
			row.LayoutOrder = order
			row.Size = UDim2.new(1, -8, 0, 46)
			row.BackgroundColor3 = CARD
			row.BackgroundTransparency = if count > 0 then 0 else 0.55
			row.Parent = inventoryList
			corner(row, 0.18)
			stroke(row, tint, if def.Id == snapshot.Equipped then 2.5 else 1)

			local nameText = if count > 0 then def.Name else "??? (미보유)"
			local title = label(
				row,
				"Name",
				("[%s] %s%s"):format(tagText, nameText, if count > 1 then (" x%d"):format(count) else ""),
				UDim2.fromScale(0.03, 0.08),
				UDim2.fromScale(0.68, 0.5),
				tint
			)
			title.TextXAlignment = Enum.TextXAlignment.Left
			local desc = label(
				row,
				"Desc",
				if count > 0 then def.Description elseif def.Premium then "로벅스 전용 · [충전/교환 > 로벅스 상점]에서 구매" else "뽑기로 획득할 수 있어요",
				UDim2.fromScale(0.03, 0.56),
				UDim2.fromScale(0.68, 0.36),
				Color3.fromRGB(190, 185, 205)
			)
			desc.Font = Config.UI.FontBody
			desc.TextXAlignment = Enum.TextXAlignment.Left

			if def.Id == snapshot.Equipped then
				local tag = label(row, "Equipped", "장착 중", UDim2.fromScale(0.74, 0.2), UDim2.fromScale(0.23, 0.6), tint)
				tag.Font = Config.UI.FontBlack
			elseif count > 0 then
				local equipButton = button(
					row,
					"Equip",
					"장착",
					UDim2.fromScale(0.74, 0.16),
					UDim2.fromScale(0.23, 0.68),
					Color3.fromRGB(60, 140, 90)
				)
				local sigId = def.Id
				equipButton.Activated:Connect(function()
					SigGachaUI.Request("Equip", sigId)
				end)
			end
		end
	end
end

local function renderResults(snapshot: Snapshot)
	for _, child in resultsFrame:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	local results = snapshot.Results
	if not results then
		return
	end
	for i, result in results do
		local def = SigCatalog.Get(result.Id)
		if def then
			local card = Instance.new("Frame")
			card.Name = "Card" .. i
			card.LayoutOrder = i
			card.BackgroundColor3 = CARD
			card.Parent = resultsFrame
			corner(card, 0.12)
			stroke(card, gradeColor(def.Rarity), if def.Rarity == "Mythic" or def.Rarity == "Epic" then 3 else 1.5)
			local cardScale = Instance.new("UIScale")
			cardScale.Scale = 0
			cardScale.Parent = card

			UIKit.KitFrame(card)
			-- 등급 방패 아이콘 (Common 클로버 · Rare 하트 · Epic 다이아 · Mythic 스페이드)
			local gradeIcon = UIKit.Image(card, { Name = "GradeIcon", Image = UIKit.GradeIcon(if def.Premium then "Premium" else def.Rarity), Anchor = Vector2.new(1, 0), Pos = UDim2.fromScale(0.97, 0.03), Size = UDim2.fromScale(0.3, 0.3), Scale = Enum.ScaleType.Fit, Fallback = { gradeColor(def.Rarity) } })
			UIKit.Aspect(gradeIcon, 1)
			gradeIcon.ZIndex = card.ZIndex + 3
			label(card, "Grade", gradeLabel(def.Rarity), UDim2.fromScale(0.05, 0.04), UDim2.fromScale(0.9, 0.24), gradeColor(def.Rarity))
			local nameLabel = label(card, "Name", def.Name, UDim2.fromScale(0.05, 0.3), UDim2.fromScale(0.9, 0.4), WHITE)
			nameLabel.TextWrapped = true
			local tagText = if result.New then "NEW!" else ("중복 +%d코인"):format(result.Refund)
			local tag = label(
				card,
				"Tag",
				tagText,
				UDim2.fromScale(0.05, 0.74),
				UDim2.fromScale(0.9, 0.2),
				if result.New then Color3.fromRGB(255, 230, 90) else Color3.fromRGB(170, 170, 190)
			)
			tag.Font = Config.UI.FontBody

			-- 한 장씩 뒤집히듯 등장 (신화는 더 크게 튄다)
			local pop = if def.Rarity == "Mythic" then 1.12 else 1
			task.delay((i - 1) * 0.12, function()
				local tween = TweenService:Create(
					cardScale,
					TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
					{ Scale = pop }
				)
				tween:Play()
				if pop > 1 then
					tween.Completed:Once(function()
						TweenService:Create(cardScale, TweenInfo.new(0.2), { Scale = 1 }):Play()
					end)
				end
			end)
		end
	end
end

local function render(snapshot: Snapshot, keepResults: boolean)
	lastSnapshot = snapshot
	coinsLabel.Text = ("%s 코인 · %d장"):format(UIKit.Comma(snapshot.Coins), snapshot.Tickets)
	renderEquipped(snapshot)
	renderInventory(snapshot)
	if not keepResults then
		renderResults(snapshot)
	end
end

local function toSnapshot(raw: any): Snapshot?
	if typeof(raw) ~= "table" or typeof(raw.Inventory) ~= "table" then
		return nil
	end
	return {
		Ok = raw.Ok == true,
		Message = if typeof(raw.Message) == "string" then raw.Message else nil,
		Results = if typeof(raw.Results) == "table" then raw.Results else nil,
		Inventory = raw.Inventory,
		Equipped = tostring(raw.Equipped or ""),
		Coins = tonumber(raw.Coins) or 0,
		Tickets = tonumber(raw.Tickets) or 0,
	}
end

-- ============================================================
-- 패널 만들기
-- ============================================================

local function build()
	gui = Instance.new("ScreenGui")
	gui.Name = "SigGachaUI"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 60 -- 로비(40)·방송 HUD 위에 뜬다
	gui.IgnoreGuiInset = true
	gui.Parent = player:WaitForChild("PlayerGui")

	-- 패널 뒤 어두운 막 (클릭 시 닫힘)
	local shade = Instance.new("TextButton")
	shade.Name = "Shade"
	shade.Text = ""
	shade.AutoButtonColor = false
	shade.Size = UDim2.fromScale(1, 1)
	shade.BackgroundColor3 = Config.UI.PanelDark
	shade.BackgroundTransparency = 0.45
	shade.Visible = false
	shade.Parent = gui
	shade.Activated:Connect(function()
		SigGachaUI.Close()
	end)

	panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.Size = UDim2.fromScale(0.62, 0.8)
	panel.BackgroundColor3 = PANEL
	panel.BackgroundTransparency = 0.05
	panel.Visible = false
	panel.Parent = gui
	-- 보라 석재 + 금빛 장식 테두리 프레임 (이미지가 없으면 단색 패널 + 라벤더 테두리)
	local ornate, fill = UIKit.Ornate(panel, { MaxScale = 0.55, FillTransparency = 0.3 })
	local bgParent: GuiObject = panel
	if ornate and fill then
		panel.BackgroundTransparency = 1
		UIKit.Gradient(fill, { Config.UI.Panel, Config.UI.PanelDark }, 90)
		bgParent = fill
	else
		corner(panel, 0.03)
		stroke(panel, Config.UI.Lavender, 2)
	end
	local bg = UIKit.Image(bgParent, { Name = "Bg", Image = "GachaBackground", Transparency = 0.8, Color = Config.UI.Lavender, Fallback = { PANEL } })
	UIKit.Corner(bg, 0.03)
	panel:GetPropertyChangedSignal("Visible"):Connect(function()
		shade.Visible = panel.Visible
	end)
	local aspect = Instance.new("UIAspectRatioConstraint")
	aspect.AspectRatio = 1.35
	aspect.Parent = panel

	label(panel, "Title", "시그 뽑기", UDim2.fromScale(0.06, 0.03), UDim2.fromScale(0.44, 0.065), Config.UI.Gold).TextXAlignment =
		Enum.TextXAlignment.Left
	coinsLabel = label(panel, "Coins", "0 코인", UDim2.fromScale(0.5, 0.035), UDim2.fromScale(0.36, 0.05), WHITE)
	coinsLabel.TextXAlignment = Enum.TextXAlignment.Right
	local close = button(panel, "Close", "", UDim2.fromScale(0.88, 0.025), UDim2.fromScale(0.07, 0.07), Config.UI.Plum)
	UIKit.Aspect(close, 1)
	UIKit.SetStyle(close, "Danger")
	UIKit.CloseIcon(close)
	close.Activated:Connect(function()
		SigGachaUI.Close()
	end)

	local rates = label(panel, "Rates", ratesText(), UDim2.fromScale(0.03, 0.09), UDim2.fromScale(0.94, 0.035), Color3.fromRGB(190, 185, 210))
	rates.Font = Config.UI.FontBody

	equippedLabel = label(panel, "Equipped", "대표 시그: -", UDim2.fromScale(0.03, 0.135), UDim2.fromScale(0.94, 0.05), WHITE)
	equippedLabel.TextXAlignment = Enum.TextXAlignment.Left
	perkLabel = label(panel, "Perk", "", UDim2.fromScale(0.03, 0.185), UDim2.fromScale(0.94, 0.04), Color3.fromRGB(150, 255, 190))
	perkLabel.Font = Config.UI.FontBody
	perkLabel.TextXAlignment = Enum.TextXAlignment.Left

	roll1Button = button(
		panel,
		"Roll1",
		("1회 뽑기 (1장 또는 %d코인)"):format(Gacha.SingleCost),
		UDim2.fromScale(0.03, 0.24),
		UDim2.fromScale(0.45, 0.08),
		Color3.fromRGB(70, 110, 220)
	)
	roll10Button = button(
		panel,
		"Roll10",
		("10회 뽑기 (10장 또는 %d코인)"):format(Gacha.TenCost),
		UDim2.fromScale(0.52, 0.24),
		UDim2.fromScale(0.45, 0.08),
		Color3.fromRGB(200, 70, 170)
	)
	UIKit.SetStyle(roll10Button, "Gold")
	roll1Button.Activated:Connect(function()
		SigGachaUI.Request("Roll1", nil)
	end)
	roll10Button.Activated:Connect(function()
		SigGachaUI.Request("Roll10", nil)
	end)

	messageLabel = label(panel, "Message", "", UDim2.fromScale(0.03, 0.33), UDim2.fromScale(0.94, 0.04), WHITE)
	messageLabel.Font = Config.UI.FontBody

	-- 뽑기 결과 (5 x 2 카드)
	resultsFrame = Instance.new("Frame")
	resultsFrame.Name = "Results"
	resultsFrame.BackgroundTransparency = 1
	resultsFrame.Position = UDim2.fromScale(0.03, 0.38)
	resultsFrame.Size = UDim2.fromScale(0.94, 0.25)
	resultsFrame.Parent = panel
	local grid = Instance.new("UIGridLayout")
	grid.CellSize = UDim2.fromScale(0.185, 0.46)
	grid.CellPadding = UDim2.fromScale(0.015, 0.06)
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.HorizontalAlignment = Enum.HorizontalAlignment.Center
	grid.Parent = resultsFrame

	label(panel, "InvTitle", "보유 시그", UDim2.fromScale(0.03, 0.645), UDim2.fromScale(0.94, 0.04), Color3.fromRGB(255, 220, 90)).TextXAlignment =
		Enum.TextXAlignment.Left

	inventoryList = Instance.new("ScrollingFrame")
	inventoryList.Name = "Inventory"
	inventoryList.Position = UDim2.fromScale(0.03, 0.69)
	inventoryList.Size = UDim2.fromScale(0.94, 0.29)
	inventoryList.BackgroundColor3 = Config.UI.DeepPurple
	inventoryList.BackgroundTransparency = 0.3
	inventoryList.ScrollBarThickness = 6
	inventoryList.AutomaticCanvasSize = Enum.AutomaticSize.Y
	inventoryList.CanvasSize = UDim2.fromScale(0, 0)
	inventoryList.Parent = panel
	corner(inventoryList, 0.04)
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 5)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.Parent = inventoryList
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 4)
	pad.PaddingBottom = UDim.new(0, 4)
	pad.Parent = inventoryList
end

-- ============================================================
-- Public API
-- ============================================================

function SigGachaUI.Open()
	if not panel then
		return
	end
	if not panel.Visible then
		UIKit.PlaySound("PanelOpen")
	end
	panel.Visible = true
	SigGachaUI.Request("Get", nil)
end

function SigGachaUI.Close()
	if panel and panel.Visible then
		UIKit.PlaySound("PanelClose")
		panel.Visible = false
	end
end

-- 뽑기 결과 등급에 맞춘 효과음·화면 효과 (드럼롤 -> 리빌)
local function playRevealFx(snapshot: Snapshot)
	local results = snapshot.Results
	if not results then
		return
	end
	local best = "Common"
	local order = { Common = 1, Rare = 2, Epic = 3, Mythic = 4 }
	for _, r in results do
		local def = SigCatalog.Get(r.Id)
		if def and (order[def.Rarity] or 0) > (order[best] or 0) then
			best = def.Rarity
		end
	end
	UIKit.StopSound("DrumRoll")
	if best == "Mythic" then
		UIKit.PlaySound("MythicReveal")
		UIKit.Burst(panel, "Firework", 18, Vector2.new(0.5, 0.5), { Color3.fromRGB(255, 80, 200), Color3.fromRGB(255, 220, 90), Color3.fromRGB(120, 220, 255) })
	elseif best == "Epic" then
		UIKit.PlaySound("Reveal")
		UIKit.Burst(panel, "StarBurst", 12, Vector2.new(0.5, 0.5), { Color3.fromRGB(190, 110, 255), Color3.fromRGB(255, 220, 90) })
	else
		UIKit.PlaySound("Reveal")
		UIKit.Burst(panel, "Sparkle", 8, Vector2.new(0.5, 0.5), nil)
	end
end

-- 서버에 요청하고 결과로 화면을 갱신한다.
function SigGachaUI.Request(action: string, sigId: string?)
	if busy then
		return
	end
	busy = true
	roll1Button.AutoButtonColor = false
	roll10Button.AutoButtonColor = false
	local isRollAction = action == "Roll1" or action == "Roll10" or action == "RollAtLeast"
	if isRollAction then
		UIKit.PlaySound("DrumRoll")
	end
	task.spawn(function()
		local ok, raw = pcall(function()
			return gachaRemote:InvokeServer(action, sigId)
		end)
		busy = false
		roll1Button.AutoButtonColor = false
		roll10Button.AutoButtonColor = false
		if not ok then
			UIKit.StopSound("DrumRoll")
			showMessage("서버 응답이 없어요. 잠시 후 다시 시도해 주세요.", true)
			return
		end
		local snapshot = toSnapshot(raw)
		if not snapshot then
			UIKit.StopSound("DrumRoll")
			showMessage(if typeof(raw) == "table" and typeof(raw.Message) == "string" then raw.Message else "요청 실패", true)
			return
		end
		local isRoll = action == "Roll1" or action == "Roll10" or action == "RollAtLeast"
		-- 장착/조회는 직전 뽑기 결과 카드를 유지한다
		render(snapshot, not (isRoll and snapshot.Ok))
		if isRoll then
			if snapshot.Ok then
				playRevealFx(snapshot)
			else
				UIKit.StopSound("DrumRoll")
			end
		end
		if snapshot.Message then
			showMessage(snapshot.Message, not snapshot.Ok)
		elseif isRoll and snapshot.Ok then
			showMessage(("%d장 획득!"):format(if snapshot.Results then #snapshot.Results else 0), false)
		elseif action == "Get" then
			showMessage("", false)
		end
	end)
end

function SigGachaUI.Init()
	if started then
		return
	end
	started = true
	gachaRemote = Remotes.GetFunction(Remotes.Functions.SigGacha)
	build()
	ClientState.Register("OpenGacha", SigGachaUI.Open)
	-- 상점 [충전/교환]의 등급 확정 뽑기: 가챠 창을 열고 결과 연출까지 여기서 재생
	ClientState.Register("GachaRollAtLeast", function(rollId: any)
		if typeof(rollId) ~= "string" then
			return
		end
		SigGachaUI.Open()
		task.spawn(function()
			local started = os.clock()
			while busy and os.clock() - started < 5 do
				task.wait(0.1) -- 창을 열며 보낸 조회 요청이 끝날 때까지
			end
			SigGachaUI.Request("RollAtLeast", rollId)
		end)
	end)
	ClientState.Changed:Connect(function()
		SigGachaUI.Close()
	end)

	-- 코인이 바뀌면 열린 패널의 잔액도 갱신
	task.spawn(function()
		local stats = player:WaitForChild("leaderstats", 30)
		local coins = stats and stats:WaitForChild(Config.Economy.CoinStatName, 30)
		if coins and coins:IsA("NumberValue") then
			coins.Changed:Connect(function(value: number)
				local snap = lastSnapshot
				if snap then
					snap.Coins = value
				end
				coinsLabel.Text = ("%s 코인 · %d장"):format(UIKit.Comma(value), if snap then snap.Tickets else 0)
			end)
		end
	end)
end

return SigGachaUI
