-- สร้าง Tool ใน Backpack ให้ตรงกับไอเทมในโปรไฟล์ (วัตถุดิบ/ห้อง)
-- ใช้ hotbar เนทีฟของ Roblox: กดเลขถือ, ลากย้าย, Tool ห้องคลิก/แตะวางได้
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")

local MaterialDefs  = require(RS.Modules.MaterialDefs)
local RoomDefs       = require(RS.Modules.RoomDefs)
local RoomModelDefs  = require(RS.Modules.RoomModelDefs)
local DataService    = require(script.Parent.DataService)
local ShopDefs       = require(RS.Modules.ShopDefs)
local RateLimit      = require(RS.Modules.RateLimit)   -- 🛡️ กันยิง remote รัว (ตัวกลางตัวเดียวทั้งเกม)
local ItemTags       = require(RS.Modules.ItemTags)
local EquipLooks     = require(script.Parent.EquipLooks)   -- TAG-5: left-hand look sized like the back look
local HotbarService  = require(script.Parent.HotbarService)   -- SM-2b: single owner of Hotbar/Carried

local ToolService = {}
local HOTBAR_MAX = 5   -- TAG-5 (CEO items 27/46): 5 hotbar slots on keys 3-7, filled only by the player


-- 🏷️ Tool ห้องใช้ป้ายชื่อแบบเดียวกับ hotbar: "<displayName> (<เกรด>)" เช่น "Standard Room 1 (B)" — ไม่มีสคริปต์ไหนอ่านชื่อนี้ (ทุกตัวใช้ Attribute Cat/Id)
local function toolName(spec) return spec.toolLabel or string.format("%s (x%d)", spec.name, spec.count) end

local function desiredTools(profile)
    local list = {}
    for _, d in ipairs(MaterialDefs.List) do
        local c = (profile.Inventory or {})[d.id] or 0
        if c > 0 then list["material:"..d.id] = {cat="material", id=d.id, name=d.name, count=c, color=d.color, icon=d.icon} end
    end
    -- ห้อง: itemKey = "<grade>_<modelId>" อ่านจาก RoomItems ตรง ๆ (ไม่ loop จาก RoomDefs.Grades เพราะต้องรู้ modelId ด้วย)
    for itemKey, c in pairs(profile.RoomItems or {}) do
        if c and c > 0 then
            local gradeStr, modelId = itemKey:match("^(%d+)_(.+)$")
            local g = gradeStr and tonumber(gradeStr)
            local def = g and RoomDefs.Get(g)
            if def then
                local mdef = RoomModelDefs.Get(modelId)
                local nm = mdef and (def.name.." "..mdef.roomType) or def.name
                local label = mdef and string.format("%s (%s)", mdef.displayName or mdef.roomType, def.name) or nil
                list["room:"..itemKey] = {cat="room", id=itemKey, name=nm, count=c, color=def.color, room=true, modelId=modelId, toolLabel=label}
            end
        end
    end
    -- 🏪 ไอเทมจากร้าน (ShopDefs) — consumable กดใช้ได้ · equip ถือแล้วมีผล
    for itemId, c in pairs(profile.ShopItems or {}) do
        if c and c > 0 then
            local d = ShopDefs.Get(itemId)
            if d then list["shop:"..itemId] = {cat="shop", id=itemId, name=d.name, count=c, color=d.color, shop=true, kind=d.kind, readyTool=d.readyTool} end
        end
    end
    return list
end

-- โมเดลต้นฉบับสำหรับไอเทมนี้ (ห้อง = RoomModels · วัตถุดิบ = MaterialModels ที่ MaterialService สร้างตอน Init)
local function sourceModelFor(spec)
    if spec.room and spec.modelId then
        local f = RS:FindFirstChild("RoomModels")
        return f and f:FindFirstChild(spec.modelId)
    elseif spec.cat == "material" and spec.icon then
        local f = RS:FindFirstChild("MaterialModels")
        return f and f:FindFirstChild(spec.icon)
    elseif spec.cat == "shop" then
        local f = RS:FindFirstChild("ShopModels")
        return f and f:FindFirstChild(spec.id)
    end
    return nil
