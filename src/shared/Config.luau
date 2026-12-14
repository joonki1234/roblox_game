--!strict
-- src/shared/Config.luau
-- 중앙 설정 모듈. 새 상수/RemoteEvent는 반드시 여기에 먼저 정의한다. (CLAUDE.md 워크플로우 규칙)

local Config = {}

-- ============================================================
-- Workspace Fallback Geometry (어두운 방송 스튜디오)
-- CLAUDE.md: "파트가 누락된 경우에만" 서버 시작 시 자동 생성 (idempotent)
--
-- 좌표계: 무대 중앙 = 원점, 관객/카메라 쪽 = +Z, 뒤편 스크린 벽 = -Z.
--   뒤편 3면 스크린(LeftScreen / ExcelBoard / RightScreen)
--   그 앞에 CenterThrone(대표석) + 앞으로 꺾여 나오는 LeftWingTable / RightWingTable
--   가장 앞쪽 가운데에 반사감 있는 DanceFloor(시그 무대)
-- ============================================================

export type PartSpec = {
	Size: Vector3,
	CFrame: CFrame,
	Color: Color3,
	Material: Enum.Material,
	Reflectance: number?,
	Shape: Enum.PartType?,
}

local STAGE_TOP = 2 -- MainStage 윗면 높이(y)
local TABLE_HEIGHT = 2.6
local TABLE_Y = STAGE_TOP + TABLE_HEIGHT / 2

-- 날개 테이블: 테이블 중심(cx, cz)에서 DanceFloor 쪽을 바라보는 방향(nx, nz)으로 정렬.
-- 파트의 로컬 X축 = 테이블 길이 방향, LookVector = 댄스 플로어 쪽(착석자가 바라보는 방향).
local function wingCFrame(cx: number, cz: number, nx: number, nz: number): CFrame
	local center = Vector3.new(cx, TABLE_Y, cz)
	return CFrame.lookAt(center, center + Vector3.new(nx, 0, nz))
end

-- 뒤편 스크린: 무대 중앙(0, y, 0)을 바라보게 정렬해 SurfaceGui Front면이 관객 쪽을 향하게 한다.
local function screenCFrame(x: number, y: number, z: number): CFrame
	return CFrame.lookAt(Vector3.new(x, y, z), Vector3.new(0, y, 2))
end

Config.StageTop = STAGE_TOP

Config.Parts = {
	MainStage = {
		Size = Vector3.new(64, 2, 60),
		CFrame = CFrame.new(0, STAGE_TOP / 2, 0),
		Color = Color3.fromRGB(18, 16, 24),
		Material = Enum.Material.SmoothPlastic,
		Reflectance = 0.08,
	},

	-- 반사감 있는 중앙 댄스 플로어. 아랫면(y=2.05)을 스테이지 윗면보다 살짝 띄워 Z-fighting 방지
	DanceFloor = {
		Size = Vector3.new(26, 0.4, 18),
		CFrame = CFrame.new(0, STAGE_TOP + 0.25, 9),
		Color = Color3.fromRGB(70, 22, 60),
		Material = Enum.Material.Glass,
		Reflectance = 0.45,
	},

	-- 중앙 대표석 책상 (좌석은 SeatService가 책상 뒤편에 자동 생성)
	CenterThrone = {
		Size = Vector3.new(9, TABLE_HEIGHT, 3.5),
		CFrame = CFrame.lookAt(Vector3.new(0, TABLE_Y, -10), Vector3.new(0, TABLE_Y, 0)),
		Color = Color3.fromRGB(28, 24, 30),
		Material = Enum.Material.SmoothPlastic,
		Reflectance = 0.15,
	},

	-- 양옆으로 꺾인 날개형 멤버 테이블 (길이 20, 안쪽 끝이 대표석 옆에 붙는다)
	LeftWingTable = {
		Size = Vector3.new(20, TABLE_HEIGHT, 3.5),
		CFrame = wingCFrame(-14, -3, 0.6, 0.8),
		Color = Color3.fromRGB(28, 24, 30),
		Material = Enum.Material.SmoothPlastic,
		Reflectance = 0.15,
	},
	RightWingTable = {
		Size = Vector3.new(20, TABLE_HEIGHT, 3.5),
		CFrame = wingCFrame(14, -3, -0.6, 0.8),
		Color = Color3.fromRGB(28, 24, 30),
		Material = Enum.Material.SmoothPlastic,
		Reflectance = 0.15,
	},

	-- 뒤편 3면 대형 스크린
	ExcelBoard = {
		Size = Vector3.new(30, 16, 1),
		CFrame = CFrame.lookAt(Vector3.new(0, 12, -26), Vector3.new(0, 12, 0)),
		Color = Color3.fromRGB(20, 20, 20),
		Material = Enum.Material.SmoothPlastic,
	},
	LeftScreen = {
		Size = Vector3.new(18, 14, 1),
		CFrame = screenCFrame(-25, 11, -19),
		Color = Color3.fromRGB(20, 12, 30),
		Material = Enum.Material.SmoothPlastic,
	},
	RightScreen = {
		Size = Vector3.new(18, 14, 1),
		CFrame = screenCFrame(25, 11, -19),
		Color = Color3.fromRGB(20, 12, 30),
		Material = Enum.Material.SmoothPlastic,
	},

	PenaltyZone = {
		Size = Vector3.new(10, 1, 10),
		-- 윗면(y=2.05)을 MainStage 윗면(y=2)보다 살짝 올려 Z-fighting 방지
		CFrame = CFrame.new(24, 1.55, 21),
		Color = Color3.fromRGB(180, 40, 40),
		Material = Enum.Material.Neon,
	},
} :: { [string]: PartSpec }

