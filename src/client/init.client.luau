--!strict
-- src/client/init.client.luau
-- 클라이언트 진입점.
--  화면 흐름 (ClientState): Loading(로딩) -> Attendance(접속 보상) -> Lobby(3D 로비) -> Broadcast(방송 HUD)
--   - 로비 [방송 입장 / 역할 선택]에서 채널(혼성/남자/여자)과 역할을 고른다.
--     시청자 -> 바로 방송 HUD(AUTO 카메라) / 플레이어(BJ) -> 좌석 배치도(RoleSelectUI) -> 착석 후 방송 HUD(내 시점)
--   - 방송 HUD [로비로]로 다시 로비, [역할 변경]으로 좌석 배치도
--  모듈
--  - StudioLEDController: 5면 LED 네온 루프 + 시그 등급/시그 전용 테마 + 채널 무드
--  - StudioSoundController: 클럽 BGM·로비 BGM, 후원 덕킹·에어혼·빵빠레·전자음성, 시그 곡 크로스페이드
--  - CameraDirector(+MultiCamView): AUTO 패닝·시그 비트 컷·고정 앵글·3분할 멀티캠 (카메라는 여기서만 제어)
--  - LoadingScreen / AttendanceUI / LobbyUI(+PhysiqueUI 피지컬 강화) / RoleSelectUI / BroadcastHUD(+BroadcastChat) / ShopUI / SigGachaUI
--  - 공통 테마: 럭셔리 퍼플(Config.UI 팔레트) + 공식 타이틀 "엑셀 직급전: 시그의 신"(Config.Game) · 기본 순위표(PlayerList) 숨김
--  - DonationFeedUI: 후원 멘트 카드/배너, 시그 출격 안내 · MicControlUI: 대표 마이크 관리
--  - SigDanceController: 내 시그 턴 댄스 모션 · DanceFxUI: +EXP/텐션 플로팅, 댄스 레벨 HUD, 무지개 머리띠
--
-- 후원 -> 시그 출격 시퀀스 (DonationFx Kind="SigCall"):
--   0s  BGM 덕킹 + 에어혼/빵빠레
--   AnnounceDelay  전자음성 + 화면 중앙 후원 멘트, 퍼포머 화면/DanceFloor에 출격 안내
--   DanceCallSeconds  서버 SigTurn "Start" -> 시그 곡 + 5면 LED 시그 테마 + AUTO 카메라 비트 추적 + HUD 시그 카드
--   SigTurn "End"  기본 클럽 BGM + 기본 LED 루프 + AUTO 아이들 패닝으로 복귀

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local Remotes = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Remotes"))
local ClientState = require(script:WaitForChild("ClientState"))
local StudioLEDController = require(script:WaitForChild("StudioLEDController"))
local StudioSoundController = require(script:WaitForChild("StudioSoundController"))
local CameraDirector = require(script:WaitForChild("CameraDirector"))
local LoadingScreen = require(script:WaitForChild("LoadingScreen"))
local AttendanceUI = require(script:WaitForChild("AttendanceUI"))
local SettingsUI = require(script:WaitForChild("SettingsUI"))
local LobbyUI = require(script:WaitForChild("LobbyUI"))
local RoleSelectUI = require(script:WaitForChild("RoleSelectUI"))
local BroadcastHUD = require(script:WaitForChild("BroadcastHUD"))
local ShopUI = require(script:WaitForChild("ShopUI"))
local DonationFeedUI = require(script:WaitForChild("DonationFeedUI"))
local MicControlUI = require(script:WaitForChild("MicControlUI"))
local SigGachaUI = require(script:WaitForChild("SigGachaUI"))
local SigDanceController = require(script:WaitForChild("SigDanceController"))
local SigScreenController = require(script:WaitForChild("SigScreenController"))
local DanceFxUI = require(script:WaitForChild("DanceFxUI"))
local PhysiqueUI = require(script:WaitForChild("PhysiqueUI"))
local UIKit = require(script:WaitForChild("UIKit"))

local localPlayer = Players.LocalPlayer

-- 클릭 시 네모난 선택(포커스) 테두리가 생기지 않게 모든 UI에 적용
task.spawn(UIKit.InstallNoSelection)

-- 캐릭터 가시성 보정: 방송 카메라(CameraDirector)는 3인칭이라 몸을 숨길 이유가 없다.
-- 모든 플레이어 캐릭터의 몸 파트·액세서리 LocalTransparencyModifier를 0으로 유지한다 (HumanoidRootPart 제외).
-- 내 카메라가 내 머리 1.5스터드 안(1인칭)일 때만 기본 동작에 맡긴다.
task.spawn(function()
	while true do
		task.wait(0.5)
		local camera = workspace.CurrentCamera
		for _, p in Players:GetPlayers() do
			local character = p.Character
			local head = character and character:FindFirstChild("Head")
			local firstPerson = p == localPlayer
				and camera ~= nil
				and head ~= nil
				and head:IsA("BasePart")
				and (camera.CFrame.Position - head.Position).Magnitude < 1.5
			if character and not firstPerson then
				for _, d in character:GetDescendants() do
					if d:IsA("BasePart") and d.Name ~= "HumanoidRootPart" and d.LocalTransparencyModifier ~= 0 then
						d.LocalTransparencyModifier = 0
					end
				end
			end
		end
	end
end)

-- 커스텀 HUD와 겹치는 Roblox 기본 HUD 끄기 (기본 순위표 -> 방송 HUD 순위표로 대체). CoreScript 준비 전이면 잠시 후 재시도
task.spawn(function()
	for _ = 1, 10 do
		local ok = pcall(function()
			for _, coreType in Config.UI.HiddenCoreGui do
				StarterGui:SetCoreGuiEnabled(coreType, false)
			end
		end)
		if ok then
			break
		end
		task.wait(0.5)
	end
end)

