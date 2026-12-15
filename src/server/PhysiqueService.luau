--!strict
-- src/server/PhysiqueService.luau
-- 로비 피지컬 강화 (서버 권위 + DataStore 저장).
--  - 라인: 남자 BJ "피지컬 업그레이드"(키·어깨/상체·피지컬 스타일) / 여자 BJ "스타일 업그레이드"(키·비율 밸런스·실루엣 라인)
--  - 코인을 써서 트랙별 1~MaxLevel 단계로 강화한다. 라인별 단계는 따로 저장되고, 라인은 자유롭게 바꿀 수 있다.
--  - 외형 반영: R15 Humanoid의 표준 바디 스케일 NumberValue(BodyHeightScale 등)만 바꾼다.
--      값 = 내 원래 아바타 값 -> 트랙 Target 쪽으로 (단계 / MaxLevel) 만큼, Config.Physique.Ranges(Roblox 허용 범위) 안으로 고정.
--      Humanoid 자동 스케일링이 즉시 반영하고, 캐릭터 복제로 모든 클라이언트에 보인다. R6는 스케일이 없어 건너뛴다.
--  - 저장: { Line, Levels = { Male = {..}, Female = {..} } } 를 DataStore(Config.Physique.DataStoreName)에 저장.
--      강화 후 SaveDebounce 초 뒤 한 번, 퇴장·서버 종료 때 한 번 더. DataStore가 막힌 환경(Studio API 꺼짐)은 세션 단위.
--  - 총 단계가 AuraMinLevel 이상이면 은은한 피지컬 오라(ParticleEmitter)를 HumanoidRootPart에 붙인다.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local UserAssetService = require(script.Parent.UserAssetService)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local EconomyService = require(script.Parent.EconomyService)

local PhysiqueService = {}

local P = Config.Physique

type Levels = { [string]: number }
type Record = { Line: string, Levels: { [string]: Levels } }
type State = {
	Record: Record,
	Loaded: boolean,
	Persistent: boolean,
	Dirty: boolean,
	SaveToken: number,
	LastRequest: number,
}

local SCALE_DEFAULTS: { [string]: number } = {
	BodyHeightScale = 1,
	BodyWidthScale = 1,
	BodyDepthScale = 1,
	BodyProportionScale = 0,
	BodyTypeScale = 0,
}

local started = false
local store: DataStore? = nil
local states: { [Player]: State } = {}
-- 캐릭터별 원래 아바타 스케일 (강화 전 값)
local baseScales: { [Model]: { [string]: number } } = setmetatable({}, { __mode = "k" }) :: any

local function key(player: Player): string
	return "u_" .. tostring(player.UserId)
end

local function lineSpec(line: string)
	return P.Lines[line] or P.Lines[P.LineOrder[1]]
end

local function defaultLine(player: Player): string
	local channel = player:GetAttribute(Config.Channels.Attribute)
	return if channel == "Female" then "Female" else "Male"
end

local function sanitize(raw: any, player: Player): Record
	local record: Record = { Line = defaultLine(player), Levels = {} }
	if typeof(raw) == "table" then
		if typeof(raw.Line) == "string" and P.Lines[raw.Line] then
			record.Line = raw.Line
		end
		local levels = if typeof(raw.Levels) == "table" then raw.Levels else {}
		for lineId, spec in P.Lines do
			local saved = if typeof(levels[lineId]) == "table" then levels[lineId] else {}
			local out: Levels = {}
			for _, track in spec.Tracks do
				out[track.Id] = math.clamp(math.floor(tonumber(saved[track.Id]) or 0), 0, P.MaxLevel)
			end
			record.Levels[lineId] = out
		end
	else
		for lineId, spec in P.Lines do
			local out: Levels = {}
			for _, track in spec.Tracks do
				out[track.Id] = 0
			end
			record.Levels[lineId] = out
		end
	end
	return record
end

local function totalLevel(record: Record): number
	local sum = 0
	for _, v in record.Levels[record.Line] or {} do
		sum += v
	end
	return sum
end

