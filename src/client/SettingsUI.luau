--!strict
-- 설정 모달: 배경 음악 / 효과음 / 카메라 흔들림 켜고 끄기.
-- 값은 LocalPlayer Attribute(Config.Settings.Attributes)로 두고, 사운드·카메라 모듈이 그 값을 읽는다.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local UIKit = require(script.Parent:WaitForChild("UIKit"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))

local SettingsUI = {}

local UI = Config.UI
local S = Config.Settings
local player = Players.LocalPlayer
local modal: UIKit.Modal
local built = false

local function isOn(attr: string): boolean
	return player:GetAttribute(attr) ~= false
end

local function build()
	built = true
	local gui = UIKit.Screen("SettingsUI", 75, true)
	modal = UIKit.Modal(gui, { Name = "Settings", Title = "설정", Size = UDim2.fromScale(0.36, 0.5), Aspect = 1.3 })
	for i, row in S.Rows do
		local y = 0.06 + (i - 1) * 0.28
		local icon = UIKit.Image(modal.Body, { Image = row.Icon, Pos = UDim2.fromScale(0.02, y), Size = UDim2.fromScale(0.14, 0.2), Scale = Enum.ScaleType.Fit, Fallback = { UI.Gold } })
		UIKit.Aspect(icon, 1)
		UIKit.Label(modal.Body, { Text = row.Label, Pos = UDim2.fromScale(0.18, y + 0.02), Size = UDim2.fromScale(0.45, 0.16), Align = Enum.TextXAlignment.Left, Font = UI.FontBlack })
		local b = UIKit.Button(modal.Body, { Text = "", Pos = UDim2.fromScale(0.66, y + 0.01), Size = UDim2.fromScale(0.32, 0.18), Style = "Gold", Icon = "IconCheck" })
		local function refresh()
			local on = isOn(row.Attribute)
			UIKit.SetText(b, if on then "켜짐" else "꺼짐")
			UIKit.SetStyle(b, if on then "Gold" else "Disabled")
			local iconImg = b:FindFirstChild("Icon")
			if iconImg and iconImg:IsA("ImageLabel") then
				iconImg.Visible = on
			end
		end
		b.Activated:Connect(function()
			player:SetAttribute(row.Attribute, not isOn(row.Attribute))
			refresh()
		end)
		refresh()
	end
end

function SettingsUI.Open()
	if not built then
		build()
	end
	modal.Open()
end

function SettingsUI.Init()
	for _, row in S.Rows do
		if player:GetAttribute(row.Attribute) == nil then
			player:SetAttribute(row.Attribute, true)
		end
	end
	ClientState.Register("OpenSettings", SettingsUI.Open)
end

return SettingsUI
