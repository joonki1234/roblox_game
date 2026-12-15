--!strict
-- src/client/LobbyUI.luau
-- 3D 캐릭터 쇼케이스 로비 (럭셔리 퍼플 테마).
--  - 상단: 금빛 타이틀 로고(엑셀 직급전: 시그의 신) + 재화 칩(코인·뽑기권·별풍선·채널). Roblox 기본 상단 바(TopInset) 아래에 배치
--  - 왼쪽 메뉴: [방송 입장] [피지컬 강화] [시그 뽑기] [치장] [접속 보상] [내 정보]
--  - 중앙: 내 아바타 전신 3D ViewportFrame (WorldModel + Animator) + 보라 네온 받침대 + 이름·직급·피지컬 등급 명패
--      · 복제본은 정면(+Z, 카메라 쪽)을 보게 세우고, LocalTransparencyModifier를 0으로 되돌려 몸 파트가 전부 보이게 한다
--      · 몸 파트가 비어 있으면(머리 장식만 뜨는 불완전 복제) 아바타 정보로 새 R15 모델을 만들어 대신 세운다
--      · ViewportFrame은 PointLight/SpotLight를 그리지 않으므로 Ambient + 정면 위쪽 방향광으로 밝기를 보정한다
--      · 카메라는 몸 파트 경계 상자에 맞춰 전신이 들어오게 거리를 계산하고 좌우로 천천히 흔든다
--      · 피지컬 강화(Config.Physique)로 외형이 바뀌면(PhysiqueStamp) 쇼케이스를 다시 만든다
--  - 오른쪽: 대표 시그 카드 + [댄스 미리보기]
--  - 방송 입장 창: 채널(혼성 / 남자 플레이어 / 여자 플레이어) + 역할(시청자 / 플레이어 BJ)
--      시청자 -> 바로 방송 HUD / 플레이어 -> 좌석 배치도(RoleSelectUI)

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
local PH = Config.Physique
local player = Players.LocalPlayer
local rng = Random.new()

-- 쇼케이스 기준: 캐릭터는 원점에서 +Z(카메라 쪽)를 바라본다
local SHOWCASE_PIVOT = CFrame.Angles(0, math.pi, 0)

local started = false
local gui: ScreenGui
local root: Frame
local viewport: ViewportFrame
local world: WorldModel
local vpCamera: Camera
local showcaseModel: Model? = nil
local showcaseAnimator: Animator? = nil
local pedestal: Model? = nil
local currentTrack: AnimationTrack? = nil
local popupLayer: Frame
local nameTag: TextLabel
local tierTag: TextLabel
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
-- 카메라 프레이밍 (rebuildShowcase가 계산)
local frameCenter = Vector3.new(0, 0.3, 0)
local frameDistance = 10

local function physiqueGradeText(): string
	local total = player:GetAttribute(PH.LevelAttribute)
	local n = if typeof(total) == "number" then total else 0
	local pick = PH.Grades[1]
	for _, g in PH.Grades do
		if n >= g.Min then
			pick = g
		end
	end
	return "피지컬 " .. pick.Name
end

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

-- 몸 파트(악세서리 제외) 경계 -> 카메라 중심·거리, 받침대 높이
local function fitCamera(model: Model): number
	local minV = Vector3.new(math.huge, math.huge, math.huge)
	local maxV = Vector3.new(-math.huge, -math.huge, -math.huge)
	local found = false
	for _, d in model:GetChildren() do
		if d:IsA("BasePart") and d.Name ~= "HumanoidRootPart" then
			local half = d.Size / 2
			minV = minV:Min(d.Position - half)
			maxV = maxV:Max(d.Position + half)
			found = true
		end
	end
	if not found then
		local cf, size = model:GetBoundingBox()
		minV = cf.Position - size / 2
		maxV = cf.Position + size / 2
	end
	local height = (maxV.Y - minV.Y) + 0.6 -- 머리 장식·받침대 여유
	local width = maxV.X - minV.X
	frameCenter = Vector3.new(0, (minV.Y + maxV.Y) / 2 - 0.1, 0)
	local halfFov = math.rad(vpCamera.FieldOfView / 2)
	local abs = viewport.AbsoluteSize
	local aspect = if abs.Y > 0 then abs.X / abs.Y else 0.6
	local byHeight = (height / 2) * 1.12 / math.tan(halfFov)
	local byWidth = (width / 2) * 1.6 / (math.tan(halfFov) * math.max(0.3, aspect))
	frameDistance = math.max(byHeight, byWidth, 6)
	return minV.Y
