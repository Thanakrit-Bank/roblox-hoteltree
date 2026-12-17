-- จัดการข้อมูลผู้เล่นด้วย ProfileStore (session locking + auto-save จริง)
-- DataService.Get(player) คืน Profile.Data (รูปแบบเดิม: Cash, Plot.Slots, Stats, LastLogout)
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local SSS = game:GetService("ServerScriptService")
local Config = require(RS.Modules.Config)
local ProfileStore = require(SSS.ProfileStore)
local BlueprintDefs = require(RS.Modules.BlueprintDefs)   -- โมดูลข้อมูลล้วน (ไม่ require อะไรกลับ) · ยกขึ้นมาก่อน migrateSchema เพราะขั้น v5 ใช้ตอนโหลด (S4)
local ItemTags = require(RS.Modules.ItemTags)            -- data only, no requires at load (TAG-2 migrateV7 + template slots)

local DataService = {}

local PROFILE_TEMPLATE = {
    Cash = Config.StartingCash,
    CashFrac = 0,                   -- เศษทศนิยมของรายได้ออฟไลน์ที่ยังไม่ครบ 1 — ทบรอบหน้า (EconomyService.OnPlayerReady) ให้ Cash เป็นจำนวนเต็มเสมอ
    Plot = { Slots = {}, UnlockedSlots = Config.StartingSlots, TreeLevel = 1 },
    Inventory = {},                 -- คลังวัตถุดิบ (key = material id ตาม MaterialDefs — เพิ่มตอนเก็บ)
    RoomItems = {},                 -- ไอเทมห้องที่ซื้อแล้วรอวาง [gradeStr]=count
    ShopItems = {},                 -- ไอเทมที่ซื้อจากร้าน (key = id ตาม ShopDefs)
    BagLevel = 1,                   -- ระดับกระเป๋า (Config.BagLevels) — cap ต่อชนิด + จำนวนช่องพก
    RollerLevel = 1,                -- ระดับแท่นสุ่มห้อง (Config.RollerLevels) — ตัวคูณโชคเกรดห้อง
    RollsSinceRare = 0,             -- 🎯 pity: สุ่มติดกันกี่ครั้งแล้วยังไม่ได้เกรดหายาก (Config.Pity) — ได้แล้วรีเซ็ต 0 · โปรไฟล์เก่า Reconcile เติมให้เป็น 0
    Stats = { Playtime = 0, Built = 0 },
    LastLogout = 0,                 -- 0 = ผู้เล่นใหม่ (ยังไม่เคยเซฟ) -> ไม่คิดรายได้ออฟไลน์
    -- ⬇️ 3 ตัวนี้ ToolService สร้างเองตอนใช้มาตลอด (`:312-313`, `:185`) — ยกขึ้นมาประกาศใน template ให้ Reconcile เติมให้โปรไฟล์เก่า
    --    (โค้ดที่สร้างเองใน ToolService คงไว้เหมือนเดิม ไม่ได้ถอด — กันโปรไฟล์ที่โหลดมาก่อน Reconcile รอบนี้)
    Carried = {},                   -- ชุดที่พกติดตัว (key "material:<id>" / "shop:<id>" / "<grade>_<modelId>")
    SeenItems = {},                 -- ชนิดที่เคยอยู่ในคลังแล้ว (ใช้แยก "ของที่เพิ่งได้มาใหม่จริง ๆ")
    OffHand = false,                -- ไอเทมมือซ้าย · false = ไม่ถืออะไร
                                    --   ⚠️ ใช้ false ไม่ใช่ nil เพราะ template ของ ProfileStore เก็บค่า nil ไม่ได้ (เท่ากับไม่มี field)
                                    --   false เป็น falsy เหมือน nil ⇒ ทุกจุดที่เช็ค `if profile.OffHand` / `if id then` ทำงานเหมือนเดิมทุกประการ
    -- 📘 Blueprint craft (v4 · CEO W3/C2/C6 2 ต.ค. 2026) — ไม่มี nil (บทเรียน OffHand) · ไม่มีตัวนับ pity ใด ๆ
    Learned = {},                                     -- สูตรที่ปลดแล้ว [bpId]=true ถาวร (ไม่มีทางกลับเป็น false) · ทุกโซนรวม Sweet ต้องได้จากดรอป (CEO 12 ต.ค. 2026 · ขั้น v6)
    Blueprints = {},                                  -- ใบ Blueprint ที่ถือแต่ยังไม่ใช้ [bpId]=จำนวน · เหลือ 0 = ลบคีย์
    CraftStats = { Rooms = 0, Vip = 0, Recycled = 0 }, -- ตัวนับสถิติคราฟ/VIP/รีไซเคิล
    -- ⚔️ ITEMTAG-V2 §4.1 (TAG-2): equipment slots (false = empty, no nil in a template), per-copy weapons, uid counter
    Equipment = (function() local t = {}; for _, s in ipairs(ItemTags.SLOTS) do t[s] = false end; return t end)(),
    Weapons = {},                   -- [uid] = { d = "<WeaponDefs id>", l = <level >= 1> }
    NextUid = 1,                    -- per-profile uid counter, only ever increases
    Hotbar = { false, false, false, false, false },   -- SM-1 (v8): slot 1..5 -> item key or false = empty; Carried = set(Hotbar)
    Version = 9,                    -- 🔢 schema version ของโปรไฟล์ (ดู migrateSchema ข้างล่าง) — ต้องเท่า SCHEMA_VERSION เสมอ
}

