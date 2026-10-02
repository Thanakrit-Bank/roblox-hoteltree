-- คราฟต์ห้องพักจากวัตถุดิบ -> ได้ไอเทมห้อง (RoomItems) ไปวางเอง
-- itemKey = "<grade>_<modelId>" เช่น "3_ห้องพักธรรมดา-2" (modelId จาก RoomModelDefs — เกรดเดียวกันแตกหลาย key ตามแบบ)
local RS = game:GetService("ReplicatedStorage")

local Config        = require(RS.Modules.Config)
local RoomDefs      = require(RS.Modules.RoomDefs)
local RoomCraftDefs = require(RS.Modules.RoomCraftDefs)
local RoomModelDefs = require(RS.Modules.RoomModelDefs)
local DataService   = require(script.Parent.DataService)
local ToolService   = require(script.Parent.ToolService)  -- อัปเดต hotbar เมื่อคลังเปลี่ยน (ToolService require แค่ DataService — ไม่ circular)
local RateLimit     = require(RS.Modules.RateLimit)       -- 🛡️ คูลดาวน์กลาง (เดิมมีตาราง lastAction ของตัวเอง)

local Notify        = RS.Remotes.Notify
local SyncInventory = RS.Remotes.SyncInventory
local SyncRoomItems = RS.Remotes.SyncRoomItems
local RequestCraft  = RS.Remotes.RequestCraft
local RequestRecycleRoom = RS.Remotes.RequestRecycleRoom
local RequestDiscardItem  = RS.Remotes.RequestDiscardItem
local RECYCLE_RATE = Config.RecycleRate   -- ⚙️ จูนที่ Modules.Config จุดเดียว — คุมทั้งจำนวนวัตถุดิบที่คืนและ % ในข้อความ
local ACTION_COOLDOWN = 0.3    -- วินาทีขั้นต่ำระหว่างคำขอ craft/recycle/discard ต่อผู้เล่น (กันยิงรัว)
local CRAFT_EXTRA_DIST = 8     -- เผื่อจากระยะ CraftPrompt (lag/ขอบโต๊ะ) — server เช็คระยะถึง "โต๊ะที่ prompt เกาะ" จริง
local PlotService              -- lazy require (กัน circular)
local EconomyService           -- lazy require (กัน circular) — ใช้ PushSync ส่งยอดเงินใหม่ให้ client หลังหักค่าคราฟ

-- คืน true = "เร็วเกิน ทิ้งคำขอนี้" — คงความหมายเดิมไว้ จุดเรียกทั้ง 3 จุดไม่ต้องกลับตรรกะ
-- (ตัวนับเวลาย้ายไปอยู่ Modules.RateLimit แล้ว — craft/recycle/discard ใช้ key เดียวกันเหมือนเดิม)
local function throttled(player)
    return not RateLimit.check(player, "CraftAction", ACTION_COOLDOWN)
end

-- ต้องอยู่ที่โต๊ะคราฟในแปลงของตัวเอง — วัดถึงชิ้นที่ CraftPrompt เกาะ (โต้ะในโมเดล)
--    ⚠️ อย่าวัดจาก CraftStation: มันอยู่กลาง bounding box ของแท่น ห่างโต้ะ ~32 studs (วัดจริง 2026-09-12 ทุกแปลง)
local function nearOwnCraftTable(player)
    PlotService = PlotService or require(script.Parent.PlotService)
    local plot = PlotService.GetPlot(player)
    local prompt = plot and plot:FindFirstChild("CraftPrompt", true)
    local host = prompt and prompt.Parent
    local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
    if not (host and host:IsA("BasePart") and hrp) then return false end
    return (hrp.Position - host.Position).Magnitude <= prompt.MaxActivationDistance + CRAFT_EXTRA_DIST
end

local CraftService = {}

-- คราฟต์ด้วยเกรดที่เลือกจากสูตร ส่วนธีม/แบบ (modelId) สุ่มให้ตอนคราฟต์สำเร็จ (เหมือนสุ่มจากแท่น)
function CraftService.RequestCraft(player, grade)
    if throttled(player) then return end
    local g = tonumber(grade); if not g then return end
    local recipe = RoomCraftDefs.Get(g); if not recipe then return end
    local def = RoomDefs.Get(g); if not def then return end
    local profile = DataService.Get(player); if not profile then return end
    if not nearOwnCraftTable(player) then
        Notify:FireClient(player, "Go to the craft table on your own plot"); return
    end

    for matId, amount in pairs(recipe.cost) do
        if (profile.Inventory[matId] or 0) < amount then
            Notify:FireClient(player, "Not enough materials for " .. def.name); return
        end
    end
    -- 💰 ต้นทุนเงินสดต่อครั้ง (RoomCraftDefs.cash) — เช็คให้ครบทั้งเงินและวัตถุดิบก่อน แล้วค่อยหักทั้งคู่ (ห้ามหักครึ่งๆ)
    --    สูตรที่ยังไม่มีคอลัมน์ cash → 0 = พฤติกรรมเดิมเป๊ะ
    local cashCost = recipe.cash or 0
    if cashCost > 0 and (profile.Cash or 0) < cashCost then
        Notify:FireClient(player, "Not enough money for " .. def.name); return
    end
    for matId, amount in pairs(recipe.cost) do
        profile.Inventory[matId] -= amount
        if profile.Inventory[matId] <= 0 then profile.Inventory[matId] = nil end
    end
    if cashCost > 0 then
        profile.Cash -= cashCost
        EconomyService = EconomyService or require(script.Parent.EconomyService)
        EconomyService.PushSync(player)   -- ส่งยอดเงินใหม่ให้ client (เส้นทางเดียวกับ PlotService ตอนซื้อ/ขาย)
    end
    local modelId = RoomModelDefs.RandomId({ pool = "pull" })   -- [CEO C3] คราฟเดิมได้แต่ StandardRoom
    local itemKey = g.."_"..modelId
    profile.RoomItems[itemKey] = (profile.RoomItems[itemKey] or 0) + 1

    SyncInventory:FireClient(player, profile.Inventory)
    SyncRoomItems:FireClient(player, profile.RoomItems)
    ToolService.Refresh(player)
    Notify:FireClient(player, string.format("Crafted %s! Open Inventory to place it", def.name))
