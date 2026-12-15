--!strict
-- src/shared/SigCatalog.luau
-- 시그 카탈로그 (docs/spec.md 4.2 SigConfig 규격). 서버 가챠·장착과 클라이언트 UI·댄스 모션이 같은 표를 읽는다.
--
-- 댄스 애니메이션 ID 출처 (2026-12-15 확인)
--  - 모두 Roblox 공식 계정(Creator Id 1)이 올린 Animation 에셋이라 어떤 게임에서든 재생할 수 있다.
--  - Common: Roblox 기본 R15 Animate 스크립트의 /e dance 모션 (R15Dance1A / 2A / 3A)
--  - Rare~Mythic: Roblox 카탈로그 공식 댄스 이모트(Floss, Line, Dorky, Break, Air, Dolphin, Hype, Swan, Baby)
--    이모트 에셋 안에 든 Animation ID를 꺼내 economy API로 제작자(Roblox)와 에셋 타입(24 = Animation)을 확인했다.
--  - 재생에 실패하면 클라이언트 SigDanceController가 FallbackAnimationId(기본 R15 댄스)로, R6 캐릭터면 R6 기본 댄스로 바꾼다.
-- SoundId가 ""이면 Config.Audio.SigMusic의 등급별 곡을 쓴다.
--
-- (방송 HUD 단계) 엑셀 방송 인기 시그 콘셉트 28종 추가 (총 40종).
--  - 시그 이름은 방송 밈/곡 제목을 "텍스트 라벨"로만 쓴다. 실제 곡 음원은 넣지 않는다(저작권). 곡은 Config.Audio.SigMusic의 라이선스 음원.
--  - Balloons = 시그 개수(엑셀 방송의 "N개 시그"). 시그 턴 시작 시 시청자 AI가 이 개수만큼 후원한다(등급·댄스 레벨 배율 적용).
--  - ThemeColor/ThemeColor2/LedPattern = 시그 전용 5면 LED 테마 색·패턴 (StageThemeService -> StudioLEDController)
--  - CardImage = 시그 카드 이미지 슬롯. 비어 있으면 Config.Assets.Images.SigCard[등급] 배경 + 네온 글자 카드로 그린다.
--  - Announce = 시그 발동 시 전광판·배너 후원 멘트
--  - 원래 요청 목록의 "코카인 댄스"는 Roblox 커뮤니티 규칙(약물 언급 금지)과 기획서 안전 가이드 때문에 "코코아 댄스"로 바꿨다.

export type SigDef = {
	Id: string,
	Name: string,
	Rarity: string, -- "Common" | "Rare" | "Epic" | "Mythic"
	MinBalloons: number, -- 발동 기준 별풍선 (지금은 시그 턴 로테이션이 자동 발동하므로 0)
	Balloons: number, -- 시그 개수 (시그 출격 시 시청자 AI 후원 기준)
	Duration: number, -- 시그 턴 길이(초)
	Bpm: number, -- 비트 동기화용 (CameraDirector 컷·FOV 펌핑, LED 펄스)
	AnimationId: string,
	FallbackAnimationId: string,
	AnimationSpeed: number,
	SoundId: string,
	VfxPreset: string,
	ThemeColor: Color3?,
	ThemeColor2: Color3?,
	LedPattern: string?, -- "Wave" | "Pulse" | "Chase" | "Strobe" | "Rainbow" (없으면 등급 테마 패턴)
	CardImage: string, -- 시그 카드 이미지 슬롯 ("" = 등급 카드 배경)
	Announce: string, -- 시그 발동 배너 멘트 ({name} = 퍼포머)
	ChatLines: { string }, -- 시그 출격 시 시청자 후원 멘트에 섞어 쓰는 문구 ({name} = 퍼포머)
	Description: string,
	Premium: boolean, -- 로벅스 전용 프리미엄 시그 (가챠·코인으로 얻을 수 없음, Config.Monetization 상품으로만 지급)
	Combo: { string }?, -- 프리미엄 전용 콤보 댄스: ComboSeconds마다 다음 동작으로 이어 춘다
	ComboSeconds: number?,
}

