--!strict
-- src/client/PhysiqueUI.luau
-- 로비 [피지컬 강화] 창.
--  - 위: 라인 선택 탭 [남자 BJ · 피지컬 업그레이드] / [여자 BJ · 스타일 업그레이드] + 피지컬 등급 + 코인
--  - 가운데: 트랙 카드 3장 (아이콘·이름·짧은 설명·단계 별 5칸·다음 비용·[강화])
--  - 강화·라인 변경은 서버 PhysiqueService(Remotes.Functions.Physique)가 코인 차감·바디 스케일 반영·저장을 한다.
--    외형이 바뀌면 서버가 PhysiqueStamp Attribute를 올리고, LobbyUI가 쇼케이스를 다시 만든다.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local UIKit = require(script.Parent:WaitForChild("UIKit"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))

local PhysiqueUI = {}

local UI = Config.UI
local PH = Config.Physique

type TrackCard = { Frame: Frame, Pips: { Frame }, Cost: TextLabel, Button: TextButton, Name: TextLabel, Desc: TextLabel, Icon: GuiObject? }

local started = false
local gui: ScreenGui
local modal: UIKit.Modal
local lineTabs: { [string]: TextButton } = {}
local tierBadge: ImageLabel? = nil
local gradeLabel: TextLabel
local coinsLabel: TextLabel
local messageLabel: TextLabel
local cards: { TrackCard } = {}
local currentLine = "Male"
local busy = false

local function render(data: any)
	if typeof(data) ~= "table" or typeof(data.Levels) ~= "table" then
		messageLabel.Text = if typeof(data) == "table" and data.Message then tostring(data.Message) else "불러오는 중..."
		return
	end
	currentLine = if typeof(data.Line) == "string" and PH.Lines[data.Line] then data.Line else currentLine
	local spec = PH.Lines[currentLine]
	for id, tab in lineTabs do
		UIKit.SetSelected(tab, id == currentLine)
	end
	modal.Title.Text = spec.Title
	gradeLabel.Text = ("%s · 총 %d단계"):format(tostring(data.Grade or ""), tonumber(data.Total) or 0)
	if tierBadge then
		tierBadge.Image = UIKit.Asset(Config.PhysiqueTierImage(tonumber(data.Total) or 0))
	end
	coinsLabel.Text = UIKit.Comma(tonumber(data.Coins) or 0)
	if data.Message then
		messageLabel.Text = tostring(data.Message)
		messageLabel.TextColor3 = if data.Ok then UI.Gold else UI.Pink
	else
		messageLabel.Text = ""
	end
	for i, card in cards do
		local track = spec.Tracks[i]
		card.Frame.Visible = track ~= nil
		if track then
			local level = tonumber(data.Levels[track.Id]) or 0
			card.Name.Text = track.Name
			card.Desc.Text = track.Desc
			local icon = card.Icon
			if icon and icon:IsA("ImageLabel") then
				local id = UIKit.Asset(track.Icon)
				if id ~= "" then
					icon.Image = id
				end
			end
			for p, pip in card.Pips do
				pip.BackgroundColor3 = if p <= level then UI.Gold else UI.DeepPurple
				local s = pip:FindFirstChildOfClass("UIStroke")
				if s then
					s.Color = if p <= level then UI.Gold else UI.Line
				end
			end
			if level >= PH.MaxLevel then
				card.Cost.Text = "MAX"
				UIKit.SetText(card.Button, "완성")
				UIKit.SetStyle(card.Button, "Ghost")
				card.Button.Active = false
			else
				card.Cost.Text = UIKit.Comma(PH.Costs[level + 1] or 0)
				UIKit.SetText(card.Button, "강화")
				UIKit.SetStyle(card.Button, "Gold")
				card.Button.Active = true
			end
		end
	end
end

local function request(action: string, arg: any?)
	if busy then
		return
	end
	busy = true
	local result = ClientState.Physique(action, arg)
	busy = false
	render(result)
	if typeof(result) == "table" and result.Ok and action == "Upgrade" then
		UIKit.PlaySound("Magic")
		UIKit.Burst(modal.Panel, "Sparkle", 16, Vector2.new(0.5, 0.6), { UI.Gold, UI.Lavender, Color3.new(1, 1, 1) })
	end
end

