--!strict
-- src/client/SigDanceController.luau
-- 시그 전용 댄스 모션 재생 (내 캐릭터만).
--  - 서버 SigTurn "Start"가 나(퍼포머)를 가리키면, info.SigId의 SigCatalog AnimationId를 내 Animator로 반복 재생한다.
--    내 캐릭터 애니메이션은 내 클라이언트가 재생하면 다른 플레이어에게도 자동 복제된다.
--  - 로드/재생에 실패하거나 일정 시간 안에 트랙 길이가 잡히지 않으면 FallbackAnimationId(기본 R15 댄스)로,
--    R6 캐릭터면 R6 기본 댄스로 바꾼다.
--  - SigTurn "End"(또는 캐릭터 교체)에서 멈춘다.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SigCatalog = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("SigCatalog"))

local SigDanceController = {}

local LOAD_TIMEOUT = 2.5 -- 이 시간 안에 트랙 길이가 0이면 로드 실패로 보고 폴백

local localPlayer = Players.LocalPlayer
local currentTrack: AnimationTrack? = nil
local playToken = 0

local function getAnimator(): (Animator?, Humanoid?)
	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return nil, nil
	end
	local animator = humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = humanoid
	end
	return animator, humanoid
end

local function stopCurrent()
	local track = currentTrack
	currentTrack = nil
	if track then
		track:Stop(0.4)
		task.delay(0.5, function()
			track:Destroy()
		end)
	end
end

-- 애니메이션 하나를 반복 재생. 실패하면 nil
local function tryPlay(animator: Animator, animationId: string, speed: number): AnimationTrack?
	if animationId == "" then
		return nil
	end
	local animation = Instance.new("Animation")
	animation.AnimationId = animationId
	local ok, track = pcall(function()
		return animator:LoadAnimation(animation)
	end)
	animation:Destroy()
	if not ok or not track then
		warn(("[SigDanceController] 애니메이션 로드 실패 %s: %s"):format(animationId, tostring(track)))
		return nil
	end
	local animTrack = track :: AnimationTrack
	animTrack.Priority = Enum.AnimationPriority.Action
	animTrack.Looped = true
	animTrack:Play(0.3, 1, speed)
	return animTrack
end

-- 트랙 길이가 잡힐 때까지 기다린다 (0이면 에셋을 못 받은 것)
local function waitLoaded(track: AnimationTrack, token: number): boolean
	local deadline = os.clock() + LOAD_TIMEOUT
	while os.clock() < deadline do
		if token ~= playToken then
			return true -- 이미 다른 재생으로 넘어감
		end
		if track.Length > 0 then
			return true
		end
		task.wait(0.1)
	end
	return track.Length > 0
end

local function play(sigId: string)
	stopCurrent()
	playToken += 1
	local token = playToken

	local animator, humanoid = getAnimator()
	if not animator or not humanoid then
		return
	end
	local def = SigCatalog.Get(sigId)

	-- R6 캐릭터는 R15 댄스를 못 쓰므로 R6 기본 댄스
	local candidates: { string } = {}
	if humanoid.RigType == Enum.HumanoidRigType.R6 then
		table.insert(candidates, SigCatalog.DefaultDances.R6)
	else
		if def then
			table.insert(candidates, def.AnimationId)
			table.insert(candidates, def.FallbackAnimationId)
		end
		table.insert(candidates, SigCatalog.DefaultDances.R15[1])
	end
	local speed = if def then def.AnimationSpeed else 1

	task.spawn(function()
		local tried: { [string]: boolean } = {}
		for _, id in candidates do
			if token ~= playToken then
				return
			end
			if not tried[id] then
				tried[id] = true
				local track = tryPlay(animator, id, speed)
				if track then
					currentTrack = track
					if waitLoaded(track, token) then
						-- 로벅스 전용 프리미엄 시그: ComboSeconds마다 다음 댄스 동작으로 이어 추는 콤보 댄스
						local combo = def and def.Combo
						if combo and #combo > 1 then
							local step = def and def.ComboSeconds or 3
							local index = 1
							while token == playToken do
								task.wait(step)
								if token ~= playToken then
									return
								end
								index = index % #combo + 1
								local nextTrack = tryPlay(animator, combo[index], speed)
								if nextTrack then
									local previous = currentTrack
									currentTrack = nextTrack
									if previous and previous ~= nextTrack then
										previous:Stop(0.25)
										task.delay(0.4, function()
											previous:Destroy()
										end)
									end
								end
							end
						end
						return
					end
					warn(("[SigDanceController] %s 재생 실패 -> 기본 댄스로 폴백"):format(id))
					if currentTrack == track then
						stopCurrent()
					end
				end
			end
		end
	end)
end

-- ============================================================
-- Public API
-- ============================================================

function SigDanceController.Init()
	localPlayer.CharacterAdded:Connect(function()
		playToken += 1
		currentTrack = nil
	end)
end

-- SigTurn 이벤트 전달 (init.client에서 호출)
function SigDanceController.OnSigTurn(phase: string, performer: Player?, info: any)
	if performer ~= localPlayer then
		return
	end
	if phase == "Start" then
		local sigId = if typeof(info) == "table" and typeof(info.SigId) == "string" then info.SigId else ""
		play(sigId)
	elseif phase == "End" then
		playToken += 1
		stopCurrent()
	end
end

return SigDanceController
