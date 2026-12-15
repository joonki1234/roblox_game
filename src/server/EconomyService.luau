--!strict
-- src/server/EconomyService.luau
-- 코인(Coins)·누적 별풍선(Balloons) 스탯 접근을 한곳에 모은 서버 모듈.
-- 코인 차감/지급과 별풍선 적립은 모두 여기를 거쳐 서버에서만 일어난다.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local EconomyService = {}

local started = false

local function getStat(player: Player, statName: string): NumberValue?
	local stats = player:FindFirstChild("leaderstats")
	local stat = stats and stats:FindFirstChild(statName)
	if stat and stat:IsA("NumberValue") then
		return stat
	end
	return nil
end

-- leaderstats는 ExcelBoardService가 만든다. 여기서는 Coins만 덧붙인다.
local function setupCoins(player: Player)
	local stats = player:WaitForChild("leaderstats", 10)
	if not stats or player.Parent == nil then
		warn(("[EconomyService] %s의 leaderstats를 찾지 못해 Coins를 만들지 않았습니다."):format(player.Name))
		return
	end
	if stats:FindFirstChild(Config.Economy.CoinStatName) then
		return
	end

	local coins = Instance.new("NumberValue")
	coins.Name = Config.Economy.CoinStatName
	coins.Value = Config.Economy.StartingCoins
	coins.Parent = stats
	if player:GetAttribute(Config.Gacha.TicketAttribute) == nil then
		player:SetAttribute(Config.Gacha.TicketAttribute, 0)
	end
	if player:GetAttribute(Config.Contribution.Attribute) == nil then
		player:SetAttribute(Config.Contribution.Attribute, 0)
	end
end

-- ============================================================
-- Public API
-- ============================================================

function EconomyService.GetCoins(player: Player): number
	local stat = getStat(player, Config.Economy.CoinStatName)
	return stat and stat.Value or 0
end

function EconomyService.AddCoins(player: Player, amount: number)
	local stat = getStat(player, Config.Economy.CoinStatName)
	if stat and amount > 0 then
		stat.Value += amount
	end
end

-- 잔액이 충분할 때만 차감하고 true를 돌려준다.
function EconomyService.TrySpendCoins(player: Player, amount: number): boolean
	local stat = getStat(player, Config.Economy.CoinStatName)
	if not stat or amount < 0 or stat.Value < amount then
		return false
	end
	stat.Value -= amount
	return true
end

function EconomyService.GetBalloons(player: Player): number
	local stat = getStat(player, Config.Leaderboard.StatName)
	return stat and stat.Value or 0
end

-- 누적 별풍선 적립. 값이 바뀌면 ExcelBoardService가 디바운스 후 순위·직급을 다시 산정한다.
-- contribution = 기여도(별풍선 x 시그 카드 배율). 없으면 별풍선 그대로.
function EconomyService.AddBalloons(player: Player, amount: number, contribution: number?)
	local stat = getStat(player, Config.Leaderboard.StatName)
	if stat and amount > 0 then
		stat.Value += amount
		EconomyService.AddContribution(player, contribution or amount)
	end
end

-- 별풍선 지불 (시그 선물). 잔액이 충분할 때만 차감하고 true
function EconomyService.TrySpendBalloons(player: Player, amount: number): boolean
	local stat = getStat(player, Config.Leaderboard.StatName)
	if not stat or amount < 0 or stat.Value < amount then
		return false
	end
	stat.Value -= amount
	return true
end

-- 기여도 (순위표 "기여도" 칸). 선물 보낸 시청자도 기여도가 쌓인다.
function EconomyService.GetContribution(player: Player): number
	local value = player:GetAttribute(Config.Contribution.Attribute)
	return if typeof(value) == "number" then value else 0
end

function EconomyService.AddContribution(player: Player, amount: number)
	if amount > 0 then
		player:SetAttribute(Config.Contribution.Attribute, EconomyService.GetContribution(player) + math.floor(amount))
	end
end

-- 시그 뽑기권: (2026-12-16) 화폐 2종 통일로 폐지. 남은 지급 경로가 있어도 뽑기권 대신 코인(1장 = Gacha.SingleCost)을 준다.
function EconomyService.GetTickets(player: Player): number
	local value = player:GetAttribute(Config.Gacha.TicketAttribute)
	return if typeof(value) == "number" then value else 0
end

function EconomyService.AddTickets(player: Player, amount: number)
	if amount > 0 then
		EconomyService.AddCoins(player, math.floor(amount) * Config.Gacha.SingleCost)
	end
end

function EconomyService.TrySpendTickets(player: Player, amount: number): boolean
	local have = EconomyService.GetTickets(player)
	if amount <= 0 or have < amount then
		return false
	end
	player:SetAttribute(Config.Gacha.TicketAttribute, have - amount)
	return true
end

function EconomyService.Init()
	if started then
		return
	end
	started = true

	Players.PlayerAdded:Connect(function(player)
		task.spawn(setupCoins, player)
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(setupCoins, player)
	end

	-- 전원 기본 코인 지급 (후원·스틸 비용 재원)
	task.spawn(function()
		while true do
			task.wait(Config.Economy.IncomeInterval)
			for _, player in Players:GetPlayers() do
				EconomyService.AddCoins(player, Config.Economy.IncomePerTick)
			end
		end
	end)
end

return EconomyService