end

function CraftService.RequestRecycleRoom(player, itemKey)
    if throttled(player) then return end
    if typeof(itemKey) ~= "string" then return end
    local gradeStr = itemKey:match("^(%d+)_")
    local g = gradeStr and tonumber(gradeStr)
    if not g then return end
    local def = RoomDefs.Get(g)
    local recipe = RoomCraftDefs.Get(g)
    local profile = DataService.Get(player); if not profile then return end
    -- ไม่มีชิ้นนี้ในกระเป๋า → บอกผู้เล่นด้วย (เดิมเงียบสนิท ยิง remote แล้วเหมือนไม่มีอะไรเกิดขึ้น)
    -- ใช้ข้อความเดียวกับตอนวางห้อง (PlotService.RequestPlaceRoom) ให้สอดคล้องกัน
    if (profile.RoomItems[itemKey] or 0) <= 0 then
        Notify:FireClient(player, "You don't have this room item"); return
    end
    if not recipe then
        Notify:FireClient(player, "This grade can't be recycled (roll-only)"); return
    end
    profile.RoomItems[itemKey] -= 1
    if profile.RoomItems[itemKey] <= 0 then profile.RoomItems[itemKey] = nil end
    -- 🎒 คืนไม่เกินเพดานกระเป๋า (กติกาเดียวกับตอนเก็บ) — ส่วนที่ล้นหายไป แจ้งผู้เล่น
    local cap = require(script.Parent.ShopService).StackCap(profile)
    local lost = 0
    for matId, amt in pairs(recipe.cost) do
        local back = math.floor(amt * RECYCLE_RATE)
        if back > 0 then
            local cur = profile.Inventory[matId] or 0
            local new = math.min(cur + back, math.max(cap, cur))
            lost += cur + back - new
            profile.Inventory[matId] = new
        end
    end
    SyncInventory:FireClient(player, profile.Inventory)
    SyncRoomItems:FireClient(player, profile.RoomItems)
    ToolService.Refresh(player)
    Notify:FireClient(player, string.format("Recycled %s — %d%% materials returned", def and def.name or "Room", math.floor(RECYCLE_RATE * 100))
        .. (lost > 0 and string.format(" (%d lost: bag full)", lost) or ""))
end

function CraftService.RequestDiscardItem(player, cat, id, amount)
    if throttled(player) then return end
    if typeof(id) ~= "string" then return end
    local profile = DataService.Get(player); if not profile then return end
    local n = math.max(1, math.floor(tonumber(amount) or 1))
    if cat == "material" then
        local have = profile.Inventory[id] or 0
        if have <= 0 then return end
        profile.Inventory[id] = (have - n > 0) and (have - n) or nil
        SyncInventory:FireClient(player, profile.Inventory)
        ToolService.Refresh(player)
        Notify:FireClient(player, "Discarded material")
    elseif cat == "room" then
        local itemKey = tostring(id)
        local have = profile.RoomItems[itemKey] or 0
        if have <= 0 then return end
        profile.RoomItems[itemKey] = (have - n > 0) and (have - n) or nil
        SyncRoomItems:FireClient(player, profile.RoomItems)
        ToolService.Refresh(player)
        Notify:FireClient(player, "Discarded room item")
    end
end

function CraftService.OnPlayerReady(player, profile)
end

function CraftService.Init()
    local stray = workspace:FindFirstChild("CraftStation")
    if stray then stray:Destroy() end
    RequestCraft.OnServerEvent:Connect(function(p, grade) CraftService.RequestCraft(p, grade) end)
    RequestRecycleRoom.OnServerEvent:Connect(function(p, itemKey) CraftService.RequestRecycleRoom(p, itemKey) end)
    RequestDiscardItem.OnServerEvent:Connect(function(p, cat, id, amt) CraftService.RequestDiscardItem(p, cat, id, amt) end)
    -- ไม่ต้องล้างตารางเองแล้ว — Modules.RateLimit ล้าง entry ตอน PlayerRemoving ให้ทั้งเกมที่เดียว
end

return CraftService
