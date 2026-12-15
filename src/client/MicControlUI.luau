--!strict
-- src/client/MicControlUI.luau
-- 대표 전용 마이크 관리 패널 + 음소거 알림 (클라이언트 전용, 요청만 보내고 판정은 서버 MicService가 한다).
--  - 대표(Player Attribute IsCEO)에게만 왼쪽 아래 [🎤 마이크 관리] 버튼이 보인다.
--  - 패널: 좌석별 착석자·직급·마이크 상태(ON 민트 / OFF 빨강) 토글 + 전체 음소거 / 전체 해제
--  - 내 마이크가 꺼지면 "대표에 의해 마이크가 음소거되었습니다" 알림 + 음소거 배지. 음소거 중 채팅을 보내려 해도 같은 알림.
-- 좌석 상태는 ReplicatedStorage.MicBoard(좌석별 Configuration Attribute)를 읽는다.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextChatService = game:GetService("TextChatService")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local Remotes = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Remotes"))
local UIKit = require(script.Parent:WaitForChild("UIKit"))

local MicControlUI = {}

local Mic = Config.Mic
local player = Players.LocalPlayer
local PANEL = Color3.fromRGB(18, 12, 28)

type Row = {
	Frame: Frame,
	Seat: TextLabel,
	Name: TextLabel,
	Button: TextButton,
	State: Configuration,
}

local started = false
local controlRemote: RemoteEvent
local gui: ScreenGui
local openButton: TextButton
local panel: Frame
local list: ScrollingFrame
local toast: TextLabel
local badge: TextLabel
local rows: { [Configuration]: Row } = {}
local toastToken = 0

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

-- 퍼플·골드 장식 프레임 버튼 (UIKit.Button). 글자는 UIKit.SetText, 색은 UIKit.SetStyle로 바꾼다.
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

local function text(parent: Instance, name: string, pos: UDim2, size: UDim2, font: Enum.Font, color: Color3): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.Position = pos
	l.Size = size
	l.Font = font
	l.TextScaled = true
	l.TextColor3 = color
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.Text = ""
	l.Parent = parent
	return l
end

-- ============================================================
-- 알림
-- ============================================================

local function showToast(message: string, color: Color3)
	toastToken += 1
	local token = toastToken
	toast.Text = message
	toast.TextColor3 = color
	toast.Visible = true
	toast.TextTransparency = 0
	toast.BackgroundTransparency = 0.15
	task.delay(2.8, function()
		if token ~= toastToken then
			return
		end
		local info = TweenInfo.new(0.5)
		TweenService:Create(toast, info, { TextTransparency = 1, BackgroundTransparency = 1 }):Play()
		task.delay(0.55, function()
			if token == toastToken then
				toast.Visible = false
			end
		end)
	end)
end

local function isMuted(): boolean
	return player:GetAttribute(Mic.MutedAttribute) == true
end

local function refreshSelfState()
	badge.Visible = isMuted()
	local ceo = player:GetAttribute(Mic.CeoAttribute) == true
	openButton.Visible = ceo
	if not ceo then
		panel.Visible = false
	end
end

-- ============================================================
-- 대표 패널
-- ============================================================

local function refreshRow(row: Row)
	local state = row.State
	local label = state:GetAttribute("Label")
	local ownerName = state:GetAttribute("OwnerName")
	local tier = state:GetAttribute("Tier")
	local muted = state:GetAttribute("Muted") == true
	local ceo = state:GetAttribute("IsCEO") == true
	local occupied = typeof(ownerName) == "string" and ownerName ~= ""

	row.Frame.LayoutOrder = (state:GetAttribute("Order") :: number?) or 0
	row.Seat.Text = if typeof(label) == "string" then label else state.Name
	if occupied then
		row.Name.Text = ("%s · %s"):format(if typeof(tier) == "string" and tier ~= "" then tier else "-", ownerName :: string)
	else
		row.Name.Text = "(빈 자리)"
	end

	if not occupied then
		UIKit.SetText(row.Button, "-")
		UIKit.SetStyle(row.Button, "Ghost")
		row.Button.Active = false
	elseif ceo then
		UIKit.SetText(row.Button, "대표")
		UIKit.SetStyle(row.Button, "Gold")
		row.Button.Active = false
	elseif muted then
		UIKit.SetText(row.Button, "OFF")
		UIKit.SetStyle(row.Button, "Danger")
		row.Button.Active = true
	else
		UIKit.SetText(row.Button, "ON")
		UIKit.SetStyle(row.Button, "Primary")
		row.Button.Active = true
	end
