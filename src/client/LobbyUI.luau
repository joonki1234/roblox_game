--!strict
-- src/client/LobbyUI.luau
-- 3단계 게임 대기창 (3D 캐릭터 쇼케이스 로비).
--  - 중앙: 내 아바타가 스포트라이트를 받으며 대기 춤을 추는 3D ViewportFrame (WorldModel + Animator)
--  - 왼쪽 메뉴: ① [방송 입장 / 역할 선택] ② [시그 가챠 & 장착] ③ [아이템/치장 설정] ④ [접속 보상 다시보기] ⑤ [내 스탯/직급 정보]
--  - 오른쪽: 대표 시그 카드 + [댄스 미리보기] (쇼케이스에서 시그 댄스 + 실시간 +EXP / 텐션 플로팅 팝업 미리보기)
--  - 방송 입장 창: 채널(혼성 / 남자 플레이어 / 여자 플레이어) + 역할(시청자로 입장 / 플레이어(BJ)로 참여) 선택
--      시청자 -> 바로 방송 HUD(관전·채팅·선물·큰손 피드) / 플레이어 -> 좌석 배치도(RoleSelectUI)
--  - 내 스탯 창: 누적 별풍선·기여도·직급·댄스 레벨·출석·대표 명예의 전당
--  - 치장 창: 네온 머리띠·오라 장착 (서버 ItemService)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SigCatalog = require(Shared:WaitForChild("SigCatalog"))
local UIKit = require(script.Parent:WaitForChild("UIKit"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))
local CharacterClone = require(script.Parent:WaitForChild("CharacterClone"))

local LobbyUI = {}

local UI = Config.UI
local Gacha = Config.Gacha
local player = Players.LocalPlayer
local rng = Random.new()

local started = false
local gui: ScreenGui
local root: Frame
local viewport: ViewportFrame
local world: WorldModel
local vpCamera: Camera
local showcaseModel: Model? = nil
local showcaseAnimator: Animator? = nil
local currentTrack: AnimationTrack? = nil
local popupLayer: Frame
local nameTag: TextLabel
local coinsChip: TextLabel
local ticketsChip: TextLabel
local balloonsChip: TextLabel
local channelChip: TextLabel
local sigCardArt: GuiObject
local sigCardHolder: Frame
local sigNameLabel: TextLabel
local sigGradeLabel: TextLabel
local sigInfoLabel: TextLabel
local previewButton: TextButton
local entryModal: UIKit.Modal
local channelCards: { [string]: { Button: TextButton, Count: TextLabel } } = {}
local profileModal: UIKit.Modal
local profileBody: Frame
local cosmeticModal: UIKit.Modal
local cosmeticList: ScrollingFrame
local cosmeticMessage: TextLabel
local previewing = false
local orbit = 0
local rebuildToken = 0
local enteredOnce = false

-- ============================================================
-- 쇼케이스 (3D 아바타)
-- ============================================================

local function playAnimation(id: string, speed: number?)
	local animator = showcaseAnimator
	if not animator then
		return
	end
	local old = currentTrack
	if old then
		old:Stop(0.3)
	end
	local anim = Instance.new("Animation")
	anim.AnimationId = id
	local ok, track = pcall(function()
		return animator:LoadAnimation(anim)
	end)
	if ok and track then
		track.Looped = true
		track:Play(0.3)
		track:AdjustSpeed(speed or 1)
		currentTrack = track
	end
end

