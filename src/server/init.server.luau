--!strict
-- src/server/init.server.luau
-- 서버 진입점.
-- Step1: Workspace 기본 파트 자동 생성 + ExcelBoard 실시간 순위표
-- Step2: MainBooth 점유/스틸 + 코인 경제 + 별풍선 후원 + 순위·직급 산정

local ServerScriptService = game:GetService("ServerScriptService")

local WorldSetup = require(ServerScriptService.Server.WorldSetup)
local ExcelBoardService = require(ServerScriptService.Server.ExcelBoardService)
local EconomyService = require(ServerScriptService.Server.EconomyService)
local BoothService = require(ServerScriptService.Server.BoothService)
local DonationService = require(ServerScriptService.Server.DonationService)

local parts = WorldSetup.EnsureParts()

-- leaderstats(Balloons)를 만드는 ExcelBoardService를 먼저 초기화해야 EconomyService가 Coins를 덧붙일 수 있다.
local excelBoard = parts.ExcelBoard
if excelBoard then
	ExcelBoardService.Init(excelBoard)
else
	warn("[init.server] ExcelBoard 파트를 찾거나 생성하지 못해 리더보드를 초기화하지 않습니다.")
end

EconomyService.Init()

local mainBooth = parts.MainBooth
if mainBooth then
	BoothService.Init(mainBooth)
	DonationService.Init(mainBooth)
else
	warn("[init.server] MainBooth 파트를 찾거나 생성하지 못해 부스/후원 시스템을 초기화하지 않습니다.")
end

print("[init.server] Step2 초기화 완료: WorldSetup + ExcelBoard + Economy + Booth + Donation")