local function gradeFor(total: number): { Min: number, Name: string, Color: Color3 }
	local pick = P.Grades[1]
	for _, g in P.Grades do
		if total >= g.Min then
			pick = g
		end
	end
	return pick
end

-- ============================================================
-- 외형 반영
-- ============================================================

local function scaleValue(humanoid: Humanoid, name: string): NumberValue?
	local v = humanoid:FindFirstChild(name)
	if v and v:IsA("NumberValue") then
		return v
	end
	if humanoid.RigType ~= Enum.HumanoidRigType.R15 then
		return nil
	end
	local created = Instance.new("NumberValue")
	created.Name = name
	created.Value = SCALE_DEFAULTS[name] or 1
	created.Parent = humanoid
	return created
end

local function captureBase(character: Model, humanoid: Humanoid)
	if baseScales[character] then
		return
	end
	local base: { [string]: number } = {}
	for name, default in SCALE_DEFAULTS do
		local v = humanoid:FindFirstChild(name)
		base[name] = if v and v:IsA("NumberValue") then v.Value else default
	end
	baseScales[character] = base
	character.Destroying:Once(function()
		baseScales[character] = nil
	end)
end

local function applyAura(character: Model, total: number)
	local root = character:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		return
	end
	local existing = root:FindFirstChild("PhysiqueAura")
	if total < P.AuraMinLevel then
		UserAssetService.ApplyAura(character, nil)
		if existing then
			existing:Destroy()
		end
		return
	end
	local grade = gradeFor(total)
	local gradeIndex = table.find(P.Grades, grade) or 1
	local power = gradeIndex / #P.Grades -- 0~1: 등급이 높을수록 진한 오라
	-- 사용자 지정 VFX 오라 (UserAssets/Auras): 높은 등급에서 몸 전체에 붙는다
	UserAssetService.ApplyAura(character, Config.UserAssets.PhysiqueAuras[gradeIndex])
	local emitter: ParticleEmitter
	if existing and existing:IsA("ParticleEmitter") then
		emitter = existing
	else
		emitter = Instance.new("ParticleEmitter")
		emitter.Name = "PhysiqueAura"
		emitter.LightEmission = 0.7
		emitter.Rate = 6
		emitter.Lifetime = NumberRange.new(1.2, 1.8)
		emitter.Speed = NumberRange.new(0.6, 1.2)
		emitter.SpreadAngle = Vector2.new(180, 180)
		emitter.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 0) })
		emitter.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 1) })
		local tex = (Config.Assets.Images :: any).Sparkle
		if typeof(tex) == "string" and tex ~= "" then
			emitter.Texture = tex
		end
		emitter.Parent = root
	end
	emitter.Color = ColorSequence.new(grade.Color, Config.UI.Gold)
	emitter.Rate = 4 + power * 22
	emitter.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3 + power * 0.5), NumberSequenceKeypoint.new(1, 0) })
	emitter.Speed = NumberRange.new(0.6 + power, 1.2 + power * 2)
	local light = root:FindFirstChild("PhysiqueAuraLight")
	if power >= 0.5 then
		if not light then
			local l = Instance.new("PointLight")
			l.Name = "PhysiqueAuraLight"
			l.Parent = root
			light = l
		end
		local l = light :: PointLight
		l.Color = grade.Color
		l.Range = 6 + power * 8
		l.Brightness = 0.4 + power * 1.2
	elseif light then
		light:Destroy()
	end
end

