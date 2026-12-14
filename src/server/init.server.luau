--!strict
-- src/server/init.server.luau
-- 서버 진입점.
-- Step1: Workspace 기본 파트 자동 생성 + ExcelBoard 실시간 순위표
-- Step2: 좌석 점유 + 코인 경제 + 별풍선 후원 + 순위·직급 산정
--   (리팩터) 단일 MainBooth -> 스튜디오 무대(CenterThrone + 날개 테이블 + DanceFloor + 3면 스크린)
--   (리팩터) 유저 직접 후원 제거 -> 채팅 참여도·시그 턴 기반 시청자 AI 자동 후원
--   (리팩터) 5면 풀 LED 스튜디오 + 방송 카메라·크루·유리벽 통제실 + 1위 닉네임 "OO상사" 간판 + 시그 등급별 LED 테마
--   (현장 디테일) 눈부심 완화 + 전 좌석 책상 마이크·대표 마이크 제어 + 좌석 직급 명패 + 후원/시그 출격 사운드 연출

local ServerScriptService = game:GetService("ServerScriptService")

local Server = ServerScriptService.Server
local WorldSetup = require(Server.WorldSetup)
local ExcelBoardService = require(Server.ExcelBoardService)
local EconomyService = require(Server.EconomyService)
local SeatService = require(Server.SeatService)
local ChatHypeService = require(Server.ChatHypeService)
local DonationService = require(Server.DonationService)
local StudioScreenService = require(Server.StudioScreenService)
local SigTurnService = require(Server.SigTurnService)
local StageThemeService = require(Server.StageThemeService)
local CompanyBrandService = require(Server.CompanyBrandService)
local StudioCrewSetup = require(Server.StudioCrewSetup)
local MicService = require(Server.MicService)
local SeatNameplateService = require(Server.SeatNameplateService)

local parts = WorldSetup.EnsureParts()

-- leaderstats(Balloons)를 만드는 ExcelBoardService를 먼저 초기화해야 EconomyService가 Coins를 덧붙일 수 있다.
local excelBoard = parts.ExcelBoard
if excelBoard then
	ExcelBoardService.Init(excelBoard)
else
	warn("[init.server] ExcelBoard 파트를 찾거나 생성하지 못해 리더보드를 초기화하지 않습니다.")
end

EconomyService.Init()
SeatService.Init(parts)
MicService.Init()
SeatNameplateService.Init()
StudioScreenService.Init(parts)
StageThemeService.Init()
CompanyBrandService.Init(parts)
StudioCrewSetup.Build()

ChatHypeService.Init()
ChatHypeService.TensionChanged:Connect(StudioScreenService.SetTension)
DonationService.Init()

local danceFloor = parts.DanceFloor
if danceFloor then
	SigTurnService.Init(danceFloor)
else
	warn("[init.server] DanceFloor 파트를 찾거나 생성하지 못해 시그 턴을 시작하지 않습니다.")
end

print("[init.server] 초기화 완료: LED 스튜디오 + 크루/통제실 + ExcelBoard + 회사 간판 + Economy + Seats + ChatHype + Donation + SigTurn + 무대 테마 + 책상 마이크·명패")
