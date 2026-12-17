--!strict
-- src/client/CameraDirector.luau
-- 방송 카메라 감독. 카메라 이동·줌(FOV)·쉐이크는 반드시 이 모듈로만 제어한다 (CLAUDE.md Camera Director Separation).
--  모드
--   Auto  : 시청자 모드(모니터로 방송 보기). Scriptable 카메라.
--           평소: 앉아 있거나 활동 중인 BJ들을 정면 / 45도로 번갈아 비추는 방송 컷 순환(Config.Camera.ViewerCuts).
--                 BJ가 한 명도 없으면 스튜디오 전경 패닝(Config.Camera.AutoIdle).
--           시그: 정면캠 3분할 멀티캠(MultiCamView)으로 전환해 춤추는 퍼포머를 비춘다(뒤에서는 퍼포머 박자 추적).
--                 시그가 끝나면 3분할을 끄고 BJ 다각도 컷으로 돌아온다.
--   Wide / Left / Right / Stage : 고정 앵글 (TweenService로 부드럽게 이동)
--   Split : 3분할 멀티캠 (MultiCamView) + 뒤는 와이드 샷
--   Free  : 기본 Roblox 카메라 (내 캐릭터 3인칭)
--   Lobby : 로비 화면 뒤 스튜디오 전경을 천천히 도는 샷
--  시청자 기본값은 Auto, 좌석에 앉은 플레이어 기본값은 Free.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local MultiCamView = require(script.Parent:WaitForChild("MultiCamView"))

local CameraDirector = {}

export type Mode = "Auto" | "Wide" | "Left" | "Right" | "Stage" | "Split" | "Free" | "Lobby"

local Cam = Config.Camera
local player = Players.LocalPlayer
local RENDER_NAME = "ExcelCameraDirector"
local DEFAULT_FOV = 70

local started = false
local mode: Mode = "Free"
local modeChanged = Instance.new("BindableEvent")
CameraDirector.ModeChanged = modeChanged.Event -- (mode: Mode)

-- 트윈 대상 (Scriptable 카메라의 기본 위치/FOV)
local baseCF = Instance.new("CFrameValue")
local baseFov = Instance.new("NumberValue")
baseFov.Value = DEFAULT_FOV
local moveToken = 0
local activeTweens: { Tween } = {}

-- 시그 추적 상태
local sig = {
	Active = false,
	Performer = nil :: Player?,
	Grade = "Common",
	Bpm = 120,
	StartedAt = 0,
	ShotIndex = 1,
	LastBeat = -1,
	Smoothed = nil :: CFrame?,
}

-- 쉐이크
local shakeAmount = 0
local shakeUntil = 0
local shakeSeed = Random.new():NextNumber() * 100

local function cancelTweens()
	for _, t in activeTweens do
		t:Cancel()
	end
	table.clear(activeTweens)
end

