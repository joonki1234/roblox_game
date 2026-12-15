--!strict
-- src/server/StageThemeService.luau
-- 5면 LED 무대 테마 (서버 권위).
--  - 지금 어떤 테마(Default / Common / Rare / Epic / Mythic)로 무대를 칠할지 서버가 정하고,
--    ReplicatedStorage Attribute(Config.StageThemes.Attributes)로 모든 클라이언트에 알린다(늦게 들어온 플레이어도 동기화).
--  - 실제 LED 색·패턴·점멸 속도·스포트라이트·Bloom 애니메이션은 클라이언트 StudioLEDController가 이 값을 보고 재생한다.
--  - 좌우 대형 스크린(LeftLEDWall/RightLEDWall)의 퍼포머 닉네임·시그 이름·등급 배너 글자는 StudioScreenService로 바꾼다.
-- SigTurnService가 시그 턴마다 BeginSig/SetGrade/SetHype/EndSig를 부른다.
-- (3단계) SigTurnService가 장착 시그의 등급·이름·ThemeBoost(희귀 시그일수록 더 화려한 LED)를 BeginSig에 넘긴다.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local StudioScreenService = require(script.Parent.StudioScreenService)

local StageThemeService = {}

local Attrs = Config.StageThemes.Attributes
local DEFAULT = Config.StageThemes.DefaultTheme

local started = false
local seq = 0
local currentGrade = DEFAULT
local currentSigName = ""
local active = false -- 시그 테마 재생 중
local previewToken = 0 -- Studio 미리보기가 실제 시그 턴과 겹치지 않게 하는 토큰

local function isGrade(grade: string): boolean
	return table.find(Config.StageThemes.GradeOrder, grade) ~= nil
end

local function publish(grade: string, performerName: string, sigName: string)
	ReplicatedStorage:SetAttribute(Attrs.Grade, grade)
	ReplicatedStorage:SetAttribute(Attrs.Performer, performerName)
	ReplicatedStorage:SetAttribute(Attrs.SigName, sigName)
	-- Seq는 마지막에 올려 클라이언트가 나머지 값을 한 번에 읽게 한다.
	seq += 1
	ReplicatedStorage:SetAttribute(Attrs.Seq, seq)
end

-- 시그 이름이 없으면(3단계 전) 등급 기본 이름을 쓴다.
local function resolveSigName(grade: string, sigName: string?): string
	if sigName and sigName ~= "" then
		return sigName
	end
	local theme = Config.StageThemes.Themes[grade]
	return if theme then theme.DefaultSigName else ""
end

-- ============================================================
-- Public API
-- ============================================================

function StageThemeService.Init()
	if started then
		return
	end
	started = true
	ReplicatedStorage:SetAttribute(Attrs.Hype, 0)
	ReplicatedStorage:SetAttribute(Attrs.Boost, 1)
	publish(DEFAULT, "", "")

	-- Studio(F5) 전용 테마 미리보기: 채팅 "!theme Mythic"
	if RunService:IsStudio() then
		local command = Config.StageThemes.StudioPreviewCommand
		local function hook(player: Player)
			player.Chatted:Connect(function(message: string)
				local head, arg = string.match(message, "^(%S+)%s+(%S+)")
				if head ~= command or not arg then
					return
				end
				local grade = string.upper(string.sub(arg, 1, 1)) .. string.lower(string.sub(arg, 2))
				if not isGrade(grade) or active then
					return
				end
				previewToken += 1
				local token = previewToken
				local perk = Config.SigPerks[grade]
				StageThemeService.BeginSig(player.DisplayName .. " (미리보기)", grade, nil, if perk then perk.ThemeBoost else 1)
				task.delay(Config.StageThemes.StudioPreviewSeconds, function()
					if token == previewToken and active then
						StageThemeService.EndSig()
					end
				end)
			end)
		end
		Players.PlayerAdded:Connect(hook)
		for _, player in Players:GetPlayers() do
			hook(player)
		end
	end
end