local SigCatalog = {}

local function anim(id: number): string
	return "rbxassetid://" .. tostring(id)
end

-- Roblox 공식(Creator Id 1) 댄스 애니메이션
local DANCE1 = anim(507771019) -- R15Dance1A
local DANCE2 = anim(507776043) -- R15Dance2A
local DANCE3 = anim(507777268) -- R15Dance3A
local BABY = anim(10713983178) -- Emote_BabyDance
local FLOSS = anim(10714340543) -- Floss Dance
local DORKY = anim(10714069471) -- Emote_DorkyDance
local LINE = anim(10714383856) -- Line Dance
local BREAK = anim(10714003221) -- Emote_BreakDance
local AIR = anim(10713957138) -- Emote_AirDance
local DOLPHIN = anim(10714068222) -- Emote_DolphinDance
local HYPE = anim(10714369624) -- Hype Dance
local SWAN = anim(10714352930) -- Swan Dance

local DEFAULTS = {
	Common = { Duration = 12, Vfx = "CommonPulse", Fallback = DANCE1 },
	Rare = { Duration = 13, Vfx = "RareNeon", Fallback = DANCE2 },
	Epic = { Duration = 14, Vfx = "EpicBurst", Fallback = DANCE3 },
	Mythic = { Duration = 16, Vfx = "MythicTakeover", Fallback = DANCE3 },
}

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

-- 시그 정의 헬퍼: 빠진 필드는 등급 기본값으로 채운다.
local function sig(t: any): SigDef
	local d = DEFAULTS[t.Rarity] or DEFAULTS.Common
	return {
		Id = t.Id,
		Name = t.Name,
		Rarity = t.Rarity,
		MinBalloons = 0,
		Balloons = t.Balloons,
		Duration = t.Duration or d.Duration,
		Bpm = t.Bpm or 120,
		AnimationId = t.Anim,
		FallbackAnimationId = d.Fallback,
		AnimationSpeed = t.Speed or 1,
		SoundId = "",
		VfxPreset = t.Vfx or d.Vfx,
		ThemeColor = t.Color,
		ThemeColor2 = t.Color2,
		LedPattern = t.Pattern,
		CardImage = t.Card or "",
		Announce = t.Announce or "{name}님 [" .. t.Name .. "] 시그 출격!",
		ChatLines = t.Lines or {},
		Description = t.Desc or "",
		Premium = t.Premium == true,
		Combo = t.Combo,
		ComboSeconds = t.ComboSeconds,
	}
end

-- Roblox 기본 댄스 (R15 Animate /e dance, dance2, dance3) + R6 기본 댄스
SigCatalog.DefaultDances = {
	R15 = { DANCE1, DANCE2, DANCE3 } :: { string },
	R6 = anim(182435998),
}

