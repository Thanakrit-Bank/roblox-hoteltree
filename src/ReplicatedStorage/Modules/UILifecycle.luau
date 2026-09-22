-- 🔁 UILifecycle — ปิด panel/modal ที่ค้างอยู่เมื่อตัวละครตายหรือเกิดใหม่
-- ScreenGui ในเพลสนี้ตั้ง ResetOnSpawn = false ทุกตัว (state จะได้ไม่หายตอน respawn)
--   ⇒ ไม่มีอะไรปิด UI ให้เอง ทุก controller จึงฝาก "ฟังก์ชันปิดของตัวเอง" ไว้ที่นี่จุดเดียว
-- ใช้:  local UILifecycle = require(RS.Modules.UILifecycle)
--       UILifecycle.bindClose(closePanel)   ← ส่ง hide/close ที่ controller มีอยู่แล้ว
--       (ที่นี่ไม่เขียน logic ปิดเอง — รู้แค่ "เมื่อไร" ไม่รู้ "ปิดอะไร")
local Players = game:GetService("Players")

local UILifecycle = {}
local player = Players.LocalPlayer
local closers = {}     -- [fn] = true — ฟังก์ชันปิดของทุก controller (อยู่ตลอดอายุ client)
local charConns = {}   -- connection ของ "ตัวละครปัจจุบัน" — ผูกใหม่ทุก CharacterAdded และตัดของเก่าเสมอ

local function closeAll(reason)
    for fn in pairs(closers) do
        local ok, err = pcall(fn, reason)
        if not ok then warn("[UILifecycle] ฟังก์ชันปิด UI ล้ม: " .. tostring(err)) end
    end
end

local function dropCharConns()
    for _, c in ipairs(charConns) do
        if c then c:Disconnect() end
    end
    table.clear(charConns)
end

-- ผูก Humanoid.Died ของตัวละครที่ส่งเข้ามา (ตัวปัจจุบันและตัวถัดไปใช้ทางนี้ทางเดียว)
local function hookChar(char)
    dropCharConns()   -- ตัดของร่างก่อนหน้าก่อนผูกใหม่ทุกครั้ง — กัน connection leak
    if not char then return end
    local hum = char:FindFirstChildWhichIsA("Humanoid")
    if hum then
        table.insert(charConns, hum.Died:Connect(function() closeAll("died") end))
        return
    end
    -- Humanoid ยังไม่มาพร้อมตัวละคร (เกิดได้ในเฟรมแรก) — รอชิ้นที่ใช่แล้วผูก
    local waitConn
    waitConn = char.ChildAdded:Connect(function(child)
        if child:IsA("Humanoid") then
            waitConn:Disconnect()
            table.insert(charConns, child.Died:Connect(function() closeAll("died") end))
        end
    end)
    table.insert(charConns, waitConn)
end

-- คืนฟังก์ชันถอนการผูกไว้ให้ (เผื่อ controller ถูก destroy — ตอนนี้ยังไม่มีใครเรียก)
function UILifecycle.bindClose(fn)
    if type(fn) ~= "function" then
        warn("[UILifecycle] bindClose ต้องรับฟังก์ชัน แต่ได้ " .. typeof(fn))
        return function() end
    end
    closers[fn] = true
    return function() closers[fn] = nil end
end

player.CharacterAdded:Connect(function(char)
    closeAll("respawn")   -- เกิดใหม่ = ปิดของที่ค้างจากร่างก่อน (ตายแบบไม่ผ่าน Died ก็ยังถูกเก็บ)
    hookChar(char)
end)
hookChar(player.Character)

return UILifecycle
