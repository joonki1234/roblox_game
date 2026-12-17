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
-- (2026-12-15) 일반(가챠) 시그는 최종 확정 11종만 남겼다. 아래 "(방송 HUD 단계)" 설명은 그 전 40종 시절 기록.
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
	SoundId: string, -- (서버가 채운 값은 SigAudioService.Get으로 읽는다. 카탈로그 값은 비워 둔다)
	AudioName: string?, -- 오디오 에셋 이름 (GetProductInfo Name과 맞춰 SoundId를 자동 매핑)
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
-- (2026-12-17) 시그마다 춤이 겹치지 않게 공식 댄스 이모트 6종 추가. 이모트 에셋(타입 61)을 받아 안의 Animation ID를 꺼내고,
-- economy API로 제작자 Roblox(Creator Id 1)·에셋 타입 24(Animation)를 확인했다. ("... Face" 이름도 몸 전체 + 표정 모션이다)
local ROBOT = anim(10714392151) -- Emote_Robot (이모트 3576721660)
local TWIRL = anim(10714293450) -- Twirl (이모트 3716633898)
local MONKEY = anim(10714388352) -- Monkey (이모트 3716636630)
local SIDE = anim(10714366910) -- Side to Side (이모트 3762641826)
local TOPROCK = anim(10714336041) -- Top Rock (이모트 3570535774)
local FANCY = anim(10714076981) -- Emote_FancyFeet (이모트 3934988903)

