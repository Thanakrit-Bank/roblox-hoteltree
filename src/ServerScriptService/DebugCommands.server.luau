-- 🧪 DebugCommands — คำสั่งแชตสำหรับ QA (เซิร์ฟเวอร์ล้วนๆ ไม่มี RemoteEvent ไม่มีสคริปต์ฝั่ง client)
-- 🔒 เกมจริง = จบตั้งแต่ guard ข้างล่าง: ไม่ require อะไร ไม่ต่อ event ไม่สร้าง instance ใดๆ ทั้งสิ้น
local RunService = game:GetService("RunService")
if not RunService:IsStudio() then return end

local Players = game:GetService("Players")
local RS  = game:GetService("ReplicatedStorage")
local SSS = game:GetService("ServerScriptService")

local MaterialDefs   = require(RS.Modules.MaterialDefs)
local NumberFormat   = require(RS.Modules.NumberFormat)
local DataService    = require(SSS.Services.DataService)
local CraftService   = require(SSS.Services.CraftService)     -- /craft /recycle: instance เดียวกับที่ Main require (cache เดียวกัน ⇒ DataService.Get เห็นโปรไฟล์จริง)
local EconomyService = require(SSS.Services.EconomyService)   -- PushSync = เส้นทางเดียวกับ CraftService ตอนหักค่าคราฟ
local ShopService    = require(SSS.Services.ShopService)      -- StackCap = เพดานกระเป๋าต่อชนิด
local ToolService    = require(SSS.Services.ToolService)      -- Refresh = อัปเดต hotbar เมื่อคลังเปลี่ยน
local BlueprintDefs  = require(RS.Modules.BlueprintDefs)       -- M4 หั่น 5: /givebp หา bpId · /bpdrop ตั้ง DropChance (MaterialService อ่านสดทุกครั้ง)
local CoreTierDefs   = require(RS.Modules.CoreTierDefs)       -- /snap: Tiers (Core_F…Core_SS) + StoneCooldown
local OreService     = require(SSS.Services.OreService)       -- /snap: CooldownLeft อ่าน cooldown Stone ต่อผู้เล่น (อ่านอย่างเดียว)
local MaterialService = require(SSS.Services.MaterialService)  -- /bproll = _rollBlueprint ตัวเดียวกับ harvest · /bprespawn = _debugRespawn (instance เดียวกับที่ Main Init แล้ว)

local Notify        = RS.Remotes.Notify
local SyncInventory = RS.Remotes.SyncInventory

-- ตอบกลับ 2 ทางเสมอ: print ลง Output (คนขับอัตโนมัติอ่านได้) + Notify ขึ้นจอผู้เล่น
-- capture ≠ nil ⇒ กำลังถูกเรียกผ่าน DebugInvoke ⇒ เก็บข้อความเดียวกันไว้ส่งกลับเป็นค่า return ด้วย
local capture = nil
local function say(player, msg, kind)   -- kind (เช่น "bp_learned") ส่งต่อเป็นอาร์กิวเมนต์ที่ 2 ของ Notify · nil = เหมือนเดิม
    print("[Debug] " .. player.Name .. " ← " .. msg)
    pcall(function() Notify:FireClient(player, msg, kind) end)
    if capture then table.insert(capture, msg) end
end

local function matIds()
    local ids = {}
    for _, m in ipairs(MaterialDefs.List) do table.insert(ids, m.id) end
    return ids
end

local handlers = {}

-- /setcash <n> — ตั้งเงินสดของผู้พิมพ
-- เขียน profile.Cash แล้ว EconomyService.PushSync — เส้นทางเดียวกับ CraftService:71-74 ตอนหักค่าคราฟ
-- ⇒ HUD (SyncData → HUDController) อัปเดตทันที เหมือนทุกจุดที่เงินเปลี่ยน
handlers.setcash = function(player, args)
    local n = tonumber(args[1])
    if not n then say(player, "ใช้: /setcash <จำนวน>") return end
    local profile = DataService.Get(player)
    if not profile then say(player, "โปรไฟล์ยังโหลดไม่เสร็จ") return end
    n = math.max(0, math.floor(n))
    profile.Cash = n
    profile.CashFrac = 0   -- ตั้งค่าตรงๆ ⇒ ล้างเศษทศนิยมที่ EconomyService.AddCash ค้างไว้ด้วย ไม่งั้นยอดขยับเอง +1
    EconomyService.PushSync(player)
    say(player, string.format("💰 setcash → $%s (%d)", NumberFormat.Abbreviate(n), n))
