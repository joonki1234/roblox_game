--!strict
-- src/client/StudioSoundController.luau
-- 스튜디오 사운드 파이프라인 (클라이언트 전용, 로컬 2D 재생).
--  - 모든 음악·효과음은 SoundService 직속 Sound (3D 위치·거리 제한 없음)
--  - 로비: Config.Audio.LobbyPlaylist / 방송: Config.Audio.StudioPlaylist 를 순서대로 이어 튼다 (곡이 끝나면 다음 곡)
--  - 시그: Config.Audio.SigMusic[등급] 후보 중 1곡으로 크로스페이드, 끝나면 플레이리스트로 복귀
--  - 후원: 음악 덕킹 -> 에어혼 + 빵빠레 -> 전자음성(AudioTextToSpeech)
--  - 재생 전 검증: Sound.IsLoaded 와 Sound.TimeLength > 0. LOAD_TIMEOUT 안에 못 불러오면 경고를 남기고 즉시 다음 곡으로 넘어간다.
--  - 곡이 바뀔 때마다 Output 창에 "[StudioSound] Now playing: 제목 | SoundId" 를 출력한다.
-- 실제 볼륨 = 곡 볼륨 x Master x 채널 믹서 x 덕킹

local ContentProvider = game:GetService("ContentProvider")
local SoundService = game:GetService("SoundService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local StudioSoundController = {}

local Audio = Config.Audio

type TrackSpec = { SoundId: string, Title: string, Volume: number, StartTime: number?, Fallback: string? }
type Channel = {
	Name: string,
	Sound: Sound,
	Mix: NumberValue,
	List: { TrackSpec },
	Index: number,
	Track: TrackSpec?,
	Token: number,
	Loop: boolean, -- true = 한 곡 반복(시그), false = 끝나면 다음 곡(플레이리스트)
	Active: boolean,
	Loading: boolean,
}

local LOAD_TIMEOUT = 6
local rng = Random.new()

local started = false
local mixDuck: NumberValue
local lobbyCh: Channel
local studioCh: Channel
local sigCh: Channel
local lobbyMode = false
local duckToken = 0
local lastHornAt = -math.huge

local function volumeOf(ch: Channel): number
	local track = ch.Track
	local base = if track then track.Volume else 0.5
	local musicOn = game:GetService("Players").LocalPlayer:GetAttribute("SettingMusic") ~= false -- 설정에서 배경 음악 끔
	return base * Audio.MasterVolume * ch.Mix.Value * mixDuck.Value * (if musicOn then 1 else 0)
end

local function applyAll()
	for _, ch in { lobbyCh, studioCh, sigCh } do
		if ch then
			ch.Sound.Volume = volumeOf(ch)
		end
	end
end

local function tweenTo(value: NumberValue, target: number, time: number): Tween
	local tween = TweenService:Create(value, TweenInfo.new(time, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), { Value = target })
	tween:Play()
	return tween
end

-- SoundService 직속 2D Sound
local function newSound(name: string, looped: boolean): Sound
	local sound = Instance.new("Sound")
	sound.Name = name
	sound.Looped = looped
	sound.Volume = 0
	sound.RollOffMaxDistance = 100000
	sound.Parent = SoundService
	return sound
end

-- 불러오기 대기 후 검증: IsLoaded 그리고 TimeLength > 0
local function waitLoaded(sound: Sound, id: string): boolean
	local deadline = os.clock() + LOAD_TIMEOUT
	task.wait() -- SoundId 교체 직후 이전 곡의 IsLoaded 값이 남아 있지 않게 한 프레임 기다린다
	-- 다운로드를 바로 요청 (실패해도 아래 폴링이 시간 초과로 판정)
	task.spawn(function()
		pcall(function()
			ContentProvider:PreloadAsync({ sound })
		end)
	end)
	while os.clock() < deadline do
		if sound.SoundId ~= id then
			return false
		end
		if sound.IsLoaded and sound.TimeLength > 0 then
			return true
		end
		task.wait(0.1)
	end
	return sound.IsLoaded and sound.TimeLength > 0
end

local playIndex: (ch: Channel, index: number, attempts: number) -> ()

-- 채널에서 index번 곡을 검증 후 재생. 실패하면 다음 곡 (목록 전체가 실패하면 10초 뒤 다시 시도)
playIndex = function(ch: Channel, index: number, attempts: number)
	local count = #ch.List
	if count == 0 then
		return
	end
	if attempts >= count then
		warn(("[StudioSound] %s: 재생 가능한 곡이 없습니다 (모든 곡 로드 실패). 10초 뒤 다시 시도합니다."):format(ch.Name))
		ch.Loading = false
		local token = ch.Token
		task.delay(10, function()
			if ch.Token == token and ch.Active then
				playIndex(ch, ch.Index % count + 1, 0)
			end
		end)
		return
	end
	ch.Token += 1
	local token = ch.Token
	local i = (index - 1) % count + 1
	local track = ch.List[i]
	ch.Index = i
	ch.Track = track
	ch.Loading = true
	local sound = ch.Sound
	sound:Stop()
	sound.SoundId = track.SoundId
	task.spawn(function()
		local ok = waitLoaded(sound, track.SoundId)
		if ch.Token ~= token then
			return
		end
		if not ok then
			warn(("[StudioSound] 로드 실패, 다음 곡으로 넘어갑니다: %s | %s"):format(track.Title, track.SoundId))
			playIndex(ch, i + 1, attempts + 1)
			return
		end
		ch.Loading = false
		if not ch.Active then
			return
		end
		sound.TimePosition = track.StartTime or 0
		sound.Volume = volumeOf(ch)
		sound:Play()
		print(("[StudioSound] Now playing (%s): %s | %s | %.0fs"):format(ch.Name, track.Title, track.SoundId, sound.TimeLength))
	end)
end

local function newChannel(name: string, list: { TrackSpec }, loop: boolean): Channel
	local mix = Instance.new("NumberValue")
	mix.Name = "Mix" .. name
	mix.Value = 0
	mix.Changed:Connect(applyAll)
	local ch: Channel = {
		Name = name,
		Sound = newSound(name, loop),
		Mix = mix,
		List = list,
		Index = 1,
		Track = nil,
		Token = 0,
		Loop = loop,
		Active = false,
		Loading = false,
	}
	ch.Sound.Ended:Connect(function()
		if ch.Active and not ch.Loop then
			playIndex(ch, ch.Index + 1, 0)
		end
	end)
	return ch
end

-- 채널 켜기: 멈춰 있으면 지금 곡을 이어서(없으면 처음 곡부터) 튼다
local function activate(ch: Channel, fade: number)
	ch.Active = true
	if ch.Track and not ch.Loading and ch.Sound.IsLoaded and ch.Sound.TimeLength > 0 then
		if not ch.Sound.IsPlaying then
			ch.Sound:Resume()
		end
	elseif not ch.Loading then
		playIndex(ch, ch.Index, 0)
	end
	tweenTo(ch.Mix, 1, fade)
end

local function deactivate(ch: Channel, fade: number, stop: boolean)
	ch.Active = false
	local tween = tweenTo(ch.Mix, 0, fade)
	local token = ch.Token
	tween.Completed:Once(function()
		if not ch.Active and ch.Token == token then
			if stop then
				ch.Sound:Stop()
			else
				ch.Sound:Pause()
			end
		end
	end)
end

-- 한 번 재생하고 사라지는 효과음 (SoundService 직속 2D)
local function playOneShot(track: TrackSpec)
	if track.SoundId == "" then
		return
	end
	local sound = newSound("OneShot", false)
	sound.SoundId = track.SoundId
	sound.Volume = track.Volume * Audio.MasterVolume
	sound.Ended:Once(function()
		sound:Destroy()
	end)
	sound:Play()
	task.delay(4, function()
		if sound.Parent and not sound.IsLoaded then
			warn(("[StudioSound] 효과음 로드 실패: %s | %s"):format(track.Title, track.SoundId))
		end
	end)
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
	game:GetService("Players").LocalPlayer:GetAttributeChangedSignal("SettingMusic"):Connect(function()
		applyAll()
	end)
	if started then
		return
	end
	started = true

	mixDuck = Instance.new("NumberValue")
	mixDuck.Name = "MixDuck"
	mixDuck.Value = 1
	mixDuck.Changed:Connect(applyAll)
	lobbyCh = newChannel("LobbyBGM", Audio.LobbyPlaylist, false)
	studioCh = newChannel("StudioBGM", Audio.StudioPlaylist, false)
	sigCh = newChannel("SigMusic", {}, true)
	applyAll()

	-- 워치독: 켜진 채널이 로딩 중도 아닌데 멈춰 있으면 다음 곡으로 넘긴다
	task.spawn(function()
		while true do
			task.wait(3)
			for _, ch in { lobbyCh, studioCh, sigCh } do
				if ch.Active and not ch.Loading and #ch.List > 0 and not ch.Sound.IsPlaying then
					playIndex(ch, if ch.Loop then ch.Index else ch.Index + 1, 0)
				end
			end
		end
	end)
end

-- 로비 화면이면 로비 플레이리스트, 방송이면 스튜디오 플레이리스트로 크로스페이드
function StudioSoundController.SetLobbyMode(on: boolean)
	if not started or (lobbyMode == on and (if on then lobbyCh.Active else studioCh.Active)) then
		return
	end
	lobbyMode = on
	local fade = 1.2
	if sigCh.Active then
		return -- 시그 곡이 끝나면 StopSigMusic이 맞는 채널을 켠다
	end
	if on then
		deactivate(studioCh, fade, false)
		activate(lobbyCh, fade)
	else
		deactivate(lobbyCh, fade, false)
		activate(studioCh, fade)
	end
end

-- 음악을 잠깐 낮췄다가(덕킹) hold초 뒤 부드럽게 되돌린다. 겹쳐 불리면 마지막 요청 기준으로 연장된다.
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
		speech.Parent = SoundService
		output.Parent = SoundService
		wire.Parent = SoundService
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

-- 시그 시작: 서버가 매칭한 시그 곡(soundId)을 처음부터 재생. 없으면 등급별 후보 중 무작위 1곡(못 불러오면 다음 후보).
-- duration(초)이 있으면 끝나기 Config.SigAudio.FadeOutSeconds 전부터 볼륨을 0까지 줄여 뚝 끊기지 않게 한다.
local sigFadeToken = 0
function StudioSoundController.StartSigMusic(grade: string, soundId: string?, duration: number?)
	if not started then
		return
	end
	local gradeList = Audio.SigMusic[grade] or Audio.SigMusic.Common
	local list = gradeList
	local startIndex: number? = nil
	if soundId and soundId ~= "" then
		-- 시그 곡을 첫 번째로, 못 불러오면 등급별 곡으로 넘어간다
		list = { { SoundId = soundId, Title = "Sig", Volume = Config.SigAudio.Volume, StartTime = 0 } }
		for _, t in gradeList do
			table.insert(list, t)
		end
		startIndex = 1
	end
	if not list or #list == 0 then
		return
	end
	sigFadeToken += 1
	local token = sigFadeToken
	if duration and duration > 0 then
		local fadeTime = math.min(Config.SigAudio.FadeOutSeconds, duration)
		task.delay(math.max(0, duration - fadeTime), function()
			if token == sigFadeToken and sigCh.Active then
				tweenTo(sigCh.Mix, 0, fadeTime)
			end
		end)
	end
	sigCh.List = list
	sigCh.Index = startIndex or rng:NextInteger(1, #list)
	sigCh.Track = nil
	sigCh.Mix.Value = 0
	activate(sigCh, Audio.SigFadeIn)
	deactivate(lobbyCh, Audio.SigFadeIn, false)
	deactivate(studioCh, Audio.SigFadeIn, false)
end

-- 시그 끝: 시그 곡을 줄이고 지금 화면의 플레이리스트로 복귀
function StudioSoundController.StopSigMusic()
	sigFadeToken += 1
	if not started or not sigCh.Active then
		return
	end
	deactivate(sigCh, Audio.SigFadeOut, true)
	activate(if lobbyMode then lobbyCh else studioCh, Audio.SigFadeOut)
end

return StudioSoundController
