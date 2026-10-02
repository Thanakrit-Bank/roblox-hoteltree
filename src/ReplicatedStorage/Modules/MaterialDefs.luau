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
--   flatOnly = true → ต้นสูง spawn เฉพาะจุดราบ (slopePool ตัดออก) · (2026-09-28) ไม่ใช่ตัวกำหนด "อัตราเกิด" อีกแล้ว — อัตราคุมด้วย zone ใน pickHarvest
--   zone     = โซนจริงใต้ workspace."Hotel Material"."Base Drop" (ต้องตรงตัวอักษร) — pickHarvest สุ่มโซน uniform ก่อน แล้วสุ่มต้นในโซน
--   ⚠️ ห้ามตั้ง flatOnly=true ครบ 5 ต้น ไม่งั้น slopePool ว่าง จุดชันจะไม่เกิดอะไรเลย
MaterialDefs.Trees = {
    { zone = "Sweet Zone", model = "BaseDrop_MacaronMushroom",  itemDrop = "ItemDrop_MacaronMushroom",  primary = "MacaronPink",        group = "ground", flatOnly = false },
    { zone = "Sweet Zone", model = "BaseDrop_CottonCandyFruit", itemDrop = "ItemDrop_CottonCandyFruit", primary = "CottonCandyFruits",  group = "ground", flatOnly = false },
    { zone = "Sweet Zone", model = "BaseDrop_CandyTree",        itemDrop = "ItemDrop_CandyTree",        primary = "CandyStick",         group = "tree",   flatOnly = true  },
    { zone = "Sweet Zone", model = "BaseDrop_MintIceCreamTree", itemDrop = "ItemDrop_MintIceCreamTree", primary = "IceCreamMint",       group = "tree",   flatOnly = true  },
    { zone = "Sweet Zone", model = "BaseDrop_OrangeCakeTree",   itemDrop = "ItemDrop_OrangeCakeTree",   primary = "OrangeCake",         group = "tree",   flatOnly = true  },
    -- 🌳🌳 Base Drop เฟส 2 (2026-09-28 · CEO อนุมัติ dl-027) เปิด 8 โซนใหม่ × 5 ต้น = 40 ต้น · สเปก out/hotelsuite_basedrop_newzones_defs_rin_20260928.md ข้อ 1
    --     5 แถวข้างบน (Sweet Zone) ไม่ถูกแตะแม้ตัวเดียว · group/flatOnly ของ 40 ต้นล่างนี้เดาจากชื่อรุ่น (Rin 4.2) ⇒ verify ด้วย AABB ในก้อน 4
    -- 🌳 Bone Zone
    { zone = "Bone Zone", model = "BaseDrop_SkullFlowerTrio", itemDrop = "ItemDrop_SkullFlowerTrio", primary = "SkullFlowerCluster", group = "ground", flatOnly = false },
    { zone = "Bone Zone", model = "BaseDrop_GiantSkullTree", itemDrop = "ItemDrop_GiantSkullTree", primary = "GiantSkullBone", group = "tree", flatOnly = true },
    { zone = "Bone Zone", model = "BaseDrop_Coffin", itemDrop = "ItemDrop_Coffin", primary = "CoffinLid", group = "ground", flatOnly = false },
    { zone = "Bone Zone", model = "BaseDrop_GhostlightFlower", itemDrop = "ItemDrop_GhostlightFlower", primary = "GhostlightCore", group = "ground", flatOnly = false },
    { zone = "Bone Zone", model = "BaseDrop_HandSkullFlower", itemDrop = "ItemDrop_HandSkullFlower", primary = "HandSkullFingerFlower", group = "ground", flatOnly = false },
    -- 🌳 Duck Zone
    { zone = "Duck Zone", model = "BaseDrop_PoomDuck", itemDrop = "ItemDrop_PoomDuck", primary = "PoomDuckCore", group = "ground", flatOnly = false },
    { zone = "Duck Zone", model = "BaseDrop_DuckPool", itemDrop = "ItemDrop_DuckPool", primary = "DuckPoolDuck", group = "ground", flatOnly = false },
    { zone = "Duck Zone", model = "BaseDrop_GoldenEggTree", itemDrop = "ItemDrop_GoldenEggTree", primary = "GoldenEggCluster", group = "tree", flatOnly = true },
    { zone = "Duck Zone", model = "BaseDrop_DuckMushroom", itemDrop = "ItemDrop_DuckMushroom", primary = "DuckMushroomCap", group = "ground", flatOnly = false },
    { zone = "Duck Zone", model = "BaseDrop_CornStalk", itemDrop = "ItemDrop_CornStalk", primary = "CornCob", group = "ground", flatOnly = false },
    -- 🌳 Cosmic Zone
    { zone = "Cosmic Zone", model = "BaseDrop_AtomisOrb", itemDrop = "ItemDrop_AtomisOrb", primary = "AtomisOrbPurple", group = "ground", flatOnly = false },
    { zone = "Cosmic Zone", model = "BaseDrop_CosmicDelPlant", itemDrop = "ItemDrop_CosmicDelPlant", primary = "DelPlantCore", group = "ground", flatOnly = false },
    { zone = "Cosmic Zone", model = "BaseDrop_SunordStar", itemDrop = "ItemDrop_SunordStar", primary = "SunordCore", group = "ground", flatOnly = false },
    { zone = "Cosmic Zone", model = "BaseDrop_CosmicCapMold", itemDrop = "ItemDrop_CosmicCapMold", primary = "CapMoldSpike", group = "ground", flatOnly = false },
    { zone = "Cosmic Zone", model = "BaseDrop_MoonnyOrb", itemDrop = "ItemDrop_MoonnyOrb", primary = "MoonnyCrystal", group = "ground", flatOnly = false },
    -- 🌳 Garden Zone
    { zone = "Garden Zone", model = "BaseDrop_ReddyCherryTree", itemDrop = "ItemDrop_ReddyCherryTree", primary = "ReddyCherryCluster", group = "tree", flatOnly = true },
    { zone = "Garden Zone", model = "BaseDrop_DuckdelionFlower", itemDrop = "ItemDrop_DuckdelionFlower", primary = "DuckdelionBloom", group = "ground", flatOnly = false },
    { zone = "Garden Zone", model = "BaseDrop_DuckGrapeTree", itemDrop = "ItemDrop_DuckGrapeTree", primary = "DuckGrapeCluster", group = "tree", flatOnly = true },
    { zone = "Garden Zone", model = "BaseDrop_CarrotDog", itemDrop = "ItemDrop_CarrotDog", primary = "CarrotDogBody", group = "ground", flatOnly = false },
    { zone = "Garden Zone", model = "BaseDrop_StrawberryTree", itemDrop = "ItemDrop_StrawberryTree", primary = "StrawberryFruit", group = "tree", flatOnly = true },
    -- 🌳 Beach Zone
    { zone = "Beach Zone", model = "BaseDrop_ShellJa", itemDrop = "ItemDrop_ShellJa", primary = "ShellJaCore", group = "ground", flatOnly = false },
    { zone = "Beach Zone", model = "BaseDrop_RubberRingTree", itemDrop = "ItemDrop_RubberRingTree", primary = "RubberRingFruit", group = "tree", flatOnly = true },
    { zone = "Beach Zone", model = "BaseDrop_CrabPuYes", itemDrop = "ItemDrop_CrabPuYes", primary = "CrabPuBody", group = "ground", flatOnly = false },
    { zone = "Beach Zone", model = "BaseDrop_StarBoard", itemDrop = "ItemDrop_StarBoard", primary = "StarBoardStar", group = "ground", flatOnly = false },
    { zone = "Beach Zone", model = "BaseDrop_CoconutTree", itemDrop = "ItemDrop_CoconutTree", primary = "CoconutFruit", group = "tree", flatOnly = true },
    -- 🌳 Mushroom Zone
    { zone = "Mushroom Zone", model = "BaseDrop_ClawMushroom", itemDrop = "ItemDrop_ClawMushroom", primary = "ClawMushroomCluster", group = "ground", flatOnly = false },
    { zone = "Mushroom Zone", model = "BaseDrop_PurpleStingyMushroom", itemDrop = "ItemDrop_PurpleStingyMushroom", primary = "StingyMushroomCap", group = "ground", flatOnly = false },
    { zone = "Mushroom Zone", model = "BaseDrop_EnmoMushroom", itemDrop = "ItemDrop_EnmoMushroom", primary = "EnmoMushroomCap", group = "ground", flatOnly = false },
    { zone = "Mushroom Zone", model = "BaseDrop_RedvyMushroom", itemDrop = "ItemDrop_RedvyMushroom", primary = "RedvyMushroomCap", group = "ground", flatOnly = false },
    { zone = "Mushroom Zone", model = "BaseDrop_NeoMoMushroom", itemDrop = "ItemDrop_NeoMoMushroom", primary = "NeoMoMushroomGiant", group = "ground", flatOnly = false },
    -- 🌳 Cookie Zone
    { zone = "Cookie Zone", model = "BaseDrop_OroOCookieTree", itemDrop = "ItemDrop_OroOCookieTree", primary = "OroOCookieCluster", group = "tree", flatOnly = true },
    { zone = "Cookie Zone", model = "BaseDrop_RedVelvetCookieTree", itemDrop = "ItemDrop_RedVelvetCookieTree", primary = "RedVelvetCookieCluster", group = "tree", flatOnly = true },
    { zone = "Cookie Zone", model = "BaseDrop_ChoccoMashCookie", itemDrop = "ItemDrop_ChoccoMashCookie", primary = "ChoccoMashCookieCluster", group = "ground", flatOnly = false },
    { zone = "Cookie Zone", model = "BaseDrop_ChocChipTree", itemDrop = "ItemDrop_ChocChipTree", primary = "ChocChipCluster", group = "tree", flatOnly = true },
    { zone = "Cookie Zone", model = "BaseDrop_BlackCookieAndCream", itemDrop = "ItemDrop_BlackCookieAndCream", primary = "BlackCookieLeafCluster", group = "ground", flatOnly = false },
    -- 🌳 Glass Zone
    { zone = "Glass Zone", model = "BaseDrop_GlassBubble", itemDrop = "ItemDrop_GlassBubble", primary = "GlassBubbleCore", group = "ground", flatOnly = false },
    { zone = "Glass Zone", model = "BaseDrop_GlassFlowerPink", itemDrop = "ItemDrop_GlassFlowerPink", primary = "GlassFlowerPinkCluster", group = "ground", flatOnly = false },
    { zone = "Glass Zone", model = "BaseDrop_RedGlassFruit", itemDrop = "ItemDrop_RedGlassFruit", primary = "RedGlassFruitCluster", group = "ground", flatOnly = false },
    { zone = "Glass Zone", model = "BaseDrop_BambooGlass", itemDrop = "ItemDrop_BambooGlass", primary = "BambooGlassStalk", group = "ground", flatOnly = false },
    { zone = "Glass Zone", model = "BaseDrop_BlueGlassDrop", itemDrop = "ItemDrop_BlueGlassDrop", primary = "BlueGlassDropBerry", group = "ground", flatOnly = false },
}

