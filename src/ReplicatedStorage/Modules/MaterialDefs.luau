-- นิยามวัตถุดิบที่เก็บได้
local MaterialDefs = {}

-- 🍬 craft v3 (2026-09-26 · CEO): "ต้นยัง 5 ชนิด แต่ของดรอปแตกเป็นชิ้นส่วนของต้น" ⇒ วัตถุดิบ 15 ชนิด
--   id   = ชื่อชิ้นส่วนของโมเดลต้นตรงๆ (key คลังผู้เล่น / คีย์สูตรคราฟ / ชื่อไอคอน — ห้ามเปลี่ยนโดยไม่แก้ 3 จุดพร้อมกัน
--          MaterialDefs.List · RoomCraftDefs.cost · MaterialService.LEGACY_IDS)
--   tree = ชื่อโมเดลต้นที่ชิ้นนี้หลุดออกมา (workspace."Drop material".Sweet Zone.<tree>) — ต้นยังเกิดแค่ 5 ชนิดเหมือนเดิม
--   icon = id (MaterialService สร้าง ReplicatedStorage.MaterialModels[id] ตอน Init จากชิ้นชื่อเดียวกัน)
--   model/itemDrop/group/flatOnly = คุณสมบัติของ "ต้น" — เติมให้อัตโนมัติจาก MaterialDefs.Trees ตอนโหลด (อย่ากรอกซ้ำในแถวไอเทม)
MaterialDefs.HarvestFolder = "Drop material"
MaterialDefs.DropFolder    = "Item drop material"

-- 🌳 ต้น 5 ชนิด (ตัวที่ spawn บนลาน) — primary = ชิ้น "หลัก" ของต้นนั้น ใช้เป็นชื่อ/สีบน prompt ของต้น + ปลายทาง migrate ของเก่า
--   flatOnly = true → ต้นสูง spawn เฉพาะจุดราบ (slopePool ตัดออก) และนับเป็นฝั่ง "ต้นไม้" ของ Config.HarvestTreeShare
--   ⚠️ ห้ามตั้ง flatOnly=true ครบ 5 ต้น ไม่งั้น slopePool ว่าง จุดชันจะไม่เกิดอะไรเลย
MaterialDefs.Trees = {
    { model = "DropMaterial_MacaronMushroom",  itemDrop = "ItemDrop_MacaronMushroom",  primary = "MacaronPink",        group = "ground", flatOnly = false },
    { model = "DropMaterial_CottonCandyFruit", itemDrop = "ItemDrop_CottonCandyFruit", primary = "CottonCandyFruits",  group = "ground", flatOnly = false },
    { model = "DropMaterial_CandyTree",        itemDrop = "ItemDrop_CandyTree",        primary = "CandyStick",         group = "tree",   flatOnly = true  },
    { model = "DropMaterial_MintIceCreamTree", itemDrop = "ItemDrop_MintIceCreamTree", primary = "IceCreamMint",       group = "tree",   flatOnly = true  },
    { model = "DropMaterial_OrangeCakeTree",   itemDrop = "ItemDrop_OrangeCakeTree",   primary = "OrangeCake",         group = "tree",   flatOnly = true  },
}

-- 🍬 วัตถุดิบ 15 ชนิด = ชิ้นส่วนของต้นทั้ง 5 (ลำดับในลิสต์ = ลำดับที่ใช้กระจายต้นทุนใน RoomCraftDefs และลำดับที่โชว์ในคลัง)
MaterialDefs.List = {
    -- ต้น MacaronMushroom
    { id = "MacaronPink",       name = "Macaron Pink",       tree = "DropMaterial_MacaronMushroom",  color = Color3.fromRGB(255, 172, 222) },
    { id = "MacaronStem",       name = "Macaron Stem",       tree = "DropMaterial_MacaronMushroom",  color = Color3.fromRGB(235, 215, 175) },
    { id = "MacaronRedVelvet",  name = "Macaron Red Velvet", tree = "DropMaterial_MacaronMushroom",  color = Color3.fromRGB(190,  60,  75) },
    -- ต้น CottonCandyFruit
    { id = "CottonCandyFruits", name = "Cotton Candy Fruits",tree = "DropMaterial_CottonCandyFruit", color = Color3.fromRGB(255, 110, 140) },
    { id = "CandyWood",         name = "Candy Wood",         tree = "DropMaterial_CottonCandyFruit", color = Color3.fromRGB(150, 105,  70) },
    { id = "CottonCandyBush",   name = "Cotton Candy Bush",  tree = "DropMaterial_CottonCandyFruit", color = Color3.fromRGB(245, 160, 205) },
    -- ต้น CandyTree
    { id = "CandyStick",        name = "Candy Stick",        tree = "DropMaterial_CandyTree",        color = Color3.fromRGB(240, 235, 225) },
    { id = "CandyBushes",       name = "Candy Bushes",       tree = "DropMaterial_CandyTree",        color = Color3.fromRGB( 70, 210,  90) },
    { id = "CandyStickFruits",  name = "Candy Stick Fruits", tree = "DropMaterial_CandyTree",        color = Color3.fromRGB(235,  60,  90) },
    -- ต้น MintIceCreamTree
    { id = "IceCreamMint",      name = "Ice Cream Mint",     tree = "DropMaterial_MintIceCreamTree", color = Color3.fromRGB(120, 230, 200) },
    { id = "BushMint",          name = "Bush Mint",          tree = "DropMaterial_MintIceCreamTree", color = Color3.fromRGB( 90, 195, 150) },
    { id = "IceCreamWood",      name = "Ice Cream Wood",     tree = "DropMaterial_MintIceCreamTree", color = Color3.fromRGB(205, 165, 120) },
    -- ต้น OrangeCakeTree (OrangeBushes เป็น Model ที่มี Union 2 ชิ้น — นับเป็นไอเทมเดียวทั้งก้อน)
    { id = "CakeStick",         name = "Cake Stick",         tree = "DropMaterial_OrangeCakeTree",   color = Color3.fromRGB(200, 150,  95) },
    { id = "OrangeCake",        name = "Orange Cake",        tree = "DropMaterial_OrangeCakeTree",   color = Color3.fromRGB(255, 140,  40) },
    { id = "OrangeBushes",      name = "Orange Bushes",      tree = "DropMaterial_OrangeCakeTree",   color = Color3.fromRGB(250, 190,  90) },
}

