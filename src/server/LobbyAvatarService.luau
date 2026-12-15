--!strict
-- src/server/LobbyAvatarService.luau
-- 로비 쇼케이스용 아바타 모델을 서버에서 만든다.
--  - 클라이언트에서 플레이어 캐릭터를 그대로 복제하면 LocalTransparencyModifier·로딩 타이밍·레이어드 의류 때문에
--    ViewportFrame 안에서 몸이 투명하게 비는 경우가 있어서, 서버가 깨끗한 R15 모델을 새로 만든다.
--  - 외형: humanoid:GetAppliedDescription() (서버 전용) + 지금 Humanoid 바디 스케일 NumberValue(피지컬 강화 반영)
--    -> Players:CreateHumanoidModelFromDescription(R15)
--  - 결과: ReplicatedStorage[Config.Physique.LobbyAvatarFolder]["u_<UserId>"] (Attribute PhysiqueStamp = 만들 때 값)
--  - 다시 만들기: 외형 로딩 완료(CharacterAppearanceLoaded), 피지컬 변경(PhysiqueStamp). 퇴장 시 삭제.
--  - 모든 파트: Transparency 정상화(루트만 숨김), Anchored(루트만), CanCollide/CanQuery/CanTouch 끔

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local LobbyAvatarService = {}

local P = Config.Physique

local SCALE_PROPS: { [string]: string } = {
	BodyHeightScale = "HeightScale",
	BodyWidthScale = "WidthScale",
	BodyDepthScale = "DepthScale",
	BodyProportionScale = "ProportionScale",
	BodyTypeScale = "BodyTypeScale",
	HeadScale = "HeadScale",
}

local started = false
local folder: Folder
local tokens: { [Player]: number } = {}

local function nameOf(player: Player): string
	return "u_" .. tostring(player.UserId)
end

local function normalize(model: Model)
	local root = model:FindFirstChild("HumanoidRootPart")
	for _, d in model:GetDescendants() do
		if d:IsA("BaseScript") or d:IsA("Sound") or d:IsA("BillboardGui") or d:IsA("ProximityPrompt") then
			d:Destroy()
		elseif d:IsA("BasePart") then
			d.Anchored = d == root
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.CastShadow = false
			d.Massless = true
			if d == root then
				d.Transparency = 1
			elseif d.Parent == model then
				d.Transparency = 0 -- 몸 파트는 항상 보이게
			end
		elseif d:IsA("Decal") and d.Name == "face" then
			d.Transparency = 0
		end
	end
	if root and root:IsA("BasePart") then
		model.PrimaryPart = root
	end
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		if not humanoid:FindFirstChildOfClass("Animator") then
			Instance.new("Animator").Parent = humanoid
		end
	end
end

-- 치장 모델(ItemService: CosmeticHead/Back/Prop/Fx)을 새 모델의 같은 이름 부위(Head/UpperTorso/HumanoidRootPart)에
-- 같은 상대 위치로 옮겨 붙인다. 오라 파티클(HumanoidRootPart의 CosmeticAura Attachment)도 복사한다.
local function copyCosmetics(character: Model, model: Model)
	-- 피지컬 등급 VFX 오라(UserAssetService, Attribute UserVfx)도 같은 부위에 복사
	for _, d in character:GetDescendants() do
		if d:GetAttribute("UserVfx") == true and d.Parent then
			local target = model:FindFirstChild(d.Parent.Name, true)
			if target and target:IsA("BasePart") and not target:FindFirstChild(d.Name) then
				d:Clone().Parent = target
			end
		end
	end
	for _, name in Config.Items.ModelNames do
		local src = character:FindFirstChild(name)
		if src then
			local copy = src:Clone()
			local srcParts: { BasePart } = {}
			for _, d in src:GetChildren() do
				if d:IsA("BasePart") then
					table.insert(srcParts, d)
				end
			end
			local i = 0
			for _, d in copy:GetChildren() do
				if d:IsA("BasePart") then
					i += 1
					local from = srcParts[i]
					local weld = from and from:FindFirstChildOfClass("WeldConstraint")
					local oldAnchor = weld and weld.Part0
					local newAnchor = oldAnchor and model:FindFirstChild(oldAnchor.Name)
					for _, w in d:GetChildren() do
						if w:IsA("WeldConstraint") or w:IsA("Weld") then
							w:Destroy()
						end
					end
					if from and oldAnchor and newAnchor and newAnchor:IsA("BasePart") then
						d.CFrame = newAnchor.CFrame * oldAnchor.CFrame:ToObjectSpace(from.CFrame)
						d.Anchored = false
						d.CanCollide = false
						d.Massless = true
						local nw = Instance.new("WeldConstraint")
						nw.Part0 = newAnchor
						nw.Part1 = d
						nw.Parent = d
					else
						d:Destroy()
					end
				end
			end
			copy.Parent = model
		end
	end
	-- 피지컬 식스팩(ShirtGraphic)도 쇼케이스 모델에 그대로 입힌다
	local graphic = character:FindFirstChildOfClass("ShirtGraphic")
	if graphic then
		local old = model:FindFirstChildOfClass("ShirtGraphic")
		if old then
			old:Destroy()
		end
		graphic:Clone().Parent = model
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	local aura = root and root:FindFirstChild("CosmeticAura")
	local newRoot = model:FindFirstChild("HumanoidRootPart")
	if aura and newRoot then
		aura:Clone().Parent = newRoot
	end
