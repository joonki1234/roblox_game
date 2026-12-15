--!strict
-- src/client/BroadcastChat.luau
-- 방송 HUD 오른쪽 가운데 채팅창 (BroadcastHUD가 Mount로 붙인다).
--  - 한 줄 형식: [채널] [직급] 닉네임: 내용  (닉네임 색 = 좌석 팀/채널 색)
--  - 시청자 AI 별풍선 후원·선물 알림 줄 (서버 DonationFx / GiftFx)
--  - 입력창 "채팅하려면 클릭 또는 /" + [전송]. TextChatService 기본 채널(RBXGeneral)로 보내므로 필터링·채팅 참여도(ChatHypeService)는 그대로 동작
--  - 출연진 필터: 전체 채널 / 내 채널만 (한 서버 안에서 채널은 태그로 구분)
--  기본 Roblox 채팅창·입력줄은 숨긴다 (메시지 수신·필터는 TextChatService가 그대로 처리).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextChatService = game:GetService("TextChatService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local UIKit = require(script.Parent:WaitForChild("UIKit"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))

local BroadcastChat = {}

local UI = Config.UI
local MAX_LINES = 70
local player = Players.LocalPlayer

local mounted = false
local list: ScrollingFrame
local input: TextBox
local filterButton: TextButton
local order = 0
type Line = { Label: TextLabel, Channel: string? }
local lines: { Line } = {}

local function nameColor(p: Player): Color3
	local role = p:GetAttribute(Config.Role.Attribute)
	if role == "Player" then
		-- 좌석 번호로 팀 색 (01~05 블루 / 06~10 레드 / 00 대표 금색)
		local board = ReplicatedStorage:FindFirstChild(Config.Seats.BoardFolderName)
		if board then
			for _, v in board:GetChildren() do
				if v:IsA("ObjectValue") and v.Value == p then
					local n = tonumber(v.Name) or -1
					if n == 0 then
						return UI.Gold
					end
					local team = if n <= 5 then Config.Seats.BlueSeatColor else Config.Seats.RedSeatColor
					return team:Lerp(Color3.new(1, 1, 1), 0.45)
				end
			end
		end
	end
	return ClientState.ChannelSpec(ClientState.GetChannel(p)).Color
end

local function applyFilter(line: Line)
	local mine = ClientState.GetChannel()
	local other = line.Channel ~= nil and line.Channel ~= mine
	if ClientState.CastFilter == "Mine" then
		line.Label.Visible = not other
	else
		line.Label.Visible = true
		line.Label.TextTransparency = if other then 0.45 else 0
	end
end

local function push(text: string, channel: string?)
	order += 1
	local label = Instance.new("TextLabel")
	label.Name = "Line"
	label.LayoutOrder = order
	label.BackgroundTransparency = 1
	label.Size = UDim2.new(1, -8, 0, 0)
	label.AutomaticSize = Enum.AutomaticSize.Y
	label.Font = UI.Font
	label.TextSize = 15
	label.TextWrapped = true
	label.RichText = true
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextColor3 = UI.Text
	label.Text = text
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 1
	stroke.Transparency = 0.5
	stroke.Parent = label
	label.Parent = list
	local line = { Label = label, Channel = channel }
	table.insert(lines, line)
	applyFilter(line)
	while #lines > MAX_LINES do
		local old = table.remove(lines, 1)
		if old then
			old.Label:Destroy()
		end
	end
	-- 맨 아래를 보고 있을 때만 자동 스크롤
	task.defer(function()
		local maxY = math.max(0, list.AbsoluteCanvasSize.Y - list.AbsoluteWindowSize.Y)
		if maxY - list.CanvasPosition.Y < 80 then
			list.CanvasPosition = Vector2.new(0, maxY)
		end
	end)
end

local function playerLine(p: Player, text: string)
	local channel = ClientState.GetChannel(p)
	local spec = ClientState.ChannelSpec(channel)
	local tier = p:GetAttribute("Tier")
	local isCeo = false
	local board = ReplicatedStorage:FindFirstChild(Config.Seats.BoardFolderName)
	local throne = board and board:FindFirstChild("00")
	if throne and throne:IsA("ObjectValue") and throne.Value == p then
		isCeo = true
	end
	local tierText = if isCeo then "대표" elseif typeof(tier) == "string" then tier else "인턴"
	push(
		('<font color="#%s">[%s]</font> <font color="#%s">[%s]</font> <b><font color="#%s">%s</font></b>: %s'):format(
			UIKit.Hex(spec.Color),
			spec.Short,
			UIKit.Hex(if isCeo then UI.Gold else UI.SubText),
			tierText,
			UIKit.Hex(nameColor(p)),
			UIKit.Escape(p.DisplayName),
			UIKit.Escape(text)
		),
		channel
	)
end

local function systemLine(text: string, color: Color3)
	push(('<font color="#%s">%s</font>'):format(UIKit.Hex(color), text), nil)
end

local function sendCurrent()
	local text = input.Text
	input.Text = ""
	if text:match("^%s*$") then
		return
	end
	local channels = TextChatService:FindFirstChild("TextChannels")
	local general = channels and channels:FindFirstChild("RBXGeneral")
	if general and general:IsA("TextChannel") then
		local ok = pcall(function()
			general:SendAsync(text)
		end)
		if not ok then
			systemLine("채팅을 보내지 못했어요. 잠시 후 다시 시도해 주세요.", UI.Pink)
		end
	else
		systemLine("채팅 채널을 찾지 못했어요 (TextChatService 필요).", UI.Pink)
	end
end

local function hideDefaultChat()
	pcall(function()
		local window = TextChatService:FindFirstChildOfClass("ChatWindowConfiguration")
		if window then
			window.Enabled = false
		end
		local bar = TextChatService:FindFirstChildOfClass("ChatInputBarConfiguration")
		if bar then
			bar.Enabled = false
		end
	end)
end

-- parent 프레임 안에 채팅창을 만든다
function BroadcastChat.Mount(parent: Frame)
	if mounted then
		return
	end
	mounted = true
	hideDefaultChat()

	UIKit.Label(parent, { Text = "● 실시간 알림 · 채팅", Pos = UDim2.fromScale(0.04, 0.01), Size = UDim2.fromScale(0.56, 0.075), Align = Enum.TextXAlignment.Left, Font = UI.FontBlack, Color = Color3.fromRGB(255, 190, 210) })
	filterButton = UIKit.Button(parent, { Text = "전체 채널", Pos = UDim2.fromScale(0.62, 0.012), Size = UDim2.fromScale(0.35, 0.07), Style = "Ghost", Silent = true })
	filterButton.Activated:Connect(function()
		ClientState.CastFilter = if ClientState.CastFilter == "Mine" then "All" else "Mine"
		BroadcastChat.RefreshFilter()
		ClientState.Do("RefreshCastFilter")
	end)

	list = Instance.new("ScrollingFrame")
	list.Name = "Lines"
	list.Position = UDim2.fromScale(0.03, 0.095)
	list.Size = UDim2.fromScale(0.94, 0.75)
	list.BackgroundColor3 = Color3.new(0, 0, 0)
	list.BackgroundTransparency = 0.6
	list.BorderSizePixel = 0
	list.ScrollBarThickness = 4
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.CanvasSize = UDim2.new()
	list.Parent = parent
	UIKit.Corner(list, 0.04)
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 3)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.VerticalAlignment = Enum.VerticalAlignment.Bottom
	layout.Parent = list
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 6)
	pad.PaddingTop = UDim.new(0, 4)
	pad.PaddingBottom = UDim.new(0, 4)
	pad.Parent = list

	local inputFrame = Instance.new("Frame")
	inputFrame.Position = UDim2.fromScale(0.03, 0.865)
	inputFrame.Size = UDim2.fromScale(0.72, 0.12)
	inputFrame.BackgroundColor3 = UI.PanelDark
	inputFrame.Parent = parent
	UIKit.Corner(inputFrame, 0.3)
	UIKit.Stroke(inputFrame, UI.Line, 1.5)
	input = Instance.new("TextBox")
	input.Name = "Input"
	input.BackgroundTransparency = 1
	input.Position = UDim2.fromScale(0.05, 0.1)
	input.Size = UDim2.fromScale(0.9, 0.8)
	input.ClearTextOnFocus = false
	input.PlaceholderText = "채팅하려면 클릭 또는 / "
	input.PlaceholderColor3 = UI.SubText
	input.Text = ""
	input.TextColor3 = UI.Text
	input.Font = UI.Font
	input.TextScaled = true
	input.TextXAlignment = Enum.TextXAlignment.Left
	input.Parent = inputFrame
	local maxText = Instance.new("UITextSizeConstraint")
	maxText.MaxTextSize = 18
	maxText.Parent = input
	local send = UIKit.Button(parent, { Text = "전송", Pos = UDim2.fromScale(0.77, 0.865), Size = UDim2.fromScale(0.2, 0.12), Style = "Gold" })
	send.Activated:Connect(sendCurrent)
	input.FocusLost:Connect(function(enter: boolean)
		if enter then
			sendCurrent()
		end
	end)
	UserInputService.InputBegan:Connect(function(io, processed)
		if processed or not parent.Visible then
			return
		end
		if io.KeyCode == Enum.KeyCode.Slash and ClientState.Get() == "Broadcast" then
			task.defer(function()
				input:CaptureFocus()
				-- 포커스 순간 입력된 "/" 제거
				if input.Text == "/" then
					input.Text = ""
				end
			end)
		end
	end)

	systemLine("방송에 오신 걸 환영해요! 채팅에 참여하면 시청자 AI가 별풍선을 보내요.", UI.Gold)

	-- 플레이어 채팅 (TextChatService가 필터링한 텍스트)
	TextChatService.MessageReceived:Connect(function(message: TextChatMessage)
		local source = message.TextSource
		if not source then
			return
		end
		local speaker = Players:GetPlayerByUserId(source.UserId)
		if not speaker then
			return
		end
		-- TextChatMessage.Text는 리치텍스트 이스케이프가 된 상태로 올 수 있어 한 번 풀었다가 다시 이스케이프한다
		local text = message.Text
		text = text:gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", '"'):gsub("&apos;", "'"):gsub("&amp;", "&")
		if text == "" or text:sub(1, 1) == "/" then
			return
		end
		playerLine(speaker, text)
	end)

	-- 시청자 AI 후원 줄
	Remotes.GetEvent(Remotes.Names.DonationFx).OnClientEvent:Connect(function(raw: any)
		if typeof(raw) ~= "table" then
			return
		end
		local amount = tonumber(raw.Amount) or 0
		local club = tostring(raw.FanClub or "")
		local viewer = tostring(raw.Viewer or "시청자")
		local performer = tostring(raw.PerformerName or "")
		local big = raw.Big == true
		systemLine(
			("%s[%s] %s님이 %s님에게 별풍선 %s개!"):format(
				if big then "BIG " else "",
				UIKit.Escape(club),
				UIKit.Escape(viewer),
				UIKit.Escape(performer),
				UIKit.Comma(amount)
			),
			if big then UI.Gold else Color3.fromRGB(255, 225, 150)
		)
	end)

	Remotes.GetEvent(Remotes.Names.GiftFx).OnClientEvent:Connect(function(raw: any)
		if typeof(raw) ~= "table" then
			return
		end
		local giftName = tostring(raw.GiftId or "")
		for _, g in Config.Items.Gifts do
			if g.Id == raw.GiftId then
				giftName = g.Name
			end
		end
		push(
			('<font color="#ff9ad0">🎁 %s님이 %s님에게 %s 선물!</font>'):format(
				UIKit.Escape(tostring(raw.Sender or "")),
				UIKit.Escape(tostring(raw.Target or "")),
				UIKit.Escape(giftName)
			),
			if typeof(raw.SenderChannel) == "string" then raw.SenderChannel else nil
		)
	end)

	player:GetAttributeChangedSignal(Config.Channels.Attribute):Connect(function()
		BroadcastChat.RefreshFilter()
	end)
end

function BroadcastChat.RefreshFilter()
	if not mounted then
		return
	end
	UIKit.SetText(filterButton, if ClientState.CastFilter == "Mine" then "내 채널만" else "전체 채널")
	for _, line in lines do
		applyFilter(line)
	end
end

function BroadcastChat.System(text: string, color: Color3?)
	if mounted then
		systemLine(UIKit.Escape(text), color or UI.SubText)
	end
end

return BroadcastChat
