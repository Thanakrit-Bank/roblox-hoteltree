-- ชื่อเสียงโรงแรม (Reputation) — model B: คำนวณจากสถานะปัจจุบันของแปลง
-- ยิ่งมีห้องเกรด/ระดับสูง + ต้นไม้เลเวลสูง ยิ่งชื่อเสียงมาก (ขายห้องทิ้ง = ชื่อเสียงลด)
local RS = game:GetService("ReplicatedStorage")
local Config = require(RS.Modules.Config)

local Reputation = {}

-- cache ผลชื่อเสียงต่อแปลง (weak key: แปลงถูกทำลาย = entry หลุด GC เอง)
-- ComputeFromPlot ถูกเรียกทุก ~0.5 วิ × 8 แปลงใน spawn loop — cache เลี่ยงวน pad (สูงสุด 66) ทุกครั้ง
-- ล้าง cache ผ่าน Reputation.Invalidate(plot) ทุกจุดที่ชื่อเสียงเปลี่ยน (วาง/ขาย/อัปเกรดห้อง/อัปเกรดต้น/rebuild)
local repCache = setmetatable({}, { __mode = "k" })

function Reputation.Invalidate(plot)
	if plot then repCache[plot] = nil end
end

-- ชื่อเสียงต่อห้อง 1 ห้อง = base * grade^2 * (โบนัสตามระดับห้อง tier)
function Reputation.RoomRep(grade, tier)
	grade = grade or 1; tier = tier or 1
	local tierMult = 1 + (tier - 1) * (Config.ReputationTierFactor or 0)
	return (Config.ReputationRoomBase or 1) * grade * grade * tierMult
end

-- โบนัสชื่อเสียงตามเลเวลต้นไม้
function Reputation.TreeRep(treeLevel)
	local t = Config.ReputationTreeBonus or {}
	return t[treeLevel] or 0
end

-- คำนวณชื่อเสียงรวมจากแปลงจริงใน workspace (อ่านห้อง+เลเวลปัจจุบัน)
function Reputation.ComputeFromPlot(plot)
	if not plot then return 0 end
	local cached = repCache[plot]
	if cached ~= nil then return cached.rep end
	local total, rooms = 0, 0
	local slots = plot:FindFirstChild("Slots")
	if slots then
		for _, pad in ipairs(slots:GetChildren()) do
			if pad:IsA("BasePart") then
				local grade = pad:GetAttribute("Grade")
				if grade then
					total += Reputation.RoomRep(grade, pad:GetAttribute("Tier") or 1)
					rooms += 1
				end
			end
		end
	end
	total += Reputation.TreeRep(plot:GetAttribute("TreeLevel") or 1)
	local result = math.floor(total)
	repCache[plot] = { rep = result, rooms = rooms }
	return result
end

-- จำนวนห้องที่วางแล้วในแปลง (cache ร่วมกับ rep — invalidate จุดเดียวกัน)
function Reputation.RoomCountFromPlot(plot)
	if not plot then return 0 end
	if repCache[plot] == nil then Reputation.ComputeFromPlot(plot) end
	local c = repCache[plot]
	return c and c.rooms or 0
end

-- ===== สเกลผลของชื่อเสียง — ฐาน log2 =====
-- จำนวน "ขั้น" ของชื่อเสียง = ชื่อเสียงเท่าตัวกี่ครั้งเทียบค่าอ้างอิง
function Reputation.Doublings(rep)
	local ref = Config.ReputationRefScale or 100
	if ref <= 0 then return 0 end
	return math.log(1 + math.max(rep or 0, 0) / ref, 2)
end

-- ตัวคูณความเร็ว spawn จากชื่อเสียง (1.0 = ปกติ)
-- โตเรื่อยๆ ตลอดเกม ไม่ตันกลางคันเหมือนสูตรเชิงเส้นเดิม (SpawnMax เป็นแค่ตัวกันพลาด)
function Reputation.SpawnMult(rep)
	local per = Config.ReputationSpawnPerDouble or 0.22
	local cap = Config.ReputationSpawnMax or 4
	-- เพดานคุมที่ "ตัวคูณ" ตรงๆ (เดิมคุมที่โบนัส ทำให้ค่าจริงสูงสุด = 1 + SpawnMax ซึ่งอ่านผิดง่าย)
	return math.min(1 + Reputation.Doublings(rep) * per, cap)
end

-- เพดานจำนวนลูกค้าพร้อมกันต่อชนิด (+1 ทุกขั้นชื่อเสียง)
function Reputation.GuestCap(rep)
	local base = Config.ReputationCapBase or 4
	local per  = Config.ReputationCapPerDouble or 1
	return math.min(base + math.floor(Reputation.Doublings(rep) * per), Config.ReputationCapMax or 12)
end

-- effect 3: ตัวคูณความถี่ของลูกค้าเกรดสูง — โตตามชื่อเสียง
function Reputation.AffinityMult(rep, affinity)
	affinity = affinity or 1
	if affinity <= 1 then return 1 end
	local full = Config.ReputationAffinityDoublings or 6
	if full <= 0 then return affinity end
	local t = math.clamp(Reputation.Doublings(rep) / full, 0, 1)
	return 1 + (affinity - 1) * t   -- rep ต่ำ ≈ 1 (ไม่มีผล) → rep สูง เข้าใกล้ affinity เต็ม
end

-- ===== งบลูกค้าต่อแปลง (แทน cap ต่อชนิด) =====
-- สัดส่วน NPC ที่อยู่ในห้องจริง (ที่เหลือเดินขึ้น/ลง/รอคิว) — ต้นสูง = เดินนาน = สัดส่วนต่ำ
function Reputation.InRoomFraction(treeLevel)
	local t = Config.GuestInRoomByTree or {}
	return t[treeLevel or 1] or 0.5
end

-- งบ NPC "รวมทุกชนิด" ต่อแปลง = min(เพดานจากชื่อเสียง, จำนวนที่ห้องต้องการจริง)
--   เพดาน rep  → คุมโหลดเซิร์ฟเวอร์ + บังคับให้ปั้นชื่อเสียงถึงจะได้ลูกค้าเพิ่ม
--   ห้องต้องการ → ห้องน้อยไม่ล้น (ต้นเกม) · ต้นสูงเดินนานจึงต้องการ NPC มากขึ้นเพื่อ occupancy เท่ากัน
function Reputation.GuestBudget(rep, roomCount, treeLevel)
	roomCount = roomCount or 0
	if roomCount <= 0 then return 0 end
	local repCeil = (Config.GuestBudgetBase or 6)
		+ math.floor(Reputation.Doublings(rep) * (Config.GuestBudgetPerDouble or 5))
	repCeil = math.min(repCeil, Config.GuestBudgetMax or 60)
	local need = math.ceil(roomCount * (Config.GuestTargetOccupancy or 0.85)
		/ Reputation.InRoomFraction(treeLevel))
	return math.max(1, math.min(repCeil, need))
end

-- เพดานต่อชนิด = สัดส่วนของงบรวม (กันชนิดเดียวยึดงบทั้งหมด)
function Reputation.TypeShareCap(budget)
	return math.max(1, math.ceil((budget or 0) * (Config.GuestTypeShareMax or 0.35)))
end

return Reputation
