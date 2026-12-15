--!strict
-- src/client/DonationFeedUI.luau
-- 후원 채팅 멘트 & 시그 출격 안내 화면 (클라이언트 전용, 표시만 한다).
--  - 작은 후원: 화면 위쪽에 쌓이는 후원 카드 (시청자 닉네임 · 별풍선 개수 · 멘트)
--  - 큰 후원(시그 출격/고액): 화면 중앙 대형 후원 배너
--  - 시그 출격: 퍼포머 본인 화면에 "앞으로 나가서 춤을 추세요!" 배너 + DanceFloor 쪽을 가리키는 화살표,
--    모든 플레이어에게 DanceFloor 위 3D 안내 배너(BillboardGui)
-- 카메라는 건드리지 않는다(카메라 제어는 이후 CameraDirector 전용).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local UIKit = require(script.Parent:WaitForChild("UIKit"))

local DonationFeedUI = {}

local player = Players.LocalPlayer

local GOLD = Color3.fromRGB(255, 205, 70)
local MINT = Color3.fromRGB(60, 255, 190)
local PANEL = Color3.fromRGB(18, 10, 30)
local MAX_CARDS = 4

local started = false
local gui: ScreenGui
local feed: Frame
local bigBanner: Frame
local bigTitle: TextLabel
local bigLine: TextLabel
local callBanner: Frame
local callArrow: TextLabel
local floorBillboard: BillboardGui?
local floorName: TextLabel?
local bigToken = 0
local callToken = 0
local arrowConn: RBXScriptConnection? = nil

export type DonationFx = {
	Kind: string,
	Performer: Player?,
	PerformerName: string,
	Viewer: string,
	Amount: number,
	Line: string,
	Message: string?,
	Grade: string?,
	Big: boolean,
}

-- 시그 선물 후원 멘트 배너 (시그가 터질 때 화면 위쪽 가운데에 크게)
local giftMsgBanner: Frame
local giftMsgSender: TextLabel
local giftMsgText: TextLabel
local giftMsgToken = 0

