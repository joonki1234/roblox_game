--!strict
-- src/client/AttendanceUI.luau
-- 2단계 접속 보상 모달: 로딩 직후 중앙 팝업으로 일일/누적 출석 보상 카드(코인·시그 뽑기권) + [받기] / [닫기].
--  - 서버 AttendanceService(Remotes.Functions.Attendance)가 출석 판정·지급을 한다.
--  - 닫으면 onClosed 콜백(처음엔 로비 진입). 로비의 [접속 보상 다시보기]로 다시 열 수 있다.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local UIKit = require(script.Parent:WaitForChild("UIKit"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))

local AttendanceUI = {}

local UI = Config.UI
local gui: ScreenGui
local modal: UIKit.Modal
local cardsFrame: Frame
local infoLabel: TextLabel
local milestoneLabel: TextLabel
local claimButton: TextButton
local onClosedCallback: (() -> ())? = nil
local busy = false
local started = false

local function rewardText(reward: any): string
	local parts = { ("코인 %s"):format(UIKit.Comma(reward.Coins or 0)) }
	if (reward.Tickets or 0) > 0 then
		table.insert(parts, ("뽑기권 %d장"):format(reward.Tickets))
	end
	return table.concat(parts, "\n")
end

local function render(data: any)
	for _, child in cardsFrame:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	local days = if typeof(data.Days) == "table" then data.Days else Config.Attendance.Days
	local today = tonumber(data.Day) or 1
	local claimable = data.Claimable == true
	for i, reward in days do
		local done = i < today or (i == today and not claimable)
		local isToday = i == today
		local card = Instance.new("Frame")
		card.Name = "Day" .. i
		card.LayoutOrder = i
		card.BackgroundColor3 = Color3.new(1, 1, 1)
		card.Parent = cardsFrame
		UIKit.Corner(card, 0.12)
		UIKit.Stroke(card, if isToday then UI.Gold else UI.Line, if isToday then 3 else 1.5)
		if i == #days then
			UIKit.Gradient(card, { UI.GoldDeep, UI.Plum }, 90)
		elseif isToday then
			UIKit.Gradient(card, { UI.Violet, UI.Plum }, 90)
		else
			UIKit.Gradient(card, { UI.Card, UI.PanelDark }, 90)
		end
		UIKit.GoldFrame(card, if isToday then 0 else 0.35)
		UIKit.Label(card, { Text = ("%d일차"):format(i), Pos = UDim2.fromScale(0.05, 0.04), Size = UDim2.fromScale(0.9, 0.16), Font = UI.FontBlack, Color = if isToday then UI.Gold else UI.Text })
		local icon = UIKit.Image(card, {
			Image = if (reward.Tickets or 0) > 0 then "Ticket" else "Coin",
			Pos = UDim2.fromScale(0.5, 0.42),
			Anchor = Vector2.new(0.5, 0.5),
			Size = UDim2.fromScale(0.55, 0.36),
			Scale = Enum.ScaleType.Fit,
			Color = if (reward.Tickets or 0) > 0 then UI.Gold else Color3.new(1, 1, 1),
			Fallback = { UI.Gold, UI.GoldDeep },
		})
		UIKit.Aspect(icon, 1)
		UIKit.Label(card, { Text = rewardText(reward), Pos = UDim2.fromScale(0.05, 0.64), Size = UDim2.fromScale(0.9, 0.3), Color = UI.Text, Font = UI.Font })
		if done then
			local check = Instance.new("Frame")
			check.Size = UDim2.fromScale(1, 1)
			check.BackgroundColor3 = UI.PanelDark
			check.BackgroundTransparency = 0.45
			check.ZIndex = 60
			check.Parent = card
			UIKit.Corner(check, 0.12)
			-- UI 키트 초록 체크 (없으면 글자)
			local mark = UIKit.Image(check, { Name = "Check", Image = "IconCheck", Anchor = Vector2.new(0.5, 0.5), Pos = UDim2.fromScale(0.5, 0.42), Size = UDim2.fromScale(0.6, 0.6), Scale = Enum.ScaleType.Fit, Fallback = { UI.Gold } })
			UIKit.Aspect(mark, 1)
			mark.ZIndex = 61
			UIKit.Label(check, { Text = "받음", Pos = UDim2.fromScale(0.1, 0.74), Size = UDim2.fromScale(0.8, 0.2), Color = UI.Gold, Font = UI.FontBlack, Z = 62 })
		elseif isToday then
			local s = Instance.new("UIScale")
			s.Parent = card
			TweenService:Create(s, TweenInfo.new(0.7, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Scale = 1.05 }):Play()
		end
	end

	infoLabel.Text = ("연속 %d일 · 누적 %d일"):format(tonumber(data.Streak) or 0, tonumber(data.Total) or 0)
	local nextMilestone = nil
	for _, m in Config.Attendance.Milestones do
		if m.Total > (tonumber(data.Total) or 0) then
			nextMilestone = m
			break
		end
	end
	milestoneLabel.Text = if nextMilestone
		then ("누적 %d일 보너스 · 코인 %s + 뽑기권 %d"):format(nextMilestone.Total, UIKit.Comma(nextMilestone.Coins), nextMilestone.Tickets)
		else "누적 보너스 전부 달성"
	claimButton.Active = claimable
	claimButton.AutoButtonColor = false
	UIKit.SetText(claimButton, if claimable then "보상 받기" else "수령 완료")
	UIKit.SetStyle(claimButton, if claimable then "Gold" else "Ghost")
