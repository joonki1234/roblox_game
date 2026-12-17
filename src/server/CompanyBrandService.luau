--!strict
-- src/server/CompanyBrandService.luau
-- 1위 대표 닉네임 연동 "OO상사" 실시간 브랜딩 (서버 권위).
--  - 회사명 = 누적 별풍선 1위의 닉네임 + "상사". 별풍선 1위가 없으면(전원 0개) 대표석 주인, 그것도 없으면 "OO상사".
--  - CompanySign 태그가 붙은 TextLabel 전부에 반영한다. 라벨의 BrandFormat Attribute에서 {company}를 회사명으로 바꾼다.
--      · 중앙 대표석 상단 네온 간판 (이 모듈이 CenterThrone에 만든다)
--      · ExcelBoard 최상단 타이틀 바 (ExcelBoardService)
--      · 통제실 유리벽 위 간판 / 통제실 안쪽 벽 간판 (StudioCrewSetup)
--    직접 배치한 간판도 TextLabel에 태그와 BrandFormat만 달면 같이 바뀐다.
--  - 회사명은 ReplicatedStorage Attribute(Config.Brand.AttributeName)로도 노출한다.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local ExcelBoardService = require(script.Parent.ExcelBoardService)
local SeatService = require(script.Parent.SeatService)
local RankService = require(script.Parent.RankService)

local CompanyBrandService = {}

local Brand = Config.Brand

local started = false
local companyName = Brand.DefaultName
local lastTopName: string? = nil

local function formatFor(label: TextLabel): string
	local fmt = label:GetAttribute(Brand.FormatAttribute)
	return if typeof(fmt) == "string" then fmt else Brand.Placeholder
end

local function applyTo(label: TextLabel)
	-- gsub 치환 문자열의 %가 특수문자로 해석되지 않도록 함수로 치환한다.
	label.Text = (formatFor(label):gsub(Brand.Placeholder, function()
		return companyName
	end))
end

local function applyAll()
	for _, inst in CollectionService:GetTagged(Brand.Tag) do
		if inst:IsA("TextLabel") then
			applyTo(inst)
		end
	end
end

local function setTopName(name: string?)
	if name == lastTopName and companyName ~= "" then
		return
	end
	lastTopName = name
	local newName = if name and name ~= "" then name .. Brand.Suffix else Brand.DefaultName
	if newName == companyName then
		return
	end
	companyName = newName
	ReplicatedStorage:SetAttribute(Brand.AttributeName, companyName)
	applyAll()
end

local function resolveTop(ranked: { RankService.RankEntry })
	local top = ranked[1]
	if top and top.Balloons > 0 and top.Player.Parent ~= nil then
		setTopName(top.Player.DisplayName)
		return
	end
	if Brand.UseThroneOwnerFallback then
		local owner = SeatService.GetThroneOwner()
		if owner and owner.Parent ~= nil then
			setTopName(owner.DisplayName)
			return
		end
	end
	setTopName(nil)
end