-- 🍬 วัตถุดิบ 15 ชนิด = ชิ้นส่วนของต้นทั้ง 5 (ลำดับในลิสต์ = ลำดับที่ใช้กระจายต้นทุนใน RoomCraftDefs และลำดับที่โชว์ในคลัง)
MaterialDefs.List = {
    -- ต้น MacaronMushroom
    { id = "MacaronPink",       name = "Macaron Pink",       tree = "BaseDrop_MacaronMushroom",  color = Color3.fromRGB(255, 172, 222) },
    { id = "MacaronStem",       name = "Macaron Stem",       tree = "BaseDrop_MacaronMushroom",  color = Color3.fromRGB(235, 215, 175) },
    { id = "MacaronRedVelvet",  name = "Macaron Red Velvet", tree = "BaseDrop_MacaronMushroom",  color = Color3.fromRGB(190,  60,  75) },
    -- ต้น CottonCandyFruit
    { id = "CottonCandyFruits", name = "Cotton Candy Fruits",tree = "BaseDrop_CottonCandyFruit", color = Color3.fromRGB(255, 110, 140) },
    { id = "CandyWood",         name = "Candy Wood",         tree = "BaseDrop_CottonCandyFruit", color = Color3.fromRGB(150, 105,  70) },
    { id = "CottonCandyBush",   name = "Cotton Candy Bush",  tree = "BaseDrop_CottonCandyFruit", color = Color3.fromRGB(245, 160, 205) },
    -- ต้น CandyTree
    { id = "CandyStick",        name = "Candy Stick",        tree = "BaseDrop_CandyTree",        color = Color3.fromRGB(240, 235, 225) },
    { id = "CandyBushes",       name = "Candy Bushes",       tree = "BaseDrop_CandyTree",        color = Color3.fromRGB( 70, 210,  90) },
    { id = "CandyStickFruits",  name = "Candy Stick Fruits", tree = "BaseDrop_CandyTree",        color = Color3.fromRGB(235,  60,  90) },
    -- ต้น MintIceCreamTree
    { id = "IceCreamMint",      name = "Ice Cream Mint",     tree = "BaseDrop_MintIceCreamTree", color = Color3.fromRGB(120, 230, 200) },
    { id = "BushMint",          name = "Bush Mint",          tree = "BaseDrop_MintIceCreamTree", color = Color3.fromRGB( 90, 195, 150) },
    { id = "IceCreamWood",      name = "Ice Cream Wood",     tree = "BaseDrop_MintIceCreamTree", color = Color3.fromRGB(205, 165, 120) },
    -- ต้น OrangeCakeTree (OrangeBushes เป็น Model ที่มี Union 2 ชิ้น — นับเป็นไอเทมเดียวทั้งก้อน)
    { id = "CakeStick",         name = "Cake Stick",         tree = "BaseDrop_OrangeCakeTree",   color = Color3.fromRGB(200, 150,  95) },
    { id = "OrangeCake",        name = "Orange Cake",        tree = "BaseDrop_OrangeCakeTree",   color = Color3.fromRGB(255, 140,  40) },
    { id = "OrangeBushes",      name = "Orange Bushes",      tree = "BaseDrop_OrangeCakeTree",   color = Color3.fromRGB(250, 190,  90) },
    -- 🍬🍬 Base Drop เฟส 2 (2026-09-28 · CEO อนุมัติ dl-027) ชิ้นลูกของ 40 ต้นใหม่ = 122 id · สเปก out/hotelsuite_basedrop_newzones_defs_rin_20260928.md ข้อ 2
    --     15 id ข้างบน (คลังผู้เล่น + RoomCraftDefs.cost) ไม่ถูกแตะแม้ตัวเดียว · ไม่มี id ใหม่ชนกับ 15 id เดิม (ตรวจแล้ว)
    --     color เป็น placeholder เดาจากชื่อ (Rin 4.4) · RubberRingTree / PurpleStingyMushroom มีลูก 4 ชิ้น (TreePieces นับจากจำนวนแถวจริง)
    -- 🌳 Bone Zone
    { id = "SkullFlowerCluster", name = "Skull Flower Cluster", tree = "BaseDrop_SkullFlowerTrio", color = Color3.fromRGB(230, 225, 210) },
    { id = "SkullFlowerStem", name = "Skull Flower Stem", tree = "BaseDrop_SkullFlowerTrio", color = Color3.fromRGB(120, 170, 110) },
    { id = "SkullFlowerCone", name = "Skull Flower Cone", tree = "BaseDrop_SkullFlowerTrio", color = Color3.fromRGB(200, 80, 90) },
    { id = "GiantSkullBone", name = "Giant Skull Bone", tree = "BaseDrop_GiantSkullTree", color = Color3.fromRGB(235, 230, 215) },
    { id = "GiantSkullWood", name = "Giant Skull Wood", tree = "BaseDrop_GiantSkullTree", color = Color3.fromRGB(95, 65, 45) },
    { id = "GiantSkullLeaf", name = "Giant Skull Leaf", tree = "BaseDrop_GiantSkullTree", color = Color3.fromRGB(90, 140, 80) },
    { id = "CoffinLid", name = "Coffin Lid", tree = "BaseDrop_Coffin", color = Color3.fromRGB(70, 45, 35) },
    { id = "CoffinBody", name = "Coffin Body", tree = "BaseDrop_Coffin", color = Color3.fromRGB(55, 35, 28) },
    { id = "CoffinBase", name = "Coffin Base", tree = "BaseDrop_Coffin", color = Color3.fromRGB(40, 28, 22) },
    { id = "GhostlightPetal", name = "Ghostlight Petal", tree = "BaseDrop_GhostlightFlower", color = Color3.fromRGB(190, 255, 225) },
    { id = "GhostlightBud", name = "Ghostlight Bud", tree = "BaseDrop_GhostlightFlower", color = Color3.fromRGB(150, 230, 190) },
    { id = "GhostlightCore", name = "Ghostlight Core", tree = "BaseDrop_GhostlightFlower", color = Color3.fromRGB(210, 255, 190) },
    { id = "HandSkullBase", name = "Hand Skull Base", tree = "BaseDrop_HandSkullFlower", color = Color3.fromRGB(225, 215, 195) },
    { id = "HandSkullFingerFlower", name = "Hand Skull Finger Flower", tree = "BaseDrop_HandSkullFlower", color = Color3.fromRGB(235, 150, 180) },
    { id = "HandSkullArmStem", name = "Hand Skull Arm Stem", tree = "BaseDrop_HandSkullFlower", color = Color3.fromRGB(130, 160, 110) },
    -- 🌳 Duck Zone
    { id = "PoomDuckNeo", name = "Poom Duck Neo", tree = "BaseDrop_PoomDuck", color = Color3.fromRGB(255, 225, 90) },
    { id = "PoomDuckStud", name = "Poom Duck Stud", tree = "BaseDrop_PoomDuck", color = Color3.fromRGB(255, 235, 140) },
    { id = "PoomDuckCore", name = "Poom Duck Core", tree = "BaseDrop_PoomDuck", color = Color3.fromRGB(255, 210, 60) },
    { id = "DuckPoolPlant", name = "Duck Pool Plant", tree = "BaseDrop_DuckPool", color = Color3.fromRGB(110, 190, 100) },
    { id = "DuckPoolWater", name = "Duck Pool Water", tree = "BaseDrop_DuckPool", color = Color3.fromRGB(110, 195, 245) },
    { id = "DuckPoolDuck", name = "Duck Pool Duck", tree = "BaseDrop_DuckPool", color = Color3.fromRGB(255, 220, 80) },
    { id = "GoldenEggBush", name = "Golden Egg Bush", tree = "BaseDrop_GoldenEggTree", color = Color3.fromRGB(120, 175, 95) },
    { id = "GoldenEggCluster", name = "Golden Egg Cluster", tree = "BaseDrop_GoldenEggTree", color = Color3.fromRGB(255, 215, 90) },
    { id = "GoldenEggWood", name = "Golden Egg Wood", tree = "BaseDrop_GoldenEggTree", color = Color3.fromRGB(110, 80, 55) },
    { id = "DuckMushroomDuck", name = "Duck Mushroom Duck", tree = "BaseDrop_DuckMushroom", color = Color3.fromRGB(255, 220, 80) },
    { id = "DuckMushroomEyes", name = "Duck Mushroom Eyes", tree = "BaseDrop_DuckMushroom", color = Color3.fromRGB(40, 40, 45) },
    { id = "DuckMushroomCap", name = "Duck Mushroom Cap", tree = "BaseDrop_DuckMushroom", color = Color3.fromRGB(235, 90, 90) },
    { id = "CornHusk", name = "Corn Husk", tree = "BaseDrop_CornStalk", color = Color3.fromRGB(150, 205, 95) },
    { id = "CornCob", name = "Corn Cob", tree = "BaseDrop_CornStalk", color = Color3.fromRGB(250, 210, 70) },
    { id = "CornKernel", name = "Corn Kernel", tree = "BaseDrop_CornStalk", color = Color3.fromRGB(255, 225, 110) },
    -- 🌳 Cosmic Zone
    { id = "AtomisCore", name = "Atomis Core", tree = "BaseDrop_AtomisOrb", color = Color3.fromRGB(220, 220, 255) },
    { id = "AtomisRing", name = "Atomis Ring", tree = "BaseDrop_AtomisOrb", color = Color3.fromRGB(150, 190, 255) },
    { id = "AtomisOrbPurple", name = "Atomis Orb Purple", tree = "BaseDrop_AtomisOrb", color = Color3.fromRGB(170, 90, 220) },
    { id = "DelPlantFlower", name = "Del Plant Flower", tree = "BaseDrop_CosmicDelPlant", color = Color3.fromRGB(190, 140, 255) },
    { id = "DelPlantCore", name = "Del Plant Core", tree = "BaseDrop_CosmicDelPlant", color = Color3.fromRGB(130, 90, 200) },
    { id = "DelPlantStem", name = "Del Plant Stem", tree = "BaseDrop_CosmicDelPlant", color = Color3.fromRGB(90, 150, 120) },
    { id = "SunordPetal", name = "Sunord Petal", tree = "BaseDrop_SunordStar", color = Color3.fromRGB(255, 205, 90) },
    { id = "SunordFlower", name = "Sunord Flower", tree = "BaseDrop_SunordStar", color = Color3.fromRGB(255, 180, 60) },
    { id = "SunordCore", name = "Sunord Core", tree = "BaseDrop_SunordStar", color = Color3.fromRGB(255, 225, 140) },
    { id = "CapMoldSpike", name = "Cap Mold Spike", tree = "BaseDrop_CosmicCapMold", color = Color3.fromRGB(120, 220, 210) },
    { id = "CapMoldRight", name = "Cap Mold Right", tree = "BaseDrop_CosmicCapMold", color = Color3.fromRGB(90, 180, 180) },
    { id = "CapMoldLeft", name = "Cap Mold Left", tree = "BaseDrop_CosmicCapMold", color = Color3.fromRGB(90, 180, 180) },
    { id = "MoonnyCrystal", name = "Moonny Crystal", tree = "BaseDrop_MoonnyOrb", color = Color3.fromRGB(190, 225, 255) },
    { id = "MoonnyFace", name = "Moonny Face", tree = "BaseDrop_MoonnyOrb", color = Color3.fromRGB(235, 240, 250) },
    { id = "MoonnyStem", name = "Moonny Stem", tree = "BaseDrop_MoonnyOrb", color = Color3.fromRGB(140, 160, 190) },
    -- 🌳 Garden Zone
    { id = "ReddyCherryCluster", name = "Reddy Cherry Cluster", tree = "BaseDrop_ReddyCherryTree", color = Color3.fromRGB(210, 40, 60) },
    { id = "ReddyCherryBerry", name = "Reddy Cherry Berry", tree = "BaseDrop_ReddyCherryTree", color = Color3.fromRGB(230, 60, 80) },
    { id = "ReddyCherryStem", name = "Reddy Cherry Stem", tree = "BaseDrop_ReddyCherryTree", color = Color3.fromRGB(100, 150, 90) },
    { id = "DuckdelionBloom", name = "Duckdelion Bloom", tree = "BaseDrop_DuckdelionFlower", color = Color3.fromRGB(250, 220, 80) },
    { id = "DuckdelionLeaf", name = "Duckdelion Leaf", tree = "BaseDrop_DuckdelionFlower", color = Color3.fromRGB(110, 175, 90) },
    { id = "DuckdelionStem", name = "Duckdelion Stem", tree = "BaseDrop_DuckdelionFlower", color = Color3.fromRGB(130, 160, 100) },
    { id = "DuckGrapeCluster", name = "Duck Grape Cluster", tree = "BaseDrop_DuckGrapeTree", color = Color3.fromRGB(120, 60, 160) },
    { id = "DuckGrapeStem", name = "Duck Grape Stem", tree = "BaseDrop_DuckGrapeTree", color = Color3.fromRGB(95, 140, 80) },
    { id = "DuckGrapeLeaf", name = "Duck Grape Leaf", tree = "BaseDrop_DuckGrapeTree", color = Color3.fromRGB(100, 170, 85) },
    { id = "CarrotDogEar", name = "Carrot Dog Ear", tree = "BaseDrop_CarrotDog", color = Color3.fromRGB(240, 150, 60) },
    { id = "CarrotDogBody", name = "Carrot Dog Body", tree = "BaseDrop_CarrotDog", color = Color3.fromRGB(240, 140, 50) },
    { id = "CarrotDogTop", name = "Carrot Dog Top", tree = "BaseDrop_CarrotDog", color = Color3.fromRGB(110, 175, 90) },
    { id = "StrawberryFruit", name = "Strawberry Fruit", tree = "BaseDrop_StrawberryTree", color = Color3.fromRGB(230, 40, 70) },
    { id = "StrawberryFlower", name = "Strawberry Flower", tree = "BaseDrop_StrawberryTree", color = Color3.fromRGB(255, 240, 245) },
    { id = "StrawberryStem", name = "Strawberry Stem", tree = "BaseDrop_StrawberryTree", color = Color3.fromRGB(95, 150, 85) },
    -- 🌳 Beach Zone
    { id = "ShellJaLeft", name = "Shell Ja Left", tree = "BaseDrop_ShellJa", color = Color3.fromRGB(250, 235, 210) },
    { id = "ShellJaRight", name = "Shell Ja Right", tree = "BaseDrop_ShellJa", color = Color3.fromRGB(250, 235, 210) },
    { id = "ShellJaCore", name = "Shell Ja Core", tree = "BaseDrop_ShellJa", color = Color3.fromRGB(255, 200, 210) },
    { id = "RubberRingFlower", name = "Rubber Ring Flower", tree = "BaseDrop_RubberRingTree", color = Color3.fromRGB(255, 190, 210) },
    { id = "RubberRingFruit", name = "Rubber Ring Fruit", tree = "BaseDrop_RubberRingTree", color = Color3.fromRGB(255, 120, 140) },
    { id = "RubberRingBranch", name = "Rubber Ring Branch", tree = "BaseDrop_RubberRingTree", color = Color3.fromRGB(110, 80, 60) },
    { id = "RubberRingTrunk", name = "Rubber Ring Trunk", tree = "BaseDrop_RubberRingTree", color = Color3.fromRGB(95, 65, 45) },
    { id = "CrabPuBody", name = "Crab Pu Body", tree = "BaseDrop_CrabPuYes", color = Color3.fromRGB(230, 110, 70) },
    { id = "CrabPuEyeRight", name = "Crab Pu Eye Right", tree = "BaseDrop_CrabPuYes", color = Color3.fromRGB(40, 40, 45) },
    { id = "CrabPuEyeLeft", name = "Crab Pu Eye Left", tree = "BaseDrop_CrabPuYes", color = Color3.fromRGB(40, 40, 45) },
    { id = "StarBoardStar", name = "Star Board Star", tree = "BaseDrop_StarBoard", color = Color3.fromRGB(255, 215, 80) },
    { id = "StarBoardCore", name = "Star Board Core", tree = "BaseDrop_StarBoard", color = Color3.fromRGB(250, 180, 90) },
    { id = "StarBoardRim", name = "Star Board Rim", tree = "BaseDrop_StarBoard", color = Color3.fromRGB(240, 150, 70) },
    { id = "CoconutFruit", name = "Coconut Fruit", tree = "BaseDrop_CoconutTree", color = Color3.fromRGB(150, 110, 75) },
    { id = "CoconutTrunk", name = "Coconut Trunk", tree = "BaseDrop_CoconutTree", color = Color3.fromRGB(120, 85, 55) },
    { id = "CoconutLeaf", name = "Coconut Leaf", tree = "BaseDrop_CoconutTree", color = Color3.fromRGB(95, 165, 85) },
    -- 🌳 Mushroom Zone
    { id = "ClawMushroomCluster", name = "Claw Mushroom Cluster", tree = "BaseDrop_ClawMushroom", color = Color3.fromRGB(200, 70, 70) },
    { id = "ClawMushroomGiant", name = "Claw Mushroom Giant", tree = "BaseDrop_ClawMushroom", color = Color3.fromRGB(180, 60, 60) },
    { id = "ClawMushroomStem", name = "Claw Mushroom Stem", tree = "BaseDrop_ClawMushroom", color = Color3.fromRGB(235, 225, 210) },
    { id = "StingyMushroomCap", name = "Stingy Mushroom Cap", tree = "BaseDrop_PurpleStingyMushroom", color = Color3.fromRGB(160, 80, 190) },
    { id = "StingyMushroomGlow", name = "Stingy Mushroom Glow", tree = "BaseDrop_PurpleStingyMushroom", color = Color3.fromRGB(210, 150, 255) },
    { id = "StingyMushroomStem", name = "Stingy Mushroom Stem", tree = "BaseDrop_PurpleStingyMushroom", color = Color3.fromRGB(230, 220, 235) },
    { id = "StingyMushroomExtra", name = "Stingy Mushroom Extra", tree = "BaseDrop_PurpleStingyMushroom", color = Color3.fromRGB(130, 60, 160) },
    { id = "EnmoMushroomGlow", name = "Enmo Mushroom Glow", tree = "BaseDrop_EnmoMushroom", color = Color3.fromRGB(130, 220, 200) },
    { id = "EnmoMushroomCap", name = "Enmo Mushroom Cap", tree = "BaseDrop_EnmoMushroom", color = Color3.fromRGB(70, 190, 170) },
    { id = "EnmoMushroomStem", name = "Enmo Mushroom Stem", tree = "BaseDrop_EnmoMushroom", color = Color3.fromRGB(225, 225, 215) },
    { id = "RedvyMushroomStem", name = "Redvy Mushroom Stem", tree = "BaseDrop_RedvyMushroom", color = Color3.fromRGB(235, 225, 210) },
    { id = "RedvyMushroomCap", name = "Redvy Mushroom Cap", tree = "BaseDrop_RedvyMushroom", color = Color3.fromRGB(210, 45, 55) },
    { id = "RedvyMushroomSpore", name = "Redvy Mushroom Spore", tree = "BaseDrop_RedvyMushroom", color = Color3.fromRGB(240, 200, 205) },
    { id = "NeoMoMushroomGiant", name = "Neo Mo Mushroom Giant", tree = "BaseDrop_NeoMoMushroom", color = Color3.fromRGB(100, 110, 210) },
    { id = "NeoMoMushroomMini", name = "Neo Mo Mushroom Mini", tree = "BaseDrop_NeoMoMushroom", color = Color3.fromRGB(140, 150, 230) },
    { id = "NeoMoMushroomStipe", name = "Neo Mo Mushroom Stipe", tree = "BaseDrop_NeoMoMushroom", color = Color3.fromRGB(230, 230, 235) },
    -- 🌳 Cookie Zone
    { id = "OroOCookieCluster", name = "Oro O Cookie Cluster", tree = "BaseDrop_OroOCookieTree", color = Color3.fromRGB(175, 125, 80) },
    { id = "OroOCookieBunch", name = "Oro O Cookie Bunch", tree = "BaseDrop_OroOCookieTree", color = Color3.fromRGB(190, 140, 90) },
    { id = "OroOCookieTrunk", name = "Oro O Cookie Trunk", tree = "BaseDrop_OroOCookieTree", color = Color3.fromRGB(100, 70, 45) },
    { id = "RedVelvetCookieCluster", name = "Red Velvet Cookie Cluster", tree = "BaseDrop_RedVelvetCookieTree", color = Color3.fromRGB(150, 30, 50) },
    { id = "RedVelvetCookieBunch", name = "Red Velvet Cookie Bunch", tree = "BaseDrop_RedVelvetCookieTree", color = Color3.fromRGB(170, 45, 65) },
    { id = "RedVelvetCookieTrunk", name = "Red Velvet Cookie Trunk", tree = "BaseDrop_RedVelvetCookieTree", color = Color3.fromRGB(95, 60, 45) },
    { id = "ChoccoMashCookieCluster", name = "Chocco Mash Cookie Cluster", tree = "BaseDrop_ChoccoMashCookie", color = Color3.fromRGB(95, 60, 40) },
    { id = "ChoccoMashCookieBar", name = "Chocco Mash Cookie Bar", tree = "BaseDrop_ChoccoMashCookie", color = Color3.fromRGB(80, 50, 35) },
    { id = "ChoccoMashMarshmallow", name = "Chocco Mash Marshmallow", tree = "BaseDrop_ChoccoMashCookie", color = Color3.fromRGB(255, 250, 240) },
    { id = "ChocChipVanillaWood", name = "Choc Chip Vanilla Wood", tree = "BaseDrop_ChocChipTree", color = Color3.fromRGB(225, 205, 160) },
    { id = "ChocChipCluster", name = "Choc Chip Cluster", tree = "BaseDrop_ChocChipTree", color = Color3.fromRGB(210, 180, 130) },
    { id = "ChocChipDessertBit", name = "Choc Chip Dessert Bit", tree = "BaseDrop_ChocChipTree", color = Color3.fromRGB(80, 55, 35) },
    { id = "BlackCookieStripe", name = "Black Cookie Stripe", tree = "BaseDrop_BlackCookieAndCream", color = Color3.fromRGB(50, 40, 38) },
    { id = "BlackCookieLeafCluster", name = "Black Cookie Leaf Cluster", tree = "BaseDrop_BlackCookieAndCream", color = Color3.fromRGB(65, 50, 45) },
    { id = "BlackCookieCreamStick", name = "Black Cookie Cream Stick", tree = "BaseDrop_BlackCookieAndCream", color = Color3.fromRGB(245, 240, 230) },
    -- 🌳 Glass Zone
    { id = "GlassBubbleFlower", name = "Glass Bubble Flower", tree = "BaseDrop_GlassBubble", color = Color3.fromRGB(200, 240, 255) },
    { id = "GlassBubbleCore", name = "Glass Bubble Core", tree = "BaseDrop_GlassBubble", color = Color3.fromRGB(170, 225, 250) },
    { id = "GlassBubbleBrick", name = "Glass Bubble Brick", tree = "BaseDrop_GlassBubble", color = Color3.fromRGB(140, 200, 230) },
    { id = "GlassFlowerPinkGiant", name = "Glass Flower Pink Giant", tree = "BaseDrop_GlassFlowerPink", color = Color3.fromRGB(255, 180, 210) },
    { id = "GlassFlowerPinkNeon", name = "Glass Flower Pink Neon", tree = "BaseDrop_GlassFlowerPink", color = Color3.fromRGB(255, 120, 180) },
    { id = "GlassFlowerPinkCluster", name = "Glass Flower Pink Cluster", tree = "BaseDrop_GlassFlowerPink", color = Color3.fromRGB(255, 200, 220) },
    { id = "RedGlassFruitStem", name = "Red Glass Fruit Stem", tree = "BaseDrop_RedGlassFruit", color = Color3.fromRGB(110, 160, 120) },
    { id = "RedGlassFruitBrick", name = "Red Glass Fruit Brick", tree = "BaseDrop_RedGlassFruit", color = Color3.fromRGB(200, 60, 60) },
    { id = "RedGlassFruitCluster", name = "Red Glass Fruit Cluster", tree = "BaseDrop_RedGlassFruit", color = Color3.fromRGB(220, 70, 70) },
    { id = "BambooGlassSlash", name = "Bamboo Glass Slash", tree = "BaseDrop_BambooGlass", color = Color3.fromRGB(160, 215, 150) },
    { id = "BambooGlassTip", name = "Bamboo Glass Tip", tree = "BaseDrop_BambooGlass", color = Color3.fromRGB(190, 235, 180) },
    { id = "BambooGlassStalk", name = "Bamboo Glass Stalk", tree = "BaseDrop_BambooGlass", color = Color3.fromRGB(140, 200, 110) },
    { id = "BlueGlassDropAccent", name = "Blue Glass Drop Accent", tree = "BaseDrop_BlueGlassDrop", color = Color3.fromRGB(150, 200, 245) },
    { id = "BlueGlassDropStem", name = "Blue Glass Drop Stem", tree = "BaseDrop_BlueGlassDrop", color = Color3.fromRGB(110, 170, 150) },
    { id = "BlueGlassDropBerry", name = "Blue Glass Drop Berry", tree = "BaseDrop_BlueGlassDrop", color = Color3.fromRGB(90, 160, 240) },
    -- 💎 Core 8 ระดับ (2026-10-02 · Blueprint Craft M1 · PLAN_FINAL_v2 §3.6) — ได้จาก Stone Ore (OreService M3) ไม่ใช่จากต้น
    --     group = "core" · ไม่มี tree/zone ⇒ ลูปดัชนีข้างล่างไม่ใส่เข้า TreePieces/HarvestZone (ต้นสุ่มได้ Core ไม่ได้)
    --     id = CoreTierDefs.Tiers[t].id (Core_F … Core_SS) — ห้ามใช้ชื่อเพลส "F Ore" (มีช่องว่าง)
    { id = "Core_F",  name = "Core F",  group = "core", color = Color3.fromRGB(170, 170, 170) },
    { id = "Core_E",  name = "Core E",  group = "core", color = Color3.fromRGB(120, 200, 120) },
    { id = "Core_D",  name = "Core D",  group = "core", color = Color3.fromRGB(90, 160, 240) },
    { id = "Core_C",  name = "Core C",  group = "core", color = Color3.fromRGB(170, 100, 230) },
    { id = "Core_B",  name = "Core B",  group = "core", color = Color3.fromRGB(240, 90, 160) },
    { id = "Core_A",  name = "Core A",  group = "core", color = Color3.fromRGB(250, 150, 50) },
    { id = "Core_S",  name = "Core S",  group = "core", color = Color3.fromRGB(250, 215, 60) },
    { id = "Core_SS", name = "Core SS", group = "core", color = Color3.fromRGB(255, 80, 70) },
}