-- 로딩 화면을 가장 먼저 띄운다 (나머지 초기화는 로딩 뒤에서 진행)
task.spawn(LoadingScreen.Run, function()
	ClientState.Set("Attendance")
	AttendanceUI.Open(function()
		ClientState.Set("Lobby")
	end)
end)

StudioLEDController.Init()
StudioSoundController.Init()
CameraDirector.Init()
CameraDirector.SetMode("Lobby")
StudioSoundController.SetLobbyMode(true)
AttendanceUI.Init()
SettingsUI.Init()
LobbyUI.Init()
PhysiqueUI.Init()
RoleSelectUI.Init()
BroadcastHUD.Init()
ShopUI.Init()
DonationFeedUI.Init()
task.spawn(MicControlUI.Init) -- MicBoard 폴더를 기다리는 동안 다른 초기화를 막지 않는다
task.spawn(SigGachaUI.Init) -- RemoteFunction을 기다리는 동안 다른 초기화를 막지 않는다
SigDanceController.Init()
SigScreenController.Init()
task.spawn(DanceFxUI.Init)

-- 화면 전환 동작 (모듈끼리 직접 require하지 않고 이름으로 호출)
ClientState.Register("EnterBroadcast", function()
	ClientState.Set("Broadcast")
end)
ClientState.Register("GoLobby", function()
	ClientState.Set("Lobby")
end)

ClientState.Changed:Connect(function(screen: string)
	if screen == "Broadcast" then
		StudioSoundController.SetLobbyMode(false)
		CameraDirector.ApplyRoleDefault(ClientState.GetRole())
	else
		StudioSoundController.SetLobbyMode(true)
		CameraDirector.SetMode("Lobby")
	end
end)

-- 역할이 바뀌면(대기열 착석·시청자 전환) 방송 중 기본 카메라도 맞춘다
localPlayer:GetAttributeChangedSignal(Config.Role.Attribute):Connect(function()
	if ClientState.Get() == "Broadcast" then
		CameraDirector.ApplyRoleDefault(ClientState.GetRole())
	end
end)

-- 채널 무드 (내 화면 LED 색·색보정에 채널 색을 섞는다)
local function applyChannelMood()
	StudioLEDController.SetChannelMood(ClientState.GetChannel())
end
localPlayer:GetAttributeChangedSignal(Config.Channels.Attribute):Connect(applyChannelMood)
applyChannelMood()

local notifyRemote = Remotes.GetEvent(Remotes.Names.Notify)
local donationRemote = Remotes.GetEvent(Remotes.Names.DonationFx)
local sigTurnRemote = Remotes.GetEvent(Remotes.Names.SigTurn)

notifyRemote.OnClientEvent:Connect(function(text: string)
	-- 우리 알림 배너(UIKit.Toast)로 표시: Roblox 기본 알림은 오른쪽 아래 팀 순위표를 가린다
	UIKit.Toast(tostring(text), Config.UI.Gold)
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
		-- 시그 종료 정산(SigPayout)은 전자음성을 읽지 않는다 (화면 멘트만)
		if fx.Kind ~= "SigPayout" then
			StudioSoundController.Speak(fx.Line)
		end
		DonationFeedUI.ShowDonation(fx)
	end)

	-- (2026-12-15) 시그 출격 때 "앞으로 나와서 춤을 추세요" 안내 배너·플로어 3D 안내는 띄우지 않는다
end)

-- 로벅스 구매 연출: 전체 공지 배너(ShopUI) + 카메라 쉐이크(CameraDirector) + 에어혼
Remotes.GetEvent(Remotes.Names.PremiumFx).OnClientEvent:Connect(function(raw: any)
	ShopUI.PlayPremiumFx(raw)
	if typeof(raw) == "table" and raw.Kind ~= "Cosmetic" and ClientState.Get() == "Broadcast" then
		CameraDirector.Shake(0.35, 1.2)
		StudioSoundController.PlayHorn()
	end
end)

-- 시그 턴: 시그 곡 + 플로어 안내 / 종료 시 기본 BGM 복귀
sigTurnRemote.OnClientEvent:Connect(function(phase: string, performer: Player?, info: any)
	local grade = if typeof(info) == "table" and typeof(info.Grade) == "string" then info.Grade else "Common"
	local name = if typeof(performer) == "Instance" then performer.DisplayName else ""
	SigDanceController.OnSigTurn(phase, performer, info)
	CameraDirector.OnSigTurn(phase, performer, info)
	SigScreenController.OnSigTurn(phase, performer, info)
	if phase == "Start" then
		local premium = typeof(info) == "table" and info.Premium == true
		-- 서버가 매칭한 시그 곡(SoundId)과 재생 시간(최대 20초). 곡이 없으면 등급별 기본 곡
		local soundId = if typeof(info) == "table" and typeof(info.SoundId) == "string" then info.SoundId else nil
		local duration = if typeof(info) == "table" and typeof(info.Duration) == "number" then info.Duration else nil
		StudioSoundController.StartSigMusic(if premium then Config.Monetization.PremiumSig.MusicGrade else grade, soundId, duration)
		local _ = name
		-- 선물 시그: 보낸 사람이 적은 후원 멘트(서버 필터 통과)를 시그와 함께 크게
		if typeof(info) == "table" and typeof(info.GiftMessage) == "string" and info.GiftMessage ~= "" then
			DonationFeedUI.ShowGiftMessage(tostring(info.GiftSender or ""), tostring(info.SigName or ""), info.GiftMessage, grade)
		end
	elseif phase == "End" then
		StudioSoundController.StopSigMusic()
		DonationFeedUI.HideDanceCall()
	end
end)