-- 대표석 상단 네온 간판
local function ensureThroneSign(thronePart: BasePart)
	local existing = thronePart:FindFirstChild(Brand.ThroneSignName)
	if existing then
		existing:Destroy() -- 저장된 간판은 라벨 참조/태그가 없을 수 있으므로 다시 만든다.
	end
	if not Brand.ShowThroneSign then
		return -- (2026-12-17) 가운데 벽 순위판을 가려서 세우지 않는다 (저장된 간판도 위에서 지웠다)
	end

	local sign = Instance.new("Part")
	sign.Name = Brand.ThroneSignName
	sign.Size = Brand.ThroneSignSize
	sign.CFrame = thronePart.CFrame * Brand.ThroneSignOffset
	sign.Color = Color3.fromRGB(12, 8, 18)
	sign.Material = Enum.Material.SmoothPlastic
	sign.Anchored = true
	sign.CanCollide = false
	sign.CanQuery = false
	sign.CastShadow = false
	sign.Parent = thronePart

	-- 간판 네온 테두리 띠 (위/아래)
	for _, dy in { 1, -1 } do
		local strip = Instance.new("Part")
		strip.Name = if dy > 0 then "NeonTop" else "NeonBottom"
		strip.Size = Vector3.new(sign.Size.X + 0.4, 0.2, 0.3)
		strip.CFrame = sign.CFrame * CFrame.new(0, dy * (sign.Size.Y / 2 + 0.1), -0.05)
		strip.Color = Brand.SignColor
		strip.Material = Enum.Material.Neon
		strip.Anchored = true
		strip.CanCollide = false
		strip.CanQuery = false
		strip.CastShadow = false
		strip.Parent = sign
	end

	-- 천장으로 이어지는 와이어 두 줄
	local ceilingY = Config.Studio.Room.Height
	for _, dx in { -1, 1 } do
		local top = (sign.CFrame * CFrame.new(dx * (sign.Size.X / 2 - 1), sign.Size.Y / 2, 0)).Position
		local length = math.max(0.5, ceilingY - top.Y)
		local wire = Instance.new("Part")
		wire.Name = "Wire"
		wire.Size = Vector3.new(0.08, length, 0.08)
		wire.CFrame = CFrame.new(top + Vector3.new(0, length / 2, 0))
		wire.Color = Color3.fromRGB(20, 20, 24)
		wire.Material = Enum.Material.Metal
		wire.Anchored = true
		wire.CanCollide = false
		wire.CanQuery = false
		wire.CastShadow = false
		wire.Parent = sign
	end

	local gui = Instance.new("SurfaceGui")
	gui.Name = "SignGui"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0
	gui.Brightness = Config.Studio.Comfort.SignGuiBrightness
	gui.Parent = sign

	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.Size = UDim2.fromScale(1, 1)
	panel.BackgroundColor3 = Color3.fromRGB(16, 6, 22)
	panel.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.2, 0)
	corner.Parent = panel
	local stroke = Instance.new("UIStroke")
	stroke.Color = Brand.SignColor
	stroke.Thickness = 6
	stroke.Parent = panel

	local label = Instance.new("TextLabel")
	label.Name = "CompanyName"
	label.Position = UDim2.fromScale(0.04, 0.1)
	label.Size = UDim2.fromScale(0.92, 0.8)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBlack
	label.TextScaled = true
	label.TextColor3 = Brand.SignTextColor
	label:SetAttribute(Brand.FormatAttribute, Brand.ThroneSignFormat)
	label.Parent = panel
	local textStroke = Instance.new("UIStroke")
	textStroke.Color = Brand.SignColor
	textStroke.Thickness = 3
	textStroke.Parent = label

	CollectionService:AddTag(label, Brand.Tag)
end

-- ============================================================
-- Public API
-- ============================================================

function CompanyBrandService.Init(parts: { [string]: BasePart })
	if started then
		return
	end
	started = true

	if parts.CenterThrone then
		ensureThroneSign(parts.CenterThrone)
	end

	ReplicatedStorage:SetAttribute(Brand.AttributeName, companyName)
	applyAll()

	-- 나중에 생기는 간판(통제실, 직접 배치한 간판)도 즉시 현재 회사명으로 채운다.
	CollectionService:GetInstanceAddedSignal(Brand.Tag):Connect(function(inst)
		if inst:IsA("TextLabel") then
			applyTo(inst)
		end
	end)

	-- 순위표가 다시 그려질 때마다(별풍선 변화·입퇴장) 1위를 다시 본다.
	ExcelBoardService.Ranked:Connect(resolveTop)
	-- 별풍선 1위가 없을 때는 대표석 주인을 쓰므로 착석 변화에도 반응한다.
	SeatService.SeatedChanged:Connect(function()
		resolveTop(RankService.Compute())
	end)
end

function CompanyBrandService.GetCompanyName(): string
	return companyName
end

return CompanyBrandService