-- 생성 순서 (테이블·플로어는 MainStage 위에 얹히므로 스테이지 다음)
Config.PartOrder = {
	"MainStage",
	"DanceFloor",
	"CenterThrone",
	"LeftWingTable",
	"RightWingTable",
	"ExcelBoard",
	"LeftScreen",
	"RightScreen",
	"PenaltyZone",
} :: { string }

-- ============================================================
-- 스튜디오 분위기 (조명·장식). WorldSetup이 적용/생성한다.
-- ============================================================

Config.Studio = {
	DecorFolderName = "StudioDecor", -- 장식(트러스, 조명 빔, 네온 트림)을 담는 Workspace 폴더

	-- 어두운 실내 스튜디오 조명
	Lighting = {
		ClockTime = 0,
		Brightness = 0.6,
		Ambient = Color3.fromRGB(28, 22, 38),
		OutdoorAmbient = Color3.fromRGB(20, 16, 30),
		FogColor = Color3.fromRGB(10, 6, 16),
		FogEnd = 400,
	},

	TableTrimColor = Color3.fromRGB(255, 80, 200), -- 테이블 앞 모서리 핑크 네온
	FloorEdgeColor = Color3.fromRGB(170, 90, 255), -- 댄스 플로어 테두리 네온
	SigMarkColor = Color3.fromRGB(255, 210, 60), -- 시그 턴 위치 표시(플로어 중앙 원)

	-- 천장 스포트라이트 빔 (보라/노랑 교차)
	RigHeight = 30,
	BeamColors = {
		Color3.fromRGB(170, 70, 255),
		Color3.fromRGB(255, 210, 60),
	} :: { Color3 },
	-- 천장 조명기 X/Z 위치 (빔은 DanceFloor 쪽으로 쏜다)
	BeamFixtures = {
		Vector2.new(-24, -6),
		Vector2.new(-12, -14),
		Vector2.new(0, -18),
		Vector2.new(12, -14),
		Vector2.new(24, -6),
		Vector2.new(-18, 24),
		Vector2.new(18, 24),
	} :: { Vector2 },
	BeamSweep = 7, -- 빔 끝점이 좌우로 흔들리는 폭(스터드)
	BeamSweepTime = 3.5, -- 한 번 흔들리는 시간(초)
	SpotBrightness = 6,
	SpotRange = 45,
	SpotAngle = 40,
}

-- ============================================================
-- ExcelBoard 실시간 순위표
-- ============================================================

export type ColumnSpec = { Key: string, Header: string, Scale: number }