end

local function buildPedestal(footY: number)
	local old = pedestal
	if old then
		old:Destroy()
	end
	local m = Instance.new("Model")
	m.Name = "Pedestal"
	local base = Instance.new("Part")
	base.Shape = Enum.PartType.Cylinder
	base.Anchored = true
	base.Size = Vector3.new(0.5, 5.2, 5.2)
	base.CFrame = CFrame.new(0, footY - 0.25, 0) * CFrame.Angles(0, 0, math.rad(90))
	base.Color = UI.Plum
	base.Material = Enum.Material.SmoothPlastic
	base.Parent = m
	local ring = Instance.new("Part")
	ring.Shape = Enum.PartType.Cylinder
	ring.Anchored = true
	ring.Size = Vector3.new(0.12, 5.6, 5.6)
	ring.CFrame = CFrame.new(0, footY - 0.42, 0) * CFrame.Angles(0, 0, math.rad(90))
	ring.Color = UI.NeonPurple
	ring.Material = Enum.Material.Neon
	ring.Parent = m
	local top = Instance.new("Part")
	top.Shape = Enum.PartType.Cylinder
	top.Anchored = true
	top.Size = Vector3.new(0.04, 4.4, 4.4)
	top.CFrame = CFrame.new(0, footY + 0.01, 0) * CFrame.Angles(0, 0, math.rad(90))
	top.Color = UI.Gold
	top.Material = Enum.Material.Neon
	top.Transparency = 0.55
	top.Parent = m
	m.Parent = world
	pedestal = m
end

local function waitForBody(character: Model)
	local deadline = os.clock() + 8
	while os.clock() < deadline do
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		local torso = character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")
		if humanoid and torso and player:HasAppearanceLoaded() then
			break
		end
		task.wait(0.2)
	end
	task.wait(0.5) -- 악세서리·스케일 적용 여유
end

