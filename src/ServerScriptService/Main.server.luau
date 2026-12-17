-- ตัวโหลดหลัก: บูต service + จัดการ lifecycle ผู้เล่น
local Players = game:GetService("Players")
local SSS = game:GetService("ServerScriptService")
-- ⏱ WaitForChild มี timeout — ของไม่มาใน 10 วิ ให้ warn แล้วหยุด ดีกว่าค้างเงียบทั้งเซสชัน
local WAIT = 10
local Services = SSS:WaitForChild("Services", WAIT)
if not Services then
    warn(("[Main] ไม่พบ ServerScriptService.Services ภายใน %d วิ — หยุดการบูตบริการ"):format(WAIT))
    return
end

local DataService      = require(Services.DataService)
local EconomyService   = require(Services.EconomyService)
local PlotService      = require(Services.PlotService)
local CharacterService = require(Services.CharacterService)
local MaterialService  = require(Services.MaterialService)
local CraftService     = require(Services.CraftService)
local ToolService    = require(Services.ToolService)
local GuestService   = require(Services.GuestService)
local CloudService   = require(Services.CloudService)
local ShopService    = require(Services.ShopService)
local OreService = require(Services.OreService)
local EquipService = require(Services.EquipService)   -- TAG-3b: equipment slots + remotes
local HotbarService = require(Services.HotbarService)   -- SM-2b: single owner of Hotbar/Carried (SAVE-MIG 2.4)
local MonsterService = require(Services.MonsterService)   -- MONSTER-M2b: monster setup, death, graveyard, respawn

HotbarService.Init()   -- SM-2b: first, so the hotbar remotes exist before any client asks (Remotes.get waits 10 s)
DataService.Init()
EconomyService.Init()
PlotService.Init()
CharacterService.Init()
MaterialService.Init()
CraftService.Init()
ToolService.Init()
GuestService.Init()
CloudService.Init()
ShopService.Init()
local okOre, errOre = pcall(OreService.Init)
if not okOre then warn("[OreService] Init failed:", errOre) end
EquipService.Init()
do local okMon, errMon = pcall(MonsterService.Init); if not okMon then warn("[MonsterService] Init failed:", errMon) end end
do local okPR, errPR = pcall(function() require(Services.PlayerRespawnService).Init() end); if not okPR then warn("[PlayerRespawnService] Init failed:", errPR) end end   -- RESPAWN-TIMES: player 60 s wait + RespawnAt

-- เรียก fn แบบกันพัง: service ตัวใดตัวหนึ่ง error จะไม่ตัด service ถัดไป (โปรไฟล์โหลดมาแล้ว)
local function safe(label, fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then warn("[Main] "..label.." error: "..tostring(err)) end
end

local function onPlayerAdded(player)
    local profile = DataService.Load(player)   -- ยิลด์: เริ่ม ProfileStore session
    if not profile then return end             -- โหลดไม่สำเร็จ/ถูก kick
    safe("AssignPlot", PlotService.AssignPlot, player, profile)
    safe("Economy", EconomyService.OnPlayerReady, player, profile)
    safe("Material", MaterialService.OnPlayerReady, player, profile)
    safe("Craft", CraftService.OnPlayerReady, player, profile)
    safe("Hotbar", HotbarService.OnPlayerReady, player)   -- SM-2b: SyncHotbar after the profile loads, before Tools are built
    safe("Tool", ToolService.OnPlayerReady, player, profile)
    safe("Guest", GuestService.OnPlayerReady, player, profile)
    safe("Shop", ShopService.OnPlayerReady, player, profile)
    safe("Equip", EquipService.OnPlayerReady, player)
end

local function onPlayerRemoving(player)
    safe("EconomyLeaving", EconomyService.OnPlayerLeaving, player)
    safe("ReleasePlot", PlotService.ReleasePlot, player)
    DataService.Release(player)   -- ต้องรันเสมอ (เซฟ+ปลด session lock) — ไม่ห่อ pcall เพื่อให้ error โผล่ชัด
end

Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(onPlayerRemoving)
for _, p in ipairs(Players:GetPlayers()) do
    task.spawn(onPlayerAdded, p)
end

print("[HotelTycoon] Server services started.")
