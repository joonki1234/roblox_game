--!strict
-- src/server/MonetizationService.luau
-- 로벅스 상품 (서버 권위). 상품 목록은 Config.Monetization.Products.
--  - MarketplaceService.ProcessReceipt 하나만 여기서 설정한다 (게임 전체에 하나만 있어야 한다).
--  - CeoSeat: 지금 대표를 빈 멤버석(없으면 참가 대기 1순위)으로 보내고, 구매자를 중앙 대표석에 즉시 앉힌다.
--      전체 공지 + 5면 LED 황금 Royal 연출(StageThemeService.Flash) + Remotes.PremiumFx 배너.
--  - PremiumSig: 로벅스 전용 시그 지급 + 즉시 장착 (가챠·코인으로는 얻을 수 없다). DataStore에 영구 보관.
--  - Cosmetic: FD 상점 한정 치장 지급 + 즉시 장착. DataStore에 영구 보관.
--  - 영수증 PurchaseId도 저장해 같은 영수증을 두 번 지급하지 않는다.
--  - ProductId가 0(자리표시)인 상품은 실제 판매가 되지 않는다. Studio에서는 클라이언트 요청("TestBuy")으로 같은 지급 경로를 실행해 볼 수 있다.

local MarketplaceService = game:GetService("MarketplaceService")
local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local SeatService = require(script.Parent.SeatService)
local RoleService = require(script.Parent.RoleService)
local SigGachaService = require(script.Parent.SigGachaService)
local ItemService = require(script.Parent.ItemService)
local StageThemeService = require(script.Parent.StageThemeService)
local SigCatalog = require(ReplicatedStorage.Shared.SigCatalog)

local MonetizationService = {}

type Product = Config.RobuxProduct
type Saved = { Owned: { [string]: boolean }, Receipts: { [string]: boolean } }

local M = Config.Monetization
local started = false
local store: DataStore? = nil
local saved: { [Player]: Saved } = {}
local lastRequestAt: { [Player]: number } = {}
local fxRemote: RemoteEvent
local notifyRemote: RemoteEvent

local byKey: { [string]: Product } = {}
local byProductId: { [number]: Product } = {}
for _, product in M.Products do
	byKey[product.Key] = product
	if product.ProductId ~= 0 then
		byProductId[product.ProductId] = product
	end
end

local function keyOf(userId: number): string
	return "u_" .. tostring(userId)
end

local function load(player: Player): Saved
	local data: Saved = { Owned = {}, Receipts = {} }
	local ds = store
	if ds then
		local ok, result = pcall(function()
			return ds:GetAsync(keyOf(player.UserId))
		end)
		if ok and typeof(result) == "table" then
			if typeof(result.Owned) == "table" then
				for k, v in result.Owned do
					if typeof(k) == "string" and v == true then
						data.Owned[k] = true
					end
				end
			end
			if typeof(result.Receipts) == "table" then
				for k, v in result.Receipts do
					if typeof(k) == "string" and v == true then
						data.Receipts[k] = true
					end
				end
			end
		elseif not ok then
			warn("[MonetizationService] 구매 기록 불러오기 실패 (Studio API 꺼짐이면 세션 단위로만 유지):", result)
		end
	end
	return data
end

-- 저장 성공 여부. DataStore를 못 쓰면 false
local function save(player: Player): boolean
	local ds = store
	local data = saved[player]
	if not ds or not data then
		return false
	end
	local ok, err = pcall(function()
		ds:UpdateAsync(keyOf(player.UserId), function(old: any)
			local merged: any = if typeof(old) == "table" then old else {}
			merged.Owned = if typeof(merged.Owned) == "table" then merged.Owned else {}
			merged.Receipts = if typeof(merged.Receipts) == "table" then merged.Receipts else {}
			for k in data.Owned do
				merged.Owned[k] = true
			end
			for k in data.Receipts do
				merged.Receipts[k] = true
			end
			return merged
		end)
	end)
	if not ok then
		warn("[MonetizationService] 구매 기록 저장 실패:", err)
	end
	return ok
end

local function fx(kind: string, buyer: Player, title: string, text: string, color: Color3)
	fxRemote:FireAllClients({
		Kind = kind,
		Buyer = buyer,
		BuyerName = buyer.DisplayName,
		Title = title,
		Text = text,
		Color = color,
	})
end

-- 소유 아이템을 실제 게임 상태에 다시 넣는다 (입장 시)
local function restoreOwned(player: Player)
	local data = saved[player]
	if not data then
		return
	end
	for key in data.Owned do
		local product = byKey[key]
		if product and product.Grant then
			if product.Kind == "PremiumSig" then
				SigGachaService.GrantPremium(player, product.Grant, false) -- 인벤토리에만 넣는다 (장착은 그대로)
			elseif product.Kind == "Cosmetic" then
				ItemService.GrantCosmetic(player, product.Grant, false)
			end
		end
	end
end

