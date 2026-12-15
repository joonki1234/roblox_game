--!strict
-- 사용자 지정 VFX 에셋(ServerStorage/UserAssets)을 찾아 캐릭터·무대에 붙인다.
-- 에셋이 없으면 아무것도 하지 않는다(코드 기본 연출이 그대로 남는다).
local Debris = game:GetService("Debris")
local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local UserAssetService = {}

local TAG = "UserVfx"

local function find(path: string): Instance?
	local node: Instance? = ServerStorage:FindFirstChild(Config.UserAssets.Folder)
	for part in string.gmatch(path, "[^/]+") do
		if not node then
			return nil
		end
		node = (node :: Instance):FindFirstChild(part)
	end
	return node
end

local function isFx(inst: Instance): boolean
	return inst:IsA("Attachment") or inst:IsA("ParticleEmitter") or inst:IsA("Beam") or inst:IsA("Trail") or inst:IsA("Light")
end

-- 몸 오라: 에셋 모델의 각 파트(Head, UpperTorso...)에 달린 Attachment/Emitter를 같은 이름의 캐릭터 부위로 복사
function UserAssetService.ApplyAura(character: Model, path: string?)
	for _, d in character:GetDescendants() do
		if d:GetAttribute(TAG) == true then
			d:Destroy()
		end
	end
	if not path then
		return
	end
	local source = find(path)
	if not source then
		return
	end
	for _, part in source:GetDescendants() do
		if part:IsA("BasePart") then
			local target = character:FindFirstChild(part.Name)
			if not (target and target:IsA("BasePart")) and part.Name == "Torso" then
				target = character:FindFirstChild("UpperTorso")
			end
			if target and target:IsA("BasePart") then
				for _, child in part:GetChildren() do
					if isFx(child) then
						local copy = child:Clone()
						copy:SetAttribute(TAG, true)
						copy.Parent = target
					end
				end
			end
		end
	end
end

-- 한 번 터지는 이펙트: 에셋 파트를 투명·고정으로 복제해 cframe에 두고 방출 후 정리
function UserAssetService.Burst(path: string?, cframe: CFrame): boolean
	if not path then
		return false
	end
	local source = find(path)
	if not (source and source:IsA("BasePart")) then
		return false
	end
	local cfg = Config.UserAssets
	local part = source:Clone()
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Transparency = 1
	part.CFrame = cframe
	for _, d in part:GetDescendants() do
		if d:IsA("Script") or d:IsA("LocalScript") then
			d:Destroy()
		end
	end
	part.Parent = workspace
	for _, d in part:GetDescendants() do
		if d:IsA("ParticleEmitter") then
			local count = d:GetAttribute("EmitCount")
			d:Emit(if typeof(count) == "number" then count else cfg.BurstEmitCount)
			d.Enabled = true
			task.delay(cfg.BurstSeconds * 0.6, function()
				d.Enabled = false
			end)
		end
	end
	Debris:AddItem(part, cfg.BurstSeconds + 3)
	return true
end

function UserAssetService.HasAssets(): boolean
	return ServerStorage:FindFirstChild(Config.UserAssets.Folder) ~= nil
end

return UserAssetService