end

-- ย่อโมเดลจริง + weld ติดชิ้นหลัก → ผู้เล่นถือ "โมเดลไอเทมนั้นๆ" (ไม่ใช่ก้อนสี่เหลี่ยม)
--   container = ที่เก็บโมเดล (Tool หรือ Character) · anchor = ชิ้นที่ weld ติด (Handle หรือมือซ้าย)
local function attachVisual(container, spec, handle, targetMax, visName)
    local src = sourceModelFor(spec)
    if not src then return false end
    local vis = src:Clone()
    if vis:IsA("BasePart") then
        local m = Instance.new("Model"); vis.Parent = m; m.PrimaryPart = vis; vis = m
    end
    for _, p in ipairs(vis:GetDescendants()) do
        if p:IsA("BasePart") then
            p.Anchored = false; p.CanCollide = false; p.Massless = true; p.CanQuery = false
        elseif p:IsA("Script") or p:IsA("LocalScript") or p:IsA("ProximityPrompt") or p:IsA("BillboardGui") then
            p:Destroy()
        end
    end
    local _, size = vis:GetBoundingBox()
    local maxDim = math.max(size.X, size.Y, size.Z)
    local scale = (maxDim > 0.01) and math.min(1, targetMax / maxDim) or 1
    -- ตัดชิ้นจิ๋วที่ย่อแล้วมองไม่เห็น (< 0.12 studs) — ห้องบางแบบมีดอกไม้/พุ่ม 200+ ชิ้น ลดภาระ replication
    local tiny = {}
    for _, p in ipairs(vis:GetDescendants()) do
        if p:IsA("BasePart") and math.max(p.Size.X, p.Size.Y, p.Size.Z) * scale < 0.12 then
            tiny[#tiny+1] = p
        end
    end
    for _, p in ipairs(tiny) do p:Destroy() end
    vis:ScaleTo(scale)
    -- จัดกึ่งกลางโมเดลให้อยู่เหนือมือเล็กน้อย
    local cf = vis:GetBoundingBox()
    local targetCenter = handle.Position + Vector3.new(0, targetMax * 0.15, 0)
    vis:PivotTo(vis:GetPivot() + (targetCenter - cf.Position))
    for _, p in ipairs(vis:GetDescendants()) do
        if p:IsA("BasePart") then
            local w = Instance.new("WeldConstraint")
            w.Part0 = handle; w.Part1 = p; w.Parent = handle
        end
    end
    vis.Name = visName or "Visual"; vis.Parent = container
    return true
end

-- ===== 🤚 off-hand (มือซ้าย) =====
-- ไอเทมในช่อง off-hand = **โมเดลจริง weld ติดมือซ้าย ไม่ใช่ Tool**
--   ⇒ effect แบบ "ถือไว้" (แสง/สตามินา/โบนัสเก็บของ) ยังทำงาน แต่ **กดใช้/กดตีไม่ได้** (ไม่มี Tool.Activated)
--   สถานะส่งถึงระบบอื่นผ่าน attribute `OffHandItem` บนตัว player (client effect + HarvestMultiplier อ่านค่านี้)
local OFFHAND_NAME = "OffHandVisual"

local function leftHandOf(char)
    return char and (char:FindFirstChild("LeftHand") or char:FindFirstChild("Left Arm"))
end

-- 🙌 ท่าถือมือซ้าย — ยกแขนขึ้นมาถือของแทนที่จะห้อยนิ่ง
--   🔑 ใช้ offset ที่ `Motor6D.C0` ไม่ใช่แอนิเมชัน: แอนิเมชันมาตรฐานของ Roblox เขียนลง `Transform`
--      ⇒ C0 ประกอบทับได้โดยไม่ถูกลบทิ้งทุกเฟรม และ **ไม่ต้องอัปโหลด Animation asset** (เลี่ยงปัญหาสิทธิ์แบบพรมบิน)
local OFFHAND_POSE = {
    { host = "LeftUpperArm", joint = "LeftShoulder",  cf = CFrame.Angles(math.rad(-42), 0, math.rad(9)) },   -- R15: ยกต้นแขนไปข้างหน้า
    { host = "LeftLowerArm", joint = "LeftElbow",     cf = CFrame.Angles(math.rad(-52), 0, 0) },             -- R15: งอศอก
    { host = "Torso",        joint = "Left Shoulder", cf = CFrame.Angles(math.rad(-50), 0, 0) },             -- R6: ข้อต่ออยู่ที่ Torso
}

-- รองรับ 2 ระบบข้อต่อ:
--   • `Motor6D` (R6 / R15 ดั้งเดิม) → ปรับ `C0`
--   • `AnimationConstraint` (**AvatarJointUpgrade** — อวตารสมัยใหม่ไม่มี Motor6D เลย) → ปรับ `Attachment0.CFrame` (เทียบเท่า C0)
local function setOffHandPose(char, on)
    if not char then return end
    for _, e in ipairs(OFFHAND_POSE) do
        local host = char:FindFirstChild(e.host)
        local j = host and host:FindFirstChild(e.joint)
        local target, prop
        if j and j:IsA("Motor6D") then
            target, prop = j, "C0"
        elseif j and j:IsA("AnimationConstraint") then
            target, prop = j.Attachment0, "CFrame"
        end
        if target then
            local base = target:GetAttribute("BaseOffHandCF")
            if on then
                if not base then base = target[prop] ; target:SetAttribute("BaseOffHandCF", base) end   -- จำท่าเดิมไว้ครั้งแรก
                target[prop] = base * e.cf
            elseif base then
                target[prop] = base
            end
        end
    end
end

function ToolService.ApplyOffHand(player)
    local char = player.Character
    local old = char and char:FindFirstChild(OFFHAND_NAME)
    if old then old:Destroy() end

    local profile = DataService.Get(player); if not profile then return end
    -- TAG-3b: the slot lives in profile.Equipment (EquipService). The item has left ShopItems, so no count check.
    local EquipService = require(script.Parent.EquipService)
    player:SetAttribute("OffHandItem", EquipService.EffectItemId(profile))   -- light/stamina/hold-anim, spare included (items 58/64)
    local id = EquipService.OffHandShopId(profile)
    local def = id and ShopDefs.Get(id)
    if not def or not EquipService.HandsShown(player) then   -- TAG-6-FIX5 E: stowed = no hand look at all (passive effect stays)
        setOffHandPose(char, false)              -- คืนท่าแขนเดิม
        return
    end

    local limb = leftHandOf(char); if not limb then return end
    setOffHandPose(char, true)                   -- 🙌 ยกแขนก่อนค่อย weld — ของจะอยู่ในมือที่ยกขึ้นแล้ว
    if not EquipLooks.MountOffHand(char, ItemTags.Get("shop:" .. id) or def, id, char, OFFHAND_NAME) then
        -- R6 rig (no LeftHand/LeftGripAttachment): old hand-centre placement, same body-scaled length
        attachVisual(char, { cat = "shop", id = id, name = def.name, color = def.color }, limb, 1.8 * EquipLooks.BodyScale(char), OFFHAND_NAME)
    end
    -- TAG-6-FIX6 T (CEO: hide the light when stowed): a light item (Torch) carries its PointLight inside the
    --   server-built OffHand look, so every player sees it, it goes out with the look on stow and comes back fresh on draw
    if def.effect == "light" then
        local vis = char:FindFirstChild(OFFHAND_NAME)
        local host = vis and (vis:IsA("BasePart") and vis or vis:FindFirstChildWhichIsA("BasePart", true))
        if host then
            local pl = Instance.new("PointLight")
            pl.Name = "TorchLight"; pl.Brightness = 2.5; pl.Range = def.value or 30
            pl.Color = Color3.fromRGB(255, 190, 120); pl.Shadows = true
            pl.Parent = host
        end
    end
end

-- itemId = nil คือเอาออกจากมือซ้าย
-- TAG-3b: old RequestOffHand path, routed into EquipService (OffHand slot) until TAG-6 / v8
function ToolService.SetOffHand(player, itemId)
    local EquipService = require(script.Parent.EquipService)
    EquipService.LegacyOffHand(player, itemId)
end

-- 🧪 เทส (Studio เท่านั้น): FlyingCarpet เป็นไอเทมเริ่มต้นให้อัตโนมัติ เหมือนการเติมห้อง SS (เกรด 8) ใน DataService
--    ต้นฉบับอยู่ที่ workspace.FlyingCarpet — ย้ายเก็บเป็น template ตอน Init (ไม่ให้เกะกะใน play world)
local carpetTemplate
local function loadCarpetTemplate()
    if carpetTemplate then return carpetTemplate end
    local SS = game:GetService("ServerStorage")
    -- ⚠️ ต้องกวาดออกจาก StarterPack ด้วย ไม่งั้น Roblox แจก Tool ให้เองตอนเกิด
    --    → ได้ Tool ที่ไม่มี attribute Cat ⇒ ไม่โผล่ในคลัง ไม่มีไอคอน และซ้ำกับตัวที่ระบบสร้าง
    local src = workspace:FindFirstChild("FlyingCarpet")
             or game:GetService("StarterPack"):FindFirstChild("FlyingCarpet")
             or SS:FindFirstChild("FlyingCarpet")
    if src and src:IsA("Tool") then
        carpetTemplate = src
        carpetTemplate.Parent = SS
    end
    return carpetTemplate
end

local function makeTool(spec)
    -- 🪄 Tool สำเร็จรูป (FlyingCarpet) — clone ทั้งตัวจาก ServerStorage
    --    ห้ามสร้าง Tool ใหม่แล้ว weld โมเดล ไม่งั้น Script/Animation/RemoteFunction ข้างในหาย
    if spec.readyTool then
        local tmpl = loadCarpetTemplate()
        if tmpl then
            local t = tmpl:Clone()
            t:SetAttribute("Cat", spec.cat)
            t:SetAttribute("Id", spec.id)
            t:SetAttribute("ShopItemId", spec.id)
            return t
        end
    end
    local tool = Instance.new("Tool")
    tool.Name = toolName(spec)
    tool.CanBeDropped = false
    tool.RequiresHandle = true
    tool:SetAttribute("Cat", spec.cat)
    tool:SetAttribute("Id", spec.id)
    if spec.cat == "shop" then tool:SetAttribute("ShopItemId", spec.id) end   -- โบนัสจอบ/ขวาน เช็คจาก attribute นี้ (ต้องถืออยู่ในมือจริง)
    if spec.room then tool.ToolTip = "Left-click / tap an empty slot to place the room" else tool.ToolTip = spec.name end
    -- 🖱️ ถือแล้วกดใช้ได้: Tool.Activated ยิงถึง server อยู่แล้ว (ไม่ต้องมี LocalScript)
    --    consumable (ยา) = กดแล้วใช้ · equip (คบเพลิง/เชือก/จอบ/ขวาน) = ถือเฉยๆ ก็มีผล จึงแค่บอกใน ToolTip
    if spec.cat == "shop" then
        local ShopDefsMod = ShopDefs.Get(spec.id)
        -- 🏷️ บอกใน ToolTip ว่าไอเทมทำงานแบบไหน (passive/active)
        local tagTxt = ""
        if ShopDefsMod then
            local tg = ShopDefs.TagsOf(ShopDefsMod)
            if #tg > 0 then tagTxt = " [" .. table.concat(tg, "+") .. "]" end
        end
        if ShopDefsMod and ShopDefsMod.kind == "consumable" then
            tool.ToolTip = spec.name .. tagTxt .. " — click to use"
            tool.Activated:Connect(function()
                local plr = Players:GetPlayerFromCharacter(tool.Parent)
                if not plr then return end
                local ShopService = require(script.Parent.ShopService)
                ShopService.UseItem(plr, spec.id)
            end)
        else
            tool.ToolTip = spec.name .. tagTxt .. " — " .. ((ShopDefsMod and ShopDefsMod.desc) or "hold for its effect")
        end
    end


    local handle = Instance.new("Part")
    handle.Name = "Handle"; handle.Size = Vector3.new(1, 1, 1)
    handle.CanCollide = false; handle.Massless = true
    handle.TopSurface = Enum.SurfaceType.Smooth; handle.BottomSurface = Enum.SurfaceType.Smooth
    handle.Parent = tool

    -- ติดโมเดล 3D จริงของไอเทม (fallback = ก้อนสีเดิม ถ้าหาโมเดลไม่เจอ)
    local targetMax = spec.room and 2.5 or 2.2
    if attachVisual(tool, spec, handle, targetMax) then
        handle.Transparency = 1   -- ซ่อน handle เหลือแต่โมเดล
    else
        handle.Size = Vector3.new(1.4, 1.4, 1.4)
        handle.Color = spec.color; handle.Material = Enum.Material.SmoothPlastic
    end

    if spec.room then
        local tmpl = game:GetService("ServerStorage"):FindFirstChild("RoomPlaceHandler")
        if tmpl then local ls = tmpl:Clone(); ls.Name = "PlaceHandler"; ls.Parent = tool end
    end
    return tool
end

-- SM-2b: the 5 slots as one string, to tell whether reconcileHotbar changed the bar
local function barText(profile)
    local t = {}
    for i, key in ipairs(HotbarService.Snapshot(profile)) do t[i] = tostring(key) end
    return table.concat(t, "|")
end

local function existingTools(player)
    local found = {}
    local conts = { player:FindFirstChild("Backpack"), player.Character }
    for _, cont in ipairs(conts) do
        if cont then
            for _, t in ipairs(cont:GetChildren()) do
                if t:IsA("Tool") and t:GetAttribute("Cat") then
                    found[t:GetAttribute("Cat")..":"..tostring(t:GetAttribute("Id"))] = t
                end
            end
        end
    end
    return found
end

-- 🎒 ชุดที่ "พกติดตัว" เก็บในโปรไฟล์ (`profile.Carried`) ⇒ อยู่ข้ามการเกิดใหม่/ออกเกม
--    `profile.SeenItems` = ชนิดที่เคยอยู่ในคลังแล้ว ใช้แยก "ของที่เพิ่งได้มาใหม่จริง ๆ"
-- 🔑 กติกา (ผู้ใช้กำหนด 2026-08-23): **ระบบเติมช่องว่างให้เฉพาะไอเทมที่เพิ่งได้มาใหม่เท่านั้น**
--    ของอื่นในคลังผู้เล่นลากใส่ช่องเอง (`RequestCarryItem`) — ห้ามดูดของขึ้น hotbar เองโดยไม่ได้สั่ง
--    Backpack ถูกล้างทุกครั้งที่ตัวละครเกิด ⇒ สร้าง Tool กลับจากชุดที่พกไว้
-- TAG-5 (CEO item 67): the fresh-item auto-fill described above is removed; only RequestCarryItem adds to Carried.
function ToolService.Refresh(player)
    local profile = DataService.Get(player); if not profile then return end
    local backpack = player:FindFirstChild("Backpack"); if not backpack then return end
    local desired = desiredTools(profile)
    local existing = existingTools(player)

    local seen    = profile.SeenItems or {} ; profile.SeenItems = seen
    for key in pairs(seen)    do if not desired[key] then seen[key]    = nil end end

    -- SM-2b (SAVE-MIG 2.6, CEO items 59/65/67): HotbarService owns Hotbar + Carried. A key no longer owned, or an
    -- equipment key, empties its slot (false + SyncHotbar; nothing slides in). reconcileHotbar then keeps the invariant
    -- (Carried = set(Hotbar), at most HOTBAR_MAX keys, no equipment); extra keys leave Carried, the units stay in the bag.
    local EquipService = require(script.Parent.EquipService)
    local gone = {}
    for _, key in ipairs(HotbarService.Snapshot(profile)) do
        if key and (not desired[key] or EquipService.IsEquipmentKey(key)) then gone[#gone + 1] = key end
    end
    for key in pairs(type(profile.Carried) == "table" and profile.Carried or {}) do
        if not desired[key] or EquipService.IsEquipmentKey(key) then gone[#gone + 1] = key end
    end
    for _, key in ipairs(gone) do HotbarService.RemoveKey(player, key) end
    local barBefore = barText(profile)
    HotbarService.Reconcile(profile)
    if barText(profile) ~= barBefore then HotbarService.Push(player) end
    local carried = profile.Carried
    for key in pairs(desired) do seen[key] = true end

    -- Tools match Carried (rebuilt after a respawn)
    for key, tool in pairs(existing) do
        local spec = carried[key] and desired[key]
        if not spec then
            tool:Destroy()
        else
            local nm = toolName(spec)
            if tool.Name ~= nm then tool.Name = nm end
        end
    end
    for key in pairs(carried) do
        if not existing[key] and desired[key] then
            makeTool(desired[key]).Parent = backpack
        end
    end
end

-- 🎒 ผู้เล่นลากไอเทมจากคลังใส่ช่อง / ลากออกจากช่อง → เปลี่ยนชุดที่พก
--    addKey = ไอเทมที่จะพก · removeKey = ไอเทมที่เลิกพก (คีย์รูปแบบ "<cat>:<id>" เดียวกับ desiredTools)
-- SM-2b (SAVE-MIG 2.4): the old RequestCarryItem path, kept as a shim for one version (removed at v9).
--    removeKey -> HotbarService.Clear on that key's slot; addKey -> HotbarService.Place into the freed slot, else the first empty one.
function ToolService.SetCarried(player, addKey, removeKey)
    local profile = DataService.Get(player); if not profile then return end
    local seen    = profile.SeenItems or {} ; profile.SeenItems = seen

    -- TAG-3b (CEO items 59/65): equipment keys never go on the hotbar; they live in Equipment slots
    if addKey and require(script.Parent.EquipService).IsEquipmentKey(addKey) then
        local Notify = RS.Remotes:FindFirstChild("Notify")
        if Notify then Notify:FireClient(player, "🤚 Equipment goes in an equipment slot, not the hotbar.") end
        ToolService.Refresh(player)
        return
    end
    local freed = nil
    if removeKey then   -- TAG-5: after the equipment refusal, so a refused swap changes nothing
        freed = table.find(HotbarService.Snapshot(profile), removeKey)
        if freed then HotbarService.Clear(player, freed) end
    end

    if addKey and not table.find(HotbarService.Snapshot(profile), addKey) then
        if not desiredTools(profile)[addKey] then return end   -- not owned
        local slot = freed or table.find(HotbarService.Snapshot(profile), false)
        if not slot then
            local Notify = RS.Remotes:FindFirstChild("Notify")
            if Notify then
                Notify:FireClient(player, string.format("🎒 Hotbar full (%d slots) — drag an item out of the hotbar first.", HOTBAR_MAX))
            end
            ToolService.Refresh(player)
            return
        end
        HotbarService.Place(player, addKey, slot)
        seen[addKey] = true
    end

    ToolService.Refresh(player)
end

local function giveTestCarpet(player)
    if not game:GetService("RunService"):IsStudio() then return end
    loadCarpetTemplate()   -- กวาดต้นฉบับออกจาก workspace/StarterPack ตั้งแต่ครั้งแรก
    -- เก็บเป็น "ไอเทมในคลัง" (profile.ShopItems) ⇒ โผล่ใน tab Items + มีไอคอนโมเดลจริง
    -- ToolService.Refresh จะสร้าง Tool ให้เองตามระบบ (readyTool = clone Tool ทั้งตัว)
    local profile = DataService.Get(player); if not profile then return end
    profile.ShopItems = profile.ShopItems or {}
    if (profile.ShopItems.FlyingCarpet or 0) < 1 then
        profile.ShopItems.FlyingCarpet = 1
    end
end

function ToolService.OnPlayerReady(player, profile)
    giveTestCarpet(player)     -- 🧪 ไอเทมเทส (Studio เท่านั้น)
    ToolService.Refresh(player)
    ToolService.ApplyOffHand(player)
    player.CharacterAdded:Connect(function()
        task.wait(0.5)
        giveTestCarpet(player)
        ToolService.Refresh(player)
        ToolService.ApplyOffHand(player)   -- โมเดลมือซ้ายหายไปกับตัวเก่า — ติดใหม่ทุกครั้งที่เกิด
    end)
end

function ToolService.Init()
    loadCarpetTemplate()   -- กวาด FlyingCarpet ออกจาก StarterPack/workspace ก่อนผู้เล่นเข้า

    -- remote: client ลากไอเทมเข้า/ออกช่อง hotbar
    local RequestCarryItem = RS.Remotes:FindFirstChild("RequestCarryItem")
    if not RequestCarryItem then
        RequestCarryItem = Instance.new("RemoteEvent")
        RequestCarryItem.Name = "RequestCarryItem"
        RequestCarryItem.Parent = RS.Remotes
    end
    RequestCarryItem.OnServerEvent:Connect(function(plr, addKey, removeKey)
        -- ⏱ 0.2 วิ: สั้นกว่า Action ปกติ เพราะนี่คือการลากของเข้า hotbar — คนสลับของสองชิ้นติดกันต้องไม่หลุด
        if not RateLimit.check(plr, "CarryItem", 0.2) then return end
        if addKey ~= nil and type(addKey) ~= "string" then return end
        if removeKey ~= nil and type(removeKey) ~= "string" then return end
        if addKey == nil and removeKey == nil then return end
        ToolService.SetCarried(plr, addKey, removeKey)
    end)

    -- 🤚 remote: ตั้ง/ล้างไอเทมมือซ้าย (itemId = nil คือเอาออก)
    local RequestOffHand = RS.Remotes:FindFirstChild("RequestOffHand")
    if not RequestOffHand then
        RequestOffHand = Instance.new("RemoteEvent")
        RequestOffHand.Name = "RequestOffHand"
        RequestOffHand.Parent = RS.Remotes
    end
    RequestOffHand.OnServerEvent:Connect(function(plr, itemId)
        if not RateLimit.check(plr, "OffHand", 0.2) then return end
        if itemId ~= nil and type(itemId) ~= "string" then return end
        ToolService.SetOffHand(plr, itemId)
    end)
    -- SM-2b: a hotbar change (Place / Clear / RemoveKey) rebuilds Tools once, deferred and coalesced per player
    local refreshPending = {}
    HotbarService.Changed:Connect(function(plr)
        if refreshPending[plr] then return end
        refreshPending[plr] = true
        task.defer(function()
            refreshPending[plr] = nil
            pcall(ToolService.Refresh, plr)
        end)
    end)
    -- event-driven: บริการที่เปลี่ยนคลัง (Craft/Material/Plot) เรียก ToolService.Refresh เองทันที
    -- ลูปนี้เหลือไว้เป็น "ตาข่ายนิรภัย" คาบช้า ๆ เผื่อมีจุดแก้คลังที่ตกหล่นไม่ได้เรียก Refresh
    task.spawn(function()
        while true do
            task.wait(5)
            for _, plr in ipairs(Players:GetPlayers()) do
                pcall(ToolService.Refresh, plr)
            end
        end
    end)
end

return ToolService