MaterialDefs.ById = {}
MaterialDefs.TreeByModel = {}         -- ชื่อต้น → แถวใน MaterialDefs.Trees
MaterialDefs.HarvestModelToId = {}    -- ชื่อต้น → id ชิ้น "หลัก" (ชื่อ/สีบน prompt ของต้น)
MaterialDefs.HarvestModels = {}       -- รายชื่อต้นสำหรับสุ่ม 5 ชื่อ (สุ่มเท่ากันทุกชนิด) — ชื่อต้นต้องไม่ซ้ำในลิสต์นี้
MaterialDefs.TreePieces = {}          -- ชื่อต้น → { id ของชิ้นส่วนทุกชิ้น } · กด E ที่ต้น = สุ่ม 1 ชิ้นจากลิสต์นี้ โอกาสเท่ากัน
-- 🌳 [ชื่อต้น] → bool · key เป็น "ชื่อโมเดล" ไม่ใช่ id (pickHarvest / slopePool ส่งชื่อโมเดลมา)
MaterialDefs.HarvestFlatOnly = {}
for _, t in ipairs(MaterialDefs.Trees) do
    MaterialDefs.TreeByModel[t.model] = t
    table.insert(MaterialDefs.HarvestModels, t.model)
    MaterialDefs.TreePieces[t.model] = {}
    if type(t.flatOnly) ~= "boolean" then   -- กันแถวใหม่ที่ลืมใส่: นิ่งๆ กลายเป็น false → ต้นสูงไปงอกบนเนิน + treeShare เพี้ยน
        warn(("[MaterialDefs] %s ไม่ได้ระบุ flatOnly — ใช้ false (เกิดได้ทั้งราบ/ชัน)"):format(t.model))
    end
    MaterialDefs.HarvestFlatOnly[t.model] = t.flatOnly and true or false
end
for _, m in ipairs(MaterialDefs.List) do
    m.icon = m.id
    local t = MaterialDefs.TreeByModel[m.tree]
    if not t then
        -- ชิ้นที่ไม่ผูกต้น = ไม่มีทางดรอปได้เลย (แต่ยังโชว์ในคลัง/สูตรได้) — ดังนั้นต้องส่งเสียง ไม่ปล่อยพังเงียบ
        warn(("[MaterialDefs] %s ระบุ tree='%s' ที่ไม่มีใน MaterialDefs.Trees — ชิ้นนี้จะไม่มีต้นให้ดรอป"):format(m.id, tostring(m.tree)))
    else
        m.model    = t.model      -- คง field ชื่อเดิมไว้ (โค้ด/สเปกเก่าบางจุดอ่าน m.model)
        m.itemDrop = t.itemDrop
        m.group    = t.group      -- ShopDefs.MaterialGroup อ่านจากนี่ (โบนัสจอบ/ขวาน = คุณสมบัติของต้น)
        m.flatOnly = t.flatOnly
        local pieces = MaterialDefs.TreePieces[t.model]
        pieces[#pieces + 1] = m.id
    end
    MaterialDefs.ById[m.id] = m
end
for _, t in ipairs(MaterialDefs.Trees) do
    -- primary ต้องเป็น id ที่มีจริงและอยู่ใต้ต้นนั้น ไม่งั้น prompt ของต้นจะไม่มีชื่อ/สี และ LEGACY_IDS จะย้ายของไปที่ว่าง
    if MaterialDefs.ById[t.primary] and MaterialDefs.ById[t.primary].tree == t.model then
        MaterialDefs.HarvestModelToId[t.model] = t.primary
    else
        local first = MaterialDefs.TreePieces[t.model][1]
        warn(("[MaterialDefs] %s: primary '%s' ไม่ใช่ชิ้นของต้นนี้ — ใช้ '%s' แทน"):format(t.model, tostring(t.primary), tostring(first)))
        MaterialDefs.HarvestModelToId[t.model] = first
    end
    if #MaterialDefs.TreePieces[t.model] == 0 then
        warn(("[MaterialDefs] %s ไม่มีชิ้นส่วนใน MaterialDefs.List เลย — กด E ที่ต้นนี้จะไม่ได้ของดรอป"):format(t.model))
    end
end

function MaterialDefs.Get(id) return MaterialDefs.ById[id] end

return MaterialDefs