Config.Leaderboard = {
	-- leaderstats에 노출되는 누적 별풍선 스탯 이름 (DonationService가 이 값을 증가시킨다)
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
-- 좌석: CenterThrone 1석 + 날개 테이블 (SeatService)
-- ============================================================

Config.Seats = {
	WingSeatCount = 4, -- 날개 테이블 1개당 좌석 수 (좌우 합계 8석)
	SeatBackOffset = 3, -- 테이블 중심에서 뒤편(착석 위치)까지 거리(스터드)
	SeatSpacingMargin = 2.5, -- 테이블 양 끝에서 첫 좌석까지 여유(스터드)
	PromptDistance = 10, -- 좌석 ProximityPrompt 활성 거리
	SitTimeout = 2, -- Seat:Sit 이후 실제 착석 확인까지 기다리는 시간(초)

	-- 대표석 도전(스틸): 2단계 메인 부스 스틸 규칙을 대표석 전용으로 유지
	ThroneProtectSeconds = 15, -- 착석 직후 도전이 막히는 보호 시간(초)
	ThroneChallengeCooldown = 8, -- 같은 도전자의 연속 도전 간격(초). 밀려난 직전 주인에게도 적용
	ThroneStealCoinCost = 100,
	FreeStealOnBalloonLead = true, -- 도전자 누적 별풍선이 더 많으면 무료

	ThroneStatus = "대표석",
	WingStatus = "멤버석",
	AwayStatus = "시그 중",
	ThroneEmptyName = "빈 대표석",
	ThroneEmptyHint = "E: 대표석 착석",

	BillboardOffset = Vector3.new(0, 7, 0),
	BillboardSize = Vector2.new(10, 3.6), -- 스터드 단위
	BillboardColor = Color3.fromRGB(33, 115, 70),
	BillboardTextColor = Color3.fromRGB(255, 255, 255),
	ThroneColor = Color3.fromRGB(230, 185, 60),
	WingSeatColor = Color3.fromRGB(45, 40, 55),
}

-- ============================================================
-- 코인 경제 (대표석 도전 비용, 이후 가챠 재원)
-- ============================================================

Config.Economy = {
	CoinStatName = "Coins",
	StartingCoins = 300,
	IncomeInterval = 5, -- 전원 기본 코인 지급 주기(초)
	IncomePerTick = 10,
}

-- ============================================================
-- 채팅 참여도 & 스튜디오 텐션 (ChatHypeService)
-- ============================================================

Config.Hype = {
	MinChatInterval = 1.5, -- 같은 플레이어의 채팅이 참여도로 인정되는 최소 간격(초, 도배 방지)
	RepeatWindow = 10, -- 같은 문구를 이 시간 안에 반복하면 참여도 인정 안 함(초)
	ChatPointsPerMessage = 1,
	MaxStoredPoints = 20, -- 아직 지급되지 않은 개인 참여도 상한

	TensionMax = 100,
	TensionPerChat = 4, -- 인정된 채팅 1개당 스튜디오 텐션 상승
	TensionDecayPerSecond = 0.6,
	TensionAttributeName = "StudioTension", -- ReplicatedStorage Attribute (이후 HUD용)
}

-- ============================================================
-- 시청자 AI 자동 후원 (DonationService)
-- 유저 간 직접 후원(F키·코인)은 없다. 모든 별풍선은 시스템(시청자)이 참여도에 따라 지급한다.
-- ============================================================

Config.Donation = {
	ViewerTick = 3, -- 시청자 후원 지급 주기(초)
	PayoutsPerTick = 2, -- 한 주기에 후원받는 플레이어 수 (참여도 높은 순으로 순차 지급)
	PointsPerPayout = 3, -- 한 번에 소모하는 참여도 포인트 상한
	BalloonsPerPoint = 2,

	-- 좌석별 배율: 무대에 앉아야 시청자 후원이 잘 붙는다
	ThroneMultiplier = 1.5,
	WingMultiplier = 1.0,
	StandingMultiplier = 0.5,

	ViewerNamePrefix = "시청자", -- 알림에 쓰는 가상 시청자 닉네임 접두어
}

-- ============================================================
-- 시그 턴 (SigTurnService): 착석자가 순서대로 DanceFloor에서 시그를 춘다
-- 시그 등급·가챠 혜택은 3단계, 연출/카메라는 4단계에서 이 턴 위에 얹는다.
-- ============================================================

Config.SigTurn = {
	TurnInterval = 30, -- 텐션이 안 차도 이 간격마다 다음 착석자에게 턴(초)
	TurnDuration = 12, -- 한 턴 길이(초)
	IntroDelay = 2, -- 턴 안내 후 실제 카운트 시작까지(초)
	ChatHypePerMessage = 1, -- 턴 중 다른 플레이어의 인정된 채팅 1개당 호응 점수

	BaseBalloons = 20, -- 시그 턴 기본 시청자 후원
	BalloonsPerHype = 8, -- 호응 점수 1당 추가 후원
	MaxHype = 40,
	TensionBurstMultiplier = 2, -- 텐션 100%로 시작된 턴은 후원 2배
	TensionSpendOnBurst = 100, -- 텐션 폭발 턴 시작 시 소모하는 텐션

	FloorMarkHeight = 3, -- 플로어 윗면에서 캐릭터 루트까지 높이
}

return Config
