-- จัดการข้อมูลผู้เล่นด้วย ProfileStore (session locking + auto-save จริง)
-- DataService.Get(player) คืน Profile.Data (รูปแบบเดิม: Cash, Plot.Slots, Stats, LastLogout)
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local SSS = game:GetService("ServerScriptService")
local Config = require(RS.Modules.Config)
local ProfileStore = require(SSS.ProfileStore)
local BlueprintDefs = require(RS.Modules.BlueprintDefs)   -- โมดูลข้อมูลล้วน (ไม่ require อะไรกลับ) · ยกขึ้นมาก่อน migrateSchema เพราะขั้น v5 ใช้ตอนโหลด (S4)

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
    Version = 6,                    -- 🔢 schema version ของโปรไฟล์ (ดู migrateSchema ข้างล่าง) — ต้องเท่า SCHEMA_VERSION เสมอ
}

-- 🔢 migration ตาม schema version — จุดเดียวของทั้งเกมที่ไต่เวอร์ชันข้อมูลผู้เล่น (เรียกหลัง Reconcile เสมอ)
-- วิธีเพิ่มขั้นใหม่: เขียน `if v < N then ...ย้ายข้อมูล...; v = N end` ต่อท้าย แล้วขยับทั้ง SCHEMA_VERSION และ PROFILE_TEMPLATE.Version เป็น N
-- ⚠️ ห้ามเปลี่ยนความหมาย field เดิม · ห้ามลบของผู้เล่นในนี้ เว้นแต่ CEO อนุมัติชัดแจ้งโดยระบุ field ทีละตัว — migration ที่ทำข้อมูลหาย กู้คืนไม่ได้
--    ข้อยกเว้นที่อนุมัติแล้ว: v4 (CEO W3 2 ต.ค. 2026) ล้างห้อง + สูตร L1–L7 ตาม PLAN_FINAL_v2 §4.1 · field อื่นทั้งหมดคงค่าเดิม
--                            v5 (dl-034 · CEO 11 ต.ค. 2026) ใบ Blueprint ในกระเป๋า → Learned แล้วล้าง Blueprints + คีย์ blueprint: ใน Carried/SeenItems · Learned เดิมไม่แตะ
--                            v6 (CEO 12 ต.ค. 2026) ลบ Learned.bp_zone_Sweet ที่ได้ฟรีจาก template/v4 L5 · คีย์อื่นใน Learned ไม่แตะ
-- หมายเหตุขอบเขตรอบแรก: โปรไฟล์ก่อนมี Version จะถูก Reconcile เติมเป็น 1 ไปแล้ว ⇒ แยกจากโปรไฟล์ใหม่ไม่ได้
-- ซึ่งไม่เป็นไร เพราะ v0→v1 ไม่มีการย้ายข้อมูลเลย (เพิ่ม field ล้วน ๆ ซึ่ง Reconcile จัดการครบ) — ตั้งแต่ v2 ไปจะแยกได้ชัด
local SCHEMA_VERSION = 6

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
    data.Version = math.max(v, SCHEMA_VERSION)   -- โปรไฟล์จากบิลด์ใหม่กว่า (v สูงกว่า) คงเลขเดิมไว้ ไม่ถอยหลัง
    return v4log, v5log, v6log
end

local PlayerStore = ProfileStore.New("PlayerData_v1", PROFILE_TEMPLATE)

local sessions = {}  -- [player] = profile (session object)
local datas    = {}  -- [player] = profile.Data
local pendingNotice = setmetatable({}, { __mode = "k" })  -- [profile.Data] = toast migration v5 ที่รอ SyncCraftBook แรก (CraftBook ยิงแล้วลบ)

function DataService.Get(player)
    return datas[player]
end

-- โหลด/เริ่ม session (ยิลด์) — คืน Profile.Data หรือ nil ถ้าล้มเหลว
-- Seam-B: ส่วนกลางของ Load แยกให้รับ store/key ได้ — เกมจริงส่ง PlayerStore เสมอ (DataService.Load ด้านล่าง) · เทสส่ง store.Mock ผ่าน _QA.LoadFromStore
local function loadFromStore(store, key, player)
    local profile = store:StartSessionAsync(key, {
        Cancel = function() return player.Parent ~= Players end,
    })

    if profile == nil then
        player:Kick("Your data failed to load — please rejoin")
        return nil
    end

    profile:AddUserId(player.UserId)   -- GDPR
    profile:Reconcile()                -- เติม field ใหม่ ๆ ที่เพิ่มภายหลัง
    local v4log, v5log, v6log = migrateSchema(profile.Data)   -- 🔢 ไต่เวอร์ชันข้อมูล (ต้องอยู่หลัง Reconcile — ไม่งั้น field ใหม่ยังไม่มีให้ดู)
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
DataService._QA = { Template = PROFILE_TEMPLATE, Migrate = migrateSchema, MigrateV5 = migrateV5, MigrateV6 = migrateV6, SchemaVersion = SCHEMA_VERSION }
-- 🧪 Seam-B (QA): โหลดโปรไฟล์ผ่านเส้นทาง Load จริง (StartSession→Reconcile→migrate→handout) บน store ที่เทสส่งมา (`store.Mock`)
--    มีเฉพาะใน Studio และเช็ค IsStudio ซ้ำตอนเรียก ⇒ เกมจริงไม่มีทางเรียกได้
if game:GetService("RunService"):IsStudio() then
    DataService._QA.LoadFromStore = function(store, key, player)
        assert(game:GetService("RunService"):IsStudio(), "[DataService] _QA.LoadFromStore: Studio only")
        return loadFromStore(store, key, player)
    end
end

return DataService
