--!strict
-- src/shared/Config.luau
-- 중앙 설정 모듈. 새 상수/RemoteEvent는 반드시 여기에 먼저 정의한다. (CLAUDE.md 워크플로우 규칙)

local Config = {}

-- ============================================================
-- Workspace Fallback Geometry (5면 풀 LED 방송 스튜디오)
-- CLAUDE.md: "파트가 누락된 경우에만" 서버 시작 시 자동 생성 (idempotent)
--
-- 좌표계: 무대 중앙 = 원점, 관객/카메라 쪽 = +Z, 뒤쪽 LED 벽 = -Z.
--   z -34 ~ 34  : LED 무대 구역 (바닥·좌우 벽·뒤쪽 벽·천장 5면 LED)
--   z  30 ~ 44  : 방송 카메라 존 (카메라 리그, 촬영 PD, 스폰)
--   z  44 ~ 64  : 유리벽 뒤 방송 통제실/사무실 (StudioCrewSetup)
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

-- 스튜디오 방 크기
local ROOM_HALF_WIDTH = 44 -- 좌우 LED 벽 안쪽 면 x = ±44
local ROOM_BACK_Z = -34 -- 뒤쪽 LED 벽 앞면 z
local LED_FRONT_Z = 34 -- 좌우 LED 벽·천장 LED가 끝나는 z (그 앞은 카메라 존)
local ROOM_FRONT_Z = 66 -- 스튜디오 맨 앞 벽(통제실 뒤)
local ROOM_HEIGHT = 36 -- 천장 아랫면 높이
local FLOOR_TOP = 0.05 -- 스튜디오 바닥(FloorLEDStage) 윗면. Baseplate 윗면(0)과 Z-fighting 방지

-- 날개 테이블: 테이블 중심(cx, cz)에서 DanceFloor 쪽을 바라보는 방향(nx, nz)으로 정렬.
-- 파트의 로컬 X축 = 테이블 길이 방향, LookVector = 댄스 플로어 쪽(착석자가 바라보는 방향).
local function wingCFrame(cx: number, cz: number, nx: number, nz: number): CFrame
	local center = Vector3.new(cx, TABLE_Y, cz)
	return CFrame.lookAt(center, center + Vector3.new(nx, 0, nz))
end

-- 벽면 파트: (x, y, z)에서 무대 중앙 쪽을 바라보게 세워 Front면(SurfaceGui)이 안쪽을 향하게 한다.
local function facingCenter(x: number, y: number, z: number): CFrame
	return CFrame.lookAt(Vector3.new(x, y, z), Vector3.new(0, y, 0))
end

Config.StageTop = STAGE_TOP

