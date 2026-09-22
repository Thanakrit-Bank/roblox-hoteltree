-- นิยามวัตถุดิบที่เก็บได้
local MaterialDefs = {}

-- 🍬 ชุดขนม 5 ชนิด · craft v2 (2026-09-13): ของดรอป 1 ชิ้นให้วัตถุดิบสุ่ม 1–5 (ดู MaterialService) — ไม่มี perCollect แล้ว
--   model    = ต้นที่ spawn บนลาน (ชื่อใน workspace."Drop material")
--   itemDrop = โฟลเดอร์ของดรอป (workspace."Item drop material".<itemDrop>) — ลูกทุกตัว (2–3 แบบ) = โมเดลที่สุ่มตกบนพื้น
--   dropPart = ชิ้นในโฟลเดอร์นั้นที่ใช้ทำไอคอน + ของในมือ + ชิ้นที่ลอยเข้าตัวตอนเก็บ
--   icon     = ชื่อใน ReplicatedStorage.MaterialModels (MaterialService สร้างตอน Init — ใช้ id)
--   group    = เครื่องมือที่ให้โบนัส (จอบ ground / ขวาน tree — ShopDefs.MaterialGroup อ่านจากนี่)
--   flatOnly = true = ต้นสูง spawn ได้แค่จุด "พื้นราบ" (MaterialService:427 ตัดออกจาก slopePool)
--              และนับเป็นฝั่ง "ต้นไม้" ของ Config.HarvestTreeShare (pickHarvest:100) · false = เกิดได้ทั้งราบ/ชัน
MaterialDefs.HarvestFolder = "Drop material"
MaterialDefs.DropFolder    = "Item drop material"
MaterialDefs.List = {
    { id = "macaron",     name = "Macaron",        model = "DropMaterial_MacaronMushroom",  itemDrop = "ItemDrop_MacaronMushroom",  dropPart = "MacaronPink",       color = Color3.fromRGB(255, 172, 222), group = "ground", flatOnly = false },
    { id = "cottoncandy", name = "Cotton Candy",   model = "DropMaterial_CottonCandyFruit", itemDrop = "ItemDrop_CottonCandyFruit", dropPart = "CottonCandyFruits", color = Color3.fromRGB(255, 110, 140), group = "ground", flatOnly = false },
    { id = "candy",       name = "Candy Stick",    model = "DropMaterial_CandyTree",        itemDrop = "ItemDrop_CandyTree",        dropPart = "CandyStickFruits",  color = Color3.fromRGB(70, 210, 90),   group = "tree",   flatOnly = true  },
    { id = "mint",        name = "Mint Ice Cream", model = "DropMaterial_MintIceCreamTree", itemDrop = "ItemDrop_MintIceCreamTree", dropPart = "IceCreamMint",      color = Color3.fromRGB(120, 230, 200), group = "tree",   flatOnly = true  },
    { id = "orangecake",  name = "Orange Cake",    model = "DropMaterial_OrangeCakeTree",   itemDrop = "ItemDrop_OrangeCakeTree",   dropPart = "OrangeCake",        color = Color3.fromRGB(255, 140, 40),  group = "tree",   flatOnly = true  },
}

MaterialDefs.ById = {}
MaterialDefs.HarvestModelToId = {}   -- ชื่อต้น → material id ที่ได้เมื่อเก็บ
MaterialDefs.HarvestModels = {}      -- รายชื่อต้นสำหรับสุ่ม (สุ่มเท่ากันทุกชนิด)
-- 🌳 [ชื่อต้น] → bool · key เป็น "ชื่อโมเดล" ไม่ใช่ id (MaterialService:100, :427 ส่งชื่อโมเดลมา)
--   จุดราบ: pickHarvest แยกพูลด้วยตารางนี้ → ต้นไม้รวม Config.HarvestTreeShare (0.6) ที่เหลือ 0.4 ⇒ ~20% เท่ากันทุกชนิด
--   จุดชัน: slopePool เก็บเฉพาะตัวที่ไม่ flat-only → ต้นไม้ไม่ไปงอกบนเนิน (ห้าม true ครบ 5 ชนิด ไม่งั้น slopePool ว่าง จุดชันไม่เกิดอะไรเลย)
MaterialDefs.HarvestFlatOnly = {}
for _, m in ipairs(MaterialDefs.List) do
    m.icon = m.id
    MaterialDefs.ById[m.id] = m
    MaterialDefs.HarvestModelToId[m.model] = m.id
    table.insert(MaterialDefs.HarvestModels, m.model)
    if type(m.flatOnly) ~= "boolean" then   -- กันแถวใหม่ที่ลืมใส่: นิ่งๆ กลายเป็น false → ต้นสูงไปงอกบนเนิน + treeShare เพี้ยน
        warn(("[MaterialDefs] %s ไม่ได้ระบุ flatOnly — ใช้ false (เกิดได้ทั้งราบ/ชัน)"):format(m.model))
    end
    MaterialDefs.HarvestFlatOnly[m.model] = m.flatOnly and true or false   -- สร้างจาก List → เปลี่ยนชื่อโมเดลแล้ว key ไม่หลุดเป็น nil เงียบๆ
end

function MaterialDefs.Get(id) return MaterialDefs.ById[id] end

return MaterialDefs
