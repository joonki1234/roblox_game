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

	-- 직급은 RankService가 TierTable로 산정한다. 상태 칸은 각 시스템이 SetPlayerStatus로 덮어쓴다.
	DefaultStatus = "대기",

	Columns = {
		{ Key = "Rank", Header = "순위", Scale = 0.12 },
		{ Key = "Tier", Header = "직급", Scale = 0.16 },
		{ Key = "Name", Header = "플레이어", Scale = 0.36 },
		{ Key = "Balloons", Header = "별풍선", Scale = 0.20 },
		{ Key = "Status", Header = "상태", Scale = 0.16 },
	} :: { ColumnSpec },
}

-- ============================================================
-- MainBooth 점유/스틸 (Step2)
-- ============================================================

Config.Booth = {
	PromptDistance = 14, -- ProximityPrompt 활성 거리(스터드)
	ProtectSeconds = 15, -- 착석 직후 스틸이 막히는 보호 시간(초)
	ChallengeCooldown = 8, -- 같은 도전자의 연속 스틸 시도 간격(초). 스틸당한 직전 주인에게도 적용
	StealCoinCost = 100, -- 스틸 시 소모 코인
	-- 도전자의 누적 별풍선이 현재 주인보다 많으면(후원 격차 조건) 코인 없이 스틸 가능
	FreeStealOnBalloonLead = true,
	SitTimeout = 2, -- Seat:Sit 이후 실제 착석 확인까지 기다리는 시간(초)

	OwnerStatus = "메인 착석", -- ExcelBoard 상태 칸 표기
	EmptyName = "빈 부스",
	EmptyHint = "E: 착석해서 메인 스트리머 되기",

	BillboardOffset = Vector3.new(0, 8, 0),
	BillboardSize = Vector2.new(10, 3.6), -- 스터드 단위
	BillboardColor = Color3.fromRGB(33, 115, 70),
	BillboardTextColor = Color3.fromRGB(255, 255, 255),
}

-- ============================================================
-- 코인 경제 (Step2: 후원·스틸 비용 지불용. 가챠 소모는 이후 단계)
-- ============================================================

Config.Economy = {
	CoinStatName = "Coins",
	StartingCoins = 300,
	IncomeInterval = 5, -- 전원 기본 코인 지급 주기(초)
	IncomePerTick = 10,
}

-- ============================================================
-- 별풍선 후원 (Step2)
-- ============================================================

Config.Donation = {
	CoinPerBalloon = 1, -- 별풍선 1개당 소모 코인
	AllowedAmounts = { 10, 50, 100 } :: { number }, -- RequestDonate로 허용되는 수량
	PromptAmount = 10, -- 부스 ProximityPrompt(F)로 쏘는 기본 수량
	MinInterval = 0.5, -- 후원자별 최소 후원 간격(초, 스팸 방지)

	-- 5.1-1 시청자 자동 후원: 메인 부스 착석 중 주기적으로 별풍선 유입
	ViewerInterval = 5,
	ViewerBalloons = 2,
}

return Config