MaterialDefs.ById = {}
MaterialDefs.TreeByModel = {}         -- ชื่อต้น → แถวใน MaterialDefs.Trees
MaterialDefs.HarvestModelToId = {}    -- ชื่อต้น → id ชิ้น "หลัก" (ชื่อ/สีบน prompt ของต้น)
MaterialDefs.HarvestModels = {}       -- รายชื่อต้นสำหรับสุ่ม 5 ชื่อ (สุ่มเท่ากันทุกชนิด) — ชื่อต้นต้องไม่ซ้ำในลิสต์นี้
MaterialDefs.TreePieces = {}          -- ชื่อต้น → { id ของชิ้นส่วนทุกชิ้น } · กด E ที่ต้น = สุ่ม 1 ชิ้นจากลิสต์นี้ โอกาสเท่ากัน
-- 🌳 [ชื่อต้น] → bool · key เป็น "ชื่อโมเดล" ไม่ใช่ id (pickHarvest / slopePool ส่งชื่อโมเดลมา)
MaterialDefs.HarvestFlatOnly = {}
-- 🌏 (2026-09-28 · CEO dl-027) โซนของต้น — "ทุกโซนรวม Sweet Zone อัตราเกิดรวมเท่ากัน" = 1/9 ต่อโซน
--    แทนสูตรเดิม 2 ถัง (tree/ground ถ่วงด้วย Config.HarvestTreeShare) ซึ่งทำให้ Sweet Zone เหลือ 16.3% เมื่อเปิด 8 โซนใหม่
MaterialDefs.HarvestZone = {}         -- [ชื่อต้น] → ชื่อโซน
MaterialDefs.Zones = {}               -- รายชื่อโซนเรียงตามที่เจอใน Trees (ไม่ซ้ำ)
MaterialDefs.ZoneTrees = {}           -- [ชื่อโซน] → { ชื่อต้นในโซนนั้น }
for _, t in ipairs(MaterialDefs.Trees) do
    MaterialDefs.TreeByModel[t.model] = t
    table.insert(MaterialDefs.HarvestModels, t.model)
    MaterialDefs.TreePieces[t.model] = {}
    if type(t.flatOnly) ~= "boolean" then   -- กันแถวใหม่ที่ลืมใส่: นิ่งๆ กลายเป็น false → ต้นสูงไปงอกบนเนิน + treeShare เพี้ยน
        warn(("[MaterialDefs] %s ไม่ได้ระบุ flatOnly — ใช้ false (เกิดได้ทั้งราบ/ชัน)"):format(t.model))
    end
    MaterialDefs.HarvestFlatOnly[t.model] = t.flatOnly and true or false
    -- 🌏 โซน: แถวที่ลืมใส่ zone จะถูกโยนเข้าโซน "?" (โซนพิเศษ 1 ถัง) — ส่งเสียงไว้ ไม่ปล่อยให้อัตราต่อโซนเพี้ยนเงียบ
    if type(t.zone) ~= "string" or t.zone == "" then
        warn(("[MaterialDefs] %s ไม่ได้ระบุ zone — เข้าโซน '?' ทำให้อัตราเกิดต่อโซนเพี้ยน"):format(t.model))
    end
    local zn = (type(t.zone) == "string" and t.zone ~= "") and t.zone or "?"
    MaterialDefs.HarvestZone[t.model] = zn
    if not MaterialDefs.ZoneTrees[zn] then
        MaterialDefs.ZoneTrees[zn] = {}
        table.insert(MaterialDefs.Zones, zn)
    end
    table.insert(MaterialDefs.ZoneTrees[zn], t.model)
end
for _, m in ipairs(MaterialDefs.List) do
    m.icon = m.id
    local t = MaterialDefs.TreeByModel[m.tree]
    if m.group == "core" then
        -- 💎 Core: ไม่ผูกต้นโดยตั้งใจ (ได้จาก Stone Ore) — ไม่ warn ไม่เข้า TreePieces
        if m.tree ~= nil or m.zone ~= nil then
            warn(("[MaterialDefs] Core %s ต้องไม่มี tree/zone — ตัดออกจาก TreePieces แล้ว"):format(m.id))
        end
    elseif not t then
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
    if MaterialDefs.ById[m.id] then   -- R5: id ซ้ำ (เช่น Core_* ชนวัตถุดิบ) — แถวหลังทับแถวแรกเงียบๆ ไม่ได้
        warn(("[MaterialDefs] R5 id '%s' ซ้ำใน MaterialDefs.List"):format(m.id))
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
