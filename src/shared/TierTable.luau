--!strict
-- src/shared/TierTable.luau
-- 직급 테이블. 서버(RankService)가 순위를 산정한 뒤 이 표로 직급을 붙인다.
-- 클라이언트 HUD도 같은 표를 참조할 수 있도록 shared에 둔다.

local TierTable = {}

-- 순위(1위부터) -> 직급. 표 길이를 넘는 순위는 DefaultTier.
-- "대표"는 순위 직급이 아니라 대표석 주인의 호칭이다(명패·마이크 권한). 개인 순위 직급은 부대표부터 시작한다.
-- 방송 HUD 개인 순위표: 부대표 > 이사 > 실장 > 부장 > 차장 > 과장 > 대리 > 주임 > 사원 > 인턴
TierTable.ByRank = {
	"부대표",
	"이사",
	"실장",
	"부장",
	"차장",
	"과장",
	"대리",
	"주임",
	"사원",
} :: { string }

-- 순위표 아이콘 (HUD 전용)
TierTable.Icons = {
	["대표"] = "👑",
	["부대표"] = "👑",
	["이사"] = "💎",
	["실장"] = "🏅",
	["부장"] = "⭐",
	["차장"] = "🔥",
	["과장"] = "🎖",
	["대리"] = "📈",
	["주임"] = "📎",
	["사원"] = "🧾",
	["인턴"] = "🌱",
} :: { [string]: string }

TierTable.DefaultTier = "인턴" -- 표 밖 순위
TierTable.ZeroTier = "인턴" -- 누적 별풍선 0개(아직 후원을 못 받은 플레이어)

function TierTable.GetTier(rank: number, balloons: number): string
	if balloons <= 0 then
		return TierTable.ZeroTier
	end
	return TierTable.ByRank[rank] or TierTable.DefaultTier
end

return TierTable
