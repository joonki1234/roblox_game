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

export type SigDef = {
	Id: string,
	Name: string,
	Rarity: string, -- "Common" | "Rare" | "Epic" | "Mythic"
	MinBalloons: number, -- 발동 기준 별풍선 (지금은 시그 턴 로테이션이 자동 발동하므로 0)
	Duration: number, -- 시그 턴 길이(초)
	Bpm: number, -- 비트 동기화용 (4단계 카메라 펄스)
	AnimationId: string,
	FallbackAnimationId: string,
	AnimationSpeed: number,
	SoundId: string,
	VfxPreset: string,
	ChatLines: { string }, -- 시그 출격 시 시청자 후원 멘트에 섞어 쓰는 문구 ({name} = 퍼포머)
	Description: string,
}

local SigCatalog = {}

local function anim(id: number): string
	return "rbxassetid://" .. tostring(id)
end

-- Roblox 기본 댄스 (R15 Animate /e dance, dance2, dance3) + R6 기본 댄스
SigCatalog.DefaultDances = {
	R15 = { anim(507771019), anim(507776043), anim(507777268) } :: { string },
	R6 = anim(182435998),
}

SigCatalog.List = {
	-- ===================== Common =====================
	{
		Id = "sig_office_groove",
		Name = "출근 그루브",
		Rarity = "Common",
		MinBalloons = 0,
		Duration = 12,
		Bpm = 110,
		AnimationId = anim(507771019), -- R15Dance1A (Roblox)
		FallbackAnimationId = anim(507771019),
		AnimationSpeed = 1,
		SoundId = "",
		VfxPreset = "CommonPulse",
		ChatLines = { "{name}님 출근 그루브 가자~", "출근 도장 시그 찍고 가세요!" },
		Description = "가볍게 몸 푸는 기본 시그",
	},
	{
		Id = "sig_coffee_step",
		Name = "아아 커피 스텝",
		Rarity = "Common",
		MinBalloons = 0,
		Duration = 12,
		Bpm = 115,
		AnimationId = anim(507776043), -- R15Dance2A (Roblox)
		FallbackAnimationId = anim(507776043),
		AnimationSpeed = 1,
		SoundId = "",
		VfxPreset = "CommonPulse",
		ChatLines = { "아아 한 잔에 스텝 밟는 {name}님 ㅋㅋ", "커피 스텝 보고 잠 깼다" },
		Description = "아이스 아메리카노 충전 스텝",
	},
	{
		Id = "sig_report_bounce",
		Name = "결재 바운스",
		Rarity = "Common",
		MinBalloons = 0,
		Duration = 12,
		Bpm = 120,
		AnimationId = anim(507777268), -- R15Dance3A (Roblox)
		FallbackAnimationId = anim(507777268),
		AnimationSpeed = 1,
		SoundId = "",
		VfxPreset = "CommonPulse",
		ChatLines = { "결재 올라갑니다~ 바운스!", "{name}님 결재 바운스 승인!" },
		Description = "결재 도장 박자에 맞춘 바운스",
	},
	{
		Id = "sig_intern_baby",
		Name = "인턴 베이비 댄스",
		Rarity = "Common",
		MinBalloons = 0,
		Duration = 12,
		Bpm = 105,
		AnimationId = anim(10713983178), -- Emote_BabyDance (Roblox 이모트)
		FallbackAnimationId = anim(507771019),
		AnimationSpeed = 1,
		SoundId = "",
		VfxPreset = "CommonPulse",
		ChatLines = { "인턴 {name}님 귀엽다 ㅋㅋㅋ", "베이비 댄스 무엇 ㅋㅋㅋ" },
		Description = "신입의 풋풋한 재롱 시그",
	},

	-- ===================== Rare =====================
	{
		Id = "sig_neon_floss",
		Name = "네온 플로스",
		Rarity = "Rare",
		MinBalloons = 0,
		Duration = 13,
		Bpm = 124,
		AnimationId = anim(10714340543), -- Floss Dance (Roblox 이모트)
		FallbackAnimationId = anim(507776043),
		AnimationSpeed = 1,
		SoundId = "",
		VfxPreset = "RareNeon",
		ChatLines = { "{name}님 플로스 각 미쳤다!", "네온 플로스 가즈아!!" },
		Description = "네온 점멸에 맞춘 플로스",
	},
	{
		Id = "sig_overtime_dorky",
		Name = "야근 도키 댄스",
		Rarity = "Rare",
		MinBalloons = 0,
		Duration = 13,
		Bpm = 118,
		AnimationId = anim(10714069471), -- Emote_DorkyDance (Roblox 이모트)
		FallbackAnimationId = anim(507777268),
		AnimationSpeed = 1,
		SoundId = "",
		VfxPreset = "RareNeon",
		ChatLines = { "야근 텐션 그대로 ㅋㅋㅋ", "{name}님 도키 댄스 중독성 미쳤다" },
		Description = "야근 끝의 해방감 댄스",
	},
	{
		Id = "sig_teamdinner_line",
		Name = "회식 라인댄스",
		Rarity = "Rare",
		MinBalloons = 0,
		Duration = 13,
		Bpm = 126,
		AnimationId = anim(10714383856), -- Line Dance (Roblox 이모트)
		FallbackAnimationId = anim(507771019),
		AnimationSpeed = 1,
		SoundId = "",
		VfxPreset = "RareNeon",
		ChatLines = { "회식 2차 라인댄스 입장!", "{name}님 따라 다 같이 라인댄스!" },
		Description = "다 같이 줄 맞춰 추는 회식 댄스",
	},

	-- ===================== Epic =====================
	{
		Id = "sig_fire_break",
		Name = "파이어 브레이크",
		Rarity = "Epic",
		MinBalloons = 0,
		Duration = 14,
		Bpm = 132,
		AnimationId = anim(10714003221), -- Emote_BreakDance (Roblox 이모트)
		FallbackAnimationId = anim(507777268),
		AnimationSpeed = 1,
		SoundId = "",
		VfxPreset = "EpicBurst",
		ChatLines = { "{name}님 브레이크 댄스 무대 뒤집었다", "카메라 줌인!! 파이어 브레이크!" },
		Description = "바닥을 쓸어 버리는 브레이크 댄스",
	},
	{
		Id = "sig_air_control",
		Name = "에어 컨트롤",
		Rarity = "Epic",
		MinBalloons = 0,
		Duration = 14,
		Bpm = 128,
		AnimationId = anim(10713957138), -- Emote_AirDance (Roblox 이모트)
		FallbackAnimationId = anim(507776043),
		AnimationSpeed = 1,
		SoundId = "",
		VfxPreset = "EpicBurst",
		ChatLines = { "공기를 지배하는 {name}님", "에어 컨트롤 각 나왔다!!" },
		Description = "허공을 장악하는 에어 댄스",
	},
	{
		Id = "sig_dolphin_wave",
		Name = "돌핀 웨이브",
		Rarity = "Epic",
		MinBalloons = 0,
		Duration = 14,
		Bpm = 130,
		AnimationId = anim(10714068222), -- Emote_DolphinDance (Roblox 이모트)
		FallbackAnimationId = anim(507771019),
		AnimationSpeed = 1,
		SoundId = "",
		VfxPreset = "EpicBurst",
		ChatLines = { "돌핀 웨이브 ㅋㅋㅋ 이건 못 참지", "{name}님 웨이브에 스튜디오 출렁" },
		Description = "스튜디오를 출렁이게 하는 웨이브",
	},

	-- ===================== Mythic =====================
	{
		Id = "sig_stage_hype",
		Name = "무대 장악 하이프",
		Rarity = "Mythic",
		MinBalloons = 0,
		Duration = 16,
		Bpm = 140,
		AnimationId = anim(10714369624), -- Hype Dance (Roblox 이모트)
		FallbackAnimationId = anim(507777268),
		AnimationSpeed = 1,
		SoundId = "",
		VfxPreset = "MythicTakeover",
		ChatLines = { "{name}님 무대 장악 시그 떴다!!!", "신화 시그 실화냐 별풍 장전!!" },
		Description = "무대 전체를 집어삼키는 신화 시그",
	},
	{
		Id = "sig_ceo_swan",
		Name = "대표님의 백조",
		Rarity = "Mythic",
		MinBalloons = 0,
		Duration = 16,
		Bpm = 96,
		AnimationId = anim(10714352930), -- Swan Dance (Roblox 이모트)
		FallbackAnimationId = anim(507776043),
		AnimationSpeed = 1,
		SoundId = "",
		VfxPreset = "MythicTakeover",
		ChatLines = { "우아함의 끝 {name}님의 백조", "백조 시그에 회사 주가 상승" },
		Description = "우아하게 회사를 접수하는 백조 시그",
	},
} :: { SigDef }

local byId: { [string]: SigDef } = {}
local byRarity: { [string]: { SigDef } } = {}
for _, def in SigCatalog.List do
	byId[def.Id] = def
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

return SigCatalog