local function tweenBase(cf: CFrame, fov: number, time: number, style: Enum.EasingStyle?): Tween
	local info = TweenInfo.new(time, style or Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
	local t1 = TweenService:Create(baseCF, info, { Value = cf })
	local t2 = TweenService:Create(baseFov, info, { Value = fov })
	t1:Play()
	t2:Play()
	table.insert(activeTweens, t1)
	table.insert(activeTweens, t2)
	return t1
end

local function shotCF(shot: Config.CameraShot, drift: number?): CFrame
	local pos = shot.Pos
	local d = shot.Drift
	if d and drift then
		pos += d * drift
	end
	return CFrame.lookAt(pos, shot.Look)
end

local function setCameraType(scriptable: boolean)
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	if scriptable then
		camera.CameraType = Enum.CameraType.Scriptable
	else
		camera.CameraType = Enum.CameraType.Custom
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			camera.CameraSubject = humanoid
		end
		camera.FieldOfView = DEFAULT_FOV
	end
end

-- ============================================================
-- AUTO 아이들 패닝
-- ============================================================

-- 지금 방송에 나와 있는 BJ (역할 Player + 캐릭터 있음), 순서가 흔들리지 않게 UserId 순
local function liveBJs(): { Player }
	local list: { Player } = {}
	for _, p in Players:GetPlayers() do
		if p:GetAttribute(Config.Role.Attribute) == "Player" then
			local character = p.Character
			local head = character and character:FindFirstChild("Head")
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if head and head:IsA("BasePart") and root and root:IsA("BasePart") then
				table.insert(list, p)
			end
		end
	end
	table.sort(list, function(a, b)
		return a.UserId < b.UserId
	end)
	return list
end

-- BJ 한 명을 비추는 컷: BJ가 바라보는 방향 기준 angleDeg(0 = 정면, ±45 = 사선) 위치에서 상반신을 본다.
-- (시작 CFrame, 컷 동안 천천히 다가간 끝 CFrame)
local function bjCut(p: Player, angleDeg: number): (CFrame?, CFrame?)
	local V = Cam.ViewerCuts
	local character = p.Character
	local head = character and character:FindFirstChild("Head")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not (head and head:IsA("BasePart") and root and root:IsA("BasePart")) then
		return nil, nil
	end
	local look = root.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 0.1 then
		flat = Vector3.new(0, 0, 1)
	end
	local dir = CFrame.Angles(0, math.rad(angleDeg), 0):VectorToWorldSpace(flat.Unit)
	local aim = head.Position - Vector3.new(0, V.AimDrop, 0)
	local from = head.Position + dir * V.Distance + Vector3.new(0, V.Height, 0)
	local to = from - dir * V.DollyIn
	return CFrame.lookAt(from, aim), CFrame.lookAt(to, aim)
end

local function runAutoIdle(token: number)
	task.spawn(function()
		local index = 1
		local cut = 0
		while moveToken == token and mode == "Auto" and not sig.Active do
			-- BJ 다각도 방송 컷 (하드 컷 후 천천히 달리 인)
			local bjs = liveBJs()
			if #bjs > 0 then
				local V = Cam.ViewerCuts
				cut += 1
				local n = #bjs
				local bjIndex = (cut - 1) % n + 1
				local round = math.floor((cut - 1) / n)
				local angle = V.Angles[(round + bjIndex - 1) % #V.Angles + 1]
				local startCF, endCF = bjCut(bjs[bjIndex], angle)
				if startCF and endCF then
					cancelTweens()
					baseCF.Value = startCF
					baseFov.Value = V.Fov
					tweenBase(endCF, V.Fov - 2, V.ShotSeconds, Enum.EasingStyle.Linear)
					task.wait(V.ShotSeconds)
					continue
				end
			end
			local shot = Cam.AutoIdle[index]
			local hold = Cam.AutoIdleShotSeconds
			cancelTweens()
			-- 샷 시작점으로 부드럽게 넘어간 뒤 Drift 방향으로 천천히 미끄러진다
			tweenBase(shotCF(shot, 0), shot.Fov, 1.4)
			task.wait(1.4)
			if moveToken ~= token or sig.Active then
				return
			end
			tweenBase(shotCF(shot, 1), shot.Fov - 4, hold - 1.4, Enum.EasingStyle.Linear)
			task.wait(hold - 1.4)
			index = index % #Cam.AutoIdle + 1
		end
	end)
end

-- ============================================================
-- 시그 비트 추적
-- ============================================================

local function performerRoot(): BasePart?
	local p = sig.Performer
	local character = p and p.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root
	end
	return nil
end

local function sigTrackFrame(dt: number): (CFrame?, number)
	local root = performerRoot()
	if not root then
		return nil, baseFov.Value
	end
	local beatLength = 60 / math.max(60, sig.Bpm)
	local elapsed = os.clock() - sig.StartedAt
	local beat = math.floor(elapsed / beatLength)
	local beatFrac = (elapsed / beatLength) - beat
	local hardCut = false
	if beat ~= sig.LastBeat then
		sig.LastBeat = beat
		if beat > 0 and beat % Cam.BeatsPerShot == 0 then
			sig.ShotIndex = sig.ShotIndex % #Cam.SigShots + 1
			hardCut = true
		end
		local shake = Cam.Shake[sig.Grade] or 0
		if shake > 0 and beat % 2 == 0 then
			CameraDirector.Shake(shake, beatLength * 0.6)
		end
	end
	local shot = Cam.SigShots[sig.ShotIndex]
	local focus = root.Position
	local target = CFrame.lookAt(focus + shot.Offset, focus + shot.Aim)
	local smoothed = sig.Smoothed
	if hardCut or not smoothed then
		smoothed = target -- 박자 컷: 바로 전환
	else
		smoothed = smoothed:Lerp(target, 1 - math.exp(-Cam.Smoothness * dt))
	end
	sig.Smoothed = smoothed
	-- 박자마다 FOV 펌핑 (박자 머리에서 살짝 좁아졌다가 풀린다)
	local pump = Cam.FovPump[sig.Grade] or 2
	local fov = shot.Fov - pump * (1 - beatFrac) ^ 3
	return smoothed, fov
end

-- ============================================================
-- 프레임 업데이트
-- ============================================================

local function shakeOffset(): CFrame
	local now = os.clock()
	if now >= shakeUntil or shakeAmount <= 0 then
		return CFrame.identity
	end
	local t = now * 18
	local fade = math.clamp((shakeUntil - now) / 0.25, 0, 1)
	local a = shakeAmount * fade
	local x = math.noise(t, shakeSeed, 0) * a
	local y = math.noise(0, t, shakeSeed) * a
	local r = math.noise(shakeSeed, 0, t) * a * 0.5
	return CFrame.new(x, y, 0) * CFrame.Angles(y * 0.05, x * 0.05, r * 0.08)
end

local function onRender(dt: number)
	if mode == "Free" then
		return
	end
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	if camera.CameraType ~= Enum.CameraType.Scriptable then
		camera.CameraType = Enum.CameraType.Scriptable
	end
	local cf = baseCF.Value
	local fov = baseFov.Value
	if mode == "Auto" and sig.Active then
		local tracked, trackedFov = sigTrackFrame(dt)
		if tracked then
			cf = tracked
			fov = trackedFov
		end
	end
	camera.CFrame = cf * shakeOffset()
	camera.FieldOfView = math.clamp(fov, 20, 90)
end

-- ============================================================
-- Public API
-- ============================================================

function CameraDirector.GetMode(): Mode
	return mode
end

function CameraDirector.SetMode(nextMode: Mode)
	if not started then
		return
	end
	local camera = Workspace.CurrentCamera
	local previous = mode
	mode = nextMode
	moveToken += 1
	local token = moveToken
	cancelTweens()

	-- 3분할: Split 모드, 또는 시청자 모드(Auto)에서 시그가 진행 중일 때
	MultiCamView.SetActive(nextMode == "Split" or (nextMode == "Auto" and sig.Active))

	if nextMode == "Free" then
		setCameraType(false)
	else
		if previous == "Free" and camera then
			-- 자유 시점에서 넘어올 때 현재 화면에서 출발해 튀지 않게
			baseCF.Value = camera.CFrame
			baseFov.Value = camera.FieldOfView
		end
		setCameraType(true)
		if nextMode == "Auto" then
			sig.Smoothed = nil
			if not sig.Active then
				runAutoIdle(token)
			end
		elseif nextMode == "Split" then
			local shot = Cam.Shots.Wide
			tweenBase(shotCF(shot), shot.Fov, Cam.TweenTime)
		elseif nextMode == "Lobby" then
			local shot = Cam.Shots.Lobby
			baseCF.Value = shotCF(shot)
			baseFov.Value = shot.Fov
			task.spawn(function()
				-- 로비 뒤 배경: 스튜디오를 아주 천천히 돈다
				local angle = 0
				while moveToken == token do
					angle += 0.12
					local pos = Vector3.new(math.sin(angle) * 40, 16, math.cos(angle) * 44)
					tweenBase(CFrame.lookAt(pos, shot.Look), shot.Fov, 4, Enum.EasingStyle.Linear)
					task.wait(4)
				end
			end)
		else
			local shot = Cam.Shots[nextMode]
			if shot then
				tweenBase(shotCF(shot), shot.Fov, Cam.TweenTime)
			end
		end
	end
	if previous ~= nextMode then
		modeChanged:Fire(nextMode)
	end
end

-- 카메라 쉐이크 (amount: 스터드 단위 흔들림, duration: 초)
function CameraDirector.Shake(amount: number, duration: number)
	if game:GetService("Players").LocalPlayer:GetAttribute("SettingShake") == false then
		return -- 설정에서 카메라 흔들림 끔
	end
	local now = os.clock()
	if now < shakeUntil and amount < shakeAmount then
		shakeUntil = math.max(shakeUntil, now + duration)
		return
	end
	shakeAmount = amount
	shakeUntil = now + duration
end

-- 서버 SigTurn 이벤트 전달 (init.client에서 호출)
function CameraDirector.OnSigTurn(phase: string, performer: Player?, info: any)
	if phase == "Start" then
		sig.Active = true
		sig.Performer = performer
		sig.Grade = if typeof(info) == "table" and typeof(info.Grade) == "string" then info.Grade else "Common"
		sig.Bpm = if typeof(info) == "table" and typeof(info.Bpm) == "number" then info.Bpm else 120
		sig.StartedAt = os.clock()
		sig.ShotIndex = 1
		sig.LastBeat = -1
		sig.Smoothed = nil
		MultiCamView.SetPerformer(performer)
		if mode == "Auto" then
			moveToken += 1
			cancelTweens()
			-- 시청자 모드: 정면캠 3분할로 전환
			MultiCamView.SetActive(true)
		end
		local grade = sig.Grade
		if grade == "Mythic" or grade == "Epic" then
			CameraDirector.Shake((Cam.Shake[grade] or 0.1) * 2.5, 0.8)
		end
	elseif phase == "End" then
		sig.Active = false
		sig.Performer = nil
		MultiCamView.SetPerformer(nil)
		if mode == "Auto" then
			-- 3분할을 끄고 BJ 다각도 방송 컷으로 복귀
			MultiCamView.SetActive(false)
			local camera = Workspace.CurrentCamera
			if camera then
				baseCF.Value = camera.CFrame
				baseFov.Value = camera.FieldOfView
			end
			moveToken += 1
			runAutoIdle(moveToken)
		end
	end
end

-- 역할에 맞는 기본 카메라 (시청자 = AUTO, 플레이어 = 내 시점)
function CameraDirector.ApplyRoleDefault(role: string)
	CameraDirector.SetMode(if role == "Player" then "Free" else "Auto")
end

-- (2026-12-17) 어떤 모드든 카메라가 조명 트러스·천장 높이 위로 올라가지 않게 한다.
-- 내 시점(Custom)에서 앉았다 점프·줌아웃할 때도, 방송 컷이 높게 잡힐 때도 시선 방향을 따라 아래로 끌어내린다.
local CLAMP_NAME = "ExcelCameraHeightClamp"
local function clampHeight()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local maxY = Config.Studio.CameraMaxY
	local cf = camera.CFrame
	local pos = cf.Position
	if pos.Y <= maxY then
		return
	end
	local look = cf.LookVector
	local newPos: Vector3
	if look.Y < -0.15 then
		-- 바라보는 곳(인물·무대) 쪽으로 미끄러져 내려가 구도는 유지한다
		newPos = pos + look * ((pos.Y - maxY) / -look.Y)
	else
		newPos = Vector3.new(pos.X, maxY, pos.Z)
	end
	camera.CFrame = cf.Rotation + newPos
end

function CameraDirector.Init()
	if started then
		return
	end
	started = true
	local camera = Workspace.CurrentCamera
	if camera then
		baseCF.Value = camera.CFrame
	end
	RunService:BindToRenderStep(RENDER_NAME, Enum.RenderPriority.Camera.Value + 1, onRender)
	RunService:BindToRenderStep(CLAMP_NAME, Enum.RenderPriority.Camera.Value + 2, clampHeight)
	player.CharacterAdded:Connect(function()
		if mode == "Free" then
			task.defer(setCameraType, false)
		end
	end)
end

return CameraDirector
