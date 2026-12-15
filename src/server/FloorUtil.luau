--!strict
-- src/server/FloorUtil.luau
-- 실제 바닥 윗면 높이 계산 (NPC·스폰 배치용).
--  - (x, z) 위치에서 아래로 레이캐스트해 처음 닿는 고정 파트 윗면을 쓴다 (카펫·단상·계단 포함).
--    천장에 막히지 않게 바닥 파트(FloorLEDStage) 윗면 + 6 스터드에서 쏜다.
--  - 아무것도 안 맞으면 Workspace.FloorLEDStage 윗면(Position.Y + Size.Y/2), 그것도 없으면 Config.Studio.Room.FloorTop.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)

local FloorUtil = {}

-- 스튜디오 바닥 파트 윗면 (Floor.Position.Y + Floor.Size.Y / 2)
function FloorUtil.FloorPartTop(): number
	local floor = Workspace:FindFirstChild("FloorLEDStage")
	if floor and floor:IsA("BasePart") then
		return floor.Position.Y + floor.Size.Y / 2
	end
	return Config.Studio.Room.FloorTop
end

-- (x, z) 지점의 실제 밟는 면 높이
function FloorUtil.TopAt(x: number, z: number, ignore: { Instance }?): number
	local base = FloorUtil.FloorPartTop()
	local exclude: { Instance } = {}
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(exclude, p.Character)
		end
	end
	if ignore then
		for _, inst in ignore do
			table.insert(exclude, inst)
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = exclude
	params.IgnoreWater = true
	local origin = Vector3.new(x, base + 6, z)
	local result = Workspace:Raycast(origin, Vector3.new(0, -30, 0), params)
	if result and result.Instance:IsA("BasePart") and result.Instance.CanCollide then
		return result.Position.Y
	end
	return base
end

return FloorUtil
