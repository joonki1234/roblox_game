--!strict
-- src/server/ItemService.luau
-- 교환 · 선물 · 치장 (서버 권위). 클라이언트 ShopUI/LobbyUI가 Remotes.Functions.ItemRequest로 요청한다.
--  - 교환: 코인 -> 시그 뽑기권 (Config.Items.Exchange)
--  - 선물하기(아이템 탭): 보낸 사람 코인으로 지금 무대 주인공(시그 퍼포머, 없으면 대표석 주인)에게 응원 선물을 보낸다.
--      아이템 선물은 별풍선을 옮기지 않는다. 대신 스튜디오 텐션 + 진행 중 시그 호응 점수가 오르고,
--      보낸 사람의 기여도가 쌓이며, 모두에게 선물 연출(Remotes.GiftFx)이 뜬다.
--  - 시그 선물(2026-12-16, "SigGift"): BJ 최대 3명 + 시그 1종을 골라 그 시그 가격(별풍선 100~5,000개) x 인원만큼
--      내 별풍선을 지불하면, 받는 BJ마다 별풍선이 적립되고 그 시그 턴이 예약돼 바로(앞 순서가 끝나면) 터진다.
--  - 치장(FD 상점): 머리(Head: 네온 머리띠·네온 크라운·천사 링) / 등(Back: 홀로그램 날개) / 소품(Prop: 골든 스탠드 마이크)
--      / 오라(Aura: 파티클 오라·VIP 골드 링·갤럭시 소용돌이·보라 불꽃·네온 번개).
--      해금 조건 = 무료 / 댄스 레벨 / 누적 출석일 / 코인 1회 구매("Buy") / 로벅스(MonetizationService.GrantCosmetic). 장착은 캐릭터에 바로 붙는다.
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
local DonationService = require(script.Parent.DonationService)
local SigCatalog = require(ReplicatedStorage.Shared.SigCatalog)
local RunService = game:GetService("RunService")
local TextService = game:GetService("TextService")

local ItemService = {}

local Items = Config.Items
local started = false
local lastRequestAt: { [Player]: number } = {}
local giftRemote: RemoteEvent
local notifyRemote: RemoteEvent

local function notifyAll(text: string)
	if notifyRemote then
		notifyRemote:FireAllClients(text)
	end
end

local RAINBOW_TAG = "RainbowCosmetic"
local owned: { [Player]: { [string]: boolean } } = {} -- 코인·로벅스로 산 치장 (로벅스 구매분은 MonetizationService가 DataStore에서 다시 넣어 준다)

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
	elseif unlock.Kind == "Coins" or unlock.Kind == "Robux" then
		local mine = owned[player]
		return mine ~= nil and mine[cosmetic.Id] == true
	end
	return false
end

local function slotAttr(slot: string): string
	return Items.SlotAttributes[slot] or Items.EquippedAuraAttribute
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
		Back = player:GetAttribute(slotAttr("Back")) or "none_back",
		Prop = player:GetAttribute(slotAttr("Prop")) or "none_prop",
		Pet = player:GetAttribute(slotAttr("Pet")) or "none_pet",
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