-- 남자 BJ 식스팩 (Config.Physique.SixPack): 상체 앞면 ShirtGraphic. 원래 티셔츠 그래픽은 Attribute로 기억했다가 되돌린다
local SIXPACK_ATTR = "PhysiqueOriginalGraphic"
local function applySixPack(character: Model, on: boolean)
	local cfg = P.SixPack
	local graphic = character:FindFirstChildOfClass("ShirtGraphic")
	if on then
		if not graphic then
			local g = Instance.new("ShirtGraphic")
			g.Name = "PhysiqueSixPack"
			g.Parent = character
			graphic = g
		elseif graphic:GetAttribute(SIXPACK_ATTR) == nil and graphic.Name ~= "PhysiqueSixPack" then
			graphic:SetAttribute(SIXPACK_ATTR, graphic.Graphic)
		end
		local g = graphic :: ShirtGraphic
		if g.Graphic ~= cfg.Graphic then
			g.Graphic = cfg.Graphic
		end
	elseif graphic then
		if graphic.Name == "PhysiqueSixPack" then
			graphic:Destroy()
		else
			local original = graphic:GetAttribute(SIXPACK_ATTR)
			if typeof(original) == "string" then
				graphic.Graphic = original
				graphic:SetAttribute(SIXPACK_ATTR, nil)
			end
		end
	end
end

local function applyToCharacter(player: Player)
	local state = states[player]
	local character = player.Character
	if not (state and state.Loaded and character) then
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.RigType ~= Enum.HumanoidRigType.R15 then
		return
	end
	-- 원래 아바타 스케일이 붙기 전에 기준값을 잡지 않는다 (CharacterAppearanceLoaded에서 다시 호출됨)
	if not baseScales[character] and not player:HasAppearanceLoaded() then
		return
	end
	captureBase(character, humanoid)
	local base = baseScales[character]
	local record = state.Record
	local levels = record.Levels[record.Line] or {}
	-- 이번 라인이 건드리지 않는 스케일은 원래 값으로 되돌린다 (라인 전환 대비)
	local finals: { [string]: number } = {}
	for name, v in base do
		finals[name] = v
	end
	for _, track in lineSpec(record.Line).Tracks do
		local t = (levels[track.Id] or 0) / P.MaxLevel
		for name, target in track.Targets do
			local from = base[name] or SCALE_DEFAULTS[name] or 1
			local range = P.Ranges[name]
			local value = from + (target - from) * t
			if range then
				value = math.clamp(value, math.min(range.Min, from), math.max(range.Max, from))
			end
			finals[name] = value
		end
	end
	for name, value in finals do
		local v = scaleValue(humanoid, name)
		if v and math.abs(v.Value - value) > 1e-4 then
			v.Value = value
		end
	end
	local total = totalLevel(record)
	applyAura(character, total)
	applySixPack(character, record.Line == "Male" and total >= P.SixPack.MinLevel)
	player:SetAttribute(P.LineAttribute, record.Line)
	player:SetAttribute(P.LevelAttribute, total)
	player:SetAttribute(P.StampAttribute, (tonumber(player:GetAttribute(P.StampAttribute)) or 0) + 1)
end

-- ============================================================
-- 저장
-- ============================================================

local function save(player: Player)
	local state = states[player]
	local ds = store
	if not (state and state.Persistent and state.Dirty and ds) then
		return
	end
	state.Dirty = false
	local data = { Line = state.Record.Line, Levels = state.Record.Levels }
	local ok, err = pcall(function()
		ds:SetAsync(key(player), data, { player.UserId })
	end)
	if not ok then
		state.Dirty = true
		warn("[PhysiqueService] 피지컬 저장 실패: " .. tostring(err))
	end
end

local function scheduleSave(player: Player)
	local state = states[player]
	if not state then
		return
	end
	state.Dirty = true
	state.SaveToken += 1
	local token = state.SaveToken
	task.delay(P.SaveDebounce, function()
		local s = states[player]
		if s and s.SaveToken == token then
			save(player)
		end
	end)
end

local function load(player: Player)
	local state: State = {
		Record = sanitize(nil, player),
		Loaded = false,
		Persistent = false,
		Dirty = false,
		SaveToken = 0,
		LastRequest = 0,
	}
	states[player] = state
	local ds = store
	if ds then
		local ok: boolean, raw: any = false, nil
		for attempt = 1, 3 do
			ok, raw = pcall(function()
				return ds:GetAsync(key(player))
			end)
			if ok then
				break
			end
			task.wait(attempt)
		end
		if ok then
			state.Record = sanitize(raw, player)
			state.Persistent = true
		else
			warn("[PhysiqueService] 피지컬 기록을 불러오지 못해 세션 단위로 진행합니다: " .. tostring(raw))
		end
	end
	if states[player] ~= state then
		return
	end
	state.Loaded = true
	applyToCharacter(player)
