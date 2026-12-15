--!strict
-- src/server/SigAudioService.luau
-- 시그 오디오 자동 매핑 + 재생 시간 측정 (서버 권위, Config.SigAudio).
--  1) Config.SigAudio.AssetIds(순서 무관)를 MarketplaceService:GetProductInfo(id)로 pcall 조회
--  2) 반환 Name이 SigCatalog 시그의 AudioName(없으면 Name)과 같으면 그 시그에 "rbxassetid://id"를 붙인다
--     (공백·대소문자 차이는 무시, 정확히 같은 이름이 없으면 한쪽이 다른 쪽을 포함하는 경우까지 허용)
--  3) 서버에서 Sound를 불러와 TimeLength를 재고, 재생 시간 = math.min(TimeLength, MaxDuration)
--  SigTurnService는 Get(sigId)로 SoundId와 재생 시간을 받아 "Start"에 실어 보낸다. 못 찾으면 SoundId = nil.

local MarketplaceService = game:GetService("MarketplaceService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local Config = require(ReplicatedStorage.Shared.Config)
local SigCatalog = require(ReplicatedStorage.Shared.SigCatalog)

local SigAudioService = {}

type Entry = { SoundId: string, AssetName: string, Length: number, Duration: number }

local SA = Config.SigAudio
local entries: { [string]: Entry } = {}
local started = false

local function normalize(text: string): string
	return string.lower((string.gsub(text, "%s+", "")))
end

local function findSigByName(assetName: string): SigCatalog.SigDef?
	local key = normalize(assetName)
	if key == "" then
		return nil
	end
	local partial: SigCatalog.SigDef? = nil
	for _, def in SigCatalog.List do
		if not def.Premium then
			local target = normalize(def.AudioName or def.Name)
			if target == key then
				return def
			end
			if partial == nil and target ~= "" and (string.find(key, target, 1, true) or string.find(target, key, 1, true)) then
				partial = def
			end
		end
	end
	return partial
end

-- 서버에서 곡을 불러와 길이(초)를 잰다. 실패하면 0
local function measureLength(soundId: string, folder: Folder): number
	local sound = Instance.new("Sound")
	sound.Name = "Probe"
	sound.SoundId = soundId
	sound.Volume = 0
	sound.Parent = folder
	local deadline = os.clock() + SA.LoadTimeout
	while not sound.IsLoaded and os.clock() < deadline do
		task.wait(0.2)
	end
	local length = if sound.IsLoaded then sound.TimeLength else 0
	sound:Destroy()
	return length
end

local function resolveOne(id: number, folder: Folder)
	local ok, info = pcall(function()
		return MarketplaceService:GetProductInfo(id, Enum.InfoType.Asset)
	end)
	if not ok or typeof(info) ~= "table" or typeof(info.Name) ~= "string" then
		warn(("[SigAudioService] 오디오 %d 정보 조회 실패: %s"):format(id, tostring(info)))
		return
	end
	local def = findSigByName(info.Name)
	if not def then
		warn(("[SigAudioService] 오디오 %d 이름 '%s'과 같은 시그가 없어요"):format(id, info.Name))
		return
	end
	if entries[def.Id] then
		warn(("[SigAudioService] 시그 '%s'에 오디오가 두 번 매칭됐어요 (%d 무시)"):format(def.Name, id))
		return
	end
	local soundId = "rbxassetid://" .. tostring(id)
	local length = measureLength(soundId, folder)
	local duration = if length > 0 then math.min(length, SA.MaxDuration) else math.min(def.Duration, SA.MaxDuration)
	entries[def.Id] = { SoundId = soundId, AssetName = info.Name, Length = length, Duration = duration }
	print(("[SigAudioService] %s <- %s ('%s', 곡 %.1f초 -> 재생 %.1f초)"):format(def.Name, soundId, info.Name, length, duration))
end

-- ============================================================
-- Public API
-- ============================================================

-- 시그의 매칭된 SoundId(없으면 nil)와 재생 시간(초, 최대 MaxDuration)
function SigAudioService.Get(sigId: string): (string?, number)
	local entry = entries[sigId]
	if entry then
		return entry.SoundId, entry.Duration
	end
	local def = SigCatalog.Get(sigId)
	local fallback = if def and def.Duration > 0 then def.Duration else SA.FallbackDuration
	return nil, math.min(fallback, SA.MaxDuration)
end

function SigAudioService.Init()
	if started then
		return
	end
	started = true
	local folder = Instance.new("Folder")
	folder.Name = "SigAudioProbe"
	folder.Parent = SoundService
	for _, id in SA.AssetIds do
		task.spawn(resolveOne, id, folder)
	end
	-- 다 끝난 뒤 매칭이 빠진 시그를 알려 준다
	task.delay(SA.LoadTimeout + 8, function()
		for _, def in SigCatalog.List do
			if not def.Premium and not entries[def.Id] then
				warn(("[SigAudioService] 시그 '%s'에 맞는 오디오를 못 찾아 등급별 기본 곡으로 재생해요"):format(def.Name))
			end
		end
	end)
end

return SigAudioService
