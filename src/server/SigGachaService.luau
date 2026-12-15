--!strict
-- src/server/SigGachaService.luau
-- 시그 가챠 · 인벤토리 · 대표 시그 장착 (서버 권위).
--  - 인게임 코인으로 1회 / 10회 연속 뽑기. 확률표는 Config.Gacha.Rates, 10연차는 TenPullGuarantee 등급 이상 1장 보장.
--  - 확률 추첨·코인 차감·인벤토리 변경은 모두 여기서만 한다. 클라이언트(SigGachaUI)는 Remotes.Functions.SigGacha로 요청만 보낸다.
--  - 장착 시그는 Player Attribute(EquippedSigId / EquippedSigGrade)로도 노출해 클라이언트 HUD·연출이 읽게 한다.
--  - 장착 등급 혜택(Config.SigPerks)은 GetPerks로 다른 서비스가 가져간다:
--      DonationService(시그 후원 배율), ChatHypeService·DanceExpService(텐션 충전), SeatService(대표석 방어),
--      SigTurnService(LED 테마 등급·화려함, Mythic 쿨타임 단축). 정산 코인 보너스는 4단계 라운드 정산이 읽는다.
-- 인벤토리는 이번 단계에서 세션 단위(서버 메모리)로만 유지한다.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local SigCatalog = require(ReplicatedStorage.Shared.SigCatalog)
local EconomyService = require(script.Parent.EconomyService)

type SigDef = SigCatalog.SigDef

type PlayerData = {
	Inventory: { [string]: number },
	Equipped: string,
	LastRequestAt: number,
}

type RollResult = { Id: string, New: boolean, Refund: number }

local SigGachaService = {}

local Gacha = Config.Gacha
local GRADE_ORDER = Config.StageThemes.GradeOrder

local started = false
local data: { [Player]: PlayerData } = {}
local notifyRemote: RemoteEvent
local rng = Random.new()

local function gradeRank(grade: string): number
	return table.find(GRADE_ORDER, grade) or 0
end

local function totalWeight(): number
	local sum = 0
	for _, rate in Gacha.Rates do
		sum += rate.Weight
	end
	return sum
end