end

local function refresh()
	local data = ClientState.Attendance("Get")
	if typeof(data) == "table" and data.Loaded ~= false and data.Days then
		render(data)
	else
		infoLabel.Text = "불러오는 중..."
		task.delay(1, function()
			if modal.IsOpen() then
				refresh()
			end
		end)
	end
end

local function build()
	gui = UIKit.Screen("AttendanceUI", 60, true)
	modal = UIKit.Modal(gui, { Name = "Attendance", Title = "접속 보상", Size = UDim2.fromScale(0.62, 0.62), Aspect = 1.75 })
	local body = modal.Body

	infoLabel = UIKit.Label(body, { Text = "", Pos = UDim2.fromScale(0, 0), Size = UDim2.fromScale(0.7, 0.07), Align = Enum.TextXAlignment.Left, Color = UI.SubText, Font = UI.Font, Z = 55 })
	cardsFrame = Instance.new("Frame")
	cardsFrame.Name = "Cards"
	cardsFrame.BackgroundTransparency = 1
	cardsFrame.Position = UDim2.fromScale(0, 0.1)
	cardsFrame.Size = UDim2.fromScale(1, 0.56)
	cardsFrame.ZIndex = 55
	cardsFrame.Parent = body
	local grid = Instance.new("UIGridLayout")
	grid.CellSize = UDim2.fromScale(0.13, 0.98)
	grid.CellPadding = UDim2.fromScale(0.012, 0)
	grid.HorizontalAlignment = Enum.HorizontalAlignment.Center
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.Parent = cardsFrame

	milestoneLabel = UIKit.Label(body, { Text = "", Pos = UDim2.fromScale(0, 0.7), Size = UDim2.fromScale(1, 0.07), Color = UI.Gold, Font = UI.Font, Z = 55 })

	claimButton = UIKit.Button(body, { Name = "Claim", Text = "보상 받기", Pos = UDim2.fromScale(0.27, 0.82), Size = UDim2.fromScale(0.26, 0.14), Style = "Gold", Icon = "Gift", Z = 56 })
	local closeButton = UIKit.Button(body, { Name = "CloseBottom", Text = "닫기", Pos = UDim2.fromScale(0.57, 0.82), Size = UDim2.fromScale(0.16, 0.14), Style = "Ghost", Z = 56 })
	closeButton.Activated:Connect(modal.Close)

	claimButton.Activated:Connect(function()
		if busy or not claimButton.Active then
			return
		end
		busy = true
		local result = ClientState.Attendance("Claim")
		busy = false
		if typeof(result) ~= "table" then
			return
		end
		if result.Ok then
			UIKit.PlaySound("Reward")
			UIKit.Burst(modal.Panel, "Confetti", 26, Vector2.new(0.5, 0.55), { UI.Gold, UI.Lavender, UI.NeonPurple })
			UIKit.Burst(modal.Panel, "Coin", 10, Vector2.new(0.4, 0.85))
			UIKit.Toast(tostring(result.Message or "보상 획득!"), UI.Gold)
		elseif result.Message then
			UIKit.Toast(tostring(result.Message), UI.Pink)
		end
		if result.Days then
			render(result)
		end
	end)

	modal.Closed.Event:Connect(function()
		local cb = onClosedCallback
		onClosedCallback = nil
		if cb then
			cb()
		end
	end)
end

-- 접속 보상 창 열기. 닫히면 onClosed 호출
function AttendanceUI.Open(onClosed: (() -> ())?)
	if not started then
		started = true
		build()
	end
	onClosedCallback = onClosed
	modal.Open()
	refresh()
end

function AttendanceUI.Init()
	if not started then
		started = true
		build()
	end
	ClientState.Register("OpenAttendance", function()
		AttendanceUI.Open(nil)
	end)
end

return AttendanceUI