-- 🔢 migration ตาม schema version — จุดเดียวของทั้งเกมที่ไต่เวอร์ชันข้อมูลผู้เล่น (เรียกหลัง Reconcile เสมอ)
-- วิธีเพิ่มขั้นใหม่: เขียน `if v < N then ...ย้ายข้อมูล...; v = N end` ต่อท้าย แล้วขยับทั้ง SCHEMA_VERSION และ PROFILE_TEMPLATE.Version เป็น N
-- ⚠️ ห้ามเปลี่ยนความหมาย field เดิม · ห้ามลบของผู้เล่นในนี้ เว้นแต่ CEO อนุมัติชัดแจ้งโดยระบุ field ทีละตัว — migration ที่ทำข้อมูลหาย กู้คืนไม่ได้
--    ข้อยกเว้นที่อนุมัติแล้ว: v4 (CEO W3 2 ต.ค. 2026) ล้างห้อง + สูตร L1–L7 ตาม PLAN_FINAL_v2 §4.1 · field อื่นทั้งหมดคงค่าเดิม
--                            v5 (dl-034 · CEO 11 ต.ค. 2026) ใบ Blueprint ในกระเป๋า → Learned แล้วล้าง Blueprints + คีย์ blueprint: ใน Carried/SeenItems · Learned เดิมไม่แตะ
--                            v6 (CEO 12 ต.ค. 2026) ลบ Learned.bp_zone_Sweet ที่ได้ฟรีจาก template/v4 L5 · คีย์อื่นใน Learned ไม่แตะ
-- หมายเหตุขอบเขตรอบแรก: โปรไฟล์ก่อนมี Version จะถูก Reconcile เติมเป็น 1 ไปแล้ว ⇒ แยกจากโปรไฟล์ใหม่ไม่ได้
-- ซึ่งไม่เป็นไร เพราะ v0→v1 ไม่มีการย้ายข้อมูลเลย (เพิ่ม field ล้วน ๆ ซึ่ง Reconcile จัดการครบ) — ตั้งแต่ v2 ไปจะแยกได้ชัด
local SCHEMA_VERSION = 9   -- BAG-V3 (17 Dec 2026): bag categories (v9 = log only, no data moves). v8 = SM-1 Hotbar order (decision 73)

