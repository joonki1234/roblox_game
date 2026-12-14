--!strict
-- src/client/RoleSelectUI.luau
-- 역할 변경 좌석 배치도 모달 + 참가 대기 좌석 제안 팝업.
--  - 최상단 황금색 [대표석] + 좌우 대칭 계단형 01~05(블루팀) / 06~10(레드팀) 좌석 버튼(착석자 닉네임·채널 점 표시)
--  - 빈 좌석 클릭 = 즉시 착석(플레이어 전환), 점유된 대표석 클릭 = 대표석 도전
--  - 하단 초록 [빠른 출연 신청 (첫 빈 좌석)] + [시청자로 관전하기] + [참가 대기]/[대기 취소] (현재 대기 N번째)
--  - 상단 채널 칩(혼성 / 남자 플레이어 / 여자 플레이어): 내 채널 전환. 다른 채널 출연자는 흐리게 표시(출연진 필터)
-- 좌석 현황은 ReplicatedStorage.SeatBoard(서버 SeatService)를 읽고, 요청은 ClientState.Seat(SeatRequest)로 보낸다.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local UIKit = require(script.Parent:WaitForChild("UIKit"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))

local RoleSelectUI = {}

local UI = Config.UI
local Seats = Config.Seats
local player = Players.LocalPlayer

type SeatButton = { Button: TextButton, Number: number, NumLabel: TextLabel, NameLabel: TextLabel, Dot: Frame, Stroke: UIStroke }

local started = false
local gui: ScreenGui
local modal: UIKit.Modal
local roleLabel: TextLabel
local queueButton: TextButton
local queueLabel: TextLabel
local channelButtons: { [string]: TextButton } = {}
local seatButtons: { [number]: SeatButton } = {}
local board: Folder? = nil
local busy = false

-- 제안 팝업
local offerFrame: Frame
local offerText: TextLabel
local offerToken = 0

-- 좌석 버튼 배치 (Scale, 버튼 중심). 레퍼런스처럼 대표석 아래로 V자 계단
local SEAT_POS: { [number]: Vector2 } = {
	[5] = Vector2.new(0.42, 0.31),
	[6] = Vector2.new(0.58, 0.31),
	[4] = Vector2.new(0.335, 0.43),
	[7] = Vector2.new(0.665, 0.43),
	[3] = Vector2.new(0.25, 0.55),
	[8] = Vector2.new(0.75, 0.55),
	[2] = Vector2.new(0.165, 0.67),
	[9] = Vector2.new(0.835, 0.67),
	[1] = Vector2.new(0.08, 0.79),
	[10] = Vector2.new(0.92, 0.79),
}

local function teamOf(number: number): string
	if number == 0 then
		return "Throne"
	end
	return if number <= Seats.WingSeatCount then "Blue" else "Red"
end

local function showMessage(result: any)
	if typeof(result) == "table" and typeof(result.Message) == "string" then
		UIKit.Toast(result.Message, if result.Ok then Color3.fromRGB(130, 255, 180) else UI.Pink)
	end
end

local function request(action: string, arg: any?): any
	if busy then
		return nil
	end
	busy = true
	local result = ClientState.Seat(action, arg)
	busy = false
	showMessage(result)
	return result
end

-- ============================================================
-- 그리기
-- ============================================================

local function seatValue(number: number): ObjectValue?
	local folder = board
	if not folder then
		return nil
	end
	local v = folder:FindFirstChild(("%02d"):format(number))
	return if v and v:IsA("ObjectValue") then v else nil
end

local function refreshSeat(sb: SeatButton)
	local value = seatValue(sb.Number)
	local owner = if value and value.Value and value.Value:IsA("Player") then value.Value :: Player else nil
	local away = value and value:GetAttribute("Away") == true
	local reservedFor = value and value:GetAttribute("ReservedFor") or 0
	local team = teamOf(sb.Number)
	local isThrone = sb.Number == 0
	local base = if isThrone then Color3.fromRGB(200, 150, 60) elseif team == "Blue" then Color3.fromRGB(45, 55, 110) else Color3.fromRGB(110, 40, 65)

	if owner then
		sb.NameLabel.Text = owner.DisplayName .. (if away then " · 시그 중" else "")
		local spec = ClientState.ChannelSpec(ClientState.GetChannel(owner))
		sb.Dot.Visible = true
		sb.Dot.BackgroundColor3 = spec.Color
		local filtered = ClientState.CastFilter ~= "All" and ClientState.GetChannel(owner) ~= ClientState.CastFilter
		UIKit.SetColor(sb.Button, if filtered then base:Lerp(Color3.new(0, 0, 0), 0.6) else base)
	else
		sb.Dot.Visible = false
		if reservedFor == player.UserId then
			sb.NameLabel.Text = "내 예약석!"
		elseif reservedFor ~= 0 then
			sb.NameLabel.Text = "대기자 예약"
		else
			sb.NameLabel.Text = if isThrone then "비어 있음 · 착석" else "빈 좌석"
		end
		UIKit.SetColor(sb.Button, if isThrone then base else Color3.fromRGB(34, 28, 46))
	end
	if isThrone then
		sb.NumLabel.Text = "👑 대표석"
	end
	local mine = owner == player
	sb.Stroke.Color = if mine then UI.Gold elseif reservedFor == player.UserId then Color3.fromRGB(120, 255, 170) else Color3.fromRGB(120, 90, 170)
	sb.Stroke.Thickness = if mine or reservedFor == player.UserId then 3 else 1.5