-- 시그 발동: 등급 테마로 무대 전체를 바꾸고 좌우 스크린을 시그 화면으로 전환한다.
-- boost = 장착 시그 등급 ThemeBoost (1 = 기본, 클수록 패턴·이퀄라이저·빔·리액션이 화려해진다)
-- sigTheme = 시그 전용 LED 색·패턴 (SigCatalog ThemeColor/ThemeColor2/LedPattern). 없으면 등급 테마 그대로.
function StageThemeService.BeginSig(
	performerName: string,
	grade: string,
	sigName: string?,
	boost: number?,
	sigTheme: { Primary: Color3?, Secondary: Color3?, Pattern: string? }?
)
	if not isGrade(grade) then
		warn(("[StageThemeService] 알 수 없는 시그 등급 %s -> Common으로 재생"):format(tostring(grade)))
		grade = "Common"
	end
	previewToken += 1 -- 진행 중인 미리보기 종료 예약을 무효화
	active = true
	currentGrade = grade
	currentSigName = resolveSigName(grade, sigName)
	ReplicatedStorage:SetAttribute(Attrs.Hype, 0)
	ReplicatedStorage:SetAttribute(Attrs.Boost, math.max(1, boost or 1))
	ReplicatedStorage:SetAttribute(Attrs.SigPrimary, if sigTheme then sigTheme.Primary else nil)
	ReplicatedStorage:SetAttribute(Attrs.SigSecondary, if sigTheme then sigTheme.Secondary else nil)
	ReplicatedStorage:SetAttribute(Attrs.SigPattern, if sigTheme then sigTheme.Pattern else nil)
	StudioScreenService.ShowSig(performerName, grade, currentSigName)
	publish(grade, performerName, currentSigName)
end

-- 로벅스 연출: seconds 동안 5면 LED 전체를 지정 색·패턴(기본 황금 Royal)으로 덮는다. 시그 테마 위에 잠깐 겹친다.
local flashSeq = 0
function StageThemeService.Flash(primary: Color3, secondary: Color3, pattern: string, seconds: number)
	local A = Config.Monetization.FlashAttributes
	ReplicatedStorage:SetAttribute(A.Primary, primary)
	ReplicatedStorage:SetAttribute(A.Secondary, secondary)
	ReplicatedStorage:SetAttribute(A.Pattern, pattern)
	ReplicatedStorage:SetAttribute(A.Until, seconds)
	flashSeq += 1
	ReplicatedStorage:SetAttribute(A.Seq, flashSeq)
end

-- 시그 도중 등급 테마를 바꾼다 (호응으로 달아오를 때). 같은 등급이면 무시.
function StageThemeService.SetGrade(grade: string)
	if not active or grade == currentGrade or not isGrade(grade) then
		return
	end
	currentGrade = grade
	StudioScreenService.SetSigGrade(grade, currentSigName)
	publish(grade, tostring(ReplicatedStorage:GetAttribute(Attrs.Performer) or ""), currentSigName)
end

-- 호응 점수. 클라이언트는 값이 오를 때마다 좌우 스크린에 리액션 이모지를 터뜨린다.
function StageThemeService.SetHype(hype: number)
	if active then
		ReplicatedStorage:SetAttribute(Attrs.Hype, hype)
	end
end

function StageThemeService.SetStatus(text: string)
	if active then
		StudioScreenService.SetSigStatus(text)
	end
end

-- 시그 종료: 기본 스튜디오 네온 루프로 복귀 (색은 클라이언트가 TransitionTime 동안 부드럽게 블렌드)
function StageThemeService.EndSig()
	if not active then
		return
	end
	active = false
	currentGrade = DEFAULT
	currentSigName = ""
	ReplicatedStorage:SetAttribute(Attrs.Boost, 1)
	ReplicatedStorage:SetAttribute(Attrs.SigPrimary, nil)
	ReplicatedStorage:SetAttribute(Attrs.SigSecondary, nil)
	ReplicatedStorage:SetAttribute(Attrs.SigPattern, nil)
	StudioScreenService.HideSig()
	publish(DEFAULT, "", "")
end

function StageThemeService.GetGrade(): string
	return currentGrade
end

function StageThemeService.IsActive(): boolean
	return active
end

-- 등급 순서 비교용 (Common=1 ... Mythic=4, 모르는 값=0)
function StageThemeService.GradeRank(grade: string): number
	return table.find(Config.StageThemes.GradeOrder, grade) or 0
end

return StageThemeService
