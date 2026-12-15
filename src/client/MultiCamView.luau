--!strict
-- src/client/MultiCamView.luau
-- 3분할 멀티캠 (CameraDirector 전용 하위 모듈. 다른 모듈은 CameraDirector.SetMode("Split")으로만 켠다).
--  - 세로 3칸 ViewportFrame: 세 칸 모두 가운데 칸과 같은 정면 로어앵글 카메라 (Config.Camera.Split)
--  - 각 칸에 무대 파트(형태만) 복제 + 주인공 캐릭터 미러(매 프레임 실제 캐릭터 자세 동기화)
--  - 주인공: 시그 퍼포머 -> 없으면 대표석 주인 -> 없으면 나

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local UIKit = require(script.Parent:WaitForChild("UIKit"))
local CharacterClone = require(script.Parent:WaitForChild("CharacterClone"))

local MultiCamView = {}

type Cell = {
	Viewport: ViewportFrame,
	World: WorldModel,
	Camera: Camera,
	Spec: { Label: string, Offset: Vector3, Aim: Vector3, Fov: number },
	Mirror: CharacterClone.Mirror?,
	Name: TextLabel,
}

local player = Players.LocalPlayer
local gui: ScreenGui? = nil
local cells: { Cell } = {}
local active = false
local performer: Player? = nil
local subject: Model? = nil
local renderConn: RBXScriptConnection? = nil
local lastSubjectCheck = 0
local smoothFocus: Vector3? = nil

local function throneOwner(): Player?
	local board = ReplicatedStorage:FindFirstChild(Config.Seats.BoardFolderName)
	local v = board and board:FindFirstChild("00")
	if v and v:IsA("ObjectValue") and v.Value and v.Value:IsA("Player") then
		return v.Value :: Player
	end
	return nil
end

local function pickSubject(): (Model?, string)
	local candidates: { Player? } = { performer, throneOwner(), player }
	local tags = { "무대 주인공", "대표석", "내 캐릭터" }
	for i = 1, 3 do
		local p = candidates[i]
		if p and p.Parent and p.Character and p.Character:FindFirstChild("HumanoidRootPart") then
			return p.Character, ("%s · %s"):format(tags[i], p.DisplayName)
		end
	end
	return nil, ""
end

local function buildSet(world: WorldModel)
	for _, name in Config.Camera.SplitSetParts do
		local inst = Workspace:FindFirstChild(name)
		if inst and inst:IsA("BasePart") then
			local copy = CharacterClone.StaticPart(inst)
			if copy then
				copy.Parent = world
			end
		elseif inst and inst:IsA("Model") then
			for _, d in inst:GetDescendants() do
				if d:IsA("BasePart") and d.Transparency < 1 then
					local copy = CharacterClone.StaticPart(d)
					if copy then
						copy.Parent = world
					end
				end
			end
		end
	end
end