local function neonPart(model: Model, name: string, size: Vector3, color: Color3, cframe: CFrame, anchor: BasePart, rainbow: boolean?, offset: number?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Material = Enum.Material.Neon
	p.Color = color
	p.CastShadow = false
	p.CFrame = cframe
	p.Parent = model
	weldTo(p, anchor)
	if rainbow then
		p:SetAttribute("RainbowOffset", offset or 0)
		CollectionService:AddTag(p, RAINBOW_TAG)
	end
	return p
end

-- 네온 크라운: 머리 위 원형 밴드 + 뾰족한 보석 기둥 5개
local function buildCrown(character: Model, cosmetic: any)
	local head = character:FindFirstChild("Head")
	if not (head and head:IsA("BasePart")) then
		return
	end
	local model = Instance.new("Model")
	model.Name = "CosmeticHead"
	local color = cosmetic.Color or Color3.new(1, 1, 1)
	local accent = cosmetic.Accent or Color3.new(1, 1, 1)
	local radius = math.max(head.Size.X, head.Size.Z) * 0.42
	local top = head.Size.Y * 0.5 + 0.12
	local segments = 14
	for i = 0, segments - 1 do
		local a = math.pi * 2 * i / segments
		local cf = head.CFrame * CFrame.new(math.cos(a) * radius, top, math.sin(a) * radius) * CFrame.Angles(0, -a, 0)
		neonPart(model, "Band" .. i, Vector3.new(0.12, 0.22, radius * math.pi * 2 / segments * 1.1), color, cf, head, cosmetic.Rainbow, i / segments)
	end
	for i = 0, 4 do
		local a = math.pi * 2 * i / 5 + math.pi / 2
		local base = head.CFrame * CFrame.new(math.cos(a) * radius, top + 0.28, math.sin(a) * radius)
		neonPart(model, "Spike" .. i, Vector3.new(0.12, 0.42, 0.12), color, base * CFrame.Angles(0, 0, 0), head, cosmetic.Rainbow, i / 5)
		local gem = neonPart(model, "Gem" .. i, Vector3.new(0.2, 0.2, 0.2), accent, base * CFrame.new(0, 0.3, 0), head)
		gem.Shape = Enum.PartType.Ball
	end
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 5
	light.Brightness = 0.7
	light.Parent = model:FindFirstChild("Gem0")
	model.Parent = character
end

-- 천사 링: 머리 위에 떠 있는 빛나는 링
local function buildHalo(character: Model, cosmetic: any)
	local head = character:FindFirstChild("Head")
	if not (head and head:IsA("BasePart")) then
		return
	end
	local model = Instance.new("Model")
	model.Name = "CosmeticHead"
	local radius = math.max(head.Size.X, head.Size.Z) * 0.45
	local segments = 16
	for i = 0, segments - 1 do
		local a = math.pi * 2 * i / segments
		local cf = head.CFrame * CFrame.new(math.cos(a) * radius, head.Size.Y * 0.5 + 0.7, math.sin(a) * radius) * CFrame.Angles(0, -a, 0)
		neonPart(model, "Ring" .. i, Vector3.new(0.1, 0.1, radius * math.pi * 2 / segments * 1.15), cosmetic.Color or Color3.new(1, 1, 1), cf, head)
	end
	local light = Instance.new("PointLight")
	light.Color = cosmetic.Color or Color3.new(1, 1, 1)
	light.Range = 6
	light.Brightness = 0.8
	light.Parent = model:FindFirstChild("Ring0")
	model.Parent = character
end

-- 홀로그램 날개: 등 뒤 양쪽으로 펼친 반투명 네온 깃털 5장씩
local function buildWings(character: Model, cosmetic: any)
	local torso = character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")
	if not (torso and torso:IsA("BasePart")) then
		return
	end
	local model = Instance.new("Model")
	model.Name = "CosmeticBack"
	local color = cosmetic.Color or Color3.new(1, 1, 1)
	local accent = cosmetic.Accent or color
	local back = torso.CFrame * CFrame.new(0, torso.Size.Y * 0.2, torso.Size.Z * 0.5 + 0.15)
	for _, side in { -1, 1 } do
		for i = 0, 4 do
			local length = 2.6 - i * 0.32
			local angle = math.rad(18 + i * 16)
			local feather = back
				* CFrame.new(side * 0.25, 0, 0)
				* CFrame.Angles(0, side * math.rad(-12), side * angle)
				* CFrame.new(side * length / 2, 0, 0)
			local p = neonPart(model, ("Feather%d_%d"):format(side, i), Vector3.new(length, 0.42 - i * 0.04, 0.06), color:Lerp(accent, i / 4), feather, torso, cosmetic.Rainbow, i / 5 + (if side > 0 then 0.5 else 0))
			p.Transparency = 0.25
		end
	end
	local glow = Instance.new("PointLight")
	glow.Color = color
	glow.Range = 7
	glow.Brightness = 0.8
	glow.Parent = model:FindFirstChildWhichIsA("BasePart")
	model.Parent = character
end

-- 골든 스탠드 마이크: 캐릭터 앞쪽 바닥에 선 스탠드 마이크 (캐릭터를 따라다닌다)
local function buildStandMic(character: Model, cosmetic: any)
	local root = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not (root and root:IsA("BasePart") and humanoid) then
		return
	end
	local model = Instance.new("Model")
	model.Name = "CosmeticProp"
	local color = cosmetic.Color or Color3.new(1, 1, 1)
	local dark = cosmetic.Accent or Color3.new(0.1, 0.1, 0.1)
	local floorY = -(root.Size.Y / 2 + humanoid.HipHeight)
	local base = root.CFrame * CFrame.new(0.9, floorY, -1.6)
	local function metal(name: string, size: Vector3, cf: CFrame, c: Color3, shape: Enum.PartType?)
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.Color = c
		p.Material = Enum.Material.Metal
		p.Reflectance = 0.3
		p.CastShadow = false
		p.CFrame = cf
		if shape then
			p.Shape = shape
		end
		p.Parent = model
		weldTo(p, root)
		return p
	end
	metal("Base", Vector3.new(0.12, 1.1, 1.1), base * CFrame.new(0, 0.06, 0) * CFrame.Angles(0, 0, math.rad(90)), color, Enum.PartType.Cylinder)
	metal("Pole", Vector3.new(0.12, 4.2, 0.12), base * CFrame.new(0, 2.15, 0), color)
	metal("Arm", Vector3.new(0.1, 0.9, 0.1), base * CFrame.new(0, 4.3, 0.3) * CFrame.Angles(math.rad(-50), 0, 0), color)
	local head = metal("MicHead", Vector3.new(0.42, 0.42, 0.42), base * CFrame.new(0, 4.62, 0.62), dark, Enum.PartType.Ball)
	local ring = neonPart(model, "Glow", Vector3.new(0.1, 0.5, 0.5), color, base * CFrame.new(0, 4.62, 0.62) * CFrame.Angles(0, 0, math.rad(90)), root)
	ring.Shape = Enum.PartType.Cylinder
	ring.Transparency = 0.3
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 5
	light.Brightness = 0.6
	light.Parent = head
	model.Parent = character
end

-- 오라 스타일 (VIP 링 / 갤럭시 소용돌이 / 보라 불꽃 / 네온 번개): CosmeticFx 모델 + 파티클
local function buildFx(character: Model, cosmetic: any)
	local root = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not (root and root:IsA("BasePart") and humanoid) then
		return
	end
	local color = cosmetic.Color or Color3.new(1, 1, 1)
	local accent = cosmetic.Accent or color
	local feetY = -(root.Size.Y / 2 + humanoid.HipHeight) + 0.08
	local model = Instance.new("Model")
	model.Name = "CosmeticFx"
	local style = cosmetic.Style
	if style == "VipRing" then
		-- 발밑 황금 링 2겹
		for ringIndex, radius in { 2.0, 2.5 } do
			local segments = 20
			for i = 0, segments - 1 do
				local a = math.pi * 2 * i / segments
				local cf = root.CFrame * CFrame.new(math.cos(a) * radius, feetY, math.sin(a) * radius) * CFrame.Angles(0, -a, 0)
				local p = neonPart(model, ("Ring%d_%d"):format(ringIndex, i), Vector3.new(0.12, 0.06, radius * math.pi * 2 / segments * 1.1), if ringIndex == 1 then color else accent, cf, root)
				p.Transparency = 0.15
			end
		end
	end
	model.Parent = character

	local attachment = Instance.new("Attachment")
	attachment.Name = "CosmeticAura"
	attachment.Parent = root
	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = "AuraParticles"
	emitter.LightEmission = 0.8
	emitter.Color = ColorSequence.new(color, accent)
	emitter.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(1, 1) })
	if style == "Flame" then
		emitter.Texture = "rbxasset://textures/particles/fire_main.dds"
		emitter.Rate = 28
		emitter.Lifetime = NumberRange.new(0.6, 1)
		emitter.Speed = NumberRange.new(2, 4)
		emitter.SpreadAngle = Vector2.new(25, 25)
		emitter.Acceleration = Vector3.new(0, 4, 0)
		emitter.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.2), NumberSequenceKeypoint.new(1, 0.1) })
		attachment.Position = Vector3.new(0, feetY + 0.3, 0)
	elseif style == "Lightning" then
		emitter.Texture = "rbxasset://textures/particles/sparkles_main.dds"
		emitter.Rate = 18
		emitter.Lifetime = NumberRange.new(0.15, 0.3)
		emitter.Speed = NumberRange.new(6, 10)
		emitter.SpreadAngle = Vector2.new(180, 180)
		emitter.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 0) })
		local light = Instance.new("PointLight")
		light.Color = color
		light.Range = 8
		light.Brightness = 1.2
		light.Parent = attachment
	elseif style == "Swirl" then
		local texture = (Config.Assets.Images :: any)[cosmetic.Texture or ""]
		emitter.Texture = if typeof(texture) == "string" and texture ~= "" then texture else "rbxasset://textures/particles/sparkles_main.dds"
		emitter.Rate = 20
		emitter.Lifetime = NumberRange.new(1.5, 2.2)
		emitter.Speed = NumberRange.new(1, 1.5)
		emitter.SpreadAngle = Vector2.new(180, 15)
		emitter.Acceleration = Vector3.new(0, 1.5, 0)
		emitter.RotSpeed = NumberRange.new(120, 240)
		emitter.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 0.05) })
		emitter.Shape = Enum.ParticleEmitterShape.Cylinder
		emitter.ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface
		attachment.Position = Vector3.new(0, feetY + 1, 0)
	else -- VipRing
		local texture = (Config.Assets.Images :: any)[cosmetic.Texture or ""]
		emitter.Texture = if typeof(texture) == "string" and texture ~= "" then texture else "rbxasset://textures/particles/sparkles_main.dds"
		emitter.Rate = 12
		emitter.Lifetime = NumberRange.new(1.2, 2)
		emitter.Speed = NumberRange.new(1, 2)
		emitter.SpreadAngle = Vector2.new(180, 180)
		emitter.Acceleration = Vector3.new(0, 1.5, 0)
		emitter.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 0.05) })
		local light = Instance.new("PointLight")
		light.Color = color
		light.Range = 8
		light.Brightness = 0.9
		light.Parent = attachment
	end
	emitter.Parent = attachment
