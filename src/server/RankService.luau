--!strict
-- src/server/RankService.luau
-- 누적 별풍선 기준 순위 + 직급 산정 (서버 권위).
-- 결과는 Player Attribute(Rank, Tier)로도 기록해 클라이언트/대표석 빌보드가 읽을 수 있게 한다.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TierTable = require(ReplicatedStorage.Shared.TierTable)
local EconomyService = require(script.Parent.EconomyService)

local RankService = {}

export type RankEntry = {
	Player: Player,
	Balloons: number,
	Rank: number,
	Tier: string,
}

-- 전체 플레이어 순위를 다시 계산하고, 각 플레이어의 Rank/Tier Attribute를 갱신한다.
function RankService.Compute(): { RankEntry }
	local ranked: { RankEntry } = {}
	for _, player in Players:GetPlayers() do
		table.insert(ranked, {
			Player = player,
			Balloons = EconomyService.GetBalloons(player),
			Rank = 0,
			Tier = TierTable.ZeroTier,
		})
	end

	-- 별풍선 내림차순, 동점이면 이름 -> UserId 오름차순으로 고정해 갱신마다 순서가 흔들리지 않게 한다.
	table.sort(ranked, function(a, b)
		if a.Balloons ~= b.Balloons then
			return a.Balloons > b.Balloons
		end
		if a.Player.Name ~= b.Player.Name then
			return a.Player.Name < b.Player.Name
		end
		return a.Player.UserId < b.Player.UserId
	end)

	for i, entry in ranked do
		entry.Rank = i
		entry.Tier = TierTable.GetTier(i, entry.Balloons)

		-- 값이 같으면 Attribute를 다시 쓰지 않아 불필요한 Changed 신호를 막는다.
		if entry.Player:GetAttribute("Rank") ~= entry.Rank then
			entry.Player:SetAttribute("Rank", entry.Rank)
		end
		if entry.Player:GetAttribute("Tier") ~= entry.Tier then
			entry.Player:SetAttribute("Tier", entry.Tier)
		end
	end

	return ranked
end

return RankService