end

local function addRow(state: Instance)
	if not state:IsA("Configuration") or rows[state] then
		return
	end
	local frame = Instance.new("Frame")
	frame.Name = state.Name
	frame.Size = UDim2.new(1, -8, 0, 34)
	frame.BackgroundColor3 = Color3.new(1, 1, 1)
	frame.BackgroundTransparency = 0.2
	frame.Parent = list
	corner(frame, 0.25)
	UIKit.Gradient(frame, { Config.UI.Plum, Config.UI.DeepPurple }, 90)
	UIKit.Stroke(frame, Config.UI.Gold, 1, 0.6)

	local seat = text(frame, "Seat", UDim2.fromScale(0.03, 0.15), UDim2.fromScale(0.24, 0.7), Config.UI.Font, Color3.fromRGB(255, 205, 70))
	local name = text(frame, "Owner", UDim2.fromScale(0.28, 0.15), UDim2.fromScale(0.44, 0.7), Config.UI.FontBody, Color3.new(1, 1, 1))
	local toggle = button(frame, "Toggle", "", UDim2.fromScale(0.74, 0.12), UDim2.fromScale(0.24, 0.76), Color3.fromRGB(60, 60, 70))

	local row: Row = { Frame = frame, Seat = seat, Name = name, Button = toggle, State = state }
	rows[state] = row
	toggle.Activated:Connect(function()
		if toggle.Active then
			controlRemote:FireServer("Toggle", state.Name)
		end
	end)
	state.AttributeChanged:Connect(function()
		refreshRow(row)
	end)
	refreshRow(row)
end

