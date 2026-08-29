-- คราฟต์ห้องพักจากวัตถุดิบ -> ได้ไอเทมห้อง (RoomItems) ไปวางเอง
-- itemKey = "<grade>_<modelId>" เช่น "3_macaron_standard" (เกรด+ธีม/แบบรวมกันเป็นไอเทมเดียว)
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")

local RoomDefs      = require(RS.Modules.RoomDefs)
local RoomCraftDefs = require(RS.Modules.RoomCraftDefs)
local RoomModelDefs = require(RS.Modules.RoomModelDefs)
local DataService   = require(script.Parent.DataService)
local ToolService   = require(script.Parent.ToolService)  -- อัปเดต hotbar เมื่อคลังเปลี่ยน (ToolService require แค่ DataService — ไม่ circular)

local Notify        = RS.Remotes.Notify
local SyncInventory = RS.Remotes.SyncInventory
local SyncRoomItems = RS.Remotes.SyncRoomItems
local RequestCraft  = RS.Remotes.RequestCraft
local RequestRecycleRoom = RS.Remotes.RequestRecycleRoom
local RequestDiscardItem  = RS.Remotes.RequestDiscardItem
local RECYCLE_RATE = 0.5

local CraftService = {}

-- คราฟต์ด้วยเกรดที่เลือกจากสูตร ส่วนธีม/แบบ (modelId) สุ่มให้ตอนคราฟต์สำเร็จ (เหมือนสุ่มจากแท่น)
function CraftService.RequestCraft(player, grade)
    local g = tonumber(grade); if not g then return end
    local recipe = RoomCraftDefs.Get(g); if not recipe then return end
    local def = RoomDefs.Get(g); if not def then return end
    local profile = DataService.Get(player); if not profile then return end

    for matId, amount in pairs(recipe.cost) do
        if (profile.Inventory[matId] or 0) < amount then
            Notify:FireClient(player, "Not enough materials for " .. def.name); return
        end
    end
    for matId, amount in pairs(recipe.cost) do
        profile.Inventory[matId] -= amount
    end
    local modelId = RoomModelDefs.RandomId()
    local itemKey = g.."_"..modelId
    profile.RoomItems[itemKey] = (profile.RoomItems[itemKey] or 0) + 1

    SyncInventory:FireClient(player, profile.Inventory)
    SyncRoomItems:FireClient(player, profile.RoomItems)
    ToolService.Refresh(player)
    Notify:FireClient(player, string.format("Crafted %s! Open Inventory to place it", def.name))
end

function CraftService.RequestRecycleRoom(player, itemKey)
    if typeof(itemKey) ~= "string" then return end
    local gradeStr = itemKey:match("^(%d+)_")
    local g = gradeStr and tonumber(gradeStr)
    if not g then return end
    local def = RoomDefs.Get(g)
    local recipe = RoomCraftDefs.Get(g)
    local profile = DataService.Get(player); if not profile then return end
    if (profile.RoomItems[itemKey] or 0) <= 0 then return end
    if not recipe then
        Notify:FireClient(player, "This grade can't be recycled (roll-only)"); return
    end
    profile.RoomItems[itemKey] -= 1
    if profile.RoomItems[itemKey] <= 0 then profile.RoomItems[itemKey] = nil end
    for matId, amt in pairs(recipe.cost) do
        local back = math.floor(amt * RECYCLE_RATE)
        if back > 0 then profile.Inventory[matId] = (profile.Inventory[matId] or 0) + back end
    end
    SyncInventory:FireClient(player, profile.Inventory)
    SyncRoomItems:FireClient(player, profile.RoomItems)
    ToolService.Refresh(player)
    Notify:FireClient(player, string.format("Recycled %s — 50%% materials returned", def and def.name or "Room"))
end

function CraftService.RequestDiscardItem(player, cat, id, amount)
    local profile = DataService.Get(player); if not profile then return end
    local n = math.max(1, math.floor(tonumber(amount) or 1))
    if cat == "material" then
        local have = profile.Inventory[id] or 0
        if have <= 0 then return end
        profile.Inventory[id] = math.max(0, have - n)
        SyncInventory:FireClient(player, profile.Inventory)
        ToolService.Refresh(player)
        Notify:FireClient(player, "Discarded material")
    elseif cat == "room" then
        local itemKey = tostring(id)
        local have = profile.RoomItems[itemKey] or 0
        if have <= 0 then return end
        profile.RoomItems[itemKey] = math.max(0, have - n)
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
end

return CraftService
