--!strict
-- src/client/CharacterClone.luau
-- 캐릭터를 ViewportFrame(WorldModel)에 복제하는 공용 도우미.
--  - Animated: 로비 3D 쇼케이스용. 루트만 고정하고 Animator로 대기 춤/시그 댄스를 재생한다.
--      복제 직후 몸 파트의 LocalTransparencyModifier(카메라가 가까울 때 숨김)를 0으로 되돌리고 루트 파트만 숨긴다.
--  - VisibleBodyParts: 복제본에 실제로 보이는 몸 파트 수 (머리 장식만 떠 보이는 불완전 복제 판별용)
--  - FromUserId: 복제가 불완전할 때 아바타 정보(HumanoidDescription)로 새 R15 모델을 만든다 (실패 시 nil)
--  - FromServer: 서버(LobbyAvatarService)가 만든 깨끗한 R15 쇼케이스 모델 복제 (가장 먼저 시도)
--  - Normalize: 모든 몸 파트 Transparency/LocalTransparencyModifier = 0, 얼굴 Decal 보이기, 루트만 숨김
--  - Mirror: 3분할 멀티캠용. 모든 파트를 고정하고 매 프레임 실제 캐릭터 파트 CFrame을 그대로 복사한다.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CharacterClone = {}

-- Humanoid 스케일 NumberValue 이름 -> HumanoidDescription 속성 이름
local BODY_SCALES: { [string]: string } = {
	BodyHeightScale = "HeightScale",
	BodyWidthScale = "WidthScale",
	BodyDepthScale = "DepthScale",
	BodyProportionScale = "ProportionScale",
	BodyTypeScale = "BodyTypeScale",
	HeadScale = "HeadScale",
}

export type Mirror = { Model: Model, Sync: () -> (), Source: Model }

local function strip(model: Model)
	for _, d in model:GetDescendants() do
		if d:IsA("BaseScript") or d:IsA("ProximityPrompt") or d:IsA("BillboardGui") or d:IsA("Sound") then
			d:Destroy()
		end
	end
end

-- 캐릭터 안에서 파트 경로 ("Accessory/Handle")
local function pathOf(part: Instance, root: Instance): string
	local names = {}
	local node: Instance? = part
	while node and node ~= root do
		table.insert(names, 1, node.Name)
		node = node.Parent
	end
	return table.concat(names, "/")
end

local function cloneModel(character: Model): Model?
	local wasArchivable = character.Archivable
	character.Archivable = true
	local ok, copy = pcall(function()
		return character:Clone()
	end)
	character.Archivable = wasArchivable
	if not ok or not copy then
		return nil
	end
	local model = copy :: Model
	strip(model)
	return model
end

-- 투명도 정상화: 몸 파트·얼굴은 항상 보이게, 악세서리는 로컬 숨김만 풀고 원래 값 유지, 루트만 숨긴다
function CharacterClone.Normalize(model: Model)
	local root = model:FindFirstChild("HumanoidRootPart")
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.LocalTransparencyModifier = 0
			if d == root then
				d.Transparency = 1
			elseif d.Parent == model then
				d.Transparency = 0
			end
		elseif d:IsA("Decal") and d.Name == "face" then
			d.Transparency = 0
		end
	end
end

-- 서버가 만든 쇼케이스 모델 복제 (minStamp 이상인 최신 모델을 timeout 초까지 기다린다). 없으면 nil
function CharacterClone.FromServer(folderName: string, userId: number, stampAttribute: string, minStamp: number, timeout: number): Model?
	local folder = ReplicatedStorage:WaitForChild(folderName, timeout)
	if not folder then
		return nil
	end
	local name = "u_" .. tostring(userId)
	local deadline = os.clock() + timeout
	while true do
		local m = folder:FindFirstChild(name)
		if m and m:IsA("Model") then
			local stamp = m:GetAttribute(stampAttribute)
			if (typeof(stamp) == "number" and stamp >= minStamp) or os.clock() >= deadline then
				local ok, copy = pcall(function()
					return m:Clone()
				end)
				if ok and copy then
					return copy :: Model
				end
				return nil
			end
		elseif os.clock() >= deadline then
			return nil
		end
		task.wait(0.15)
	end
end

