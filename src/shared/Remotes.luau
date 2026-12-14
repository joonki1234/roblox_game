--!strict
-- src/shared/Remotes.luau
-- RemoteEvent 정의. 서버가 ReplicatedStorage.Remotes 폴더에 생성하고, 클라이언트는 같은 이름으로 기다린다.
-- (Rojo가 관리하는 Shared 폴더 밖에 두어 라이브 싱크 시 삭제되지 않게 한다.)

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Remotes = {}

Remotes.FolderName = "Remotes"

Remotes.Names = {
	-- Server -> Client: 개인/전체 안내 문구 (text: string)
	Notify = "Notify",
	-- Client -> Server: 메인 스트리머에게 별풍선 후원 요청 (amount: number)
	RequestDonate = "RequestDonate",
}

local function getFolder(): Folder
	if RunService:IsServer() then
		local folder = ReplicatedStorage:FindFirstChild(Remotes.FolderName)
		if not folder then
			local created = Instance.new("Folder")
			created.Name = Remotes.FolderName
			created.Parent = ReplicatedStorage
			return created
		end
		return folder :: Folder
	end
	return ReplicatedStorage:WaitForChild(Remotes.FolderName) :: Folder
end

-- 서버: 없으면 생성 / 클라이언트: 생길 때까지 대기
function Remotes.GetEvent(name: string): RemoteEvent
	local folder = getFolder()
	if RunService:IsServer() then
		local existing = folder:FindFirstChild(name)
		if existing and existing:IsA("RemoteEvent") then
			return existing
		end
		local remote = Instance.new("RemoteEvent")
		remote.Name = name
		remote.Parent = folder
		return remote
	end
	return folder:WaitForChild(name) :: RemoteEvent
end

return Remotes
