-- จัดการข้อมูลผู้เล่นด้วย ProfileStore (session locking + auto-save จริง)
-- DataService.Get(player) คืน Profile.Data (รูปแบบเดิม: Cash, Plot.Slots, Stats, LastLogout)
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local SSS = game:GetService("ServerScriptService")
local Config = require(RS.Modules.Config)
local ProfileStore = require(SSS.ProfileStore)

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
    Version = 3,                    -- 🔢 schema version ของโปรไฟล์ (ดู migrateSchema ข้างล่าง) — ต้องเท่า SCHEMA_VERSION เสมอ
}

-- 🔢 migration ตาม schema version — จุดเดียวของทั้งเกมที่ไต่เวอร์ชันข้อมูลผู้เล่น (เรียกหลัง Reconcile เสมอ)
-- วิธีเพิ่มขั้นใหม่: เขียน `if v < N then ...ย้ายข้อมูล...; v = N end` ต่อท้าย แล้วขยับทั้ง SCHEMA_VERSION และ PROFILE_TEMPLATE.Version เป็น N
-- ⚠️ ห้ามเปลี่ยนความหมาย field เดิม ห้ามลบของผู้เล่นในนี้ — migration ที่ทำข้อมูลหาย กู้คืนไม่ได้
-- หมายเหตุขอบเขตรอบแรก: โปรไฟล์ก่อนมี Version จะถูก Reconcile เติมเป็น 1 ไปแล้ว ⇒ แยกจากโปรไฟล์ใหม่ไม่ได้
-- ซึ่งไม่เป็นไร เพราะ v0→v1 ไม่มีการย้ายข้อมูลเลย (เพิ่ม field ล้วน ๆ ซึ่ง Reconcile จัดการครบ) — ตั้งแต่ v2 ไปจะแยกได้ชัด
local SCHEMA_VERSION = 3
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
    -- ประกาศขั้นถัดไปตรงนี้: if v < 4 then ... v = 4 end
    data.Version = math.max(v, SCHEMA_VERSION)   -- โปรไฟล์จากบิลด์ใหม่กว่า (v สูงกว่า) คงเลขเดิมไว้ ไม่ถอยหลัง
end

local PlayerStore = ProfileStore.New("PlayerData_v1", PROFILE_TEMPLATE)

local sessions = {}  -- [player] = profile (session object)
local datas    = {}  -- [player] = profile.Data

function DataService.Get(player)
    return datas[player]
end

-- โหลด/เริ่ม session (ยิลด์) — คืน Profile.Data หรือ nil ถ้าล้มเหลว
function DataService.Load(player)
    local profile = PlayerStore:StartSessionAsync("Player_" .. player.UserId, {
        Cancel = function() return player.Parent ~= Players end,
    })

    if profile == nil then
        player:Kick("โหลดข้อมูลไม่สำเร็จ กรุณาลองเข้าใหม่")
        return nil
    end

    profile:AddUserId(player.UserId)   -- GDPR
    profile:Reconcile()                -- เติม field ใหม่ ๆ ที่เพิ่มภายหลัง
    migrateSchema(profile.Data)        -- 🔢 ไต่เวอร์ชันข้อมูล (ต้องอยู่หลัง Reconcile — ไม่งั้น field ใหม่ยังไม่มีให้ดู)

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
    end

    profile.OnSessionEnd:Connect(function()
        datas[player] = nil
        sessions[player] = nil
        player:Kick("เซสชันข้อมูลสิ้นสุด (อาจถูกเปิดจากที่อื่น)")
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

return DataService
