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
local EconomyService = require(SSS.Services.EconomyService)   -- PushSync = เส้นทางเดียวกับ CraftService ตอนหักค่าคราฟ
local ShopService    = require(SSS.Services.ShopService)      -- StackCap = เพดานกระเป๋าต่อชนิด
local ToolService    = require(SSS.Services.ToolService)      -- Refresh = อัปเดต hotbar เมื่อคลังเปลี่ยน

local Notify        = RS.Remotes.Notify
local SyncInventory = RS.Remotes.SyncInventory

-- ตอบกลับ 2 ทางเสมอ: print ลง Output (คนขับอัตโนมัติอ่านได้) + Notify ขึ้นจอผู้เล่น
-- capture ≠ nil ⇒ กำลังถูกเรียกผ่าน DebugInvoke ⇒ เก็บข้อความเดียวกันไว้ส่งกลับเป็นค่า return ด้วย
local capture = nil
local function say(player, msg)
    print("[Debug] " .. player.Name .. " ← " .. msg)
    pcall(function() Notify:FireClient(player, msg) end)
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

print("[Debug] DebugCommands พร้อม (Studio เท่านั้น) — /setcash <n> · /givemat <id> <n> · /mats")
print("[Debug] ServerStorage.DebugInvoke พร้อม — Invoke(playerหรือชื่อ, \"/setcash 20\") → ok, text")