-- 시그 15종(일반 11 + 프리미엄 4)은 모두 서로 다른 춤을 쓴다. 남는 춤(DANCE3·MONKEY·ROBOT)은 새 시그용 예비.
SigCatalog.SpareDances = { DANCE3, MONKEY, ROBOT } :: { string }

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
		AudioName = t.AudioName,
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
	-- ===================== 최종 확정 시그 11종 (2026-12-15) =====================
	-- Balloons = 시그 가격(별풍선 개수). 시청자 AI의 시그 출격 후원은 정확히 이 개수다.
	-- AudioName = 오디오 에셋 이름. 서버 SigAudioService가 Config.SigAudio.AssetIds를 MarketplaceService:GetProductInfo로
	--   조회해 Name이 같은 시그에 rbxassetid를 붙인다. 재생 시간 = math.min(곡 길이, Config.SigAudio.MaxDuration = 20초).
	-- Duration = 오디오를 못 불러왔을 때만 쓰는 대체 재생 시간(초).

	-- Common
	sig({ Id = "sig_ringring", Name = "링링", AudioName = "링링", Rarity = "Common", Balloons = 100, Bpm = 120, Anim = DANCE1,
		Color = rgb(255, 120, 200), Color2 = rgb(255, 230, 245), Pattern = "Pulse",
		Announce = "링링 100개! {name}님 링링 가자~", Lines = { "링링 링링 ㅋㅋㅋ", "{name}님 링링 귀엽다" }, Desc = "가볍게 흔드는 입문 시그" }),
	sig({ Id = "sig_gotgam", Name = "곶감", AudioName = "곶감", Rarity = "Common", Balloons = 200, Bpm = 112, Anim = BABY,
		Color = rgb(255, 150, 50), Color2 = rgb(255, 225, 170), Pattern = "Wave",
		Announce = "곶감 200개! 달달하게 가 주세요", Lines = { "곶감 시그 달달하다 ㅋㅋ", "{name}님 곶감처럼 쫀득" }, Desc = "쫀득하고 달달한 시그" }),
	sig({ Id = "sig_take_l", Name = "L을 가져가", AudioName = "L을 가져가", Rarity = "Common", Balloons = 300, Bpm = 126, Anim = DANCE2, Speed = 1.1,
		Color = rgb(90, 220, 255), Color2 = rgb(255, 255, 255), Pattern = "Chase",
		Announce = "L을 가져가 300개! {name}님 출격", Lines = { "L을 가져가~ ㅋㅋㅋ", "{name}님 손가락 L 각" }, Desc = "손가락 L 포즈로 흔드는 시그" }),

	-- Rare
	sig({ Id = "sig_chanel", Name = "샤넬", AudioName = "샤넬", Rarity = "Rare", Balloons = 500, Bpm = 124, Anim = SWAN,
		Color = rgb(240, 240, 240), Color2 = rgb(30, 30, 30), Pattern = "Pulse",
		Announce = "샤넬 500개! 럭셔리하게 가자", Lines = { "샤넬 시그 고급지다", "{name}님 오늘 명품 그 자체" }, Desc = "우아하고 럭셔리한 시그" }),
	sig({ Id = "sig_jwejwe", Name = "줴줴이야", AudioName = "줴줴이야", Rarity = "Rare", Balloons = 800, Bpm = 130, Anim = FLOSS, Speed = 1.1,
		Color = rgb(255, 80, 140), Color2 = rgb(255, 220, 90), Pattern = "Chase",
		Announce = "줴줴이야 800개! 신나게 흔들어", Lines = { "줴줴이야~ ㅋㅋㅋ", "{name}님 텐션 미쳤다" }, Desc = "신나게 흔드는 중독 시그" }),
	sig({ Id = "sig_mochi", Name = "모찌송", AudioName = "모찌송", Rarity = "Rare", Balloons = 1000, Bpm = 118, Anim = DORKY, Speed = 1.05,
		Color = rgb(255, 200, 225), Color2 = rgb(200, 255, 230), Pattern = "Wave",
		Announce = "모찌송 1,000개! 말랑말랑 시그", Lines = { "모찌모찌 ㅎㅎ", "{name}님 말랑 귀여움" }, Desc = "말랑말랑 귀여운 시그" }),

	-- Epic
	sig({ Id = "sig_bad", Name = "BAD", AudioName = "BAD", Rarity = "Epic", Balloons = 1500, Bpm = 132, Anim = BREAK,
		Color = rgb(255, 40, 60), Color2 = rgb(20, 20, 30), Pattern = "Strobe",
		Announce = "BAD 1,500개!! {name}님 무대 장악", Lines = { "BAD 시그 떴다!!", "{name}님 카리스마 폭발" }, Desc = "강렬한 카리스마 시그" }),
	sig({ Id = "sig_parapara", Name = "파라파라", AudioName = "파라파라", Rarity = "Epic", Balloons = 2000, Bpm = 150, Anim = LINE, Speed = 1.2,
		Color = rgb(120, 255, 120), Color2 = rgb(255, 80, 220), Pattern = "Chase",
		Announce = "파라파라 2,000개!! 팔 돌려!", Lines = { "파라파라 손동작 ㅋㅋㅋ", "{name}님 팔이 안 보여" }, Desc = "팔을 휘휘 돌리는 파라파라 시그" }),
	sig({ Id = "sig_terminal_remix", Name = "터미널 리믹스", AudioName = "터미널 리믹스", Rarity = "Epic", Balloons = 2500, Bpm = 140, Anim = AIR, Speed = 1.1,
		Color = rgb(60, 200, 255), Color2 = rgb(160, 60, 255), Pattern = "Strobe",
		Announce = "터미널 리믹스 2,500개!! 비트 올려!", Lines = { "터미널 리믹스 미쳤다!!", "{name}님 비트 탄다" }, Desc = "강한 비트의 리믹스 시그" }),

	-- Mythic
	sig({ Id = "sig_worst_gen", Name = "최악의 세대 THE", AudioName = "최악의 세대 THE", Rarity = "Mythic", Balloons = 3500, Bpm = 136, Anim = HYPE,
		Color = rgb(180, 40, 255), Color2 = rgb(255, 210, 60), Pattern = "Rainbow",
		Announce = "최악의 세대 THE 3,500개!!! 전원 기립!!", Lines = { "최악의 세대 떴다!!!", "{name}님 신화 등극" }, Desc = "스튜디오를 뒤집는 신화 시그" }),
	sig({ Id = "sig_flatfish", Name = "물만난 광어", AudioName = "물만난 광어", Rarity = "Mythic", Balloons = 5000, Bpm = 140, Anim = DOLPHIN, Speed = 1.1,
		Color = rgb(40, 200, 255), Color2 = rgb(255, 255, 255), Pattern = "Rainbow",
		Announce = "물만난 광어 5,000개!!! 무대가 바다가 된다!!", Lines = { "물만난 광어 ㅋㅋㅋ 퍼덕퍼덕", "{name}님 오늘 물 만났다" }, Desc = "최고가 신화 시그, 무대를 휩쓰는 웨이브" }),

	-- ===================== Premium (로벅스 전용, 가챠 제외) =====================
	-- 등급 표기는 Mythic(신화) 테이블을 그대로 쓰되 Premium = true. 전용 "Royal" 5면 LED 패턴 + 콤보 댄스 + 후원·기여도 보너스
	-- (Config.Monetization.PremiumSig). 곡은 Config.Audio.SigMusic.Premium.
	sig({ Id = "sig_royal_diamond", Name = "로열 다이아몬드", Rarity = "Mythic", Premium = true, Balloons = 120000, Bpm = 128, Anim = FANCY, Speed = 1.05,
		Combo = { HYPE, FLOSS, AIR, BREAK }, ComboSeconds = 3.2, Duration = 18,
		Color = rgb(120, 230, 255), Color2 = rgb(255, 255, 255), Pattern = "Royal", Vfx = "PremiumRoyal",
		Announce = "로열 다이아몬드!!! 다이아가 쏟아진다!!", Lines = { "다이아 시그 실화냐!!!", "{name}님 다이아 수저 인증" }, Desc = "로벅스 전용 · 다이아 빛 5면 LED와 4단 콤보 댄스" }),
	sig({ Id = "sig_golden_emperor", Name = "황금 황제", Rarity = "Mythic", Premium = true, Balloons = 150000, Bpm = 110, Anim = TOPROCK, Speed = 1,
		Combo = { SWAN, HYPE, DOLPHIN, LINE }, ComboSeconds = 3.6, Duration = 18,
		Color = rgb(255, 200, 50), Color2 = rgb(255, 245, 210), Pattern = "Royal", Vfx = "PremiumRoyal",
		Announce = "황금 황제 즉위!!! 전원 무릎 꿇어!!", Lines = { "황제 폐하 납시오!!!", "{name} 황제 만세!!" }, Desc = "로벅스 전용 · 황금 5면 LED와 황제 콤보 댄스" }),
	sig({ Id = "sig_neon_galaxy", Name = "네온 갤럭시 퀸", Rarity = "Mythic", Premium = true, Balloons = 130000, Bpm = 132, Anim = TWIRL, Speed = 1.1,
		Combo = { AIR, DOLPHIN, FLOSS, HYPE }, ComboSeconds = 3.0, Duration = 18,
		Color = rgb(170, 80, 255), Color2 = rgb(80, 220, 255), Pattern = "Royal", Vfx = "PremiumRoyal",
		Announce = "네온 갤럭시 퀸 강림!!! 은하가 춤춘다!!", Lines = { "갤럭시 퀸 등장!!!", "{name}님 우주 최강 비주얼" }, Desc = "로벅스 전용 · 은하 5면 LED와 갤럭시 콤보 댄스" }),
	sig({ Id = "sig_ceo_finale", Name = "대표님 그랜드 피날레", Rarity = "Mythic", Premium = true, Balloons = 200000, Bpm = 140, Anim = SIDE, Speed = 1.1,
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