end

-- 펫: 어깨 옆에 떠 있는 네온 컴패니언 (Orb / Cube / Diamond / Heart / Star) + 반짝이 + 빛
local function buildPet(character: Model, cosmetic: any)
	local root = character:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		return
	end
	local model = Instance.new("Model")
	model.Name = "CosmeticPet"
	local color = cosmetic.Color or Color3.new(1, 1, 1)
	local center = root.CFrame * CFrame.new(2.2, 1.6, 0.6)
	local shape = cosmetic.Shape or "Orb"
	local core: Part
	if shape == "Cube" then
		core = neonPart(model, "Core", Vector3.new(0.8, 0.8, 0.8), color, center * CFrame.Angles(math.rad(35), math.rad(45), 0), root)
	elseif shape == "Diamond" then
		core = neonPart(model, "Core", Vector3.new(0.75, 0.75, 0.75), color, center * CFrame.Angles(math.rad(45), 0, math.rad(45)), root)
		core.Material = Enum.Material.Glass
		core.Transparency = 0.15
	elseif shape == "Heart" then
		core = neonPart(model, "Core", Vector3.new(0.6, 0.6, 0.35), color, center * CFrame.Angles(0, 0, math.rad(45)), root)
		for _, side in { -1, 1 } do
			local lobe = neonPart(model, "Lobe", Vector3.new(0.62, 0.62, 0.35), color, center * CFrame.new(side * 0.22, 0.24, 0), root)
			lobe.Shape = Enum.PartType.Cylinder
			lobe.CFrame = center * CFrame.new(side * 0.22, 0.24, 0) * CFrame.Angles(0, math.rad(90), 0)
		end
	elseif shape == "Star" then
		core = neonPart(model, "Core", Vector3.new(0.9, 0.22, 0.22), color, center, root)
		neonPart(model, "Arm1", Vector3.new(0.9, 0.22, 0.22), color, center * CFrame.Angles(0, 0, math.rad(72)), root)
		neonPart(model, "Arm2", Vector3.new(0.9, 0.22, 0.22), color, center * CFrame.Angles(0, 0, math.rad(144)), root)
	else
		core = neonPart(model, "Core", Vector3.new(0.8, 0.8, 0.8), color, center, root)
		core.Shape = Enum.PartType.Ball
	end
	local sparkle = Instance.new("ParticleEmitter")
	sparkle.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparkle.Color = ColorSequence.new(color, Color3.new(1, 1, 1))
	sparkle.LightEmission = 0.8
	sparkle.Rate = 6
	sparkle.Lifetime = NumberRange.new(0.6, 1)
	sparkle.Speed = NumberRange.new(0.3, 0.8)
	sparkle.SpreadAngle = Vector2.new(180, 180)
	sparkle.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(1, 0) })
	sparkle.Parent = core
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 5
	light.Brightness = 0.8
	light.Parent = core
	model.Parent = character
