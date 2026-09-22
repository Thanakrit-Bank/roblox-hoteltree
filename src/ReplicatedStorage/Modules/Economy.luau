-- ⚙️ ค่าคงที่ทั้งหมดของโมดูลนี้อยู่ที่ Modules.Config จุดเดียว
--    (IncomeGrowth / UpgradeGrowth / UpgradeCostMul / SellRefundRate / Pity) — จูนที่ Config ไฟล์เดียว ไม่ต้องแก้ไฟล์นี้
local RS = game:GetService("ReplicatedStorage")
local Config = require(RS.Modules.Config)

local Economy = {}

-- รายได้/วินาที ของห้อง 1 ห้อง (เกรด def, เลเวล tier)
function Economy.RoomIncome(def, tier)
    return def.income * (Config.IncomeGrowth ^ ((tier or 1) - 1))
end

-- ค่าอัปเกรดจากเลเวล tier -> tier+1 (อิงราคาเกรดเป็นฐาน เกรดสูงอัปแพงกว่า)
function Economy.UpgradeCost(def, tier)
    return math.floor(def.price * Config.UpgradeCostMul * (Config.UpgradeGrowth ^ ((tier or 1) - 1)))
end

-- รายได้รวม/วินาที  (slots = { [slotId] = { grade = G, tier = T } })
function Economy.TotalIncome(slots, RoomDefs)
    local sum = 0
    for _, slot in pairs(slots) do
        local def = RoomDefs.Get(slot.grade)
        if def then sum += Economy.RoomIncome(def, slot.tier) end
    end
    return sum
end

-- สุ่มเกรดแบบถ่วงน้ำหนัก (⚠️ เซิร์ฟเวอร์เท่านั้น) -> คืนเลขเกรด
-- luck = ตัวคูณโชคจากระดับแท่นสุ่ม (Config.RollerLevels) — weight ของเกรด g คูณ luck^(g-1)
-- ยิ่งเกรดสูงยิ่งได้อานิสงส์มาก · luck=1 หรือไม่ส่ง = พฤติกรรมเดิมเป๊ะ
-- ===== 🎯 Pity: สุ่มไม่โดนเกรดหายากติดกันนาน → โอกาสค่อยๆ ขึ้น (จูนที่ Config.Pity) =====
-- count = จำนวน roll ติดกันที่ยังไม่ได้เกรดหายาก (profile.RollsSinceRare)
-- ⚠️ ไม่ส่ง count = ปิด pity สนิท → ผู้เรียกเดิมทุกจุดได้พฤติกรรมเดิมเป๊ะ
local rareSet   -- { [ชื่อเกรด] = true } — สร้างครั้งเดียวจาก Config.Pity.rareGrades
local function rareNames()
    if rareSet == nil then
        rareSet = {}
        local p = Config.Pity
        for _, n in ipairs((p and p.rareGrades) or {}) do rareSet[n] = true end
    end
    return rareSet
end

-- def = แถวใน RoomDefs.Grades
function Economy.IsRareGrade(def)
    return def ~= nil and rareNames()[def.name] == true
end

-- เลขเกรด (ฝั่งเรียกที่มีแต่เลข เช่น PlotService หลังสุ่มเสร็จ)
function Economy.IsRare(RoomDefs, grade)
    return Economy.IsRareGrade(RoomDefs.Get(grade))
end

-- โบนัส weight ของเกรดหายาก ณ count ปัจจุบัน (0 = ยังไม่ถึงเกณฑ์)
-- สูตร: (count - threshold + 1) * bonusPerRoll — weight ถูกคูณด้วย (1 + โบนัส)
function Economy.PityBonus(count)
    local p = Config.Pity
    if not p or not p.threshold or not count then return 0 end
    local over = count - p.threshold + 1
    if over <= 0 then return 0 end
    return over * (p.bonusPerRoll or 0)
end

-- ครบ threshold*2 รอบแล้วยังไม่โดน → การันตีเกรดหายากรอบนี้
function Economy.PityGuaranteed(count)
    local p = Config.Pity
    if not p or not p.threshold or not count then return false end
    return count >= p.threshold * 2
end

function Economy.WeightOf(def, luck, count)
    local w = def.weight
    if luck and luck ~= 1 then w = w * (luck ^ (def.grade - 1)) end
    if count and Economy.IsRareGrade(def) then
        local bonus = Economy.PityBonus(count)
        if bonus > 0 then w = w * (1 + bonus) end
    end
    return w
end

function Economy.Roll(RoomDefs, luck, count)
    local pool = RoomDefs.Grades
    if count and Economy.PityGuaranteed(count) then
        -- การันตี: สุ่มเฉพาะกลุ่มเกรดหายาก (ถ่วงน้ำหนักกันเองตามเดิม)
        local rares = {}
        for _, def in ipairs(RoomDefs.Grades) do
            if Economy.IsRareGrade(def) then table.insert(rares, def) end
        end
        if #rares > 0 then pool = rares end
    end
    local total = 0
    for _, def in ipairs(pool) do total += Economy.WeightOf(def, luck, count) end
    if total <= 0 then return pool[1].grade end
    local r = math.random() * total
    local acc = 0
    for _, def in ipairs(pool) do
        acc += Economy.WeightOf(def, luck, count)
        if r <= acc then return def.grade end
    end
    return pool[1].grade
end

function Economy.Chance(def, RoomDefs, luck, count)
    local total = 0
    for _, d in ipairs(RoomDefs.Grades) do total += Economy.WeightOf(d, luck, count) end
    return Economy.WeightOf(def, luck, count) / total * 100
end

-- มูลค่ารวมที่ลงทุนกับห้อง (ราคาซื้อ + ค่าอัปเกรดสะสมถึงเลเวลปัจจุบัน)
function Economy.RoomInvestedValue(def, tier)
    local total = def.price
    for t = 1, (tier or 1) - 1 do
        total += Economy.UpgradeCost(def, t)
    end
    return total
end

-- ราคาขายคืน (คืนทุนบางส่วนตาม refundRate)
function Economy.SellValue(def, tier, refundRate)
    return math.floor(Economy.RoomInvestedValue(def, tier) * (refundRate or Config.SellRefundRate))
end

return Economy
