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

	-- 어두운 실내 스튜디오 조명 (배경은 더 어둡게 눌러 네온·스크린과의 대비를 또렷하게)
	-- (2026-12-17) 게시 후 플레이에서 아바타가 실루엣처럼 시커멓게 보였다: 실내 기본광(Ambient)을 올리고 캐릭터 보조광을 단다
	Lighting = {
		ClockTime = 0,
		Brightness = 1,
		Ambient = Color3.fromRGB(110, 100, 125),
		OutdoorAmbient = Color3.fromRGB(95, 85, 110),
		FogColor = Color3.fromRGB(10, 6, 16),
		FogEnd = 600,
		EnvironmentDiffuseScale = 0.6,
		EnvironmentSpecularScale = 0.6,
		ExposureCompensation = 0.25,
	},
	-- 캐릭터마다 몸 앞에 다는 은은한 보조광 (그림자 없음). 어두운 무대에서도 얼굴·옷이 보이게 한다
	CharacterFillLight = { Brightness = 1.4, Range = 9, Color = Color3.fromRGB(255, 240, 230), Name = "StudioFillLight" },
	-- 템플릿 Baseplate의 격자 Texture가 스튜디오 바닥(윗면 0.05) 위로 비쳐 보였다: 텍스처를 떼고 어두운 무광으로 칠한다
	Baseplate = { Name = "Baseplate", Color = Color3.fromRGB(10, 9, 16), Material = Enum.Material.SmoothPlastic },
	-- 줌아웃하면 카메라가 천장 조명 빔 사이로 빠져 화면이 하얗게 덮였다: 최대 줌 거리를 스튜디오 안으로 묶는다
	CameraMaxZoom = 22,
	-- (2026-12-17) 앉았다 점프·줌아웃하면 카메라가 천장 LED 패널 위로 올라가 패널이 인물을 덮는 "층"처럼 보였고,
	-- 시청자 화면도 위쪽이 어두운 천장에 막혔다: 천장(LED 패널·천장판·외벽 천장)을 보이지 않게 열고,
	-- 카메라 높이를 조명 트러스(y 32~33) 아래로 묶는다 (CameraDirector)
	HideCeiling = true,
	CameraMaxY = 29,
	-- 눈부심 완화: Bloom 세기·번짐 크기를 낮추고 Threshold를 올려 정말 밝은 부분만 은은하게 번지게 한다.
	Bloom = { Intensity = 0.4, Size = 18, Threshold = 0.95 },
	ColorCorrection = { Brightness = -0.03, Contrast = 0.2, Saturation = 0.1, TintColor = Color3.fromRGB(255, 255, 255) },

	-- 눈부심 완화(Eye Comfort) 공통 값. 전체 톤을 더 낮추거나 올리고 싶으면 여기만 바꾸면 된다.
	Comfort = {
		LEDPeak = 0.7, -- 네온 LED 파트 최대 휘도 비율 (1 = 원색 그대로, 클라이언트 StudioLEDController)
		LEDFloor = 0.08, -- 패턴이 꺼진 순간의 최소 밝기 (0~1)
		ScreenGuiBrightness = 1.1, -- 좌우 LED 벽·통제실 모니터 SurfaceGui 밝기 (이전 1.6~1.8)
		SignGuiBrightness = 1.3, -- 회사 간판·좌석 명패 SurfaceGui 밝기 (이전 2)
		BeamTransparency = { 0.8, 0.97 } :: { number }, -- 스포트라이트 빔 시작/끝 투명도 (2026-12-17 화면을 하얗게 덮어 더 낮춤, 이전 0.55/0.92)
		BeamWidth = 3.5, -- 빔 바닥 쪽 폭 (이전 7)
		CeilingPanelTransparency = 0.35, -- 천장 LED 패널 투명도 (이전 0.15)
		StrobeOffRatio = 0.25, -- Strobe 패턴 꺼짐 순간 스포트라이트 밝기 비율
	},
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
	SpotBrightness = 3.5, -- 눈부심 완화 (이전 6)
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
	-- (2026-12-17) 관객 카메라에서 가운데 벽 별풍선 후원 순위판 앞을 가려서 세우지 않는다 (회사명은 순위판 타이틀에 그대로 나온다)
	ShowThroneSign = false,
	ThroneSignName = "CompanySign",
	ThroneSignOffset = CFrame.new(0, 10.7, 4.5),
	ThroneSignSize = Vector3.new(16, 2.6, 0.4),
	SignColor = Color3.fromRGB(255, 80, 200),
	SignTextColor = Color3.fromRGB(255, 255, 255),
	BoardTitleFormat = "{company} 별풍선 후원 순위",
	ThroneSignFormat = "{company}",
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
		-- 장착 시그 등급 혜택: 테마 화려함 배율(Config.SigPerks[grade].ThemeBoost). 1 = 기본
		Boost = "StageThemeBoost",
		-- 시그 전용 테마 (SigCatalog ThemeColor/ThemeColor2/LedPattern). 비어 있으면 등급 테마 색 그대로
		SigPrimary = "StageThemeSigPrimary",
		SigSecondary = "StageThemeSigSecondary",
		SigPattern = "StageThemeSigPattern",
	},

	ReactionEmojis = { "대박", "최고", "와우", "ㅋㅋㅋ", "짱", "레전드", "인정", "미쳤다" } :: { string },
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
			SpotBrightness = 3,
			BloomIntensity = 0.4,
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
			SpotBrightness = 3.5,
			BloomIntensity = 0.45,
			Tint = Color3.fromRGB(235, 248, 255),
		},
		Rare = {
			Banner = "RARE SIG ",
			DefaultSigName = "네온 비트 시그",
			Primary = Color3.fromRGB(40, 90, 255),
			Secondary = Color3.fromRGB(255, 60, 220),
			Accent = Color3.fromRGB(60, 240, 255),
			Pattern = "Chase",
			Speed = 1.8,
			EqEnergy = 0.75,
			BeamSweepTime = 1.6,
			SpotBrightness = 4,
			BloomIntensity = 0.55,
			Tint = Color3.fromRGB(235, 230, 255),
		},
		Epic = {
			Banner = "EPIC SIG ",
			DefaultSigName = "파이어 브레이크 시그",
			Primary = Color3.fromRGB(160, 40, 255),
			Secondary = Color3.fromRGB(255, 120, 30),
			Accent = Color3.fromRGB(255, 40, 90),
			Pattern = "Strobe",
			Speed = 2.6,
			EqEnergy = 0.9,
			BeamSweepTime = 1,
			SpotBrightness = 4.5,
			BloomIntensity = 0.7,
			Tint = Color3.fromRGB(255, 235, 240),
		},
		Mythic = {
			Banner = "MYTHIC SIG ",
			DefaultSigName = "무대 장악 시그",
			Primary = Color3.fromRGB(255, 200, 40),
			Secondary = Color3.fromRGB(255, 40, 60),
			Accent = Color3.fromRGB(255, 255, 255),
			Pattern = "Rainbow",
			Speed = 3.4,
			EqEnergy = 1,
			BeamSweepTime = 0.6,
			SpotBrightness = 5.5,
			BloomIntensity = 0.95,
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
	WingSeatCount = 5, -- 날개 테이블 1개당 좌석 수 (좌우 합계 10석: 왼쪽 01~05, 오른쪽 06~10). 팀 없음, 100% 개인전
	SeatBackOffset = 3, -- 테이블 중심에서 뒤편(착석 위치)까지 거리(스터드)
	SeatSpacingMargin = 2.5, -- 테이블 양 끝에서 첫 좌석까지 여유(스터드)
	PromptDistance = 10, -- 좌석 ProximityPrompt 활성 거리
	SitTimeout = 2, -- Seat:Sit 이후 실제 착석 확인까지 기다리는 시간(초)

	-- 대표석 도전(스틸): 2단계 메인 부스 스틸 규칙을 대표석 전용으로 유지
	ThroneProtectSeconds = 15, -- 착석 직후 도전이 막히는 보호 시간(초)
	ThroneChallengeCooldown = 8, -- 같은 도전자의 연속 도전 간격(초). 밀려난 직전 주인에게도 적용
	ThroneStealCoinCost = 300,
	FreeStealOnBalloonLead = true, -- 도전자 누적 별풍선이 더 많으면 무료

	ThroneStatus = "대표석",
	WingStatus = "멤버석",
	AwayStatus = "시그 중",
	ThroneEmptyName = "빈 대표석",
	ThroneEmptyHint = "E: 대표석 착석",

	-- 좌석 번호 (역할 변경 좌석 배치도 UI와 같은 번호). 대표석 = 0번. 팀 구분 없음(개인 직급전)
	-- 왼쪽 날개: 바깥쪽부터 01~05(05가 대표석 옆), 오른쪽 날개: 대표석 옆부터 06~10(10이 바깥쪽)
	Wings = {
		Left = { Label = "왼쪽 날개석", Range = "01 ~ 05", Color = Color3.fromRGB(200, 170, 255) },
		Right = { Label = "오른쪽 날개석", Range = "06 ~ 10", Color = Color3.fromRGB(200, 170, 255) },
	},
	WingSeatPurple = Color3.fromRGB(88, 52, 140), -- 날개석 의자 색 (퍼플, 좌우 동일)
	-- ReplicatedStorage 폴더: 좌석별 ObjectValue("00"~"10", Value = 착석자) + Attribute(Team = "Throne"|"Left"|"Right", Away, Kind)
	BoardFolderName = "SeatBoard",
	-- 빈 좌석이 생겼을 때 참가 대기 1순위에게 자리를 잡아 두는 시간(초)
	ReserveSeconds = 12,

	-- 좌석 배치도·순위 슬롯에 고정으로 박히는 자리 직급 (표시용. 실제 개인 직급은 RankService가 순위로 산정)
	-- 대표석 옆(05·06)이 가장 높고 바깥쪽으로 갈수록 내려간다.
	-- 서열 좌석(9차): 별풍선 순위가 바뀌면 착석 BJ를 순위대로 SeatPriority 순서의 좌석에 즉시 다시 앉힌다.
	SeatPriority = { 0, 5, 6, 4, 7, 3, 8, 2, 9, 1, 10 },
	RankArrangeDebounce = 0.4, -- 후원이 몰릴 때 재배치를 묶는 시간(초)
	SlotTitles = {
		[0] = "대표",
		[5] = "부대표",
		[6] = "이사",
		[4] = "실장",
		[7] = "부장",
		[3] = "차장",
		[8] = "과장",
		[2] = "대리",
		[9] = "주임",
		[1] = "사원",
		[10] = "인턴",
	} :: { [number]: string },

	ShowThroneBillboard = false, -- 대표석 위 이름/직급 빌보드 (간판 아래 빈 네모로 보여 꺼 둠)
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

-- 밸런스(4차): 코인은 천천히 모이고(분당 약 30코인 = 시간당 1,800), 쓸 곳은 많다.
-- 피지컬 라인 하나 만렙 약 13만 코인, 신화 확정 뽑기 3만 코인 → 며칠에 걸쳐 키우는 구조. 로벅스 상품은 별도.
-- ============================================================
-- 화폐는 딱 2종 (2026-12-16)
--  1. 코인 (Coin): 상점 아이템·치장·뽑기 구매
--  2. 별풍선 (❤): 시청자 후원 · 시그 발동 (시그 가격 = 별풍선 개수)
-- 예전 "시그 뽑기권"은 없앴다: 출석 보상의 뽑기권은 코인으로 바꿔 주고(1장 = Config.Gacha.SingleCost 코인),
-- 코인 -> 뽑기권 교환 메뉴도 뺐다. 가챠는 코인으로 바로 뽑는다.
-- 표기: 시그는 "링링 - ❤ x 100개", 별풍선 금액은 "❤ x 1,234개", 코인은 "1,234 코인".
-- ============================================================

local function commaNumber(n: number): string
	local s = tostring(math.floor(n))
	local sign, digits = string.match(s, "^(%-?)(%d+)$")
	if not digits then
		return s
	end
	local out = string.reverse((string.gsub(string.reverse(digits), "(%d%d%d)", "%1,")))
	if string.sub(out, 1, 1) == "," then
		out = string.sub(out, 2)
	end
	return (sign or "") .. out
end

Config.Currency = {
	CoinName = "코인",
	BalloonName = "별풍선",
	BalloonSymbol = "❤",
	-- "❤ x 1,234개"
	Balloons = function(n: number): string
		return ("❤ x %s개"):format(commaNumber(n))
	end,
	-- "링링 - ❤ x 100개"
	SigPrice = function(name: string, n: number): string
		return ("%s - ❤ x %s개"):format(name, commaNumber(n))
	end,
	-- "1,234 코인"
	Coins = function(n: number): string
		return ("%s 코인"):format(commaNumber(n))
	end,
}

Config.Economy = {
	CoinStatName = "Coins",
	StartingCoins = 150,
	IncomeInterval = 10, -- 전원 기본 코인 지급 주기(초)
	IncomePerTick = 5,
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
	BalloonsPerPoint = 25, -- 엑셀 방송 단위(수백~수천 개)에 맞춘 배율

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

-- ============================================================
-- 시그 오디오 (최종 확정 11종, 2026-12-15) — 서버 SigAudioService
--  - AssetIds: 검증을 통과한 오디오 11개. 순서는 섞여 있어도 된다. 서버 시작 시 MarketplaceService:GetProductInfo(id)를
--    pcall로 조회해 반환 Name이 SigCatalog의 AudioName과 같은 시그에 rbxassetid://id를 자동으로 붙인다.
--  - 재생 시간 = math.min(Sound.TimeLength, MaxDuration). 20초 미만 곡은 끝까지, 20초 이상은 정확히 20초에서 끝난다.
--    상단 시그 게이지, 무대 ㄷ자 3면 스크린, 시청자 3분할 카메라, 시그 곡이 모두 이 길이로 시작하고 끝난다.
--  - 곡이 뚝 끊기지 않게 끝나기 FadeOutSeconds초 전부터 볼륨을 0까지 줄인다(클라이언트 StudioSoundController).
--  - 오디오를 못 찾거나 못 불러온 시그는 Config.Audio.SigMusic 등급별 곡 + FallbackDuration으로 재생한다.
-- ============================================================

Config.SigAudio = {
	MaxDuration = 20, -- MAX_SIG_DURATION
	FadeOutSeconds = 1,
	FallbackDuration = 15,
	Volume = 0.7,
	LoadTimeout = 10, -- 서버가 곡 길이를 재려고 기다리는 최대 시간(초)
	AssetIds = {
		85411668587005,
		130775168157099,
		75049586546035,
		124427229428718,
		112889612326777,
		103063917736093,
		81647333373437,
		96140379553077,
		101776546688715,
		92545787202337,
		124892087048719,
	} :: { number },
}

-- ============================================================
-- 시그 선물 (2026-12-16): [선물하기] -> 시그니처 탭에서 BJ(최대 3명) + 시그 카드 하나를 고르고,
-- 그 시그 가격(SigCatalog Balloons: 100 ~ 5,000개)만큼 내 별풍선을 지불하면 고른 BJ마다 그 시그가 터진다.
--  - 서버 ItemService("SigGift")가 잔액 확인·차감 -> 받는 BJ에게 별풍선 적립(DonationService.GrantGiftSig)
--    -> SigTurnService.QueueGiftSig로 시그 턴 예약. 선물 시그는 자동 로테이션보다 먼저, 받은 순서대로 춘다.
--  - 시청자 AI 자동 후원·자동 시그 로테이션은 그대로 있다.
-- ============================================================

Config.SigGift = {
	MaxTargets = 3,
	QueueMax = 12, -- 대기 중인 선물 시그 최대 수 (넘으면 잠시 뒤 다시 보내기)
	CallSeconds = 1.2, -- 선물 연출 뒤 퍼포머가 플로어로 나가기까지(초)
	-- 후원 멘트 (선택): 서버가 TextService:FilterStringAsync로 거른 뒤, 시그가 터질 때 화면 가운데 크게 띄운다
	MessageMaxLength = 30,
	MessageShowSeconds = 7,
	-- Studio(F5) 테스트 전용: 채팅 "!balloons 5000" 으로 내 별풍선 지급
	StudioBalloonCommand = "!balloons",
	StudioBalloonMax = 100000,
}

Config.SigTurn = {
	-- (2026-12-16) AI 시청자 시그는 정확히 90초에 한 번. 텐션 100%여도 앞당기지 않고, 그때 텐션이 꽉 차 있으면 폭발 턴이 된다.
	-- 선물 시그(Config.SigGift)는 이 타이머와 상관없이 바로 터지고, AI 타이머를 미루지 않는다.
	TurnInterval = 90,
	TurnDuration = 12, -- 한 턴 기본 길이(초, 시그별 Duration이 있으면 그 값)
	-- (2026-12-15) 시그 길이는 곡 길이 기준(Config.SigAudio, 최대 20초)으로 바뀌었다. 9차의 2배 배율은 더 이상 쓰지 않는다.
	IntroDelay = 2, -- 턴 안내 후 실제 카운트 시작까지(초)
	ChatHypePerMessage = 1, -- 턴 중 다른 플레이어의 인정된 채팅 1개당 호응 점수

	BaseBalloons = 300, -- 시그 턴 종료 기본 시청자 후원 (시그 자체 후원은 SigCatalog Balloons)
	BalloonsPerHype = 120, -- 호응 점수 1당 추가 후원
	MaxHype = 40,
	TensionBurstMultiplier = 2, -- 텐션 100%로 시작된 턴은 후원 2배
	TensionSpendOnBurst = 100, -- 텐션 폭발 턴 시작 시 소모하는 텐션

	FloorMarkHeight = 3, -- 플로어 윗면에서 캐릭터 루트까지 높이

	-- 시그 출격 요청 후원: 턴 시작 직전 시청자 AI가 "시그 가자!" 멘트와 함께 먼저 쏘는 별풍선 (좌석 배율 적용)
	CallBalloons = 100, -- 장착 시그에 Balloons가 없을 때만 쓰는 기본값 (보통은 시그 개수 그대로 후원)
	-- 턴 종료 후원이 이 개수 이상이거나 최종 테마가 Epic 이상이면 "고액 시그 폭발"(Jackpot 멘트 + 에어혼)
	JackpotBalloons = 3000,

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

-- ============================================================
-- 책상 마이크 & 대표 마이크 제어 (MicService / 클라이언트 MicControlUI)
-- 대표 = 대표석 착석자 또는 누적 별풍선 1위(0개 제외). 대표는 좌석별 마이크를 개별 ON/OFF 하거나 전체 음소거/해제할 수 있다.
-- 음소거는 "사람" 기준이다(일어나 자리를 옮겨도 유지). 책상 마이크 LED 링은 그 자리 착석자의 상태를 보여 준다.
-- ============================================================

Config.Mic = {
	CeoAttribute = "IsCEO", -- Player Attribute: 대표 권한 보유 (클라이언트가 대표 전용 패널 표시에 사용)
	MutedAttribute = "MicMuted", -- Player Attribute: 대표에 의해 음소거됨
	StateFolderName = "MicBoard", -- ReplicatedStorage 폴더: 좌석별 마이크 상태(대표 패널용)
	MaxMuteSeconds = 120, -- 음소거 자동 해제(초). 0이면 대표가 풀 때까지 유지
	ControlCooldown = 0.25, -- 대표 조작 연타 방지(초)
	RefreshInterval = 1, -- 대표 판정·자동 해제·핸드 마이크 지급 확인 주기(초)
	MuteVoice = true, -- 새 Audio API 보이스(AudioDeviceInput)가 있으면 Muted도 함께 건다

	MuteNotice = "대표에 의해 마이크가 음소거되었습니다",
	UnmuteNotice = "마이크가 다시 켜졌어요. 마음껏 떠들어 주세요!",
	CeoNotice = "대표 권한 획득! 화면 왼쪽 아래 [마이크 관리]로 멤버 마이크를 켜고 끌 수 있어요.",

	-- 책상 마이크 (구즈넥 스탠드). 책상 로컬 좌표: +Z = 착석자 쪽, -Z = 댄스 플로어/관객 쪽
	DeskMicInset = 0.55, -- 착석자 쪽 책상 가장자리에서 안쪽으로 들어온 거리
	DeskMicSideOffset = 1.05, -- 좌석 중심에서 옆으로 비킨 거리 (명패를 가리지 않게)
	OnColor = Color3.fromRGB(60, 255, 190), -- 켜짐: 민트/초록
	MutedColor = Color3.fromRGB(255, 50, 60), -- 음소거: 빨강
	EmptyColor = Color3.fromRGB(30, 80, 70), -- 빈 자리: 어두운 민트
	RingTransparency = 0.15,
	BodyColor = Color3.fromRGB(22, 22, 26),

	-- 대표 개인 핸드 마이크 (대표가 되면 Backpack에 지급, 대표가 아니게 되면 회수)
	HandMicToolName = "HandMic",
	-- 대표석 주인이 핸드 마이크를 손에 든 채 일어나면 대표석을 예약한 채 앞으로 나와 진행할 수 있다.
	HostingMaxSeconds = 60,
	HostingStatus = "진행 중",
}

-- ============================================================
-- 좌석별 직급 명패 (SeatNameplateService): 모든 책상 앞쪽에 세운 3D 네온 명패
-- ============================================================

Config.Nameplate = {
	Size = Vector3.new(3, 1.1, 0.2), -- 날개 테이블 5석 간격(3.75)에 맞춘 폭
	FrontInset = 0.35, -- 관객 쪽 책상 가장자리에서 안쪽으로 들어온 거리
	TiltDegrees = 10, -- 뒤로 살짝 눕힌 각도
	PixelsPerStud = 60,
	PanelColor = Color3.fromRGB(12, 8, 20),
	NameColor = Color3.fromRGB(235, 235, 245),
	ThroneTitle = "대표", -- 대표석 명패는 항상 "대표"
	EmptyTitle = "공석",
	EmptyName = "E: 착석",
	EmptyColor = Color3.fromRGB(110, 110, 130),
	ThroneColor = Color3.fromRGB(255, 205, 70),
	-- 직급별 네온 색 (없는 직급은 DefaultColor)
	TierColors = {
		["대표"] = Color3.fromRGB(255, 205, 70),
		["부대표"] = Color3.fromRGB(255, 170, 60),
		["이사"] = Color3.fromRGB(255, 130, 110),
		["실장"] = Color3.fromRGB(240, 100, 220),
		["부장"] = Color3.fromRGB(190, 110, 255),
		["차장"] = Color3.fromRGB(150, 120, 255),
		["과장"] = Color3.fromRGB(110, 150, 255),
		["대리"] = Color3.fromRGB(80, 200, 255),
		["주임"] = Color3.fromRGB(70, 230, 210),
		["사원"] = Color3.fromRGB(150, 235, 160),
		["인턴"] = Color3.fromRGB(200, 200, 210),
	} :: { [string]: Color3 },
	DefaultColor = Color3.fromRGB(200, 200, 210),
}

-- ============================================================
-- 사운드 파이프라인 (클라이언트 StudioSoundController)
-- 모든 사운드는 각 클라이언트가 로컬로 재생한다. 서버는 DonationFx/SigTurn 신호만 보낸다.
-- 아래 ID는 2026-12-15 Creator Store(toolbox-service)에서 공개·무료 상태를 확인한 오디오다.
--   APMOfficial = Roblox 공식 라이선스 음원(APM Music). 에어혼만 일반 크리에이터 업로드 효과음이다.
-- 다른 곡으로 바꾸려면 SoundId만 교체하면 된다. 비우면("") 그 사운드는 건너뛴다.
-- ============================================================

export type TrackSpec = { SoundId: string, Title: string, Volume: number, StartTime: number?, Fallback: string? }

Config.Audio = {
	MasterVolume = 1,

	-- 음악 슬롯 안내: 실제 차트·틱톡 히트곡 원곡은 저작권 때문에 Roblox 오디오로 쓸 수 없다(Roblox 라이선스 라이브러리에 없는 곡).
	-- 그래서 Roblox 라이선스 음원(DistrokidOfficial·APMOfficial, 무료·공개 확인 2026-12-15) 중 클럽 하우스·K-Pop/댄스·틱톡 챌린지 느낌 곡으로 채웠다.
	-- 재생: SoundService 직속 2D Sound. 재생 전 IsLoaded·TimeLength > 0을 확인하고, 못 불러오면 멈추지 않고 다음 곡으로 넘어간다.
	-- 곡을 바꾸려면 아래 목록의 SoundId만 교체/추가하면 된다.

	-- 로비 플레이리스트 (K-Pop/챌린지 댄스)
	LobbyPlaylist = {
		{ SoundId = "rbxassetid://74618222508879", Title = "K-Pop Challenge - Viral Dance", Volume = 0.5 },
		{ SoundId = "rbxassetid://118639259902265", Title = "TikTok Bounce Routine", Volume = 0.5 },
		{ SoundId = "rbxassetid://137161652782511", Title = "K-Pop Challenge - Viral Dance Ver2", Volume = 0.5 },
		{ SoundId = "rbxassetid://121334607584931", Title = "Funny Viral TikTok Pop", Volume = 0.5 },
		{ SoundId = "rbxassetid://93162737730385", Title = "Dance Challenge", Volume = 0.5 },
		{ SoundId = "rbxassetid://76273391360076", Title = "Low Cortisol Dance Trend", Volume = 0.5 },
		{ SoundId = "rbxassetid://103520690096671", Title = "Viral Dance Challenge", Volume = 0.5 },
	} :: { TrackSpec },

	-- 방송 스튜디오 기본 플레이리스트 (클럽 하우스 비트)
	StudioPlaylist = {
		{ SoundId = "rbxassetid://94990469549032", Title = "Runway Model - Fashion Walk", Volume = 0.45 },
		{ SoundId = "rbxassetid://93058172692046", Title = "Night Club Rhythm", Volume = 0.45 },
		{ SoundId = "rbxassetid://71391729220873", Title = "House Floor Control", Volume = 0.45 },
		{ SoundId = "rbxassetid://127244518782691", Title = "Dance House Circuit", Volume = 0.45 },
		{ SoundId = "rbxassetid://74295251636542", Title = "Funky4you club house", Volume = 0.45 },
		{ SoundId = "rbxassetid://114049514370445", Title = "Tech House Energy (Depth Charge)", Volume = 0.45 },
		{ SoundId = "rbxassetid://1835402494", Title = "Night Club House (APM)", Volume = 0.45 },
		{ SoundId = "rbxassetid://9044009497", Title = "Let's House C (APM)", Volume = 0.45 },
	} :: { TrackSpec },

	-- 후원 터질 때 BGM(과 시그 곡) 덕킹
	Duck = {
		Level = 0.18, -- 덕킹 중 볼륨 비율 (원래 볼륨 x Level)
		FadeOut = 0.15, -- 내려가는 시간(초)
		Hold = 2.6, -- 에어혼·전자음성 동안 유지(초)
		FadeIn = 1.4, -- 다시 올라오는 시간(초)
	},

	-- 큰 후원(시그 출격/고액) 효과음: 에어혼 "뿌뿌뿌뿌이~" + 빵빠레
	AirHorn = { SoundId = "rbxassetid://132844961288199", Title = "MLG AIR HORN (Creator Store SFX)", Volume = 0.6 } :: TrackSpec,
	Fanfare = { SoundId = "rbxassetid://1836473422", Title = "Victory Fanfare Sting (APM)", Volume = 0.55 } :: TrackSpec,
	-- 작은 채팅 후원 알림음
	Ding = { SoundId = "rbxassetid://1844692556", Title = "Game Show (APM)", Volume = 0.45 } :: TrackSpec,
	HornMinInterval = 3.5, -- 에어혼이 너무 자주 겹치지 않게(초). 간격 안이면 알림음으로 대체

	-- 전자음성 (AudioTextToSpeech). 실패하거나 끄면 화면 멘트만 나온다.
	-- 주의: AudioTextToSpeech의 한국어 지원 여부는 확인되지 않았다. 한국어를 못 읽으면 소리 없이 넘어간다.
	Tts = { Enabled = true, VoiceId = "1", Volume = 0.9, MaxChars = 60 },

	-- 시그 전용 댄스 곡 (시그 등급별). 시그 시작 시 BGM과 크로스페이드, 끝나면 BGM으로 복귀
	-- 시그 전용 곡 (등급별 후보 목록, 무작위 1곡. 못 불러오면 다음 후보). Premium = 로벅스 전용 시그
	SigMusic = {
		Common = {
			{ SoundId = "rbxassetid://135361546383974", Title = "K-Pop Party", Volume = 0.6 },
			{ SoundId = "rbxassetid://119286926759264", Title = "TikTok Dance", Volume = 0.6 },
			{ SoundId = "rbxassetid://9042581598", Title = "Neon Nights (APM)", Volume = 0.6 },
		},
		Rare = {
			{ SoundId = "rbxassetid://91006855207998", Title = "TikTok Dance", Volume = 0.62 },
			{ SoundId = "rbxassetid://73560263264545", Title = "Tiktok Dance challenge", Volume = 0.62 },
			{ SoundId = "rbxassetid://1847692770", Title = "Edm Party Time (APM)", Volume = 0.62 },
		},
		Epic = {
			{ SoundId = "rbxassetid://126132092368935", Title = "MONTAGEM AURA", Volume = 0.65 },
			{ SoundId = "rbxassetid://122693320072523", Title = "Tiktok Phonk-Step", Volume = 0.65 },
			{ SoundId = "rbxassetid://9044011121", Title = "Drop The Bass C (APM)", Volume = 0.65 },
		},
		Mythic = {
			{ SoundId = "rbxassetid://121669897735775", Title = "Heartbeat Surge", Volume = 0.68 },
			{ SoundId = "rbxassetid://73429377418982", Title = "EDM Party Pulse", Volume = 0.68 },
			{ SoundId = "rbxassetid://1847444965", Title = "Party Hype A (APM)", Volume = 0.68 },
		},
		Premium = {
			{ SoundId = "rbxassetid://102534983754242", Title = "LIGHT UP THE NIGHT", Volume = 0.72 },
			{ SoundId = "rbxassetid://91560561545831", Title = "LIGHT THE SKY", Volume = 0.72 },
		},
	} :: { [string]: { TrackSpec } },
	SigFadeIn = 0.8,
	SigFadeOut = 1.6, -- 시그 끝 -> 기본 BGM 복귀 크로스페이드(초)

	-- 후원 -> 시그 출격 시퀀스 타이밍 (서버 SigTurnService와 클라이언트가 같이 쓴다)
	AnnounceDelay = 0.9, -- 에어혼/빵빠레 뒤 전자음성·후원 멘트가 뜨기까지(초)
	DanceCallSeconds = 3, -- "앞으로 나가서 춤을 추세요!" 안내 후 실제 시그(곡·LED 전환) 시작까지(초)

	-- 채팅 후원이 이 개수 이상이면 큰 후원 연출(에어혼+전자음성)로 승격
	BigDonationThreshold = 300,
}

-- ============================================================
-- 시청자 AI 후원 채팅 멘트 풀 (DonationService가 골라 DonationFx로 보낸다)
-- {name} = 후원받는 플레이어 닉네임. 그룹: Chat(일반 채팅 호응) / Common~Mythic(시그 출격 요청) / Jackpot(고액 시그 폭발)
-- ============================================================

Config.DonationLines = {
	Chat = {
		"{name}님 오늘 폼 미쳤다 진짜 ㅋㅋㅋ",
		"방금 그 멘트 레전드라 쐈습니다",
		"이 집 리액션 맛집이네 별풍 투척",
		"{name}님 말빨 무엇? 별풍 받으세요",
		"분위기 처진다 텐션 올려!!",
		"ㅋㅋㅋㅋ 아 배아파 하나 쏜다",
		"채팅 보고 웃다가 커피 뿜음 ㅋㅋ",
		"오늘 방송 꿀잼 인정합니다",
		"{name}님 출근 도장 쾅! 별풍 드림",
		"리액션 장인 등장 ㅋㅋㅋ",
		"말 한마디에 분위기 살아나네",
		"우리 회사 분위기 메이커 {name}님",
	} :: { string },
	Common = {
		"방금 그 표정 뭐야 시그 한 번 가자!",
		"{name}님 시그 보고 싶어서 왔습니다",
		"시그 가즈아~ 앞으로 나와 주세요!",
		"{name}님 무대 체질이잖아 춤 한 번!",
		"출근했으면 시그부터 찍고 가셔야죠",
		"가볍게 한 곡 부탁드려요 ㅎㅎ",
	} :: { string },
	Rare = {
		"우리 회사 대표님 기 살려드리자",
		"{name}님 네온 비트 시그 가자!!",
		"이 텐션 그대로 시그 박자!!",
		"오늘 리액션 값 시그로 받습니다",
		"{name}님 무대 장인 모드 ON",
	} :: { string },
	Epic = {
		"{name}님 시그 각 나왔다 무대 뒤집어!",
		"이건 쏴야 돼 EPIC 시그 갑시다",
		"카메라 감독님 줌인 준비해 주세요!",
		"{name}님 오늘 직급 수직 상승 간다",
		"레전드 찍으러 앞으로 나와요!!",
	} :: { string },
	Mythic = {
		"무대 장악 시그 보러 퇴근 미뤘다",
		"{name}님 신화 찍는 날 별풍 폭탄!",
		"오늘의 MVP는 {name}님 확정",
		"이 방 역대급이다 다들 별풍 장전!",
		"{name}님 회사 접수하러 갑니다!!",
	} :: { string },
	Jackpot = {
		"와 이건 역대급 무대 ㅋㅋㅋ 별풍 폭탄 투하!",
		"{name}님 방금 무대 진짜 소름 돋았다",
		"이건 그냥 레전드 클립각 ㅋㅋㅋ",
		"{name}님 직급 승진 축하 별풍 드립니다",
		"스튜디오 무너진다 ㅋㅋㅋ 앵콜!!",
		"방금 무대 보고 정주행 결심함",
	} :: { string },
}

-- ============================================================
-- 3단계: 시그 가챠 (SigGachaService / 클라이언트 SigGachaUI)
-- 시그 목록 자체는 src/shared/SigCatalog.luau. 여기서는 비용·확률·보장 규칙만 정한다.
-- 인벤토리·장착은 이번 단계에서 세션 단위(서버 메모리)로만 유지한다. 코인도 아직 저장하지 않는다.
-- ============================================================

Config.Gacha = {
	SingleCost = 250, -- 1회 뽑기 코인
	TenCost = 2250, -- 10회 연속 뽑기 코인 (1회 x10보다 10% 저렴)
	-- 등급 확정 뽑기 (코인 전용, 상점 [충전/교환] 탭): 해당 등급 이상 1장 확정
	GuaranteedRolls = {
		{ Id = "roll_rare", Grade = "Rare", Coins = 3000, Label = "희귀 이상 확정 뽑기" },
		{ Id = "roll_epic", Grade = "Epic", Coins = 9000, Label = "영웅 이상 확정 뽑기" },
		{ Id = "roll_mythic", Grade = "Mythic", Coins = 30000, Label = "신화 확정 뽑기" },
	} :: { { Id: string, Grade: string, Coins: number, Label: string } },
	-- 등급 확률(가중치, 합 100). 등급을 먼저 뽑고 그 등급 안에서 시그를 균등하게 고른다.
	Rates = {
		{ Grade = "Common", Weight = 55 },
		{ Grade = "Rare", Weight = 30 },
		{ Grade = "Epic", Weight = 12 },
		{ Grade = "Mythic", Weight = 3 },
	} :: { { Grade: string, Weight: number } },
	-- 10회 연속 뽑기 보장: 마지막 1장까지 이 등급 이상이 없으면 마지막 1장을 이 등급으로 다시 뽑는다
	TenPullGuarantee = "Rare",
	-- 이미 가진 시그를 또 뽑으면 보유 수만 늘고, 등급별 코인을 일부 돌려준다
	DuplicateRefund = { Common = 5, Rare = 12, Epic = 30, Mythic = 80 } :: { [string]: number },
	StarterSigId = "sig_ringring", -- 입장 시 무료 지급·자동 장착 (최종 11종 중 링링)
	-- 시그 뽑기권: 있으면 코인 대신 먼저 쓴다 (1회 = 1장, 10회 = 10장). 접속 보상·교환으로 얻는다.
	TicketAttribute = "GachaTickets", -- Player Attribute (서버 권위, 세션 단위)
	RequestCooldown = 0.35, -- 같은 플레이어의 뽑기/장착 요청 간격(초)
	AnnounceGrade = "Epic", -- 이 등급 이상을 뽑으면 서버 전체 알림

	-- Player Attribute (서버가 쓰고 클라이언트 HUD·연출이 읽는다)
	EquippedIdAttribute = "EquippedSigId",
	EquippedGradeAttribute = "EquippedSigGrade",

	-- Studio(F5) 테스트 전용: 채팅 "!coins 5000" 으로 코인 지급 (본 게임 서버에서는 무시)
	StudioCoinCommand = "!coins",
	StudioCoinMax = 100000,

	GradeColors = {
		Common = Color3.fromRGB(170, 200, 215),
		Rare = Color3.fromRGB(70, 150, 255),
		Epic = Color3.fromRGB(190, 80, 255),
		Mythic = Color3.fromRGB(255, 200, 50),
	} :: { [string]: Color3 },
	GradeLabels = { Common = "일반", Rare = "희귀", Epic = "영웅", Mythic = "신화" } :: { [string]: string },
}

-- ============================================================
-- 3단계: 장착 시그 등급별 혜택 (docs/spec.md 4.1)
--  DonationMultiplier  : 시그 출격·시그 턴 종료 시스템 별풍선 배율 (DonationService)
--  TensionMultiplier   : 내 채팅/댄스가 올리는 스튜디오 텐션 충전 속도 (ChatHypeService / DanceExpService)
--  ThemeBoost          : 내 시그 동안 5면 LED 패턴 속도·이퀄라이저·빔·리액션 화려함 배율 (StudioLEDController)
--  ThroneProtectBonus  : 대표석 착석 후 도전 보호 시간 추가(초) / ThroneStealCostMultiplier: 나를 코인으로 스틸할 때 비용 배율
--  TurnIntervalScale   : 내 시그 턴이 끝난 뒤 다음 턴까지 대기 시간 배율 (Mythic 쿨타임 단축)
--  SettlementCoinBonus : 라운드 정산 코인 보너스 비율 (라운드 정산은 4단계에서 이 값을 읽는다)
-- ============================================================

export type SigPerk = {
	DonationMultiplier: number,
	TensionMultiplier: number,
	ThemeBoost: number,
	ThroneProtectBonus: number,
	ThroneStealCostMultiplier: number,
	TurnIntervalScale: number,
	SettlementCoinBonus: number,
	Summary: string,
}

Config.SigPerks = {
	Common = {
		DonationMultiplier = 1.1,
		TensionMultiplier = 1.0,
		ThemeBoost = 1.0,
		ThroneProtectBonus = 0,
		ThroneStealCostMultiplier = 1,
		TurnIntervalScale = 1,
		SettlementCoinBonus = 0,
		Summary = "시그 후원 +10%",
	},
	Rare = {
		DonationMultiplier = 1.25,
		TensionMultiplier = 1.2,
		ThemeBoost = 1.15,
		ThroneProtectBonus = 0,
		ThroneStealCostMultiplier = 1,
		TurnIntervalScale = 1,
		SettlementCoinBonus = 0,
		Summary = "시그 후원 +25% · 텐션 충전 +20% · 네온 점멸 강화",
	},
	Epic = {
		DonationMultiplier = 1.5,
		TensionMultiplier = 1.35,
		ThemeBoost = 1.3,
		ThroneProtectBonus = 10,
		ThroneStealCostMultiplier = 1.5,
		TurnIntervalScale = 1,
		SettlementCoinBonus = 0,
		Summary = "시그 후원 +50% · 텐션 충전 +35% · 대표석 방어(보호 +10초, 스틸 비용 1.5배)",
	},
	Mythic = {
		DonationMultiplier = 2.0,
		TensionMultiplier = 1.5,
		ThemeBoost = 1.5,
		ThroneProtectBonus = 15,
		ThroneStealCostMultiplier = 2,
		TurnIntervalScale = 0.7,
		SettlementCoinBonus = 0.3,
		Summary = "시그 후원 2배 · 텐션 충전 +50% · 대표석 방어 · 정산 코인 +30%",
	},
} :: { [string]: SigPerk }

-- ============================================================
-- 3단계: 댄스 EXP & 레벨 (DanceExpService / 클라이언트 DanceFxUI)
-- 시그 턴으로 DanceFloor에 나가 춤추는 동안 TickSeconds마다 EXP·텐션이 오르고 머리 위에 플로팅 텍스트가 뜬다.
-- ============================================================

Config.DanceExp = {
	TickSeconds = 1,
	ExpPerTick = 15, -- 1초당 기본 EXP
	TensionPerTick = 2, -- 1초당 스튜디오 텐션(게이지 0~100) 상승. 장착 시그 TensionMultiplier 적용
	ComboEvery = 3, -- DanceFloor에서 이 시간(초)마다 콤보 +1
	MaxCombo = 10,
	ComboExpBonus = 0.1, -- 콤보 1단계당 EXP +10% (콤보 x1은 보너스 없음)
	ReactionBonusExp = 50, -- 다른 플레이어의 채팅 호응 1개당 퍼포머 보너스 EXP (+ 콤보 +1)
	FloorMargin = 2, -- DanceFloor 가장자리 밖으로 이만큼(스터드)까지는 춤추는 중으로 인정

	MaxLevel = 50,
	-- 레벨 L -> L+1 필요 EXP = LevelBaseExp + LevelGrowthExp * (L - 1)
	LevelBaseExp = 120,
	LevelGrowthExp = 40,
	-- 레벨당 모든 시스템 후원 배율 +1% (Lv.50 = +49%)
	DonationBonusPerLevel = 0.01,

	-- Player Attribute (서버가 쓰고 클라이언트 HUD·오라가 읽는다)
	LevelAttribute = "DanceLevel",
	ExpAttribute = "DanceExp", -- 현재 레벨 안에서 모은 EXP
	ExpNextAttribute = "DanceExpNext", -- 다음 레벨까지 필요한 EXP (만렙이면 0)

	-- 발밑 네온 오라 (레벨 MinLevel 이상부터, 클라이언트가 모든 캐릭터에 로컬로 그린다)
	Aura = {
		MinLevel = 2,
		Tiers = {
			{ Level = 2, Color = Color3.fromRGB(80, 255, 200), Size = 4.5 },
			{ Level = 10, Color = Color3.fromRGB(70, 160, 255), Size = 5 },
			{ Level = 20, Color = Color3.fromRGB(190, 90, 255), Size = 5.5 },
			{ Level = 35, Color = Color3.fromRGB(255, 200, 60), Size = 6 },
			{ Level = 50, Color = Color3.fromRGB(255, 255, 255), Size = 6.5, Rainbow = true },
		} :: { { Level: number, Color: Color3, Size: number, Rainbow: boolean? } },
		Transparency = 0.35,
		SpinSpeed = 90, -- 도/초
		LightRange = 8,
		LightBrightness = 1.2,
	},

	-- 플로팅 텍스트 (BillboardGui)
	Popup = {
		RiseStuds = 3.5, -- 떠오르는 높이
		Duration = 1.3,
		StartOffsetY = 2.6, -- 머리 위 시작 높이
		SizeStuds = Vector2.new(7, 1.3),
		ExpColor = Color3.fromRGB(120, 255, 170),
		TensionColor = Color3.fromRGB(255, 110, 200),
		ComboColor = Color3.fromRGB(255, 150, 40),
		ReactionColor = Color3.fromRGB(255, 210, 50), -- 황금색 리액션 보너스
		LevelUpColor = Color3.fromRGB(255, 240, 120),
		MaxActivePerPlayer = 8, -- 한 캐릭터 위에 동시에 떠 있는 팝업 상한
	},
}


-- ============================================================
-- 에셋 슬롯 (Config.Assets): 모든 rbxassetid를 여기에 모은다. 비어 있으면("") 코드 Fallback(그라데이션·네온 도형)으로 그린다.
-- 2026-12-15 Creator Store(toolbox-service items/details)에서 확인: 이미지 = 무료(isFree)·승인(isAssetHashApproved)된 Decal의
-- 내부 이미지(textureId), 사운드 = Roblox 공식 / APMOfficial / ProSoundEffect(라이선스 파트너) 업로드.
-- 다른 에셋으로 바꾸려면 ID만 교체하면 된다. Decal 번호가 아니라 그 안의 이미지 번호를 넣어야 한다.
-- ============================================================

local function asset(id: number): string
	return "rbxassetid://" .. tostring(id)
end

-- Decal 번호를 420x420 썸네일로 바로 불러온다 (이미지 크기가 고정이라 9-slice 좌표를 믿을 수 있다)
local function thumb(decalId: number): string
	return "rbxthumb://type=Asset&id=" .. tostring(decalId) .. "&w=420&h=420"
end

-- 무대 뒤 ㄷ자 벽 3면 스크린 (9차 수정 3). 왼쪽 벽 / 가운데(뒤) 벽 / 오른쪽 벽 각 면에 온전한 그림 1장씩(UDim2.fromScale(1, 1)) 꽉 채운다.
--  - 서버 StudioScreenService가 각 벽 바로 앞에 스크린 파트를 세우고, 예전 LED 벽 화면·패널·네온 라인·이퀄라이저는 지운다.
--  - 평소: 3면 모두 Default(문구 없는 보라·골드 무대). 엑셀 순위판은 가운데 면 앞(배경 위)에 보인다.
--  - 시그: 서버 SigTurnService가 Images(핑크/골드/블루) 중 하나를 무작위로 골라 info.Backdrop으로 보내고,
--    클라이언트 SigScreenController가 3면을 동시에 그 그림으로 바꾼다. "End"(2배로 늘어난 시그 시간 끝)에 Default로 복귀.
--  - 면 하나 = Center(중심) + Facing(앞면이 바라보는 방향) + Width x Height
Config.SigScreens = {
	FolderName = "SigScreens",
	Default = asset(126561372080948), -- 문구 없는 보라·골드 무대
	Images = {
		asset(134134390337529), -- 핑크
		asset(77348689045086), -- 골드
		asset(83240682924845), -- 블루
	},
	Depth = 0.04,
	Screens = {
		-- 왼쪽 벽 안쪽 면(x = -44) 바로 앞, 무대 쪽(+X)을 본다
		{
			Name = "SigScreenLeft",
			Center = Vector3.new(-ROOM_HALF_WIDTH + 0.04, ROOM_HEIGHT / 2, (LED_FRONT_Z + ROOM_BACK_Z) / 2),
			Facing = Vector3.new(1, 0, 0),
			Width = LED_FRONT_Z - ROOM_BACK_Z,
			Height = ROOM_HEIGHT,
		},
		-- 가운데(뒤) 벽 앞면(z = -34)과 ExcelBoard 뒷면(z = -33.9) 사이. 순위판이 그 앞을 덮는다
		{
			Name = "SigScreenCenter",
			Center = Vector3.new(0, ROOM_HEIGHT / 2, ROOM_BACK_Z + 0.04),
			Facing = Vector3.new(0, 0, 1),
			Width = ROOM_HALF_WIDTH * 2,
			Height = ROOM_HEIGHT,
		},
		-- 오른쪽 벽 안쪽 면(x = 44) 바로 앞, 무대 쪽(-X)을 본다
		{
			Name = "SigScreenRight",
			Center = Vector3.new(ROOM_HALF_WIDTH - 0.04, ROOM_HEIGHT / 2, (LED_FRONT_Z + ROOM_BACK_Z) / 2),
			Facing = Vector3.new(-1, 0, 0),
			Width = LED_FRONT_Z - ROOM_BACK_Z,
			Height = ROOM_HEIGHT,
		},
	} :: { { Name: string, Center: Vector3, Facing: Vector3, Width: number, Height: number } },
	PixelsPerStud = 20,
	FadeSeconds = 0.5, -- 기본 ↔ 시그 그림 전환 크로스페이드
	FrameColor = Color3.fromRGB(255, 215, 120), -- 시그 중 스크린 테두리(금색 네온)
}

Config.Assets = {
	Images = {
		-- 배경 (Decal 번호 -> 이미지 번호)
		-- 사용자 배경 일러스트 (9차)
		-- 받은 ID 설명과 실제 그림이 달라서 Studio에서 5장을 나란히 띄워 그림 내용 기준으로 맞췄다:
		--   105475675842407 = 타이틀 박힌 왕관 무대, 126561372080948 = 문구 없는 보라·골드 왕관 무대,
		--   134134390337529 = 핑크 소용돌이, 77348689045086 = 골드 소용돌이, 83240682924845 = 블루 빛 폭발
		StartScene = asset(105475675842407), -- 스타트 씬 (타이틀 로고 포함, 전체 화면)
		LobbyScene = asset(126561372080948), -- 로비·대기 화면 + 무대 뒤 스크린 기본 배경 (문구 없는 보라·골드 무대)
		SigBgPink = asset(134134390337529), -- 시그 배경 (핑크 소용돌이)
		SigBgGold = asset(77348689045086), -- 시그 배경 (골드 소용돌이)
		SigBgBlue = asset(83240682924845), -- 시그 배경 (블루 빛 폭발)
		LoadingBackground = asset(101141416341092), -- 네온 원형 무대 (Decal 94121169437625)
		LobbyBackground = asset(95620423696055), -- 보라 네온 셰브론 터널 (Decal 109735756213097)
		PanelBackground = asset(13125052508), -- 블루·퍼플 다이아몬드 네온 (Decal 13125052539)
		GachaBackground = asset(13392326729), -- 핑크 네온 기둥 (Decal 13392326747)
		StageBackdrop = asset(9344215230), -- 사선 네온 라인 (Decal 9344215250)
		GameLogo = "", -- 로고 이미지 슬롯 (비어 있으면 UIKit.TitleLogo가 금빛 글자 로고를 그린다)
		-- 퍼플 UI 질감 (기존에 확인한 공개 이미지를 보라색으로 틴트해서 쓴다. 비우면 그라데이션만)
		ButtonTexture = asset(9344215230), -- 버튼 사선 광택 (StageBackdrop과 같은 이미지)
		PanelTexture = asset(13125052508), -- 패널 다이아몬드 네온 (PanelBackground와 같은 이미지)
		LogoGlow = asset(6490035152), -- 로고 뒤 빛 번짐 (StarBurst와 같은 이미지)
		-- 럭셔리 퍼플·골드 프레임 (무료·승인·인증 크리에이터 Decal). rbxthumb 420x420으로 불러와 9-slice 좌표(SliceCenter)가 항상 일정하다.
		OrnateFrame = thumb(102641568305218), -- 보라 석재 + 금빛 장식 테두리 (모든 버튼·패널·모달 9-slice)
		GoldFrame = thumb(86420233318294), -- 얇은 금빛 덩굴 장식 프레임 (로고·카드 액자)
		CloseIcon = asset(126583409446377), -- 원형 골드 X 버튼 (UI 키트 buttons_5)
		Emblem = thumb(17012008331), -- 보라 문장 엠블럼 (로딩 로고)
		LuxuryBackground = thumb(10566228804), -- 보라 실크 곡선 배경 (로딩·로비)
		LuxuryBackgroundHD = asset(10566228795), -- 같은 배경의 원본 해상도 이미지 (Decal 10566228804 안의 이미지, 전체 화면용)

		-- ===== 사용자 지정 퍼플·골드 UI 키트 29종 (ServerStorage/UserAssets T_MCU_*, 이미지 번호) =====
		-- 패널·버튼·게이지 10종 (T_MCU_Panels)
		KitFrame = asset(131203190521126), -- kit_panels_1 보라 네온 + 금빛 코너 프레임 (후원 배너·시그 카드·채널/역할 카드, Slice)
		BtnPremium = asset(131465487309609), -- buttons_1 검정 + 굵은 금장식 (로벅스 대표석·현질 시그·충전)
		BtnMain = asset(109990566498554), -- buttons_2 핑크·퍼플 글로우 (방송 입장·시그 출격·피지컬 강화 등 메인 액션)
		BtnSecondary = asset(110564918974415), -- buttons_3 골드·청록 글로우 (상점·치장·역할 변경·카메라 등 보조 메뉴)
		BtnAggro = asset(98654005608508), -- buttons_4 마젠타·핑크 테두리 (선물·마이크 난입·방송 방해)
		BtnClose = asset(126583409446377), -- buttons_5 원형 골드 X (모든 팝업 닫기)
		BtnDisabled = asset(133701314334685), -- buttons_6 실버·회색 (코인 부족·미해금·쿨타임·만석)
		GaugeTrack = asset(126500508115339), -- phone_parts_1 네이비 바 (게이지 빈 트랙·머리 위 네임택 배경)
		GaugeFillGrowth = asset(85154213921833), -- kit_panels_6 초록·골드 바 (피지컬 경험치·방송 목표 채움)
		GaugeFillTimer = asset(121733285781963), -- phone_parts_2 청록·골드 바 (시그 남은 시간·피버 카운트다운 채움)
		-- 아이콘 11종 (T_MCU_Icons)
		IconStar = asset(140030124047472), -- icons_c_2 입체 금빛 별 (별풍선·코인)
		IconPhysique = asset(106688339437432), -- icons_a_1 파란 별 월계수 방패 (피지컬 레벨)
		IconHeart = asset(131822585851403), -- icons_d_3 광택 하트 (팬덤·호감도)
		GradeMythic = asset(72341046474242), -- icons_a_2 보라 스페이드 방패
		GradeEpic = asset(119477969367933), -- icons_a_3 금색 다이아 방패
		GradeRare = asset(71814594106398), -- icons_a_5 빨간 하트 방패
		GradeCommon = asset(120952931186447), -- icons_a_6 초록 클로버 방패
		IconTrophy = asset(84396004494255), -- phone_apps_8 금빛 트로피 (순위표 열기)
		IconFire = asset(125327953752065), -- icons_c_9 불꽃 (피버·강화 콤보)
		IconSiren = asset(133478862571956), -- icons_c_11 사이렌 (마이크 난입·돌발 경고)
		IconCheck = asset(115900945380999), -- icons_c_3 초록 체크 (보상 수령·달성·보유 완료)
		-- 직급·티어 랭크 8종 (T_MCU_Ranks)
		RankThrone = asset(77233285973078), -- ranks_1 왕관 + 날개 핑크보석 (대표석 1위)
		RankWing = asset(107039883871192), -- ranks_3 왕관 + 월계수 (부대표·날개석 2~3위)
		RankTop = asset(117872945226979), -- ranks_4 블랙·골드 핑크보석 방패 (4~5위)
		TierEmblem = asset(82157077010956), -- ranks_6 독수리 원형 엠블럼 (피지컬 21~30)
		TierEagle = asset(113865107505010), -- ranks_7 독수리 + 금별 6개 (피지컬 11~20)
		TierSenior = asset(77647275669382), -- ranks_8 파란 방패 금별 2개 (선임 BJ 6~10)
		TierJunior = asset(98852815427767), -- ranks_9 파란 방패 갈매기 3줄 (신입 BJ 2~5)
		TierIntern = asset(70784453511964), -- ranks_10 파란 방패 금별 1개 (인턴 BJ 1)

		-- 파티클·연출
		Sparkle = asset(78807031729676), -- 4각 반짝임 (Decal 130507205045866)
		StarBurst = asset(6490035152), -- 빛 번짐 별 (Decal 6490035158)
		Confetti = asset(9084349372), -- 컬러 꽃가루 (Decal 9084349372)
		Firework = asset(11891270693), -- 불꽃 (Decal 11891270693)
		LightCone = asset(84068321534381), -- 스포트라이트 빔 (Decal 84068321534381)

		-- 아이콘
		Coin = asset(140030124047472), -- 코인 = UI 키트 입체 금빛 별
		Balloon = asset(140030124047472), -- 별풍선 = UI 키트 입체 금빛 별
		Ticket = asset(17480213324), -- 뽑기권 (Decal 17480213324, 흰색이라 색 입힘)
		Heart = asset(131822585851403), -- UI 키트 광택 하트
		HeartRed = asset(137198161554722), -- 빨간 하트 (Decal 137198161554722)
		Gift = asset(78555525796228), -- 선물 상자 (Decal 78555525796228)
		Crown = asset(74794459445760), -- 보석 왕관 (Decal 74794459445760)
		CrownWhite = asset(11322089611), -- 흰 왕관 (Decal 11322089611)
		Trophy = asset(84396004494255), -- UI 키트 금빛 트로피
		Mic = asset(14333877451), -- 마이크 (Decal 14333877451)
		Camera = asset(14333878755), -- 카메라 (Decal 14333878755)

		-- 시그 카드 등급별 배경 (시그별 CardImage가 비어 있으면 이걸 쓴다)
		SigCard = {
			Common = asset(9344215230),
			Rare = asset(13125052508),
			Epic = asset(95620423696055),
			Mythic = asset(101141416341092),
		} :: { [string]: string },
	},

	Sounds = {
		UIClick = asset(15675059323), -- Roblox_UI_Bright_Click (Roblox)
		UIHover = asset(15675032796), -- Roblox_UI_Small_Click (Roblox)
		PanelOpen = asset(15674975792), -- Roblox_UI_Whoosh_03 (Roblox)
		PanelClose = asset(15675028888), -- Roblox_UI_Whoosh_02 (Roblox)
		Reward = asset(9113728042), -- Cash Register 1 (ProSoundEffect)
		DrumRoll = asset(1840444182), -- Drum Rolls (A) (APM)
		Reveal = asset(1843946260), -- Twentyfourseven Sting 3 (APM)
		MythicReveal = asset(1836860398), -- Winning Spirit (APM)
		Magic = asset(108306323478967), -- Whoosh Magic Spell (APM)
		LobbyBgm = asset(74618222508879), -- K-Pop Challenge - Viral Dance (DistroKid, Config.Audio.LobbyPlaylist 첫 곡)
	},
	SoundVolumes = {
		UIClick = 0.35,
		UIHover = 0.15,
		PanelOpen = 0.3,
		PanelClose = 0.25,
		Reward = 0.5,
		DrumRoll = 0.45,
		Reveal = 0.5,
		MythicReveal = 0.55,
		Magic = 0.4,
		LobbyBgm = 0.5,
	} :: { [string]: number },

	-- 로비 쇼케이스 대기 모션 (Roblox 공식 Creator Id 1 애니메이션. SigCatalog.DefaultDances와 같은 출처)
	Animations = {
		LobbyIdle = { asset(507771019), asset(507776043), asset(507777268) } :: { string },
	},

	-- 스튜디오 소품 모델 슬롯 (Creator Store 모델 ID). 비어 있으면 StudioCrewSetup의 코드 소품을 쓴다.
	Models = {
		StudioProps = "",
		CameraRig = "",
		LightTruss = "",
	},
}

-- ============================================================
-- UI 공통 테마 (클라이언트 UIKit)
-- ============================================================

-- 게임 공식 타이틀 (로딩 로고·로비·알림·창 제목 공통)
Config.Game = {
	Title = "엑셀 직급전: 시그의 신",
	TitleMain = "엑셀 직급전",
	TitleSub = "시그의 신",
	Tagline = "EXCEL RANK BATTLE · GOD OF SIG",
}

Config.UI = {
	-- 폰트: 한글은 Roblox 기본 CJK 글꼴로 대체되고, 영문·숫자는 아래 폰트로 그려진다.
	Font = Enum.Font.GothamBold, -- 버튼·라벨 기본
	FontBlack = Enum.Font.GothamBlack, -- 숫자·강조
	FontBody = Enum.Font.GothamMedium, -- 본문
	FontTitle = Enum.Font.FredokaOne, -- 로고·큰 제목
	FontAccent = Enum.Font.Merriweather, -- 영문 장식 문구 표시용 키 (UIKit.Label이 아래 필기체 FontFace로 바꿔 그린다)
	-- 사용자 지정 필기체 2종 (Roblox 공식 FontFamily 에셋, 무료 확인 2026-12-15). 한글 글리프가 없어서
	-- 영문 타이틀·헤더·뱃지·숫자·장식 문구에만 쓰고, 한글 문장은 Gotham(한글은 Roblox 기본 CJK 글꼴로 대체)과 짝을 맞춘다.
	FaceScript = Font.fromId(12187361943), -- Parisienne: 우아한 장식 문구·영문 서명
	FaceScriptBold = Font.fromId(8764312106, Enum.FontWeight.Bold), -- Dancing Script Bold: 뱃지·영문 헤더·숫자

	-- 럭셔리 퍼플 팔레트 (모든 패널·버튼·칩이 이 색만 쓴다)
	DeepPurple = Color3.fromRGB(28, 12, 48),
	Plum = Color3.fromRGB(58, 24, 96),
	Violet = Color3.fromRGB(128, 64, 214),
	Lavender = Color3.fromRGB(196, 170, 255),
	NeonPurple = Color3.fromRGB(190, 90, 255),
	Gold = Color3.fromRGB(255, 208, 110),
	GoldDeep = Color3.fromRGB(176, 122, 36),
	Danger = Color3.fromRGB(176, 58, 130),

	Panel = Color3.fromRGB(30, 14, 50),
	PanelDark = Color3.fromRGB(16, 7, 28),
	Card = Color3.fromRGB(44, 22, 72),
	Line = Color3.fromRGB(132, 92, 200),
	Text = Color3.fromRGB(248, 243, 255),
	SubText = Color3.fromRGB(190, 176, 222),
	-- 상태 표시용 보조색 (버튼 몸통에는 쓰지 않는다)
	Pink = Color3.fromRGB(255, 120, 190),
	Green = Color3.fromRGB(150, 230, 190),
	Red = Color3.fromRGB(230, 70, 110),
	Blue = Color3.fromRGB(150, 160, 255),
	Purple = Color3.fromRGB(150, 70, 220),
	-- 화면 흐름: 로딩 최소 시간(초)
	LoadingMinSeconds = 3.2,
	LoadingTips = {
		"채팅이 많을수록 별풍선이 붙어요",
		"희귀 시그일수록 후원 배율이 커져요",
		"로비 [피지컬 강화]로 외형을 키워 보세요",
		"카메라 [3분할]로 멀티캠을 볼 수 있어요",
	} :: { string },
	-- 기본 Roblox HUD 중 커스텀 UI와 겹치는 것 (순위표는 방송 HUD 순위표로 대체)
	HiddenCoreGui = { Enum.CoreGuiType.PlayerList } :: { Enum.CoreGuiType },
}

-- ============================================================
-- 방송 채널 (혼성 / 남자 플레이어 / 여자 플레이어)
-- 한 서버·한 스튜디오 안에서 채널을 태그처럼 고른다. 채널은 HUD 뱃지, 로컬 무드 조명(StudioLEDController),
-- 순위표·채팅·좌석 배치도의 출연진 필터에 쓰인다. 유저가 적어도 같은 공간에서 바로 전환된다.
-- ============================================================

export type ChannelSpec = {
	Id: string,
	Label: string,
	Short: string,
	Color: Color3,
	MoodPrimary: Color3,
	MoodSecondary: Color3,
	MoodTint: Color3,
}

Config.Channels = {
	Attribute = "Channel", -- Player Attribute (서버 권위)
	Default = "Mixed",
	List = {
		{
			Id = "Mixed",
			Label = "혼성",
			Short = "혼성",
			Color = Color3.fromRGB(190, 110, 255),
			MoodPrimary = Color3.fromRGB(170, 70, 255),
			MoodSecondary = Color3.fromRGB(255, 210, 60),
			MoodTint = Color3.fromRGB(255, 255, 255),
		},
		{
			Id = "Male",
			Label = "남자엑셀",
			Short = "남자",
			Color = Color3.fromRGB(80, 170, 255),
			MoodPrimary = Color3.fromRGB(40, 120, 255),
			MoodSecondary = Color3.fromRGB(60, 240, 220),
			MoodTint = Color3.fromRGB(235, 245, 255),
		},
		{
			Id = "Female",
			Label = "여자엑셀",
			Short = "여자",
			Color = Color3.fromRGB(255, 110, 180),
			MoodPrimary = Color3.fromRGB(255, 70, 170),
			MoodSecondary = Color3.fromRGB(255, 190, 230),
			MoodTint = Color3.fromRGB(255, 240, 248),
		},
	} :: { ChannelSpec },
	ChangeCooldown = 1,
}

-- ============================================================
-- 역할 (시청자 / 플레이어) & 참가 대기 큐 (RoleService)
-- ============================================================

Config.Role = {
	Attribute = "Role", -- Player Attribute: "Viewer" | "Player" (착석 여부로 서버가 정한다)
	QueueAttribute = "QueuePosition", -- Player Attribute: 참가 대기 순번 (0 = 대기 안 함)
	OfferAttribute = "QueueOfferSeat", -- Player Attribute: 지금 제안받은 좌석 번호 (0 = 없음)
	-- 시청자(Viewer)는 모니터로 방송을 보는 사람: 캐릭터를 완전히 투명하게 숨겨 무대·객석·카메라를 가리지 않게 한다
	HideViewerCharacter = true,
	HiddenTransparencyAttribute = "ViewerHideT", -- 숨기기 전 원래 Transparency (BJ가 되면 되돌린다)
	ViewerLabel = "시청자",
	PlayerLabel = "플레이어",
	RequestCooldown = 0.4,
	-- 시청자 전환 시 이동할 관전 위치 (카메라 존 객석)
	ViewerStandCFrame = CFrame.new(0, 3, 36),
}

-- ============================================================
-- 방송 진행 (BroadcastService): 회차·라운드 타이머·시청자 수·큰손 후원 순위·명예의 전당
-- 라운드 정산·벌칙은 4단계. 지금은 회차가 넘어가며 회차별 큰손 순위만 새로 시작한다.
-- ============================================================

Config.Broadcast = {
	StartEpisode = 1,
	RoundSeconds = 300, -- 한 회차 길이(초)
	Attributes = {
		Episode = "BroadcastEpisode",
		EndsAt = "BroadcastEndsAt", -- workspace:GetServerTimeNow() 기준 종료 시각
		State = "BroadcastState", -- 공연/대기 안내 문구
		Host = "BroadcastHost", -- 지금 무대 주인공 닉네임
		Viewers = "BroadcastViewers",
		TopDonors = "BroadcastTopDonors", -- JSON: { { Club, Name, Amount } }
		ChannelCounts = "BroadcastChannelCounts", -- JSON: { Mixed = n, Male = n, Female = n }
		Sig = "BroadcastSig", -- JSON: 지금 공연 중인 시그 카드 정보 (없으면 "")
		GoalCurrent = "BroadcastGoalCurrent", -- 이번 회차 시청자 AI 별풍선 합계
		GoalTarget = "BroadcastGoalTarget", -- 이번 회차 별풍선 목표
		GoalDone = "BroadcastGoalDone", -- 목표 달성 여부 (보상 지급 완료)
	},
	-- 회차 별풍선 목표: 회차 시작 시 목표 = Base + 접속자 x PerPlayer. 다 채우면 접속한 모두에게 코인 보상(1회)
	Goal = {
		Base = 4000,
		PerPlayer = 6000,
		RewardCoins = 200,
		RewardText = "다 채우면 접속한 모두에게 코인 %d개",
		DoneNotice = "%d회차 별풍선 목표 달성! 모두에게 코인 %d개 지급",
	},
	TopDonorCount = 5,
	-- 가상 시청자 수: Base + 접속자 x PerPlayer + 텐션 x PerTension (+ 시그 중 보너스, 약간의 흔들림)
	ViewersBase = 1800,
	ViewersPerPlayer = 420,
	ViewersPerTension = 30,
	ViewersSigBonus = 900,
	ViewersJitter = 0.04,
	ViewersUpdateSeconds = 2,

	-- 시청자 AI 팬클럽(가상) & 닉네임 풀. 큰손 단골(Regulars)은 고액 후원을 자주 한다.
	FanClubs = { "태풍단", "왕댕단", "별빛단", "번개단", "냥냥단", "불꽃단", "솜사탕단", "용용단" } :: { string },
	ViewerNames = {
		"춘봉오빠", "몽쉘", "아망체리", "펭귄나", "고등어", "소금빵", "치즈냥", "밤양갱", "모찌롱",
		"달토끼", "구름빵", "초코칩", "레몬톡", "블루밍", "하늘콩", "도토리", "호두과자", "꿀벌맨",
	} :: { string },
	RegularCount = 6, -- 서버 시작 시 단골 큰손 수
	RegularChance = 0.55, -- 큰 후원이 단골에게서 나올 확률
	HallOfFameSize = 8,
	EpisodeEndNotice = "%d회차 방송 종료! 다음 회차가 시작돼요 (큰손 순위 초기화)",
}

-- 시그 카드 기여도 배율 (후원 별풍선 x 배율 = 기여도). 순위표 "기여도" 칸과 시그 배너 "N배 · 기여도 +N"
Config.Contribution = {
	Attribute = "Contribution",
	SigMultiplier = { Common = 1, Rare = 1.1, Epic = 1.25, Mythic = 1.5 } :: { [string]: number },
	-- 로벅스 전용 프리미엄 시그는 위 등급 배율에 Config.Monetization.PremiumSig.ContributionBonus를 한 번 더 곱한다
	ChatMultiplier = 1,
}

-- ============================================================
-- 접속 보상 (AttendanceService): 일일 출석 7일 주기 + 누적 출석 보너스
-- DataStore가 막힌 환경(Studio API 꺼짐 등)에서는 세션 단위로만 동작한다.
-- ============================================================

Config.Attendance = {
	DataStoreName = "ExcelAttendance_v1",
	Days = {
		{ Coins = 100, Tickets = 0 },
		{ Coins = 150, Tickets = 0 },
		{ Coins = 150, Tickets = 0 },
		{ Coins = 250, Tickets = 0 },
		{ Coins = 500, Tickets = 0 },
		{ Coins = 350, Tickets = 0 },
		{ Coins = 750, Tickets = 0 },
	} :: { { Coins: number, Tickets: number } },
	-- 누적 출석 보너스 (총 출석일 -> 보상)
	Milestones = {
		{ Total = 3, Coins = 150, Tickets = 0 },
		{ Total = 7, Coins = 750, Tickets = 0 },
		{ Total = 14, Coins = 1500, Tickets = 0 },
		{ Total = 30, Coins = 3750, Tickets = 0 },
	} :: { { Total: number, Coins: number, Tickets: number } },
}

-- ============================================================
-- 교환 · 선물 · 치장 (ItemService)
-- 선물은 별풍선이 아니다: 보낸 사람 코인으로 무대 텐션·시그 호응·연출을 올리고, 보낸 사람 기여도에 쌓인다.
-- (별풍선은 지금처럼 시스템만 지급한다. CLAUDE.md System-Only Donations)
-- ============================================================

Config.Items = {
	RequestCooldown = 0.4,
	Exchange = {
		-- (2026-12-16) 뽑기권 폐지: 코인 -> 뽑기권 교환 없음 (화폐는 코인·별풍선 2종)
	} :: { { Id: string, Label: string, Coins: number, Tickets: number } },
	-- 선물하기 창: 받는 BJ 최대 3명에게 나눠 보내기, 수량 +1/+10/+100 (코인으로 결제, 별풍선은 주고받지 않음)
	GiftMaxTargets = 3,
	GiftMaxCount = 100,
	GiftQuickCounts = { 1, 10, 100 } :: { number },
	GiftMaxTension = 60, -- 한 번에 올릴 수 있는 텐션 상한 (대량 선물 폭주 방지)
	Gifts = {
		{ Id = "heart", Name = "하트", Cost = 50, Tension = 3, Hype = 1, Contribution = 20, Image = "HeartRed", Color = Color3.fromRGB(255, 80, 120) },
		{ Id = "balloon", Name = "별 풍선 다발", Cost = 200, Tension = 8, Hype = 2, Contribution = 90, Image = "Balloon", Color = Color3.fromRGB(255, 210, 60) },
		{ Id = "firework", Name = "불꽃놀이", Cost = 500, Tension = 18, Hype = 4, Contribution = 250, Image = "Firework", Color = Color3.fromRGB(255, 140, 40) },
		{ Id = "crown", Name = "황금 왕관", Cost = 1500, Tension = 35, Hype = 8, Contribution = 800, Image = "Crown", Color = Color3.fromRGB(255, 230, 120) },
	} :: { { Id: string, Name: string, Cost: number, Tension: number, Hype: number, Contribution: number, Image: string, Color: Color3 } },
	-- 치장: Unlock.Kind = "Free" | "DanceLevel" | "Attendance"(누적 출석일) | "Coins"(코인으로 1회 구매) | "Robux"(Config.Monetization 상품)
	-- Slot: Head(머리) / Back(등) / Prop(소품, 캐릭터 옆) / Aura(파티클 오라). Style은 서버 ItemService가 만드는 3D 모양.
	Cosmetics = {
		{ Id = "none_head", Slot = "Head", Name = "머리 장식 없음", Unlock = { Kind = "Free", Value = 0 } },
		{ Id = "hb_pink", Slot = "Head", Name = "핑크 네온 머리띠", Color = Color3.fromRGB(255, 90, 190), Unlock = { Kind = "Free", Value = 0 } },
		{ Id = "hb_cyan", Slot = "Head", Name = "시안 네온 머리띠", Color = Color3.fromRGB(60, 230, 255), Unlock = { Kind = "DanceLevel", Value = 5 } },
		{ Id = "hb_gold", Slot = "Head", Name = "황금 네온 머리띠", Color = Color3.fromRGB(255, 205, 60), Unlock = { Kind = "DanceLevel", Value = 15 } },
		{ Id = "hb_rainbow", Slot = "Head", Name = "무지개 머리띠", Color = Color3.fromRGB(255, 255, 255), Rainbow = true, Unlock = { Kind = "Attendance", Value = 7 } },
		{ Id = "crown_neon", Slot = "Head", Style = "Crown", Name = "네온 크라운", Color = Color3.fromRGB(190, 110, 255), Accent = Color3.fromRGB(255, 220, 120), Unlock = { Kind = "Coins", Value = 4500 } },
		{ Id = "crown_royal", Slot = "Head", Style = "Crown", Name = "로열 다이아 크라운", Color = Color3.fromRGB(255, 205, 60), Accent = Color3.fromRGB(120, 230, 255), Rainbow = false, Unlock = { Kind = "Robux", Value = 0 } },
		{ Id = "halo_angel", Slot = "Head", Style = "Halo", Name = "천사 링", Color = Color3.fromRGB(255, 245, 200), Unlock = { Kind = "Coins", Value = 1800 } },

		{ Id = "none_back", Slot = "Back", Name = "등 장식 없음", Unlock = { Kind = "Free", Value = 0 } },
		{ Id = "wings_holo", Slot = "Back", Style = "Wings", Name = "홀로그램 날개", Color = Color3.fromRGB(120, 230, 255), Accent = Color3.fromRGB(220, 120, 255), Unlock = { Kind = "Coins", Value = 4000 } },
		{ Id = "wings_rainbow", Slot = "Back", Style = "Wings", Name = "무지개 홀로 날개", Color = Color3.fromRGB(255, 255, 255), Rainbow = true, Unlock = { Kind = "Robux", Value = 0 } },
		{ Id = "wings_gold", Slot = "Back", Style = "Wings", Name = "황금 엔젤 날개", Color = Color3.fromRGB(255, 210, 90), Accent = Color3.fromRGB(255, 250, 220), Unlock = { Kind = "DanceLevel", Value = 25 } },

		{ Id = "none_prop", Slot = "Prop", Name = "소품 없음", Unlock = { Kind = "Free", Value = 0 } },
		{ Id = "mic_gold", Slot = "Prop", Style = "StandMic", Name = "골든 스탠드 마이크", Color = Color3.fromRGB(255, 205, 60), Accent = Color3.fromRGB(30, 20, 40), Unlock = { Kind = "Coins", Value = 3000 } },
		{ Id = "mic_neon", Slot = "Prop", Style = "StandMic", Name = "네온 퍼플 스탠드 마이크", Color = Color3.fromRGB(190, 110, 255), Accent = Color3.fromRGB(255, 255, 255), Unlock = { Kind = "Attendance", Value = 5 } },

		{ Id = "none_aura", Slot = "Aura", Name = "오라 없음", Unlock = { Kind = "Free", Value = 0 } },
		{ Id = "aura_sparkle", Slot = "Aura", Name = "반짝 오라", Texture = "Sparkle", Color = Color3.fromRGB(200, 230, 255), Unlock = { Kind = "Free", Value = 0 } },
		{ Id = "aura_heart", Slot = "Aura", Name = "하트 오라", Texture = "HeartRed", Color = Color3.fromRGB(255, 120, 170), Unlock = { Kind = "DanceLevel", Value = 10 } },
		{ Id = "aura_confetti", Slot = "Aura", Name = "꽃가루 오라", Texture = "Confetti", Color = Color3.fromRGB(255, 255, 255), Unlock = { Kind = "DanceLevel", Value = 20 } },
		{ Id = "aura_star", Slot = "Aura", Name = "황금 별 오라", Texture = "StarBurst", Color = Color3.fromRGB(255, 215, 90), Unlock = { Kind = "Attendance", Value = 3 } },
		{ Id = "aura_vip", Slot = "Aura", Style = "VipRing", Name = "VIP 골드 오라", Texture = "StarBurst", Color = Color3.fromRGB(255, 205, 60), Accent = Color3.fromRGB(190, 110, 255), Unlock = { Kind = "Robux", Value = 0 } },
		{ Id = "fx_galaxy", Slot = "Aura", Style = "Swirl", Name = "갤럭시 소용돌이", Texture = "Sparkle", Color = Color3.fromRGB(130, 90, 255), Accent = Color3.fromRGB(80, 220, 255), Unlock = { Kind = "Coins", Value = 3500 } },
		{ Id = "fx_flame", Slot = "Aura", Style = "Flame", Name = "보라 불꽃", Color = Color3.fromRGB(200, 90, 255), Accent = Color3.fromRGB(255, 120, 220), Unlock = { Kind = "Coins", Value = 2800 } },
		{ Id = "fx_lightning", Slot = "Aura", Style = "Lightning", Name = "네온 번개", Color = Color3.fromRGB(120, 220, 255), Accent = Color3.fromRGB(255, 255, 255), Unlock = { Kind = "Coins", Value = 3200 } },

		-- (4차) FD 상점 확장: 왕관·링·날개·마이크·오라·펫 (코인 구매)
		{ Id = "crown_gold", Slot = "Head", Style = "Crown", Name = "황금 왕관", Color = Color3.fromRGB(255, 205, 60), Accent = Color3.fromRGB(255, 255, 255), Unlock = { Kind = "Coins", Value = 6000 } },
		{ Id = "crown_cyan", Slot = "Head", Style = "Crown", Name = "사이버 크라운", Color = Color3.fromRGB(80, 230, 255), Accent = Color3.fromRGB(255, 255, 255), Unlock = { Kind = "Coins", Value = 5000 } },
		{ Id = "crown_ruby", Slot = "Head", Style = "Crown", Name = "루비 크라운", Color = Color3.fromRGB(255, 70, 90), Accent = Color3.fromRGB(255, 210, 120), Unlock = { Kind = "Coins", Value = 5500 } },
		{ Id = "crown_rainbow", Slot = "Head", Style = "Crown", Name = "무지개 크라운", Color = Color3.fromRGB(255, 255, 255), Accent = Color3.fromRGB(255, 255, 255), Rainbow = true, Unlock = { Kind = "Coins", Value = 12000 } },
		{ Id = "halo_gold", Slot = "Head", Style = "Halo", Name = "황금 링", Color = Color3.fromRGB(255, 205, 60), Unlock = { Kind = "Coins", Value = 4000 } },
		{ Id = "halo_purple", Slot = "Head", Style = "Halo", Name = "보라 네온 링", Color = Color3.fromRGB(190, 110, 255), Unlock = { Kind = "Coins", Value = 3500 } },
		{ Id = "wings_white", Slot = "Back", Style = "Wings", Name = "화이트 엔젤 날개", Color = Color3.fromRGB(255, 255, 255), Accent = Color3.fromRGB(255, 220, 240), Unlock = { Kind = "Coins", Value = 7000 } },
		{ Id = "wings_cyber", Slot = "Back", Style = "Wings", Name = "사이버 날개", Color = Color3.fromRGB(60, 230, 255), Accent = Color3.fromRGB(40, 90, 255), Unlock = { Kind = "Coins", Value = 8000 } },
		{ Id = "wings_flame", Slot = "Back", Style = "Wings", Name = "불꽃 날개", Color = Color3.fromRGB(255, 120, 40), Accent = Color3.fromRGB(255, 40, 80), Unlock = { Kind = "Coins", Value = 9000 } },
		{ Id = "wings_dark", Slot = "Back", Style = "Wings", Name = "다크 퍼플 날개", Color = Color3.fromRGB(90, 30, 160), Accent = Color3.fromRGB(200, 120, 255), Unlock = { Kind = "Coins", Value = 8500 } },
		{ Id = "mic_pearl", Slot = "Prop", Style = "StandMic", Name = "펄 화이트 스탠드 마이크", Color = Color3.fromRGB(245, 240, 255), Accent = Color3.fromRGB(255, 190, 230), Unlock = { Kind = "Coins", Value = 4000 } },
		{ Id = "mic_chrome", Slot = "Prop", Style = "StandMic", Name = "크롬 스탠드 마이크", Color = Color3.fromRGB(200, 220, 235), Accent = Color3.fromRGB(80, 230, 255), Unlock = { Kind = "Coins", Value = 4500 } },
		{ Id = "mic_ruby", Slot = "Prop", Style = "StandMic", Name = "루비 스탠드 마이크", Color = Color3.fromRGB(255, 70, 90), Accent = Color3.fromRGB(40, 10, 20), Unlock = { Kind = "Coins", Value = 4500 } },
		{ Id = "fx_rose", Slot = "Aura", Style = "Swirl", Name = "장미꽃잎 소용돌이", Texture = "HeartRed", Color = Color3.fromRGB(255, 90, 140), Accent = Color3.fromRGB(255, 200, 220), Unlock = { Kind = "Coins", Value = 5000 } },
		{ Id = "fx_gold_flame", Slot = "Aura", Style = "Flame", Name = "황금 불꽃", Color = Color3.fromRGB(255, 200, 60), Accent = Color3.fromRGB(255, 120, 40), Unlock = { Kind = "Coins", Value = 7000 } },
		{ Id = "fx_ice", Slot = "Aura", Style = "Lightning", Name = "아이스 스파크", Color = Color3.fromRGB(170, 240, 255), Accent = Color3.fromRGB(255, 255, 255), Unlock = { Kind = "Coins", Value = 6000 } },
		{ Id = "aura_neon_ring", Slot = "Aura", Style = "VipRing", Name = "네온 퍼플 링 오라", Texture = "Sparkle", Color = Color3.fromRGB(190, 110, 255), Accent = Color3.fromRGB(80, 230, 255), Unlock = { Kind = "Coins", Value = 8000 } },
		{ Id = "pet_gold_orb", Slot = "Pet", Style = "Pet", Shape = "Orb", Name = "황금 오브 펫", Color = Color3.fromRGB(255, 205, 60), Unlock = { Kind = "Coins", Value = 5000 } },
		{ Id = "pet_neon_cube", Slot = "Pet", Style = "Pet", Shape = "Cube", Name = "네온 큐브 펫", Color = Color3.fromRGB(190, 110, 255), Unlock = { Kind = "Coins", Value = 4500 } },
		{ Id = "pet_heart", Slot = "Pet", Style = "Pet", Shape = "Heart", Name = "하트 펫", Color = Color3.fromRGB(255, 110, 170), Unlock = { Kind = "Coins", Value = 4500 } },
		{ Id = "pet_star", Slot = "Pet", Style = "Pet", Shape = "Star", Name = "별 펫", Color = Color3.fromRGB(80, 230, 255), Unlock = { Kind = "Coins", Value = 5500 } },
		{ Id = "pet_flame_orb", Slot = "Pet", Style = "Pet", Shape = "Orb", Name = "불꽃 오브 펫", Color = Color3.fromRGB(255, 110, 50), Unlock = { Kind = "Coins", Value = 5500 } },
		{ Id = "pet_diamond", Slot = "Pet", Style = "Pet", Shape = "Diamond", Name = "다이아 펫", Color = Color3.fromRGB(170, 240, 255), Unlock = { Kind = "DanceLevel", Value = 30 } },
		{ Id = "none_pet", Slot = "Pet", Name = "펫 없음", Unlock = { Kind = "Free", Value = 0 } },
	} :: { any },
	SlotLabels = { Head = "머리", Back = "등", Prop = "소품", Aura = "오라", Pet = "펫" } :: { [string]: string },
	SlotAttributes = { Head = "CosmeticHead", Back = "CosmeticBack", Prop = "CosmeticProp", Aura = "CosmeticAura", Pet = "CosmeticPet" } :: { [string]: string },
	SlotDefaults = { Head = "hb_pink", Back = "none_back", Prop = "none_prop", Aura = "none_aura", Pet = "none_pet" } :: { [string]: string },
	SlotOrder = { "Head", "Back", "Prop", "Aura", "Pet" } :: { string },
	-- 캐릭터에 붙는 치장 모델 이름 (로비 쇼케이스가 이 이름들을 복사해 간다)
	ModelNames = { "CosmeticHead", "CosmeticBack", "CosmeticProp", "CosmeticFx", "CosmeticPet" } :: { string },
	-- 의상 세트: 한 번에 사서 전부 장착 (개별 가격 합보다 저렴). Items는 Cosmetics Id 목록
	Sets = {
		{ Id = "set_royal", Name = "로열 VIP 세트", Items = { "crown_gold", "wings_gold", "mic_gold", "aura_star", "pet_gold_orb" }, Coins = 22000, Color = Color3.fromRGB(255, 205, 60) },
		{ Id = "set_neon", Name = "네온 클럽 세트", Items = { "crown_neon", "wings_holo", "mic_neon", "fx_galaxy", "pet_neon_cube" }, Coins = 18000, Color = Color3.fromRGB(190, 110, 255) },
		{ Id = "set_angel", Name = "엔젤 아이돌 세트", Items = { "halo_angel", "wings_white", "mic_pearl", "aura_heart", "pet_heart" }, Coins = 16000, Color = Color3.fromRGB(255, 220, 240) },
		{ Id = "set_cyber", Name = "사이버 스타 세트", Items = { "crown_cyan", "wings_cyber", "mic_chrome", "fx_lightning", "pet_star" }, Coins = 20000, Color = Color3.fromRGB(80, 230, 255) },
		{ Id = "set_flame", Name = "인페르노 세트", Items = { "crown_ruby", "wings_flame", "mic_ruby", "fx_flame", "pet_flame_orb" }, Coins = 21000, Color = Color3.fromRGB(255, 90, 90) },
	} :: { { Id: string, Name: string, Items: { string }, Coins: number, Color: Color3 } },
	-- 방송 소모품·어그로/버프 아이템 (사서 바로 사용, 서버 ItemService "UseItem")
	--  Kind: DonationBoost(시청자 AI 후원 배율, Seconds) / NextTurn(다음 시그 턴 내 차례, 착석 필요) / Intrude(남의 시그 턴에 마이크 난입: 호응 + 내 참여도)
	--        Jam(대표석 보호 즉시 해제 + 진행 중 시그 호응 깎기) / Tension(스튜디오 텐션) / Hype(진행 중 시그 호응) / Shield(내 대표석 보호 연장)
	Consumables = {
		{ Id = "booster", Name = "후원 부스터", Desc = "10분 동안 시청자 후원 x1.5", Kind = "DonationBoost", Value = 1.5, Seconds = 600, Coins = 2500, Image = "IconFire", Color = Color3.fromRGB(255, 205, 60) },
		{ Id = "booster_super", Name = "슈퍼 부스터", Desc = "5분 동안 시청자 후원 x2", Kind = "DonationBoost", Value = 2, Seconds = 300, Coins = 6000, Image = "IconFire", Color = Color3.fromRGB(255, 140, 60) },
		{ Id = "cuesheet", Name = "황금 큐시트", Desc = "다음 시그 턴을 내 차례로 (착석 필요)", Kind = "NextTurn", Value = 0, Seconds = 0, Coins = 4000, Image = "Ticket", Color = Color3.fromRGB(255, 225, 120) },
		{ Id = "mic_intrude", Name = "마이크 난입권", Desc = "남의 시그 턴에 난입: 호응 +15, 내 참여도 +8", Kind = "Intrude", Value = 15, Seconds = 0, Coins = 3000, Image = "IconSiren", Color = Color3.fromRGB(120, 230, 255) },
		{ Id = "jammer", Name = "방송 방해 폭죽", Desc = "대표석 보호 즉시 해제 + 시그 호응 -10", Kind = "Jam", Value = 10, Seconds = 0, Coins = 3500, Image = "Firework", Color = Color3.fromRGB(255, 90, 120) },
		{ Id = "tension_bomb", Name = "텐션 폭탄", Desc = "스튜디오 텐션 +35", Kind = "Tension", Value = 35, Seconds = 0, Coins = 1500, Image = "Sparkle", Color = Color3.fromRGB(220, 120, 255) },
		{ Id = "megaphone", Name = "응원 메가폰", Desc = "진행 중 시그 호응 +12", Kind = "Hype", Value = 12, Seconds = 0, Coins = 1200, Image = "HeartRed", Color = Color3.fromRGB(255, 120, 170) },
		{ Id = "throne_shield", Name = "대표석 방패", Desc = "내 대표석 도전 보호 +60초", Kind = "Shield", Value = 0, Seconds = 60, Coins = 5000, Image = "Crown", Color = Color3.fromRGB(255, 205, 60) },
	} :: { { Id: string, Name: string, Desc: string, Kind: string, Value: number, Seconds: number, Coins: number, Image: string, Color: Color3 } },
	BoostAttribute = "DonationBoost", -- Player Attribute: 현재 부스터 배율
	BoostUntilAttribute = "DonationBoostUntil", -- Player Attribute: 부스터 종료 시각(workspace:GetServerTimeNow 기준)
	EquippedHeadAttribute = "CosmeticHead",
	EquippedAuraAttribute = "CosmeticAura",
}

-- ============================================================
-- 방송 카메라 (클라이언트 CameraDirector 전용 설정)
-- 좌표는 스튜디오 원점 기준. Pos = 카메라 위치, Look = 바라보는 점.
-- ============================================================

export type CameraShot = { Pos: Vector3, Look: Vector3, Fov: number, Drift: Vector3? }

Config.Camera = {
	Smoothness = 6, -- 추적 보간 속도 (클수록 빠르게 따라감)
	TweenTime = 0.9, -- 고정 앵글 전환 시간(초)
	Shots = {
		Wide = { Pos = Vector3.new(0, 24, 62), Look = Vector3.new(0, 7, -8), Fov = 58 },
		Left = { Pos = Vector3.new(-34, 12, 22), Look = Vector3.new(-12, 5, -6), Fov = 50 },
		Right = { Pos = Vector3.new(34, 12, 22), Look = Vector3.new(12, 5, -6), Fov = 50 },
		Stage = { Pos = Vector3.new(0, 9, 30), Look = Vector3.new(0, 5, 8), Fov = 46 },
		Lobby = { Pos = Vector3.new(-26, 16, 40), Look = Vector3.new(0, 8, -10), Fov = 55 },
	} :: { [string]: CameraShot },
	-- AUTO 평상시: 아래 샷을 순서대로 천천히 패닝/줌인 (Drift = 샷 동안 카메라가 미끄러지는 거리)
	AutoIdle = {
		{ Pos = Vector3.new(-20, 20, 56), Look = Vector3.new(0, 7, -8), Fov = 60, Drift = Vector3.new(30, -4, -10) },
		{ Pos = Vector3.new(-30, 10, 16), Look = Vector3.new(-12, 5, -6), Fov = 48, Drift = Vector3.new(6, 0, -6) },
		{ Pos = Vector3.new(0, 7, 4), Look = Vector3.new(0, 5, -10), Fov = 42, Drift = Vector3.new(0, 1, 6) },
		{ Pos = Vector3.new(30, 10, 16), Look = Vector3.new(12, 5, -6), Fov = 48, Drift = Vector3.new(-6, 0, -6) },
		{ Pos = Vector3.new(0, 30, 50), Look = Vector3.new(0, 18, -30), Fov = 50, Drift = Vector3.new(0, -8, -14) },
	} :: { CameraShot },
	AutoIdleShotSeconds = 7,
	-- 시청자 모드(AUTO) 평소: 앉아 있거나 활동 중인 BJ를 정면 / 45도로 번갈아 비추는 방송 컷 (BJ가 없으면 AutoIdle)
	--  BJ마다 Angles 순서대로 컷 하나씩(정면 -> 왼쪽 45도 -> 정면 -> 오른쪽 45도 ...), 컷마다 다음 BJ로 넘어간다
	ViewerCuts = {
		ShotSeconds = 5,
		Angles = { 0, 45, 0, -45 } :: { number }, -- BJ가 바라보는 방향 기준 카메라 각도(도)
		Distance = 10, -- BJ 머리에서 카메라까지 (스터드)
		Height = 1.6, -- 카메라가 머리보다 이만큼 위
		AimDrop = 0.8, -- 머리보다 이만큼 아래를 본다 (상반신 프레이밍)
		DollyIn = 1.6, -- 컷 동안 천천히 다가가는 거리
		Fov = 38,
	},
	-- AUTO 시그 추적: 퍼포머 루트 기준 오프셋 (퍼포머 정면 = 관객 쪽 +Z). 박자(BeatsPerShot)마다 컷
	SigShots = {
		{ Name = "정면", Offset = Vector3.new(0, 1.5, 9), Aim = Vector3.new(0, 1, 0), Fov = 44 },
		{ Name = "로어앵글", Offset = Vector3.new(0, -1.6, 6.5), Aim = Vector3.new(0, 2, 0), Fov = 56 },
		{ Name = "왼쪽 클로즈업", Offset = Vector3.new(-6, 1.2, 4), Aim = Vector3.new(0, 1.2, 0), Fov = 40 },
		{ Name = "오른쪽 클로즈업", Offset = Vector3.new(6, 1.2, 4), Aim = Vector3.new(0, 1.2, 0), Fov = 40 },
		{ Name = "전신 와이드", Offset = Vector3.new(0, 5, 18), Aim = Vector3.new(0, 0.5, 0), Fov = 50 },
	} :: { { Name: string, Offset: Vector3, Aim: Vector3, Fov: number } },
	BeatsPerShot = 4,
	FovPump = { Common = 2, Rare = 3, Epic = 5, Mythic = 7 } :: { [string]: number },
	Shake = { Common = 0, Rare = 0.04, Epic = 0.12, Mythic = 0.22 } :: { [string]: number },
	-- 3분할 멀티캠 (ViewportFrame 3개): 퍼포머(없으면 대표석 주인 -> 나) 기준
	-- (2026-12-16) 세 칸 모두 가운데 칸(정면 로어앵글)과 완전히 같은 카메라: 같은 Offset·Aim·FOV·추적 대상·흔들림
	Split = {
		{ Label = "CAM 1", Offset = Vector3.new(0, -1.2, 8), Aim = Vector3.new(0, 1.6, 0), Fov = 48 },
		{ Label = "CAM 2", Offset = Vector3.new(0, -1.2, 8), Aim = Vector3.new(0, 1.6, 0), Fov = 48 },
		{ Label = "CAM 3", Offset = Vector3.new(0, -1.2, 8), Aim = Vector3.new(0, 1.6, 0), Fov = 48 },
	} :: { { Label: string, Offset: Vector3, Aim: Vector3, Fov: number } },
	-- 멀티캠 뷰포트에 복제할 무대 파트 (SurfaceGui·조명은 뷰포트에 안 보이므로 형태만)
	SplitSetParts = { "FloorLEDStage", "MainStage", "DanceFloor", "CenterThrone", "LeftWingTable", "RightWingTable", "BackLEDWall" } :: { string },
}

-- ============================================================
-- 로비 피지컬 강화 (PhysiqueService, 서버 권위 + DataStore 저장)
-- Roblox 표준 R15 Humanoid 바디 스케일만 쓴다(BodyHeight/Width/Depth/Proportion/Type).
-- 각 스케일은 Roblox 아바타 허용 범위(Ranges) 안에서만 움직인다. 단계 L이면 내 원래 값 -> Target 쪽으로 L/MaxLevel 만큼 이동.
-- 남자 BJ "피지컬 업그레이드" / 여자 BJ "스타일 업그레이드" 라인을 고르고, 라인별 단계는 따로 저장된다.
-- ============================================================

export type PhysiqueTrack = {
	Id: string,
	Name: string,
	Desc: string,
	Icon: string,
	Targets: { [string]: number }, -- Humanoid 스케일 NumberValue 이름 -> 최종 목표값
}

Config.Physique = {
	DataStoreName = "ExcelPhysique_v1",
	LineAttribute = "PhysiqueLine", -- Player Attribute: "Male" | "Female"
	LevelAttribute = "PhysiqueLevel", -- Player Attribute: 지금 라인의 총 단계 (뱃지·오라용)
	StampAttribute = "PhysiqueStamp", -- Player Attribute: 외형이 바뀔 때마다 증가 (로비 쇼케이스 갱신 신호)
	-- 트랙 3개 x 10단계 = 라인당 총 30단계. 단계가 오를수록 비용이 가파르게 오른다 (라인 1개 만렙 약 15만 코인)
	MaxLevel = 10,
	Costs = { 400, 700, 1100, 1700, 2500, 3600, 5000, 7000, 9500, 13000 } :: { number }, -- 다음 단계 비용(코인). n단계 -> n+1단계 = Costs[n+1]
	RequestCooldown = 0.35,
	SaveDebounce = 6, -- 강화 후 이 시간 뒤 한 번에 저장(초). 퇴장·서버 종료 때도 저장
	-- Roblox 아바타 허용 범위 (AvatarBodyRules CustomBuild 기본값)
	Ranges = {
		BodyHeightScale = { Min = 0.9, Max = 1.05 },
		BodyWidthScale = { Min = 0.7, Max = 1.0 },
		BodyDepthScale = { Min = 0.7, Max = 1.0 },
		BodyProportionScale = { Min = 0, Max = 1 },
		BodyTypeScale = { Min = 0, Max = 1 },
	} :: { [string]: { Min: number, Max: number } },
	-- 총 단계(3트랙 합) -> 등급 이름·오라 색
	Grades = {
		{ Min = 0, Name = "루키", Color = Color3.fromRGB(196, 170, 255) },
		{ Min = 5, Name = "라이징", Color = Color3.fromRGB(170, 120, 255) },
		{ Min = 10, Name = "스타", Color = Color3.fromRGB(220, 120, 255) },
		{ Min = 15, Name = "톱클래스", Color = Color3.fromRGB(255, 150, 230) },
		{ Min = 20, Name = "슈퍼스타", Color = Color3.fromRGB(255, 190, 120) },
		{ Min = 25, Name = "레전드", Color = Color3.fromRGB(255, 208, 110) },
		{ Min = 30, Name = "갓피지컬", Color = Color3.fromRGB(255, 240, 170) },
	} :: { { Min: number, Name: string, Color: Color3 } },
	AuraMinLevel = 6, -- 총 단계가 이 이상이면 피지컬 오라 (등급이 오를수록 입자 수·크기·밝기 증가)
	-- 남자 BJ 식스팩: 총 단계가 이 이상이면 사용자 지정 에셋 Six pack T-shirt(Decal 11679122170 -> 이미지 11679122138)를
	-- 상체 앞면 ShirtGraphic으로 입힌다. 원래 입고 있던 티셔츠 그래픽은 기억해 두었다가 조건이 풀리면 되돌린다.
	SixPack = { MinLevel = 12, Graphic = "rbxassetid://11679122138" },
	-- 로비 쇼케이스 아바타: 서버가 내 캐릭터 외형(HumanoidDescription + 지금 바디 스케일)으로 깨끗한 R15 모델을 만들어
	-- ReplicatedStorage[LobbyAvatarFolder]["u_<UserId>"]에 둔다. 클라이언트는 이것을 복제해 ViewportFrame에 세운다.
	LobbyAvatarFolder = "LobbyAvatars",
	-- 로비 쇼케이스 전용 연출(실제 캐릭터 스케일과 무관, 화면 연출만): 총 단계에 비례해 모델 전체를 균일 확대하고
	-- 등급 색 오라 링·빛 번짐을 키운다. 카메라 프레이밍은 기준 키에 고정해 커지는 것이 화면에서 바로 보인다.
	Showcase = {
		MaxPresentScale = { Male = 1.25, Female = 1.12 }, -- 최대 단계일 때 쇼케이스 모델 배율
		RingCountByGrade = { 0, 1, 1, 2, 2, 3, 3 }, -- Grades 순서별 회전 오라 링 수
		UpgradeFlashSeconds = 0.9,
	},
	Lines = {
		Male = {
			Label = "남자 BJ",
			Title = "피지컬 업그레이드",
			-- 키(BodyHeight 최대 1.05) / 어깨·상체 덩치(BodyWidth·Depth 최대 1.0) / 근육형 체형(BodyType 1.0) + 12단계부터 식스팩
			Tracks = {
				{ Id = "Stature", Name = "키 성장", Desc = "키 비율", Icon = "Trophy", Targets = { BodyHeightScale = 1.05 } },
				{ Id = "Frame", Name = "어깨·상체 덩치", Desc = "체격 폭·두께", Icon = "Crown", Targets = { BodyWidthScale = 1.0, BodyDepthScale = 1.0 } },
				{ Id = "Athletic", Name = "근육 피지컬", Desc = "근육형 체형", Icon = "StarBurst", Targets = { BodyTypeScale = 1.0, BodyProportionScale = 0 } },
			} :: { PhysiqueTrack },
		},
		Female = {
			Label = "여자 BJ",
			Title = "스타일 업그레이드",
			-- 키(BodyHeight 최대 1.05) / 슬림 라인(BodyWidth 0.76·Depth 0.85로 날씬하게) / 모델 비율(BodyProportion 1.0 = 길고 늘씬한 팔다리 비율)
			Tracks = {
				{ Id = "Stature", Name = "키 성장", Desc = "키 비율", Icon = "Trophy", Targets = { BodyHeightScale = 1.05 } },
				{ Id = "Line", Name = "슬림 라인", Desc = "날씬한 상체 라인", Icon = "Sparkle", Targets = { BodyWidthScale = 0.76, BodyDepthScale = 0.85 } },
				{ Id = "Silhouette", Name = "모델 비율", Desc = "길고 늘씬한 비율", Icon = "Crown", Targets = { BodyProportionScale = 1.0, BodyTypeScale = 0.6 } },
			} :: { PhysiqueTrack },
		},
	} :: { [string]: { Label: string, Title: string, Tracks: { PhysiqueTrack } } },
	LineOrder = { "Male", "Female" } :: { string },
}

-- ============================================================
-- 로벅스 상품 (MonetizationService, 서버 권위 ProcessReceipt)
-- ProductId = 0 은 자리표시(아직 Creator Dashboard에서 Developer Product를 만들지 않음).
-- 실제 상품을 만든 뒤 ProductId만 바꾸면 그대로 동작한다. Studio(F5)에서는 0이어도 테스트 지급으로 바로 확인할 수 있다.
-- ============================================================

export type RobuxProduct = {
	Key: string,
	ProductId: number,
	Robux: number, -- 표시용 가격 (실제 가격은 Creator Dashboard 값)
	Kind: string, -- "CeoSeat" | "PremiumSig" | "Cosmetic"
	Grant: string?, -- PremiumSig = 시그 Id / Cosmetic = 치장 Id
	Name: string,
	Desc: string,
	Image: string, -- Config.Assets.Images 키
	Color: Color3,
}

Config.Monetization = {
	DataStoreName = "ExcelMonetization_v1", -- 구매한 프리미엄 시그·치장 영구 보관 + 영수증 중복 방지
	StudioTestPurchases = true, -- Studio에서 ProductId가 0이면 구매창 대신 서버가 테스트 지급
	RequestCooldown = 1,
	Products = {
		{ Key = "CeoSeat", ProductId = 0, Robux = 199, Kind = "CeoSeat", Name = "대표석 즉시 착석", Desc = "지금 대표를 멤버석으로 보내고 중앙 대표석에 바로 앉아요", Image = "Crown", Color = Color3.fromRGB(255, 205, 60) },
		{ Key = "SigRoyalDiamond", ProductId = 0, Robux = 399, Kind = "PremiumSig", Grant = "sig_royal_diamond", Name = "로열 다이아몬드 시그", Desc = "로벅스 전용 · 다이아 5면 LED + 콤보 댄스", Image = "StarBurst", Color = Color3.fromRGB(120, 230, 255) },
		{ Key = "SigGoldenEmperor", ProductId = 0, Robux = 599, Kind = "PremiumSig", Grant = "sig_golden_emperor", Name = "황금 황제 시그", Desc = "로벅스 전용 · 황금 5면 LED + 황제 댄스", Image = "Crown", Color = Color3.fromRGB(255, 205, 60) },
		{ Key = "SigNeonGalaxy", ProductId = 0, Robux = 499, Kind = "PremiumSig", Grant = "sig_neon_galaxy", Name = "네온 갤럭시 퀸 시그", Desc = "로벅스 전용 · 은하 5면 LED + 갤럭시 댄스", Image = "Sparkle", Color = Color3.fromRGB(190, 110, 255) },
		{ Key = "SigCeoFinale", ProductId = 0, Robux = 999, Kind = "PremiumSig", Grant = "sig_ceo_finale", Name = "대표님 그랜드 피날레", Desc = "로벅스 전용 최상위 · 풀 5면 LED 쇼 + 피날레 댄스", Image = "Firework", Color = Color3.fromRGB(255, 120, 200) },
		{ Key = "CosRoyalCrown", ProductId = 0, Robux = 149, Kind = "Cosmetic", Grant = "crown_royal", Name = "로열 다이아 크라운", Desc = "FD 상점 한정 머리 장식", Image = "Crown", Color = Color3.fromRGB(255, 205, 60) },
		{ Key = "CosRainbowWings", ProductId = 0, Robux = 199, Kind = "Cosmetic", Grant = "wings_rainbow", Name = "무지개 홀로 날개", Desc = "FD 상점 한정 등 장식", Image = "Sparkle", Color = Color3.fromRGB(220, 160, 255) },
		{ Key = "CosVipAura", ProductId = 0, Robux = 129, Kind = "Cosmetic", Grant = "aura_vip", Name = "VIP 골드 오라", Desc = "발밑 황금 링 + 별빛 오라", Image = "StarBurst", Color = Color3.fromRGB(255, 215, 90) },
	} :: { RobuxProduct },
	-- 대표석 즉시 착석
	CeoSeat = {
		ProtectSeconds = 30, -- 착석 후 도전 보호 시간(초)
		GoldFlashSeconds = 8, -- 5면 LED 황금 연출 시간
		Announce = "{name}님이 대표석을 즉시 차지했어요! 황금 대표 등장!!",
		Theme = { Primary = Color3.fromRGB(255, 200, 50), Secondary = Color3.fromRGB(255, 245, 210), Pattern = "Royal" },
	},
	-- 로벅스 전용 프리미엄 시그 공통 혜택 (가챠·코인으로는 얻을 수 없다)
	PremiumSig = {
		BalloonMultiplier = 2.5, -- 시그 출격·시그 턴 후원 별풍선 배율
		ContributionBonus = 2, -- 기여도 추가 배율
		ThemeBoost = 1.8, -- LED 화려함 (StageThemeService Boost)
		MusicGrade = "Premium", -- Config.Audio.SigMusic.Premium
		Label = "프리미엄",
		Color = Color3.fromRGB(255, 205, 60),
	},
	-- 전체 공지·황금 LED 연출 (ReplicatedStorage Attribute, 클라이언트 StudioLEDController가 재생)
	FlashAttributes = {
		Seq = "PremiumFlashSeq",
		Primary = "PremiumFlashPrimary",
		Secondary = "PremiumFlashSecondary",
		Pattern = "PremiumFlashPattern",
		Until = "PremiumFlashSeconds",
	},
}

-- ============================================================
-- 사용자 지정 VFX 에셋 (ServerStorage/UserAssets, Studio에서 직접 넣은 모델)
-- 폴더가 없거나 이름이 다르면 조용히 건너뛰고 코드 기본 연출만 쓴다.
-- 경로는 "모델/파트" 형식 (UserAssets 기준)
-- ============================================================
Config.UserAssets = {
	Folder = "UserAssets",
	-- 피지컬 등급(Config.Physique.Grades 순서)별 몸 오라 모델 (Auras 안의 R15 더미, 부위 이름대로 붙인다)
	PhysiqueAuras = {
		[4] = "Auras/Water-Aura-01",
		[5] = "Auras/RNG-Aura-01",
		[6] = "Auras/Fire-Aura-01",
		[7] = "Auras/RNG-Aura-03",
	} :: { [number]: string },
	-- 시그 출격 순간 댄스 플로어에서 터지는 이펙트 (등급별)
	SigBurst = {
		Common = "Anime/Shiny-01",
		Rare = "Anime/Charge-01",
		Epic = "Big/Lighting-01",
		Mythic = "Big/Explosion-01",
	} :: { [string]: string },
	PremiumBurst = "Big/Tornado-01",
	LevelUpBurst = "Anime/Charge-01", -- 피지컬 강화 성공 순간
	BurstSeconds = 2.5,
	BurstEmitCount = 40,
}

-- UI 키트 매핑 (이미지 이름은 Config.UI.Images 키)
Config.UIKitMap = {
	-- 버튼 스타일 -> 버튼 이미지
	ButtonSkins = {
		Primary = "BtnMain",
		Gold = "BtnMain",
		Main = "BtnMain",
		Ghost = "BtnSecondary",
		Secondary = "BtnSecondary",
		Danger = "BtnAggro",
		Aggro = "BtnAggro",
		Premium = "BtnPremium",
		Disabled = "BtnDisabled",
		Lobby = "BtnDisabled", -- 로비 메뉴·탭·패널 버튼 (방송 입장만 Main으로 강조)
	} :: { [string]: string },
	GradeIcons = { Common = "GradeCommon", Rare = "GradeRare", Epic = "GradeEpic", Mythic = "GradeMythic", Premium = "GradeMythic" } :: { [string]: string },
	-- 순위(1위부터) -> 랭크 휘장
	PlaceRanks = { "RankThrone", "RankWing", "RankWing", "RankTop", "RankTop" } :: { string },
	-- 개인 직급 -> 직급 휘장 (방송 HUD 직급 서열표, 9차)
	TierBadges = {
		["대표"] = "RankThrone",
		["부대표"] = "RankWing",
		["이사"] = "RankWing",
		["실장"] = "RankTop",
		["부장"] = "RankTop",
		["차장"] = "TierEmblem",
		["과장"] = "TierEagle",
		["대리"] = "TierSenior",
		["주임"] = "TierSenior",
		["사원"] = "TierJunior",
		["인턴"] = "TierIntern",
	} :: { [string]: string },
	-- 피지컬 총 단계 -> 티어 휘장 (MinLevel 이상, 위에서부터 검사)
	PhysiqueTiers = {
		{ MinLevel = 21, Image = "TierEmblem" },
		{ MinLevel = 11, Image = "TierEagle" },
		{ MinLevel = 6, Image = "TierSenior" },
		{ MinLevel = 2, Image = "TierJunior" },
		{ MinLevel = 0, Image = "TierIntern" },
	} :: { { MinLevel: number, Image: string } },
	-- KitFrame 9-slice: 원본 해상도를 런타임에 읽어(EditableImage, 실패 시 AssumedSize) 모서리 장식 비율(Margin)만큼 잘라
	-- 어느 카드 비율에서도 모서리 장식이 찌그러지거나 늘어나지 않게 한다. CornerScreen = 카드 짧은 변 대비 모서리 크기
	KitFrame = { Margin = 0.22, AssumedSize = Vector2.new(1024, 1024), CornerScreen = 0.2 },
	-- 아이콘이 지정되지 않은 버튼·탭·모달 제목·알림에 글자 키워드로 자동으로 채우는 UI 키트 아이콘 (위에서부터 먼저 맞는 것)
	AutoIcons = {
		{ "방송 입장", "IconStar" },
		{ "난입", "IconSiren" },
		{ "방해", "IconSiren" },
		{ "폭죽", "IconSiren" },
		{ "마이크", "IconSiren" },
		{ "음소거", "IconSiren" },
		{ "부스터", "IconFire" },
		{ "피버", "IconFire" },
		{ "텐션", "IconFire" },
		{ "콤보", "IconFire" },
		{ "강화", "IconPhysique" },
		{ "피지컬", "IconPhysique" },
		{ "충전", "IconStar" },
		{ "교환", "IconStar" },
		{ "코인", "IconStar" },
		{ "별풍선", "IconStar" },
		{ "후원", "IconStar" },
		{ "선물", "IconHeart" },
		{ "응원", "IconHeart" },
		{ "시청자", "IconHeart" },
		{ "팬", "IconHeart" },
		{ "VIP", "RankThrone" },
		{ "상점", "RankThrone" },
		{ "대표", "RankThrone" },
		{ "왕관", "RankThrone" },
		{ "로비", "RankThrone" },
		{ "신화", "GradeMythic" },
		{ "영웅", "GradeEpic" },
		{ "희귀", "GradeRare" },
		{ "일반", "GradeCommon" },
		{ "뽑기", "GradeMythic" },
		{ "가챠", "GradeMythic" },
		{ "시그", "GradeEpic" },
		{ "치장", "RankWing" },
		{ "세트", "RankWing" },
		{ "의상", "RankWing" },
		{ "좌석", "TierSenior" },
		{ "역할", "TierSenior" },
		{ "BJ", "TierJunior" },
		{ "플레이어", "TierJunior" },
		{ "멤버", "TierJunior" },
		{ "채널", "GradeEpic" },
		{ "혼성", "RankThrone" },
		{ "순위", "IconTrophy" },
		{ "랭킹", "IconTrophy" },
		{ "정보", "IconTrophy" },
		{ "명예", "IconTrophy" },
		{ "출석", "IconCheck" },
		{ "보상", "IconCheck" },
		{ "수령", "IconCheck" },
		{ "받기", "IconCheck" },
		{ "장착", "IconCheck" },
		{ "보유", "IconCheck" },
		{ "완료", "IconCheck" },
		{ "확인", "IconCheck" },
		{ "선택", "IconCheck" },
		{ "착석", "TierSenior" },
		{ "구매", "IconStar" },
		{ "카메라", "Camera" },
		{ "CAM", "Camera" },
		{ "시점", "Camera" },
		{ "설정", "IconPhysique" },
		{ "소리", "IconSiren" },
		{ "아이템", "IconFire" },
		{ "방패", "RankTop" },
		{ "큐시트", "IconCheck" },
		{ "R$", "RankThrone" },
		{ "입장", "IconStar" },
		{ "다시", "IconCheck" },
	} :: { { string } },
	-- HUD 카운트다운 게이지 (서버가 ReplicatedStorage Attribute로 시각을 알림, workspace:GetServerTimeNow 기준)
	Gauges = {
		SigEndsAt = "SigTurnEndsAt",
		SigDuration = "SigTurnDuration",
		FeverEndsAt = "FeverEndsAt", -- 텐션 폭발(피버) 시그 턴 동안만 값이 있음
		FeverDuration = "FeverDuration",
	},
	-- 입장 채널 카드 엠블럼 (혼성 / 남성 / 여성)
	ChannelEmblems = { Mixed = "RankThrone", Male = "IconPhysique", Female = "RankTop" } :: { [string]: string },
}

function Config.PhysiqueTierImage(total: number): string
	for _, t in Config.UIKitMap.PhysiqueTiers do
		if total >= t.MinLevel then
			return t.Image
		end
	end
	return "TierIntern"
end

-- 설정 모달 (클라이언트 전용, LocalPlayer Attribute)
Config.Settings = {
	Rows = {
		{ Attribute = "SettingMusic", Label = "배경 음악", Icon = "IconStar" },
		{ Attribute = "SettingSfx", Label = "효과음", Icon = "IconSiren" },
		{ Attribute = "SettingShake", Label = "카메라 흔들림", Icon = "Camera" },
	} :: { { Attribute: string, Label: string, Icon: string } },
}

-- 무대 양옆 리더보드 (사용자 모델: ServerStorage/UserAssets, 원래 스크립트는 전부 제거하고 우리 데이터로 채움)
-- ============================================================
-- ㄷ자 3면 벽 순위판 (2026-12-16)
--  - 가운데 벽: 별풍선 후원 순위 = ExcelBoard를 벽 크기로 키운다 (ExcelBoardService)
--  - 왼쪽 벽: 직급 서열표 (대표 > 부대표 > … > 사원 > 인턴, 지금 그 직급인 사람) (WallBoardService)
--  - 오른쪽 벽: 방송 참여 순위 (접속 시간) (WallBoardService)
-- 벽 그림(SigScreens, 기본 무대 그림 / 시그 때 랜덤 배경)은 순위판 둘레로 보인다. 순위판은 서버 SurfaceGui(ZOffset 20)라 그림 위에 뜬다.
-- ============================================================

Config.WallBoards = {
	-- (2026-12-17) 가운데는 예전(60 x 25)의 2/3, 좌우는 예전(벽의 0.7 x 0.74)의 절반. 글씨가 흐려지지 않게 PixelsPerStud는 그만큼 올린다
	ExcelSize = Vector3.new(40, 50 / 3, 1), -- 가운데 벽 ExcelBoard 크기 (가운데 벽 88 x 36)
	ExcelCenterY = 21, -- 바닥 쪽은 BJ들에게 가리니 위로 올린다
	ExcelPixelsPerStud = 24,
	-- 좌우 벽 순위판: 벽(SigScreenLeft/Right) 안에서 차지하는 비율
	SideWidthScale = 0.35,
	SideHeightScale = 0.37,
	SideCenterYScale = 0.42, -- 위에서부터 (0.5 = 정가운데)
	SidePixelsPerStud = 28,
	RefreshSeconds = 2,
	TierTitle = "직급 서열표",
	PlaytimeTitle = "방송 참여 순위",
	PlaytimeRows = 10,
	PanelColor = Color3.fromRGB(24, 8, 36),
	PanelTransparency = 0.12,
	AccentColor = Color3.fromRGB(255, 210, 90),
	ThroneTitle = "대표", -- 직급 서열표 맨 위 (대표석 주인)
}

Config.Leaderboards = {
	RefreshSeconds = 5,
	-- (2026-12-16) 무대 양옆 스탠드 보드 2종은 세우지 않는다: 별풍선 후원 순위는 가운데 벽(ExcelBoard 확대),
	-- 방송 참여 순위는 오른쪽 벽(WallBoardService)으로 옮겼다. true로 바꾸면 예전 스탠드가 다시 선다.
	ShowStands = false,
	FaceToward = Vector3.new(0, 6, 56), -- 보드 화면이 바라보는 지점 (관객석 쪽)
	Boards = {
		{ Model = "ActiveBoards", Screen = "Screen", Kind = "Balloons", Title = "별풍선 후원 순위", Position = Vector3.new(-37, 0, 22) },
		{ Model = "TimePlayedLeaderboard", Screen = "ScoreBlock", Kind = "Playtime", Title = "방송 참여 순위", Position = Vector3.new(37, 0, 22) },
	} :: { { Model: string, Screen: string, Kind: string, Title: string, Position: Vector3 } },
}

return Config
