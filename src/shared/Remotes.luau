--!strict
-- src/shared/Remotes.luau
-- RemoteEvent 정의. 서버가 ReplicatedStorage.Remotes 폴더에 생성하고, 클라이언트는 같은 이름으로 기다린다.
-- (Rojo가 관리하는 Shared 폴더 밖에 두어 라이브 싱크 시 삭제되지 않게 한다.)

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Remotes = {}

Remotes.FolderName = "Remotes"

Remotes.Names = {
	-- Server -> Client: 개인/전체 안내 문구 (text: string)
	Notify = "Notify",
	-- Server -> Client: 시그 턴 상태 변화 (phase: "Start" | "End", performer: Player, info: { Duration: number?, Burst: boolean?, Grade: string?, Balloons: number? })
	-- 5면 LED 무대 테마는 이 이벤트가 아니라 ReplicatedStorage Attribute(Config.StageThemes.Attributes)로 동기화한다.
	-- 4단계 CameraDirector/시그 연출이 이 신호를 받아 재생한다. (2단계 RequestDonate는 유저 직접 후원 제거로 삭제)
	SigTurn = "SigTurn",
	-- Server -> Client: 시청자 AI 후원 연출 (fx: { Kind: "Chat" | "SigCall" | "SigPayout", Performer: Player?,
	--   PerformerName: string, Viewer: string, Amount: number, Line: string, Grade: string?, Big: boolean })
	-- 클라이언트가 BGM 덕킹 -> 에어혼/빵빠레 -> 전자음성 + 멘트 -> (SigCall이면) 댄스 출격 안내를 재생한다.
	DonationFx = "DonationFx",
	-- Client -> Server: 대표 마이크 제어 (action: "Toggle" | "MuteAll" | "UnmuteAll", seatId: string?)
	MicControl = "MicControl",
	-- Server -> Client: 댄스 EXP 플로팅 연출 (fx: { Player: Player, Kind: "Tick" | "Reaction" | "LevelUp",
	--   Exp: number?, Tension: number?, Combo: number?, ComboUp: boolean?, Level: number? })
	DanceFx = "DanceFx",
	-- Server -> Client: 선물 연출 (fx: { Sender: string, SenderChannel: string, Target: string, TargetPlayer: Player,
--   GiftId: string, Count: number, Episode: number }). 선물은 별풍선을 옮기지 않고 텐션·하이프·보낸 사람 기여도만 올린다.
	GiftFx = "GiftFx",
	-- Server -> Client(1명): 참가 대기 순번이 돌아와 빈 좌석을 제안 (seatNumber: number, seconds: number)
	--   수락은 SeatRequest("AcceptOffer"), 거절은 SeatRequest("DeclineOffer")
	QueueOffer = "QueueOffer",
	-- Server -> Client: 로벅스 구매 연출 (fx: { Kind: "CeoSeat" | "PremiumSig" | "Cosmetic", Buyer: Player, BuyerName: string,
	--   Title: string, Text: string, Color: Color3 }). 모두에게 전체 공지 배너 + 카메라 쉐이크 + 효과음
	PremiumFx = "PremiumFx",
	-- Server -> Client: 순위 역전·서열 좌석 교체 배너 (fx: { Player: Player, Name: string, Rank: number, Passed: string?,
	--   Seated: boolean?, Seat: number?, SeatTitle: string?, SeatOnly: boolean? }). 서열표·무대 좌석이 바뀌었음을 모두에게 알린다
	RankShift = "RankShift",
}

-- RemoteFunction 정의 (Client -> Server 요청, 서버가 결과를 돌려준다)
Remotes.Functions = {
	-- 시그 가챠: (action: "Roll1" | "Roll10" | "Equip" | "Get", sigId: string?)
	--   -> { Ok: boolean, Message: string?, Results: { { Id: string, New: boolean, Refund: number } }?,
	--        Inventory: { [string]: number }, Equipped: string, Coins: number }
	SigGacha = "SigGacha",
	-- 역할·좌석·채널·참가 대기: (action, arg)
	--   "Claim"(seatNumber 0~10) | "Quick" | "Viewer" | "SetChannel"(channelId) | "QueueJoin" | "QueueLeave"
	--   | "AcceptOffer" | "DeclineOffer" | "Get"
	--   -> { Ok: boolean, Message: string?, Role: string, Channel: string, Queue: number, Seat: number? }
	SeatRequest = "SeatRequest",
	-- 접속 보상: ("Get" | "Claim") -> { Ok, Message?, Day, Streak, Total, Claimable, Claimed, Days, Milestone? }
	Attendance = "Attendance",
	-- 교환·선물·치장: ("Get") | ("Exchange", id) | ("Gift", giftId) | ("Equip", cosmeticId)
	--   시그 선물: ("SigGift", { SigId, Targets = { UserId, ... }, Message = 후원 멘트(선택, 서버 TextService 필터) }) -> 시그 가격 x 인원만큼 내 별풍선 지불, 받는 BJ마다 그 시그 턴 예약
	--   -> { Ok, Message?, Coins, Tickets, Head, Aura, Unlocked: { [id]: boolean } }
	ItemRequest = "ItemRequest",
	-- 내 스탯/직급/명예의 전당: ("Get") -> { Balloons, Contribution, Rank, Tier, DanceLevel, Coins, Tickets,
	--   SigCount, Attendance, BestReign, HallOfFame: { { Name, Seconds, Episode } } }
	Profile = "Profile",
	-- 로비 피지컬 강화: ("Get") | ("Upgrade", trackId) | ("SetLine", "Male" | "Female")
	--   -> { Ok, Message?, Line, Levels: { [trackId]: number }, Total, Grade, Coins, Persistent, Costs, MaxLevel }
	Physique = "Physique",
	-- 로벅스 상점: ("Get") -> { Ok, Owned: { [productKey]: boolean }, Studio: boolean }
	--   | ("TestBuy", productKey) Studio 전용: ProductId가 0(자리표시)일 때 구매창 대신 서버가 테스트 지급
	Monetization = "Monetization",
}

local function getFolder(): Folder
	if RunService:IsServer() then
		local folder = ReplicatedStorage:FindFirstChild(Remotes.FolderName)
		if not folder then
			local created = Instance.new("Folder")
			created.Name = Remotes.FolderName
			created.Parent = ReplicatedStorage
			return created
		end
		return folder :: Folder
	end
	return ReplicatedStorage:WaitForChild(Remotes.FolderName) :: Folder
end

-- 서버: 없으면 생성 / 클라이언트: 생길 때까지 대기
function Remotes.GetEvent(name: string): RemoteEvent
	local folder = getFolder()
	if RunService:IsServer() then
		local existing = folder:FindFirstChild(name)
		if existing and existing:IsA("RemoteEvent") then
			return existing
		end
		local remote = Instance.new("RemoteEvent")
		remote.Name = name
		remote.Parent = folder
		return remote
	end
	return folder:WaitForChild(name) :: RemoteEvent
end

-- 서버: 없으면 생성 / 클라이언트: 생길 때까지 대기
function Remotes.GetFunction(name: string): RemoteFunction
	local folder = getFolder()
	if RunService:IsServer() then
		local existing = folder:FindFirstChild(name)
		if existing and existing:IsA("RemoteFunction") then
			return existing
		end
		local remote = Instance.new("RemoteFunction")
		remote.Name = name
		remote.Parent = folder
		return remote
	end
	return folder:WaitForChild(name) :: RemoteFunction
end

return Remotes