Config.Parts = {
	-- 스튜디오 전체 바닥: 반사감 있는 어두운 LED 바닥 (네온 격자 라인은 WorldSetup 장식)
	FloorLEDStage = {
		Size = Vector3.new(ROOM_HALF_WIDTH * 2, 1, ROOM_FRONT_Z - ROOM_BACK_Z),
		CFrame = CFrame.new(0, FLOOR_TOP - 0.5, (ROOM_FRONT_Z + ROOM_BACK_Z) / 2),
		Color = Color3.fromRGB(10, 9, 16),
		Material = Enum.Material.SmoothPlastic,
		Reflectance = 0.3,
	},

	-- 무대 단상 (바닥보다 2스터드 높다. 앞쪽 계단은 WorldSetup 장식)
	MainStage = {
		Size = Vector3.new(64, 2, 60),
		CFrame = CFrame.new(0, STAGE_TOP / 2, 0),
		Color = Color3.fromRGB(14, 12, 20),
		Material = Enum.Material.SmoothPlastic,
		Reflectance = 0.2,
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

	-- 양옆으로 V자로 꺾인 날개형 멤버 테이블 (길이 20, 안쪽 끝이 대표석 옆에 붙는다)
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

	-- 뒤쪽 LED 벽 전체 + 그 앞 중앙의 대형 엑셀 순위 전광판
	BackLEDWall = {
		Size = Vector3.new(ROOM_HALF_WIDTH * 2, ROOM_HEIGHT, 1),
		CFrame = CFrame.lookAt(
			Vector3.new(0, ROOM_HEIGHT / 2, ROOM_BACK_Z - 0.5),
			Vector3.new(0, ROOM_HEIGHT / 2, 0)
		),
		Color = Color3.fromRGB(8, 6, 14),
		Material = Enum.Material.SmoothPlastic,
	},
	ExcelBoard = {
		Size = Vector3.new(36, 18, 1),
		CFrame = CFrame.lookAt(Vector3.new(0, 23, ROOM_BACK_Z + 0.6), Vector3.new(0, 23, 0)),
		Color = Color3.fromRGB(20, 20, 20),
		Material = Enum.Material.SmoothPlastic,
	},

	-- 좌우 벽 전체 면적 LED 스크린 (평소: 텐션/다음 시그, 시그 중: 퍼포머 배너·이퀄라이저·리액션)
	LeftLEDWall = {
		Size = Vector3.new(LED_FRONT_Z - ROOM_BACK_Z, ROOM_HEIGHT, 1),
		CFrame = facingCenter(-ROOM_HALF_WIDTH - 0.5, ROOM_HEIGHT / 2, (LED_FRONT_Z + ROOM_BACK_Z) / 2),
		Color = Color3.fromRGB(8, 6, 14),
		Material = Enum.Material.SmoothPlastic,
	},
	RightLEDWall = {
		Size = Vector3.new(LED_FRONT_Z - ROOM_BACK_Z, ROOM_HEIGHT, 1),
		CFrame = facingCenter(ROOM_HALF_WIDTH + 0.5, ROOM_HEIGHT / 2, (LED_FRONT_Z + ROOM_BACK_Z) / 2),
		Color = Color3.fromRGB(8, 6, 14),
		Material = Enum.Material.SmoothPlastic,
	},

	-- 천장 LED 리그 (LED 패널 그리드 + 스포트라이트 빔 배열은 WorldSetup 장식)
	CeilingLEDRig = {
		Size = Vector3.new(ROOM_HALF_WIDTH * 2, 1, LED_FRONT_Z - ROOM_BACK_Z),
		CFrame = CFrame.new(0, ROOM_HEIGHT + 0.5, (LED_FRONT_Z + ROOM_BACK_Z) / 2),
		Color = Color3.fromRGB(8, 8, 12),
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

-- 생성 순서 (바닥 -> 단상 -> 무대 위 오브젝트 -> 벽/천장)
Config.PartOrder = {
	"FloorLEDStage",
	"MainStage",
	"DanceFloor",
	"CenterThrone",
	"LeftWingTable",
	"RightWingTable",
	"BackLEDWall",
	"ExcelBoard",
	"LeftLEDWall",
	"RightLEDWall",
	"CeilingLEDRig",
	"PenaltyZone",
} :: { string }

-- 예전 단계에서 자동 생성하던 파트. 새 레이아웃과 겹치므로 남아 있으면 치운다.
Config.RetiredParts = { "MainBooth", "LeftScreen", "RightScreen" } :: { string }

-- ============================================================
-- 스튜디오 분위기 (조명·LED 장식). WorldSetup이 생성하고, 클라이언트 StudioLEDController가 애니메이션한다.
-- ============================================================

Config.Studio = {
	DecorFolderName = "StudioDecor", -- 장식(LED 라인, 이퀄라이저, 천장 패널, 스포트라이트)을 담는 Workspace 폴더

	Room = {
		HalfWidth = ROOM_HALF_WIDTH,
		BackZ = ROOM_BACK_Z,
		LEDFrontZ = LED_FRONT_Z,
		FrontZ = ROOM_FRONT_Z,
		Height = ROOM_HEIGHT,
		FloorTop = FLOOR_TOP,
	},

	-- 어두운 실내 스튜디오 조명
	Lighting = {
		ClockTime = 0,
		Brightness = 0.4,
		Ambient = Color3.fromRGB(26, 20, 36),
		OutdoorAmbient = Color3.fromRGB(12, 10, 18),
		FogColor = Color3.fromRGB(10, 6, 16),
		FogEnd = 600,
		EnvironmentDiffuseScale = 0.2,
		EnvironmentSpecularScale = 0.6,
	},
	Bloom = { Intensity = 0.7, Size = 30, Threshold = 0.85 },
	ColorCorrection = { Brightness = 0, Contrast = 0.12, Saturation = 0.18, TintColor = Color3.fromRGB(255, 255, 255) },
	BloomName = "StudioBloom",
	ColorCorrectionName = "StudioColorCorrection",

	TableTrimColor = Color3.fromRGB(255, 80, 200), -- 테이블 네온 테두리 기본색 (테마가 덮어씀)
	FloorEdgeColor = Color3.fromRGB(170, 90, 255), -- 댄스 플로어 테두리 네온
	SigMarkColor = Color3.fromRGB(255, 210, 60), -- 시그 턴 위치 표시(플로어 중앙 원)

	FloorGridSpacing = 8, -- 스튜디오 바닥·단상 네온 격자 간격(스터드)
	StageStepXs = { -14, 14 } :: { number }, -- 바닥 -> 단상 앞 계단 위치(x)

	-- 뒤쪽 벽 ExcelBoard 양옆 세로 네온 이퀄라이저
	Equalizer = {
		Columns = 7, -- 한쪽 열 수
		Segments = 10, -- 열 하나의 LED 칸 수
		InnerX = 20, -- ExcelBoard 가장자리에서 첫 열까지 x
		ColumnWidth = 2.4,
		ColumnGap = 0.9,
		SegmentHeight = 2.2,
		SegmentGap = 0.5,
		BaseY = 3,
	},

	-- 천장 LED 패널 그리드
	CeilingPanels = { Cols = 8, Rows = 6, Gap = 1.2 },

	-- 천장 스포트라이트 빔 배열 (조명기 X/Z, 빔은 무대 쪽으로 쏜다)
	RigHeight = 32,
	BeamColors = {
		Color3.fromRGB(170, 70, 255),
		Color3.fromRGB(255, 210, 60),
	} :: { Color3 },
	BeamFixtures = {
		Vector2.new(-30, -12),
		Vector2.new(-18, -20),
		Vector2.new(-6, -24),
		Vector2.new(6, -24),
		Vector2.new(18, -20),
		Vector2.new(30, -12),
		Vector2.new(-26, 18),
		Vector2.new(-9, 24),
		Vector2.new(9, 24),
		Vector2.new(26, 18),
	} :: { Vector2 },
	BeamSweep = 7, -- 빔 끝점이 흔들리는 폭(스터드). 속도는 테마가 정한다.
	SpotBrightness = 6,
	SpotRange = 55,
	SpotAngle = 40,

	-- 스폰 (SpawnLocation이 하나도 없을 때만 카메라 존에 생성. 천장 위로 떨어지는 것 방지)
	SpawnName = "StudioSpawn",
	SpawnCFrame = CFrame.new(-10, FLOOR_TOP + 0.1, 41),

	-- CollectionService 태그: 서버가 붙이고 클라이언트 StudioLEDController가 테마에 맞춰 애니메이션한다.
	-- LED 파트 Attribute: LEDU(0~1 패턴 위상), LEDSlot("Primary" | "Secondary" | "Accent")
	Tags = {
		LED = "StudioLED", -- 네온 라인/패널/테두리
		Equalizer = "StudioEqSegment", -- 이퀄라이저 칸 (Attribute EqU, EqLevel)
		Spot = "StudioSpot", -- SpotLight + Beam 조명기 (Attribute SweepSign)
		Screen = "StudioLEDScreen", -- LED 스크린 배경 Frame (UIGradient 포함)
		ScreenEq = "StudioScreenEq", -- 스크린 속 이퀄라이저 막대 Frame (Attribute EqU)
		Reaction = "StudioReactionLayer", -- 리액션 이모지가 떠오르는 Frame
		RackLED = "StudioRackLED", -- 통제실 서버 랙 LED (무작위 점멸)
	},
}

-- ============================================================
-- 방송 카메라·촬영 크루 & 유리벽 뒤 통제실 (StudioCrewSetup)
-- Studio MCP/Creator Store 에셋이 없어도 코드로 만든다. Workspace에 같은 이름 폴더를 직접 배치하면 생성을 건너뛴다.
-- ============================================================

export type CameraSpec = { Position: Vector3, Target: Vector3 }
export type NpcSpec = { Name: string, Role: string, Position: Vector3, LookAt: Vector3, Shirt: Color3, Pants: Color3 }

Config.Crew = {
	FolderName = "StudioCrew",

	-- 무대 정면 방송 카메라 리그 (Position = 바닥 위 받침대 위치, Target = 렌즈가 겨누는 곳)
	Cameras = {
		{ Position = Vector3.new(0, FLOOR_TOP, 38), Target = Vector3.new(0, 6, -6) },
		{ Position = Vector3.new(-21, FLOOR_TOP, 35), Target = Vector3.new(-4, 5, -2) },
		{ Position = Vector3.new(21, FLOOR_TOP, 35), Target = Vector3.new(4, 5, -2) },
	} :: { CameraSpec },
	TallyColor = Color3.fromRGB(255, 30, 40),

	-- 유리벽 뒤 통제실/사무실
	ControlRoom = {
		MinX = -24,
		MaxX = 24,
		FrontZ = 44, -- 유리벽 위치
		BackZ = 64,
		Height = 12,
		DoorMinX = 17, -- 유리벽 출입구
		DoorMaxX = 22,
		PaneWidth = 6,
		GlassTransparency = 0.6,
		GlassColor = Color3.fromRGB(150, 200, 255),
		FrameColor = Color3.fromRGB(40, 42, 50),
		WallColor = Color3.fromRGB(26, 26, 32),
		DeskXs = { -15, -5, 5 } :: { number }, -- 듀얼 모니터 책상 (유리벽을 바라본다)
		DeskZ = 48.5,
		RackXs = { 10, 14 } :: { number }, -- 서버 랙 (뒤쪽 벽)
		RackZ = 61.5,
	},

	NpcNameDistance = 45,
	-- 크루 NPC (Position은 발이 닿는 바닥 지점). R15 기본 몸에 옷 색만 입힌다. 실패하면 블록 NPC로 대체.
	Npcs = {
		{
			Name = "ShootingPD",
			Role = "촬영 PD",
			Position = Vector3.new(5, FLOOR_TOP, 39),
			LookAt = Vector3.new(0, FLOOR_TOP, 0),
			Shirt = Color3.fromRGB(30, 30, 36),
			Pants = Color3.fromRGB(50, 50, 60),
		},
		{
			Name = "CameraOperatorC",
			Role = "카메라 감독",
			Position = Vector3.new(0, FLOOR_TOP, 41),
			LookAt = Vector3.new(0, FLOOR_TOP, 0),
			Shirt = Color3.fromRGB(20, 20, 20),
			Pants = Color3.fromRGB(40, 40, 45),
		},
		{
			Name = "CameraOperatorL",
			Role = "카메라 감독",
			Position = Vector3.new(-22, FLOOR_TOP, 38),
			LookAt = Vector3.new(-4, FLOOR_TOP, -2),
			Shirt = Color3.fromRGB(20, 20, 20),
			Pants = Color3.fromRGB(40, 40, 45),
		},
		{
			Name = "CameraOperatorR",
			Role = "카메라 감독",
			Position = Vector3.new(22, FLOOR_TOP, 38),
			LookAt = Vector3.new(4, FLOOR_TOP, -2),
			Shirt = Color3.fromRGB(20, 20, 20),
			Pants = Color3.fromRGB(40, 40, 45),
		},
		{
			Name = "FloorDirector",
			Role = "현장 FD",
			Position = Vector3.new(-29, STAGE_TOP, 24),
			LookAt = Vector3.new(0, STAGE_TOP, 6),
			Shirt = Color3.fromRGB(230, 80, 40),
			Pants = Color3.fromRGB(30, 30, 40),
		},
		{
			Name = "StageStaff",
			Role = "무대 스태프",
			Position = Vector3.new(-30, STAGE_TOP, -22),
			LookAt = Vector3.new(0, STAGE_TOP, -6),
			Shirt = Color3.fromRGB(25, 25, 25),
			Pants = Color3.fromRGB(25, 25, 25),
		},
		-- 통제실 직원 (책상 뒤에 서서 유리벽 너머 무대를 본다)
		{
			Name = "OpsManager",
			Role = "운영 매니저",
			Position = Vector3.new(-15, FLOOR_TOP, 51.5),
			LookAt = Vector3.new(-15, FLOOR_TOP, 0),
			Shirt = Color3.fromRGB(240, 240, 245),
			Pants = Color3.fromRGB(30, 35, 60),
		},
		{
			Name = "DonationAnalyst",
			Role = "후원 집계 담당",
			Position = Vector3.new(-5, FLOOR_TOP, 51.5),
			LookAt = Vector3.new(-5, FLOOR_TOP, 0),
			Shirt = Color3.fromRGB(90, 140, 220),
			Pants = Color3.fromRGB(40, 40, 50),
		},
		{
			Name = "BroadcastEngineer",
			Role = "송출 엔지니어",
			Position = Vector3.new(5, FLOOR_TOP, 51.5),
			LookAt = Vector3.new(5, FLOOR_TOP, 0),
			Shirt = Color3.fromRGB(60, 160, 110),
			Pants = Color3.fromRGB(35, 35, 40),
		},
		{
			Name = "ServerAdmin",
			Role = "서버 관리자",
			Position = Vector3.new(12, FLOOR_TOP, 58),
			LookAt = Vector3.new(12, FLOOR_TOP, 64),
			Shirt = Color3.fromRGB(70, 70, 80),
			Pants = Color3.fromRGB(30, 30, 35),
		},
	} :: { NpcSpec },
}

-- ============================================================
-- 1위 닉네임 연동 회사명 브랜딩 (CompanyBrandService)
-- 누적 별풍선 1위(없으면 대표석 주인) 닉네임 + "상사". 아무도 없으면 "OO상사".
-- CompanySign 태그가 붙은 TextLabel의 BrandFormat Attribute에서 {company}를 회사명으로 바꿔 표시한다.
-- ============================================================

Config.Brand = {
	DefaultName = "OO상사",
	Suffix = "상사",
	AttributeName = "CompanyName", -- ReplicatedStorage Attribute (이후 HUD용)
	Tag = "CompanySign",
	FormatAttribute = "BrandFormat",
	Placeholder = "{company}",
	UseThroneOwnerFallback = true, -- 별풍선 1위가 없으면(전원 0개) 대표석 주인 이름 사용

	-- 대표석 상단 네온 간판 (CenterThrone 기준 상대 위치, 앞면이 관객 쪽)
	ThroneSignName = "CompanySign",
	ThroneSignOffset = CFrame.new(0, 10.7, 4.5),
	ThroneSignSize = Vector3.new(16, 2.6, 0.4),
	SignColor = Color3.fromRGB(255, 80, 200),
	SignTextColor = Color3.fromRGB(255, 255, 255),
	BoardTitleFormat = "{company} 직급 현황표",
	ThroneSignFormat = "🏢 {company}",
	OfficeSignFormat = "{company} 방송통제실",
}

-- ============================================================
-- 시그 테마: 시그 등급별 5면 LED 연출 (StageThemeService -> 클라이언트 StudioLEDController)
-- 3단계 가챠가 시그별 고유 팔레트를 넘기면 Grade 기본값 위에 덮어쓴다.
-- ============================================================

export type StageTheme = {
	Banner: string, -- 좌우 스크린 등급 배너 문구
	DefaultSigName: string, -- 시그 이름이 없을 때 표시할 이름
	Primary: Color3,
	Secondary: Color3,
	Accent: Color3,
	Pattern: string, -- "Wave" | "Pulse" | "Chase" | "Strobe" | "Rainbow"
	Speed: number, -- 패턴 반복 속도(사이클/초)
	EqEnergy: number, -- 이퀄라이저 진폭(0~1)
	BeamSweepTime: number, -- 스포트라이트 한 번 흔들리는 시간(초)
	SpotBrightness: number,
	BloomIntensity: number,
	Tint: Color3, -- ColorCorrection 색조
}

Config.StageThemes = {
	DefaultTheme = "Default", -- 시그가 없을 때 기본 스튜디오 네온 루프
	GradeOrder = { "Common", "Rare", "Epic", "Mythic" } :: { string },
	TransitionTime = 0.8, -- 테마 색 전환/복귀 블렌드 시간(초)
	UpdateRate = 30, -- 클라이언트 LED 갱신 횟수(초당)

	-- ReplicatedStorage Attribute (서버가 쓰고 클라이언트가 읽는다. Seq는 항상 마지막에 갱신)
	Attributes = {
		Grade = "StageThemeGrade",
		Performer = "StageThemePerformer",
		SigName = "StageThemeSigName",
		Hype = "StageThemeHype",
		Seq = "StageThemeSeq",
	},

	ReactionEmojis = { "👏", "🔥", "💖", "ㅋㅋㅋ", "⭐", "🎉", "인정", "미쳤다" } :: { string },
	AmbientReactionInterval = 0.7, -- 시그 중 자동으로 떠오르는 리액션 간격(초)

	-- Studio(F5)에서만: 채팅 "!theme Mythic" 으로 테마 미리보기 (본 게임 서버에서는 무시)
	StudioPreviewCommand = "!theme",
	StudioPreviewSeconds = 8,

	Themes = {
		Default = {
			Banner = "ON AIR",
			DefaultSigName = "",
			Primary = Color3.fromRGB(170, 70, 255),
			Secondary = Color3.fromRGB(255, 210, 60),
			Accent = Color3.fromRGB(255, 80, 200),
			Pattern = "Wave",
			Speed = 0.35,
			EqEnergy = 0.35,
			BeamSweepTime = 3.5,
			SpotBrightness = 5,
			BloomIntensity = 0.7,
			Tint = Color3.fromRGB(255, 255, 255),
		},
		Common = {
			Banner = "COMMON SIG",
			DefaultSigName = "기본 시그",
			Primary = Color3.fromRGB(60, 200, 255),
			Secondary = Color3.fromRGB(225, 240, 255),
			Accent = Color3.fromRGB(120, 255, 200),
			Pattern = "Pulse",
			Speed = 1.2,
			EqEnergy = 0.55,
			BeamSweepTime = 2.4,
			SpotBrightness = 6,
			BloomIntensity = 0.8,
			Tint = Color3.fromRGB(235, 248, 255),
		},
		Rare = {
			Banner = "★ RARE SIG ★",
			DefaultSigName = "네온 비트 시그",
			Primary = Color3.fromRGB(40, 90, 255),
			Secondary = Color3.fromRGB(255, 60, 220),
			Accent = Color3.fromRGB(60, 240, 255),
			Pattern = "Chase",
			Speed = 1.8,
			EqEnergy = 0.75,
			BeamSweepTime = 1.6,
			SpotBrightness = 7,
			BloomIntensity = 1,
			Tint = Color3.fromRGB(235, 230, 255),
		},
		Epic = {
			Banner = "★★ EPIC SIG ★★",
			DefaultSigName = "파이어 브레이크 시그",
			Primary = Color3.fromRGB(160, 40, 255),
			Secondary = Color3.fromRGB(255, 120, 30),
			Accent = Color3.fromRGB(255, 40, 90),
			Pattern = "Strobe",
			Speed = 2.6,
			EqEnergy = 0.9,
			BeamSweepTime = 1,
			SpotBrightness = 8,
			BloomIntensity = 1.3,
			Tint = Color3.fromRGB(255, 235, 240),
		},
		Mythic = {
			Banner = "✦✦✦ MYTHIC SIG ✦✦✦",
			DefaultSigName = "무대 장악 시그",
			Primary = Color3.fromRGB(255, 200, 40),
			Secondary = Color3.fromRGB(255, 40, 60),
			Accent = Color3.fromRGB(255, 255, 255),
			Pattern = "Rainbow",
			Speed = 3.4,
			EqEnergy = 1,
			BeamSweepTime = 0.6,
			SpotBrightness = 10,
			BloomIntensity = 1.8,
			Tint = Color3.fromRGB(255, 245, 220),
		},
	} :: { [string]: StageTheme },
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

	-- 최상단 회사명 타이틀 바 (CompanyBrandService가 "{company} 직급 현황표"로 채운다)
	TitleColor = Color3.fromRGB(16, 60, 36),
	TitleTextColor = Color3.fromRGB(255, 230, 120),
	-- 전광판 높이 대비 비율 (행 수가 MaxRows일 때 합이 1을 넘지 않게)
	TitleScale = 0.12,
	HeaderScale = 0.08,
	RowScale = 0.08,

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
-- 시그 등급·가챠 혜택은 3단계, SigQueue/카메라는 4단계에서 이 턴 위에 얹는다. 5면 LED 테마 전환은 지금 연결돼 있다.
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

	-- 시그 테마 등급 (Config.StageThemes). 3단계에서는 장착 시그의 등급이 기본 등급이 된다.
	DefaultGrade = "Common",
	BurstGrade = "Rare", -- 텐션 폭발 턴의 기본 등급
	-- 턴 중 채팅 호응이 쌓이면 무대 테마가 한 단계씩 달아오른다 (연출 전용, 후원 배율과는 무관)
	HypeGradeSteps = {
		{ Grade = "Rare", Hype = 5 },
		{ Grade = "Epic", Hype = 12 },
		{ Grade = "Mythic", Hype = 22 },
	} :: { { Grade: string, Hype: number } },
}

return Config