local function corner(parent: Instance, scale: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(scale, 0)
	c.Parent = parent
end

local function stroke(parent: Instance, color: Color3, thickness: number): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
	return s
end

-- 럭셔리 퍼플·골드 장식 프레임 (UIKit.Ornate). 이미지가 없으면 보라 그라데이션 + 둥근 모서리.
local function dress(f: Frame, maxScale: number, roundness: number)
	local ornate, fill = UIKit.Ornate(f, { MaxScale = maxScale, FillTransparency = 0.12 })
	if ornate and fill then
		f.BackgroundTransparency = 1
		UIKit.Gradient(fill, { Config.UI.Plum, Config.UI.DeepPurple }, 90)
	else
		f.BackgroundColor3 = Color3.new(1, 1, 1)
		UIKit.Gradient(f, { Config.UI.Plum, Config.UI.DeepPurple }, 90)
		corner(f, roundness)
	end
end

local function label(parent: Instance, name: string, pos: UDim2, size: UDim2, font: Enum.Font, color: Color3): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.Position = pos
	l.Size = size
	l.Font = font
	l.TextScaled = true
	l.TextColor3 = color
	l.Text = ""
	l.Parent = parent
	return l
end

local function gradeColor(grade: string?): Color3
	local theme = grade and Config.StageThemes.Themes[grade]
	return if theme then theme.Accent else GOLD
end

-- ============================================================
-- 화면 구성
-- ============================================================

local function build()
	gui = Instance.new("ScreenGui")
	gui.Name = "DonationFeed"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = player:WaitForChild("PlayerGui")

	-- 작은 후원 카드 스택 (위쪽 가운데)
	feed = Instance.new("Frame")
	feed.Name = "Feed"
	feed.BackgroundTransparency = 1
	feed.AnchorPoint = Vector2.new(0.5, 0)
	feed.Position = UDim2.fromScale(0.5, 0.16) -- 방송 HUD 상단 LIVE·상태 배너 아래
	feed.Size = UDim2.fromScale(0.36, 0.26)
	feed.Parent = gui
	local list = Instance.new("UIListLayout")
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0.02, 0)
	list.HorizontalAlignment = Enum.HorizontalAlignment.Center
	list.Parent = feed

	-- 큰 후원 배너 (화면 중앙)
	bigBanner = Instance.new("Frame")
	bigBanner.Name = "BigDonation"
	bigBanner.AnchorPoint = Vector2.new(0.5, 0.5)
	bigBanner.Position = UDim2.fromScale(0.5, 0.36)
	bigBanner.Size = UDim2.fromScale(0.5, 0.16)
	bigBanner.BackgroundColor3 = PANEL
	bigBanner.BackgroundTransparency = 0.15
	bigBanner.Visible = false
	bigBanner.Parent = gui
	dress(bigBanner, 0.4, 0.2)
	if not UIKit.KitFrame(bigBanner) then
		stroke(bigBanner, GOLD, 2)
	end
	local ratio = Instance.new("UIAspectRatioConstraint")
	ratio.AspectRatio = 5
	ratio.Parent = bigBanner
	bigTitle = label(bigBanner, "Title", UDim2.fromScale(0.04, 0.08), UDim2.fromScale(0.92, 0.38), Config.UI.FontBlack, GOLD)
	bigLine = label(bigBanner, "Line", UDim2.fromScale(0.05, 0.5), UDim2.fromScale(0.9, 0.4), Config.UI.Font, Color3.new(1, 1, 1))

	-- 시그 선물 후원 멘트 (시그 시작과 함께 크게)
	giftMsgBanner = Instance.new("Frame")
	giftMsgBanner.Name = "GiftMessage"
	giftMsgBanner.AnchorPoint = Vector2.new(0.5, 0.5)
	giftMsgBanner.Position = UDim2.fromScale(0.5, 0.2)
	giftMsgBanner.Size = UDim2.fromScale(0.62, 0.17)
	giftMsgBanner.BackgroundTransparency = 0.1
	giftMsgBanner.Visible = false
	giftMsgBanner.ZIndex = 20
	giftMsgBanner.Parent = gui
	dress(giftMsgBanner, 0.4, 0.25)
	if not UIKit.KitFrame(giftMsgBanner) then
		stroke(giftMsgBanner, GOLD, 3)
	end
	local msgRatio = Instance.new("UIAspectRatioConstraint")
	msgRatio.AspectRatio = 5.5
	msgRatio.Parent = giftMsgBanner
	giftMsgSender = label(giftMsgBanner, "Sender", UDim2.fromScale(0.05, 0.06), UDim2.fromScale(0.9, 0.28), Config.UI.FontBlack, GOLD)
	giftMsgSender.ZIndex = 21
	giftMsgText = label(giftMsgBanner, "Message", UDim2.fromScale(0.04, 0.36), UDim2.fromScale(0.92, 0.56), Config.UI.FontBlack, Color3.new(1, 1, 1))
	giftMsgText.ZIndex = 21
	local msgStroke = Instance.new("UIStroke")
	msgStroke.Thickness = 3
	msgStroke.Color = Color3.fromRGB(60, 10, 70)
	msgStroke.Parent = giftMsgText

	-- 시그 출격 안내 (퍼포머 본인)
	callBanner = Instance.new("Frame")
	callBanner.Name = "DanceCall"
	callBanner.AnchorPoint = Vector2.new(0.5, 0.5)
	callBanner.Position = UDim2.fromScale(0.5, 0.62)
	callBanner.Size = UDim2.fromScale(0.46, 0.11)
	callBanner.BackgroundColor3 = Color3.fromRGB(40, 10, 50)
	callBanner.BackgroundTransparency = 0.1
	callBanner.Visible = false
	callBanner.Parent = gui
	dress(callBanner, 0.35, 0.3)
	stroke(callBanner, MINT, 2)
	local callRatio = Instance.new("UIAspectRatioConstraint")
	callRatio.AspectRatio = 6
	callRatio.Parent = callBanner
	local callText = label(callBanner, "Text", UDim2.fromScale(0.04, 0.12), UDim2.fromScale(0.92, 0.76), Config.UI.FontBlack, MINT)
	callText.Text = "앞으로 나가서 춤을 추세요!"

	callArrow = label(gui, "DanceArrow", UDim2.fromScale(0.5, 0.5), UDim2.fromScale(0.07, 0.07), Config.UI.FontBlack, MINT)
	callArrow.AnchorPoint = Vector2.new(0.5, 0.5)
	callArrow.Text = ">"
	callArrow.Visible = false
	local arrowRatio = Instance.new("UIAspectRatioConstraint")
	arrowRatio.Parent = callArrow
end

