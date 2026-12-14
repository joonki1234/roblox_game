--!strict
-- src/server/DonationService.luau
-- 별풍선 후원 집계(서버 권위). spec 5.1의 두 유입 경로:
--  1) 시청자 자동 후원: 메인 부스 착석자에게 주기적으로 별풍선 유입
--  2) 유저 직접 후원: 다른 플레이어가 코인을 소모해 메인 스트리머에게 별풍선 전송
--     - 부스 ProximityPrompt(F)로 기본 수량 후원
--     - RequestDonate RemoteEvent(amount)로 허용 수량 후원 (이후 HUD 버튼용)
-- 적립된 별풍선은 leaderstats.Balloons에 쌓이고, 순위·직급은 RankService가 다시 산정한다.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local EconomyService = require(script.Parent.EconomyService)
local BoothService = require(script.Parent.BoothService)

local DonationService = {}

local notifyRemote: RemoteEvent
local lastDonateAt: { [Player]: number } = {}

local function notify(player: Player, text: string)
	notifyRemote:FireClient(player, text)
end

local function isAllowedAmount(amount: number): boolean
	for _, allowed in Config.Donation.AllowedAmounts do
		if amount == allowed then
			return true
		end
	end
	return false
end

-- 후원 처리 본체. 성공하면 true.
function DonationService.Donate(donor: Player, amount: number): boolean
	local now = os.clock()
	local last = lastDonateAt[donor]
	if last and now - last < Config.Donation.MinInterval then
		return false
	end
	lastDonateAt[donor] = now

	local streamer = BoothService.GetOwner()
	if not streamer then
		notify(donor, "메인 부스가 비어 있어서 후원할 대상이 없어요.")
		return false
	end
	if streamer == donor then
		notify(donor, "자기 자신에게는 별풍선을 쏠 수 없어요.")
		return false
	end

	local cost = amount * Config.Donation.CoinPerBalloon
	if not EconomyService.TrySpendCoins(donor, cost) then
		notify(donor, ("코인이 부족해요. 별풍선 %d개에는 %d코인이 필요해요."):format(amount, cost))
		return false
	end

	EconomyService.AddBalloons(streamer, amount)
	notifyRemote:FireAllClients(
		("%s님이 %s님에게 별풍선 %d개를 쐈어요!"):format(donor.DisplayName, streamer.DisplayName, amount)
	)
	return true
end

local function onRequestDonate(player: Player, amount: unknown)
	-- 클라이언트 입력은 신뢰하지 않는다: 타입·허용 수량 검증
	if typeof(amount) ~= "number" or not isAllowedAmount(amount) then
		return
	end
	DonationService.Donate(player, amount)
end

local function ensureDonatePrompt(boothPart: BasePart): ProximityPrompt
	local existing = boothPart:FindFirstChild("DonatePrompt")
	if existing and existing:IsA("ProximityPrompt") then
		return existing
	end

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "DonatePrompt"
	prompt.KeyboardKeyCode = Enum.KeyCode.F
	prompt.ObjectText = "별풍선 후원"
	prompt.ActionText = ("별풍선 %d개 쏘기 (%d코인)"):format(
		Config.Donation.PromptAmount,
		Config.Donation.PromptAmount * Config.Donation.CoinPerBalloon
	)
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = Config.Booth.PromptDistance
	prompt.RequiresLineOfSight = false
	-- BoothPrompt(E)와 겹치지 않게 아래쪽에 표시
	prompt.UIOffset = Vector2.new(0, 80)
	prompt.Parent = boothPart
	return prompt
end

function DonationService.Init(boothPart: BasePart)
	notifyRemote = Remotes.GetEvent(Remotes.Names.Notify)

	local donateRemote = Remotes.GetEvent(Remotes.Names.RequestDonate)
	donateRemote.OnServerEvent:Connect(onRequestDonate)

	local prompt = ensureDonatePrompt(boothPart)
	prompt.Triggered:Connect(function(player)
		DonationService.Donate(player, Config.Donation.PromptAmount)
	end)

	Players.PlayerRemoving:Connect(function(player)
		lastDonateAt[player] = nil
	end)

	-- 시청자 자동 후원 루프
	task.spawn(function()
		while true do
			task.wait(Config.Donation.ViewerInterval)
			local streamer = BoothService.GetOwner()
			if streamer then
				EconomyService.AddBalloons(streamer, Config.Donation.ViewerBalloons)
			end
		end
	end)
end

return DonationService