end

local function build(player: Player)
	tokens[player] = (tokens[player] or 0) + 1
	local token = tokens[player]
	task.spawn(function()
		task.wait(0.4) -- 피지컬 스케일 반영 여유
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not humanoid or humanoid.RigType ~= Enum.HumanoidRigType.R15 then
			return
		end
		local ok, result = pcall(function()
			local desc = humanoid:GetAppliedDescription()
			local anyDesc: any = desc
			for valueName, prop in SCALE_PROPS do
				local v = humanoid:FindFirstChild(valueName)
				if v and v:IsA("NumberValue") then
					local range = (P.Ranges :: any)[valueName]
					anyDesc[prop] = if range then math.clamp(v.Value, range.Min, range.Max) else v.Value
				end
			end
			return Players:CreateHumanoidModelFromDescription(desc, Enum.HumanoidRigType.R15, Enum.AssetTypeVerification.Always)
		end)
		if token ~= tokens[player] or not player.Parent then
			if ok and result then
				result:Destroy()
			end
			return
		end
		if not ok or not result then
			warn("[LobbyAvatarService] 로비 아바타 생성 실패:", result)
			return
		end
		local model = result :: Model
		model.Name = nameOf(player)
		if character then
			pcall(copyCosmetics, character, model)
		end
		normalize(model)
		local stamp = player:GetAttribute(P.StampAttribute)
		model:SetAttribute(P.StampAttribute, if typeof(stamp) == "number" then stamp else 0)
		model:SetAttribute("UserId", player.UserId)
		local old = folder:FindFirstChild(model.Name)
		model.Parent = folder
		if old and old ~= model then
			old:Destroy()
		end
	end)
end

-- 실제 캐릭터도 루트를 뺀 모든 몸 파트·악세서리를 보이게 맞춘다 (숨김 로직이 없더라도 외형 로딩 뒤 한 번 정상화)
local function showCharacter(character: Model)
	for _, d in character:GetDescendants() do
		if d:IsA("BasePart") and d.Name ~= "HumanoidRootPart" then
			d.Transparency = 0
		elseif d:IsA("Decal") and d.Name == "face" then
			d.Transparency = 0
		end
	end
end

local function onPlayer(player: Player)
	player.CharacterAppearanceLoaded:Connect(function(character)
		showCharacter(character)
		build(player)
	end)
	-- 치장(머리·등·소품·오라) 장착·해제도 쇼케이스에 반영
	player.CharacterAdded:Connect(function(character)
		local function onCosmetic(child: Instance)
			if table.find(Config.Items.ModelNames, child.Name) then
				build(player)
			end
		end
		character.ChildAdded:Connect(onCosmetic)
		character.ChildRemoved:Connect(onCosmetic)
	end)
	player:GetAttributeChangedSignal(P.StampAttribute):Connect(function()
		build(player)
	end)
	if player:HasAppearanceLoaded() then
		build(player)
	end
end

function LobbyAvatarService.Init()
	if started then
		return
	end
	started = true
	local existing = ReplicatedStorage:FindFirstChild(P.LobbyAvatarFolder)
	if existing and existing:IsA("Folder") then
		folder = existing
	else
		folder = Instance.new("Folder")
		folder.Name = P.LobbyAvatarFolder
		folder.Parent = ReplicatedStorage
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, p in Players:GetPlayers() do
		onPlayer(p)
	end
	Players.PlayerRemoving:Connect(function(player)
		tokens[player] = nil
		local m = folder:FindFirstChild(nameOf(player))
		if m then
			m:Destroy()
		end
	end)
end

return LobbyAvatarService