end

-- /givemat <materialId> <n> — เติมวัตถุดิบเข้าคลังของผู้พิมพ
-- ℹ️ จงใจข้ามเพดานกระเป๋า (ShopService.StackCap) โดยตั้งใจ — สูตรเกรด D/C ใช้ 15-18 ชิ้น
--    และ B ใช้ 29 ชิ้นต่อชนิด ซึ่งเกิน cap ของกระเป๋า Lv1 (10) ⇒ ถ้า cap จะเทสคราฟ B ไม่ได้เลย
--    CraftService เช็คแค่ Inventory[mat] >= amount (ไม่เช็ค cap ตอนคราฟ) ⇒ คราฟได้จริง — แต่บอกผู้เทสไว้เมื่อเกิน
handlers.givemat = function(player, args)
    local id = args[1]
    local n  = tonumber(args[2]) or 1
    if not id then say(player, "ใช้: /givemat <materialId> <จำนวน> · ดู id ได้ด้วย /mats") return end
    if not MaterialDefs.Get(id) then
        say(player, string.format("❓ ไม่รู้จัก material '%s' · ที่มี: %s", id, table.concat(matIds(), ", ")))
        return
    end
    local profile = DataService.Get(player)
    if not profile then say(player, "โปรไฟล์ยังโหลดไม่เสร็จ") return end
    n = math.floor(n)
    profile.Inventory = profile.Inventory or {}
    local cur = profile.Inventory[id] or 0
    local new = math.max(0, cur + n)
    if new > 0 then profile.Inventory[id] = new else profile.Inventory[id] = nil end

    SyncInventory:FireClient(player, profile.Inventory)
    ToolService.Refresh(player)

    local cap = 0
    pcall(function() cap = ShopService.StackCap(profile) end)
    local warnCap = (cap > 0 and new > cap) and string.format(" ⚠️ เกินเพดานกระเป๋า %d (ตั้งใจ — คราฟได้ปกติ)", cap) or ""
    say(player, string.format("🍬 givemat %s %+d → %d%s", id, n, new, warnCap))
end

-- /mats — ลิสต์ material id ที่ใช้กับ /givemat ได้ (อ่านจาก MaterialDefs ตรงๆ ไม่ hardcode)
handlers.mats = function(player)
    local lines = { "🍬 material id ที่ใช้ได้:" }
    for _, m in ipairs(MaterialDefs.List) do
        table.insert(lines, string.format("  %s = %s (%s)", m.id, m.name, m.group))
    end
    say(player, table.concat(lines, "\n"))
end

-- /givebp <zone|all> — เรียน Blueprint โซนให้ผู้พิมพ์ทันที (Inventory v2 S3: เส้นทางเดียวกับดรอปใน MaterialService.harvest → DataService.LearnBlueprint + LearnNotice · Studio เท่านั้นเพราะ guard L4)
-- zone = slug ("Bone") หรือ bpId ("bp_zone_Bone") ไม่สนตัวพิมพ์ → bpId ผ่าน BlueprintDefs.ForZone/ById เท่านั้น · all = ทุกโซนที่ยังไม่เรียน · อาร์กิวเมนต์ [n] เดิมไม่มีผลแล้ว
-- zone ผิด/ไม่ใส่ = usage ไม่แตะโปรไฟล์ · /givebp <zone> ส่ง toast ชุดเดียวกับ harvest (เรียนซ้ำ = bp_known) · all ส่ง toast เฉพาะโซนที่เพิ่งเรียน
local function bpIdFor(arg)
    if BlueprintDefs.ById[arg] then return arg end
    local a = arg:lower()
    for zoneName, slug in pairs(BlueprintDefs.ZoneKey) do
        if slug:lower() == a or zoneName:lower() == a then return BlueprintDefs.ForZone(zoneName) end
    end
    for id in pairs(BlueprintDefs.ById) do
        if id:lower() == a then return id end
    end
    return nil