-- DanceFloor 위 3D 안내 배너 (모든 플레이어, 로컬 생성)
local function ensureFloorBillboard(): BillboardGui?
	if floorBillboard and floorBillboard.Parent then
		return floorBillboard
	end
	local floor = Workspace:FindFirstChild("DanceFloor")
	if not floor or not floor:IsA("BasePart") then
		return nil
	end
	local bb = Instance.new("BillboardGui")
	bb.Name = "DanceCallBillboard"
	bb.Adornee = floor
	bb.Size = UDim2.fromScale(16, 4)
	bb.StudsOffset = Vector3.new(0, 9, 0)
	bb.LightInfluence = 0
	bb.AlwaysOnTop = false
	bb.MaxDistance = 200
	bb.Enabled = false
	bb.Parent = gui

	local panel = Instance.new("Frame")
	panel.Size = UDim2.fromScale(1, 1)
	panel.BackgroundColor3 = PANEL
	panel.BackgroundTransparency = 0.2
	panel.Parent = bb
	dress(panel, 0.5, 0.25)
	stroke(panel, MINT, 2)
	local name = label(panel, "Performer", UDim2.fromScale(0.04, 0.06), UDim2.fromScale(0.92, 0.42), Config.UI.FontBlack, GOLD)
	local text = label(panel, "Text", UDim2.fromScale(0.04, 0.52), UDim2.fromScale(0.92, 0.4), Config.UI.Font, MINT)
	text.Text = "앞으로 나와서 춤을 추세요!"

	floorBillboard = bb
	floorName = name
	return bb
end

-- ============================================================
-- 후원 표시
-- ============================================================

local cardOrder = 0

local function pushCard(fx: DonationFx)
	cardOrder += 1
	local card = Instance.new("Frame")
	card.Name = "Card"
	card.LayoutOrder = -cardOrder -- 새 카드가 위
	card.Size = UDim2.fromScale(1, 0.22)
	card.BackgroundColor3 = PANEL
	card.BackgroundTransparency = 0.25
	card.Parent = feed
	dress(card, 0.25, 0.25)
	local s = stroke(card, gradeColor(fx.Grade), 1.5)

	local title = label(card, "Title", UDim2.fromScale(0.04, 0.06), UDim2.fromScale(0.92, 0.44), Config.UI.Font, GOLD)
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Text = ("%s님 > %s님 %s"):format(fx.Viewer, fx.PerformerName, Config.Currency.Balloons(fx.Amount))
	local line = label(card, "Line", UDim2.fromScale(0.04, 0.52), UDim2.fromScale(0.92, 0.4), Config.UI.FontBody, Color3.new(1, 1, 1))
	line.TextXAlignment = Enum.TextXAlignment.Left
	line.Text = fx.Line

	-- 오래된 카드 정리
	local cards = {}
	for _, child in feed:GetChildren() do
		if child:IsA("Frame") then
			table.insert(cards, child)
		end
	end
	table.sort(cards, function(a, b)
		return a.LayoutOrder < b.LayoutOrder
	end)
	for i = MAX_CARDS + 1, #cards do
		cards[i]:Destroy()
	end

	task.delay(4, function()
		if not card.Parent then
			return
		end
		local info = TweenInfo.new(0.6)
		TweenService:Create(card, info, { BackgroundTransparency = 1 }):Play()
		for _, d in card:GetDescendants() do
			if d:IsA("ImageLabel") then
				TweenService:Create(d, info, { ImageTransparency = 1 }):Play()
			elseif d:IsA("Frame") then
				TweenService:Create(d, info, { BackgroundTransparency = 1 }):Play()
			end
		end
		TweenService:Create(title, info, { TextTransparency = 1 }):Play()
		TweenService:Create(line, info, { TextTransparency = 1 }):Play()
		TweenService:Create(s, info, { Transparency = 1 }):Play()
		task.delay(0.65, function()
			card:Destroy()
		end)
	end)
end

local function showBig(fx: DonationFx)
	bigToken += 1
	local token = bigToken
	local color = gradeColor(fx.Grade)
	local header = if fx.Kind == "SigCall"
		then ("%s님 시그 요청! %s"):format(fx.Viewer, Config.Currency.Balloons(fx.Amount))
		elseif fx.Kind == "SigPayout" then ("%s님 시그 폭발! %s"):format(fx.PerformerName, Config.Currency.Balloons(fx.Amount))
		else ("%s님 > %s님 %s!"):format(fx.Viewer, fx.PerformerName, Config.Currency.Balloons(fx.Amount))
	bigTitle.Text = header
	bigTitle.TextColor3 = color
	bigLine.Text = fx.Line
	local s = bigBanner:FindFirstChildOfClass("UIStroke")
	if s then
		s.Color = color
	end
	bigBanner.Visible = true
	bigBanner.Size = UDim2.fromScale(0.3, 0.1)
	TweenService:Create(bigBanner, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Size = UDim2.fromScale(0.5, 0.16),
	}):Play()
	task.delay(4.2, function()
		if token == bigToken then
			bigBanner.Visible = false
		end
	end)
end