end

local function refreshAll()
	for _, sb in seatButtons do
		refreshSeat(sb)
	end
	local role = ClientState.GetRole()
	roleLabel.Text = ("현재 역할: %s"):format(if role == "Player" then Config.Role.PlayerLabel .. " (BJ)" else Config.Role.ViewerLabel)
	local queuePos = player:GetAttribute(Config.Role.QueueAttribute)
	local q = if typeof(queuePos) == "number" then queuePos else 0
	if q > 0 then
		queueLabel.Text = ("현재 대기 %d번째"):format(q)
		UIKit.SetText(queueButton, "대기 취소")
		UIKit.SetColor(queueButton, Color3.fromRGB(150, 90, 110))
	else
		queueLabel.Text = if role == "Player" then "출연 중이에요" else "좌석이 꽉 차면 순번을 잡아 두세요"
		UIKit.SetText(queueButton, "참가 대기")
		UIKit.SetColor(queueButton, Color3.fromRGB(90, 110, 210))
	end
	local mine = ClientState.GetChannel()
	for id, b in channelButtons do
		local spec = ClientState.ChannelSpec(id)
		UIKit.SetColor(b, if id == mine then spec.Color else Color3.fromRGB(50, 40, 70))
	end
end

local function makeSeatButton(parent: Instance, number: number, pos: Vector2, size: Vector2): SeatButton
	local isThrone = number == 0
	local b = UIKit.Button(parent, {
		Name = ("Seat%02d"):format(number),
		Text = "",
		Pos = UDim2.fromScale(pos.X, pos.Y),
		Anchor = Vector2.new(0.5, 0.5),
		Size = UDim2.fromScale(size.X, size.Y),
		Color = if isThrone then Color3.fromRGB(200, 150, 60) else Color3.fromRGB(34, 28, 46),
		Z = 56,
	})
	local stroke = b:FindFirstChildOfClass("UIStroke") :: UIStroke
	local num = UIKit.Label(b, { Name = "Num", Text = ("%02d"):format(number), Pos = UDim2.fromScale(0.08, 0.08), Size = UDim2.fromScale(0.84, 0.42), Font = UI.FontBlack, Z = 58 })
	local name = UIKit.Label(b, { Name = "Who", Text = "빈 좌석", Pos = UDim2.fromScale(0.06, 0.52), Size = UDim2.fromScale(0.88, 0.36), Font = UI.Font, Color = Color3.fromRGB(225, 220, 240), Z = 58 })
	local dot = Instance.new("Frame")
	dot.Name = "ChannelDot"
	dot.AnchorPoint = Vector2.new(1, 0)
	dot.Position = UDim2.fromScale(0.95, 0.08)
	dot.Size = UDim2.fromScale(0.1, 0.18)
	dot.ZIndex = 59
	dot.Visible = false
	dot.Parent = b
	UIKit.Corner(dot, 1)
	UIKit.Aspect(dot, 1)
	b.Activated:Connect(function()
		local result = request("Claim", number)
		if typeof(result) == "table" and result.Ok then
			modal.Close()
			ClientState.Do("EnterBroadcast")
		end
		refreshAll()
	end)
	local sb: SeatButton = { Button = b, Number = number, NumLabel = num, NameLabel = name, Dot = dot, Stroke = stroke }
	seatButtons[number] = sb
	return sb
end

