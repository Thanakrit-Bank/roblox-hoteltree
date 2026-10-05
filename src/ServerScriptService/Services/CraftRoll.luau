-- CraftRoll — ตัวทอยผลคราฟห้อง (pure · server เท่านั้น) · PLAN_FINAL_v2 §3.2 / §3.3 / §5.1 ข้อ 10
-- 🎲 ไม่มีเลขโอกาสในไฟล์นี้ (กฎตารางเดียว): เกรดอ่าน CoreTierDefs.GradeOdds(tier) · VIP อ่าน RecipeDefs.VipChance
-- rng = Random ที่ผู้เรียกส่งเข้ามา (เทส seed ได้) · ไม่ yield · ไม่แตะ profile · ไม่มีตัวนับ/pity [CEO C6]
local RS = game:GetService("ReplicatedStorage")

local CoreTierDefs = require(RS.Modules.CoreTierDefs)
local RecipeDefs   = require(RS.Modules.RecipeDefs)

local CraftRoll = {}

-- เกรดห้องจาก Core ระดับ coreTier · คืน nil ถ้าตารางของ tier นั้นเสีย (R9) — ผู้เรียกต้องถือว่าคราฟไม่ได้
function CraftRoll.grade(rng, coreTier)
    local odds = CoreTierDefs.GradeOdds(coreTier)
    if not odds or #odds == 0 then return nil end
    local r = rng:NextNumber()
    local acc = 0
    for _, row in ipairs(odds) do
        acc += row.p
        if r < acc then return row.grade end
    end
    return odds[#odds].grade   -- Σp ปัดเศษต่ำกว่า 1 นิดเดียว → แถวสุดท้าย
end

-- VIP: ทอยแยกจากเกรด ไม่ขึ้นกับระดับ Core และไม่ขึ้นกับประวัติ
function CraftRoll.vip(rng)
    return rng:NextNumber() < RecipeDefs.VipChance
end

-- Recycle (M7 · §3.8 [CEO C8]): k = floor(rate × N) ชิ้นคงที่ หยิบแบบไม่ใส่คืนจากกองสูตร (ทุกชิ้นโอกาสเท่ากัน)
-- recipe = แถว RecipeDefs.Get(designId) · คืน { [matId] = n } (Σn = k เสมอ), k, N · ไม่มี Core/เงินในผล
function CraftRoll.recycle(rng, recipe)
    local ids = {}
    for matId in pairs(recipe.pieces) do table.insert(ids, matId) end
    table.sort(ids)   -- ลำดับคงที่ ⇒ seed เดียวกันได้ผลเดียวกัน
    local pile = {}
    for _, matId in ipairs(ids) do
        for _ = 1, recipe.pieces[matId] do table.insert(pile, matId) end
    end
    local n = #pile
    local k = math.min(RecipeDefs.RecycleCount(n), n)
    local out = {}
    for i = 1, k do   -- Fisher-Yates บางส่วน: k ตำแหน่งแรกคือของที่หยิบได้
        local j = rng:NextInteger(i, n)
        pile[i], pile[j] = pile[j], pile[i]
        out[pile[i]] = (out[pile[i]] or 0) + 1
    end
    return out, k, n
end

return CraftRoll
