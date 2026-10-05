-- OreService: กด E ค้างที่ก้อน Stone Ore แล้วทอยได้ Core (M3) — slice 4 = โครง + Init (ยังไม่ต่อสาย Main)
local RS = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local Services = script.Parent

local CoreTierDefs    = require(RS.Modules.CoreTierDefs)
local MaterialDefs    = require(RS.Modules.MaterialDefs)
local RateLimit       = require(RS.Modules.RateLimit)
local DataService     = require(Services.DataService)
local ShopService     = require(Services.ShopService)
local MaterialService = require(Services.MaterialService)
local ToolService     = require(Services.ToolService)
local Notify          = RS.Remotes.Notify

local OreService = {}

local HOLD = 0.3   -- กดค้าง (วิ) เท่าต้น
local PAD  = 4.5   -- MaxActivationDistance = รัศมี AABB + PAD (slice 5)

-- ค่า prompt ชุดเดียวกับต้น (MaterialService makeNode) · Style ไม่ตั้ง · ObjectText = ชื่อก้อน
local PROMPT = {
	RequiresLineOfSight = false,
	KeyboardKeyCode = Enum.KeyCode.E,
	ActionText = "Mine",
}

-- เกรดก้อนตามชื่อ (ไม่พึ่งลำดับลูกในโฟลเดอร์)
local TIER_BY_NAME = {
	["F Stone"] = 1, ["E Stone"] = 2, ["D Stone"] = 3, ["C Stone"] = 4,
	["B Stone"] = 5, ["A Stone"] = 6, ["S Stone"] = 7, ["SS Stone"] = 8,
}
OreService.TIER_BY_NAME = TIER_BY_NAME

local function findOreFolder()
	local hm = workspace:FindFirstChild("Hotel Material")
	local cm = hm and hm:FindFirstChild("Core Material")
	return cm and cm:FindFirstChild("Stone Ore")
end

-- แผน prompt (ฟังก์ชันบริสุทธิ์ ไม่สร้าง instance): คืน {tier, model, part, dist, enabled} เรียงตาม tier
-- part = BasePart ปริมาตร Size มากสุดในก้อน · dist = รัศมี AABB + PAD (คำนวณสด) · enabled = R6 ไม่ปิดก้อนนั้น
function OreService.PlanPrompts(folder)
	local plan = {}
	for _, model in ipairs(folder:GetChildren()) do
		local tier = TIER_BY_NAME[model.Name]
		if tier and model:IsA("Model") then
			local best, bestVol = nil, -1
			for _, d in ipairs(model:GetDescendants()) do
				if d:IsA("BasePart") then
					local v = d.Size.X * d.Size.Y * d.Size.Z
					if v > bestVol then best, bestVol = d, v end
				end
			end
			if best then
				local _, size = model:GetBoundingBox()
				table.insert(plan, {
					tier = tier, model = model, part = best,
					dist = size.Magnitude / 2 + PAD,
					enabled = CoreTierDefs.StoneOdds(tier) ~= nil,
				})
			end
		end
	end
	table.sort(plan, function(a, b) return a.tier < b.tier end)
	return plan
end

-- สร้าง prompt ตามแผน (ตอนรันเท่านั้น · ต่อสายจาก Init ใน slice 8) · ก้อนที่ R6 ปิด = ไม่สร้าง + warn
local function applyPrompts(plan)
	for _, row in ipairs(plan) do
		if not row.enabled then
			warn("[OreService] R6 ปิดก้อน " .. row.model.Name .. " — ไม่สร้าง prompt")
		else
			local prompt = Instance.new("ProximityPrompt")
			prompt.Name = "OrePrompt"
			for k, v in pairs(PROMPT) do prompt[k] = v end
			prompt.HoldDuration = HOLD
			prompt.MaxActivationDistance = row.dist
			prompt.ObjectText = row.model.Name
			prompt.Parent = row.part
			row.prompt = prompt
		end
	end
end

-- cooldown ต่อเกรด: key = UserId..":"..tier → os.clock() ที่เริ่มนับ (ตั้งหลังเพิ่มของสำเร็จเท่านั้น · slice 7)
local cooldownAt = {}
local removingConn

