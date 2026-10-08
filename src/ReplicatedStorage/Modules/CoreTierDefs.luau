-- CoreTierDefs — Core → เกรดห้อง + Stone Core → Core (Blueprint Craft · PLAN_FINAL_v2 §3.2 / §3.6)
-- ข้อมูลล้วน: client/server อ่านชุดเดียวกัน · ค่าตาม CEO_DECISIONS_rev23_20261002
-- ไม่ require โมดูลอื่น (MaxGrade = 8 คงที่ตาม rev 2.3)
-- เลขโอกาสมีที่ตารางในไฟล์นี้ที่เดียว — โมดูลอื่นอ่านผ่าน GradeOdds / StoneOdds เท่านั้น

local CoreTierDefs = {}

-- tier = เลขเกรดใน RoomDefs.Grades (1=F … 8=SS)
-- src = ชื่อ Union ใน "Core Material"."Item Core" ใช้ทำไอคอน/โมเดลดรอปเท่านั้น
CoreTierDefs.Tiers = {
	{ tier = 1, id = "Core_F",  src = "F Core"  },
	{ tier = 2, id = "Core_E",  src = "E Core"  },
	{ tier = 3, id = "Core_D",  src = "D Core"  },
	{ tier = 4, id = "Core_C",  src = "C Core"  },
	{ tier = 5, id = "Core_B",  src = "B Core"  },
	{ tier = 6, id = "Core_A",  src = "A Core"  },
	{ tier = 7, id = "Core_S",  src = "S Core"  },
	{ tier = 8, id = "Core_SS", src = "SS Core" },
}
CoreTierDefs.MaxGrade = 8   -- SS

CoreTierDefs.ById = {}
for _, t in CoreTierDefs.Tiers do
	CoreTierDefs.ById[t.id] = t
end

-- [CEO W5 rev 2.3] ตารางเดียวของเลขโอกาสเกรด · หน่วย = ส่วนในพัน (1000 = 100%) · [offset] = น้ำหนัก
-- กำหนดตรงต่อ tier — ไม่ตัด ไม่ normalize · แถว default ใช้กับ tier ที่ไม่มีแถวของตัวเอง
CoreTierDefs.GradeOffsetWeights = {
	default = { [0] = 950, [1] = 49, [2] = 1 },   -- Core F..A
	[7]     = { [0] = 970, [1] = 30 },            -- Core S
	[8]     = { [0] = 1000 },                     -- Core SS
}

-- [CEO P2 rev 2.3] [stoneTier] = { น้ำหนัก Core 1..8 } · หน่วย ส่วนในพัน
CoreTierDefs.StoneWeights = {
	[1] = { 970,  30,   0,   0,   0,   0,   0,    0 },   -- F Stone
	[2] = {   0, 970,  30,   0,   0,   0,   0,    0 },   -- E Stone
	[3] = {   0,   0, 970,  30,   0,   0,   0,    0 },   -- D Stone
	[4] = {   0,   0,   0, 970,  30,   0,   0,    0 },   -- C Stone
	[5] = {   0,   0,   0,   0, 970,  30,   0,    0 },   -- B Stone
	[6] = {   0,   0,   0,   0,   0, 970,  30,    0 },   -- A Stone
	[7] = {   0,   0,   0,   0,   0,   0, 970,   30 },   -- S Stone
	[8] = {   0,   0,   0,   0,   0,   0,   0, 1000 },   -- SS Stone
}
-- [CEO P3 rev 2.3] วินาที ต่อผู้เล่นต่อก้อน (index = stoneTier)
CoreTierDefs.StoneCooldown = { 30, 60, 120, 300, 600, 1200, 2400, 5400 }
CoreTierDefs.StoneYield = 1   -- [CEO P3] Core ต่อการตี 1 ครั้ง — ที่เดียว

