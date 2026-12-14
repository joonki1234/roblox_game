--!strict
-- src/client/init.client.luau
-- 클라이언트 진입점. Step2: 서버 안내(Notify)를 기본 알림으로 표시만 한다.
-- 개인 HUD·퀵 채팅·CameraDirector는 이후 단계에서 추가한다.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")

local Remotes = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Remotes"))

local notifyRemote = Remotes.GetEvent(Remotes.Names.Notify)

notifyRemote.OnClientEvent:Connect(function(text: string)
	-- SetCore는 CoreScript 로딩 전에 실패할 수 있으므로 pcall로 감싼다.
	local ok = pcall(function()
		StarterGui:SetCore("SendNotification", {
			Title = "엑셀 직급전",
			Text = text,
			Duration = 3,
		})
	end)
	if not ok then
		print("[Notify] " .. text)
	end
end)