-- 애니메이션용 복제본: 루트 고정, 나머지는 Motor6D로 움직인다. pivot 위치에 세운다.
function CharacterClone.Animated(character: Model, pivot: CFrame): (Model?, Animator?)
	local model = cloneModel(character)
	if not model then
		return nil, nil
	end
	local root = model:FindFirstChild("HumanoidRootPart")
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = d == root
			d.CanCollide = false
			d.CastShadow = false
		end
	end
	CharacterClone.Normalize(model)
	if root and root:IsA("BasePart") then
		model.PrimaryPart = root
	end
	model:PivotTo(pivot)
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local animator: Animator? = nil
	if humanoid then
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		local existing = humanoid:FindFirstChildOfClass("Animator")
		if existing then
			animator = existing
		else
			local created = Instance.new("Animator")
			created.Parent = humanoid
			animator = created
		end
	end
	return model, animator
end

-- 복제본에서 보이는 몸 파트 수 (악세서리 제외)
function CharacterClone.VisibleBodyParts(model: Model): number
	local n = 0
	for _, d in model:GetChildren() do
		if d:IsA("BasePart") and d.Name ~= "HumanoidRootPart" and d.Transparency < 0.9 then
			n += 1
		end
	end
	return n
end

-- 아바타 정보로 R15 모델 생성 (지금 캐릭터의 바디 스케일을 그대로 입힌다). 실패하면 nil
function CharacterClone.FromUserId(userId: number, source: Model?): Model?
	local ok, model = pcall(function()
		local desc = Players:GetHumanoidDescriptionFromUserId(userId)
		local humanoid = source and source:FindFirstChildOfClass("Humanoid")
		if humanoid then
			local anyDesc: any = desc
			for name, prop in BODY_SCALES do
				local v = humanoid:FindFirstChild(name)
				if v and v:IsA("NumberValue") then
					anyDesc[prop] = v.Value
				end
			end
		end
		return Players:CreateHumanoidModelFromDescription(desc, Enum.HumanoidRigType.R15)
	end)
	if ok and model then
		return model
	end
	return nil
end

-- 이미 만든 모델(FromUserId)을 쇼케이스용으로 다듬는다 (Animated와 같은 처리)
function CharacterClone.PrepareAnimated(model: Model, pivot: CFrame): Animator?
	strip(model)
	local root = model:FindFirstChild("HumanoidRootPart")
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = d == root
			d.CanCollide = false
			d.CastShadow = false
		end
	end
	CharacterClone.Normalize(model)
	if root and root:IsA("BasePart") then
		model.PrimaryPart = root
	end
	model:PivotTo(pivot)
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return nil
	end
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	local animator = humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		local created = Instance.new("Animator")
		created.Parent = humanoid
		animator = created
	end
	return animator
end

-- 미러 복제본: 모든 파트 고정 + 실제 캐릭터와 같은 위치로 매 프레임 동기화
function CharacterClone.Mirror(character: Model): Mirror?
	local model = cloneModel(character)
	if not model then
		return nil
	end
	local pairs_: { { Src: BasePart, Dst: BasePart } } = {}
	local byPath: { [string]: BasePart } = {}
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			byPath[pathOf(d, model)] = d
		end
	end
	for _, d in character:GetDescendants() do
		if d:IsA("BasePart") then
			local dst = byPath[pathOf(d, character)]
			if dst then
				table.insert(pairs_, { Src = d, Dst = dst })
			end
		end
	end
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	end
	return {
		Model = model,
		Source = character,
		Sync = function()
			for _, p in pairs_ do
				if p.Src.Parent then
					p.Dst.CFrame = p.Src.CFrame
				end
			end
		end,
	}
end

-- 정적 무대 파트 복제 (SurfaceGui·조명·프롬프트 제거, 형태만)
function CharacterClone.StaticPart(part: BasePart): BasePart?
	local wasArchivable = part.Archivable
	part.Archivable = true
	local ok, copy = pcall(function()
		return part:Clone()
	end)
	part.Archivable = wasArchivable
	if not ok or not copy then
		return nil
	end
	local clone = copy :: BasePart
	for _, d in clone:GetDescendants() do
		if not (d:IsA("BasePart") or d:IsA("SpecialMesh") or d:IsA("Decal") or d:IsA("Texture") or d:IsA("Model")) then
			d:Destroy()
		end
	end
	for _, d in clone:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
		end
	end
	clone.Anchored = true
	return clone
end

return CharacterClone
