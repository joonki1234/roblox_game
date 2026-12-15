--!strict
-- src/client/StudioSoundController.luau
-- 스튜디오 사운드 파이프라인 (클라이언트 전용, 로컬 재생).
--  - 평소: 기본 클럽/하우스 BGM 루프 (Config.Audio.Bgm)
--  - 후원: BGM(과 시그 곡) 덕킹 -> 에어혼 + 빵빠레 -> 전자음성(AudioTextToSpeech)
--  - 시그: 등급별 댄스 곡으로 크로스페이드, 끝나면 기본 BGM으로 부드럽게 복귀
-- 볼륨은 믹서 값(Bgm/Sig/Duck) 3개를 Tween해서 계산한다: 실제 볼륨 = 트랙 볼륨 x Master x 믹서 x 덕킹
-- SoundId가 빈 문자열이면 그 사운드는 건너뛴다.
-- 재생 보장:
--  - 곡마다 Fallback(SoundId)을 두고, LoadTimeout 초 안에 불러와지지 않으면 경고 후 Fallback으로 바꿔 다시 튼다.
--  - 워치독이 3초마다 "지금 나와야 하는 곡"(로비 BGM / 스튜디오 BGM / 시그 곡)이 멈춰 있으면 다시 재생한다.
--  - 로딩 화면 동안 로비 BGM을 먼저 틀어 첫 화면부터 음악이 나온다.