-- 상품 효과 적용. 성공하면 true (false면 영수증을 다음 접속 때 다시 처리하게 둔다)
local function grant(player: Player, product: Product): boolean
	if product.Kind == "CeoSeat" then
		local cfg = M.CeoSeat
		local ok, displaced, seatNumber = SeatService.ForceThrone(player, cfg.ProtectSeconds)
		if not ok then
			return false
		end
		if displaced then
			if seatNumber then
				notifyRemote:FireClient(displaced, ("%s님이 대표석을 즉시 차지해 %02d번 멤버석으로 이동했어요."):format(player.DisplayName, seatNumber))
			else
				RoleService.EnqueueFront(displaced)
				notifyRemote:FireClient(displaced, ("%s님이 대표석을 즉시 차지했어요. 빈 좌석이 없어 참가 대기 1순위로 등록됐어요."):format(player.DisplayName))
			end
		end
		local announce = (string.gsub(cfg.Announce, "{name}", function()
			return player.DisplayName
		end))
		notifyRemote:FireAllClients(announce)
		StageThemeService.Flash(cfg.Theme.Primary, cfg.Theme.Secondary, cfg.Theme.Pattern, cfg.GoldFlashSeconds)
		fx("CeoSeat", player, "대표석 즉시 착석", announce, product.Color)
		return true
	elseif product.Kind == "PremiumSig" then
		local sigId = product.Grant
		local def = if sigId then SigCatalog.Get(sigId) else nil
		if not sigId or not def or not SigGachaService.GrantPremium(player, sigId, true) then
			return false
		end
		local data = saved[player]
		if data then
			data.Owned[product.Key] = true
		end
		local p = M.PremiumSig
		StageThemeService.Flash(def.ThemeColor or p.Color, def.ThemeColor2 or Color3.new(1, 1, 1), "Royal", 5)
		fx("PremiumSig", player, "프리미엄 시그 획득", ("%s님이 로벅스 전용 [%s] 시그를 장착했어요!"):format(player.DisplayName, def.Name), product.Color)
		return true
	elseif product.Kind == "Cosmetic" then
		local id = product.Grant
		if not id or not ItemService.GrantCosmetic(player, id, true) then
			return false
		end
		local data = saved[player]
		if data then
			data.Owned[product.Key] = true
		end
		fx("Cosmetic", player, "FD 상점", ("%s님이 [%s] 착용!"):format(player.DisplayName, product.Name), product.Color)
		return true
	end
	return false
end

local function processReceipt(receipt: any): Enum.ProductPurchaseDecision
	local player = Players:GetPlayerByUserId(receipt.PlayerId)
	local product = byProductId[receipt.ProductId]
	if not player or not product then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local data = saved[player]
	if not data then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local purchaseId = tostring(receipt.PurchaseId)
	if data.Receipts[purchaseId] then
		return Enum.ProductPurchaseDecision.PurchaseGranted -- 이미 지급한 영수증
	end
	if not grant(player, product) then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	data.Receipts[purchaseId] = true
	if not save(player) and product.Kind ~= "CeoSeat" then
		-- 영구 아이템인데 저장을 못 했으면 다음에 다시 처리되게 둔다 (세션에는 이미 지급됨, 중복 지급은 Receipts로 막힘)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

local function onInvoke(player: Player, action: any, key: any): any
	local data = saved[player]
	local owned: { [string]: boolean } = {}
	if data then
		for k in data.Owned do
			owned[k] = true
		end
	end
	local base = { Ok = true, Owned = owned, Studio = RunService:IsStudio() }
	if action == "Get" then
		return base
	end
	local now = os.clock()
	if now - (lastRequestAt[player] or 0) < M.RequestCooldown then
		return { Ok = false, Message = "조금 천천히 눌러 주세요.", Owned = owned, Studio = base.Studio }
	end
	lastRequestAt[player] = now
	if action == "TestBuy" and typeof(key) == "string" then
		local product = byKey[key]
		if not product then
			return { Ok = false, Message = "없는 상품이에요.", Owned = owned, Studio = base.Studio }
		end
		if not (RunService:IsStudio() and M.StudioTestPurchases and product.ProductId == 0) then
			return { Ok = false, Message = "실제 상품은 Roblox 구매창으로만 살 수 있어요.", Owned = owned, Studio = base.Studio }
		end
		local ok = grant(player, product)
		if ok and data then
			owned[product.Key] = data.Owned[product.Key]
		end
		return {
			Ok = ok,
			Message = if ok then ("[Studio 테스트 지급] %s"):format(product.Name) else "지급하지 못했어요 (캐릭터·좌석 상태를 확인해 주세요).",
			Owned = owned,
			Studio = base.Studio,
		}
	end
	return { Ok = false, Message = "잘못된 요청이에요.", Owned = owned, Studio = base.Studio }
end

-- ============================================================
-- Public API
-- ============================================================

function MonetizationService.Init()
	if started then
		return
	end
	started = true
	fxRemote = Remotes.GetEvent(Remotes.Names.PremiumFx)
	notifyRemote = Remotes.GetEvent(Remotes.Names.Notify)
	Remotes.GetFunction(Remotes.Functions.Monetization).OnServerInvoke = onInvoke

	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(M.DataStoreName)
	end)
	if ok then
		store = result
	else
		warn("[MonetizationService] DataStore 사용 불가 (세션 단위로만 보관):", result)
	end

	MarketplaceService.ProcessReceipt = processReceipt

	local function setup(player: Player)
		task.spawn(function()
			local data = load(player)
			if player.Parent == nil then
				return
			end
			saved[player] = data
			restoreOwned(player)
		end)
	end
	Players.PlayerAdded:Connect(setup)
	for _, player in Players:GetPlayers() do
		setup(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		saved[player] = nil
		lastRequestAt[player] = nil
	end)
end

-- 이 플레이어가 산 상품인지 (영구 상품만)
function MonetizationService.Owns(player: Player, key: string): boolean
	local data = saved[player]
	return data ~= nil and data.Owned[key] == true
end

return MonetizationService
