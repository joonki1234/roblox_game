--!strict
-- src/server/WorldSetup.luau
-- Workspace에 MainStage/MainBooth/ExcelBoard/PenaltyZone이 없을 때만 테스트용 파트를 생성한다.
-- CLAUDE.md "Fallback Geometry" 규칙: 이미 있으면(아티스트가 수동 배치한 경우 등) 건드리지 않는다 (idempotent).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)

local WorldSetup = {}

local function createPart(name: string, spec: Config.PartSpec): BasePart
	local part = Instance.new("Part")
	part.Name = name
	part.Size = spec.Size
	part.CFrame = spec.CFrame
	part.Color = spec.Color
	part.Material = spec.Material
	part.Anchored = true
	part.Parent = Workspace
	return part
end

-- 누락된 파트만 생성하고, Name -> Part 매핑을 돌려준다.
function WorldSetup.EnsureParts(): { [string]: BasePart }
	local parts: { [string]: BasePart } = {}

	for _, name in Config.PartOrder do
		local existing = Workspace:FindFirstChild(name)
		if existing and existing:IsA("BasePart") then
			parts[name] = existing
		else
			if existing then
				warn(("[WorldSetup] Workspace.%s가 BasePart가 아니라서 교체합니다."):format(name))
				existing:Destroy()
			end
			local spec = Config.Parts[name]
			if spec then
				parts[name] = createPart(name, spec)
				print(("[WorldSetup] 테스트 파트 생성됨: %s"):format(name))
			else
				warn(("[WorldSetup] Config.Parts에 %s 스펙이 없습니다."):format(name))
			end
		end
	end

	return parts
end

return WorldSetup