end

handlers.givebp = function(player, args)
    local which = args[1]
    local ids = {}
    if which and which:lower() == "all" then
        for _, bp in ipairs(BlueprintDefs.List) do table.insert(ids, bp.id) end
    elseif which and bpIdFor(which) then
        ids = { bpIdFor(which) }
    else
        local zs = {}
        for _, bp in ipairs(BlueprintDefs.List) do table.insert(zs, bp.zone) end
        say(player, string.format("Usage: /givebp <zone|all> · zones: %s", table.concat(zs, ", ")))
        return
    end
    local profile = DataService.Get(player)
    if not profile then say(player, "Profile not loaded yet") return end
    local learned = 0
    for _, id in ipairs(ids) do
        local ok, code = DataService.LearnBlueprint(profile, id)
        if ok then learned += 1 end
        if ok or #ids == 1 then
            local msg, kind = DataService.LearnNotice(id, code)
            if msg then say(player, msg, kind) end
        end
    end
    if learned > 0 then
        local sync = RS.Remotes:FindFirstChild("SyncCraftBook")   -- สร้างตอน CraftService.Init · ไม่มีก็ข้าม (เหมือน MaterialService)
        if sync then sync:FireClient(player, DataService.CraftBook(profile)) end
        ToolService.Refresh(player)
    elseif #ids > 1 then
        say(player, "All zones already learned")
    end
end

-- /bpdrop <rate> — ตั้ง BlueprintDefs.DropChance สดในเซิร์ฟเวอร์นี้ (0..1 · MaterialService อ่านสดทุกครั้งที่เก็บต้น)
-- ไม่เขียนลงเซฟ ไม่แตะ ModuleScript · ปิด Play = กลับเป็นค่าใน BlueprintDefs:25 · ไม่ใส่ค่า = บอกค่าปัจจุบัน
handlers.bpdrop = function(player, args)
    local old = BlueprintDefs.DropChance
    if args[1] == nil then say(player, string.format("🎲 bpdrop ตอนนี้ = %s · ใช้: /bpdrop <0..1>", tostring(old))) return end
    local r = tonumber(args[1])
    if not r or r ~= r or r < 0 or r > 1 then say(player, "❓ rate ต้องเป็นตัวเลข 0..1: " .. tostring(args[1])) return end
    BlueprintDefs.DropChance = r
    say(player, string.format("🎲 bpdrop %s → %s", tostring(old), tostring(r)))
end

-- 🎲 ตัวช่วยพิสูจน์ดรอปใบ (dl-043 · CEO 12 ต.ค. 2026): โซน = slug ("Bone") หรือ bpId เหมือน /givebp → bpId, slug, ชื่อโซนจริง ("Bone Zone")
local function zoneArg(arg)
    local bpId = arg and bpIdFor(arg)
    if not bpId then return nil end
    local slug = BlueprintDefs.ById[bpId].zone
    for zoneName, s in pairs(BlueprintDefs.ZoneKey) do
        if s == slug then return bpId, slug, zoneName end
    end
    return bpId, slug, nil
end

local function zoneList()
    local zs = {}
    for _, bp in ipairs(BlueprintDefs.List) do table.insert(zs, bp.zone) end
    return table.concat(zs, ", ")
end

-- บรรทัดผลดิบของ /bproll /bpforget /bprespawn: print ขึ้นต้นด้วย [คำสั่ง] ตรงตัว (QA grep ได้) + เก็บเข้า capture ของ DebugInvoke · ไม่ยิง toast
local function emit(line)
    print(line)
    if capture then table.insert(capture, line) end