-- ── GradeOdds ───────────────────────────────────────────────────────────
-- pure · ไม่มีเลข % ในตัว · ไม่ตัด ไม่ normalize
-- คืน { {grade=g, w=w, p=0..1}, … } เรียง g น้อย→มาก, Σp = 1 · ตารางเสีย = nil
local function oddsFrom(weights, maxGrade, coreTier)
	if type(weights) ~= "table" then return nil end
	local row = weights[coreTier] or weights.default
	if type(row) ~= "table" then return nil end
	local out, sum = {}, 0
	for off, w in pairs(row) do
		if type(off) ~= "number" or type(w) ~= "number" then return nil end
		local g = coreTier + off
		if g > maxGrade then return nil end   -- เกิน SS = ตารางผิด (R9) ไม่ตัดทิ้งเงียบๆ
		if w > 0 then
			out[#out + 1] = { grade = g, w = w }
			sum += w
		end
	end
	if sum <= 0 then return nil end
	table.sort(out, function(a, b) return a.grade < b.grade end)
	for _, r in out do
		r.p = r.w / sum
	end
	return out
end
CoreTierDefs._oddsFrom = oddsFrom   -- ให้ตัวตรวจ/เทสใช้กับสำเนาตาราง

function CoreTierDefs.GradeOdds(coreTier)
	return oddsFrom(CoreTierDefs.GradeOffsetWeights, CoreTierDefs.MaxGrade, coreTier)
end

-- ── R9: ตรวจ GradeOffsetWeights ตอนโหลด ─────────────────────────────────
-- คืน ok, { ข้อความปัญหา… } · ไม่แก้ตาราง ไม่เดาค่า
function CoreTierDefs.CheckR9(weights, maxGrade)
	local bad = {}
	local function fail(msg) bad[#bad + 1] = msg end
	if type(weights) ~= "table" then
		return false, { "GradeOffsetWeights ไม่ใช่ตาราง" }
	end
	if type(weights.default) ~= "table" then fail("ไม่มีแถว default") end
	for key, row in pairs(weights) do
		local isTier = type(key) == "number" and key % 1 == 0 and key >= 1 and key <= maxGrade
		if key ~= "default" and not isTier then
			fail("คีย์แถวผิด: " .. tostring(key))
		elseif type(row) ~= "table" then
			fail("แถว " .. tostring(key) .. " ไม่ใช่ตาราง")
		else
			local sum = 0
			for off, w in pairs(row) do
				if type(off) ~= "number" or off % 1 ~= 0 or off < 0 then
					fail("แถว " .. tostring(key) .. ": offset ผิด " .. tostring(off))
				end
				if type(w) ~= "number" or w < 0 then
					fail("แถว " .. tostring(key) .. ": น้ำหนักผิด " .. tostring(w))
				else
					sum += w
				end
			end
			if type(row[0]) ~= "number" or row[0] <= 0 then
				fail("แถว " .. tostring(key) .. ": [0] ต้อง > 0")
			end
			if sum <= 0 then fail("แถว " .. tostring(key) .. ": ผลรวม ≤ 0") end
		end
	end
	-- ทุก tier 1..Max: ทุก offset ของแถวที่ใช้ต้องไม่เกิน SS และ GradeOdds ต้องไม่ nil
	for t = 1, maxGrade do
		local row = weights[t] or weights.default
		if type(row) == "table" then
			for off in pairs(row) do
				if type(off) == "number" and t + off > maxGrade then
					fail(("tier %d + offset %s เกิน MaxGrade %d"):format(t, tostring(off), maxGrade))
				end
			end
		end
		if oddsFrom(weights, maxGrade, t) == nil then
			fail(("GradeOdds(%d) = nil"):format(t))
		end
	end
	return #bad == 0, bad
end

-- ── Stone → Core ────────────────────────────────────────────────────────
-- คืน { {core=c, w=w, p=0..1}, … } เรียง c น้อย→มาก · แถวเสีย = nil (ไม่สนธง R6 — ใช้ StoneOdds)
local function stoneOddsFrom(stoneWeights, maxGrade, stoneTier)
	local row = type(stoneWeights) == "table" and stoneWeights[stoneTier]
	if type(row) ~= "table" then return nil end
	local out, sum = {}, 0
	for c = 1, maxGrade do
		local w = row[c]
		if type(w) ~= "number" or w < 0 then return nil end
		if w > 0 then
			out[#out + 1] = { core = c, w = w }
			sum += w
		end
	end
	if sum <= 0 then return nil end
	for _, r in out do
		r.p = r.w / sum
	end
	return out
end
CoreTierDefs._stoneOddsFrom = stoneOddsFrom

-- โอกาส p ของ Core c จากแถว odds (0 ถ้าไม่มี)
local function pOf(odds, c)
	for _, r in odds do
		if r.core == c then return r.p end
	end
	return 0
end

-- ── R6: ตรวจ StoneWeights ตอนโหลด ───────────────────────────────────────
-- คืน enabled = { [stoneTier] = bool }, { ข้อความปัญหา… } · ก้อนที่ผิด = ปิดเฉพาะก้อนนั้น
function CoreTierDefs.CheckR6(stoneWeights, cooldown, yield, maxGrade)
	local enabled, bad = {}, {}
	local odds = {}
	for x = 1, maxGrade do
		odds[x] = stoneOddsFrom(stoneWeights, maxGrade, x)
	end
	local yieldOk = type(yield) == "number" and yield % 1 == 0 and yield >= 1
	if not yieldOk then bad[#bad + 1] = "StoneYield ผิด: " .. tostring(yield) end
	for x = 1, maxGrade do
		local why
		local o = odds[x]
		local cd = type(cooldown) == "table" and cooldown[x]
		if o == nil then
			why = "แถวขาด/น้ำหนักผิด/ผลรวม ≤ 0"
		elseif x < maxGrade and pOf(o, x) >= 1 then
			why = "การันตี Core ระดับตัวเอง (C7 ห้าม ยกเว้นแถวบนสุด)"
		elseif type(cd) ~= "number" or cd <= 0 then
			why = "StoneCooldown ผิด: " .. tostring(cd)
		elseif not yieldOk then
			why = "StoneYield ผิด"
		else
			for y = 1, maxGrade do
				if y ~= x and odds[y] ~= nil and pOf(odds[y], x) >= pOf(o, x) then
					why = ("Stone %d ให้ Core %d ได้ไม่น้อยกว่า Stone %d"):format(y, x, x)
					break
				end
			end
		end
		enabled[x] = why == nil
		if why then bad[#bad + 1] = ("Stone %d: %s"):format(x, why) end
	end
	return enabled, bad
end

-- ── ผลตรวจตอนโหลด (ตั้งธง + warn · ไม่ error ไม่เดาค่า) ──────────────────
local r9ok, r9bad = CoreTierDefs.CheckR9(CoreTierDefs.GradeOffsetWeights, CoreTierDefs.MaxGrade)
CoreTierDefs.CraftEnabled = r9ok
CoreTierDefs.R9Problems = r9bad
if not r9ok then
	warn("[CoreTierDefs] R9 ไม่ผ่าน — ปิดคราฟห้องทั้งระบบ: " .. table.concat(r9bad, " | "))
end

local stoneEnabled, r6bad = CoreTierDefs.CheckR6(
	CoreTierDefs.StoneWeights, CoreTierDefs.StoneCooldown, CoreTierDefs.StoneYield, CoreTierDefs.MaxGrade)
CoreTierDefs.StoneEnabled = stoneEnabled
CoreTierDefs.R6Problems = r6bad
if #r6bad > 0 then
	warn("[CoreTierDefs] R6 ไม่ผ่าน — ปิดเฉพาะก้อนที่ผิด: " .. table.concat(r6bad, " | "))
end

-- โอกาส Core จาก Stone ระดับนั้น · ก้อนที่ R6 ปิด = nil
function CoreTierDefs.StoneOdds(stoneTier)
	if not CoreTierDefs.StoneEnabled[stoneTier] then return nil end
	return stoneOddsFrom(CoreTierDefs.StoneWeights, CoreTierDefs.MaxGrade, stoneTier)
end

return CoreTierDefs
