-- นิยามวัตถุดิบที่เก็บได้
local MaterialDefs = {}

-- ⚠️ ชั่วคราว: id เป็น test1-4 ไว้ทดสอบระบบก่อน (เดี๋ยวเปลี่ยนเป็นของจริงตอนมีโมเดล) · perCollect = จำนวนที่ได้ต่อการเก็บ
MaterialDefs.List = {
    { id = "test1", name = "Carrot", icon = "วัตถุดิบแครอท", color = Color3.fromRGB(240, 140, 40),  perCollect = 2 },
    { id = "test2", name = "Flower", icon = "วัตถุดิบดอกไม้", color = Color3.fromRGB(240, 120, 180), perCollect = 2 },
    { id = "test3", name = "Small Fruit", icon = "วัตถุดิบผลเล็ก", color = Color3.fromRGB(180, 80, 90),   perCollect = 2 },
    { id = "test4", name = "Big Fruit", icon = "วัตถุดิบผลใหญ่", color = Color3.fromRGB(150, 60, 70),   perCollect = 3 },
}

MaterialDefs.ById = {}
for _, m in ipairs(MaterialDefs.List) do MaterialDefs.ById[m.id] = m end

function MaterialDefs.Get(id) return MaterialDefs.ById[id] end

-- harvestable model (ในโฟลเดอร์ "เทสดรอป") → material id ที่ได้เมื่อเก็บ
MaterialDefs.HarvestModelToId = {
    ["แครอท"]      = "test1",
    ["ดอกไม้"]     = "test2",
    ["ต้นไม้เล็ก"] = "test3",
    ["ต้นไม้ใหญ่"] = "test4",
}
-- รายชื่อ harvestable สำหรับสุ่ม
MaterialDefs.HarvestModels = { "แครอท", "ดอกไม้", "ต้นไม้เล็ก", "ต้นไม้ใหญ่" }
-- ชนิดที่ต้องการ "พื้นราบ" เท่านั้น (จุดเอียง/ชันจะไม่ spawn) — เช่นต้นไม้ (ดอก/แครอท spawn ได้ทุกที่)
MaterialDefs.HarvestFlatOnly = { ["ต้นไม้เล็ก"] = true, ["ต้นไม้ใหญ่"] = true }

return MaterialDefs