end

-- /bproll <zone> <n> — ทอยใบโซนนั้น n ครั้ง (1..200) กับโปรไฟล์ผู้พิมพ์ ผ่าน MaterialService._rollBlueprint ตัวเดียวกับ harvest (gate → DropChance → LearnBlueprint + toast/SyncCraftBook เดิม)
--    ไม่เก็บต้น ไม่ดรอปชิ้นส่วน · blockedAfterLearn = ครั้งที่ gate บล็อกเพราะเรียนแล้ว (พิสูจน์ "ไม่ดรอปซ้ำ")
handlers.bproll = function(player, args)
    local bpId, slug = zoneArg(args[1])
    local n = tonumber(args[2])
    if not bpId or not n or n < 1 or n > 200 or n % 1 ~= 0 then say(player, "Usage: /bproll <zone> <n 1..200> · zones: " .. zoneList()) return end
    if not DataService.Get(player) then say(player, "Profile not loaded yet") return end
    local firstHit, hits, blocked = nil, 0, 0
    for i = 1, n do
        local status, learnedNow = MaterialService._rollBlueprint(player, bpId, "debug:bproll")
        if status == "noprofile" then say(player, "Profile not loaded yet") return end
        if status == "blocked" then blocked += 1 end
        if status == "hit" then hits += 1; firstHit = firstHit or i end
        emit(string.format("[bproll] zone=%s try=%d hit=%s learnedNow=%s", slug, i, tostring(status == "hit"), tostring(learnedNow)))
    end
    emit(string.format("[bproll] zone=%s n=%d firstHitAt=%s hits=%d blockedAfterLearn=%d", slug, n, firstHit and tostring(firstHit) or "none", hits, blocked))
end

-- /bpforget <zone|all> — ลบ Learned ของโซนนั้นออกจากโปรไฟล์ผู้พิมพ์ (ตารางเดียวกับที่ /givebp เขียน) → ทอยโซนเดิมใหม่ได้ · SyncCraftBook ให้ UI ตาม
handlers.bpforget = function(player, args)
    local ids = {}
    if args[1] and args[1]:lower() == "all" then
        for _, bp in ipairs(BlueprintDefs.List) do table.insert(ids, bp.id) end
    elseif zoneArg(args[1]) then
        ids = { (zoneArg(args[1])) }
    else
        say(player, "Usage: /bpforget <zone|all> · zones: " .. zoneList())
        return
    end
    local profile = DataService.Get(player)
    if not profile then say(player, "Profile not loaded yet") return end
    for _, id in ipairs(ids) do
        local was = DataService.HasLearned(profile, id)
        if type(profile.Learned) == "table" then profile.Learned[id] = nil end
        emit(string.format("[bpforget] zone=%s wasLearned=%s learnedNow=%s", BlueprintDefs.ById[id].zone, tostring(was), tostring(DataService.HasLearned(profile, id))))
    end
    local sync = RS.Remotes:FindFirstChild("SyncCraftBook")
    if sync then sync:FireClient(player, DataService.CraftBook(profile)) end
    ToolService.Refresh(player)
end

-- /bprespawn [zone|all] [n] — บังคับเกิดต้นของโซนนั้น n ต้น (ค่าเริ่ม 1, สูงสุด 20) บนลานกลางทันที · ไม่ใส่/all = ทุกโซนโซนละ n · ผ่าน trySpawnAt ตัวเดิม
--    ลานเต็ม = ได้น้อยกว่า n (เก็บต้นทิ้งก่อนแล้วสั่งใหม่) · ต้นที่เกิด respawn ตามปกติเหมือนต้นจาก Init
handlers.bprespawn = function(player, args)
    local zoneName, label = nil, "all"
    if args[1] and args[1]:lower() ~= "all" then
        local _, slug, zn = zoneArg(args[1])
        if not zn then say(player, "Usage: /bprespawn [zone|all] [n 1..20] · zones: " .. zoneList()) return end
        zoneName, label = zn, slug
    end
    local n = math.clamp(math.floor(tonumber(args[2]) or 1), 1, 20)
    local made, before, after = MaterialService._debugRespawn(zoneName, n)
    if not made then say(player, "bprespawn: drop pad or ResourceNodes not ready") return end
    local parts = {}
    for z, k in pairs(made) do table.insert(parts, (BlueprintDefs.ZoneKey[z] or z) .. "=" .. k) end
    table.sort(parts)
    emit(string.format("[bprespawn] zone=%s n=%d made=%s nodes=%d->%d", label, n, table.concat(parts, ","), before, after))
