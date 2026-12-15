--!strict
-- src/server/RankSeatService.luau
-- 서열 좌석 + 순위 역전 알림 (9차, 100% 개인전 직급전쟁).
--  - ExcelBoardService.Ranked(별풍선이 바뀔 때마다 RankService.Compute 결과)를 받아
--    1) 누가 누구를 제치고 순위가 올랐는지 찾아 RankShift 배너를 모두에게 보낸다.
--    2) SeatService.ArrangeByRank로 착석 BJ를 순위대로 대표석 → 부대표석(05) → 이사석(06) … 순서에 즉시 다시 앉힌다.
--  - 누가 새로 앉거나 일어날 때도 서열 좌석을 다시 맞춘다(짧게 묶어서).
--  - 순위·좌석 결정은 전부 서버 권위. 클라이언트는 배너·서열표만 그린다.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local EconomyService = require(script.Parent.EconomyService)
local ExcelBoardService = require(script.Parent.ExcelBoardService)
local RankService = require(script.Parent.RankService)
local SeatService = require(script.Parent.SeatService)

local RankSeatService = {}

local started = false
local shiftRemote: RemoteEvent
local lastRankOf: { [Player]: number } = {}
local arrangeQueued = false
local latestOrder: { Player } = {}

local function seatTitle(number: number?): string?
	if number == nil then
		return nil
	end
	return Config.Seats.SlotTitles[number]
end

local function arrangeNow()
	arrangeQueued = false
	local order = latestOrder
	if #order == 0 then
		return
	end
	local moves = SeatService.ArrangeByRank(order)
	-- 역전 배너가 없던 이동(예: 대표석이 비어 1위가 올라감)은 좌석 이동만 알린다
	for _, move in moves do
		if move.To == 0 then
			shiftRemote:FireAllClients({
				Player = move.Player,
				Name = move.Player.DisplayName,
				Rank = table.find(order, move.Player) or 1,
				Seat = 0,
				SeatTitle = seatTitle(0),
				SeatOnly = true,
			})
			break
		end
	end
end

local function queueArrange()
	if arrangeQueued then
		return
	end
	arrangeQueued = true
	task.delay(Config.Seats.RankArrangeDebounce, arrangeNow)
end

local function onRanked(ranked: { any })
	local order: { Player } = {}
	local rankOf: { [Player]: number } = {}
	for i, entry in ranked do
		local p = entry.Player :: Player
		order[i] = p
		rankOf[p] = i
	end

	-- 역전 찾기: 순위가 오른 사람 중 가장 높은 순위 1명만 배너 (후원이 몰려도 도배되지 않게)
	local best: Player? = nil
	local bestRank = math.huge
	for p, rank in rankOf do
		local before = lastRankOf[p]
		if before and rank < before and rank < bestRank and EconomyService.GetBalloons(p) > 0 then
			best = p
			bestRank = rank
		end
	end
	local passed: Player? = nil
	if best then
		-- 내가 차지한 자리에 원래 있던 사람
		for p, before in lastRankOf do
			if p ~= best and before == bestRank and p.Parent ~= nil then
				passed = p
				break
			end
		end
	end
	table.clear(lastRankOf)
	for p, rank in rankOf do
		lastRankOf[p] = rank
	end
	latestOrder = order

	if best and passed then
		shiftRemote:FireAllClients({
			Player = best,
			Name = best.DisplayName,
			Rank = bestRank,
			Passed = passed.DisplayName,
			Seated = SeatService.GetSeatNumber(best) ~= nil,
		})
	end
	queueArrange()
end

function RankSeatService.Init()
	if started then
		return
	end
	started = true
	shiftRemote = Remotes.GetEvent(Remotes.Names.RankShift)

	-- 시작 시점 순위를 기준값으로 잡는다 (접속 직후 배너가 쏟아지지 않게)
	for _, entry in RankService.Compute() do
		lastRankOf[entry.Player] = entry.Rank
		table.insert(latestOrder, entry.Player)
	end

	ExcelBoardService.Ranked:Connect(onRanked)
	SeatService.SeatedChanged:Connect(function()
		local fresh: { Player } = {}
		for _, entry in RankService.Compute() do
			table.insert(fresh, entry.Player)
		end
		latestOrder = fresh
		queueArrange()
	end)
	Players.PlayerRemoving:Connect(function(player)
		lastRankOf[player] = nil
	end)
end

return RankSeatService
