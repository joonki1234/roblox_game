--!strict
-- src/shared/Config.luau
-- 중앙 설정 모듈. 새 상수/RemoteEvent는 반드시 여기에 먼저 정의한다. (CLAUDE.md 워크플로우 규칙)

local Config = {}

-- ============================================================
-- Workspace Fallback Geometry
-- CLAUDE.md: "파트가 누락된 경우에만" 서버 시작 시 자동 생성 (idempotent)
-- ============================================================

export type PartSpec = {
	Size: Vector3,
	CFrame: CFrame,
	Color: Color3,
	Material: Enum.Material,
}

Config.Parts = {
	MainStage = {
		Size = Vector3.new(60, 2, 60),
		CFrame = CFrame.new(0, 1, 0),
		Color = Color3.fromRGB(60, 60, 70),
		Material = Enum.Material.Slate,
	},

	MainBooth = {
		Size = Vector3.new(8, 4, 8),
		CFrame = CFrame.new(0, 4, 0),
		Color = Color3.fromRGB(200, 170, 60),
		Material = Enum.Material.Metal,
	},

	ExcelBoard = {
		Size = Vector3.new(28, 14, 1),
		-- 무대(원점) 쪽을 바라보도록 lookAt으로 Front면을 자동 정렬
		CFrame = CFrame.lookAt(Vector3.new(0, 9, -24), Vector3.new(0, 9, 0)),
		Color = Color3.fromRGB(20, 20, 20),
		Material = Enum.Material.SmoothPlastic,
	},

	PenaltyZone = {
		Size = Vector3.new(10, 1, 10),
		-- 윗면(y=2.05)을 MainStage 윗면(y=2)보다 살짝 올려 Z-fighting 방지
		CFrame = CFrame.new(24, 1.55, 24),
		Color = Color3.fromRGB(180, 40, 40),
		Material = Enum.Material.Neon,
	},
} :: { [string]: PartSpec }

-- 생성 순서 (MainBooth는 MainStage 위에 얹히는 배치이므로 스테이지 다음)
Config.PartOrder = { "MainStage", "MainBooth", "ExcelBoard", "PenaltyZone" } :: { string }

-- ============================================================
-- ExcelBoard 실시간 순위표
-- ============================================================

export type ColumnSpec = { Key: string, Header: string, Scale: number }

Config.Leaderboard = {
	-- leaderstats에 노출되는 누적 별풍선 스탯 이름 (Step2 후원 시스템이 이 값을 증가시킨다)
	StatName = "Balloons",
	MaxRows = 10,
	RefreshDebounce = 0.25, -- 연속 스탯 변경을 모아 재정렬하는 디바운스(초)

	HeaderColor = Color3.fromRGB(33, 115, 70), -- 엑셀 초록 헤더 #217346
	HeaderTextColor = Color3.fromRGB(255, 255, 255),
	RowColorA = Color3.fromRGB(245, 245, 245),
	RowColorB = Color3.fromRGB(225, 232, 225),
	GridLineColor = Color3.fromRGB(180, 180, 180),

	-- 직급/상태는 Step3~5(가챠/부스/라운드) 시스템이 채워 넣는다.
	-- 지금은 기본값만 표시하되, 서버 쪽에서 SetPlayerTier/SetPlayerStatus로 덮어쓸 수 있게 열어둔다.
	DefaultTier = "-",
	DefaultStatus = "대기",

	Columns = {
		{ Key = "Rank", Header = "순위", Scale = 0.12 },
		{ Key = "Tier", Header = "직급", Scale = 0.16 },
		{ Key = "Name", Header = "플레이어", Scale = 0.36 },
		{ Key = "Balloons", Header = "별풍선", Scale = 0.20 },
		{ Key = "Status", Header = "상태", Scale = 0.16 },
	} :: { ColumnSpec },
}

return Config