local function playIdle()
	local list = Config.Assets.Animations.LobbyIdle
	if #list > 0 then
		playAnimation(list[rng:NextInteger(1, #list)], 0.9)
	end
end

local function rebuildShowcase()
	rebuildToken += 1
	local token = rebuildToken
	task.spawn(function()
		local character = player.Character or player.CharacterAdded:Wait()
		-- 외형(악세서리)이 붙을 시간을 조금 준다
		local deadline = os.clock() + 5
		while not player:HasAppearanceLoaded() and os.clock() < deadline do
			task.wait(0.2)
		end
		task.wait(0.4)
		if token ~= rebuildToken then
			return
		end
		local old = showcaseModel
		if old then
			old:Destroy()
		end
		showcaseModel = nil
		showcaseAnimator = nil
		currentTrack = nil
		local model, animator = CharacterClone.Animated(character, CFrame.new(0, 0, 0))
		if not model then
			return
		end
		model.Parent = world
		showcaseModel = model
		showcaseAnimator = animator
		if previewing then
			previewing = false
		end
		playIdle()
	end)
end

local function spawnPopup(text: string, color: Color3, xOffset: number)
	local l = UIKit.Label(popupLayer, {
		Text = text,
		Pos = UDim2.fromScale(0.5 + xOffset, 0.32),
		Anchor = Vector2.new(0.5, 0.5),
		Size = UDim2.fromScale(0.5, 0.06),
		Color = color,
		Font = UI.FontBlack,
	})
	local s = Instance.new("UIStroke")
	s.Thickness = 2
	s.Color = Color3.new(0, 0, 0)
	s.Transparency = 0.3
	s.Parent = l
	TweenService:Create(l, TweenInfo.new(1.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Position = UDim2.fromScale(0.5 + xOffset, 0.12),
		TextTransparency = 1,
	}):Play()
	TweenService:Create(s, TweenInfo.new(1.3), { Transparency = 1 }):Play()
	task.delay(1.35, function()
		l:Destroy()
	end)
end

-- 대표 시그 댄스 미리보기: 쇼케이스에서 시그 모션 + 실제 시그 턴과 같은 EXP/텐션 팝업 (연출 미리보기, 실제 EXP는 댄스 플로어에서만)
local function startPreview()
	if previewing then
		return
	end
	local sigId = player:GetAttribute(Gacha.EquippedIdAttribute)
	local def = SigCatalog.Get(if typeof(sigId) == "string" then sigId else Gacha.StarterSigId)
	if not def then
		return
	end
	previewing = true
	UIKit.SetText(previewButton, "미리보기 중...")
	playAnimation(def.AnimationId, def.AnimationSpeed)
	local perk = Config.SigPerks[def.Rarity] or Config.SigPerks.Common
	local DX = Config.DanceExp
	task.spawn(function()
		local combo = 1
		for i = 1, 8 do
			if not previewing then
				break
			end
			local exp = math.floor(DX.ExpPerTick * (1 + (combo - 1) * DX.ComboExpBonus))
			spawnPopup(("+%d EXP"):format(exp), DX.Popup.ExpColor, -0.08)
			task.delay(0.25, function()
				spawnPopup(("텐션 +%.1f"):format(DX.TensionPerTick * perk.TensionMultiplier), DX.Popup.TensionColor, 0.1)
			end)
			if i % DX.ComboEvery == 0 then
				combo = math.min(DX.MaxCombo, combo + 1)
				task.delay(0.5, function()
					spawnPopup(("콤보 x%d!"):format(combo), DX.Popup.ComboColor, 0)
				end)
			end
			if i == 5 then
				task.delay(0.7, function()
					spawnPopup(("+%d 리액션 보너스!"):format(DX.ReactionBonusExp), DX.Popup.ReactionColor, 0.02)
				end)
			end
			task.wait(DX.TickSeconds)
		end
		previewing = false
		UIKit.SetText(previewButton, "댄스 미리보기")
		playIdle()
	end)
end

-- ============================================================
-- 정보 갱신
-- ============================================================

local function refreshSigCard()
	local sigId = player:GetAttribute(Gacha.EquippedIdAttribute)
	local def = SigCatalog.Get(if typeof(sigId) == "string" then sigId else Gacha.StarterSigId)
	if not def then
		return
	end
	local color = Gacha.GradeColors[def.Rarity] or UI.Text
	local art = if def.CardImage ~= "" then def.CardImage else (Config.Assets.Images.SigCard[def.Rarity] or "")
	if sigCardArt then
		sigCardArt:Destroy()
	end
	sigCardArt = UIKit.Image(sigCardHolder, { Name = "Art", Image = art, Transparency = 0.1, Fallback = { def.ThemeColor or color, Color3.fromRGB(10, 6, 20) } })
	sigCardArt.ZIndex = 1
	UIKit.Corner(sigCardArt, 0, 10)
	sigNameLabel.Text = def.Name
	sigNameLabel.TextColor3 = Color3.new(1, 1, 1)
	local strokeObj = sigNameLabel:FindFirstChildOfClass("UIStroke")
	if strokeObj then
		strokeObj.Color = def.ThemeColor or color
	end
	sigGradeLabel.Text = ("%s 시그 · 별풍선 %s개"):format(Gacha.GradeLabels[def.Rarity] or def.Rarity, UIKit.Comma(def.Balloons))
	sigGradeLabel.TextColor3 = color
	local perk = Config.SigPerks[def.Rarity]
	sigInfoLabel.Text = (if perk then perk.Summary else "") .. "\n" .. def.Description
end

local function refreshChips()
	local stats = player:FindFirstChild("leaderstats")
	local coins = stats and stats:FindFirstChild(Config.Economy.CoinStatName)
	local balloons = stats and stats:FindFirstChild(Config.Leaderboard.StatName)
	coinsChip.Text = UIKit.Comma(if coins and coins:IsA("NumberValue") then coins.Value else 0)
	balloonsChip.Text = UIKit.Comma(if balloons and balloons:IsA("NumberValue") then balloons.Value else 0)
	local tickets = player:GetAttribute(Gacha.TicketAttribute)
	ticketsChip.Text = tostring(if typeof(tickets) == "number" then tickets else 0)
	local spec = ClientState.ChannelSpec(ClientState.GetChannel())
	channelChip.Text = "채널 · " .. spec.Label
	channelChip.TextColor3 = spec.Color
	local tier = player:GetAttribute("Tier")
	local level = player:GetAttribute(Config.DanceExp.LevelAttribute)
	nameTag.Text = ("%s  ·  %s  ·  댄스 Lv.%d"):format(
		player.DisplayName,
		if typeof(tier) == "string" then tier else "인턴",
		if typeof(level) == "number" then level else 1
	)
end

local function refreshChannelCounts()
	local raw = ReplicatedStorage:GetAttribute(Config.Broadcast.Attributes.ChannelCounts)
	local counts: any = {}
	if typeof(raw) == "string" and raw ~= "" then
		local ok, decoded = pcall(function()
			return HttpService:JSONDecode(raw)
		end)
		if ok then
			counts = decoded
		end
	end
	local mine = ClientState.GetChannel()
	for id, card in channelCards do
		card.Count.Text = ("%d명 접속"):format(tonumber(counts[id]) or 0)
		local spec = ClientState.ChannelSpec(id)
		UIKit.SetColor(card.Button, if id == mine then spec.Color else Color3.fromRGB(45, 35, 65))
	end
end

-- ============================================================
-- 화면 구성
-- ============================================================

local function chip(parent: Instance, x: number, icon: string, iconColor: Color3?): TextLabel
	local f = Instance.new("Frame")
	f.Position = UDim2.fromScale(x, 0.025)
	f.Size = UDim2.fromScale(0.11, 0.055)
	f.BackgroundColor3 = UI.PanelDark
	f.BackgroundTransparency = 0.2
	f.Parent = parent
	UIKit.Corner(f, 0.5)
	UIKit.Stroke(f, UI.Line, 1.5)
	local img = UIKit.Image(f, { Image = icon, Pos = UDim2.fromScale(0.04, 0.1), Size = UDim2.fromScale(0.25, 0.8), Scale = Enum.ScaleType.Fit, Color = iconColor, Fallback = { UI.Gold } })
	UIKit.Aspect(img, 1)
	return UIKit.Label(f, { Text = "0", Pos = UDim2.fromScale(0.32, 0.15), Size = UDim2.fromScale(0.62, 0.7), Align = Enum.TextXAlignment.Left })
end

local function buildEntryModal()
	entryModal = UIKit.Modal(gui, { Name = "Entry", Title = "📡 방송 입장 · 역할 선택", Size = UDim2.fromScale(0.66, 0.74), Aspect = 1.6 })
	local body = entryModal.Body
	UIKit.Label(body, { Text = "1. 채널 선택", Pos = UDim2.fromScale(0, 0), Size = UDim2.fromScale(0.3, 0.06), Align = Enum.TextXAlignment.Left, Font = UI.FontBlack, Color = UI.Gold })
	for i, ch in Config.Channels.List do
		local b = UIKit.Button(body, {
			Name = "Channel_" .. ch.Id,
			Text = ch.Label,
			Pos = UDim2.fromScale((i - 1) * 0.34, 0.08),
			Size = UDim2.fromScale(0.32, 0.12),
			Color = ch.Color,
		})
		local count = UIKit.Label(b, { Text = "0명 접속", Pos = UDim2.fromScale(0.05, 0.72), Size = UDim2.fromScale(0.9, 0.24), Font = UI.FontBody, Color = Color3.fromRGB(235, 230, 245) })
		local text = b:FindFirstChild("Text")
		if text and text:IsA("TextLabel") then
			text.Position = UDim2.fromScale(0.06, 0.06)
			text.Size = UDim2.fromScale(0.88, 0.6)
		end
		channelCards[ch.Id] = { Button = b, Count = count }
		b.Activated:Connect(function()
			local result = ClientState.Seat("SetChannel", ch.Id)
			if typeof(result) == "table" and result.Message then
				UIKit.Toast(tostring(result.Message), if result.Ok then ch.Color else UI.Pink)
			end
			refreshChannelCounts()
			refreshChips()
		end)
	end

	UIKit.Label(body, { Text = "2. 역할 선택", Pos = UDim2.fromScale(0, 0.25), Size = UDim2.fromScale(0.3, 0.06), Align = Enum.TextXAlignment.Left, Font = UI.FontBlack, Color = UI.Gold })

	local function roleCard(x: number, title: string, desc: string, image: string, color: Color3, onPick: () -> ())
		local card = UIKit.Panel(body, { Pos = UDim2.fromScale(x, 0.33), Size = UDim2.fromScale(0.485, 0.65), Image = "StageBackdrop", Stroke = color, Dim = 0.25 })
		local icon = UIKit.Image(card, { Image = image, Pos = UDim2.fromScale(0.5, 0.25), Anchor = Vector2.new(0.5, 0.5), Size = UDim2.fromScale(0.3, 0.32), Scale = Enum.ScaleType.Fit, Fallback = { color } })
		UIKit.Aspect(icon, 1)
		UIKit.Label(card, { Text = title, Pos = UDim2.fromScale(0.05, 0.45), Size = UDim2.fromScale(0.9, 0.13), Font = UI.FontBlack, Color = color })
		UIKit.Label(card, { Text = desc, Pos = UDim2.fromScale(0.07, 0.59), Size = UDim2.fromScale(0.86, 0.18), Font = UI.FontBody, Color = UI.SubText })
		local b = UIKit.Button(card, { Text = "선택", Pos = UDim2.fromScale(0.5, 0.88), Anchor = Vector2.new(0.5, 0.5), Size = UDim2.fromScale(0.6, 0.15), Color = color })
		b.Activated:Connect(onPick)
	end

	roleCard(0, "시청자로 입장", "무대를 관전하며 채팅·리액션·선물하기\n큰손 후원 피드와 방송 카메라를 즐겨요", "Camera", Color3.fromRGB(150, 120, 255), function()
		entryModal.Close()
		local result = ClientState.Seat("Viewer", nil)
		if typeof(result) == "table" and result.Message then
			UIKit.Toast(tostring(result.Message), Color3.fromRGB(180, 160, 255))
		end
		ClientState.Do("EnterBroadcast")
	end)
	roleCard(0.515, "플레이어(BJ)로 참여", "대표석 또는 01~10 좌석에 앉아\n채팅·시그 댄스 턴·직급전에 참여해요", "Mic", Color3.fromRGB(255, 120, 190), function()
		entryModal.Close()
		ClientState.Do("OpenRoleSelect")
	end)
end

local function buildProfileModal()
	profileModal = UIKit.Modal(gui, { Name = "Profile", Title = "📊 내 스탯 · 직급 정보", Size = UDim2.fromScale(0.6, 0.72), Aspect = 1.5 })
	profileBody = profileModal.Body
end

local function statCard(parent: Instance, index: number, title: string, value: string, icon: string, color: Color3)
	local col = (index - 1) % 4
	local row = (index - 1) // 4
	local f = Instance.new("Frame")
	f.Position = UDim2.fromScale(col * 0.25, row * 0.22)
	f.Size = UDim2.fromScale(0.235, 0.2)
	f.BackgroundColor3 = UI.Card
	f.BackgroundTransparency = 0.1
	f.Parent = parent
	UIKit.Corner(f, 0.12)
	UIKit.Stroke(f, color, 1.5, 0.2)
	local img = UIKit.Image(f, { Image = icon, Pos = UDim2.fromScale(0.05, 0.12), Size = UDim2.fromScale(0.3, 0.55), Scale = Enum.ScaleType.Fit, Fallback = { color } })
	UIKit.Aspect(img, 1)
	UIKit.Label(f, { Text = title, Pos = UDim2.fromScale(0.36, 0.1), Size = UDim2.fromScale(0.6, 0.3), Align = Enum.TextXAlignment.Left, Color = UI.SubText, Font = UI.Font })
	UIKit.Label(f, { Text = value, Pos = UDim2.fromScale(0.36, 0.42), Size = UDim2.fromScale(0.6, 0.45), Align = Enum.TextXAlignment.Left, Color = color, Font = UI.FontBlack })
end

local function openProfile()
	profileModal.Open()
	for _, c in profileBody:GetChildren() do
		c:Destroy()
	end
	local loading = UIKit.Label(profileBody, { Text = "불러오는 중...", Size = UDim2.fromScale(1, 0.1), Color = UI.SubText })
	local data = ClientState.Profile()
	loading:Destroy()
	if typeof(data) ~= "table" or data.Balloons == nil then
		UIKit.Label(profileBody, { Text = "정보를 불러오지 못했어요.", Size = UDim2.fromScale(1, 0.1), Color = UI.Pink })
		return
	end
	local att = if typeof(data.Attendance) == "table" then data.Attendance else { Total = 0, Streak = 0 }
	local grid = Instance.new("Frame")
	grid.BackgroundTransparency = 1
	grid.Size = UDim2.fromScale(1, 0.48)
	grid.Parent = profileBody
	statCard(grid, 1, "누적 별풍선", UIKit.Comma(data.Balloons), "Balloon", UI.Gold)
	statCard(grid, 2, "기여도", UIKit.Comma(data.Contribution), "Trophy", Color3.fromRGB(255, 170, 90))
	statCard(grid, 3, "직급 · 순위", ("%s · %s"):format(tostring(data.Tier), if (data.Rank or 0) > 0 then tostring(data.Rank) .. "위" else "-"), "CrownWhite", Color3.fromRGB(255, 140, 200))
	statCard(grid, 4, "댄스 레벨", ("Lv.%d"):format(tonumber(data.DanceLevel) or 1), "Sparkle", Color3.fromRGB(120, 255, 190))
	statCard(grid, 5, "코인", UIKit.Comma(data.Coins), "Coin", UI.Gold)
	statCard(grid, 6, "뽑기권", ("%d장"):format(tonumber(data.Tickets) or 0), "Ticket", Color3.fromRGB(255, 210, 90))
	statCard(grid, 7, "보유 시그", ("%d / %d종"):format(tonumber(data.SigCount) or 0, #SigCatalog.List), "Gift", Color3.fromRGB(190, 120, 255))
	statCard(grid, 8, "출석", ("연속 %d · 누적 %d일"):format(tonumber(att.Streak) or 0, tonumber(att.Total) or 0), "HeartRed", Color3.fromRGB(255, 120, 150))

	UIKit.Label(profileBody, {
		Text = ("👑 대표 명예의 전당 (최장 재임) · 내 최고 기록 %s%s"):format(UIKit.Clock(tonumber(data.BestReign) or 0), if data.IsCeo then " · 지금 대표석!" else ""),
		Pos = UDim2.fromScale(0, 0.5),
		Size = UDim2.fromScale(1, 0.07),
		Align = Enum.TextXAlignment.Left,
		Color = UI.Gold,
		Font = UI.FontBlack,
	})
	local list = Instance.new("Frame")
	list.BackgroundTransparency = 1
	list.Position = UDim2.fromScale(0, 0.59)
	list.Size = UDim2.fromScale(1, 0.41)
	list.Parent = profileBody
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0.015, 0)
	layout.Parent = list
	local fame = if typeof(data.HallOfFame) == "table" then data.HallOfFame else {}
	if #fame == 0 then
		UIKit.Label(list, { Text = "아직 기록이 없어요. 대표석에 앉아 첫 기록을 남겨 보세요!", Size = UDim2.fromScale(1, 0.15), Color = UI.SubText, Font = UI.FontBody })
	end
	for i, entry in fame do
		if i > 6 then
			break
		end
		local row = Instance.new("Frame")
		row.Size = UDim2.fromScale(1, 0.145)
		row.BackgroundColor3 = if i == 1 then Color3.fromRGB(90, 70, 30) else UI.Card
		row.BackgroundTransparency = 0.15
		row.Parent = list
		UIKit.Corner(row, 0.3)
		UIKit.Label(row, {
			Text = ("%d위  %s  ·  %s 재임  ·  %d회차"):format(i, tostring(entry.Name), UIKit.Clock(tonumber(entry.Seconds) or 0), tonumber(entry.Episode) or 0),
			Pos = UDim2.fromScale(0.03, 0.15),
			Size = UDim2.fromScale(0.94, 0.7),
			Align = Enum.TextXAlignment.Left,
			Color = if i == 1 then UI.Gold else UI.Text,
		})
	end
end

local function renderCosmetics(snapshot: any)
	for _, c in cosmeticList:GetChildren() do
		if c:IsA("Frame") then
			c:Destroy()
		end
	end
	if typeof(snapshot) ~= "table" or typeof(snapshot.Unlocked) ~= "table" then
		return
	end
	for i, item in Config.Items.Cosmetics do
		local equipped = snapshot.Head == item.Id or snapshot.Aura == item.Id
		local unlocked = snapshot.Unlocked[item.Id] == true
		local row = Instance.new("Frame")
		row.LayoutOrder = i
		row.Size = UDim2.new(1, -10, 0, 52)
		row.BackgroundColor3 = UI.Card
		row.BackgroundTransparency = if unlocked then 0.05 else 0.4
		row.Parent = cosmeticList
		UIKit.Corner(row, 0.2)
		UIKit.Stroke(row, if equipped then UI.Gold else (item.Color or UI.Line), if equipped then 2.5 else 1.2)
		local swatch = Instance.new("Frame")
		swatch.Position = UDim2.fromScale(0.02, 0.18)
		swatch.Size = UDim2.fromScale(0.06, 0.64)
		swatch.BackgroundColor3 = item.Color or Color3.fromRGB(60, 60, 70)
		swatch.Parent = row
		UIKit.Corner(swatch, 1)
		if item.Rainbow then
			UIKit.Gradient(swatch, { Color3.fromRGB(255, 80, 80), Color3.fromRGB(255, 230, 80), Color3.fromRGB(80, 255, 140), Color3.fromRGB(80, 160, 255), Color3.fromRGB(220, 90, 255) }, 0)
		end
		if item.Texture then
			local img = UIKit.Image(swatch, { Image = item.Texture, Pos = UDim2.fromScale(0.1, 0.1), Size = UDim2.fromScale(0.8, 0.8), Scale = Enum.ScaleType.Fit, Fallback = { item.Color } })
			UIKit.Aspect(img, 1)
		end
		local slotLabel = if item.Slot == "Head" then "머리띠" else "오라"
		UIKit.Label(row, { Text = ("[%s] %s"):format(slotLabel, item.Name), Pos = UDim2.fromScale(0.11, 0.08), Size = UDim2.fromScale(0.6, 0.5), Align = Enum.TextXAlignment.Left })
		local unlock = item.Unlock
		local need = if unlock.Kind == "Free"
			then "기본 지급"
			elseif unlock.Kind == "DanceLevel" then ("댄스 Lv.%d 해금"):format(unlock.Value)
			else ("누적 출석 %d일 해금"):format(unlock.Value)
		UIKit.Label(row, { Text = need, Pos = UDim2.fromScale(0.11, 0.58), Size = UDim2.fromScale(0.6, 0.34), Align = Enum.TextXAlignment.Left, Color = UI.SubText, Font = UI.FontBody })
		if equipped then
			UIKit.Label(row, { Text = "장착 중", Pos = UDim2.fromScale(0.75, 0.2), Size = UDim2.fromScale(0.22, 0.6), Color = UI.Gold, Font = UI.FontBlack })
		elseif unlocked then
			local b = UIKit.Button(row, { Text = "장착", Pos = UDim2.fromScale(0.76, 0.18), Size = UDim2.fromScale(0.21, 0.64), Color = Color3.fromRGB(70, 160, 110) })
			local id = item.Id
			b.Activated:Connect(function()
				local result = ClientState.Item("Equip", id)
				if typeof(result) == "table" then
					cosmeticMessage.Text = tostring(result.Message or "")
					renderCosmetics(result)
					if result.Ok then
						task.delay(0.4, rebuildShowcase)
					end
				end
			end)
		else
			UIKit.Label(row, { Text = "🔒 잠김", Pos = UDim2.fromScale(0.75, 0.2), Size = UDim2.fromScale(0.22, 0.6), Color = UI.SubText })
		end
	end
end

local function buildCosmeticModal()
	cosmeticModal = UIKit.Modal(gui, { Name = "Cosmetic", Title = "✨ 아이템 · 치장 설정", Size = UDim2.fromScale(0.5, 0.72), Aspect = 1.15 })
	local body = cosmeticModal.Body
	cosmeticMessage = UIKit.Label(body, { Text = "네온 머리띠와 오라를 장착하면 무대와 로비에서 바로 보여요. (FD 상점 아이템은 다음 업데이트)", Size = UDim2.fromScale(1, 0.06), Color = UI.SubText, Font = UI.FontBody })
	cosmeticList = Instance.new("ScrollingFrame")
	cosmeticList.Position = UDim2.fromScale(0, 0.08)
	cosmeticList.Size = UDim2.fromScale(1, 0.92)
	cosmeticList.BackgroundTransparency = 1
	cosmeticList.ScrollBarThickness = 6
	cosmeticList.AutomaticCanvasSize = Enum.AutomaticSize.Y
	cosmeticList.CanvasSize = UDim2.new()
	cosmeticList.Parent = body
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = cosmeticList
end

local function build()
	gui = UIKit.Screen("LobbyUI", 40, true)
	root = Instance.new("Frame")
	root.Name = "Root"
	root.Size = UDim2.fromScale(1, 1)
	root.BackgroundColor3 = Color3.fromRGB(8, 4, 14)
	root.Visible = false
	root.Parent = gui

	local bg = UIKit.Image(root, { Name = "Background", Image = "LobbyBackground", Transparency = 0.2, Fallback = { Color3.fromRGB(70, 20, 120), Color3.fromRGB(8, 4, 14) } })
	local bgScale = Instance.new("UIScale")
	bgScale.Parent = bg
	TweenService:Create(bgScale, TweenInfo.new(10, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Scale = 1.06 }):Play()
	local shade = Instance.new("Frame")
	shade.Size = UDim2.fromScale(1, 1)
	shade.BorderSizePixel = 0
	shade.BackgroundColor3 = Color3.new(0, 0, 0)
	shade.Parent = root
	UIKit.Gradient(shade, { Color3.new(0, 0, 0), Color3.new(0, 0, 0) }, 0, NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.2),
		NumberSequenceKeypoint.new(0.35, 0.75),
		NumberSequenceKeypoint.new(0.65, 0.75),
		NumberSequenceKeypoint.new(1, 0.2),
	}))

	-- 상단 바
	local title = UIKit.Label(root, { Text = "엑셀 방송 직급전  ·  LOBBY", Pos = UDim2.fromScale(0.03, 0.025), Size = UDim2.fromScale(0.3, 0.055), Align = Enum.TextXAlignment.Left, Font = UI.FontBlack })
	UIKit.Gradient(title, { Color3.fromRGB(255, 150, 220), Color3.fromRGB(255, 230, 150) }, 0)
	coinsChip = chip(root, 0.5, "Coin")
	ticketsChip = chip(root, 0.62, "Ticket", Color3.fromRGB(255, 210, 90))
	balloonsChip = chip(root, 0.74, "Balloon")
	local chFrame = Instance.new("Frame")
	chFrame.Position = UDim2.fromScale(0.86, 0.025)
	chFrame.Size = UDim2.fromScale(0.12, 0.055)
	chFrame.BackgroundColor3 = UI.PanelDark
	chFrame.BackgroundTransparency = 0.2
	chFrame.Parent = root
	UIKit.Corner(chFrame, 0.5)
	UIKit.Stroke(chFrame, UI.Line, 1.5)
	channelChip = UIKit.Label(chFrame, { Text = "채널 · 혼성", Pos = UDim2.fromScale(0.06, 0.15), Size = UDim2.fromScale(0.88, 0.7) })

	-- 왼쪽 메뉴
	local menu = Instance.new("Frame")
	menu.Name = "Menu"
	menu.BackgroundTransparency = 1
	menu.Position = UDim2.fromScale(0.035, 0.17)
	menu.Size = UDim2.fromScale(0.27, 0.7)
	menu.Parent = root
	local entries = {
		{ Text = "방송 입장 / 역할 선택", Color = Color3.fromRGB(255, 150, 40), Color2 = Color3.fromRGB(230, 60, 120), Icon = "Mic", Action = function()
			entryModal.Open()
			refreshChannelCounts()
		end },
		{ Text = "시그 가챠 & 장착", Color = Color3.fromRGB(170, 80, 240), Icon = "Gift", Action = function()
			ClientState.Do("OpenGacha")
		end },
		{ Text = "아이템 / 치장 설정", Color = Color3.fromRGB(60, 150, 230), Icon = "CrownWhite", Action = function()
			cosmeticModal.Open()
			renderCosmetics(ClientState.Item("Get", nil))
		end },
		{ Text = "접속 보상 다시보기", Color = Color3.fromRGB(70, 170, 120), Icon = "Coin", Action = function()
			ClientState.Do("OpenAttendance")
		end },
		{ Text = "내 스탯 / 직급 정보", Color = Color3.fromRGB(120, 100, 170), Icon = "Trophy", Action = openProfile },
	}
	for i, e in entries do
		local first = i == 1
		local b = UIKit.Button(menu, {
			Name = "Menu" .. i,
			Text = e.Text,
			Pos = UDim2.fromScale(0, if first then 0 else 0.2 + (i - 2) * 0.175),
			Size = UDim2.fromScale(1, if first then 0.17 else 0.14),
			Color = e.Color,
			Color2 = e.Color2,
			Icon = e.Icon,
			Stroke = if first then UI.Gold else nil,
		})
		b.Activated:Connect(e.Action)
		if first then
			local glow = b:FindFirstChildOfClass("UIStroke")
			if glow then
				glow.Thickness = 3
				TweenService:Create(glow, TweenInfo.new(0.8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Transparency = 0.6 }):Play()
			end
		end
	end

	-- 중앙 3D 쇼케이스
	local stage = Instance.new("Frame")
	stage.Name = "Showcase"
	stage.BackgroundTransparency = 1
	stage.Position = UDim2.fromScale(0.33, 0.1)
	stage.Size = UDim2.fromScale(0.36, 0.84)
	stage.Parent = root
	for i, x in { 0.25, 0.75 } do
		local cone = UIKit.Image(stage, { Image = "LightCone", Pos = UDim2.fromScale(x, -0.02), Anchor = Vector2.new(0.5, 0), Size = UDim2.fromScale(0.5, 0.85), Transparency = 0.6, Scale = Enum.ScaleType.Stretch, Color = if i == 1 then Color3.fromRGB(255, 160, 230) else Color3.fromRGB(150, 180, 255), Fallback = { Color3.fromRGB(255, 200, 255) } })
		cone.Rotation = if i == 1 then 14 else -14
		TweenService:Create(cone, TweenInfo.new(2.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Rotation = if i == 1 then 4 else -4 }):Play()
	end
	local floorGlow = UIKit.Image(stage, { Image = "StarBurst", Pos = UDim2.fromScale(0.5, 0.86), Anchor = Vector2.new(0.5, 0.5), Size = UDim2.fromScale(0.9, 0.22), Transparency = 0.35, Scale = Enum.ScaleType.Stretch, Color = Color3.fromRGB(220, 160, 255), Fallback = { Color3.fromRGB(200, 120, 255) } })
	TweenService:Create(floorGlow, TweenInfo.new(1.2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Size = UDim2.fromScale(0.75, 0.18) }):Play()

	viewport = Instance.new("ViewportFrame")
	viewport.Name = "Avatar"
	viewport.BackgroundTransparency = 1
	viewport.Size = UDim2.fromScale(1, 0.92)
	viewport.Ambient = Color3.fromRGB(150, 130, 190)
	viewport.LightColor = Color3.fromRGB(255, 225, 255)
	viewport.LightDirection = Vector3.new(-0.4, -1, -0.7)
	viewport.Parent = stage
	world = Instance.new("WorldModel")
	world.Parent = viewport
	vpCamera = Instance.new("Camera")
	vpCamera.FieldOfView = 36
	vpCamera.Parent = viewport
	viewport.CurrentCamera = vpCamera

	popupLayer = Instance.new("Frame")
	popupLayer.BackgroundTransparency = 1
	popupLayer.Size = UDim2.fromScale(1, 1)
	popupLayer.Parent = stage

	local tagFrame = Instance.new("Frame")
	tagFrame.AnchorPoint = Vector2.new(0.5, 0)
	tagFrame.Position = UDim2.fromScale(0.5, 0.92)
	tagFrame.Size = UDim2.fromScale(0.9, 0.065)
	tagFrame.BackgroundColor3 = UI.PanelDark
	tagFrame.BackgroundTransparency = 0.15
	tagFrame.Parent = stage
	UIKit.Corner(tagFrame, 0.5)
	UIKit.Stroke(tagFrame, Color3.fromRGB(255, 150, 220), 2)
	nameTag = UIKit.Label(tagFrame, { Text = player.DisplayName, Pos = UDim2.fromScale(0.04, 0.15), Size = UDim2.fromScale(0.92, 0.7), Font = UI.FontBlack })

	-- 오른쪽 대표 시그 카드
	local right = UIKit.Panel(root, { Name = "SigPanel", Pos = UDim2.fromScale(0.715, 0.17), Size = UDim2.fromScale(0.25, 0.7), Image = "PanelBackground", Stroke = Color3.fromRGB(255, 180, 90) })
	UIKit.Label(right, { Text = "내 대표 시그", Pos = UDim2.fromScale(0.06, 0.03), Size = UDim2.fromScale(0.88, 0.06), Align = Enum.TextXAlignment.Left, Font = UI.FontBlack, Color = UI.Gold })
	sigCardHolder = Instance.new("Frame")
	sigCardHolder.Name = "Card"
	sigCardHolder.Position = UDim2.fromScale(0.06, 0.11)
	sigCardHolder.Size = UDim2.fromScale(0.88, 0.36)
	sigCardHolder.BackgroundColor3 = Color3.fromRGB(10, 6, 20)
	sigCardHolder.ClipsDescendants = true
	sigCardHolder.Parent = right
	UIKit.Corner(sigCardHolder, 0, 10)
	UIKit.Stroke(sigCardHolder, Color3.fromRGB(255, 220, 120), 2)
	sigCardArt = UIKit.Image(sigCardHolder, { Name = "Art", Image = "" })
	sigNameLabel = UIKit.Label(sigCardHolder, { Name = "SigName", Text = "", Pos = UDim2.fromScale(0.05, 0.3), Size = UDim2.fromScale(0.9, 0.4), Font = UI.FontBlack, Z = 5 })
	local nameStroke = Instance.new("UIStroke")
	nameStroke.Thickness = 3
	nameStroke.Parent = sigNameLabel
	sigGradeLabel = UIKit.Label(right, { Text = "", Pos = UDim2.fromScale(0.06, 0.49), Size = UDim2.fromScale(0.88, 0.055), Font = UI.FontBlack })
	sigInfoLabel = UIKit.Label(right, { Text = "", Pos = UDim2.fromScale(0.06, 0.56), Size = UDim2.fromScale(0.88, 0.16), Color = UI.SubText, Font = UI.FontBody })
	previewButton = UIKit.Button(right, { Text = "댄스 미리보기", Pos = UDim2.fromScale(0.06, 0.75), Size = UDim2.fromScale(0.88, 0.1), Color = Color3.fromRGB(255, 110, 180), Icon = "Sparkle" })
	previewButton.Activated:Connect(startPreview)
	local gachaButton = UIKit.Button(right, { Text = "시그 뽑기 / 장착", Pos = UDim2.fromScale(0.06, 0.87), Size = UDim2.fromScale(0.88, 0.1), Color = Color3.fromRGB(150, 70, 230), Icon = "Ticket" })
	gachaButton.Activated:Connect(function()
		ClientState.Do("OpenGacha")
	end)

	buildEntryModal()
	buildProfileModal()
	buildCosmeticModal()
end

-- ============================================================
-- Public API
-- ============================================================

local function setVisible(visible: boolean)
	root.Visible = visible
	if visible then
		refreshChips()
		refreshSigCard()
		if not showcaseModel then
			rebuildShowcase()
		end
		-- 처음 로비에 들어오면 역할·채널 선택 창을 바로 띄운다
		if not enteredOnce then
			enteredOnce = true
			task.delay(0.6, function()
				if root.Visible then
					entryModal.Open()
					refreshChannelCounts()
				end
			end)
		end
	else
		entryModal.Close()
		profileModal.Close()
		cosmeticModal.Close()
	end
end

function LobbyUI.Init()
	if started then
		return
	end
	started = true
	build()

	ClientState.Changed:Connect(function(screen: string)
		setVisible(screen == "Lobby")
	end)
	ClientState.Register("OpenEntry", function()
		entryModal.Open()
		refreshChannelCounts()
	end)
	ClientState.Register("OpenProfile", openProfile)
	ClientState.Register("OpenCosmetic", function()
		cosmeticModal.Open()
		renderCosmetics(ClientState.Item("Get", nil))
	end)

	player.CharacterAdded:Connect(function()
		rebuildShowcase()
	end)
	player:GetAttributeChangedSignal(Gacha.EquippedIdAttribute):Connect(refreshSigCard)
	player:GetAttributeChangedSignal(Gacha.TicketAttribute):Connect(refreshChips)
	player:GetAttributeChangedSignal(Config.Channels.Attribute):Connect(function()
		refreshChips()
		refreshChannelCounts()
	end)
	player:GetAttributeChangedSignal("Tier"):Connect(refreshChips)
	player:GetAttributeChangedSignal(Config.DanceExp.LevelAttribute):Connect(refreshChips)
	ReplicatedStorage:GetAttributeChangedSignal(Config.Broadcast.Attributes.ChannelCounts):Connect(refreshChannelCounts)
	task.spawn(function()
		local stats = player:WaitForChild("leaderstats", 30)
		if not stats then
			return
		end
		for _, name in { Config.Economy.CoinStatName, Config.Leaderboard.StatName } do
			local v = stats:WaitForChild(name, 30)
			if v and v:IsA("NumberValue") then
				v.Changed:Connect(refreshChips)
			end
		end
		refreshChips()
	end)

	-- 쇼케이스 카메라: 천천히 좌우로 흔들리며 아바타를 비춘다
	RunService.RenderStepped:Connect(function(dt)
		if not root.Visible then
			return
		end
		orbit += dt * 0.35
		local angle = math.sin(orbit) * math.rad(28)
		local dist = 10
		local pos = Vector3.new(math.sin(angle) * dist, 1.2, math.cos(angle) * dist)
		vpCamera.CFrame = CFrame.lookAt(pos, Vector3.new(0, 0.3, 0))
	end)
end

return LobbyUI