local function build()
	gui = UIKit.Screen("RoleSelectUI", 70, true)
	modal = UIKit.Modal(gui, { Name = "RoleSelect", Title = "역할 변경", Size = UDim2.fromScale(0.6, 0.78), Aspect = 1.33 })
	local body = modal.Body

	roleLabel = UIKit.Label(body, { Name = "Role", Text = "현재 역할: 시청자", Pos = UDim2.fromScale(0, 0), Size = UDim2.fromScale(0.42, 0.06), Align = Enum.TextXAlignment.Left, Font = UI.FontBlack, Z = 55 })
	UIKit.Label(body, {
		Name = "Hint",
		Text = "빈 좌석을 누르면 바로 출연해요 · 대표석은 도전(스틸)할 수 있어요 · 늦게 합류하면 0개부터 시작해요",
		Pos = UDim2.fromScale(0, 0.07),
		Size = UDim2.fromScale(0.75, 0.035),
		Align = Enum.TextXAlignment.Left,
		Color = UI.SubText,
		Font = UI.FontBody,
		Z = 55,
	})

	-- 채널 칩
	for i, ch in Config.Channels.List do
		local b = UIKit.Button(body, {
			Name = "Channel_" .. ch.Id,
			Text = ch.Label,
			Pos = UDim2.fromScale(0.44 + (i - 1) * 0.188, 0),
			Size = UDim2.fromScale(0.18, 0.06),
			Color = ch.Color,
			Z = 56,
		})
		channelButtons[ch.Id] = b
		b.Activated:Connect(function()
			request("SetChannel", ch.Id)
			refreshAll()
		end)
	end

	-- 대표석
	makeSeatButton(body, 0, Vector2.new(0.5, 0.17), Vector2.new(0.3, 0.1))

	-- 팀 라벨
	local blue = Seats.Teams.Blue
	local red = Seats.Teams.Red
	UIKit.Label(body, { Text = blue.Label, Pos = UDim2.fromScale(0, 0.25), Size = UDim2.fromScale(0.14, 0.05), Align = Enum.TextXAlignment.Left, Color = blue.Color, Font = UI.FontBlack, Z = 55 })
	UIKit.Label(body, { Text = blue.Range, Pos = UDim2.fromScale(0, 0.305), Size = UDim2.fromScale(0.12, 0.035), Align = Enum.TextXAlignment.Left, Color = UI.SubText, Z = 55 })
	UIKit.Label(body, { Text = red.Label, Pos = UDim2.fromScale(0.86, 0.25), Size = UDim2.fromScale(0.14, 0.05), Align = Enum.TextXAlignment.Right, Color = red.Color, Font = UI.FontBlack, Z = 55 })
	UIKit.Label(body, { Text = red.Range, Pos = UDim2.fromScale(0.88, 0.305), Size = UDim2.fromScale(0.12, 0.035), Align = Enum.TextXAlignment.Right, Color = UI.SubText, Z = 55 })

	for number, pos in SEAT_POS do
		makeSeatButton(body, number, pos, Vector2.new(0.135, 0.1))
	end

	UIKit.Label(body, { Text = "원하는 자리를 눌러\n바로 신청하세요", Pos = UDim2.fromScale(0.5, 0.6), Anchor = Vector2.new(0.5, 0.5), Size = UDim2.fromScale(0.3, 0.08), Color = UI.SubText, Font = UI.FontBody, Z = 55 })

	local quick = UIKit.Button(body, {
		Name = "Quick",
		Text = "빠른 출연 신청 (첫 빈 좌석)",
		Pos = UDim2.fromScale(0.5, 0.79),
		Anchor = Vector2.new(0.5, 0.5),
		Size = UDim2.fromScale(0.62, 0.1),
		Color = Color3.fromRGB(70, 160, 110),
		Z = 56,
	})
	quick.Activated:Connect(function()
		local result = request("Quick", nil)
		if typeof(result) == "table" and result.Ok then
			modal.Close()
			ClientState.Do("EnterBroadcast")
		end
		refreshAll()
	end)

	local viewer = UIKit.Button(body, {
		Name = "Viewer",
		Text = "시청자로 관전하기",
		Pos = UDim2.fromScale(0.13, 0.9),
		Size = UDim2.fromScale(0.3, 0.085),
		Color = Color3.fromRGB(120, 80, 170),
		Icon = "Camera",
		Z = 56,
	})
	viewer.Activated:Connect(function()
		local result = request("Viewer", nil)
		if typeof(result) == "table" and result.Ok then
			modal.Close()
			ClientState.Do("EnterBroadcast")
		end
		refreshAll()
	end)

	queueButton = UIKit.Button(body, {
		Name = "Queue",
		Text = "참가 대기",
		Pos = UDim2.fromScale(0.46, 0.9),
		Size = UDim2.fromScale(0.2, 0.085),
		Color = Color3.fromRGB(90, 110, 210),
		Z = 56,
	})
	queueLabel = UIKit.Label(body, { Text = "", Pos = UDim2.fromScale(0.68, 0.905), Size = UDim2.fromScale(0.3, 0.07), Align = Enum.TextXAlignment.Left, Color = UI.Gold, Font = UI.Font, Z = 55 })
	queueButton.Activated:Connect(function()
		local queuePos = player:GetAttribute(Config.Role.QueueAttribute)
		if typeof(queuePos) == "number" and queuePos > 0 then
			request("QueueLeave", nil)
		else
			request("QueueJoin", nil)
		end
		refreshAll()
	end)

	-- 참가 대기 좌석 제안 팝업 (모달과 별개로 어느 화면에서든 뜬다)
	offerFrame = UIKit.Panel(gui, {
		Name = "QueueOffer",
		Pos = UDim2.fromScale(0.5, 0.2),
		Anchor = Vector2.new(0.5, 0.5),
		Size = UDim2.fromScale(0.36, 0.14),
		Image = "StageBackdrop",
		Stroke = Color3.fromRGB(120, 255, 170),
		Z = 80,
	})
	offerFrame.Visible = false
	offerText = UIKit.Label(offerFrame, { Text = "", Pos = UDim2.fromScale(0.05, 0.08), Size = UDim2.fromScale(0.9, 0.42), Font = UI.FontBlack, Z = 82 })
	local accept = UIKit.Button(offerFrame, { Text = "바로 착석", Pos = UDim2.fromScale(0.08, 0.58), Size = UDim2.fromScale(0.44, 0.32), Color = Color3.fromRGB(70, 170, 110), Z = 83 })
	local decline = UIKit.Button(offerFrame, { Text = "다음에", Pos = UDim2.fromScale(0.58, 0.58), Size = UDim2.fromScale(0.34, 0.32), Color = Color3.fromRGB(110, 90, 140), Z = 83 })
	accept.Activated:Connect(function()
		offerToken += 1
		offerFrame.Visible = false
		local result = request("AcceptOffer", nil)
		if typeof(result) == "table" and result.Ok then
			ClientState.Do("EnterBroadcast")
		end
	end)
	decline.Activated:Connect(function()
		offerToken += 1
		offerFrame.Visible = false
		request("DeclineOffer", nil)
	end)
