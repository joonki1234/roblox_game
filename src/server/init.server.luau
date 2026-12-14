--!strict
-- src/server/init.server.luau
-- 서버 진입점. Step1: Workspace 기본 파트 자동 생성 + ExcelBoard 실시간 순위표만 담당한다.

local ServerScriptService = game:GetService("ServerScriptService")

local WorldSetup = require(ServerScriptService.Server.WorldSetup)
local ExcelBoardService = require(ServerScriptService.Server.ExcelBoardService)

local parts = WorldSetup.EnsureParts()

local excelBoard = parts.ExcelBoard
if excelBoard then
	ExcelBoardService.Init(excelBoard)
else
	warn("[init.server] ExcelBoard 파트를 찾거나 생성하지 못해 리더보드를 초기화하지 않습니다.")
end

print("[init.server] Step1 초기화 완료: WorldSetup + ExcelBoardService")
