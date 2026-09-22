-- 🛡️ RateLimit — ตัวกลางกันยิง remote รัวจาก client (2026-09-18)
--   แพตเทิร์น cooldown table เดิมที่เขียนซ้ำกันหลายจุด (PlotService ×ห้า · CraftService ×1) ยกมาไว้ที่เดียว
--
-- ใช้:  if not RateLimit.check(player, "RequestSell", RateLimit.Action) then return end
--   check() → true  = ผ่าน ทำต่อได้ (ประทับเวลาใหม่ให้เลย)
--   check() → false = เร็วเกิน ทิ้งคำขอนี้เงียบ ๆ (ไม่ error ไม่แจ้งผู้เล่น — เหมือนที่ debounce เดิมทำ)
--
-- ⚠️ นี่คือ "กันยิงรัว" อย่างเดียว ไม่ใช่ตัวตรวจสิทธิ์ — เจ้าของ/ชนิดข้อมูล/ระยะ ยังต้องตรวจใน handler เหมือนเดิม
-- 🧹 ล้างตัวเองตอนผู้เล่นออก (PlayerRemoving) ⇒ ไม่สะสม entry ของคนที่ออกไปแล้วตลอดอายุเซิร์ฟ (ใช้ UserId เป็น key ไม่ใช่ Player object)
local Players = game:GetService("Players")

local RateLimit = {}

-- คูลดาวน์มาตรฐาน (วินาที) — ส่งค่าเองได้ถ้าจุดไหนต้องการต่างจากนี้
RateLimit.Action = 0.3   -- กดปุ่มปกติ (ซื้อ/ขาย/วางห้อง/อัปเกรด) — เร็วกว่ามนุษย์กดรัวได้จริง
RateLimit.Sync   = 1     -- คำขอที่ตอบด้วยการ serialize คลังทั้งก้อน (RequestShopSync / RequestRoomSync) — แพงกว่ามาก

local last = {}   -- [userId] = { [key] = os.clock() ของคำขอล่าสุดที่ผ่าน }

-- ผ่านไหม? ถ้าผ่านจะประทับเวลาใหม่ให้เอง (ถ้าไม่ผ่าน เวลาเดิมคงไว้ — ยิงรัวไม่ทำให้คูลดาวน์ยืดออกไปเรื่อย ๆ)
function RateLimit.check(player, key, cooldown)
    if typeof(player) ~= "Instance" or not player:IsA("Player") then return false end
    local uid = player.UserId
    local byKey = last[uid]
    if not byKey then byKey = {}; last[uid] = byKey end
    local t = os.clock()
    local prev = byKey[key]
    if prev and (t - prev) < (cooldown or RateLimit.Action) then return false end
    byKey[key] = t
    return true
end

-- ประทับเวลาเฉย ๆ โดยไม่ตรวจ — ใช้ตอนอยากเริ่มนับคูลดาวน์จากเหตุการณ์ฝั่ง server เอง
-- (เช่น วาร์ปด้วยลิฟต์เสร็จ → กันแท่นที่เหยียบซ้ำเปิดเมนูขึ้นมาอีก)
function RateLimit.stamp(player, key)
    if typeof(player) ~= "Instance" or not player:IsA("Player") then return end
    local uid = player.UserId
    local byKey = last[uid]
    if not byKey then byKey = {}; last[uid] = byKey end
    byKey[key] = os.clock()
end

-- ล้างคูลดาวน์ (key = nil คือล้างทั้งคน) — ปกติไม่ต้องเรียก PlayerRemoving ล้างให้อยู่แล้ว
function RateLimit.clear(player, key)
    if typeof(player) ~= "Instance" or not player:IsA("Player") then return end
    local uid = player.UserId
    if key == nil then
        last[uid] = nil
    elseif last[uid] then
        last[uid][key] = nil
    end
end

Players.PlayerRemoving:Connect(function(p) last[p.UserId] = nil end)

return RateLimit
