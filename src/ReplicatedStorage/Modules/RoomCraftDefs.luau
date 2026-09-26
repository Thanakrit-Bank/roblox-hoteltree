-- สูตรคราฟห้องพักจากวัตถุดิบ (เกรดที่คราฟได้ + ต้นทุนวัตถุดิบ)
-- คราฟได้เฉพาะเกรดล่าง-กลาง (F ถึง B) ส่วนเกรดสูง (A ขึ้นไป) ได้จากสุ่มเท่านั้น
local RoomCraftDefs = {}
RoomCraftDefs.List = {
    -- 🍬 craft v3 (2026-09-26 · CEO): วัตถุดิบแตกจาก 5 ชนิด → 15 ชนิด (id = ชื่อชิ้นส่วนของต้น)
    --    กติกากระจาย: "ยอดรวมต่อต้น" คงเท่า craft v2 เดิมทุกเกรด แล้วหารเท่าๆ กันใน 3 ชิ้นของต้นนั้น เศษลงชิ้นแรกๆ
    --    ตัวอย่าง: ต้น CandyTree เกรด B เคย candy = 29 ⇒ CandyStick 10 / CandyBushes 10 / CandyStickFruits 9 (รวม 29 เท่าเดิม)
    --    ยอดรวมทั้งสูตรจึงเท่าเดิมทุกเกรด: 5 / 18 / 45 / 88 / 145
    -- ✏️ CEO ปรับตัวเลขได้ที่นี่ — แก้เลขใน cost ได้เลย ขอแค่ (1) key ต้องตรง id ใน MaterialDefs.List เป๊ะ (พิมผิด = ต้นทุนหายเงียบๆ)
    --    (2) ทุกตัวต้อง ≤ เพดานกระเป๋าของขั้นที่ตั้งใจ (Config.BagLevels cap 10/20/40) · เกรด B ต้องใช้ครบทั้ง 5 ต้น
    -- 💰 cash (2026-09-20 · ข้อ 5.1-3 + 5.1-2): ต้นทุน "เงินสด" ต่อการคราฟ 1 ครั้ง — CraftService หักก่อนหักวัตถุดิบ
    --    ⚠️ กฎออกแบบที่ห้ามผิด: cash ≥ RoomDefs.price × Config.SellRefundRate ของเกรดนั้น (SellRefundRate ตอนนี้ 0.5)
    --    ถ้าต่ำกว่านี้ ลูป "คราฟ → วาง → ขาย" กลับมาเป็นกำไร = ก๊อกเงินไม่จำกัด
    --    price ปัจจุบัน F 50 · E 250 · D 1,200 · C 6,000 · B 30,000 ⇒ cash/price = 0.60 / 0.66 / 0.72 / 0.80 / 0.90
    -- F · รวม 5 (กระเป๋า Lv1) · cash 30 ≥ 50×0.5 — เดิม macaron 3 + candy 2
    { grade = 1, cash = 30, cost = {
        MacaronPink = 1, MacaronStem = 1, MacaronRedVelvet = 1,          -- macaron 3 → 1/1/1
        CandyStick = 1, CandyBushes = 1,                                  -- candy 2 → 1/1 (CandyStickFruits 0 — เศษให้ชิ้นแรก)
    } },
    -- E · รวม 18 (Lv1) · cash 165 ≥ 250×0.5 — เดิม macaron 6 + cottoncandy 6 + candy 6
    { grade = 2, cash = 165, cost = {
        MacaronPink = 2, MacaronStem = 2, MacaronRedVelvet = 2,          -- macaron 6 → 2/2/2
        CottonCandyFruits = 2, CandyWood = 2, CottonCandyBush = 2,        -- cottoncandy 6 → 2/2/2
        CandyStick = 2, CandyBushes = 2, CandyStickFruits = 2,            -- candy 6 → 2/2/2
    } },
    -- D · รวม 45 (Lv2) · cash 860 ≥ 1,200×0.5 — เดิม cottoncandy 15 + mint 15 + candy 15
    { grade = 3, cash = 860, cost = {
        CottonCandyFruits = 5, CandyWood = 5, CottonCandyBush = 5,        -- cottoncandy 15 → 5/5/5
        IceCreamMint = 5, BushMint = 5, IceCreamWood = 5,                 -- mint 15 → 5/5/5
        CandyStick = 5, CandyBushes = 5, CandyStickFruits = 5,            -- candy 15 → 5/5/5
    } },
    -- C · รวม 88 (Lv2) · cash 4,800 ≥ 6,000×0.5 — เดิม macaron 18 + mint 18 + orangecake 18 + cottoncandy 17 + candy 17
    { grade = 4, cash = 4800, cost = {
        MacaronPink = 6, MacaronStem = 6, MacaronRedVelvet = 6,          -- macaron 18 → 6/6/6
        IceCreamMint = 6, BushMint = 6, IceCreamWood = 6,                 -- mint 18 → 6/6/6
        CakeStick = 6, OrangeCake = 6, OrangeBushes = 6,                  -- orangecake 18 → 6/6/6
        CottonCandyFruits = 6, CandyWood = 6, CottonCandyBush = 5,        -- cottoncandy 17 → 6/6/5 (เศษ 2 ให้สองชิ้นแรก)
        CandyStick = 6, CandyBushes = 6, CandyStickFruits = 5,            -- candy 17 → 6/6/5
    } },
    -- B · รวม 145 (Lv3 · ครบ 5 ต้น = 15 ชิ้น) · cash 27,000 ≥ 30,000×0.5 — เดิมทุกชนิด 29
    { grade = 5, cash = 27000, cost = {
        MacaronPink = 10, MacaronStem = 10, MacaronRedVelvet = 9,        -- macaron 29 → 10/10/9
        CottonCandyFruits = 10, CandyWood = 10, CottonCandyBush = 9,      -- cottoncandy 29 → 10/10/9
        CandyStick = 10, CandyBushes = 10, CandyStickFruits = 9,          -- candy 29 → 10/10/9
        IceCreamMint = 10, BushMint = 10, IceCreamWood = 9,               -- mint 29 → 10/10/9
        CakeStick = 10, OrangeCake = 10, OrangeBushes = 9,                -- orangecake 29 → 10/10/9
    } },
}
RoomCraftDefs.ByGrade = {}
for _, r in ipairs(RoomCraftDefs.List) do RoomCraftDefs.ByGrade[r.grade] = r end
function RoomCraftDefs.Get(grade) return RoomCraftDefs.ByGrade[grade] end
return RoomCraftDefs
