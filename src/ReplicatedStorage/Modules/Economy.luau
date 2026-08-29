local Economy = {}

local INCOME_GROWTH  = 1.15  -- รายได้โตต่อเลเวล
local UPGRADE_GROWTH = 1.18  -- ค่าอัปเกรดโตต่อเลเวล

-- รายได้/วินาที ของห้อง 1 ห้อง (เกรด def, เลเวล tier)
function Economy.RoomIncome(def, tier)
    return def.income * (INCOME_GROWTH ^ ((tier or 1) - 1))
end

-- ค่าอัปเกรดจากเลเวล tier -> tier+1 (อิงราคาเกรดเป็นฐาน เกรดสูงอัปแพงกว่า)
function Economy.UpgradeCost(def, tier)
    return math.floor(def.price * 0.6 * (UPGRADE_GROWTH ^ ((tier or 1) - 1)))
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
function Economy.WeightOf(def, luck)
    if not luck or luck == 1 then return def.weight end
    return def.weight * (luck ^ (def.grade - 1))
end

function Economy.Roll(RoomDefs, luck)
    local total = 0
    for _, def in ipairs(RoomDefs.Grades) do total += Economy.WeightOf(def, luck) end
    local r = math.random() * total
    local acc = 0
    for _, def in ipairs(RoomDefs.Grades) do
        acc += Economy.WeightOf(def, luck)
        if r <= acc then return def.grade end
    end
    return RoomDefs.Grades[1].grade
end

function Economy.Chance(def, RoomDefs, luck)
    local total = 0
    for _, d in ipairs(RoomDefs.Grades) do total += Economy.WeightOf(d, luck) end
    return Economy.WeightOf(def, luck) / total * 100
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
    return math.floor(Economy.RoomInvestedValue(def, tier) * (refundRate or 0.5))
end

return Economy
