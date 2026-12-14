--!strict
-- src/client/init.client.luau
-- 클라이언트 진입점.
--  - 서버 안내(Notify)를 기본 알림으로 표시
--  - StudioLEDController: 5면 LED 스튜디오 네온 루프 + 시그 등급별 테마 연출 재생
--  - StudioSoundController: 기본 클럽 BGM, 후원 덕킹·에어혼·빵빠레·전자음성, 시그 댄스 곡 크로스페이드
--  - DonationFeedUI: 후원 채팅 멘트 카드/배너, "앞으로 나가서 춤을 추세요!" 시그 출격 안내
--  - MicControlUI: 대표 전용 마이크 관리 패널, 음소거 알림
--  - SigGachaUI: 시그 뽑기(1회/10회)·보유 시그·대표 시그 장착 패널 (3단계)
--  - SigDanceController: 내 시그 턴에 장착 시그 전용 댄스 모션 재생 (3단계)
--  - DanceFxUI: 춤출 때 머리 위 +EXP/텐션/콤보/리액션 보너스 플로팅 텍스트, 댄스 레벨 HUD, 발밑 네온 오라 (3단계)
-- 퀵 채팅·CameraDirector는 이후 단계에서 추가한다.
--
-- 후원 -> 시그 출격 시퀀스 (DonationFx Kind="SigCall"):
--   0s  BGM 덕킹 + 에어혼/빵빠레
--   AnnounceDelay  전자음성 + 화면 중앙 후원 멘트, 퍼포머 화면/DanceFloor에 출격 안내
--   DanceCallSeconds  서버 SigTurn "Start" -> 시그 곡 크로스페이드 + 5면 LED 시그 테마(StudioLEDController)
--   SigTurn "End"  기본 클럽 BGM + 기본 LED 루프로 복귀

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local Remotes = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Remotes"))
local StudioLEDController = require(script:WaitForChild("StudioLEDController"))
local StudioSoundController = require(script:WaitForChild("StudioSoundController"))
local DonationFeedUI = require(script:WaitForChild("DonationFeedUI"))
local MicControlUI = require(script:WaitForChild("MicControlUI"))
local SigGachaUI = require(script:WaitForChild("SigGachaUI"))
local SigDanceController = require(script:WaitForChild("SigDanceController"))
local DanceFxUI = require(script:WaitForChild("DanceFxUI"))

local localPlayer = Players.LocalPlayer

StudioLEDController.Init()
StudioSoundController.Init()
DonationFeedUI.Init()
task.spawn(MicControlUI.Init) -- MicBoard 폴더를 기다리는 동안 다른 초기화를 막지 않는다
task.spawn(SigGachaUI.Init) -- RemoteFunction을 기다리는 동안 다른 초기화를 막지 않는다
SigDanceController.Init()
task.spawn(DanceFxUI.Init)

local notifyRemote = Remotes.GetEvent(Remotes.Names.Notify)
local donationRemote = Remotes.GetEvent(Remotes.Names.DonationFx)
local sigTurnRemote = Remotes.GetEvent(Remotes.Names.SigTurn)

notifyRemote.OnClientEvent:Connect(function(text: string)
	-- SetCore는 CoreScript 로딩 전에 실패할 수 있으므로 pcall로 감싼다.
	local ok = pcall(function()
		StarterGui:SetCore("SendNotification", {
			Title = "엑셀 직급전",
			Text = text,
			Duration = 3,
		})
	end)
	if not ok then
		print("[Notify] " .. text)
	end
end)

-- 시청자 AI 후원 연출
donationRemote.OnClientEvent:Connect(function(raw: any)
	if typeof(raw) ~= "table" then
		return
	end
	local fx = {
		Kind = tostring(raw.Kind or "Chat"),
		Performer = if typeof(raw.Performer) == "Instance" and raw.Performer:IsA("Player") then raw.Performer else nil,
		PerformerName = tostring(raw.PerformerName or ""),
		Viewer = tostring(raw.Viewer or "시청자"),
		Amount = tonumber(raw.Amount) or 0,
		Line = tostring(raw.Line or ""),
		Grade = if typeof(raw.Grade) == "string" then raw.Grade else nil,
		Big = raw.Big == true,
	}

	if not fx.Big then
		-- 작은 채팅 후원: 알림음 + 카드 (덕킹·전자음성 없음)
		StudioSoundController.PlayDing()
		DonationFeedUI.ShowDonation(fx)
		return
	end

	-- 큰 후원: 덕킹 + 에어혼/빵빠레 -> 전자음성 + 중앙 멘트
	StudioSoundController.PlayHorn()
	task.delay(Config.Audio.AnnounceDelay, function()
		StudioSoundController.Speak(fx.Line)
		DonationFeedUI.ShowDonation(fx)
	end)

	if fx.Kind == "SigCall" then
		local isMe = fx.Performer == localPlayer
		local seconds = math.max(0.5, Config.Audio.DanceCallSeconds - Config.Audio.AnnounceDelay)
		task.delay(Config.Audio.AnnounceDelay, function()
			DonationFeedUI.ShowDanceCall(fx.PerformerName, isMe, seconds)
		end)
	end
end)

-- 시그 턴: 시그 곡 + 플로어 안내 / 종료 시 기본 BGM 복귀
sigTurnRemote.OnClientEvent:Connect(function(phase: string, performer: Player?, info: any)
	local grade = if typeof(info) == "table" and typeof(info.Grade) == "string" then info.Grade else "Common"
	local name = if typeof(performer) == "Instance" then performer.DisplayName else ""
	SigDanceController.OnSigTurn(phase, performer, info)
	if phase == "Start" then
		StudioSoundController.StartSigMusic(grade)
		DonationFeedUI.OnSigStart(name)
	elseif phase == "End" then
		StudioSoundController.StopSigMusic()
		DonationFeedUI.HideDanceCall()
	end
end)