-- 🔢 ขั้น v5 (dl-034 · Inventory v2 S4) แยกเป็นฟังก์ชันให้ harness เทสตรงได้ (_QA.MigrateV5) → learned, dropped, zones
--    learned = โซนที่เพิ่งเรียน · dropped = ใบที่ถูกล้าง: ใบส่วนเกิน / ใบของโซนที่เรียนแล้ว / id ไม่ valid หรือจำนวนไม่ใช่เลข ≥ 1 (นับคีย์ละ 1) / คีย์ blueprint: ใน Carried+SeenItems
--    zones = "<Zone> Zone" ของโซนที่เพิ่งเรียน เรียงตาม BlueprintDefs.List · Learned ที่มีอยู่แล้วไม่ลบไม่เปลี่ยน
local function migrateV5(data)
    local learned, dropped, zones, newly = 0, 0, {}, {}
    if type(data.Learned) ~= "table" then data.Learned = {} end
    if type(data.Blueprints) == "table" then
        for bpId, c in pairs(data.Blueprints) do
            local n = tonumber(c)
            n = (n and n == n and n < math.huge) and math.floor(n) or 0
            if BlueprintDefs.ById[bpId] and n >= 1 then
                if data.Learned[bpId] ~= true then
                    data.Learned[bpId] = true; newly[bpId] = true; learned += 1; n -= 1
                end
                dropped += n
            else
                dropped += 1
            end
        end
    end
    data.Blueprints = {}
    for _, f in ipairs({ "Carried", "SeenItems" }) do
        local t = data[f]
        if type(t) == "table" then
            local drop = {}
            for k in pairs(t) do if type(k) == "string" and k:sub(1, 10) == "blueprint:" then drop[#drop + 1] = k end end
            for _, k in ipairs(drop) do t[k] = nil end
            dropped += #drop
        end
    end
    for _, bp in ipairs(BlueprintDefs.List) do
        if newly[bp.id] then zones[#zones + 1] = bp.zone .. " Zone" end
    end
    return learned, dropped, zones
end

-- 🔢 ขั้น v6 (CEO 12 ต.ค. 2026 · Sweet ไม่ฟรีแล้ว) แยกเป็นฟังก์ชันให้ harness เทสตรงได้ (_QA.MigrateV6) → removed (0/1)
--    ลบ bp_zone_Sweet ทุกโปรไฟล์ที่ < v6 โดยไม่แยกที่มา: ถึง v5 ไม่มีโปรไฟล์ไหนได้ Sweet จากดรอปจริงได้เลย
--    (template + Reconcile ใส่ Sweet ให้ทุกคนตั้งแต่ v4 ⇒ harvest ข้ามการทอยเพราะ DropIfLearned=false · /givebp ตอบ ALREADY_LEARNED · v5 ข้ามโซนที่เรียนแล้ว)
local function migrateV6(data)
    if type(data.Learned) ~= "table" then data.Learned = {}; return 0 end
    if data.Learned.bp_zone_Sweet == nil then return 0 end
    data.Learned.bp_zone_Sweet = nil
    return 1
end

-- 🔢 v7 (ITEMTAG-V2 §4.4 · TAG-2, 11 Dec 2026): old off-hand + Hoe/Axe -> Equipment slots, Carried drops equipment and trims to 5.
--    TAG-3a (CEO item 64): Hoe/Axe are OffHand passive items; auto-equip fills an empty OffHand only, MainHand is never touched.
--    Pure function, harness entry _QA.MigrateV7. Called only by migrateSchema at load (TAG-3b, SCHEMA_VERSION 7), never later in a session.
--    Builds new tables in locals and assigns them at the end; Version = 7 is the last write, so an error part-way leaves a v6 profile.
--    Returns { offhandMoved = slot | false, offhandOrphan = boolean, hoeAxeAutoEquipped = shop id | false, carriedDropped = number }.
local V7_CARRIED_MAX = 5
local V7_AUTO_OFFHAND = { "ขวาน", "จอบ" }    -- Axe first if both (design §4.4 step 3; ShopDefs harvest value is 2 for both)
-- v7 one-time hotbar trim rank (lower = kept first; untagged keys = 1). Rooms carry "active", so today they rank with
-- consumables. The CEO has not confirmed where rooms rank: change this one table to move them (TAG-3b).
local V7_TRIM_RANK = { Consumable = 0, active = 0 }
local function v7TrimRank(def)
    local r = 1
    for tag, rank in pairs(V7_TRIM_RANK) do
        if rank < r and ItemTags.Has(def, tag) then r = rank end
    end
    return r
end

-- TAG-5 (CEO item 69): live hotbar cap, same keep order as the v7 trim. Keys past `max` leave Carried only;
-- the units stay in the bag. Returns the number of keys removed.
function DataService.TrimCarried(carried, max)
    if type(carried) ~= "table" then return 0 end
    local keys = {}
    for key in pairs(carried) do keys[#keys + 1] = key end
    if #keys <= max then return 0 end
    local pri = {}
    for _, key in ipairs(keys) do pri[key] = v7TrimRank(ItemTags.Get(tostring(key))) end
    table.sort(keys, function(x, y)
        if pri[x] ~= pri[y] then return pri[x] < pri[y] end
        return tostring(x) < tostring(y)
    end)
    for i = max + 1, #keys do carried[keys[i]] = nil end
    return #keys - max
end

local function migrateV7(data)
    local log = { offhandMoved = false, offhandOrphan = false, hoeAxeAutoEquipped = false, carriedDropped = 0 }
    if type(data) ~= "table" or (tonumber(data.Version) or 0) >= 7 then return log end
    -- 1. fresh Equipment table (never the template table); keep any valid ref already there
    local oldEquip = type(data.Equipment) == "table" and data.Equipment or {}
    local equip = {}
    for _, slot in ipairs(ItemTags.SLOTS) do
        local ref = oldEquip[slot]
        equip[slot] = (type(ref) == "string" and ref ~= "") and ref or false
    end
    local shop = {}
    for id, c in pairs(type(data.ShopItems) == "table" and data.ShopItems or {}) do shop[id] = c end
    local function take(id)
        local n = tonumber(shop[id]) or 0
        if n < 1 then return false end
        n -= 1
        shop[id] = n >= 1 and n or nil
        return true
    end
    -- 2. old off-hand moves by its new tag (home slot); no unit in ShopItems = orphan, nothing moves
    local o = data.OffHand
    if type(o) == "string" and o ~= "" then
        local slot = ItemTags.HomeSlot(ItemTags.Get("shop:" .. o))
        if slot and equip[slot] == false and take(o) then
            equip[slot] = "shop:" .. o
            log.offhandMoved = slot
        else
            log.offhandOrphan = true
        end
    end
    -- 3. Hoe/Axe auto-equip into an EMPTY OffHand only (CEO item 64): never replaces a Torch or anything already there, never touches MainHand
    if equip.OffHand == false then
        for _, id in ipairs(V7_AUTO_OFFHAND) do
            local def = ItemTags.Get("shop:" .. id)
            if ItemTags.Has(def, ItemTags.T.Harvest) and ItemTags.HomeSlot(def) == "OffHand" and take(id) then
                equip.OffHand = "shop:" .. id
                log.hoeAxeAutoEquipped = id
                break
            end
        end
    end
    -- 4. Carried (set [key] = true): drop equipped and equipment-tagged keys (CEO items 65/67), add nothing; if more than 5 are left,
    --    keep 5: Consumable/active keys first, then the rest, each group by name (one-time trim for old saves; Shino's rule, not CEO's)
    local equipped = {}
    for _, ref in pairs(equip) do if ref then equipped[ref] = true end end
    local oldCarried = type(data.Carried) == "table" and data.Carried or {}
    local kept = {}
    for key in pairs(oldCarried) do
        if type(key) == "string" and (equipped[key] or ItemTags.IsEquipment(ItemTags.Get(key))) then
            log.carriedDropped += 1
        else
            kept[#kept + 1] = key
        end
    end
    local pri = {}
    for _, key in ipairs(kept) do
        pri[key] = v7TrimRank(ItemTags.Get(tostring(key)))
    end
    table.sort(kept, function(x, y)
        if pri[x] ~= pri[y] then return pri[x] < pri[y] end
        return tostring(x) < tostring(y)
    end)
    local carried = {}
    for i, key in ipairs(kept) do
        if i <= V7_CARRIED_MAX then carried[key] = oldCarried[key] else log.carriedDropped += 1 end
    end
    -- 5-6. assign; no weapon copies are created
    data.ShopItems = shop
    data.Equipment = equip
    data.Carried = carried
    if type(data.Weapons) ~= "table" then data.Weapons = {} end
    local nextUid = tonumber(data.NextUid)
    if not nextUid or nextUid < 1 then data.NextUid = 1 end
    data.OffHand = false
    data.Version = 7
    return log
end

-- 🔢 v8 (SAVE-MIG §2.1-2.3, SM-1, 12 Dec 2026; CEO decision 73): hotbar order lives in the save.
--    Hotbar[1..5] = item key ("material:<id>" | "shop:<id>" | "room:<grade>_<modelId>") or false (empty; no nil in a template).
--    Hotbar is the source of truth; Carried stays beside it as the derived set of the non-false Hotbar keys (v7 rollback safety).
--    Both functions are pure on `data` (harness: _QA.MigrateV8 / _QA.ReconcileHotbar). Bag units are never touched here.
local HOTBAR_SLOTS = 5
-- same order as TrimCarried / the v7 trim: v7TrimRank first (Consumable/active = 0), then key name ascending; no pairs() order
local function hotbarSort(keys)
    local pri = {}
    for _, key in ipairs(keys) do pri[key] = v7TrimRank(ItemTags.Get(key)) end
    table.sort(keys, function(x, y)
        if pri[x] ~= pri[y] then return pri[x] < pri[y] end
        return x < y
    end)
end
local function equippedSet(data)
    local s = {}
    if type(data.Equipment) == "table" then
        for _, ref in pairs(data.Equipment) do if type(ref) == "string" and ref ~= "" then s[ref] = true end end
    end
    return s
end
-- a key a hotbar slot may hold: a material:/shop:/room: string that is not equipped and not equipment-tagged (blueprint: never matches)
local function hotbarKeyOk(key, equipped)
    if type(key) ~= "string" then return false end
    if not (key:match("^material:.") or key:match("^shop:.") or key:match("^room:.")) then return false end
    if equipped[key] then return false end
    return not ItemTags.IsEquipment(ItemTags.Get(key))
end
-- default "owned now": count > 0 in the matching bag table and the id is known to ItemTags (unknown ids leave the bar, units stay)
local function hotbarOwned(data, key)
    local kind, id = key:match("^(%a+):(.+)$")
    local t = (kind == "material" and data.Inventory) or (kind == "shop" and data.ShopItems) or (kind == "room" and data.RoomItems) or nil
    if type(t) ~= "table" then return false end
    local n = tonumber(t[id])
    return n ~= nil and n > 0 and ItemTags.Get(key) ~= nil
end

-- v7 -> v8: Hotbar[1..5] = the Carried keys (no equipment) in hotbarSort order; keys past 5 leave Carried only (decision 69).
--    Version = 8 is the last write, so an error part-way leaves a v7 profile. Returns { placed, hotbarDropped, order = {keys} }.
local function migrateV8(data)
    local log = { placed = 0, hotbarDropped = 0, order = {} }
    if type(data) ~= "table" or (tonumber(data.Version) or 0) >= 8 then return log end
    local equipped = equippedSet(data)
    local keys = {}
    for key, val in pairs(type(data.Carried) == "table" and data.Carried or {}) do
        if val and hotbarKeyOk(key, equipped) then keys[#keys + 1] = key end
    end
    hotbarSort(keys)
    local hotbar, carried = {}, {}
    for i = 1, HOTBAR_SLOTS do
        local key = keys[i]
        hotbar[i] = key or false
        if key then carried[key] = true; log.order[#log.order + 1] = key end
    end
    log.placed = #log.order
    log.hotbarDropped = math.max(0, #keys - HOTBAR_SLOTS)
    data.Hotbar = hotbar
    data.Carried = carried
    data.Version = 8
    return log
end

-- every load (after migrate) and after a v7 rollback: keeps the invariant, never a migration, never touches Version or bag units.
--    Bad slot (not a string, equipment, blueprint:, equipped, unowned, unknown id) -> false. Duplicate -> lowest slot keeps it.
--    Carried key missing from Hotbar -> first empty slot in hotbarSort order; no empty slot -> leaves Carried. Carried = set(Hotbar).
--    owned(data, key) is optional (default hotbarOwned). Returns { cleared, added, dropped }.
local function reconcileHotbar(data, owned)
    local log = { cleared = 0, added = 0, dropped = 0 }
    if type(data) ~= "table" then return log end
    owned = owned or hotbarOwned
    local equipped = equippedSet(data)
    local old = type(data.Hotbar) == "table" and data.Hotbar or {}
    local hotbar, seen, onBar = {}, {}, {}
    for i = 1, HOTBAR_SLOTS do
        local key = old[i]
        hotbar[i] = false
        if key ~= nil and key ~= false then
            onBar[key] = true
            if hotbarKeyOk(key, equipped) and not seen[key] and owned(data, key) then
                hotbar[i] = key; seen[key] = true
            else
                log.cleared += 1
            end
        end
    end
    local extra = {}
    for key, val in pairs(type(data.Carried) == "table" and data.Carried or {}) do
        if not seen[key] and not onBar[key] then   -- a key already counted as cleared on the bar is not counted again
            if val and hotbarKeyOk(key, equipped) and owned(data, key) then extra[#extra + 1] = key else log.dropped += 1 end
        end
    end
    hotbarSort(extra)
    for _, key in ipairs(extra) do
        local slot = nil
        for i = 1, HOTBAR_SLOTS do if hotbar[i] == false then slot = i; break end end
        if slot then hotbar[slot] = key; seen[key] = true; log.added += 1 else log.dropped += 1 end
    end
    local carried = {}
    for i = 1, HOTBAR_SLOTS do local key = hotbar[i]; if key then carried[key] = true end end
    data.Hotbar = hotbar
    data.Carried = carried
    return log
end

-- v8 -> v9 (BAG-V3, CEO 17 Dec 2026): bag categories are derived from item tags, so nothing moves and nothing is deleted.
--    BagLevel stays as stored (levels are off, CEO Q4). Over a new cap = keep everything (grandfather, Q5).
--    Pure on `data` (harness: _QA.MigrateV9). Version = 9 is the last write. Returns { used = {cat=n}, over = {cat=true} }.
local function migrateV9(data)
    local log = { used = {}, over = {} }
    if type(data) ~= "table" or (tonumber(data.Version) or 0) >= 9 then return log end
    local BagCategories = require(RS.Modules.BagCategories)
    for cat, u in pairs(BagCategories.Usage(data)) do
        log.used[cat] = u.used
        if u.over then log.over[cat] = true end
    end
    data.Version = 9
    return log
end

local function migrateSchema(data)
    if type(data) ~= "table" then return end
    local v = tonumber(data.Version) or 0
    if v < 1 then
        v = 1   -- v0 = โปรไฟล์ก่อนมี Version — field ที่ขาด (Carried/SeenItems/OffHand) Reconcile เติมให้แล้ว ไม่ต้องทำอะไรเพิ่ม
    end
    if v < 2 then   -- ห้องพักธรรมดา-N → StandardRoomN (CEO 29 ก.ย.) คีย์คลัง + ห้องที่วางแล้ว + ช่องพก/ของเคยเห็น
        local function ren(s) return (s:gsub("_ห้องพักธรรมดา%-", "_StandardRoom", 1)) end
        local items = {}
        for k, c in pairs(data.RoomItems or {}) do local nk = ren(k); items[nk] = (items[nk] or 0) + c end
        data.RoomItems = items
        for _, t in ipairs({ data.Carried or {}, data.SeenItems or {} }) do
            local moved = {}
            for k, val in pairs(t) do if type(k) == "string" and ren(k) ~= k then moved[k] = val end end
            for k, val in pairs(moved) do t[k] = nil; t[ren(k)] = val end
        end
        for _, s in pairs((data.Plot or {}).Slots or {}) do
            if type(s) == "table" and type(s.modelId) == "string" then s.modelId = (s.modelId:gsub("^ห้องพักธรรมดา%-", "StandardRoom", 1)) end
        end
        v = 2
    end
    if v < 3 then   -- ตัดเกรด SSS (9) เหลือ 8 เกรด F–SS (CEO 1 ต.ค. 2026) ⇒ ของเกรด 9 ทุกชิ้นกลายเป็น SS (8) — ห้ามของหาย
        local function down(k) return (k:gsub("^9_", "8_", 1)) end   -- แตะแค่คำนำหน้า ASCII "9_" — ชื่อโมเดลภาษาไทยไม่ถูกตัด
        local items = {}
        for k, c in pairs(data.RoomItems or {}) do
            local nk = type(k) == "string" and down(k) or k
            items[nk] = (items[nk] or 0) + (tonumber(c) or 0)   -- "9_X" + "8_X" รวมจำนวนเข้าคีย์เดียว
        end
        data.RoomItems = items
        for _, t in ipairs({ data.Carried or {}, data.SeenItems or {} }) do
            local moved = {}
            for k, val in pairs(t) do if type(k) == "string" and down(k) ~= k then moved[k] = val end end
            for k, val in pairs(moved) do t[k] = nil; local nk = down(k); if t[nk] == nil then t[nk] = val end end
        end
        if type(data.OffHand) == "string" then data.OffHand = down(data.OffHand) end
        for _, s in pairs((data.Plot or {}).Slots or {}) do
            if type(s) == "table" and tonumber(s.grade) == 9 then s.grade = 8 end   -- ห้องที่วางแล้ว: tier/modelId คงเดิม
        end
        v = 3
    end
    local v4log   -- สรุปสิ่งที่ขั้น v4 ทำ (Load เอาไป print ต่อผู้เล่น) · nil = ขั้น v4 ไม่ได้รัน
    if v < 4 then   -- รื้อคราฟ → Blueprint (CEO W3 2 ต.ค. 2026): ล้างห้อง + สูตร ทีละ field (L1–L7) + R1 Duckdilion→Duckdelion · field อื่นไม่แตะ
        local function count(t) local n = 0; if type(t) == "table" then for _ in pairs(t) do n += 1 end end; return n end
        v4log = { from = v, rooms = count(data.RoomItems), slots = 0, carriedRoom = 0, seenRoom = 0, duck = 0, duckDrop = 0 }
        data.RoomItems = {}                                                          -- L1 ห้องในคลังทั้งหมด
        if type(data.Plot) == "table" then                                           -- L2 เฉพาะ Slots · UnlockedSlots/TreeLevel คงเดิม
            v4log.slots = count(data.Plot.Slots); data.Plot.Slots = {}
        end
        for _, f in ipairs({ "Carried", "SeenItems" }) do                           -- L3/L4 ลบเฉพาะคีย์ "room:" · material:/shop: คงเดิม
            local t = data[f]
            if type(t) == "table" then
                local drop = {}
                for k in pairs(t) do if type(k) == "string" and k:sub(1, 5) == "room:" then drop[#drop + 1] = k end end
                for _, k in ipairs(drop) do t[k] = nil end
                v4log[f == "Carried" and "carriedRoom" or "seenRoom"] = #drop
            end
        end
        data.Learned    = { bp_zone_Sweet = true }                                   -- L5 ตารางใหม่ทุกครั้ง (ห้ามชี้ตาราง template — จะแชร์ข้ามผู้เล่น)
        data.Blueprints = {}                                                         -- L6
        data.CraftStats = { Rooms = 0, Vip = 0, Recycled = 0 }                       -- L7
        -- R1 Duckdilion → Duckdelion (CEO C4 2 ต.ค.: เปลี่ยนชื่อ ไม่ใช่รวม) · Inventory: ย้ายค่าไปคีย์ใหม่ตรงๆ ไม่บวก ไม่ clamp · มีคีย์ใหม่อยู่แล้ว = คงค่าคีย์ใหม่ ทิ้งคีย์เก่า (กฎเดียวกับ C5)
        local inv = data.Inventory
        if type(inv) == "table" then
            for _, part in ipairs({ "Bloom", "Leaf", "Stem" }) do
                local old, nw = "Duckdilion" .. part, "Duckdelion" .. part
                if inv[old] ~= nil then
                    local n = tonumber(inv[old]) or 0
                    inv[old] = nil
                    if n > 0 then
                        if inv[nw] == nil then inv[nw] = n; v4log.duck += n else v4log.duckDrop += n end
                    end
                end
            end
        end
        for _, f in ipairs({ "Carried", "SeenItems" }) do                           -- R1 คีย์ material: ใช้ชื่อใหม่อย่างเดียว (CEO C5 2 ต.ค.: ชนกัน = คงค่าคีย์ใหม่ ทิ้งคีย์เก่า)
            local t = data[f]
            if type(t) == "table" then
                for _, part in ipairs({ "Bloom", "Leaf", "Stem" }) do
                    local old = "material:Duckdilion" .. part
                    if t[old] ~= nil then local nw = "material:Duckdelion" .. part; if t[nw] == nil then t[nw] = t[old] end; t[old] = nil end
                end
            end
        end
        v = 4
    end
    local v5log   -- สรุปขั้น v5 (Load เอาไป print + toast) · nil = ขั้น v5 ไม่ได้รัน
    if v < 5 then   -- dl-034 (CEO 11 ต.ค. 2026): ใบ Blueprint → Learned · ล้าง Blueprints + คีย์ blueprint: · Learned เดิมคงไว้ทุกคีย์
        local learned, dropped, zones = migrateV5(data)
        v5log = { learned = learned, dropped = dropped, zones = zones }
        v = 5
    end
    local v6log   -- สรุปขั้น v6 (Load เอาไป print) · nil = ขั้น v6 ไม่ได้รัน
    if v < 6 then   -- CEO 12 ต.ค. 2026: Sweet ไม่ฟรี ต้องดรอปเหมือนโซนอื่น · ลบเฉพาะ Learned.bp_zone_Sweet
        v6log = { sweetRemoved = migrateV6(data) }
        v = 6
    end
    local v7log   -- TAG-3b: v6 -> v7 equipment migration (ITEMTAG-V2 §4.4) · nil = did not run
    if v < 7 then
        v7log = migrateV7(data)
        v = 7
    end
    local v8log   -- SM-1: v7 -> v8 hotbar order (SAVE-MIG §2.2) · nil = did not run
    if v < 8 then
        v8log = migrateV8(data)
        v = 8
    end
    local v9log   -- BAG-V3: v8 -> v9 bag categories (log only) · nil = did not run
    if v < 9 then
        v9log = migrateV9(data)
        v = 9
    end
    data.Version = math.max(v, SCHEMA_VERSION)   -- โปรไฟล์จากบิลด์ใหม่กว่า (v สูงกว่า) คงเลขเดิมไว้ ไม่ถอยหลัง
    return v4log, v5log, v6log, v7log, v8log, v9log
end

-- SM-4 (SAVE-MIG 4.2, CEO Q3-A): Studio Play uses the test store while ServerStorage.SaveMigTestStore == true.
-- RunService:IsStudio() is read first, so a live server never reads the attribute. One rule: resolveStoreName (_QA.ResolveStoreName).
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local LIVE_STORE_NAME = "PlayerData_v1"
local TEST_STORE_NAME = "PlayerData_v1_TEST"
local function resolveStoreName(isStudio: any, attr: any): string
    if isStudio == true and attr == true then
        return TEST_STORE_NAME
    end
    return LIVE_STORE_NAME
end
local TEST_STORE = RunService:IsStudio() and ServerStorage:GetAttribute("SaveMigTestStore") == true
local PLAYER_STORE_NAME = resolveStoreName(RunService:IsStudio(), TEST_STORE)
local PlayerStore = ProfileStore.New(PLAYER_STORE_NAME, PROFILE_TEMPLATE)
print("[DataService] store=" .. PLAYER_STORE_NAME)

-- SM-4b (SAVE-MIG 3.3): before the first upgrade write, keep a copy of the old save in its own store.
-- Same switch as the player store (TEST_STORE): Studio with SaveMigTestStore writes only to the _TEST backup store.
local BACKUP_LIVE_NAME = "PlayerData_v1_Backup"
local BACKUP_TEST_NAME = "PlayerData_v1_Backup_TEST"
local BACKUP_TRIES = 3
local function resolveBackupName(isStudio: any, attr: any): string
    if resolveStoreName(isStudio, attr) == TEST_STORE_NAME then
        return BACKUP_TEST_NAME
    end
    return BACKUP_LIVE_NAME
end
local BACKUP_STORE_NAME = resolveBackupName(RunService:IsStudio(), TEST_STORE)

local function deepCopy(value: any): any
    if type(value) ~= "table" then
        return value
    end
    local out = {}
    for k, v in pairs(value) do
        out[k] = deepCopy(v)
    end
    return out
end

-- The only DataStore call for backups. transform(old) returns the value to write, or nil to keep what is there.
-- Returns true when it wrote, false when the key already held a backup. Studio tests swap it with _QA.SetBackupWriter.
-- SM-4c: a new backup is tagged with the player's UserId (like profile:AddUserId) so data-deletion requests find it.
local function defaultBackupWriter(storeName: string, key: string, transform: (any) -> any, userId: number): boolean
    local wrote = false
    game:GetService("DataStoreService"):GetDataStore(storeName):UpdateAsync(key, function(old)
        local value = transform(old)
        wrote = value ~= nil
        if value == nil then
            return nil
        end
        return value, { userId }
    end)
    return wrote
end
local backupWriter = defaultBackupWriter

-- Runs in its own thread (task.spawn from loadFromStore), so the join never waits for it. Never overwrites an older backup.
local function writeBackup(userId: number, oldVersion: number, snapshot: any)
    local key = ("Player_%d_v%s"):format(userId, tostring(oldVersion))
    local function keepOldest(old: any): any
        if old ~= nil then
            return nil
        end
        return snapshot
    end
    local lastErr
    for attempt = 1, BACKUP_TRIES do
        local ok, result = pcall(backupWriter, BACKUP_STORE_NAME, key, keepOldest, userId)
        if ok then
            print(("[backup] %s user=%d v=%s"):format(result and "OK" or "KEEP", userId, tostring(oldVersion)))
            return
        end
        lastErr = result
        if attempt < BACKUP_TRIES then
            task.wait(2 ^ (attempt - 1))
        end
    end
    warn(("[backup] FAIL user=%d v=%s err=%s"):format(userId, tostring(oldVersion), tostring(lastErr)))
end

local sessions = {}  -- [player] = profile (session object)
local datas    = {}  -- [player] = profile.Data
local pendingNotice = setmetatable({}, { __mode = "k" })  -- [profile.Data] = toast migration v5 ที่รอ SyncCraftBook แรก (CraftBook ยิงแล้วลบ)

function DataService.Get(player)
    return datas[player]
end

-- โหลด/เริ่ม session (ยิลด์) — คืน Profile.Data หรือ nil ถ้าล้มเหลว
-- Seam-B: ส่วนกลางของ Load แยกให้รับ store/key ได้ — เกมจริงส่ง PlayerStore เสมอ (DataService.Load ด้านล่าง) · เทสส่ง store.Mock ผ่าน _QA.LoadFromStore
-- [PLOT-256 fix C] CEO 12 Dec 2026 (option ก): old candy_* room ids -> current room ids, on load (same spot as fix B).
-- Only pairs backed by evidence go here (PLOT256_FIXC_REPORT_souta.md). Empty on purpose: no old id has an evidenced pair yet,
-- so unlisted ids keep today's fallback draw. Values must never also be keys (keeps the pass idempotent).
local LEGACY_MODEL_ID_MAP: { [string]: string } = {}
local function remapLegacyModelIds(data, map, hasDef)
    local changes = {}
    local plot = type(data) == "table" and data.Plot
    local slots = type(plot) == "table" and plot.Slots
    if type(slots) ~= "table" or next(map) == nil then return changes end
    for k, s in pairs(slots) do
        if type(s) == "table" and type(s.modelId) == "string" then
            local to = map[s.modelId]
            if type(to) == "string" and to ~= s.modelId and map[to] == nil and hasDef(to) then
                table.insert(changes, { slot = tostring(k), from = s.modelId, to = to })
                s.modelId = to
            end
        end
    end
    table.sort(changes, function(a, b) return a.slot < b.slot end)
    return changes
end
local function hasRoomDef(id)
    local ok, defs = pcall(require, RS.Modules.RoomModelDefs)
    return ok and type(defs) == "table" and type(defs.Get) == "function" and defs.Get(id) ~= nil
end
local function slotLabel(k)   -- slot keys are already "slot16"; numeric keys get the prefix
    local t = tostring(k)
    return if t:find("^slot") then t else "slot" .. t
end
local function loadFromStore(store, key, player)
    local profile = store:StartSessionAsync(key, {
        Cancel = function() return player.Parent ~= Players end,
    })

    if profile == nil then
        player:Kick("Your data failed to load — please rejoin")
        return nil
    end

    profile:AddUserId(player.UserId)   -- GDPR
    local preVersion = tonumber(profile.Data.Version) or 0   -- SM-4b: as stored, before Reconcile and migrate
    if preVersion < SCHEMA_VERSION then   -- about to upgrade: back up the old save first (a new profile starts at SCHEMA_VERSION)
        task.spawn(writeBackup, player.UserId, preVersion, deepCopy(profile.Data))
    end
    profile:Reconcile()                -- เติม field ใหม่ ๆ ที่เพิ่มภายหลัง
    local loadedVersion = tonumber(profile.Data.Version) or 0   -- before migrate: for the newer-schema log
    local v4log, v5log, v6log, v7log, v8log, v9log = migrateSchema(profile.Data)   -- 🔢 ไต่เวอร์ชันข้อมูล (ต้องอยู่หลัง Reconcile — ไม่งั้น field ใหม่ยังไม่มีให้ดู)
    if v4log then   -- 📝 หลักฐานการล้างบนเซิร์ฟเวอร์จริง (QA C11) — หนึ่งบรรทัดต่อผู้เล่นที่เพิ่งไต่ขึ้น v4
        print(("[DataService] migrate v%s→v4 user=%s rooms=%s slots=%s carriedRoom=%s seenRoom=%s duck=%s duckDrop=%s"):format(
            tostring(v4log.from), tostring(player.UserId), tostring(v4log.rooms), tostring(v4log.slots),
            tostring(v4log.carriedRoom), tostring(v4log.seenRoom), tostring(v4log.duck), tostring(v4log.duckDrop)))
    end
    if v5log then   -- 📝 dl-034: หนึ่งบรรทัดต่อผู้เล่นที่เพิ่งไต่ขึ้น v5 · มีโซนที่เพิ่งเรียน = toast ครั้งเดียวหลัง SyncCraftBook แรก (ดู CraftBook)
        print(("[migrate v4→v5] user=%d learned=%d dropped=%d"):format(player.UserId, v5log.learned, v5log.dropped))
        if v5log.learned > 0 then
            pendingNotice[profile.Data] = { player = player, msg = ("Blueprints learned from your bag: %s"):format(table.concat(v5log.zones, ", ")) }
        end
    end
    if v6log then   -- 📝 หนึ่งบรรทัดต่อผู้เล่นที่เพิ่งไต่ขึ้น v6
        print(("[migrate v5→v6] user=%d sweetRemoved=%d"):format(player.UserId, v6log.sweetRemoved))
    end
    if v7log then   -- TAG-3b: one line per player who just moved to v7
        print(("[migrate v6→v7] user=%d offhandMoved=%s offhandOrphan=%s hoeAxeAutoEquipped=%s carriedDropped=%d"):format(
            player.UserId, tostring(v7log.offhandMoved), tostring(v7log.offhandOrphan), tostring(v7log.hoeAxeAutoEquipped), v7log.carriedDropped or 0))
    end
    if loadedVersion > SCHEMA_VERSION then   -- SAVE-MIG §2.6: save from a newer build (rollback); keeps its number, no kick
        print(("[schema] newer save v%s on code v%d user=%d"):format(tostring(loadedVersion), SCHEMA_VERSION, player.UserId))
    end
    if v8log then   -- SM-1: one line per player who just moved to v8 (ids printed whole, never cut)
        print(("[migrate v7→v8] user=%d placed=%d hotbarDropped=%d order=%s"):format(
            player.UserId, v8log.placed, v8log.hotbarDropped, table.concat(v8log.order, "|")))
    end
    if v9log then   -- BAG-V3: one line per player who just moved to v9 (pieces per category + over-cap flags)
        local overs = {}
        for cat in pairs(v9log.over) do table.insert(overs, cat) end
        table.sort(overs)
        print(("[migrate v8→v9] user=%d materials=%d usable=%d equipment=%d rooms=%d over=%s"):format(player.UserId,
            v9log.used.materials or 0, v9log.used.usable or 0, v9log.used.equipment or 0, v9log.used.rooms or 0,
            #overs > 0 and table.concat(overs, "|") or "none"))
    end
    -- [PLOT-256 fix B] CEO 12 Dec 2026: grade 9 no longer exists, turn it into grade 8 (rule 1 Oct: never lose items). Every load, idempotent, only `grade` changes, no schema bump.
    do
        local plot = profile.Data.Plot
        local slots = type(plot) == "table" and plot.Slots
        if type(slots) == "table" then
            local g9 = {}
            for k, s in pairs(slots) do
                if type(s) == "table" and tonumber(s.grade) == 9 then s.grade = 8; table.insert(g9, tostring(k)) end
            end
            table.sort(g9)
            for _, k in ipairs(g9) do print(("[DataService] grade9->8 %s user=%d"):format(slotLabel(k), player.UserId)) end
        end
    end
    -- [PLOT-256 fix C] every load, after fix B: only Plot.Slots[*].modelId listed in LEGACY_MODEL_ID_MAP whose target exists in RoomModelDefs. No schema bump.
    for _, c in ipairs(remapLegacyModelIds(profile.Data, LEGACY_MODEL_ID_MAP, hasRoomDef)) do
        print(("[DataService] legacyModel %s %s->%s user=%d"):format(slotLabel(c.slot), c.from, c.to, player.UserId))
    end
    local hlog = reconcileHotbar(profile.Data)   -- SM-1 (SAVE-MIG §2.3): every load, after migrate
    if hlog.cleared + hlog.added + hlog.dropped > 0 then
        print(("[hotbar] reconcile user=%d cleared=%d added=%d dropped=%d"):format(player.UserId, hlog.cleared, hlog.added, hlog.dropped))
    end

    -- 🧪 เทส (Studio เท่านั้น — มี guard IsStudio จึงไม่หลุดเข้าเกมจริง): เติมห้อง SS (grade 8 = เกรดสูงสุด) ในคลังให้พอเทส L1-L5 (สูงสุด 66 ช่อง)
    if game:GetService("RunService"):IsStudio() then
        local data = profile.Data
        data.RoomItems = data.RoomItems or {}
        -- แจกแบบเดียวพอ (2026-08-22 ตามผู้ใช้) — เดิม 7 แบบ = 7 ชนิด กินช่องกระเป๋าจนไอเทมร้านไม่เหลือที่
        local testModels = { "StandardRoom1" }
        for _, m in ipairs(testModels) do
            local key = "8_" .. m   -- 8 = SS (เกรดสูงสุดหลังตัด 1 ต.ค. 2026) · format "<grade>_<modelId>"
            if (data.RoomItems[key] or 0) < 66 then data.RoomItems[key] = 66 end
        end
        -- เกรด 1-7 อย่างน้อยเกรดละ 1 ชิ้น (M8 เทสเอฟเฟกต์ตามเกรด) — เติมเฉพาะตอนยังไม่มี ไม่พอกทุกครั้งที่โหลด
        for g = 1, 7 do
            local k = g .. "_StandardRoom1"
            if (data.RoomItems[k] or 0) < 1 then data.RoomItems[k] = 1 end
        end
        -- 🧪 Inventory v2 S7: ห้องเกิน 99 ให้เทสกองแตกช่อง (99 + 51) · Studio เท่านั้น
        if (data.RoomItems["1_StandardRoom1"] or 0) < 150 then data.RoomItems["1_StandardRoom1"] = 150 end
    end

    profile.OnSessionEnd:Connect(function()
        datas[player] = nil
        sessions[player] = nil
        player:Kick("Your data session ended — it may have been opened somewhere else")
    end)

    if player.Parent == Players then
        sessions[player] = profile
        datas[player] = profile.Data
        return profile.Data
    else
        profile:EndSession()
        return nil
    end
end

function DataService.Load(player)
    return loadFromStore(PlayerStore, "Player_" .. player.UserId, player)
end

function DataService.Release(player)
    local profile = sessions[player]
    if profile then
        if profile:IsActive() then
            profile.Data.LastLogout = os.time()  -- บันทึกเวลาออกล่าสุด (สำหรับรายได้ออฟไลน์)
        end
        profile:EndSession()
    end
    datas[player] = nil
    sessions[player] = nil
end

function DataService.Init()
    -- ProfileStore เซฟตอนเซิร์ฟเวอร์ปิดให้เอง แต่เรากันเหนียวด้วย BindToClose
    -- (Release จะตั้ง LastLogout + EndSession ให้แต่ละคน)
    game:BindToClose(function()
        for _, p in ipairs(Players:GetPlayers()) do
            DataService.Release(p)
        end
    end)
end

-- 📘 Blueprint (M4 · Inventory v2 S3) — ทำงานบน profile.Data ตรงๆ ไม่ yield · ผู้เรียก (MaterialService.harvest / DebugCommands) ส่ง Notify + Sync เอง
--    bpId ต้องอยู่ใน BlueprintDefs.ById (มีแต่ bp_zone_* 9 ใบ) ไม่งั้นไม่แตะโปรไฟล์ · S3: เก็บใบ = เรียน (LearnBlueprint) ไม่มีใบค้างใน Blueprints อีก
local function validBp(data, bpId)
    return type(data) == "table" and type(bpId) == "string" and BlueprintDefs.ById[bpId] ~= nil
end
function DataService.HasLearned(data, bpId)   -- เรียนสูตรนี้แล้วหรือยัง
    return validBp(data, bpId) and type(data.Learned) == "table" and data.Learned[bpId] == true
end
function DataService.BlueprintCount(data, bpId)   -- ใบที่ถือแต่ยังไม่ใช้
    if not validBp(data, bpId) or type(data.Blueprints) ~= "table" then return 0 end
    return tonumber(data.Blueprints[bpId]) or 0
end
function DataService.LearnBlueprint(data, bpId)   -- 📘 Inventory v2 S3: เก็บใบ = เรียนทันที ไม่เข้ากระเป๋า → true,"LEARNED" | false,"ALREADY_LEARNED" (ไม่เขียนอะไร) | false,"BAD_BP"
    if not validBp(data, bpId) then return false, "BAD_BP" end
    if DataService.HasLearned(data, bpId) then return false, "ALREADY_LEARNED" end
    if type(data.Learned) ~= "table" then data.Learned = {} end
    data.Learned[bpId] = true
    return true, "LEARNED"
end
function DataService.LearnNotice(bpId, code)   -- toast 2 บรรทัด + kind (CEO 11 ต.ค. §2 ข้อ 1–2) ชุดเดียวให้ harvest และ /givebp · code อื่น/bpId มั่ว = nil
    local bp = BlueprintDefs.ById[bpId]
    if not bp then return nil end
    if code == "LEARNED" then
        return string.format("Blueprint learned: %s Zone\nYou can now craft %s Zone rooms at the Craft Table.", bp.zone, bp.zone), "bp_learned"
    elseif code == "ALREADY_LEARNED" then
        return string.format("Already learned: %s Zone\nYou already know this zone — no item was added.", bp.zone), "bp_known"
    end
    return nil
end
function DataService.AddBlueprint(data, bpId)   -- shim (S3): เดิม +n ใบเข้า Blueprints · ตอนนี้ = LearnBlueprint (n ไม่มีผล ไม่เขียน Blueprints)
    return DataService.LearnBlueprint(data, bpId)
end
function DataService.UseBlueprint(data, bpId)   -- shim (S3): ไม่มีใบให้ใช้แล้ว · ไม่หัก ไม่เขียนอะไร
    if not validBp(data, bpId) then return false, "BAD_ARGS" end
    if DataService.HasLearned(data, bpId) then return false, "ALREADY_LEARNED" end
    return false, "NO_BLUEPRINT"
end
function DataService.DiscardBlueprint(data, bpId)   -- shim (S3): ไม่มีใบในกระเป๋าให้ทิ้ง · ไม่แตะโปรไฟล์
    if not validBp(data, bpId) then return false, "BAD_ARGS" end
    return false, "NO_BLUEPRINT"
end
function DataService.CraftBook(data)   -- payload SyncCraftBook { learned={[bpId]=true}, blueprints={} } · blueprints ว่างเสมอ (คงคีย์ไว้ 1 รอบให้ client เก่า) · สำเนาใหม่ ไม่ชี้ตารางโปรไฟล์
    local book = { learned = {}, blueprints = {} }
    if type(data) ~= "table" then return book end
    local notice = pendingNotice[data]
    if notice then   -- dl-034: toast migration v5 ครั้งเดียว · defer ให้ออกหลัง SyncCraftBook:FireClient ที่ผู้เรียกกำลังยิง payload นี้
        pendingNotice[data] = nil
        task.defer(function()
            local Notify = RS.Remotes:FindFirstChild("Notify")
            if Notify and notice.player.Parent == Players then Notify:FireClient(notice.player, notice.msg, "bp_learned") end
        end)
    end
    for id, v in pairs(type(data.Learned) == "table" and data.Learned or {}) do
        if v == true and BlueprintDefs.ById[id] then book.learned[id] = true end
    end
    return book
end

-- 🧪 test seam (QA Seam-A · การ์ด ③): ให้เทสเรียก migrate + template บน store ปลอม `ProfileStore.New("QA_V4_*", Template).Mock`
--    อ่านอย่างเดียว ห้ามแก้ Template จากข้างนอก · ไม่มีผลกับเกม (ไม่มีโค้ดเกมเรียก)
DataService._QA = { Template = PROFILE_TEMPLATE, Migrate = migrateSchema, MigrateV5 = migrateV5, MigrateV6 = migrateV6, MigrateV7 = migrateV7, MigrateV8 = migrateV8, MigrateV9 = migrateV9, ReconcileHotbar = reconcileHotbar, ResolveStoreName = resolveStoreName, StoreName = PLAYER_STORE_NAME, BackupStoreName = BACKUP_STORE_NAME, ResolveBackupName = resolveBackupName, SchemaVersion = SCHEMA_VERSION }
-- 🧪 Seam-B (QA): โหลดโปรไฟล์ผ่านเส้นทาง Load จริง (StartSession→Reconcile→migrate→handout) บน store ที่เทสส่งมา (`store.Mock`)
--    มีเฉพาะใน Studio และเช็ค IsStudio ซ้ำตอนเรียก ⇒ เกมจริงไม่มีทางเรียกได้
if game:GetService("RunService"):IsStudio() then
    DataService._QA.LoadFromStore = function(store, key, player)
        assert(game:GetService("RunService"):IsStudio(), "[DataService] _QA.LoadFromStore: Studio only")
        return loadFromStore(store, key, player)
    end
    DataService._QA.SetBackupWriter = function(fn)   -- SM-4b: Edit-mode tests swap the DataStore writer; nil puts the default back
        assert(game:GetService("RunService"):IsStudio(), "[DataService] _QA.SetBackupWriter: Studio only")
        backupWriter = fn or defaultBackupWriter
    end
end

return DataService