end

local function applyCosmetics(player: Player)
	local character = player.Character
	if not character then
		return
	end
	for _, name in Items.ModelNames do
		local old = character:FindFirstChild(name)
		if old then
			old:Destroy()
		end
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	local oldAura = root and root:FindFirstChild("CosmeticAura")
	if oldAura then
		oldAura:Destroy()
	end

	local function equipped(slot: string): any?
		local id = player:GetAttribute(slotAttr(slot))
		return if typeof(id) == "string" then findCosmetic(id) else nil
	end
	local head = equipped("Head")
	if head and head.Color then
		if head.Style == "Crown" then
			buildCrown(character, head)
		elseif head.Style == "Halo" then
			buildHalo(character, head)
		else
			buildHeadband(character, head)
		end
	end
	local back = equipped("Back")
	if back and back.Style == "Wings" then
		buildWings(character, back)
	end
	local prop = equipped("Prop")
	if prop and prop.Style == "StandMic" then
		buildStandMic(character, prop)
	end
	local pet = equipped("Pet")
	if pet and pet.Style == "Pet" then
		buildPet(character, pet)
	end
	local aura = equipped("Aura")
	if aura and aura.Style then
		buildFx(character, aura)
	elseif aura and aura.Texture then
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

-- 선물 받을 수 있는 BJ: 좌석(대표석 포함)에 앉은 플레이어
local function isSeatedBJ(target: Player): boolean
	if SeatService.GetThroneOwner() == target then
		return true
	end
	for _, info in SeatService.GetSeatInfos() do
		if info.Owner == target then
			return true
		end
	end
	return false
