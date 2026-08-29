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
    Plot = { Slots = {}, UnlockedSlots = Config.StartingSlots, TreeLevel = 1 },
    Inventory = {},                 -- คลังวัตถุดิบ (key = material id ตาม MaterialDefs — เพิ่มตอนเก็บ)
    RoomItems = {},                 -- ไอเทมห้องที่ซื้อแล้วรอวาง [gradeStr]=count
    ShopItems = {},                 -- ไอเทมที่ซื้อจากร้าน (key = id ตาม ShopDefs)
    BagLevel = 1,                   -- ระดับกระเป๋า (Config.BagLevels) — cap ต่อชนิด + จำนวนช่องพก
    RollerLevel = 1,                -- ระดับแท่นสุ่มห้อง (Config.RollerLevels) — ตัวคูณโชคเกรดห้อง
    Stats = { Playtime = 0, Built = 0 },
    LastLogout = 0,                 -- 0 = ผู้เล่นใหม่ (ยังไม่เคยเซฟ) -> ไม่คิดรายได้ออฟไลน์
}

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

    -- 🧪 เทส (Studio เท่านั้น — มี guard IsStudio จึงไม่หลุดเข้าเกมจริง): เติมห้อง SSS (grade 9) ในคลังให้พอเทส L1-L5 (สูงสุด 66 ช่อง)
    if game:GetService("RunService"):IsStudio() then
        local data = profile.Data
        data.RoomItems = data.RoomItems or {}
        -- แจกแบบเดียวพอ (2026-08-22 ตามผู้ใช้) — เดิม 7 แบบ = 7 ชนิด กินช่องกระเป๋าจนไอเทมร้านไม่เหลือที่
        local testModels = { "ห้องพักธรรมดา-1" }
        for _, m in ipairs(testModels) do
            local key = "9_" .. m   -- 9 = SSS · format "<grade>_<modelId>"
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
