-- สูตรคราฟห้องพักจากวัตถุดิบ (เกรดที่คราฟได้ + ต้นทุนวัตถุดิบ)
-- คราฟได้เฉพาะเกรดล่าง-กลาง (F ถึง B) ส่วนเกรดสูง (A ขึ้นไป) ได้จากสุ่มเท่านั้น
local RoomCraftDefs = {}
RoomCraftDefs.List = {
    -- 🍬 craft v2 (2026-09-13): วัตถุดิบจริงจากของดรอป (ชิ้นละ 1–5) · ยอดรวม 5 / 18 / 45 / 88 / 145
    --    ทุกตัวในสูตรต้อง ≤ เพดานกระเป๋าของขั้นที่ตั้งใจ (Config.BagLevels cap 10/20/40) · เกรด B ต้องใช้ครบ 5 ชนิด
    -- 💰 cash (2026-09-20 · ข้อ 5.1-3 + 5.1-2): ต้นทุน "เงินสด" ต่อการคราฟ 1 ครั้ง — CraftService หักก่อนหักวัตถุดิบ
    --    ⚠️ กฎออกแบบที่ห้ามผิด: cash ≥ RoomDefs.price × Config.SellRefundRate ของเกรดนั้น (SellRefundRate ตอนนี้ 0.5)
    --    ถ้าต่ำกว่านี้ ลูป "คราฟ → วาง → ขาย" กลับมาเป็นกำไร = ก๊อกเงินไม่จำกัด
    --    price ปัจจุบัน F 50 · E 250 · D 1,200 · C 6,000 · B 30,000 ⇒ cash/price = 0.60 / 0.66 / 0.72 / 0.80 / 0.90
    { grade = 1, cash = 30,    cost = { macaron = 3, candy = 2 } },                                                 -- F  รวม 5   (กระเป๋า Lv1) · cash 30 ≥ 50×0.5
    { grade = 2, cash = 165,   cost = { macaron = 6, cottoncandy = 6, candy = 6 } },                                -- E  รวม 18  (Lv1) · cash 165 ≥ 250×0.5
    { grade = 3, cash = 860,   cost = { cottoncandy = 15, mint = 15, candy = 15 } },                                -- D  รวม 45  (Lv2) · cash 860 ≥ 1,200×0.5
    { grade = 4, cash = 4800,  cost = { macaron = 18, mint = 18, orangecake = 18, cottoncandy = 17, candy = 17 } }, -- C  รวม 88  (Lv2) · cash 4,800 ≥ 6,000×0.5
    { grade = 5, cash = 27000, cost = { macaron = 29, cottoncandy = 29, candy = 29, mint = 29, orangecake = 29 } }, -- B  รวม 145 (Lv3 · ครบ 5 ชนิด) · cash 27,000 ≥ 30,000×0.5
}
RoomCraftDefs.ByGrade = {}
for _, r in ipairs(RoomCraftDefs.List) do RoomCraftDefs.ByGrade[r.grade] = r end
function RoomCraftDefs.Get(grade) return RoomCraftDefs.ByGrade[grade] end
return RoomCraftDefs
