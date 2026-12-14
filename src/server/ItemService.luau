--!strict
-- src/server/ItemService.luau
-- 교환 · 선물 · 치장 (서버 권위). 클라이언트 ShopUI/LobbyUI가 Remotes.Functions.ItemRequest로 요청한다.
--  - 교환: 코인 -> 시그 뽑기권 (Config.Items.Exchange)
--  - 선물하기: 보낸 사람 코인으로 지금 무대 주인공(시그 퍼포머, 없으면 대표석 주인)에게 응원 선물을 보낸다.
--      별풍선은 오가지 않는다(System-Only Donations). 대신 스튜디오 텐션 + 진행 중 시그 호응 점수가 오르고,
--      보낸 사람의 기여도가 쌓이며, 모두에게 선물 연출(Remotes.GiftFx)이 뜬다.
--  - 치장: 네온 머리띠(Head) / 파티클 오라(Aura). 해금 조건 = 무료 / 댄스 레벨 / 누적 출석일. 장착은 캐릭터에 바로 붙는다.
-- 무지개 머리띠 색 순환은 클라이언트(DanceFxUI)가 CollectionService 태그 "RainbowCosmetic"를 보고 로컬로 돌린다.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local EconomyService = require(script.Parent.EconomyService)
local ChatHypeService = require(script.Parent.ChatHypeService)
local SeatService = require(script.Parent.SeatService)
local SigTurnService = require(script.Parent.SigTurnService)
local AttendanceService = require(script.Parent.AttendanceService)
local BroadcastService = require(script.Parent.BroadcastService)

local ItemService = {}

local Items = Config.Items
local started = false
local lastRequestAt: { [Player]: number } = {}
local giftRemote: RemoteEvent

local RAINBOW_TAG = "RainbowCosmetic"

local function findCosmetic(id: string): any?
	for _, c in Items.Cosmetics do
		if c.Id == id then
			return c
		end
	end
	return nil
end

local function isUnlocked(player: Player, cosmetic: any): boolean
	local unlock = cosmetic.Unlock
	if not unlock or unlock.Kind == "Free" then
		return true
	elseif unlock.Kind == "DanceLevel" then
		local level = player:GetAttribute(Config.DanceExp.LevelAttribute)
		return typeof(level) == "number" and level >= unlock.Value
	elseif unlock.Kind == "Attendance" then
		return AttendanceService.GetInfo(player).Total >= unlock.Value
	end
	return false
end

local function snapshot(player: Player, ok: boolean, message: string?): any
	local unlocked: { [string]: boolean } = {}
	for _, c in Items.Cosmetics do
		unlocked[c.Id] = isUnlocked(player, c)
	end
	return {
		Ok = ok,
		Message = message,
		Coins = EconomyService.GetCoins(player),
		Tickets = EconomyService.GetTickets(player),
		Head = player:GetAttribute(Items.EquippedHeadAttribute) or "none_head",
		Aura = player:GetAttribute(Items.EquippedAuraAttribute) or "none_aura",
		Unlocked = unlocked,
	}
end

-- ============================================================
-- 치장 부착
-- ============================================================

local function weldTo(part: BasePart, anchor: BasePart)
	part.Anchored = false
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Massless = true
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = anchor
	weld.Part1 = part
	weld.Parent = part
end