local function rollGrade(): string
	local pick = rng:NextNumber() * totalWeight()
	for _, rate in Gacha.Rates do
		pick -= rate.Weight
		if pick <= 0 then
			return rate.Grade
		end
	end
	return Gacha.Rates[#Gacha.Rates].Grade
end

-- minGrade 이상 등급만 남긴 확률표로 다시 뽑는다 (10연차 보장용)
local function rollGradeAtLeast(minGrade: string): string
	local minRank = gradeRank(minGrade)
	local sum = 0
	for _, rate in Gacha.Rates do
		if gradeRank(rate.Grade) >= minRank then
			sum += rate.Weight
		end
	end
	local pick = rng:NextNumber() * sum
	for _, rate in Gacha.Rates do
		if gradeRank(rate.Grade) >= minRank then
			pick -= rate.Weight
			if pick <= 0 then
				return rate.Grade
			end
		end
	end
	return minGrade
end

local function rollSigOfGrade(grade: string): SigDef
	local list = SigCatalog.ListGachaByRarity(grade) -- 로벅스 전용 프리미엄 시그는 절대 나오지 않는다
	if #list == 0 then
		-- 카탈로그에 그 등급이 없으면 스타터 시그로 대체 (설정 실수 방어)
		return SigCatalog.Get(Gacha.StarterSigId) :: SigDef
	end
	return list[rng:NextInteger(1, #list)]
end

local function publishEquipped(player: Player, state: PlayerData)
	local def = SigCatalog.Get(state.Equipped)
	player:SetAttribute(Gacha.EquippedIdAttribute, state.Equipped)
	player:SetAttribute(Gacha.EquippedGradeAttribute, if def then def.Rarity else "Common")
end

local function snapshot(player: Player, state: PlayerData, ok: boolean, message: string?, results: { RollResult }?)
	local inventory: { [string]: number } = {}
	for id, count in state.Inventory do
		inventory[id] = count
	end
	return {
		Ok = ok,
		Message = message,
		Results = results,
		Inventory = inventory,
		Equipped = state.Equipped,
		Coins = EconomyService.GetCoins(player),
		Tickets = EconomyService.GetTickets(player),
	}
end

-- 한 장 지급: 새 시그면 New, 중복이면 등급별 코인 환급
local function grantSig(player: Player, state: PlayerData, def: SigDef): RollResult
	local owned = state.Inventory[def.Id] or 0
	state.Inventory[def.Id] = owned + 1
	local refund = 0
	if owned > 0 then
		refund = Gacha.DuplicateRefund[def.Rarity] or 0
		if refund > 0 then
			EconomyService.AddCoins(player, refund)
		end
	end
	return { Id = def.Id, New = owned == 0, Refund = refund }
end

local function roll(player: Player, state: PlayerData, count: number): any
	-- 뽑기권이 충분하면 뽑기권을 먼저 쓴다 (1회 = 1장, 10회 = 10장)
	local usedTickets = EconomyService.TrySpendTickets(player, count)
	if not usedTickets then
		local cost = if count == 10 then Gacha.TenCost else Gacha.SingleCost * count
		if not EconomyService.TrySpendCoins(player, cost) then
			return snapshot(player, state, false, ("코인이 부족해요. %d회 뽑기에는 %d코인(또는 뽑기권 %d장)이 필요해요."):format(count, cost, count))
		end
	end

	local grades: { string } = {}
	for i = 1, count do
		grades[i] = rollGrade()
	end
	-- 10연차 보장: 보장 등급 이상이 하나도 없으면 마지막 장을 보장 등급 이상으로 다시 뽑는다
	if count >= 10 then
		local guaranteeRank = gradeRank(Gacha.TenPullGuarantee)
		local hasGuarantee = false
		for _, grade in grades do
			if gradeRank(grade) >= guaranteeRank then
				hasGuarantee = true
				break
			end
		end
		if not hasGuarantee then
			grades[count] = rollGradeAtLeast(Gacha.TenPullGuarantee)
		end
	end

	local results: { RollResult } = {}
	local best: SigDef? = nil
	for _, grade in grades do
		local def = rollSigOfGrade(grade)
		table.insert(results, grantSig(player, state, def))
		if not best or gradeRank(def.Rarity) > gradeRank(best.Rarity) then
			best = def
		end
	end

	-- 고등급 획득 서버 전체 알림
	if best and gradeRank(best.Rarity) >= gradeRank(Gacha.AnnounceGrade) then
		local label = Gacha.GradeLabels[best.Rarity] or best.Rarity
		notifyRemote:FireAllClients(
			("%s님이 %s 시그 [%s] 획득!"):format(player.DisplayName, label, best.Name)
		)
	end

	return snapshot(player, state, true, if usedTickets then ("뽑기권 %d장 사용!"):format(count) else nil, results)
end

-- 등급 확정 뽑기 (코인 전용, Config.Gacha.GuaranteedRolls): 해당 등급 이상 1장
local function rollGuaranteed(player: Player, state: PlayerData, rollId: string): any
	local def = nil
	for _, r in Gacha.GuaranteedRolls do
		if r.Id == rollId then
			def = r
		end
	end
	if not def then
		return snapshot(player, state, false, "없는 뽑기예요.")
	end
	if not EconomyService.TrySpendCoins(player, def.Coins) then
		return snapshot(player, state, false, ("코인이 부족해요. %s에는 %d코인이 필요해요."):format(def.Label, def.Coins))
	end
	local grade = rollGradeAtLeast(def.Grade)
	local sig = rollSigOfGrade(grade)
	local result = grantSig(player, state, sig)
	if gradeRank(sig.Rarity) >= gradeRank(Gacha.AnnounceGrade) then
		local label = Gacha.GradeLabels[sig.Rarity] or sig.Rarity
		notifyRemote:FireAllClients(("%s님이 %s 시그 [%s] 획득!"):format(player.DisplayName, label, sig.Name))
	end
	local gradeLabel = Gacha.GradeLabels[sig.Rarity] or sig.Rarity
	return snapshot(player, state, true, ("[%s] %s 획득!%s"):format(gradeLabel, sig.Name, if result.New then " (NEW)" else ""), { result })
end

local function equip(player: Player, state: PlayerData, sigId: string): any
	local def = SigCatalog.Get(sigId)
	if not def or (state.Inventory[sigId] or 0) <= 0 then
		return snapshot(player, state, false, "보유하지 않은 시그예요.")
	end
	state.Equipped = sigId
	publishEquipped(player, state)
	local perk = Config.SigPerks[def.Rarity]
	return snapshot(
		player,
		state,
		true,
		("대표 시그 [%s] 장착! %s"):format(def.Name, if perk then perk.Summary else "")
	)
end

local function onInvoke(player: Player, action: any, sigId: any): any
	local state = data[player]
	if not state then
		return { Ok = false, Message = "데이터를 준비 중이에요. 잠시 후 다시 시도해 주세요." }
	end
	if typeof(action) ~= "string" then
		return snapshot(player, state, false, "잘못된 요청이에요.")
	end
	if action == "Get" then
		return snapshot(player, state, true, nil)
	end

	local now = os.clock()
	if now - state.LastRequestAt < Gacha.RequestCooldown then
		return snapshot(player, state, false, "조금 천천히 눌러 주세요.")
	end
	state.LastRequestAt = now

	if action == "Roll1" then
		return roll(player, state, 1)
	elseif action == "Roll10" then
		return roll(player, state, 10)
	elseif action == "RollAtLeast" and typeof(sigId) == "string" then
		return rollGuaranteed(player, state, sigId)
	elseif action == "Equip" and typeof(sigId) == "string" then
		return equip(player, state, sigId)
	end
	return snapshot(player, state, false, "잘못된 요청이에요.")
end

local function setupPlayer(player: Player)
	if data[player] then
		return
	end
	local state: PlayerData = {
		Inventory = { [Gacha.StarterSigId] = 1 },
		Equipped = Gacha.StarterSigId,
		LastRequestAt = 0,
	}
	data[player] = state
	publishEquipped(player, state)

	-- Studio(F5) 테스트 전용 코인 지급: "!coins 5000"
	if RunService:IsStudio() then
		player.Chatted:Connect(function(message: string)
			local head, arg = string.match(message, "^(%S+)%s+(%d+)")
			if head == Gacha.StudioCoinCommand and arg then
				local amount = math.clamp(tonumber(arg) or 0, 0, Gacha.StudioCoinMax)
				EconomyService.AddCoins(player, amount)
				notifyRemote:FireClient(player, ("[Studio] 코인 %d 지급"):format(amount))
			end
		end)
	end
end

-- ============================================================
-- Public API
-- ============================================================

-- 로벅스 구매로 프리미엄 시그 지급 (MonetizationService 전용). equipNow면 바로 장착
function SigGachaService.GrantPremium(player: Player, sigId: string, equipNow: boolean): boolean
	local state = data[player]
	local def = SigCatalog.Get(sigId)
	if not state or not def or not def.Premium then
		return false
	end
	state.Inventory[sigId] = math.max(1, state.Inventory[sigId] or 0)
	if equipNow then
		state.Equipped = sigId
		publishEquipped(player, state)
	end
	return true
end

function SigGachaService.Init()
	if started then
		return
	end
	started = true
	notifyRemote = Remotes.GetEvent(Remotes.Names.Notify)

	local gachaRemote = Remotes.GetFunction(Remotes.Functions.SigGacha)
	gachaRemote.OnServerInvoke = onInvoke

	Players.PlayerAdded:Connect(setupPlayer)
	Players.PlayerRemoving:Connect(function(player)
		data[player] = nil
	end)
	for _, player in Players:GetPlayers() do
		setupPlayer(player)
	end
end

-- 장착 중인 시그 (없으면 스타터 시그)
function SigGachaService.GetEquippedSig(player: Player): SigDef
	local state = data[player]
	local def = state and SigCatalog.Get(state.Equipped)
	return def or (SigCatalog.Get(Gacha.StarterSigId) :: SigDef)
end

-- 보유 시그 종류 수 (프로필용)
function SigGachaService.GetOwnedCount(player: Player): number
	local state = data[player]
	local n = 0
	if state then
		for _, count in state.Inventory do
			if count > 0 then
				n += 1
			end
		end
	end
	return n
end

function SigGachaService.GetEquippedGrade(player: Player): string
	return SigGachaService.GetEquippedSig(player).Rarity
end

-- 장착 시그 등급 혜택 (Config.SigPerks). 모르는 등급이면 Common 혜택.
function SigGachaService.GetPerks(player: Player): Config.SigPerk
	return Config.SigPerks[SigGachaService.GetEquippedGrade(player)] or Config.SigPerks.Common
end

return SigGachaService