local SoundService = game:GetService("SoundService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local StudioSoundController = {}

local Audio = Config.Audio

type TrackSpec = { SoundId: string, Title: string, Volume: number, StartTime: number?, Fallback: string? }

local LOAD_TIMEOUT = 7

local started = false
local folder: Folder
local bgm: Sound
local sigSound: Sound
local sigTrackVolume = 0.4
local mixBgm: NumberValue
local mixSig: NumberValue
local mixDuck: NumberValue
local lobbySound: Sound? = nil
local mixLobby: NumberValue? = nil
local lobbyMode = false
local duckToken = 0
local sigToken = 0
local lastHornAt = -math.huge

local sigActive = false

local function apply()
	local master = Audio.MasterVolume
	bgm.Volume = Audio.Bgm.Volume * master * mixBgm.Value * mixDuck.Value
	sigSound.Volume = sigTrackVolume * master * mixSig.Value * mixDuck.Value
	local lobby = lobbySound
	local lobbyMix = mixLobby
	if lobby and lobbyMix then
		lobby.Volume = Audio.LobbyBgm.Volume * master * lobbyMix.Value * mixDuck.Value
	end
end

-- 곡이 LOAD_TIMEOUT 초 안에 안 불러와지면 Fallback으로 바꾼다 (재생 중이었다면 이어서 튼다)
local function guardLoad(sound: Sound, fallback: string?, title: string)
	local id = sound.SoundId
	task.delay(LOAD_TIMEOUT, function()
		if sound.Parent == nil or sound.SoundId ~= id or sound.IsLoaded then
			return
		end
		if fallback and fallback ~= "" and fallback ~= id then
			warn(("[StudioSoundController] '%s'(%s)를 불러오지 못해 대체 곡(%s)으로 바꿉니다."):format(title, id, fallback))
			local wasPlaying = sound.Playing
			sound.SoundId = fallback
			if wasPlaying then
				sound:Play()
			end
		else
			warn(("[StudioSoundController] '%s'(%s)를 불러오지 못했습니다. Config.Audio의 SoundId를 확인하세요."):format(title, id))
		end
	end)
end

local function newMix(name: string, value: number): NumberValue
	local v = Instance.new("NumberValue")
	v.Name = name
	v.Value = value
	v.Parent = folder
	v.Changed:Connect(apply)
	return v
end

local function tweenTo(value: NumberValue, target: number, time: number): Tween
	local tween = TweenService:Create(value, TweenInfo.new(time, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), { Value = target })
	tween:Play()
	return tween
end

local function newSound(name: string, soundId: string, looped: boolean): Sound
	local sound = Instance.new("Sound")
	sound.Name = name
	sound.SoundId = soundId
	sound.Looped = looped
	sound.Volume = 0
	sound.Parent = folder
	return sound
end

-- 한 번 재생하고 사라지는 효과음
local function playOneShot(track: TrackSpec)
	if track.SoundId == "" then
		return
	end
	local sound = newSound("OneShot", track.SoundId, false)
	sound.Volume = track.Volume * Audio.MasterVolume
	guardLoad(sound, track.Fallback, track.Title)
	sound.Ended:Once(function()
		sound:Destroy()
	end)
	sound:Play()
	task.delay(15, function()
		if sound.Parent then
			sound:Destroy()
		end
	end)
end

-- ============================================================
-- Public API
-- ============================================================

function StudioSoundController.Init()
	if started then
		return
	end
	started = true

	folder = Instance.new("Folder")
	folder.Name = "StudioAudio"
	folder.Parent = SoundService

	bgm = newSound("StudioBGM", Audio.Bgm.SoundId, true)
	guardLoad(bgm, Audio.Bgm.Fallback, Audio.Bgm.Title)
	sigSound = newSound("SigMusic", "", true)
	mixBgm = newMix("MixBgm", 1)
	mixSig = newMix("MixSig", 0)
	mixDuck = newMix("MixDuck", 1)
	local lobbyId = Audio.LobbyBgm.SoundId
	if lobbyId ~= "" then
		lobbySound = newSound("LobbyBGM", lobbyId, true)
		guardLoad(lobbySound :: Sound, Audio.LobbyBgm.Fallback, Audio.LobbyBgm.Title)
		mixLobby = newMix("MixLobby", 0)
	end
	apply()
	if Audio.Bgm.SoundId ~= "" then
		bgm:Play()
	end

	-- 워치독: 나와야 하는 곡이 멈춰 있으면 다시 튼다 (로딩 지연·재생 실패 복구)
	task.spawn(function()
		while true do
			task.wait(3)
			local lobby = lobbySound
			if lobbyMode and not sigActive then
				if lobby and not lobby.IsPlaying then
					lobby:Play()
				end
			elseif not sigActive then
				if Audio.Bgm.SoundId ~= "" and not bgm.IsPlaying then
					bgm:Play()
				end
			elseif sigSound.SoundId ~= "" and not sigSound.IsPlaying then
				sigSound:Play()
			end
		end
	end)
end

-- 로비 화면: 스튜디오 클럽 BGM을 내리고 로비 BGM으로 크로스페이드 (방송 입장 시 반대로)
function StudioSoundController.SetLobbyMode(on: boolean)
	if not started or lobbyMode == on then
		return
	end
	lobbyMode = on
	local fade = 1.2
	tweenTo(mixBgm, if on then 0 else 1, fade)
	local lobby = lobbySound
	local lobbyMix = mixLobby
	if lobby and lobbyMix then
		if on then
			if not lobby.IsPlaying then
				lobby:Play()
			end
			tweenTo(lobbyMix, 1, fade)
		else
			local tween = tweenTo(lobbyMix, 0, fade)
			tween.Completed:Once(function()
				if not lobbyMode then
					lobby:Pause()
				end
			end)
		end
	end
end

-- BGM·시그 곡을 잠깐 낮췄다가(덕킹) hold초 뒤 부드럽게 되돌린다. 겹쳐 불리면 마지막 요청 기준으로 연장된다.
function StudioSoundController.Duck(hold: number?)
	duckToken += 1
	local token = duckToken
	tweenTo(mixDuck, Audio.Duck.Level, Audio.Duck.FadeOut)
	task.delay(hold or Audio.Duck.Hold, function()
		if token == duckToken then
			tweenTo(mixDuck, 1, Audio.Duck.FadeIn)
		end
	end)
end

-- 큰 후원: 덕킹 + 에어혼 + 빵빠레. 직전 에어혼과 너무 가까우면 알림음으로 대체한다. 에어혼을 울렸으면 true.
function StudioSoundController.PlayHorn(): boolean
	local now = os.clock()
	StudioSoundController.Duck()
	if now - lastHornAt < Audio.HornMinInterval then
		playOneShot(Audio.Ding)
		return false
	end
	lastHornAt = now
	playOneShot(Audio.AirHorn)
	playOneShot(Audio.Fanfare)
	return true
end

-- 작은 후원 알림음 (덕킹 없음)
function StudioSoundController.PlayDing()
	playOneShot(Audio.Ding)
end

-- 전자음성으로 후원 멘트를 읽는다. AudioTextToSpeech를 쓸 수 없거나 실패하면 조용히 넘어간다(화면 멘트는 따로 뜬다).
function StudioSoundController.Speak(text: string)
	local tts = Audio.Tts
	if not tts.Enabled or text == "" then
		return
	end
	if utf8.len(text) and (utf8.len(text) :: number) > tts.MaxChars then
		local cut = utf8.offset(text, tts.MaxChars + 1)
		if cut then
			text = string.sub(text, 1, cut - 1)
		end
	end
	local ok, err = pcall(function()
		local speech: any = Instance.new("AudioTextToSpeech" :: any)
		speech.Name = "DonationVoice"
		speech.Text = text
		speech.VoiceId = tts.VoiceId
		speech.Volume = tts.Volume * Audio.MasterVolume
		local output: any = Instance.new("AudioDeviceOutput" :: any)
		output.Name = "DonationVoiceOutput"
		local wire: any = Instance.new("Wire" :: any)
		wire.SourceInstance = speech
		wire.TargetInstance = output
		speech.Parent = folder
		output.Parent = folder
		wire.Parent = folder
		local function cleanup()
			for _, inst in { speech, output, wire } do
				if inst.Parent then
					inst:Destroy()
				end
			end
		end
		speech.Ended:Once(cleanup)
		task.delay(12, cleanup)
		speech:Play()
	end)
	if not ok then
		warn("[StudioSoundController] 전자음성(AudioTextToSpeech) 재생 실패, 화면 멘트만 표시: " .. tostring(err))
	end
end

-- 시그 시작: 등급별 댄스 곡으로 크로스페이드
function StudioSoundController.StartSigMusic(grade: string)
	local track: TrackSpec? = Audio.SigMusic[grade] or Audio.SigMusic.Common
	sigToken += 1
	if not track or track.SoundId == "" then
		return
	end
	sigTrackVolume = track.Volume
	sigActive = true
	sigSound:Stop()
	sigSound.SoundId = track.SoundId
	guardLoad(sigSound, track.Fallback, track.Title)
	sigSound.TimePosition = track.StartTime or 0
	mixSig.Value = 0
	sigSound:Play()
	tweenTo(mixSig, 1, Audio.SigFadeIn)
	tweenTo(mixBgm, 0, Audio.SigFadeIn)
end

-- 시그 끝: 시그 곡을 줄이고 기본 BGM으로 복귀
function StudioSoundController.StopSigMusic()
	sigActive = false
	sigToken += 1
	local token = sigToken
	tweenTo(mixBgm, if lobbyMode then 0 else 1, Audio.SigFadeOut)
	local tween = tweenTo(mixSig, 0, Audio.SigFadeOut)
	tween.Completed:Once(function()
		if token == sigToken then
			sigSound:Stop()
		end
	end)
	if not bgm.IsPlaying and Audio.Bgm.SoundId ~= "" then
		bgm:Play()
	end
end

return StudioSoundController