local function rebuildShowcase()
	rebuildToken += 1
	local token = rebuildToken
	task.spawn(function()
		local character = player.Character or player.CharacterAdded:Wait()
		waitForBody(character)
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
		local model, animator = CharacterClone.Animated(character, SHOWCASE_PIVOT)
		-- 몸 파트가 거의 없으면(머리 장식만 뜨는 경우) 아바타 정보로 새 모델을 만든다
		if not model or CharacterClone.VisibleBodyParts(model) < 3 then
			local fresh = CharacterClone.FromUserId(player.UserId, character)
			if fresh then
				if model then
					model:Destroy()
				end
				model = fresh
				animator = CharacterClone.PrepareAnimated(fresh, SHOWCASE_PIVOT)
			end
		end
		if not model or token ~= rebuildToken then
			if model then
				model:Destroy()
			end
			return
		end
		model.Parent = world
		showcaseModel = model
		showcaseAnimator = animator
		buildPedestal(fitCamera(model))
		previewing = false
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
	sigCardArt = UIKit.Image(sigCardHolder, { Name = "Art", Image = art, Transparency = 0.1, Color = UI.Lavender:Lerp(Color3.new(1, 1, 1), 0.5), Fallback = { UI.Violet, UI.PanelDark } })
	sigCardArt.ZIndex = 1
	UIKit.Corner(sigCardArt, 0, 10)
	sigNameLabel.Text = def.Name
	sigNameLabel.TextColor3 = Color3.new(1, 1, 1)
	local strokeObj = sigNameLabel:FindFirstChildOfClass("UIStroke")
	if strokeObj then
		strokeObj.Color = def.ThemeColor or color
	end
	sigGradeLabel.Text = ("%s · 별풍선 %s"):format(Gacha.GradeLabels[def.Rarity] or def.Rarity, UIKit.Comma(def.Balloons))
	sigGradeLabel.TextColor3 = color:Lerp(UI.Gold, 0.35)
	local perk = Config.SigPerks[def.Rarity]
	sigInfoLabel.Text = if perk then perk.Summary else ""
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
	channelChip.Text = spec.Label
	local tier = player:GetAttribute("Tier")
	local level = player:GetAttribute(Config.DanceExp.LevelAttribute)
	nameTag.Text = player.DisplayName
	tierTag.Text = ("%s  ·  댄스 Lv.%d  ·  %s"):format(
		if typeof(tier) == "string" then tier else "인턴",
		if typeof(level) == "number" then level else 1,
		physiqueGradeText()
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
		card.Count.Text = ("%d명"):format(tonumber(counts[id]) or 0)
		UIKit.SetSelected(card.Button, id == mine)
	end
end

-- ============================================================
-- 화면 구성
-- ============================================================

local function buildEntryModal()
	entryModal = UIKit.Modal(gui, { Name = "Entry", Title = "방송 입장", Size = UDim2.fromScale(0.6, 0.66), Aspect = 1.65 })
	local body = entryModal.Body
	UIKit.Label(body, { Text = "채널", Pos = UDim2.fromScale(0, 0), Size = UDim2.fromScale(0.3, 0.06), Align = Enum.TextXAlignment.Left, Font = UI.FontBlack, Color = UI.Gold })
	for i, ch in Config.Channels.List do
		local b = UIKit.Button(body, {
			Name = "Channel_" .. ch.Id,
			Text = ch.Label,
			Pos = UDim2.fromScale((i - 1) * 0.34, 0.08),
			Size = UDim2.fromScale(0.32, 0.14),
			Style = "Ghost",
		})
		local text = b:FindFirstChild("Text")
		if text and text:IsA("TextLabel") then
			text.Position = UDim2.fromScale(0.16, 0.1)
			text.Size = UDim2.fromScale(0.74, 0.5)
		end
		-- 채널 색은 작은 점으로만 (버튼 몸통은 보라 통일)
		local dot = Instance.new("Frame")
		dot.AnchorPoint = Vector2.new(0, 0.5)
		dot.Position = UDim2.fromScale(0.07, 0.35)
		dot.Size = UDim2.fromScale(0.06, 0.2)
		dot.BackgroundColor3 = ch.Color
		dot.ZIndex = b.ZIndex + 2
		dot.Parent = b
		UIKit.Corner(dot, 1)
		UIKit.Aspect(dot, 1)
		local count = UIKit.Label(b, { Text = "0명", Pos = UDim2.fromScale(0.1, 0.62), Size = UDim2.fromScale(0.8, 0.26), Font = UI.FontBody, Color = UI.SubText, Z = b.ZIndex + 2 })
		channelCards[ch.Id] = { Button = b, Count = count }
		b.Activated:Connect(function()
			local result = ClientState.Seat("SetChannel", ch.Id)
			if typeof(result) == "table" and result.Message and not result.Ok then
				UIKit.Toast(tostring(result.Message), UI.Pink)
			end
			refreshChannelCounts()
			refreshChips()
		end)
	end

	UIKit.Label(body, { Text = "역할", Pos = UDim2.fromScale(0, 0.27), Size = UDim2.fromScale(0.3, 0.06), Align = Enum.TextXAlignment.Left, Font = UI.FontBlack, Color = UI.Gold })

	local function roleCard(x: number, title: string, desc: string, image: string, style: string, onPick: () -> ())
		local card = UIKit.Panel(body, { Pos = UDim2.fromScale(x, 0.35), Size = UDim2.fromScale(0.485, 0.63), Image = "StageBackdrop", Stroke = if style == "Gold" then UI.Gold else UI.Lavender })
		local icon = UIKit.Image(card, { Image = image, Pos = UDim2.fromScale(0.5, 0.27), Anchor = Vector2.new(0.5, 0.5), Size = UDim2.fromScale(0.3, 0.34), Scale = Enum.ScaleType.Fit, Color = UI.Gold:Lerp(Color3.new(1, 1, 1), 0.3), Fallback = { UI.Violet } })
		UIKit.Aspect(icon, 1)
		UIKit.Label(card, { Text = title, Pos = UDim2.fromScale(0.05, 0.48), Size = UDim2.fromScale(0.9, 0.14), Font = UI.FontBlack })
		UIKit.Label(card, { Text = desc, Pos = UDim2.fromScale(0.08, 0.63), Size = UDim2.fromScale(0.84, 0.09), Font = UI.FontBody, Color = UI.SubText })
		local b = UIKit.Button(card, { Text = "선택", Pos = UDim2.fromScale(0.5, 0.86), Anchor = Vector2.new(0.5, 0.5), Size = UDim2.fromScale(0.6, 0.15), Style = style })
		b.Activated:Connect(onPick)
	end

	roleCard(0, "시청자", "관전 · 채팅 · 선물", "Camera", "Primary", function()
		entryModal.Close()
		local result = ClientState.Seat("Viewer", nil)
		if typeof(result) == "table" and result.Message and not result.Ok then
			UIKit.Toast(tostring(result.Message), UI.Pink)
		end
		ClientState.Do("EnterBroadcast")
	end)
	roleCard(0.515, "플레이어 (BJ)", "좌석 착석 · 시그 댄스 · 직급전", "Mic", "Gold", function()
		entryModal.Close()
		ClientState.Do("OpenRoleSelect")
	end)
end

local function buildProfileModal()
	profileModal = UIKit.Modal(gui, { Name = "Profile", Title = "내 정보", Size = UDim2.fromScale(0.6, 0.72), Aspect = 1.5 })
	profileBody = profileModal.Body
end

local function statCard(parent: Instance, index: number, title: string, value: string, icon: string, color: Color3)
	local col = (index - 1) % 4
	local row = (index - 1) // 4
	local f = Instance.new("Frame")
	f.Position = UDim2.fromScale(col * 0.25, row * 0.22)
	f.Size = UDim2.fromScale(0.235, 0.2)
	f.BackgroundColor3 = Color3.new(1, 1, 1)
	f.BackgroundTransparency = 0.05
	f.Parent = parent
	UIKit.Corner(f, 0.12)
	UIKit.Gradient(f, { UI.Card, UI.PanelDark }, 90)
	UIKit.Stroke(f, color:Lerp(UI.Lavender, 0.6), 1.5, 0.2)
	local img = UIKit.Image(f, { Image = icon, Pos = UDim2.fromScale(0.05, 0.12), Size = UDim2.fromScale(0.3, 0.55), Scale = Enum.ScaleType.Fit, Color = UI.Gold:Lerp(Color3.new(1, 1, 1), 0.3), Fallback = { UI.Violet } })
	UIKit.Aspect(img, 1)
	UIKit.Label(f, { Text = title, Pos = UDim2.fromScale(0.36, 0.1), Size = UDim2.fromScale(0.6, 0.3), Align = Enum.TextXAlignment.Left, Color = UI.SubText, Font = UI.Font })
	UIKit.Label(f, { Text = value, Pos = UDim2.fromScale(0.36, 0.42), Size = UDim2.fromScale(0.6, 0.45), Align = Enum.TextXAlignment.Left, Color = UI.Text, Font = UI.FontBlack })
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
	statCard(grid, 2, "기여도", UIKit.Comma(data.Contribution), "Trophy", UI.Gold)
	statCard(grid, 3, "직급 · 순위", ("%s · %s"):format(tostring(data.Tier), if (data.Rank or 0) > 0 then tostring(data.Rank) .. "위" else "-"), "CrownWhite", UI.Lavender)
	statCard(grid, 4, "댄스 레벨", ("Lv.%d"):format(tonumber(data.DanceLevel) or 1), "Sparkle", UI.Lavender)
	statCard(grid, 5, "피지컬", physiqueGradeText(), "StarBurst", UI.Gold)
	statCard(grid, 6, "보유 시그", ("%d / %d"):format(tonumber(data.SigCount) or 0, #SigCatalog.List), "Gift", UI.Lavender)
	statCard(grid, 7, "출석", ("연속 %d · 누적 %d"):format(tonumber(att.Streak) or 0, tonumber(att.Total) or 0), "HeartRed", UI.Lavender)
	statCard(grid, 8, "최고 재임", UIKit.Clock(tonumber(data.BestReign) or 0), "Crown", UI.Gold)

	UIKit.Label(profileBody, {
		Text = "대표 명예의 전당",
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
		UIKit.Label(list, { Text = "기록 없음", Size = UDim2.fromScale(1, 0.15), Color = UI.SubText, Font = UI.FontBody })
	end
	for i, entry in fame do
		if i > 6 then
			break
		end
		local row = Instance.new("Frame")
		row.Size = UDim2.fromScale(1, 0.145)
		row.BackgroundColor3 = if i == 1 then UI.GoldDeep:Lerp(UI.Plum, 0.4) else UI.Card
		row.BackgroundTransparency = 0.15
		row.Parent = list
		UIKit.Corner(row, 0.3)
		UIKit.Label(row, {
			Text = ("%d   %s   %s   %d회차"):format(i, tostring(entry.Name), UIKit.Clock(tonumber(entry.Seconds) or 0), tonumber(entry.Episode) or 0),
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
		swatch.BackgroundColor3 = item.Color or UI.Plum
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
			then "기본"
			elseif unlock.Kind == "DanceLevel" then ("댄스 Lv.%d"):format(unlock.Value)
			else ("출석 %d일"):format(unlock.Value)
		UIKit.Label(row, { Text = need, Pos = UDim2.fromScale(0.11, 0.58), Size = UDim2.fromScale(0.6, 0.34), Align = Enum.TextXAlignment.Left, Color = UI.SubText, Font = UI.FontBody })
		if equipped then
			UIKit.Label(row, { Text = "장착 중", Pos = UDim2.fromScale(0.75, 0.2), Size = UDim2.fromScale(0.22, 0.6), Color = UI.Gold, Font = UI.FontBlack })
		elseif unlocked then
			local b = UIKit.Button(row, { Text = "장착", Pos = UDim2.fromScale(0.76, 0.18), Size = UDim2.fromScale(0.21, 0.64) })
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
			UIKit.Label(row, { Text = "🔒", Pos = UDim2.fromScale(0.75, 0.2), Size = UDim2.fromScale(0.22, 0.6), Color = UI.SubText })
		end
	end
end

local function buildCosmeticModal()
	cosmeticModal = UIKit.Modal(gui, { Name = "Cosmetic", Title = "치장", Size = UDim2.fromScale(0.5, 0.72), Aspect = 1.15 })
	local body = cosmeticModal.Body
	cosmeticMessage = UIKit.Label(body, { Text = "", Size = UDim2.fromScale(1, 0.06), Color = UI.SubText, Font = UI.FontBody })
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
	root.BackgroundColor3 = UI.PanelDark
	root.Visible = false
	root.Parent = gui

	local bg = UIKit.Image(root, { Name = "Background", Image = "LobbyBackground", Transparency = 0.35, Color = UI.Lavender, Fallback = { UI.Plum, UI.PanelDark } })
	local bgScale = Instance.new("UIScale")
	bgScale.Parent = bg
	TweenService:Create(bgScale, TweenInfo.new(10, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Scale = 1.06 }):Play()
	local shade = Instance.new("Frame")
	shade.Size = UDim2.fromScale(1, 1)
	shade.BorderSizePixel = 0
	shade.BackgroundColor3 = UI.DeepPurple
	shade.Parent = root
	UIKit.Gradient(shade, { UI.PanelDark, UI.DeepPurple }, 0, NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.15),
		NumberSequenceKeypoint.new(0.35, 0.7),
		NumberSequenceKeypoint.new(0.65, 0.7),
		NumberSequenceKeypoint.new(1, 0.15),
	}))

	-- 상단: Roblox 기본 상단 바(메뉴·채팅 버튼) 아래로 내린다
	local inset = UIKit.TopInset()
	local top = Instance.new("Frame")
	top.Name = "TopBar"
	top.BackgroundTransparency = 1
	top.Position = UDim2.new(0.02, 0, 0, inset + 6)
	top.Size = UDim2.new(0.96, 0, 0.07, 0)
	top.Parent = root
	local logo = UIKit.TitleLogo(top, { Pos = UDim2.fromScale(0, 0), Size = UDim2.fromScale(0.26, 1), Compact = true })
	logo.Name = "Logo"
	coinsChip = UIKit.Chip(top, { Pos = UDim2.fromScale(0.5, 0.12), Size = UDim2.fromScale(0.11, 0.76), Icon = "Coin" })
	ticketsChip = UIKit.Chip(top, { Pos = UDim2.fromScale(0.62, 0.12), Size = UDim2.fromScale(0.11, 0.76), Icon = "Ticket", IconColor = UI.Gold })
	balloonsChip = UIKit.Chip(top, { Pos = UDim2.fromScale(0.74, 0.12), Size = UDim2.fromScale(0.11, 0.76), Icon = "Balloon" })
	channelChip = UIKit.Chip(top, { Pos = UDim2.fromScale(0.86, 0.12), Size = UDim2.fromScale(0.14, 0.76), Icon = "Mic", IconColor = UI.Lavender })

	-- 왼쪽 메뉴
	local menu = Instance.new("Frame")
	menu.Name = "Menu"
	menu.BackgroundTransparency = 1
	menu.Position = UDim2.new(0.035, 0, 0.2, 0)
	menu.Size = UDim2.fromScale(0.22, 0.68)
	menu.Parent = root
	local entries = {
		{ Text = "방송 입장", Style = "Gold", Icon = "Mic", Action = function()
			entryModal.Open()
			refreshChannelCounts()
		end },
		{ Text = "피지컬 강화", Icon = "StarBurst", Action = function()
			ClientState.Do("OpenPhysique")
		end },
		{ Text = "시그 뽑기", Icon = "Ticket", Action = function()
			ClientState.Do("OpenGacha")
		end },
		{ Text = "치장", Icon = "CrownWhite", Action = function()
			cosmeticModal.Open()
			renderCosmetics(ClientState.Item("Get", nil))
		end },
		{ Text = "접속 보상", Icon = "Gift", Action = function()
			ClientState.Do("OpenAttendance")
		end },
		{ Text = "내 정보", Icon = "Trophy", Action = openProfile },
	}
	for i, e in entries do
		local first = i == 1
		local b = UIKit.Button(menu, {
			Name = "Menu" .. i,
			Text = e.Text,
			Pos = UDim2.fromScale(0, if first then 0 else 0.19 + (i - 2) * 0.16),
			Size = UDim2.fromScale(1, if first then 0.16 else 0.13),
			Style = e.Style,
			Icon = e.Icon,
		})
		b.Activated:Connect(e.Action)
		if first then
			local glow = b:FindFirstChildOfClass("UIStroke")
			if glow then
				glow.Thickness = 2.5
				TweenService:Create(glow, TweenInfo.new(0.9, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Transparency = 0.65 }):Play()
			end
		end
	end

	-- 중앙 3D 쇼케이스
	local stage = Instance.new("Frame")
	stage.Name = "Showcase"
	stage.BackgroundTransparency = 1
	stage.Position = UDim2.new(0.3, 0, 0, inset + 6)
	stage.Size = UDim2.new(0.4, 0, 0.94, -(inset + 6))
	stage.Parent = root
	for i, x in { 0.22, 0.78 } do
		local cone = UIKit.Image(stage, { Image = "LightCone", Pos = UDim2.fromScale(x, 0.02), Anchor = Vector2.new(0.5, 0), Size = UDim2.fromScale(0.5, 0.85), Transparency = 0.65, Scale = Enum.ScaleType.Stretch, Color = if i == 1 then UI.Lavender else UI.Gold:Lerp(UI.Lavender, 0.5), Fallback = { UI.Lavender } })
		if cone:IsA("Frame") then
			cone.BackgroundTransparency = 1
		end
		cone.Rotation = if i == 1 then 14 else -14
		TweenService:Create(cone, TweenInfo.new(2.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Rotation = if i == 1 then 4 else -4 }):Play()
	end

	viewport = Instance.new("ViewportFrame")
	viewport.Name = "Avatar"
	viewport.BackgroundTransparency = 1
	viewport.Size = UDim2.fromScale(1, 0.88)
	-- ViewportFrame 조명: Ambient(그림자 쪽 밝기) + 정면 위에서 비추는 방향광 1개. 캐릭터가 어둡게 묻히지 않게 밝게 잡는다.
	viewport.Ambient = Color3.fromRGB(205, 196, 228)
	viewport.LightColor = Color3.fromRGB(255, 248, 240)
	viewport.LightDirection = Vector3.new(-0.3, -0.55, -1)
	viewport.Parent = stage
	world = Instance.new("WorldModel")
	world.Parent = viewport
	vpCamera = Instance.new("Camera")
	vpCamera.FieldOfView = 30
	vpCamera.Parent = viewport
	viewport.CurrentCamera = vpCamera

	popupLayer = Instance.new("Frame")
	popupLayer.BackgroundTransparency = 1
	popupLayer.Size = UDim2.fromScale(1, 1)
	popupLayer.Parent = stage

	local tagFrame = Instance.new("Frame")
	tagFrame.AnchorPoint = Vector2.new(0.5, 0)
	tagFrame.Position = UDim2.fromScale(0.5, 0.885)
	tagFrame.Size = UDim2.fromScale(0.78, 0.1)
	tagFrame.BackgroundColor3 = Color3.new(1, 1, 1)
	tagFrame.BackgroundTransparency = 0.08
	tagFrame.Parent = stage
	UIKit.Corner(tagFrame, 0.3)
	UIKit.Gradient(tagFrame, { UI.Plum, UI.DeepPurple }, 90)
	UIKit.Stroke(tagFrame, UI.Gold, 1.8, 0.15)
	nameTag = UIKit.Label(tagFrame, { Text = player.DisplayName, Pos = UDim2.fromScale(0.05, 0.08), Size = UDim2.fromScale(0.9, 0.5), Font = UI.FontBlack })
	tierTag = UIKit.Label(tagFrame, { Text = "", Pos = UDim2.fromScale(0.05, 0.58), Size = UDim2.fromScale(0.9, 0.32), Font = UI.FontBody, Color = UI.Gold })

	-- 오른쪽 대표 시그 카드
	local right = UIKit.Panel(root, { Name = "SigPanel", Pos = UDim2.fromScale(0.735, 0.2), Size = UDim2.fromScale(0.235, 0.6), Stroke = UI.Gold })
	UIKit.Label(right, { Text = "대표 시그", Pos = UDim2.fromScale(0.07, 0.035), Size = UDim2.fromScale(0.86, 0.065), Align = Enum.TextXAlignment.Left, Font = UI.FontBlack, Color = UI.Gold })
	sigCardHolder = Instance.new("Frame")
	sigCardHolder.Name = "Card"
	sigCardHolder.Position = UDim2.fromScale(0.07, 0.13)
	sigCardHolder.Size = UDim2.fromScale(0.86, 0.46)
	sigCardHolder.BackgroundColor3 = UI.PanelDark
	sigCardHolder.ClipsDescendants = true
	sigCardHolder.Parent = right
	UIKit.Corner(sigCardHolder, 0, 10)
	UIKit.Stroke(sigCardHolder, UI.Gold, 2)
	sigCardArt = UIKit.Image(sigCardHolder, { Name = "Art", Image = "" })
	sigNameLabel = UIKit.Label(sigCardHolder, { Name = "SigName", Text = "", Pos = UDim2.fromScale(0.05, 0.3), Size = UDim2.fromScale(0.9, 0.4), Font = UI.FontBlack, Z = 5 })
	local nameStroke = Instance.new("UIStroke")
	nameStroke.Thickness = 3
	nameStroke.Parent = sigNameLabel
	sigGradeLabel = UIKit.Label(right, { Text = "", Pos = UDim2.fromScale(0.07, 0.62), Size = UDim2.fromScale(0.86, 0.065), Font = UI.FontBlack })
	sigInfoLabel = UIKit.Label(right, { Text = "", Pos = UDim2.fromScale(0.07, 0.7), Size = UDim2.fromScale(0.86, 0.09), Color = UI.SubText, Font = UI.FontBody })
	previewButton = UIKit.Button(right, { Text = "댄스 미리보기", Pos = UDim2.fromScale(0.07, 0.83), Size = UDim2.fromScale(0.86, 0.12), Icon = "Sparkle" })
	previewButton.Activated:Connect(startPreview)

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
		-- 처음 로비에 들어오면 방송 입장 창을 바로 띄운다
		if not enteredOnce then
			enteredOnce = true
			task.delay(0.8, function()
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
	ClientState.Register("RebuildShowcase", function()
		task.delay(0.6, rebuildShowcase)
	end)

	player.CharacterAdded:Connect(function()
		rebuildShowcase()
	end)
	player.CharacterAppearanceLoaded:Connect(function()
		rebuildShowcase()
	end)
	-- 피지컬 강화로 바디 스케일이 바뀌면 복제본을 새로 만든다 (서버 스케일이 복제될 시간을 조금 준다)
	player:GetAttributeChangedSignal(PH.StampAttribute):Connect(function()
		refreshChips()
		task.delay(0.7, rebuildShowcase)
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
	viewport:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		local model = showcaseModel
		if model then
			fitCamera(model)
		end
	end)

	-- 쇼케이스 카메라: 전신 프레이밍을 유지하며 좌우로 천천히 흔든다
	RunService.RenderStepped:Connect(function(dt)
		if not root.Visible then
			return
		end
		orbit += dt * 0.35
		local angle = math.sin(orbit) * math.rad(25)
		local pos = frameCenter + Vector3.new(math.sin(angle) * frameDistance, 0.6, math.cos(angle) * frameDistance)
		vpCamera.CFrame = CFrame.lookAt(pos, frameCenter)
	end)
end

return LobbyUI