local function buildHeadband(character: Model, cosmetic: any)
	local head = character:FindFirstChild("Head")
	if not (head and head:IsA("BasePart")) then
		return
	end
	local model = Instance.new("Model")
	model.Name = "CosmeticHead"
	local radius = math.max(head.Size.X, head.Size.Y) * 0.6
	local segments = 11
	for i = 0, segments - 1 do
		-- 머리 위로 귀에서 귀까지 반원 아치
		local theta = math.pi * (i + 0.5) / segments
		local x = math.cos(theta) * radius
		local y = math.sin(theta) * radius * 0.95 + head.Size.Y * 0.1
		local seg = Instance.new("Part")
		seg.Name = "Band" .. i
		seg.Size = Vector3.new(radius * math.pi / segments * 1.15, 0.14, 0.32)
		seg.Material = Enum.Material.Neon
		seg.Color = cosmetic.Color or Color3.new(1, 1, 1)
		seg.CFrame = head.CFrame * CFrame.new(x, y, 0) * CFrame.Angles(0, 0, theta + math.pi / 2)
		seg.Parent = model
		weldTo(seg, head)
		if cosmetic.Rainbow then
			seg:SetAttribute("RainbowOffset", i / segments)
			CollectionService:AddTag(seg, RAINBOW_TAG)
		end
	end
	-- 양쪽 네온 별 장식
	for _, side in { -1, 1 } do
		local star = Instance.new("Part")
		star.Name = "Charm"
		star.Shape = Enum.PartType.Ball
		star.Size = Vector3.new(0.38, 0.38, 0.38)
		star.Material = Enum.Material.Neon
		star.Color = cosmetic.Color or Color3.new(1, 1, 1)
		star.CFrame = head.CFrame * CFrame.new(side * radius * 0.62, radius * 0.95 + head.Size.Y * 0.1, 0)
		star.Parent = model
		weldTo(star, head)
		if cosmetic.Rainbow then
			star:SetAttribute("RainbowOffset", if side > 0 then 0.5 else 0)
			CollectionService:AddTag(star, RAINBOW_TAG)
		end
	end
	model.Parent = character
end

local function buildAura(character: Model, cosmetic: any)
	local root = character:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		return
	end
	local texture = (Config.Assets.Images :: any)[cosmetic.Texture or ""]
	local attachment = Instance.new("Attachment")
	attachment.Name = "CosmeticAura"
	attachment.Parent = root

	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = "AuraParticles"
	emitter.Texture = if typeof(texture) == "string" and texture ~= "" then texture else "rbxasset://textures/particles/sparkles_main.dds"
	emitter.Color = ColorSequence.new(cosmetic.Color or Color3.new(1, 1, 1))
	emitter.LightEmission = 0.6
	emitter.Rate = 7
	emitter.Lifetime = NumberRange.new(1.2, 1.9)
	emitter.Speed = NumberRange.new(0.8, 1.8)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Acceleration = Vector3.new(0, 1.2, 0)
	emitter.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.45), NumberSequenceKeypoint.new(1, 0.05) })
	emitter.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(1, 1) })
	emitter.RotSpeed = NumberRange.new(-60, 60)
	emitter.Parent = attachment

	local light = Instance.new("PointLight")
	light.Name = "AuraLight"
	light.Color = cosmetic.Color or Color3.new(1, 1, 1)
	light.Range = 6
	light.Brightness = 0.6
	light.Parent = attachment
end

local function applyCosmetics(player: Player)
	local character = player.Character
	if not character then
		return
	end
	local oldHead = character:FindFirstChild("CosmeticHead")
	if oldHead then
		oldHead:Destroy()
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	local oldAura = root and root:FindFirstChild("CosmeticAura")
	if oldAura then
		oldAura:Destroy()
	end

	local headId = player:GetAttribute(Items.EquippedHeadAttribute)
	local head = if typeof(headId) == "string" then findCosmetic(headId) else nil
	if head and head.Color then
		buildHeadband(character, head)
	end
	local auraId = player:GetAttribute(Items.EquippedAuraAttribute)
	local aura = if typeof(auraId) == "string" then findCosmetic(auraId) else nil
	if aura and aura.Texture then
		buildAura(character, aura)
	end
end

-- ============================================================
-- 요청 처리
-- ============================================================

local function exchange(player: Player, id: any): any
	for _, option in Items.Exchange do
		if option.Id == id then
			if not EconomyService.TrySpendCoins(player, option.Coins) then
				return snapshot(player, false, ("코인이 부족해요. %d코인이 필요해요."):format(option.Coins))
			end
			EconomyService.AddTickets(player, option.Tickets)
			return snapshot(player, true, ("%s 교환 완료!"):format(option.Label))
		end
	end
	return snapshot(player, false, "없는 교환 항목이에요.")
end