local function startCooldown(player, tier)
	cooldownAt[player.UserId .. ":" .. tier] = os.clock()
end

local function clearCooldowns(player)
	local prefix = player.UserId .. ":"
	for key in pairs(cooldownAt) do
		if string.sub(key, 1, #prefix) == prefix then cooldownAt[key] = nil end
	end
end

-- อ่านอย่างเดียว (ให้ /snap ใน DebugCommands ใช้ · Studio เท่านั้นที่ฝั่งเรียก): วินาทีที่ต้องรออีกของก้อนเกรด tier
-- 0 = กดได้ทันที · ไม่เขียน cooldownAt ไม่เริ่ม/ล้าง cooldown
function OreService.CooldownLeft(player, tier)
	local started = cooldownAt[player.UserId .. ":" .. tier]
	local cd = CoreTierDefs.StoneCooldown[tier]
	if not started or not cd then return 0 end
	return math.max(0, cd - (os.clock() - started))
end

-- ทอยเกรด Core จากก้อนเกรด tier (บริสุทธิ์ · export ไว้ทดสอบ) · อ่าน StoneOdds ตัวเดียว · ปิด/แถวเสีย = nil
local rng = Random.new()
function OreService.Roll(tier, r)
	local odds = CoreTierDefs.StoneOdds(tier)
	if not odds then return nil end
	local total = 0
	for _, e in ipairs(odds) do if e.w > 0 then total += e.w end end
	if total <= 0 then return nil end
	local x = (r or rng):NextNumber() * total
	local last
	for _, e in ipairs(odds) do
		if e.w > 0 then
			last = e.core
			if x < e.w then return e.core end
			x -= e.w
		end
	end
	return last   -- กันปัดเศษทศนิยม
end

-- เพิ่ม Core เข้าคลังแบบเดียวกับ pickup ใน MaterialService · เต็ม = false (ไม่เริ่ม cooldown)
local function give(player, profile, coreTier)
	local tierDef = CoreTierDefs.Tiers[coreTier]
	local coreId = tierDef and tierDef.id
	local def = coreId and MaterialDefs.Get(coreId)
	if not def then return false end
	if not profile.Inventory then profile.Inventory = {} end
	local cap = ShopService.StackCap(profile)
	local cur = profile.Inventory[coreId] or 0
	if cur >= cap then
		Notify:FireClient(player, string.format("%s storage full (%d) — upgrade your bag", def.name, cap))
		return false
	end
	local add = math.min(CoreTierDefs.StoneYield or 1, cap - cur)
	profile.Inventory[coreId] = cur + add
	Notify:FireClient(player, string.format("Got %s +%d", def.name, add))
	MaterialService.PushInventory(player)
	ToolService.Refresh(player)
	return true
end

-- กด prompt แล้ว (ต่อ Triggered ใน slice 8): กดรัว → ระยะฝั่ง server → cooldown ต่อเกรด
local function onTriggered(player, row)
	if not RateLimit.check(player, "OreHit", RateLimit.Action) then return end
	local profile = DataService.Get(player)
	if not profile then return end

	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hrp then return end
	if (hrp.Position - row.part.Position).Magnitude > row.dist + 2 then return end

	local started = cooldownAt[player.UserId .. ":" .. row.tier]
	local cd = CoreTierDefs.StoneCooldown[row.tier]
	if started and cd then
		local left = cd - (os.clock() - started)
		if left > 0 then
			Notify:FireClient(player, string.format("Wait %ds", math.ceil(left)))
			return
		end
	end

	local ct = OreService.Roll(row.tier, rng)
	if not ct then return end
	if give(player, profile, ct) then startCooldown(player, row.tier) end
end

function OreService.Init()
	if not removingConn then
		removingConn = Players.PlayerRemoving:Connect(clearCooldowns)
	end
	local folder = findOreFolder()
	if not folder then
		warn("[OreService] ไม่เจอ Workspace.Hotel Material.Core Material.Stone Ore — ข้าม")
		return
	end
	OreService.Folder = folder
	local plan = OreService.PlanPrompts(folder)
	applyPrompts(plan)
	for _, row in ipairs(plan) do
		if row.prompt then
			row.prompt.Triggered:Connect(function(player) onTriggered(player, row) end)
		end
	end
end

return OreService