local function build()
	local screen = UIKit.Screen("MultiCamView", 3, true)
	screen.Enabled = false
	gui = screen
	local root = Instance.new("Frame")
	root.Size = UDim2.fromScale(1, 1)
	root.BackgroundColor3 = Color3.fromRGB(4, 2, 8)
	root.BorderSizePixel = 0
	root.Parent = screen

	for i, spec in Config.Camera.Split do
		local holder = Instance.new("Frame")
		holder.Name = "Cam" .. i
		holder.Position = UDim2.fromScale((i - 1) / 3, 0)
		holder.Size = UDim2.new(1 / 3, -4, 1, 0)
		holder.BackgroundColor3 = Color3.fromRGB(16, 10, 26)
		holder.BorderSizePixel = 0
		holder.ClipsDescendants = true
		holder.Parent = root
		UIKit.Gradient(holder, { Color3.fromRGB(60, 20, 90), Color3.fromRGB(8, 4, 16) }, 90)

		local vp = Instance.new("ViewportFrame")
		vp.Size = UDim2.fromScale(1, 1)
		vp.BackgroundTransparency = 1
		vp.Ambient = Color3.fromRGB(150, 130, 190)
		vp.LightColor = Color3.fromRGB(255, 230, 255)
		vp.LightDirection = Vector3.new(-0.3, -1, -0.6)
		vp.Parent = holder
		local world = Instance.new("WorldModel")
		world.Parent = vp
		local cam = Instance.new("Camera")
		cam.FieldOfView = spec.Fov
		cam.Parent = vp
		vp.CurrentCamera = cam
		buildSet(world)

		-- 카메라 라벨 + REC 표시
		local tag = Instance.new("Frame")
		tag.Position = UDim2.fromScale(0.04, 0.03)
		tag.Size = UDim2.fromScale(0.6, 0.05)
		tag.BackgroundColor3 = Color3.new(0, 0, 0)
		tag.BackgroundTransparency = 0.35
		tag.Parent = holder
		UIKit.Corner(tag, 0.3)
		local dot = Instance.new("Frame")
		dot.AnchorPoint = Vector2.new(0, 0.5)
		dot.Position = UDim2.fromScale(0.04, 0.5)
		dot.Size = UDim2.fromScale(0.07, 0.4)
		dot.BackgroundColor3 = Color3.fromRGB(255, 50, 70)
		dot.Parent = tag
		UIKit.Corner(dot, 1)
		UIKit.Aspect(dot, 1)
		TweenService:Create(dot, TweenInfo.new(0.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { BackgroundTransparency = 0.8 }):Play()
		UIKit.Label(tag, { Text = spec.Label, Pos = UDim2.fromScale(0.15, 0.12), Size = UDim2.fromScale(0.82, 0.76), Align = Enum.TextXAlignment.Left, Font = Config.UI.FontBlack })
		local nameLabel = UIKit.Label(holder, { Text = "", Pos = UDim2.fromScale(0.04, 0.9), Size = UDim2.fromScale(0.92, 0.04), Color = Config.UI.SubText })

		local frameStroke = UIKit.Stroke(holder, Color3.fromRGB(255, 120, 200), 2, 0.4)
		frameStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border

		table.insert(cells, { Viewport = vp, World = world, Camera = cam, Spec = spec, Mirror = nil, Name = nameLabel })
	end
end

local function clearMirrors()
	for _, cell in cells do
		local m = cell.Mirror
		if m then
			m.Model:Destroy()
		end
		cell.Mirror = nil
	end
end

local function refreshSubject()
	local model, text = pickSubject()
	for _, cell in cells do
		cell.Name.Text = text
	end
	if model == subject then
		return
	end
	subject = model
	smoothFocus = nil
	clearMirrors()
	if not model then
		return
	end
	for _, cell in cells do
		local m = CharacterClone.Mirror(model)
		if m then
			m.Model.Parent = cell.World
			cell.Mirror = m
		end
	end
end

local function render(dt: number)
	local now = os.clock()
	if now - lastSubjectCheck > 0.5 or (subject and not subject.Parent) then
		lastSubjectCheck = now
		refreshSubject()
	end
	local model = subject
	local rootPart = model and model:FindFirstChild("HumanoidRootPart")
	if not (rootPart and rootPart:IsA("BasePart")) then
		return
	end
	local target = rootPart.Position
	local focus = smoothFocus
	if focus then
		focus = focus:Lerp(target, 1 - math.exp(-8 * dt))
	else
		focus = target
	end
	smoothFocus = focus
	local f = focus :: Vector3
	for i, cell in cells do
		local m = cell.Mirror
		if m then
			m.Sync()
		end
		-- 살짝 흔들리는 핸드헬드 느낌 (세 칸 모두 가운데 칸과 같은 위상 -> 완전히 같은 화면)
		local _ = i
		local sway = Vector3.new(math.sin(now * 0.7 + 2) * 0.25, math.sin(now * 0.9 + 4) * 0.12, 0)
		cell.Camera.CFrame = CFrame.lookAt(f + cell.Spec.Offset + sway, f + cell.Spec.Aim)
	end
end

function MultiCamView.SetPerformer(p: Player?)
	performer = p
	lastSubjectCheck = 0
end

function MultiCamView.SetActive(on: boolean)
	if on == active then
		return
	end
	active = on
	if on and #cells == 0 then
		build()
	end
	local screen = gui
	if screen then
		screen.Enabled = on
	end
	if on then
		lastSubjectCheck = 0
		renderConn = RunService.RenderStepped:Connect(render)
	else
		local conn = renderConn
		if conn then
			conn:Disconnect()
		end
		renderConn = nil
		subject = nil
		clearMirrors()
	end
end

function MultiCamView.IsActive(): boolean
	return active
end

return MultiCamView