end

-- /snap [inv|rooms] — 📸 อ่านโปรไฟล์ของผู้พิมพแบบอ่านอย่างเดียว (QA rev2.3 PRE-SNAP · การ์ด wmuqtj4fx3)
-- เหตุ: require(DataService) จาก execute_luau ได้ cache คนละตัว (Get=nil) ⇒ อ่านผ่านสคริปต์นี้ซึ่งใช้ cache ตัวเดียวกับเกม
-- 🔒 ไม่เขียน profile/DataStore เลย: ไม่ assign ฟิลด์ใด ไม่เรียก Add*/PushSync/Refresh · ตารางที่ขาดใช้ {} ชั่วคราวในฟังก์ชัน
--    Studio เท่านั้นเพราะ guard IsStudio บรรทัดบนสุด (เกมจริง return ก่อนถึงตรงนี้ ไม่มีคำสั่งนี้ ไม่ตอบอะไร)
-- ไม่ใส่อะไร = สรุป Cash/กระเป๋า/Core 8 ระดับ/cooldown Stone 8 ก้อน/คราฟ · inv = Inventory ทุกชนิด · rooms = RoomItems ทุกคีย์
local function sortedPairsText(t)
    local keys = {}
    for k in pairs(t) do table.insert(keys, tostring(k)) end
    table.sort(keys)
    local parts = {}
    for _, k in ipairs(keys) do table.insert(parts, k .. "=" .. tostring(t[k])) end
    return #parts > 0 and table.concat(parts, " ") or "(ว่าง)", #keys
end

