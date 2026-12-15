--!strict
-- src/server/init.server.luau
-- 서버 진입점.
-- Step1: Workspace 기본 파트 자동 생성 + ExcelBoard 실시간 순위표
-- Step2: 좌석 점유 + 코인 경제 + 별풍선 후원 + 순위·직급 산정
--   (리팩터) 단일 MainBooth -> 스튜디오 무대(CenterThrone + 날개 테이블 + DanceFloor + 3면 스크린)
--   (리팩터) 유저 직접 후원 제거 -> 채팅 참여도·시그 턴 기반 시청자 AI 자동 후원
--   (리팩터) 5면 풀 LED 스튜디오 + 방송 카메라·크루·유리벽 통제실 + 1위 닉네임 "OO상사" 간판 + 시그 등급별 LED 테마
--   (현장 디테일) 눈부심 완화 + 전 좌석 책상 마이크·대표 마이크 제어 + 좌석 직급 명패 + 후원/시그 출격 사운드 연출
-- Step3: 시그 가챠(1회/10회)·인벤토리·대표 시그 장착 + 등급별 혜택(후원 배율·텐션 충전·LED 화려함·대표석 방어)
--        + 시그별 댄스 모션 + 댄스 EXP/콤보/리액션 보너스·댄스 Lv.1~50
-- 방송 HUD: 10석(01~05 왼쪽·06~10 오른쪽, 팀 없음) 좌석 번호 + 역할(시청자/플레이어)·채널·참가 대기(RoleService)
--        + 회차·타이머·시청자 수·큰손 순위·명예의 전당(BroadcastService) + 접속 보상(AttendanceService)
--        + 뽑기권 교환·응원 선물·네온 머리띠/오라 치장(ItemService) + 시그 40종(개수·전용 LED 색)
-- 로비 리뉴얼: 피지컬 강화(PhysiqueService, 남자 BJ 피지컬 / 여자 BJ 스타일 라인, DataStore 저장)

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
local SigGachaService = require(Server.SigGachaService)
local SigAudioService = require(Server.SigAudioService)
local DanceExpService = require(Server.DanceExpService)
local RoleService = require(Server.RoleService)
local BroadcastService = require(Server.BroadcastService)
local AttendanceService = require(Server.AttendanceService)
local ItemService = require(Server.ItemService)
local PhysiqueService = require(Server.PhysiqueService)
local LobbyAvatarService = require(Server.LobbyAvatarService)
local MonetizationService = require(Server.MonetizationService)
local LeaderboardService = require(Server.LeaderboardService)
local WallBoardService = require(Server.WallBoardService)
local RankSeatService = require(Server.RankSeatService)

local parts = WorldSetup.EnsureParts()

-- leaderstats(Balloons)를 만드는 ExcelBoardService를 먼저 초기화해야 EconomyService가 Coins를 덧붙일 수 있다.
local excelBoard = parts.ExcelBoard
if excelBoard then
	ExcelBoardService.Init(excelBoard)
else
	warn("[init.server] ExcelBoard 파트를 찾거나 생성하지 못해 리더보드를 초기화하지 않습니다.")
end

EconomyService.Init()
SigGachaService.Init() -- 장착 시그 혜택을 좌석·채팅·후원 서비스가 읽으므로 먼저 준비
SigAudioService.Init() -- 시그 11종 오디오 ID를 GetProductInfo 이름으로 매핑하고 곡 길이(최대 20초)를 잰다
SeatService.Init(parts)
RoleService.Init()
BroadcastService.Init()
AttendanceService.Init()
BroadcastService.SetAttendanceProvider(AttendanceService.GetInfo)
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
	DanceExpService.Init(danceFloor)
	SigTurnService.Init(danceFloor)
else
	warn("[init.server] DanceFloor 파트를 찾거나 생성하지 못해 시그 턴을 시작하지 않습니다.")
end

ItemService.Init()
PhysiqueService.Init() -- 로비 피지컬 강화 (R15 표준 바디 스케일 + DataStore 저장)
LobbyAvatarService.Init() -- 로비 쇼케이스 아바타 (서버에서 깨끗한 R15 모델 생성 -> ReplicatedStorage)
MonetizationService.Init() -- 로벅스 상품 (대표석 즉시 착석 · 프리미엄 시그 · FD 한정 치장), ProcessReceipt
LeaderboardService.Init() -- 접속 시간 집계 (무대 양옆 스탠드 보드는 Config.Leaderboards.ShowStands일 때만)
WallBoardService.Init() -- ㄷ자 벽 순위판: 왼쪽 직급 서열표 / 오른쪽 방송 참여 순위 (가운데 = ExcelBoard 별풍선 후원 순위)
RankSeatService.Init() -- 9차: 순위 역전 배너 + 서열 좌석(1위 대표석 → 부대표 → …) 즉시 교체

print("[init.server] 초기화 완료: LED 스튜디오 + 크루/통제실 + ExcelBoard + 회사 간판 + Economy + Seats + ChatHype + Donation + SigTurn + 무대 테마 + 책상 마이크·명패 + 시그 가챠·댄스 EXP + 역할/채널/참가 대기 + 방송 회차·큰손 + 접속 보상 + 교환·선물·치장 + 피지컬 강화")
