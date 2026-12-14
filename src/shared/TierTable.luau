--!strict
-- src/shared/TierTable.luau
-- 직급 테이블. 서버(RankService)가 순위를 산정한 뒤 이 표로 직급을 붙인다.
-- 클라이언트 HUD도 같은 표를 참조할 수 있도록 shared에 둔다.

local TierTable = {}

-- 순위(1위부터) -> 직급. 표 길이를 넘는 순위는 DefaultTier.
TierTable.ByRank = {
	"대표", -- 1위 = 대표 (회사명 "{1위}상사"의 대표)
	"부사장",
	"전무",
	"상무",
	"이사",
	"부장",
	"차장",
	"과장",
	"대리",
	"주임",
} :: { string }

TierTable.DefaultTier = "사원" -- 표 밖 순위
TierTable.ZeroTier = "인턴" -- 누적 별풍선 0개(아직 후원을 못 받은 플레이어)

function TierTable.GetTier(rank: number, balloons: number): string
	if balloons <= 0 then
		return TierTable.ZeroTier
	end
	return TierTable.ByRank[rank] or TierTable.DefaultTier
end

return TierTable
