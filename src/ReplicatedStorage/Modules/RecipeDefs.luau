-- RecipeDefs — สูตรคราฟห้อง (Blueprint Craft · PLAN_FINAL_v2 §3.1 / §3.3 / §3.8 / §5.1)
-- ข้อมูลล้วน: client/server อ่านชุดเดียวกัน · ค่าตาม CEO_DECISIONS_rev23_20261002
-- ไม่มี RecipeDefs.Items / bp_item_* [CEO C9 — แท็บ Items = "Coming soon"]

local Modules = script.Parent

local RecipeDefs = {}

RecipeDefs.PieceQty = 10   -- [CEO C4] ทุกชนิดของต้นประจำแบบ × 10 · ไม่มี override รายแบบ
RecipeDefs.CoreQty  = 1    -- [CEO] Core 1 ชิ้น (ระดับที่ผู้เล่นเลือก → ช่วงเกรด CoreTierDefs)

-- [CEO C1 + P1 rev 2.3 "ใช้ไปก่อน"] ค่าคราฟต่อระดับ Core (tier 1..8 = F..SS)
-- อ่านผ่าน RecipeDefs.CashFor เท่านั้น
RecipeDefs.CraftCash = {
	[1] = 80,
	[2] = 400,
	[3] = 1920,
	[4] = 9600,
	[5] = 48000,
	[6] = 236000,
	[7] = 891840,
	[8] = 2800000,
}

-- [CEO C6] VIP 3% คงที่ ทอยแยกจากเกรด · ไม่มี pity
RecipeDefs.VipChance = 0.03

-- [CEO C8] Recycle: คืนวัตถุดิบ k = floor(rate × N) ชิ้นคงที่ สุ่มชนิด · ไม่คืน Core
RecipeDefs.Recycle = {
	rate          = 0.30,
	mode          = "fixed_k_hypergeometric", -- [เสนอ Rin ค.1]
	returnCore    = false,                    -- [CEO C8]
	returnCash    = false,                    -- [เสนอ Rin ค.1]
	allowNoRecipe = false,                    -- StandardRoom → NOT_RECYCLABLE [CEO W4]
}

-- ราคาเท่ากันทุกโซน/ทุกแบบ (§5.1) · จุดเดียวที่ต้องแก้ถ้าวันหน้าราคาต่างตามโซน
function RecipeDefs.CashFor(designId: string?, coreTier: number): number?
	return RecipeDefs.CraftCash[coreTier]
end

-- k ที่คืนตอน Recycle สำหรับสูตรที่มีวัตถุดิบรวม N ชิ้น
function RecipeDefs.RecycleCount(totalPieces: number): number
	return math.floor(RecipeDefs.Recycle.rate * totalPieces + 1e-9)
end

-- ───────────────────────── Rooms (lazy) ─────────────────────────
-- [designId] = { zone, tree, pieces = {[matId]=PieceQty, …}, core = CoreQty, total }
-- pieces มาจาก MaterialDefs.TreePieces["BaseDrop_"..tree] ทุกตัว (ไม่เขียนมือ)
-- RoomDesignDefs (M1 ขั้น 4) ยังไม่มี ⇒ สร้างตอนเรียกครั้งแรก ไม่ใช่ตอน require
-- ไม่มีโมดูลต้นทาง = Rooms ว่าง + RoomsStatus บอกเหตุ (require ไม่ error)
RecipeDefs.Rooms = {}
RecipeDefs.RoomsBuilt = false
RecipeDefs.RoomsStatus = "not-built"
RecipeDefs.Disabled = {}      -- [designId] = เหตุผล (R1/R2/R3) — แบบนั้นห้ามคราฟ
RecipeDefs.CraftEnabled = true -- R7 ไม่ผ่าน = false ทั้งระบบ

local function tryRequire(name: string): any
	local m = Modules:FindFirstChild(name)
	if not m then return nil end
	local ok, res = pcall(require, m)
	if not ok then
		warn("[RecipeDefs] require " .. name .. " failed: " .. tostring(res))
		return nil
	end
	return res