-- 작은 후원 카드 / 큰 후원 배너. 멘트는 전자음성과 맞춰 AnnounceDelay 뒤에 띄운다(호출자가 지연).
function DonationFeedUI.ShowDonation(fx: DonationFx)
	if fx.Big then
		showBig(fx)
	else
		pushCard(fx)
	end
end

-- ============================================================
-- 시그 출격 안내
-- ============================================================

local function stopArrow()
	if arrowConn then
		arrowConn:Disconnect()
		arrowConn = nil
	end
	callArrow.Visible = false
end

-- 화면 중앙에서 DanceFloor 방향을 가리키는 화살표
local function startArrow()
	stopArrow()
	local floor = Workspace:FindFirstChild("DanceFloor")
	if not floor or not floor:IsA("BasePart") then
		return
	end
	callArrow.Visible = true
	arrowConn = RunService.RenderStepped:Connect(function()
		local camera = Workspace.CurrentCamera
		if not camera then
			return
		end
		local viewport = camera.ViewportSize
		local screenPos, onScreen = camera:WorldToViewportPoint(floor.Position)
		local center = viewport / 2
		local target = Vector2.new(screenPos.X, screenPos.Y)
		if screenPos.Z < 0 then
			target = center - (target - center) -- 카메라 뒤쪽이면 반대 방향
		end
		local delta = target - center
		if onScreen and delta.Magnitude < viewport.Y * 0.12 then
			-- 플로어가 화면 가운데 있으면 위에서 아래로 가리킨다
			callArrow.Rotation = 90
			callArrow.Position = UDim2.fromOffset(target.X, target.Y - viewport.Y * 0.12)
			return
		end
		local dir = if delta.Magnitude > 0 then delta.Unit else Vector2.new(0, 1)
		local radius = math.min(viewport.X, viewport.Y) * 0.3
		local pos = center + dir * radius
		callArrow.Rotation = math.deg(math.atan2(dir.Y, dir.X))
		callArrow.Position = UDim2.fromOffset(pos.X, pos.Y)
	end)
end

-- 시그 출격: 퍼포머 본인에게 배너+화살표, 모두에게 DanceFloor 3D 안내. seconds 뒤 퍼포머 배너는 자동으로 닫힌다.
function DonationFeedUI.ShowDanceCall(performerName: string, isMe: boolean, seconds: number)
	callToken += 1
	local token = callToken
	local bb = ensureFloorBillboard()
	if bb and floorName then
		floorName.Text = ("%s님 시그 출격!"):format(performerName)
		bb.Enabled = true
	end
	if isMe then
		callBanner.Visible = true
		startArrow()
	end
	task.delay(seconds, function()
		if token == callToken then
			callBanner.Visible = false
			stopArrow()
		end
	end)
	-- 시그가 시작되지 못했을 때를 대비한 안전 종료
	task.delay(seconds + Config.SigAudio.MaxDuration + 5, function()
		if token == callToken then
			DonationFeedUI.HideDanceCall()
		end
	end)
end

-- 시그 시작: 퍼포머 개인 배너는 닫고 플로어 3D 안내는 시그 동안 유지
function DonationFeedUI.OnSigStart(performerName: string)
	callBanner.Visible = false
	stopArrow()
	local bb = ensureFloorBillboard()
	if bb and floorName then
		floorName.Text = ("%s님 시그 무대 중!"):format(performerName)
		bb.Enabled = true
	end
end

-- 시그 선물 후원 멘트 (서버가 TextService로 거른 문자열만 온다)
function DonationFeedUI.ShowGiftMessage(sender: string, sigName: string, message: string, grade: string?)
	if not giftMsgBanner then
		return
	end
	giftMsgToken += 1
	local token = giftMsgToken
	local color = gradeColor(grade)
	giftMsgSender.Text = ("%s님의 [%s] 시그 후원"):format(sender, sigName)
	giftMsgSender.TextColor3 = color
	giftMsgText.Text = ("“%s”"):format(message)
	local s = giftMsgBanner:FindFirstChildOfClass("UIStroke")
	if s then
		s.Color = color
	end
	giftMsgBanner.Visible = true
	giftMsgBanner.Size = UDim2.fromScale(0.3, 0.08)
	TweenService:Create(giftMsgBanner, TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Size = UDim2.fromScale(0.62, 0.17),
	}):Play()
	task.delay(Config.SigGift.MessageShowSeconds, function()
		if token == giftMsgToken then
			giftMsgBanner.Visible = false
		end
	end)
end

function DonationFeedUI.HideDanceCall()
	callToken += 1
	callBanner.Visible = false
	stopArrow()
	if floorBillboard then
		floorBillboard.Enabled = false
	end
end

function DonationFeedUI.Init()
	if started then
		return
	end
	started = true
	build()
end

return DonationFeedUI