end

-- arg: 선물 Id(문자열, 무대 주인공에게 1개) 또는 { Id, Targets = { UserId, ... }(최대 3명), Count(1~100) }
local function gift(player: Player, arg: any): any
	local giftId = if typeof(arg) == "table" then arg.Id else arg
	local def = nil
	for _, g in Items.Gifts do
		if g.Id == giftId then
			def = g
		end
	end
	if not def then
		return snapshot(player, false, "없는 선물이에요.")
	end
	local count = if typeof(arg) == "table" and typeof(arg.Count) == "number" then math.clamp(math.floor(arg.Count), 1, Items.GiftMaxCount) else 1
	local targets: { Player } = {}
	if typeof(arg) == "table" and typeof(arg.Targets) == "table" then
		for _, id in arg.Targets do
			local p = if typeof(id) == "number" then Players:GetPlayerByUserId(id) else nil
			if p and p ~= player and isSeatedBJ(p) and not table.find(targets, p) and #targets < Items.GiftMaxTargets then
				table.insert(targets, p)
			end
		end
	else
		local host = SigTurnService.GetCurrentPerformer() or SeatService.GetThroneOwner()
		if host and host ~= player then
			table.insert(targets, host)
		end
	end
	if #targets == 0 then
		return snapshot(player, false, "선물 받을 BJ를 골라 주세요. (나 자신은 안 돼요)")
	end
	local total = def.Cost * count * #targets
	if not EconomyService.TrySpendCoins(player, total) then
		return snapshot(player, false, ("코인이 부족해요. %s %d개 x %d명 = %s코인"):format(def.Name, count, #targets, tostring(total)))
	end
	local units = count * #targets
	ChatHypeService.AddTension(math.min(def.Tension * units, Items.GiftMaxTension))
	SigTurnService.AddHype(math.min(def.Hype * units, Config.SigTurn.MaxHype))
	EconomyService.AddContribution(player, def.Contribution * units)
	local channel = player:GetAttribute(Config.Channels.Attribute)
	local names = {}
	for _, target in targets do
		table.insert(names, target.DisplayName)
		giftRemote:FireAllClients({
			Sender = player.DisplayName,
			SenderChannel = if typeof(channel) == "string" then channel else Config.Channels.Default,
			Target = target.DisplayName,
			TargetPlayer = target,
			GiftId = def.Id,
			Count = count,
			Episode = BroadcastService.GetEpisode(),
		})
	end
	return snapshot(player, true, ("%s님에게 %s %d개 선물!"):format(table.concat(names, ", "), def.Name, count))
end

-- 후원 멘트: 길이 제한 -> Roblox 텍스트 필터(모두에게 보여 주는 방송용). 필터가 실패하면 멘트 없이 보낸다.
local function filterGiftMessage(player: Player, raw: any): string?
	if typeof(raw) ~= "string" then
		return nil
	end
	local text = string.gsub(string.gsub(raw, "[%c]", " "), "^%s+", "")
	text = string.gsub(text, "%s+$", "")
	if text == "" then
		return nil
	end
	local maxLen = Config.SigGift.MessageMaxLength
	local ok, len = pcall(utf8.len, text)
	if ok and typeof(len) == "number" and len > maxLen then
		text = string.sub(text, 1, (utf8.offset(text, maxLen + 1) or (#text + 1)) - 1)
	elseif not ok or len == nil then
		return nil -- 깨진 UTF-8
	end
	local success, result = pcall(function()
		local filtered = TextService:FilterStringAsync(text, player.UserId, Enum.TextFilterContext.PublicChat)
		return filtered:GetNonChatStringForBroadcastAsync()
	end)
	if not success or typeof(result) ~= "string" or result == "" then
		return nil
	end
	return result
end

-- arg: { SigId, Targets = { UserId, ... }(최대 Config.SigGift.MaxTargets), Message = 후원 멘트(선택) }
local function sigGift(player: Player, arg: any): any
	local sigId = if typeof(arg) == "table" then arg.SigId else nil
	local def = if typeof(sigId) == "string" then SigCatalog.Get(sigId) else nil
	if not def or def.Premium or not def.Balloons or def.Balloons <= 0 then
		return snapshot(player, false, "선물할 수 없는 시그예요.")
	end
	local targets: { Player } = {}
	if typeof(arg.Targets) == "table" then
		for _, id in arg.Targets do
			local p = if typeof(id) == "number" then Players:GetPlayerByUserId(id) else nil
			if p and p ~= player and isSeatedBJ(p) and not table.find(targets, p) and #targets < Config.SigGift.MaxTargets then
				table.insert(targets, p)
			end
		end
	end
	if #targets == 0 then
		return snapshot(player, false, "시그를 받을 BJ를 골라 주세요. (나 자신은 안 돼요)")
	end
	if SigTurnService.GetGiftQueueLength() + #targets > Config.SigGift.QueueMax then
		return snapshot(player, false, "선물 시그 대기가 꽉 찼어요. 잠시 뒤 다시 보내 주세요.")
	end
	local total = def.Balloons * #targets
	if not EconomyService.TrySpendBalloons(player, total) then
		return snapshot(
			player,
			false,
			("별풍선이 부족해요. %s x %d명 = %s (보유 %s)"):format(
				Config.Currency.SigPrice(def.Name, def.Balloons),
				#targets,
				Config.Currency.Balloons(total),
				Config.Currency.Balloons(EconomyService.GetBalloons(player))
			)
		)
	end
	local message = filterGiftMessage(player, arg.Message)
	local names = {}
	for _, target in targets do
		table.insert(names, target.DisplayName)
		DonationService.GrantGiftSig(player, target, def, message)
		SigTurnService.QueueGiftSig(target, def, player.DisplayName, message)
	end
	return snapshot(player, true, ("%s님에게 시그 선물! %s x %d명"):format(table.concat(names, ", "), Config.Currency.SigPrice(def.Name, def.Balloons), #targets))
end

local function equip(player: Player, id: any): any
	local cosmetic = if typeof(id) == "string" then findCosmetic(id) else nil
	if not cosmetic then
		return snapshot(player, false, "없는 치장 아이템이에요.")
	end
	if not isUnlocked(player, cosmetic) then
		local unlock = cosmetic.Unlock
		if unlock.Kind == "Coins" then
			return snapshot(player, false, ("%s코인으로 먼저 구매해 주세요."):format(tostring(unlock.Value)))
		elseif unlock.Kind == "Robux" then
			return snapshot(player, false, "로벅스 상점 한정 아이템이에요.")
		end
		local need = if unlock.Kind == "DanceLevel"
			then ("댄스 Lv.%d"):format(unlock.Value)
			else ("누적 출석 %d일"):format(unlock.Value)
		return snapshot(player, false, ("%s 달성 시 해금돼요."):format(need))
	end
	player:SetAttribute(slotAttr(cosmetic.Slot), cosmetic.Id)
	applyCosmetics(player)
	return snapshot(player, true, ("[%s] 장착!"):format(cosmetic.Name))
end

-- 의상 세트 구매: 세트 안 치장을 전부 소유 + 장착 (이미 가진 것은 장착만)
local function buySet(player: Player, id: any): any
	local set = nil
	for _, s in Items.Sets do
		if s.Id == id then
			set = s
		end
	end
	if not set then
		return snapshot(player, false, "없는 세트예요.")
	end
	local mine = owned[player] or {}
	owned[player] = mine
	local missing = false
	for _, itemId in set.Items do
		local c = findCosmetic(itemId)
		if c and not isUnlocked(player, c) then
			missing = true
		end
	end
	if missing and not EconomyService.TrySpendCoins(player, set.Coins) then
		return snapshot(player, false, ("코인이 부족해요. 세트는 %s코인이에요."):format(tostring(set.Coins)))
	end
	for _, itemId in set.Items do
		local c = findCosmetic(itemId)
		if c then
			mine[itemId] = true
			player:SetAttribute(slotAttr(c.Slot), itemId)
		end
	end
	applyCosmetics(player)
	return snapshot(player, true, ("[%s] %s!"):format(set.Name, if missing then "구매 + 전부 장착" else "전부 장착"))
end

-- 방송 소모품 사용 (사는 즉시 효과). 효과를 못 쓰는 상황이면 코인을 쓰지 않는다
local function useItem(player: Player, id: any): any
	local def = nil
	for _, c in Items.Consumables do
		if c.Id == id then
			def = c
		end
	end
	if not def then
		return snapshot(player, false, "없는 아이템이에요.")
	end
	local kind = def.Kind
	local performer = SigTurnService.GetCurrentPerformer()
	-- 사용 가능 여부 먼저 확인
	if kind == "NextTurn" and not SeatService.GetSeatNumber(player) then
		return snapshot(player, false, "좌석에 앉아 있어야 쓸 수 있어요.")
	elseif (kind == "Intrude" or kind == "Hype") and not performer then
		return snapshot(player, false, "지금 진행 중인 시그 턴이 없어요.")
	elseif kind == "Intrude" and performer == player then
		return snapshot(player, false, "내 시그 턴에는 난입할 수 없어요.")
	elseif kind == "Shield" and SeatService.GetThroneOwner() ~= player then
		return snapshot(player, false, "대표석 주인만 쓸 수 있어요.")
	elseif kind == "Jam" and SeatService.GetThroneOwner() == player and not performer then
		return snapshot(player, false, "내 대표석에는 쓸 수 없어요.")
	end
	if not EconomyService.TrySpendCoins(player, def.Coins) then
		return snapshot(player, false, ("코인이 부족해요. %s코인이 필요해요."):format(tostring(def.Coins)))
	end
	local ok = true
	local text = ""
	if kind == "DonationBoost" then
		player:SetAttribute(Items.BoostAttribute, def.Value)
		player:SetAttribute(Items.BoostUntilAttribute, workspace:GetServerTimeNow() + def.Seconds)
		text = ("%s님 %s 발동! %d분 동안 후원 x%s"):format(player.DisplayName, def.Name, math.floor(def.Seconds / 60), tostring(def.Value))
	elseif kind == "NextTurn" then
		ok = SigTurnService.Prioritize(player)
		text = ("%s님이 황금 큐시트로 다음 시그 턴을 잡았어요!"):format(player.DisplayName)
	elseif kind == "Intrude" then
		ok = SigTurnService.AddHype(def.Value)
		ChatHypeService.AddPoints(player, 8)
		ChatHypeService.AddTension(10)
		text = ("%s님 마이크 난입!! (호응 +%d)"):format(player.DisplayName, def.Value)
	elseif kind == "Jam" then
		local broke = SeatService.BreakThroneProtection()
		local cut = SigTurnService.ReduceHype(def.Value)
		ok = broke or cut
		text = ("%s님 방송 방해 폭죽!! %s"):format(player.DisplayName, if broke then "대표석 보호 해제!" else "시그 호응 감소!")
	elseif kind == "Tension" then
		ChatHypeService.AddTension(def.Value)
		text = ("%s님 텐션 폭탄!! 스튜디오 텐션 +%d"):format(player.DisplayName, def.Value)
	elseif kind == "Hype" then
		ok = SigTurnService.AddHype(def.Value)
		text = ("%s님 응원 메가폰! 시그 호응 +%d"):format(player.DisplayName, def.Value)
	elseif kind == "Shield" then
		ok = SeatService.ExtendThroneProtection(player, def.Seconds)
		text = ("%s님 대표석 방패! 보호 +%d초"):format(player.DisplayName, def.Seconds)
	else
		ok = false
	end
	if not ok then
		EconomyService.AddCoins(player, def.Coins) -- 효과가 안 들어갔으면 환불
		return snapshot(player, false, "지금은 효과를 쓸 수 없어 코인을 돌려드렸어요.")
	end
	notifyAll(text)
	return snapshot(player, true, ("[%s] 사용!"):format(def.Name))
end

-- 코인으로 치장 1회 구매 (구매 즉시 장착)
local function buy(player: Player, id: any): any
	local cosmetic = if typeof(id) == "string" then findCosmetic(id) else nil
	if not cosmetic or cosmetic.Unlock.Kind ~= "Coins" then
		return snapshot(player, false, "코인으로 살 수 없는 아이템이에요.")
	end
	if isUnlocked(player, cosmetic) then
		return equip(player, id)
	end
	if not EconomyService.TrySpendCoins(player, cosmetic.Unlock.Value) then
		return snapshot(player, false, ("코인이 부족해요. %s코인이 필요해요."):format(tostring(cosmetic.Unlock.Value)))
	end
	owned[player] = owned[player] or {}
	owned[player][cosmetic.Id] = true
	local result = equip(player, id)
	result.Message = ("[%s] 구매 + 장착!"):format(cosmetic.Name)
	return result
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
	elseif action == "SigGift" then
		return sigGift(player, arg)
	elseif action == "Equip" then
		return equip(player, arg)
	elseif action == "Buy" then
		return buy(player, arg)
	elseif action == "BuySet" then
		return buySet(player, arg)
	elseif action == "UseItem" then
		return useItem(player, arg)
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
	notifyRemote = Remotes.GetEvent(Remotes.Names.Notify)
	Remotes.GetFunction(Remotes.Functions.ItemRequest).OnServerInvoke = onInvoke

	local function setup(player: Player)
		if player:GetAttribute(Items.EquippedHeadAttribute) == nil then
			player:SetAttribute(Items.EquippedHeadAttribute, "hb_pink")
		end
		for slot, default in Items.SlotDefaults do
			local attr = slotAttr(slot)
			if player:GetAttribute(attr) == nil then
				player:SetAttribute(attr, default)
			end
		end
		player.CharacterAppearanceLoaded:Connect(function()
			applyCosmetics(player)
		end)
		-- Studio(F5) 테스트 전용 별풍선 지급: "!balloons 5000"
		if RunService:IsStudio() then
			player.Chatted:Connect(function(message: string)
				local head, amount = string.match(message, "^(%S+)%s+(%d+)")
				if head == Config.SigGift.StudioBalloonCommand and amount then
					local n = math.clamp(tonumber(amount) or 0, 0, Config.SigGift.StudioBalloonMax)
					EconomyService.AddBalloons(player, n, 0)
					notifyRemote:FireClient(player, ("[Studio] 별풍선 %d개 지급"):format(n))
				end
			end)
		end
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
		owned[player] = nil
	end)
end

-- 로벅스 구매 치장 지급 (MonetizationService 전용). equipNow면 바로 장착
function ItemService.GrantCosmetic(player: Player, id: string, equipNow: boolean): boolean
	local cosmetic = findCosmetic(id)
	if not cosmetic then
		return false
	end
	owned[player] = owned[player] or {}
	owned[player][id] = true
	if equipNow then
		player:SetAttribute(slotAttr(cosmetic.Slot), id)
		applyCosmetics(player)
	end
	return true
end

return ItemService