end

local function treeOf(d: any): string?
	if d.tree then return d.tree end
	if type(d.id) == "string" then return d.id:match("^[^%.]+%.(.+)$") end
	return nil
end

RecipeDefs.TierCount = 8 -- F..SS (ตรงกับ CraftCash · CoreTierDefs มาเช็คซ้ำตอนมีโมดูล)

-- R7: CashFor ต้องคืนจำนวนเต็ม > 0 ทุก design × ทุก tier · ไม่ผ่าน = ปิดคราฟทั้งระบบ + warn
local function checkCash(designId: string?): boolean
	for t = 1, RecipeDefs.TierCount do
		local c = RecipeDefs.CashFor(designId, t)
		if type(c) ~= "number" or c <= 0 or c ~= math.floor(c) then
			warn(("[RecipeDefs] R7 CashFor(%s,%d)=%s → ปิดคราฟทั้งระบบ"):format(tostring(designId), t, tostring(c)))
			RecipeDefs.CraftEnabled = false
			return false
		end
	end
	return true
end
checkCash(nil)

-- สร้าง Rooms จาก RoomDesignDefs.List + MaterialDefs.TreePieces · เรียกซ้ำได้ (rebuild)
function RecipeDefs.BuildRooms(): boolean
	local RDD = tryRequire("RoomDesignDefs")
	local MD = tryRequire("MaterialDefs")
	if not RDD or type(RDD.List) ~= "table" then
		RecipeDefs.RoomsStatus = "no-RoomDesignDefs"
		return false
	end
	if not MD or type(MD.TreePieces) ~= "table" then
		RecipeDefs.RoomsStatus = "no-MaterialDefs"
		return false
	end
	local rooms, disabled = {}, {}
	local qty = RecipeDefs.PieceQty
	for _, d in ipairs(RDD.List) do
		local id, tree = d.id, treeOf(d)
		local list = tree and MD.TreePieces["BaseDrop_" .. tree] or nil
		local pieces, total = {}, 0
		for _, matId in ipairs(list or {}) do
			local m = MD.ById and MD.ById[matId]
			if not m or m.tree ~= "BaseDrop_" .. tree then -- R1
				disabled[id] = "R1 " .. tostring(matId)
				warn("[RecipeDefs] R1 " .. tostring(id) .. ": " .. tostring(matId) .. " ไม่ตรง MaterialDefs")
			end
			pieces[matId] = qty -- R3: ทุก qty = PieceQty (สร้างจากค่าเดียว)
			total += qty
		end
		if total == 0 then -- R2 สูตรว่าง = ปิดแบบนั้น
			disabled[id] = "R2 empty"
			warn("[RecipeDefs] R2 " .. tostring(id) .. " ไม่มีวัตถุดิบ → ปิดแบบนี้")
		end
		rooms[id] = { zone = d.zone, tree = tree, pieces = pieces, core = RecipeDefs.CoreQty, total = total }
		checkCash(id)
	end
	RecipeDefs.Rooms, RecipeDefs.Disabled = rooms, disabled
	RecipeDefs.RoomsBuilt, RecipeDefs.RoomsStatus = true, "ok"
	return true
end

local function ensure()
	if not RecipeDefs.RoomsBuilt then RecipeDefs.BuildRooms() end
end

-- สูตรของแบบ (nil = ไม่มีสูตร เช่น StandardRoom ⇒ Recycle ตอบ NOT_RECYCLABLE)
function RecipeDefs.Get(designId: string): any
	ensure()
	return RecipeDefs.Rooms[designId]
end

-- คราฟแบบนี้ได้ไหม (R2/R1/R7) · R4 (โมเดลหลัง sync) เช็คฝั่ง RoomModelDefs
function RecipeDefs.IsEnabled(designId: string): boolean
	ensure()
	return RecipeDefs.CraftEnabled and RecipeDefs.Rooms[designId] ~= nil and RecipeDefs.Disabled[designId] == nil
end

return RecipeDefs