local function build()
	gui = Instance.new("ScreenGui")
	gui.Name = "MicControl"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = player:WaitForChild("PlayerGui")

	openButton = button(gui, "OpenMicPanel", "마이크 관리", UDim2.fromScale(0.01, 0.53), UDim2.fromScale(0.11, 0.05), Color3.fromRGB(120, 60, 180))
	openButton.Visible = false
	UIKit.SetStyle(openButton, "Gold")

	panel = Instance.new("Frame")
	panel.Name = "MicPanel"
	panel.Position = UDim2.fromScale(0.13, 0.16) -- 방송 HUD 카메라 버튼 열 오른쪽
	panel.Size = UDim2.fromScale(0.24, 0.46)
	panel.BackgroundColor3 = PANEL
	panel.BackgroundTransparency = 0.08
	panel.Visible = false
	panel.Parent = gui
	-- 보라 석재 + 금빛 장식 테두리 (이미지가 없으면 단색 + 금테)
	local ornate, fill = UIKit.Ornate(panel, { MaxScale = 0.45, FillTransparency = 0.25 })
	if ornate and fill then
		panel.BackgroundTransparency = 1
		UIKit.Gradient(fill, { Config.UI.Panel, Config.UI.PanelDark }, 90)
	else
		corner(panel, 0.05)
		stroke(panel, Color3.fromRGB(255, 205, 70), 2)
	end

	local title = text(panel, "Title", UDim2.fromScale(0.05, 0.02), UDim2.fromScale(0.9, 0.08), Config.UI.FontBlack, Color3.fromRGB(255, 205, 70))
	title.Text = "대표 마이크 관리"
	title.TextXAlignment = Enum.TextXAlignment.Center

	list = Instance.new("ScrollingFrame")
	list.Name = "Seats"
	list.Position = UDim2.fromScale(0.04, 0.12)
	list.Size = UDim2.fromScale(0.92, 0.7)
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.ScrollBarThickness = 5
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.CanvasSize = UDim2.new()
	list.Parent = panel
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 4)
	layout.Parent = list

	local muteAll = button(panel, "MuteAll", "전체 음소거", UDim2.fromScale(0.06, 0.84), UDim2.fromScale(0.42, 0.11), Mic.MutedColor)
	UIKit.SetStyle(muteAll, "Danger")
	local unmuteAll = button(panel, "UnmuteAll", "전체 해제", UDim2.fromScale(0.52, 0.84), UDim2.fromScale(0.42, 0.11), Mic.OnColor)
	muteAll.Activated:Connect(function()
		controlRemote:FireServer("MuteAll")
	end)
	unmuteAll.Activated:Connect(function()
		controlRemote:FireServer("UnmuteAll")
	end)
	openButton.Activated:Connect(function()
		panel.Visible = not panel.Visible
	end)

	-- 음소거 알림 & 배지
	toast = Instance.new("TextLabel")
	toast.Name = "MuteToast"
	toast.AnchorPoint = Vector2.new(0.5, 0.5)
	toast.Position = UDim2.fromScale(0.5, 0.8)
	toast.Size = UDim2.fromScale(0.42, 0.06)
	toast.BackgroundColor3 = Color3.fromRGB(40, 8, 14)
	toast.Font = Config.UI.FontBlack
	toast.TextScaled = true
	toast.Visible = false
	toast.Parent = gui
	corner(toast, 0.3)

	badge = Instance.new("TextLabel")
	badge.Name = "MutedBadge"
	badge.AnchorPoint = Vector2.new(0.5, 1)
	badge.Position = UDim2.fromScale(0.5, 0.78) -- 하단 방송 버튼 줄 위
	badge.Size = UDim2.fromScale(0.2, 0.04)
	badge.BackgroundColor3 = Mic.MutedColor:Lerp(Color3.new(0, 0, 0), 0.35)
	badge.Font = Config.UI.Font
	badge.TextScaled = true
	badge.TextColor3 = Color3.new(1, 1, 1)
	badge.Text = "대표가 마이크를 껐어요"
	badge.Visible = false
	badge.Parent = gui
	corner(badge, 0.3)
end

function MicControlUI.Init()
	if started then
		return
	end
	started = true
	controlRemote = Remotes.GetEvent(Remotes.Names.MicControl)
	build()

	local board = ReplicatedStorage:WaitForChild(Mic.StateFolderName, 30)
	if board then
		for _, child in board:GetChildren() do
			addRow(child)
		end
		board.ChildAdded:Connect(addRow)
		board.ChildRemoved:Connect(function(child)
			local row = rows[child :: any]
			if row then
				row.Frame:Destroy()
				rows[child :: any] = nil
			end
		end)
	else
		warn("[MicControlUI] MicBoard 상태 폴더를 찾지 못했습니다.")
	end

	player:GetAttributeChangedSignal(Mic.MutedAttribute):Connect(function()
		if isMuted() then
			showToast(Mic.MuteNotice, Color3.fromRGB(255, 120, 120))
		end
		refreshSelfState()
	end)
	player:GetAttributeChangedSignal(Mic.CeoAttribute):Connect(refreshSelfState)
	refreshSelfState()

	-- 음소거 중 채팅을 보내려 하면 다시 알려 준다 (전송·말풍선은 서버가 TextSource.CanSend로 막는다)
	TextChatService.SendingMessage:Connect(function()
		if isMuted() then
			showToast(Mic.MuteNotice, Color3.fromRGB(255, 120, 120))
		end
	end)
end

return MicControlUI