end

local function showOffer(number: number, seconds: number)
	offerToken += 1
	local token = offerToken
	offerFrame.Visible = true
	UIKit.PlaySound("Magic")
	local s = offerFrame:FindFirstChildOfClass("UIScale") or Instance.new("UIScale")
	s.Parent = offerFrame
	s.Scale = 0.7
	TweenService:Create(s, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	task.spawn(function()
		local deadline = os.clock() + seconds
		while token == offerToken and os.clock() < deadline do
			local label = if number == 0 then "대표석" else ("%02d번 좌석"):format(number)
			offerText.Text = ("🎉 참가 대기 순번! %s이 비었어요 (%d초)"):format(label, math.ceil(deadline - os.clock()))
			task.wait(0.2)
		end
		if token == offerToken then
			offerFrame.Visible = false
		end
	end)
end

-- ============================================================
-- Public API
-- ============================================================

function RoleSelectUI.Open()
	modal.Open()
	refreshAll()
end

function RoleSelectUI.Init()
	if started then
		return
	end
	started = true
	build()

	task.spawn(function()
		local folder = ReplicatedStorage:WaitForChild(Seats.BoardFolderName, 30)
		if not (folder and folder:IsA("Folder")) then
			return
		end
		board = folder
		local function hook(v: Instance)
			if v:IsA("ObjectValue") then
				v.Changed:Connect(refreshAll)
				v.AttributeChanged:Connect(refreshAll)
			end
		end
		for _, v in folder:GetChildren() do
			hook(v)
		end
		folder.ChildAdded:Connect(function(v)
			hook(v)
			refreshAll()
		end)
		refreshAll()
	end)

	player:GetAttributeChangedSignal(Config.Role.Attribute):Connect(refreshAll)
	player:GetAttributeChangedSignal(Config.Role.QueueAttribute):Connect(refreshAll)
	player:GetAttributeChangedSignal(Config.Channels.Attribute):Connect(refreshAll)

	Remotes.GetEvent(Remotes.Names.QueueOffer).OnClientEvent:Connect(function(number: any, seconds: any)
		showOffer(tonumber(number) or 0, tonumber(seconds) or Seats.ReserveSeconds)
		refreshAll()
	end)

	ClientState.Register("OpenRoleSelect", RoleSelectUI.Open)
	ClientState.Register("RefreshRoleSelect", refreshAll)
	refreshAll()
end

return RoleSelectUI
