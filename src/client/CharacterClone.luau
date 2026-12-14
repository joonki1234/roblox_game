--!strict
-- src/client/CharacterClone.luau
-- 캐릭터를 ViewportFrame(WorldModel)에 복제하는 공용 도우미.
--  - Animated: 로비 3D 쇼케이스용. 루트만 고정하고 Animator로 대기 춤/시그 댄스를 재생한다.
--  - Mirror: 3분할 멀티캠용. 모든 파트를 고정하고 매 프레임 실제 캐릭터 파트 CFrame을 그대로 복사한다.

local CharacterClone = {}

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
		end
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
