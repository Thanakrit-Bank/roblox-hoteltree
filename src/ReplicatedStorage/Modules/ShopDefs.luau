-- นิยามไอเทมที่ขายในร้าน (Shop) — id = ชื่อโมเดลใน workspace."ไอเทมขาย" เป๊ะ (โค้ดใช้ค้นหา ห้ามเปลี่ยน)
-- ⚙️ ราคา/ค่าตัวเลขทุกตัวจูนได้อิสระ (อ้างอิง: อัปเกรดต้นไม้ L2=250K · L3=25M · L4=500M · L5=10B)
local ShopDefs = {}
local ItemTags = require(script.Parent:WaitForChild("ItemTags"))

-- kind: "consumable" = กดใช้แล้วหมดไป · "equip" = ถือไว้แล้วมีผลตลอด (ไม่หมด)
-- effect: heal / speed / light / stamina / harvest
-- 🏷️ tags (2026-08-23): บอกว่าไอเทมทำงานยังไง — ใส่พร้อมกันทั้งสองอันได้ถ้ามีเอฟเฟคทั้งสองแบบ
--    "passive" = แค่ถือไว้ก็มีผล ⇒ **ใส่ช่อง off-hand (มือซ้าย) ได้**
--    "active"  = ต้องกดใช้ ⇒ ต้องถือมือขวา (ช่อง hotbar) เท่านั้น
-- 🏷️ TAG-1 (2026-12-11): PascalCase tags from ItemTags (MainHand/OffHand/Accessory/Harvest/Consumable) added next to
--    the old "passive"/"active" (kept until TAG-3). Slot/usable rules live in ReplicatedStorage.Modules.ItemTags.
--    groups = every material group the tool works on (group stays = the one ShopService reads today).
-- 🏷️ TAG-3a (2026-12-11, CEO item 64): Hoe/Axe = OffHand + Harvest + passive (Torch-like). Old "passive" stays for RequestOffHand.
ShopDefs.List = {
    { id = "ยาเลือด",     name = "Health Potion", desc = "Restore 60 HP instantly.",
      price = 25000,    stack = 20, kind = "consumable", effect = "heal",    value = 60,
      tags = { "active", "Consumable" },
      color = Color3.fromRGB(225, 70, 80) },

    { id = "ยาความเร็ว",  name = "Speed Potion",  desc = "+10 walk speed for 25s.",
      price = 60000,    stack = 20, kind = "consumable", effect = "speed",   value = 10, duration = 25,
      tags = { "active", "Consumable" },
      color = Color3.fromRGB(90, 190, 240) },

    { id = "คบเพลิง",     name = "Torch",         desc = "Lights up the area while held.",
      price = 250000,   stack = 1,  kind = "equip",      effect = "light",   value = 30,
      tags = { "passive", "OffHand" },
      color = Color3.fromRGB(255, 170, 60) },

    { id = "เชือก",       name = "Rope",          desc = "Halves stamina drain while held.",
      price = 800000,   stack = 1,  kind = "equip",      effect = "stamina", value = 0.5,
      tags = { "passive", "Accessory" },
      color = Color3.fromRGB(200, 175, 120) },

    { id = "จอบ",        name = "Hoe",           desc = "Double yield from ground materials (macaron mushroom, cotton candy fruit parts).",
      price = 400000,   stack = 1,  kind = "equip",      effect = "harvest", value = 2, group = "ground",   -- 💲 5.1-5 (2026-09-20): 3,000,000 → 400,000 · คืนทุนจากโบนัสเก็บของในเวลาที่สมเหตุผล
      tags = { "passive", "OffHand", "Harvest" },    -- CEO item 64 (TAG-3a): OffHand passive like the Torch, no longer MainHand
      groups = { "ground", "ore" }, stats = { damage = 0 },   -- CEO Q-N3: Hoe = ground + ore · Q-N5: 0 damage to monsters
      color = Color3.fromRGB(150, 200, 90) },

    { id = "ขวาน",       name = "Axe",           desc = "Double yield from tree materials (candy, mint, orange cake tree parts).",
      price = 600000,   stack = 1,  kind = "equip",      effect = "harvest", value = 2, group = "tree",     -- 💲 5.1-6 (2026-09-20): 8,000,000 → 600,000 (ขวานแพงกว่าจอบเล็กน้อยตามกลุ่มวัตถุดิบที่คุ้มกว่า)
      tags = { "passive", "OffHand", "Harvest" },    -- CEO item 64 (TAG-3a): OffHand passive like the Torch, no longer MainHand
      groups = { "tree" }, stats = { damage = 0 },            -- CEO Q-N3: Axe = trees · Q-N5: 0 damage to monsters
      color = Color3.fromRGB(190, 90, 70) },
    -- 🪄 ของแจก (ไม่ขายในร้าน) · readyTool = เป็น Tool สำเร็จรูปพร้อมสคริปต์ ต้อง clone ทั้งตัว
    --    ห้ามสร้าง Tool ใหม่แล้ว weld โมเดล ไม่งั้น Script/Animation/RemoteFunction ข้างในหาย
    { id = "FlyingCarpet", name = "Flying Carpet", desc = "Ride it to fly around your plot.",
      price = 0, stack = 1, kind = "tool", readyTool = true, hidden = true,
      tags = { "active" },
      color = Color3.fromRGB(150, 90, 200) },
}

ShopDefs.ById = {}
for _, d in ipairs(ShopDefs.List) do ShopDefs.ById[d.id] = d end
function ShopDefs.Get(id) return ShopDefs.ById[id] end

-- ---------- 🏷️ tag ----------
ShopDefs.PASSIVE = "passive"
ShopDefs.ACTIVE  = "active"

-- รับได้ทั้ง def (table) และ id (string)
function ShopDefs.HasTag(idOrDef, tag)
    local def = (type(idOrDef) == "table") and idOrDef or ShopDefs.Get(idOrDef)
    if not def then return false end
    return ItemTags.Has(def, tag)
end

-- สีประจำ tag (UI ใช้ร่วมกันทั้งร้าน/คลัง จะได้สีเดียวกัน)
ShopDefs.TagColor = {
    passive = Color3.fromRGB(90, 165, 235),
    active  = Color3.fromRGB(235, 150, 70),
}

-- คืนลิสต์ tag ตามลำดับคงที่ (passive ก่อน active) — pairs ของ def.tags อาจสลับ
function ShopDefs.TagsOf(idOrDef)
    local out = {}
    if ShopDefs.HasTag(idOrDef, ShopDefs.PASSIVE) then out[#out+1] = ShopDefs.PASSIVE end
    if ShopDefs.HasTag(idOrDef, ShopDefs.ACTIVE)  then out[#out+1] = ShopDefs.ACTIVE  end
    return out
end

-- material id → กลุ่มเครื่องมือที่ให้โบนัส (จอบ = พื้นดิน · ขวาน = ผลไม้บนต้น) — อ่านจาก MaterialDefs.group ที่เดียว
local MaterialDefs = require(script.Parent.MaterialDefs)
ShopDefs.MaterialGroup = {}
for _, m in ipairs(MaterialDefs.List) do ShopDefs.MaterialGroup[m.id] = m.group end

return ShopDefs