handlers.snap = function(player, args)
    local profile = DataService.Get(player)
    if not profile then say(player, "📸 snap: โปรไฟล์ยังโหลดไม่เสร็จ") return end
    local inv = type(profile.Inventory) == "table" and profile.Inventory or {}
    local mode = args[1] and args[1]:lower() or ""

    if mode == "inv" then
        local text, n = sortedPairsText(inv)
        say(player, string.format("📸 snap inv %s · kinds=%d\n%s", player.Name, n, text))
        return
    elseif mode == "rooms" then
        local text, n = sortedPairsText(type(profile.RoomItems) == "table" and profile.RoomItems or {})
        say(player, string.format("📸 snap rooms %s · kinds=%d\n%s", player.Name, n, text))
        return
    elseif mode ~= "" then
        say(player, "ใช้: /snap · /snap inv · /snap rooms")
        return
    end

    local cap = "?"
    pcall(function() cap = tostring(ShopService.StackCap(profile)) end)
    local core, cd = {}, {}
    for _, t in ipairs(CoreTierDefs.Tiers) do
        local g = string.gsub(t.id, "^Core_", "")
        table.insert(core, g .. "=" .. tostring(inv[t.id] or 0))
        local left = 0
        pcall(function() left = OreService.CooldownLeft(player, t.tier) end)
        table.insert(cd, string.format("%s=%d/%s", g, math.ceil(left), tostring(CoreTierDefs.StoneCooldown[t.tier])))
    end
    local invKinds, invTotal = 0, 0
    for _, v in pairs(inv) do invKinds += 1; invTotal += (tonumber(v) or 0) end
    local roomKinds, roomTotal = 0, 0
    for _, v in pairs(type(profile.RoomItems) == "table" and profile.RoomItems or {}) do roomKinds += 1; roomTotal += (tonumber(v) or 0) end
    local cs = type(profile.CraftStats) == "table" and profile.CraftStats or {}
    local learned = {}
    for k, v in pairs(type(profile.Learned) == "table" and profile.Learned or {}) do if v then table.insert(learned, tostring(k)) end end
    table.sort(learned)
    local bpText = sortedPairsText(type(profile.Blueprints) == "table" and profile.Blueprints or {})

    say(player, table.concat({
        string.format("📸 snap %s (Studio · อ่านอย่างเดียว)", player.Name),
        string.format("Cash=%.0f CashFrac=%s Version=%s", tonumber(profile.Cash) or 0, tostring(profile.CashFrac), tostring(profile.Version)),
        string.format("Bag: Level=%s StackCap=%s", tostring(profile.BagLevel), cap),
        "Core: " .. table.concat(core, " "),
        "StoneCD(เหลือ/เต็ม วิ): " .. table.concat(cd, " "),
        string.format("Craft: Rooms=%s Vip=%s Recycled=%s", tostring(cs.Rooms), tostring(cs.Vip), tostring(cs.Recycled)),
        "Learned: " .. (#learned > 0 and table.concat(learned, " ") or "(ว่าง)"),
        "Blueprints: " .. bpText,
        string.format("Inventory: kinds=%d total=%d · RoomItems: kinds=%d total=%d", invKinds, invTotal, roomKinds, roomTotal),
    }, "\n"))
end

-- /craft <designId> <coreTier> — ยิง CraftService.RequestCraftRoom ผ่าน instance ของเกม (การ์ด wmuqw4hw3a · Studio เท่านั้นเพราะ guard L4)
-- เหตุ: require(CraftService) จาก execute_luau ได้ DataService อีกตัวที่ datas ว่าง ⇒ NOT_READY ปลอม (Rin diag r2) · ทุกเช็ค (ระยะโต๊ะ/Learned/ของ/เงิน) ยังเป็นของ CraftService เอง
handlers.craft = function(player, args)
    local designId, coreTier = args[1], tonumber(args[2])
    if not designId or not coreTier then say(player, "ใช้: /craft <designId> <coreTier>") return end
    local code = CraftService.RequestCraftRoom(player, os.clock() * 1000, designId, coreTier)
    print("[Debug] craft -> " .. tostring(code))
    say(player, string.format("🔨 craft %s core%d -> %s", designId, coreTier, tostring(code)))
end

-- /recycle <itemKey> — ยิง CraftService.RequestRecycleRoom(player, itemKey) · itemKey = คีย์ RoomItems "<grade>_<modelId>" (ดูได้ด้วย /snap rooms)
handlers.recycle = function(player, args)
    local itemKey = args[1]
    if not itemKey then say(player, "ใช้: /recycle <itemKey> · ดูคีย์ได้ด้วย /snap rooms") return end
    local code = CraftService.RequestRecycleRoom(player, itemKey)
    print("[Debug] recycle -> " .. tostring(code))
    say(player, string.format("♻️ recycle %s -> %s", itemKey, tostring(code)))
end

-- /bag — BAG-V3: pieces per category (used/cap, Over) from BagCategories.Usage, the same count every add path checks
-- /giveitem <itemId> [n] (TAG-4): grant any item def for tests, Hammer included. Weapon ids get per-copy uids
--    via EquipService.GrantCopy; ShopDefs ids go to ShopItems. Studio only: the script returns at the top when
--    not IsStudio, and this handler checks again so a live server can never grant. Not sold in the shop.
handlers.giveitem = function(player, args)
    if not RunService:IsStudio() then return end
    local id = args[1]
    local n = math.clamp(math.floor(tonumber(args[2]) or 1), 1, 20)
    if not id then say(player, "Usage: /giveitem <itemId> [n]  (weapons: MintSword, Hammer; or any ShopDefs id)") return end
    local profile = DataService.Get(player)
    if not profile then say(player, "Profile not loaded yet") return end
    local EquipService = require(SSS.Services.EquipService)
    local WeaponDefs = require(RS.Modules.WeaponDefs)
    local ShopDefs = require(RS.Modules.ShopDefs)
    if WeaponDefs.Get(id) then
        local uids, why = {}, nil
        for _ = 1, n do -- EUI-1c: stop at the first refusal (one Notify, no more GrantCopy calls)
            local uid, reason = EquipService.GrantCopy(player, id, 1)
            if not uid then why = reason; break end
            table.insert(uids, uid)
        end
        if #uids == n then
            say(player, string.format("giveitem %s x%d -> Weapons %s", id, n, table.concat(uids, ",")))
        else -- addendum §3.3 row 1: "(cap N)" only for a copy_cap refusal
            local eqCap = require(RS.Modules.BagCategories).CapOf("equipment")
            local capText = (why == "copy_cap" and eqCap) and string.format(" (equipment cap %d)", eqCap) or ""
            say(player, string.format("giveitem %s x%d -> granted %s · refused %d%s", id, n, #uids > 0 and table.concat(uids, ",") or "none", n - #uids, capText))
        end
    elseif ShopDefs.Get(id) then
        profile.ShopItems = profile.ShopItems or {}
        profile.ShopItems[id] = (profile.ShopItems[id] or 0) + n
        say(player, string.format("giveitem %s x%d -> ShopItems %d", id, n, profile.ShopItems[id]))
    else
        say(player, "Unknown item id: " .. tostring(id))
        return
    end
    ShopService.PushSync(player)
    ToolService.Refresh(player)
    EquipService.Push(player)
end

handlers.bag = function(player)
    local profile = DataService.Get(player)
    if not profile then say(player, "Profile not loaded yet") return end
    local BagCategories = require(RS.Modules.BagCategories)
    local usage, parts = BagCategories.Usage(profile), {}
    for _, c in ipairs(BagCategories.List) do
        local u = usage[c.id]
        table.insert(parts, string.format("%s %d%s%s", c.name, u.used, u.cap and ("/" .. u.cap) or "", u.over and " Over" or ""))
    end
    say(player, string.format("Bag (BagLevel %s, levels %s) · %s", tostring(profile.BagLevel), BagCategories.LevelsEnabled() and "on" or "off", table.concat(parts, " · ")))
end

-- /fillitems <n> — BAG-V3: set Inventory.CandyStick so the materials category holds n pieces (may pass caps — grandfather tests)
--    ปรับได้แค่ CandyStick: n ต่ำกว่ายอดของชนิดอื่นรวมกัน = CandyStick เหลือ 0 แล้วบอกยอดจริง
handlers.fillitems = function(player, args)
    local n = tonumber(args[1])
    if not n or n < 0 or n % 1 ~= 0 then say(player, "Usage: /fillitems <n>") return end
    local profile = DataService.Get(player)
    if not profile then say(player, "Profile not loaded yet") return end
    profile.Inventory = profile.Inventory or {}
    local BagCategories = require(RS.Modules.BagCategories)
    local new = math.max(0, (profile.Inventory.CandyStick or 0) + n - BagCategories.Usage(profile).materials.used)
    profile.Inventory.CandyStick = new > 0 and new or nil
    SyncInventory:FireClient(player, profile.Inventory)
    ToolService.Refresh(player)
    ShopService.PushSync(player)
    say(player, string.format("Materials filled to %d pieces", BagCategories.Usage(profile).materials.used))
end

-- ตัวแยกคำสั่งตัวเดียวของสคริปต์นี้ — ทั้งทางแชตและทาง DebugInvoke เข้าทางนี้เหมือนกัน
-- คืน ok:boolean, text:string (ทาง Chatted ไม่สนค่าที่คืน — signal ทิ้งอยู่แล้ว)
local function onChatted(player, message)
    local cmd, rest = tostring(message):match("^/(%a+)%s*(.*)$")
    if not cmd then return false, "ไม่ใช่คำสั่ง — ต้องขึ้นต้นด้วย / เช่น \"/setcash 20\"" end
    local h = handlers[cmd:lower()]
    if not h then return false, "ไม่รู้จักคำสั่ง /" .. cmd end   -- คำสั่งอื่น (เช่น /money ของ DevCash_TEMP) — ปล่อยผ่าน ไม่แย่ง
    local args = {}
    for w in rest:gmatch("%S+") do table.insert(args, w) end
    local ok, err = pcall(h, player, args)
    if not ok then
        warn("[Debug] /" .. cmd .. " ผิดพลาด: " .. tostring(err))
        return false, "/" .. cmd .. " ผิดพลาด: " .. tostring(err)
    end
    return true, "/" .. cmd .. " สำเร็จ"
end

local function hook(player)
    player.Chatted:Connect(function(msg) onChatted(player, msg) end)
end
for _, p in ipairs(Players:GetPlayers()) do hook(p) end   -- คนที่เข้ามาก่อนสคริปต์รัน (Studio กด Play เร็ว)
Players.PlayerAdded:Connect(hook)

-- เปิดทางเรียกตรงสำหรับ execute_luau / สคริปต์เทส — เทสได้โดยไม่ต้องพิมพแชต
local DebugCommands = { Handlers = handlers, Run = onChatted }
_G.DebugCommands = DebugCommands

-- 🔌 ServerStorage.DebugInvoke — ทางเรียกที่ไม่ผ่านกล่องแชท Roblox
--    เหตุ: เครื่องมือ automation พิมพ์ลง CoreGui ไม่ได้ ("CoreGUI has keyboard focus") ⇒ QA ยิงคำสั่งทางแชตไม่ได้
--    อยู่ใต้ guard IsStudio บรรทัดบนสุด ⇒ เกมจริงไม่ถูกสร้างทั้ง object และ handler (สคริปต์ return ไปก่อนแล้ว)
--    Invoke(player หรือชื่อผู้เล่น หรือ nil, "/setcash 20") → ok:boolean, text:string
local ServerStorage = game:GetService("ServerStorage")

local function resolvePlayer(who)
    if typeof(who) == "Instance" and who:IsA("Player") then return who end
    if type(who) == "string" then
        local p = Players:FindFirstChild(who)
        if p and p:IsA("Player") then return p end
        for _, q in ipairs(Players:GetPlayers()) do
            if q.Name:lower() == who:lower() then return q end
        end
        return nil
    end
    if who == nil then return Players:GetPlayers()[1] end   -- Studio solo play = มีผู้เล่นคนเดียว
    return nil
end

local old = ServerStorage:FindFirstChild("DebugInvoke")
if old then old:Destroy() end   -- กด Play ซ้ำ / แก้สคริปต์ระหว่างรัน ⇒ ไม่ให้ตัวเก่าค้าง
DebugCommands.Invoke = Instance.new("BindableFunction")
DebugCommands.Invoke.Name = "DebugInvoke"
DebugCommands.Invoke.Parent = ServerStorage

DebugCommands.Invoke.OnInvoke = function(who, command)
    local player = resolvePlayer(who)
    if not player then return false, "ไม่พบผู้เล่น: " .. tostring(who) end
    if type(command) ~= "string" then return false, 'ต้องส่งคำสั่งเป็นสตริง เช่น "/setcash 20"' end
    capture = {}
    local ok, text = onChatted(player, command)   -- ตัวแยกคำสั่งตัวเดียวกับทางแชต — ไม่มี logic ซ้ำ
    local said = table.concat(capture, "\n")
    capture = nil
    if said ~= "" then text = said end
    return ok, text
end

print("[Debug] DebugCommands พร้อม (Studio เท่านั้น) — /setcash <n> · /givemat <id> <n> · /mats · /givebp <zone|all> · /bpdrop <rate> · /bproll <zone> <n> · /bpforget <zone|all> · /bprespawn [zone|all] [n] · /snap [inv|rooms] · /bag · /fillitems <n>")
print("[Debug] ServerStorage.DebugInvoke พร้อม — Invoke(playerหรือชื่อ, \"/setcash 20\") → ok, text")