end

-- ============================================================
-- 요청
-- ============================================================

local function snapshot(player: Player, state: State, ok: boolean, message: string?): any
	local record = state.Record
	local total = totalLevel(record)
	local grade = gradeFor(total)
	return {
		Ok = ok,
		Message = message,
		Line = record.Line,
		Levels = record.Levels[record.Line],
		Total = total,
		Grade = grade.Name,
		Coins = EconomyService.GetCoins(player),
		Persistent = state.Persistent,
		Costs = P.Costs,
		MaxLevel = P.MaxLevel,
	}
end

local function upgrade(player: Player, state: State, trackId: any): any
	local record = state.Record
	local spec = lineSpec(record.Line)
	local track: Config.PhysiqueTrack? = nil
	for _, t in spec.Tracks do
		if t.Id == trackId then
			track = t
		end
	end
	if not track then
		return snapshot(player, state, false, "알 수 없는 강화 항목이에요.")
	end
	local levels = record.Levels[record.Line]
	local current = levels[track.Id] or 0
	if current >= P.MaxLevel then
		return snapshot(player, state, false, ("%s은(는) 이미 최고 단계예요."):format(track.Name))
	end
	local cost = P.Costs[current + 1] or P.Costs[#P.Costs]
	if not EconomyService.TrySpendCoins(player, cost) then
		return snapshot(player, state, false, ("코인이 부족해요 (%d 필요)"):format(cost))
	end
	levels[track.Id] = current + 1
	applyToCharacter(player)
	-- 레벨업 순간 이펙트 (사용자 VFX 팩, 없으면 건너뜀)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		UserAssetService.Burst(Config.UserAssets.LevelUpBurst, root.CFrame)
	end
	scheduleSave(player)
	return snapshot(player, state, true, ("%s %d단계 달성!"):format(track.Name, current + 1))
end

-- ============================================================
-- Public API
-- ============================================================

function PhysiqueService.Init()
	if started then
		return
	end
	started = true
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(P.DataStoreName)
	end)
	if ok then
		store = result
	else
		warn("[PhysiqueService] DataStore를 쓸 수 없어 피지컬 강화를 세션 단위로 운영합니다.")
	end

	Remotes.GetFunction(Remotes.Functions.Physique).OnServerInvoke = function(player: Player, action: any, arg: any)
		local state = states[player]
		if not state or not state.Loaded then
			return { Ok = false, Message = "피지컬 정보를 불러오는 중이에요." }
		end
		if action == "Get" then
			return snapshot(player, state, true, nil)
		end
		local now = os.clock()
		if now - state.LastRequest < P.RequestCooldown then
			return snapshot(player, state, false, nil)
		end
		state.LastRequest = now
		if action == "Upgrade" then
			return upgrade(player, state, arg)
		elseif action == "SetLine" then
			if typeof(arg) ~= "string" or not P.Lines[arg] then
				return snapshot(player, state, false, "알 수 없는 라인이에요.")
			end
			if state.Record.Line ~= arg then
				state.Record.Line = arg
				applyToCharacter(player)
				scheduleSave(player)
			end
			return snapshot(player, state, true, ("%s · %s"):format(P.Lines[arg].Label, P.Lines[arg].Title))
		end
		return snapshot(player, state, false, nil)
	end

	local function hook(player: Player)
		task.spawn(load, player)
		player.CharacterAppearanceLoaded:Connect(function()
			applyToCharacter(player)
		end)
	end
	Players.PlayerAdded:Connect(hook)
	for _, player in Players:GetPlayers() do
		hook(player)
		if player:HasAppearanceLoaded() then
			task.defer(applyToCharacter, player)
		end
	end
	Players.PlayerRemoving:Connect(function(player)
		save(player)
		states[player] = nil
	end)
	game:BindToClose(function()
		for player in states do
			task.spawn(save, player)
		end
		task.wait(2)
	end)
end

return PhysiqueService