SigCatalog.List = {
	-- ===================== Common (100~500개급) =====================
	sig({ Id = "sig_office_groove", Name = "출근 그루브", Rarity = "Common", Balloons = 100, Bpm = 110, Anim = DANCE1,
		Lines = { "{name}님 출근 그루브 가자~", "출근 도장 시그 찍고 가세요!" }, Desc = "가볍게 몸 푸는 기본 시그" }),
	sig({ Id = "sig_coffee_step", Name = "아아 커피 스텝", Rarity = "Common", Balloons = 120, Bpm = 115, Anim = DANCE2,
		Lines = { "아아 한 잔에 스텝 밟는 {name}님 ㅋㅋ", "커피 스텝 보고 잠 깼다" }, Desc = "아이스 아메리카노 충전 스텝" }),
	sig({ Id = "sig_report_bounce", Name = "결재 바운스", Rarity = "Common", Balloons = 150, Bpm = 120, Anim = DANCE3,
		Lines = { "결재 올라갑니다~ 바운스!", "{name}님 결재 바운스 승인!" }, Desc = "결재 도장 박자에 맞춘 바운스" }),
	sig({ Id = "sig_intern_baby", Name = "인턴 베이비 댄스", Rarity = "Common", Balloons = 200, Bpm = 105, Anim = BABY,
		Lines = { "인턴 {name}님 귀엽다 ㅋㅋㅋ", "베이비 댄스 무엇 ㅋㅋㅋ" }, Desc = "신입의 풋풋한 재롱 시그" }),
	sig({ Id = "sig_zerotwo", Name = "제로투", Rarity = "Common", Balloons = 222, Bpm = 128, Anim = DANCE2, Speed = 1.15,
		Color = rgb(255, 90, 140), Color2 = rgb(255, 220, 230), Pattern = "Pulse",
		Announce = "제로투 222개! {name}님 손뼉 준비~", Lines = { "제로투 박수 짝짝 ㅋㅋㅋ", "{name}님 제로투 각도 미쳤다" }, Desc = "박수 치며 좌우로 흔드는 국민 시그" }),
	sig({ Id = "sig_cocoa", Name = "코코아 댄스", Rarity = "Common", Balloons = 300, Bpm = 124, Anim = DANCE3, Speed = 1.1,
		Color = rgb(170, 100, 60), Color2 = rgb(255, 210, 150), Pattern = "Wave",
		Announce = "코코아 댄스 300개! 달달하게 가 주세요", Lines = { "코코아 댄스 중독성 ㅋㅋ", "{name}님 웨이브 달달하다" }, Desc = "달콤한 코코아처럼 녹아내리는 웨이브" }),
	sig({ Id = "sig_maratang", Name = "마라탕후루", Rarity = "Common", Balloons = 333, Bpm = 130, Anim = BABY, Speed = 1.1,
		Color = rgb(255, 60, 40), Color2 = rgb(255, 200, 60), Pattern = "Pulse",
		Announce = "마라탕후루 333개! 맵달 시그 가자", Lines = { "마라탕 먹고 탕후루 ㅋㅋㅋ", "{name}님 맵달 텐션 최고" }, Desc = "맵고 달달한 챌린지 시그" }),
	sig({ Id = "sig_tiramisu", Name = "티라미수 케익", Rarity = "Common", Balloons = 250, Bpm = 112, Anim = DANCE1,
		Color = rgb(200, 150, 100), Color2 = rgb(255, 240, 220), Pattern = "Wave",
		Announce = "티라미수 케익 250개 도착~", Lines = { "티라미수 한 입 하실래요?", "{name}님 오늘 케익처럼 달다" }, Desc = "부드럽게 흔드는 디저트 시그" }),
	sig({ Id = "sig_bbikki", Name = "삐끼삐끼", Rarity = "Common", Balloons = 444, Bpm = 132, Anim = DANCE2, Speed = 1.2,
		Color = rgb(60, 220, 255), Color2 = rgb(255, 255, 255), Pattern = "Chase",
		Announce = "삐끼삐끼 444개! 응원단 출동", Lines = { "삐끼삐끼 삐끼삐끼 ㅋㅋㅋ", "{name}님 응원 각 나왔다" }, Desc = "응원단장처럼 팔을 흔드는 시그" }),
	sig({ Id = "sig_newcar", Name = "오빠차 뽑았다", Rarity = "Common", Balloons = 500, Bpm = 120, Anim = DORKY,
		Color = rgb(255, 210, 60), Color2 = rgb(60, 60, 70), Pattern = "Chase",
		Announce = "오빠차 뽑았다 500개! 드라이브 가자", Lines = { "오빠차 출고 축하드려요 ㅋㅋ", "{name}님 핸들 꺾는 각 봐" }, Desc = "새 차 뽑은 기념 드라이브 시그" }),
	sig({ Id = "sig_cottoncandy", Name = "솜사탕", Rarity = "Common", Balloons = 150, Bpm = 100, Anim = BABY, Speed = 0.9,
		Color = rgb(255, 170, 220), Color2 = rgb(170, 220, 255), Pattern = "Wave",
		Announce = "솜사탕 150개~ 몽글몽글 시그", Lines = { "솜사탕처럼 몽글몽글 ㅎㅎ", "{name}님 귀여움 과다" }, Desc = "몽글몽글 귀여운 파스텔 시그" }),
	sig({ Id = "sig_anka", Name = "앙카 댄스", Rarity = "Common", Balloons = 365, Bpm = 126, Anim = DANCE3, Speed = 1.15,
		Color = rgb(120, 255, 160), Color2 = rgb(30, 60, 40), Pattern = "Pulse",
		Announce = "앙카 댄스 365개! 앙코르 가자", Lines = { "앙카 앙카 ㅋㅋㅋ", "{name}님 리듬감 실화?" }, Desc = "앙코르를 부르는 리듬 시그" }),

	-- ===================== Rare (1,000~3,000개급) =====================
	sig({ Id = "sig_neon_floss", Name = "네온 플로스", Rarity = "Rare", Balloons = 1000, Bpm = 124, Anim = FLOSS,
		Lines = { "{name}님 플로스 각 미쳤다!", "네온 플로스 가즈아!!" }, Desc = "네온 점멸에 맞춘 플로스" }),
	sig({ Id = "sig_overtime_dorky", Name = "야근 도키 댄스", Rarity = "Rare", Balloons = 1200, Bpm = 118, Anim = DORKY,
		Lines = { "야근 텐션 그대로 ㅋㅋㅋ", "{name}님 도키 댄스 중독성 미쳤다" }, Desc = "야근 끝의 해방감 댄스" }),
	sig({ Id = "sig_teamdinner_line", Name = "회식 라인댄스", Rarity = "Rare", Balloons = 1500, Bpm = 126, Anim = LINE,
		Lines = { "회식 2차 라인댄스 입장!", "{name}님 따라 다 같이 라인댄스!" }, Desc = "다 같이 줄 맞춰 추는 회식 댄스" }),
	sig({ Id = "sig_lalala", Name = "라라리라라 (4472)", Rarity = "Rare", Balloons = 4472, Bpm = 128, Anim = LINE, Speed = 1.1,
		Color = rgb(255, 70, 90), Color2 = rgb(80, 230, 255), Pattern = "Chase",
		Announce = "라라리라라 4,472개!! {name}님 무대로!", Lines = { "라라리라라~ 4472 떴다!!", "{name}님 이 시그 기다렸어요" }, Desc = "회전목마처럼 빙글빙글, 스테디셀러 레어 시그" }),
	sig({ Id = "sig_apt", Name = "아파트 (APT.)", Rarity = "Rare", Balloons = 2000, Bpm = 149, Anim = FLOSS, Speed = 1.15,
		Color = rgb(255, 60, 120), Color2 = rgb(255, 255, 255), Pattern = "Strobe",
		Announce = "아파트 2,000개! 아파트 아파트~", Lines = { "아파트 아파트 ㅋㅋㅋ", "{name}님 손 위로!!" }, Desc = "손뼉과 점프로 떼창하는 시그" }),
	sig({ Id = "sig_supernova", Name = "슈퍼노바", Rarity = "Rare", Balloons = 2500, Bpm = 120, Anim = AIR,
		Color = rgb(120, 80, 255), Color2 = rgb(230, 230, 255), Pattern = "Pulse",
		Announce = "슈퍼노바 2,500개! 무대가 폭발한다", Lines = { "슈퍼노바 터졌다!!", "{name}님 별처럼 빛나요" }, Desc = "별이 폭발하듯 퍼지는 시그" }),
	sig({ Id = "sig_magnetic", Name = "마그네틱", Rarity = "Rare", Balloons = 1500, Bpm = 130, Anim = DORKY, Speed = 1.1,
		Color = rgb(255, 120, 200), Color2 = rgb(120, 200, 255), Pattern = "Chase",
		Announce = "마그네틱 1,500개! 끌려 들어간다", Lines = { "자석처럼 끌린다 ㅋㅋ", "{name}님 매력 마그네틱" }, Desc = "자석처럼 끌어당기는 상큼 시그" }),
	sig({ Id = "sig_hangang_cat", Name = "한강 고양이", Rarity = "Rare", Balloons = 1200, Bpm = 108, Anim = BABY, Speed = 0.95,
		Color = rgb(255, 190, 90), Color2 = rgb(90, 150, 255), Pattern = "Wave",
		Announce = "한강 고양이 1,200개 냥~", Lines = { "냥냥 펀치 ㅋㅋㅋ", "{name}님 고양이 그 자체" }, Desc = "한강 노을 아래 고양이 시그" }),
	sig({ Id = "sig_sakuranbo", Name = "사쿠란보", Rarity = "Rare", Balloons = 1818, Bpm = 136, Anim = DANCE2, Speed = 1.2,
		Color = rgb(255, 80, 110), Color2 = rgb(255, 200, 220), Pattern = "Pulse",
		Announce = "사쿠란보 1,818개! 체리 시그 가자", Lines = { "사쿠란보~ 체리 터진다", "{name}님 깜찍 그 자체" }, Desc = "체리처럼 톡톡 튀는 시그" }),
	sig({ Id = "sig_tanghulu", Name = "탕후루 챌린지", Rarity = "Rare", Balloons = 1000, Bpm = 125, Anim = DANCE1, Speed = 1.15,
		Color = rgb(255, 50, 80), Color2 = rgb(255, 240, 180), Pattern = "Chase",
		Announce = "탕후루 챌린지 1,000개! 바삭하게", Lines = { "탕탕 후루후루 ㅋㅋ", "{name}님 챌린지 성공각" }, Desc = "바삭달콤 챌린지 시그" }),
	sig({ Id = "sig_yeobongbong", Name = "여봉봉", Rarity = "Rare", Balloons = 3000, Bpm = 116, Anim = SWAN, Speed = 1.1,
		Color = rgb(255, 130, 180), Color2 = rgb(255, 230, 120), Pattern = "Wave",
		Announce = "여봉봉 3,000개! 사랑둥이 출격", Lines = { "여봉봉~ 사랑해요 ㅋㅋ", "{name}님 애교 폭발" }, Desc = "하트 뿅뿅 애교 시그" }),

	-- ===================== Epic (5,000~10,000개급) =====================
	sig({ Id = "sig_fire_break", Name = "파이어 브레이크", Rarity = "Epic", Balloons = 5000, Bpm = 132, Anim = BREAK,
		Lines = { "{name}님 브레이크 댄스 무대 뒤집었다", "카메라 줌인!! 파이어 브레이크!" }, Desc = "바닥을 쓸어 버리는 브레이크 댄스" }),
	sig({ Id = "sig_air_control", Name = "에어 컨트롤", Rarity = "Epic", Balloons = 5500, Bpm = 128, Anim = AIR,
		Lines = { "공기를 지배하는 {name}님", "에어 컨트롤 각 나왔다!!" }, Desc = "허공을 장악하는 에어 댄스" }),
	sig({ Id = "sig_dolphin_wave", Name = "돌핀 웨이브", Rarity = "Epic", Balloons = 6000, Bpm = 130, Anim = DOLPHIN,
		Lines = { "돌핀 웨이브 ㅋㅋㅋ 이건 못 참지", "{name}님 웨이브에 스튜디오 출렁" }, Desc = "스튜디오를 출렁이게 하는 웨이브" }),
	sig({ Id = "sig_ferrari", Name = "페라리 시그", Rarity = "Epic", Balloons = 7777, Bpm = 138, Anim = BREAK, Speed = 1.1,
		Color = rgb(255, 30, 30), Color2 = rgb(255, 220, 40), Pattern = "Strobe",
		Announce = "페라리 시그 7,777개!! 엔진 부웅~", Lines = { "부릉부릉 페라리 출발!!", "{name}님 레드카펫 질주" }, Desc = "빨간 스포츠카처럼 질주하는 시그" }),
	sig({ Id = "sig_lambo", Name = "람보르기니", Rarity = "Epic", Balloons = 8888, Bpm = 140, Anim = AIR, Speed = 1.15,
		Color = rgb(255, 200, 0), Color2 = rgb(40, 255, 120), Pattern = "Chase",
		Announce = "람보르기니 8,888개!! 시동 걸어!", Lines = { "람보 시그 떴다 ㅋㅋㅋ", "{name}님 오늘 슈퍼카" }, Desc = "황금 슈퍼카 질주 시그" }),
	sig({ Id = "sig_vip_course", Name = "VIP 풀코스", Rarity = "Epic", Balloons = 10000, Bpm = 124, Anim = SWAN,
		Color = rgb(200, 160, 255), Color2 = rgb(255, 215, 120), Pattern = "Pulse",
		Announce = "VIP 풀코스 10,000개! 레드카펫 깔아!", Lines = { "VIP 입장하십니다~", "{name}님 풀코스 대접 받으세요" }, Desc = "레드카펫부터 앙코르까지 풀코스" }),
	sig({ Id = "sig_firework_1004", Name = "불꽃놀이 1004", Rarity = "Epic", Balloons = 5004, Bpm = 134, Anim = HYPE, Speed = 0.95,
		Color = rgb(255, 120, 40), Color2 = rgb(120, 180, 255), Pattern = "Strobe",
		Announce = "불꽃놀이 1004 시그! 하늘이 터진다", Lines = { "천사 불꽃 1004 ㅠㅠ 감동", "{name}님 무대 위로 불꽃 슝" }, Desc = "천사 숫자 1004를 수놓는 불꽃 시그" }),
	sig({ Id = "sig_angel", Name = "천사 강림", Rarity = "Epic", Balloons = 5555, Bpm = 110, Anim = SWAN, Speed = 0.95,
		Color = rgb(255, 255, 255), Color2 = rgb(150, 220, 255), Pattern = "Wave",
		Announce = "천사 강림 5,555개! 날개 펼쳐!", Lines = { "천사가 내려왔다 ㅠㅠ", "{name}님 후광 보여요" }, Desc = "하얀 날개를 펼치는 시그" }),
	sig({ Id = "sig_tornado", Name = "회오리 댄스", Rarity = "Epic", Balloons = 6666, Bpm = 142, Anim = BREAK, Speed = 1.2,
		Color = rgb(80, 255, 220), Color2 = rgb(150, 60, 255), Pattern = "Chase",
		Announce = "회오리 댄스 6,666개!! 돌아 돌아!", Lines = { "회오리 몰아친다 ㅋㅋㅋ", "{name}님 어지러워요 ㅋㅋ" }, Desc = "회오리처럼 도는 브레이크 시그" }),
	sig({ Id = "sig_golden_rain", Name = "황금비", Rarity = "Epic", Balloons = 9999, Bpm = 120, Anim = HYPE,
		Color = rgb(255, 210, 50), Color2 = rgb(255, 255, 200), Pattern = "Pulse",
		Announce = "황금비 9,999개!! 금가루가 쏟아진다", Lines = { "황금비 내린다 우산 접어!", "{name}님 오늘 금수저" }, Desc = "무대에 황금비가 쏟아지는 시그" }),

	-- ===================== Mythic (30,000~100,000개급) =====================
	sig({ Id = "sig_stage_hype", Name = "무대 장악 하이프", Rarity = "Mythic", Balloons = 30000, Bpm = 140, Anim = HYPE,
		Lines = { "{name}님 무대 장악 시그 떴다!!!", "신화 시그 실화냐 별풍 장전!!" }, Desc = "무대 전체를 집어삼키는 신화 시그" }),
	sig({ Id = "sig_ceo_swan", Name = "대표님의 백조", Rarity = "Mythic", Balloons = 40000, Bpm = 96, Anim = SWAN,
		Lines = { "우아함의 끝 {name}님의 백조", "백조 시그에 회사 주가 상승" }, Desc = "우아하게 회사를 접수하는 백조 시그" }),
	sig({ Id = "sig_chairman", Name = "회장님 행차 (10만개)", Rarity = "Mythic", Balloons = 100000, Bpm = 100, Anim = SWAN, Speed = 0.9,
		Color = rgb(255, 205, 60), Color2 = rgb(180, 20, 40), Pattern = "Rainbow",
		Announce = "회장님 행차!!! 10만개 시그!! 전원 기립!!", Lines = { "회장님 납시오!!!", "{name} 회장님 만세!! 10만개!!" }, Desc = "스튜디오 전원 기립, 10만개 레전드 시그" }),
	sig({ Id = "sig_space", Name = "우주 정복", Rarity = "Mythic", Balloons = 50000, Bpm = 128, Anim = AIR, Speed = 1.1,
		Color = rgb(60, 40, 255), Color2 = rgb(0, 255, 230), Pattern = "Rainbow",
		Announce = "우주 정복 50,000개!! 지구를 떠나라!", Lines = { "우주까지 별풍 쏜다!!", "{name}님 은하 정복" }, Desc = "은하를 가르는 신화 시그" }),
	sig({ Id = "sig_omega", Name = "오메가 풀시그", Rarity = "Mythic", Balloons = 77777, Bpm = 145, Anim = HYPE, Speed = 1.15,
		Color = rgb(255, 255, 255), Color2 = rgb(255, 40, 200), Pattern = "Strobe",
		Announce = "오메가 풀시그 77,777개!!! 끝까지 간다!!", Lines = { "오메가 풀시그 실화냐!!!", "{name}님 전설 등극" }, Desc = "모든 시그를 이어 추는 최종 시그" }),
	sig({ Id = "sig_blackhole", Name = "블랙홀 댄스", Rarity = "Mythic", Balloons = 30000, Bpm = 132, Anim = BREAK, Speed = 1.1,
		Color = rgb(120, 0, 255), Color2 = rgb(20, 0, 40), Pattern = "Chase",
		Announce = "블랙홀 댄스 30,000개!! 다 빨려 들어간다", Lines = { "블랙홀에 빨려 들어감 ㅋㅋ", "{name}님 중력 무시" }, Desc = "무대를 빨아들이는 암흑 시그" }),
	sig({ Id = "sig_goddragon", Name = "갓드래곤 강림", Rarity = "Mythic", Balloons = 88888, Bpm = 138, Anim = HYPE, Speed = 1.05,
		Color = rgb(255, 170, 20), Color2 = rgb(255, 40, 40), Pattern = "Rainbow",
		Announce = "갓드래곤 강림 88,888개!!! 용이 내려온다!!", Lines = { "용이다!!! 갓드래곤!!", "{name}님 용의 기운" }, Desc = "황금 용이 내려오는 최상위 신화 시그" }),

	-- ===================== Premium (로벅스 전용, 가챠 제외) =====================
	-- 등급 표기는 Mythic(신화) 테이블을 그대로 쓰되 Premium = true. 전용 "Royal" 5면 LED 패턴 + 콤보 댄스 + 후원·기여도 보너스
	-- (Config.Monetization.PremiumSig). 곡은 Config.Audio.SigMusic.Premium.
	sig({ Id = "sig_royal_diamond", Name = "로열 다이아몬드", Rarity = "Mythic", Premium = true, Balloons = 120000, Bpm = 128, Anim = HYPE, Speed = 1.05,
		Combo = { HYPE, FLOSS, AIR, BREAK }, ComboSeconds = 3.2, Duration = 18,
		Color = rgb(120, 230, 255), Color2 = rgb(255, 255, 255), Pattern = "Royal", Vfx = "PremiumRoyal",
		Announce = "로열 다이아몬드!!! 다이아가 쏟아진다!!", Lines = { "다이아 시그 실화냐!!!", "{name}님 다이아 수저 인증" }, Desc = "로벅스 전용 · 다이아 빛 5면 LED와 4단 콤보 댄스" }),
	sig({ Id = "sig_golden_emperor", Name = "황금 황제", Rarity = "Mythic", Premium = true, Balloons = 150000, Bpm = 110, Anim = SWAN, Speed = 1,
		Combo = { SWAN, HYPE, DOLPHIN, LINE }, ComboSeconds = 3.6, Duration = 18,
		Color = rgb(255, 200, 50), Color2 = rgb(255, 245, 210), Pattern = "Royal", Vfx = "PremiumRoyal",
		Announce = "황금 황제 즉위!!! 전원 무릎 꿇어!!", Lines = { "황제 폐하 납시오!!!", "{name} 황제 만세!!" }, Desc = "로벅스 전용 · 황금 5면 LED와 황제 콤보 댄스" }),
	sig({ Id = "sig_neon_galaxy", Name = "네온 갤럭시 퀸", Rarity = "Mythic", Premium = true, Balloons = 130000, Bpm = 132, Anim = AIR, Speed = 1.1,
		Combo = { AIR, DOLPHIN, FLOSS, HYPE }, ComboSeconds = 3.0, Duration = 18,
		Color = rgb(170, 80, 255), Color2 = rgb(80, 220, 255), Pattern = "Royal", Vfx = "PremiumRoyal",
		Announce = "네온 갤럭시 퀸 강림!!! 은하가 춤춘다!!", Lines = { "갤럭시 퀸 등장!!!", "{name}님 우주 최강 비주얼" }, Desc = "로벅스 전용 · 은하 5면 LED와 갤럭시 콤보 댄스" }),
	sig({ Id = "sig_ceo_finale", Name = "대표님 그랜드 피날레", Rarity = "Mythic", Premium = true, Balloons = 200000, Bpm = 140, Anim = HYPE, Speed = 1.1,
		Combo = { HYPE, BREAK, AIR, SWAN, FLOSS, DOLPHIN }, ComboSeconds = 2.8, Duration = 20,
		Color = rgb(255, 120, 200), Color2 = rgb(255, 205, 60), Pattern = "Royal", Vfx = "PremiumRoyal",
		Announce = "대표님 그랜드 피날레!!! 20만개!!! 스튜디오 폭발!!!", Lines = { "피날레다!!! 전원 기립!!!", "{name} 대표님 레전드 갱신!!" }, Desc = "로벅스 전용 최상위 · 풀 5면 LED 쇼와 6단 피날레 댄스" }),
} :: { SigDef }

local byId: { [string]: SigDef } = {}
local byRarity: { [string]: { SigDef } } = {}
local gachaByRarity: { [string]: { SigDef } } = {}
local premiumList: { SigDef } = {}
for _, def in SigCatalog.List do
	byId[def.Id] = def
	if def.Premium then
		table.insert(premiumList, def)
	else
		local g = gachaByRarity[def.Rarity]
		if not g then
			g = {}
			gachaByRarity[def.Rarity] = g
		end
		table.insert(g, def)
	end
	local list = byRarity[def.Rarity]
	if not list then
		list = {}
		byRarity[def.Rarity] = list
	end
	table.insert(list, def)
end

function SigCatalog.Get(id: string): SigDef?
	return byId[id]
end

function SigCatalog.ListByRarity(rarity: string): { SigDef }
	return byRarity[rarity] or {}
end

-- 가챠에서 나올 수 있는 시그 (로벅스 전용 프리미엄 제외)
function SigCatalog.ListGachaByRarity(rarity: string): { SigDef }
	return gachaByRarity[rarity] or {}
end

-- 로벅스 전용 프리미엄 시그 목록
function SigCatalog.ListPremium(): { SigDef }
	return premiumList
end

return SigCatalog