local function gift(player: Player, giftId: any): any
	local def = nil
	for _, g in Items.Gifts do
		if g.Id == giftId then
			def = g
		end
	end
	if not def then
		return snapshot(player, false, "없는 선물이에요.")
	end
	local target = SigTurnService.GetCurrentPerformer() or SeatService.GetThroneOwner()
	if not target then
		return snapshot(player, false, "지금 무대에 주인공이 없어요. 시그 턴이나 대표석 착석을 기다려 주세요.")
	end
	if target == player then
		return snapshot(player, false, "나 자신에게는 선물할 수 없어요.")
	end
	if not EconomyService.TrySpendCoins(player, def.Cost) then
		return snapshot(player, false, ("코인이 부족해요. %s은(는) %d코인이에요."):format(def.Name, def.Cost))
	end
	ChatHypeService.AddTension(def.Tension)
	SigTurnService.AddHype(def.Hype)
	EconomyService.AddContribution(player, def.Contribution)
	local channel = player:GetAttribute(Config.Channels.Attribute)
	giftRemote:FireAllClients({
		Sender = player.DisplayName,
		SenderChannel = if typeof(channel) == "string" then channel else Config.Channels.Default,
		Target = target.DisplayName,
		TargetPlayer = target,
		GiftId = def.Id,
		Count = 1,
		Episode = BroadcastService.GetEpisode(),
	})
	return snapshot(player, true, ("%s님에게 %s 선물! (텐션 +%d)"):format(target.DisplayName, def.Name, def.Tension))
end

local function equip(player: Player, id: any): any
	local cosmetic = if typeof(id) == "string" then findCosmetic(id) else nil
	if not cosmetic then
		return snapshot(player, false, "없는 치장 아이템이에요.")
	end
	if not isUnlocked(player, cosmetic) then
		local unlock = cosmetic.Unlock
		local need = if unlock.Kind == "DanceLevel"
			then ("댄스 Lv.%d"):format(unlock.Value)
			else ("누적 출석 %d일"):format(unlock.Value)
		return snapshot(player, false, ("%s 달성 시 해금돼요."):format(need))
	end
	local attr = if cosmetic.Slot == "Head" then Items.EquippedHeadAttribute else Items.EquippedAuraAttribute
	player:SetAttribute(attr, cosmetic.Id)
	applyCosmetics(player)
	return snapshot(player, true, ("[%s] 장착!"):format(cosmetic.Name))
end

local function onInvoke(player: Player, action: any, arg: any): any
	if action == "Get" then
		return snapshot(player, true, nil)
	end
	local now = os.clock()
	if now - (lastRequestAt[player] or 0) < Items.RequestCooldown then
		return snapshot(player, false, "조금 천천히 눌러 주세요.")
	end
	lastRequestAt[player] = now
	if action == "Exchange" then
		return exchange(player, arg)
	elseif action == "Gift" then
		return gift(player, arg)
	elseif action == "Equip" then
		return equip(player, arg)
	end
	return snapshot(player, false, "잘못된 요청이에요.")
end

-- ============================================================
-- Public API
-- ============================================================

function ItemService.Init()
	if started then
		return
	end
	started = true
	giftRemote = Remotes.GetEvent(Remotes.Names.GiftFx)
	Remotes.GetFunction(Remotes.Functions.ItemRequest).OnServerInvoke = onInvoke

	local function setup(player: Player)
		if player:GetAttribute(Items.EquippedHeadAttribute) == nil then
			player:SetAttribute(Items.EquippedHeadAttribute, "hb_pink")
		end
		if player:GetAttribute(Items.EquippedAuraAttribute) == nil then
			player:SetAttribute(Items.EquippedAuraAttribute, "none_aura")
		end
		player.CharacterAppearanceLoaded:Connect(function()
			applyCosmetics(player)
		end)
		if player.Character then
			task.defer(applyCosmetics, player)
		end
	end
	Players.PlayerAdded:Connect(setup)
	for _, player in Players:GetPlayers() do
		setup(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		lastRequestAt[player] = nil
	end)
end

return ItemService