local function build()
	gui = UIKit.Screen("PhysiqueUI", 65, true)
	-- 오른쪽에 띄워 가운데 로비 아바타가 보이게 한다 (강화하면 바로 옆에서 커지는 모습이 보인다)
	modal = UIKit.Modal(gui, { Name = "Physique", Title = "피지컬 강화", Size = UDim2.fromScale(0.46, 0.66), Aspect = 1.45, Pos = UDim2.fromScale(0.985, 0.55), Anchor = Vector2.new(1, 0.5), Dim = 0.88 })
	local body = modal.Body

	for i, lineId in PH.LineOrder do
		local spec = PH.Lines[lineId]
		local tab = UIKit.Button(body, {
			Name = "Line_" .. lineId,
			Text = ("%s · %s"):format(spec.Label, spec.Title),
			Pos = UDim2.fromScale((i - 1) * 0.31, 0),
			Size = UDim2.fromScale(0.3, 0.1),
			Style = "Ghost",
			Z = 56,
		})
		lineTabs[lineId] = tab
		tab.Activated:Connect(function()
			request("SetLine", lineId)
		end)
	end
	coinsLabel = UIKit.Chip(body, { Pos = UDim2.fromScale(0.8, 0.01), Size = UDim2.fromScale(0.2, 0.08), Icon = "Coin", Z = 56 })
	-- 피지컬 티어 휘장 (인턴 → 신입 → 선임 → 독수리 → 엠블럼)
	tierBadge = Instance.new("ImageLabel")
	tierBadge.Name = "TierBadge"
	tierBadge.BackgroundTransparency = 1
	tierBadge.Position = UDim2.fromScale(0, 0.115)
	tierBadge.Size = UDim2.fromScale(0.09, 0.09)
	tierBadge.SizeConstraint = Enum.SizeConstraint.RelativeYY
	tierBadge.ScaleType = Enum.ScaleType.Fit
	tierBadge.ZIndex = 56
	tierBadge.Parent = body
	gradeLabel = UIKit.Label(body, { Text = "", Pos = UDim2.fromScale(0.07, 0.13), Size = UDim2.fromScale(0.55, 0.06), Align = Enum.TextXAlignment.Left, Font = UI.FontBlack, Color = UI.Gold, Z = 55 })

	for i = 1, 3 do
		local x = (i - 1) * 0.34
		local card = UIKit.Panel(body, { Name = "Track" .. i, Pos = UDim2.fromScale(x, 0.22), Size = UDim2.fromScale(0.32, 0.66), Z = 55 })
		local icon = UIKit.Image(card, { Image = "StarBurst", Pos = UDim2.fromScale(0.5, 0.17), Anchor = Vector2.new(0.5, 0.5), Size = UDim2.fromScale(0.34, 0.24), Scale = Enum.ScaleType.Fit, Color = UI.Gold:Lerp(Color3.new(1, 1, 1), 0.3), Fallback = { UI.Violet }, Z = 56 })
		UIKit.Aspect(icon, 1)
		local name = UIKit.Label(card, { Text = "", Pos = UDim2.fromScale(0.06, 0.32), Size = UDim2.fromScale(0.88, 0.12), Font = UI.FontBlack, Z = 56 })
		local desc = UIKit.Label(card, { Text = "", Pos = UDim2.fromScale(0.1, 0.45), Size = UDim2.fromScale(0.8, 0.07), Font = UI.FontBody, Color = UI.SubText, Z = 56 })
		local pips: { Frame } = {}
		for p = 1, PH.MaxLevel do
			local pip = Instance.new("Frame")
			pip.AnchorPoint = Vector2.new(0.5, 0.5)
			local step = math.min(0.15, 0.86 / PH.MaxLevel)
			pip.Position = UDim2.fromScale(0.5 + (p - (PH.MaxLevel + 1) / 2) * step, 0.6)
			pip.Size = UDim2.fromScale(step * 0.75, 0.06)
			pip.BackgroundColor3 = UI.DeepPurple
			pip.ZIndex = 57
			pip.Parent = card
			UIKit.Corner(pip, 1)
			UIKit.Stroke(pip, UI.Line, 1.5)
			UIKit.Aspect(pip, 1)
			table.insert(pips, pip)
		end
		local cost = UIKit.Chip(card, { Pos = UDim2.fromScale(0.5, 0.7), Anchor = Vector2.new(0.5, 0), Size = UDim2.fromScale(0.6, 0.09), Icon = "Coin", Z = 57 })
		local button = UIKit.Button(card, { Text = "강화", Pos = UDim2.fromScale(0.5, 0.9), Anchor = Vector2.new(0.5, 0.5), Size = UDim2.fromScale(0.7, 0.12), Style = "Gold", Z = 57 })
		local index = i
		button.Activated:Connect(function()
			if not button.Active then
				return
			end
			local track = PH.Lines[currentLine].Tracks[index]
			if track then
				request("Upgrade", track.Id)
			end
		end)
		table.insert(cards, { Frame = card, Pips = pips, Cost = cost, Button = button, Name = name, Desc = desc, Icon = icon })
	end

	messageLabel = UIKit.Label(body, { Text = "", Pos = UDim2.fromScale(0, 0.91), Size = UDim2.fromScale(1, 0.06), Font = UI.Font, Color = UI.Gold, Z = 55 })
end

function PhysiqueUI.Open()
	modal.Open()
	render(ClientState.Physique("Get", nil))
end

function PhysiqueUI.Init()
	if started then
		return
	end
	started = true
	build()
	ClientState.Register("OpenPhysique", PhysiqueUI.Open)
	ClientState.Changed:Connect(function(screen: string)
		if screen ~= "Lobby" then
			modal.Close()
		end
	end)
end

return PhysiqueUI
