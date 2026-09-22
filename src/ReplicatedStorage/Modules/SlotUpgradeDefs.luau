-- ต้นทุนปลดล็อกช่องห้องเพิ่ม (เริ่ม 3 ช่อง; Level 1 ปลดถึง 6, Level 2 ปลดถึง 15)
-- ใช้เงินอย่างเดียว ไม่ต้องใช้วัตถุดิบ (ราคาช่อง 7-15 ปรับได้ตามต้องการ)
local SlotUpgradeDefs = {}
SlotUpgradeDefs.List = {
    { target = 4,  cash = 2500 },
    { target = 5,  cash = 12000 },
    { target = 6,  cash = 50000 },
    -- ช่องของต้นไม้ Level 2
    { target = 7,  cash = 150000 },
    { target = 8,  cash = 300000 },
    { target = 9,  cash = 550000 },
    { target = 10, cash = 900000 },
    { target = 11, cash = 1400000 },
    { target = 12, cash = 2000000 },
    { target = 13, cash = 2800000 },
    { target = 14, cash = 3800000 },
    { target = 15, cash = 5000000 },
    -- ช่องของต้นไม้ Level 3 (ปรับราคาได้ตามต้องการ)
    { target = 16, cash = 6500000 },
    { target = 17, cash = 8500000 },
    { target = 18, cash = 11000000 },
    { target = 19, cash = 14000000 },
    { target = 20, cash = 18000000 },
    { target = 21, cash = 23000000 },
    { target = 22, cash = 29000000 },
    { target = 23, cash = 36000000 },
    { target = 24, cash = 45000000 },
    { target = 25, cash = 56000000 },
    { target = 26, cash = 70000000 },
    { target = 27, cash = 87000000 },
    { target = 28, cash = 110000000 },
    { target = 29, cash = 135000000 },
    { target = 30, cash = 165000000 },
    { target = 31, cash = 205000000 },
    { target = 32, cash = 255000000 },
    { target = 33, cash = 315000000 },
    -- ช่องของต้นไม้ Level 4 (ปรับราคาได้ตามต้องการ)
    { target = 34, cash = 390000000 },
    { target = 35, cash = 480000000 },
    { target = 36, cash = 590000000 },
    { target = 37, cash = 730000000 },
    { target = 38, cash = 900000000 },
    { target = 39, cash = 1100000000 },
    { target = 40, cash = 1350000000 },
    { target = 41, cash = 1650000000 },
    { target = 42, cash = 2000000000 },
    -- ช่องของต้นไม้ Level 5 — 📉 อัตราโตต่อช่อง ×1.20 → ×1.12 (เศรษฐกิจ 5.1-1 · CEO อนุมัติ 2026-09-19)
    --    ฐานช่อง 43 คงเดิมที่ 2,400,000,000 · ค่าถัดไป = round(2.4e9 × 1.12^(ช่อง−43)) ปัดหลัก 100,000,000
    --    เหตุผล: ที่ ×1.20 ช่อง 66 ไปจบที่ 160B ขณะที่รายได้ต่อห้องโตช้ากว่านั้นมาก → เวลาคืนทุนของช่องท้าย ๆ
    --    บานเป็นหลายเท่าของช่องต้น ผู้เล่นจึงหยุดซื้อก่อนถึงปลายตาราง · ×1.12 ดึงปลายตารางลงเหลือ 32.6B
    --    (≈ 1/5 ของเดิม) ให้ต้นทุนช่องสุดท้ายยังคืนทุนได้ในช่วงเวลาที่เล่นจริง — ตารางยังโตทุกแถวเหมือนเดิม
    --    ⚠️ ช่อง 4–42 ไม่แตะ ยังเป็นตารางเดิมทุกค่า
    { target = 43, cash = 2400000000 },
    { target = 44, cash = 2700000000 },
    { target = 45, cash = 3000000000 },
    { target = 46, cash = 3400000000 },
    { target = 47, cash = 3800000000 },
    { target = 48, cash = 4200000000 },
    { target = 49, cash = 4700000000 },
    { target = 50, cash = 5300000000 },
    { target = 51, cash = 6000000000 },
    { target = 52, cash = 6700000000 },
    { target = 53, cash = 7500000000 },
    { target = 54, cash = 8400000000 },
    { target = 55, cash = 9400000000 },
    { target = 56, cash = 10500000000 },
    { target = 57, cash = 11700000000 },
    { target = 58, cash = 13100000000 },
    { target = 59, cash = 14700000000 },
    { target = 60, cash = 16500000000 },
    { target = 61, cash = 18500000000 },
    { target = 62, cash = 20700000000 },
    { target = 63, cash = 23200000000 },
    { target = 64, cash = 26000000000 },
    { target = 65, cash = 29100000000 },
    { target = 66, cash = 32600000000 },
}
SlotUpgradeDefs.ByTarget = {}
for _, d in ipairs(SlotUpgradeDefs.List) do SlotUpgradeDefs.ByTarget[d.target] = d end
function SlotUpgradeDefs.Get(target) return SlotUpgradeDefs.ByTarget[target] end
return SlotUpgradeDefs
