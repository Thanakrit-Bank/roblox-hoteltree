-- จัดสรร plot + แท่นสุ่มเกรด (gacha) + วางลงช่อง + จัดการห้อง (อัปเกรด/ขาย ผ่านหน้าต่าง UI)
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local PPS = game:GetService("ProximityPromptService")
local TweenService = game:GetService("TweenService")

local Config       = require(RS.Modules.Config)
local RoomDefs     = require(RS.Modules.RoomDefs)
local Economy      = require(RS.Modules.Economy)
local NumberFormat = require(RS.Modules.NumberFormat)
local MaterialDefs    = require(RS.Modules.MaterialDefs)
local SlotUpgradeDefs = require(RS.Modules.SlotUpgradeDefs)
local RoomModelDefs   = require(RS.Modules.RoomModelDefs)
local Reputation      = require(RS.Modules.Reputation)  -- ใช้เช็คเกณฑ์ชื่อเสียงตอนอัปเกรดต้นไม้
local RateLimit       = require(RS.Modules.RateLimit)   -- 🛡️ คูลดาวน์กันยิง remote รัว — ตัวกลางตัวเดียวทั้งเกม

local DataService = require(script.Parent.DataService)
local GuestService = require(script.Parent.GuestService)  -- ใช้รีเซ็ตลูกค้า/NPC ตอนอัปเกรดต้นไม้ (GuestService require แค่ DataService — ไม่ circular)
local ToolService = require(script.Parent.ToolService)  -- อัปเดต hotbar เมื่อคลังเปลี่ยน (ToolService require แค่ DataService — ไม่ circular)
local EconomyService

local Remotes        = RS.Remotes
local Notify         = Remotes.Notify
-- 🗑️ ระบบสุ่มทีละใบ (RollUI) ถอดออก 2026-09-19 — วงจรปิดตาย: RollUI เปิดได้ด้วย RollResult เท่านั้น ซึ่งยิงจาก DoRoll ที่เรียกได้จากปุ่มใน RollUI เอง
--    instance ลบถาวรแล้ว 2026-09-21 (ServerStorage._Trash_RollUI_20260919 ไม่มีอยู่ในเพลสอีกแล้ว) — ย้อนกลับได้จากไฟล์ dump เท่านั้น: out/roblox_backup_20260921_ceo4/_Trash_RollUI_20260919/PlotService_before_20260919_before.lua และ RollUI.RollController_before.lua
-- local RequestRoll    = Remotes.RequestRoll      -- ถอดออก 2026-09-19 · ลบถาวร 2026-09-21
-- local RollResult     = Remotes.RollResult       -- ยังอยู่ใน Remotes แต่ไม่มีใครยิง/ฟังแล้ว
-- local RequestBuyRoll = Remotes.RequestBuyRoll   -- ถอดออก 2026-09-19 · ลบถาวร 2026-09-21
local RequestUpgrade = Remotes.RequestUpgrade
local RequestSell    = Remotes.RequestSell
local SyncRoomItems  = Remotes.SyncRoomItems
local RequestPlaceRoom = Remotes.RequestPlaceRoom
local RequestUnlockSlot = Remotes.RequestUnlockSlot
local ShowTreeUpgrade = Remotes.ShowTreeUpgrade        -- server→client: โชว์ popup ยืนยันอัปเกรดต้นไม้
local ConfirmTreeUpgrade = Remotes.ConfirmTreeUpgrade  -- client→server: กดยืนยัน
local ShowElevator = Remotes.ShowElevator            -- server→client: เปิดเมนูเลือกชั้น
local RequestElevatorGo = Remotes.RequestElevatorGo  -- client→server: เลือกชั้นแล้ว
local SyncInventory   = Remotes.SyncInventory
-- [M7] ทิ้งห้องที่วางบนแปลง (Cash +0) — create-if-missing แบบ RequestRoomSync
local RequestDiscardPlacedRoom = Remotes:FindFirstChild("RequestDiscardPlacedRoom")
if not RequestDiscardPlacedRoom then
    RequestDiscardPlacedRoom = Instance.new("RemoteEvent"); RequestDiscardPlacedRoom.Name = "RequestDiscardPlacedRoom"; RequestDiscardPlacedRoom.Parent = Remotes
end

local PlotService = {}
local plotsFolder
local ownerToPlot = {}
-- 🗑️ pendingRoll / pendingRollModel ถอดออกพร้อมระบบสุ่มทีละใบ 2026-09-19 (ใช้เฉพาะใน DoRoll/TryBuyRoll ที่ถอดออกแล้ว)
-- local pendingRoll = {}   -- [userId] = grade
-- local pendingRollModel = {}   -- [userId] = modelId (สุ่มพร้อมกับ grade)
-- ⏱ คูลดาวน์ต่อผู้เล่นของไฟล์นี้ย้ายไป Modules.RateLimit ทั้งหมด (2026-09-18)
local rollOfferByUser = {}   -- [userId] = { [1..4] = {grade, modelId} } — ห้องที่สุ่มได้บนแท่นแสดงห้อง 1-4
local rollAnimToken = {}      -- [userId] = number (กันอนิเมชันสล็อตซ้อนตอนกดสุ่มซ้ำ)
local rollBusy = {}           -- [userId] = true ระหว่างอนิเมชันสุ่มทำงาน (กันกดสุ่มซ้ำระหว่างสุ่ม)
local charAddedConn = {}      -- [userId] = RBXScriptConnection ของ CharacterAdded (ต้อง :Disconnect() ใน ReleasePlot — ไม่งั้น rejoin แล้ว handler ซ้อน)
-- ⏱ key ที่ไฟล์นี้ใช้: Roll4 (เดิม lastRoll · เปลี่ยนจาก "Roll" 2026-09-19 ตอนถอด DoRoll ออก) · RollerUpgrade 1 วิ (เดิม rollerCooldown) · TeleportToPlot 2 วิ (เดิม plotTpCooldown) · Elevator 3 วิ (เดิม elevatorCooldown)

-- ⏱ WaitForChild ทุกจุดมี timeout — โมดูลนี้เป็น ModuleScript จึง return กลางคันไม่ได้
local WAIT = 10
local function waitFor(parent, name)
    local inst = parent and parent:WaitForChild(name, WAIT)
    if not inst then
        warn(("[PlotService] ไม่พบ %s ใน %s ภายใน %d วิ"):format(name, parent and parent:GetFullName() or "nil", WAIT))
    end
    return inst
end

-- ---------- ภาพห้อง ----------
local RoomModelsFolder = waitFor(RS, "RoomModels")

-- หาโมเดลใน workspace: ลูกตรงก่อน แล้วค่อยค้นลึก
-- (ผู้ใช้จัดระเบียบย้ายแท่นเข้าโฟลเดอร์ เช่น "แท่นสำหรับใช้งานภายในโรงแรม" ได้โดยโค้ดไม่พัง)
local function findWs(name)
    return workspace:FindFirstChild(name) or workspace:FindFirstChild(name, true)
end  -- ย้ายมาที่ ReplicatedStorage แล้ว (client ต้องเข้าถึงได้เพื่อทำ ViewportFrame ไอคอน)
local modelInfoCache = {}  -- modelId -> { template=Model, footprint=number }

-- คำนวณมุมที่ "ประตู" (หรือ "ส้มหน้าประตู" เป็น fallback สำหรับโมเดลที่ geometry เอียงมากจนประตูหลักดูใกล้ศูนย์กลางเกินไป)
-- หันออกจากศูนย์กลางอาคาร เทียบกับแกน -Z ของ pivot ปัจจุบันของ template (ก่อน clone/scale/หมุนใดๆ)
-- คืน nil ถ้าไม่มีชื่อไหนเลยที่ใช้งานได้ (ไม่เจอ หรือเจอแต่ใกล้ศูนย์กลางเกินไปทั้งหมด)
local DOOR_CANDIDATE_NAMES = { "Door", "ประตู", "DoorsideOrange", "ส้มหน้าประตู" }  -- "Door"/"DoorsideOrange" = ชื่อใหม่ (CEO 1 ต.ค. 2026) · ชื่อไทยเก็บไว้เป็น fallback

local function computeDoorAngle(template)
    local pivot = template:GetPivot()
    local modelCf, modelSize = template:GetBoundingBox()
    local footprint = math.max(modelSize.X, modelSize.Z)
    local minReliableDist = math.max(3, footprint * 0.12)
    for _, doorName in ipairs(DOOR_CANDIDATE_NAMES) do
        local door
        for _, d in ipairs(template:GetDescendants()) do
            if d.Name == doorName then door = d; break end
        end
        if door then
            -- 🔑 ทิศ "ที่ชิ้นประตูหันอยู่จริง" (LookVector) — แม่นกว่าเวกเตอร์ center→ประตู
            --    เพราะโมเดลไม่สมมาตร (เช่น ห้องพักธรรมดา-6 มี 2 ปีก) จะทำให้ center เยื้อง → เวกเตอร์ชี้เฉียง (67°) → snap ผิดแกน
            local doorCf = (door:IsA("BasePart") and door.CFrame)
                or (door:IsA("Model") and door:GetPivot()) or nil
            if doorCf then
                local _, ry = pivot:ToObjectSpace(doorCf):ToEulerAnglesYXZ()
                local byFacing = math.floor((ry / (math.pi/2)) + 0.5) * (math.pi/2)
                -- ตรวจทาน: ถ้าประตูอยู่ห่างกลางพอ (เชื่อถือได้) ให้เช็คว่าฝั่งผนังตรงกับทิศที่หันไหม
                -- ไม่ตรง = ชิ้นประตูถูกวางหมุนกลับด้าน → เชื่อ "ฝั่งผนัง" แทน
                local dir = door:IsA("BasePart") and (door.Position - modelCf.Position)
                    or ((door:GetBoundingBox()).Position - modelCf.Position)
                dir = Vector3.new(dir.X, 0, dir.Z)
                if dir.Magnitude >= minReliableDist then
                    local dl = pivot:VectorToObjectSpace(dir.Unit)
                    local byPos = math.floor((math.atan2(dl.X, -dl.Z) / (math.pi/2)) + 0.5) * (math.pi/2)
                    local diff = math.abs((byFacing - byPos + math.pi) % (2*math.pi) - math.pi)
                    if diff > math.pi/2 - 0.01 then return byPos end   -- ขัดแย้งเกิน 90° → เชื่อฝั่งผนัง
                end
                return byFacing
            end
        end
    end
    return nil
end

local function getModelInfo(modelId)
    if modelId and modelInfoCache[modelId] then return modelInfoCache[modelId] end
    local template = modelId and RoomModelsFolder and RoomModelsFolder:FindFirstChild(modelId)
    if not template and RoomModelsFolder then template = RoomModelsFolder:GetChildren()[1] end  -- fallback กันโปรไฟล์เก่า/id หาย
    if not template then return nil end
    local _, size = template:GetBoundingBox()
    local info = { template = template, footprint = math.max(size.X, size.Z), nativeHeight = size.Y, doorAngle = computeDoorAngle(template) }
    if modelId then modelInfoCache[modelId] = info end
    return info
end

local function buildRoomVisual(pad, slot)
    local old = pad:FindFirstChild("Room")
    if old then old:Destroy() end

    local def = RoomDefs.Get(slot.grade)
    local tier = slot.tier or 1
    local refHeight = 7.5  -- ความสูงกล่องอ้างอิงตำแหน่ง (คงที่ ไม่ขึ้นกับ grade แล้ว เพราะขนาดจริงมาจากโมเดล)

    -- "Room" ยังเป็น Part โปร่งใส (จุดอ้างอิงตำแหน่ง/ป้าย) เหมือนเดิม เพื่อไม่กระทบโค้ดจุดอื่นที่ใช้ pad.Room.Position
    local room = Instance.new("Part")
    room.Name = "Room"; room.Anchored = true; room.CanCollide = false
    room.Size = Vector3.new(1,1,1)
    room.Transparency = 1
    room.CFrame = pad.CFrame * CFrame.new(0, pad.Size.Y/2 + refHeight/2, 0)
    room.Parent = pad

    -- clone โมเดลจริงตามธีม/แบบที่เลือก (slot.modelId) scale ตามเกรด+tier วางฐานบนหลังคา pad พอดี
    local modelId = slot.modelId or RoomModelDefs.List[1].id  -- fallback กันโปรไฟล์เก่าที่ยังไม่มี modelId
    local modelInfo = getModelInfo(modelId)
    local visual = modelInfo.template:Clone()
    visual.Name = "RoomVisual"
    -- กันโมเดลบางตัวที่ part ไม่ได้ Anchored ไว้ตั้งแต่ต้นฉบับ (ทำให้ physics ดึงร่วง/ลอยหลังวางจริง)
    for _, part in ipairs(visual:GetDescendants()) do
        if part:IsA("BasePart") then
            part.Anchored = true
            -- 🚪 ประตูเดินทะลุได้ (ผู้ใช้สั่ง 2026-08-18) — บังคับตอน clone ด้วย
            --    เผื่อโมเดลห้องใหม่ในอนาคตลืมตั้ง CanCollide=false ที่ต้นฉบับ
            if part.Name == "Door" or part:FindFirstAncestor("Door")
                or part.Name == "ประตู" or part:FindFirstAncestor("ประตู") then
                part.CanCollide = false
            end
        end
    end
    -- คงขนาดดั้งเดิมของโมเดล ย่อเฉพาะตัวที่ใหญ่เกินขีดจำกัดแท่น (เหลือขอบทางเดินรอบห้องให้ NPC)
    local MAX_FOOTPRINT = 32
    local baseScale = math.min(1, MAX_FOOTPRINT / modelInfo.footprint)
    local scaleFactor = baseScale * (1 + (tier - 1) * 0.008)
    visual:ScaleTo(scaleFactor)

    -- หมุนห้องให้ประตูหันเข้าหาลำต้น/แกนกิ่ง (ทิศที่ทางเดินบนกิ่งเชื่อมเข้ามาจริง) คำนวณ runtime จากตำแหน่งจริง ไม่อิง orientation ของ pad (pad คงเดิม ไม่เบี้ยว)
    -- ข้ามถ้าโมเดลนี้ไม่มี "ประตู" ที่หาเจอ/เชื่อถือได้ (doorAngle=nil)
    local pivotForBase = visual:GetPivot()
    if modelInfo.doorAngle then
        -- ทิศเป้าหมายจาก attribute FaceAngle (หันเข้าหากิ่งของตัวเอง snap แนวขอบแท่นแล้ว คำนวณตอนสร้างต้นไม้)
        local targetAngle = pad:GetAttribute("FaceAngle")
        if not targetAngle then
            -- fallback เก่า: ทิศลำต้น snap แนวแท่น (กรณี pad เก่าที่ไม่มี attribute)
            local plotModel = pad:FindFirstAncestorOfClass("Model")
            local treeModel = plotModel and plotModel:FindFirstChild("Tree")
            local trunk = treeModel and treeModel:FindFirstChild("ลำต้น")
            if trunk then
                local d = trunk.Position - pad.Position
                d = Vector3.new(d.X, 0, d.Z)
                if d.Magnitude > 1 then
                    local trunkAngle = math.atan2(d.X, -d.Z)
                    local plv = pad.CFrame.LookVector
                    local padAngle = math.atan2(plv.X, -plv.Z)
                    local k = math.floor(((trunkAngle - padAngle) / (math.pi/2)) + 0.5)
                    targetAngle = padAngle + k * (math.pi/2)
                end
            end
        end
        if not targetAngle then
            -- fallback: ใช้ทิศหน้า pad ตามเดิม (sign convention เดียวกับ computeDoorAngle เสมอ)
            local lv = pad.CFrame.LookVector
            targetAngle = math.atan2(lv.X, -lv.Z)
        end
        local rotationNeeded = modelInfo.doorAngle - targetAngle
        pivotForBase = pivotForBase * CFrame.Angles(0, rotationNeeded, 0)
        visual:PivotTo(pivotForBase)
    end

    -- จุดต่ำสุดจริงของโมเดล (เช็คมุมทั้ง 8 ของทุกชิ้นในพิกัดโลก)
    -- ห้ามใช้ GetBoundingBox เพราะโมเดลที่มีชิ้นส่วนหมุนเอียง (เช่น cottoncandy_vip/macaron_vip) ทำให้ bbox คลาด -> ห้องลอย/จม
    local lowestY = math.huge
    for _, prt in ipairs(visual:GetDescendants()) do
        if prt:IsA("BasePart") then
            local pcf, psz = prt.CFrame, prt.Size
            for xi = -1, 1, 2 do
                for yi = -1, 1, 2 do
                    for zi = -1, 1, 2 do
                        local cy = pcf:PointToWorldSpace(Vector3.new(psz.X/2*xi, psz.Y/2*yi, psz.Z/2*zi)).Y
                        if cy < lowestY then lowestY = cy end
                    end
                end
            end
        end
    end

    local pivot0 = visual:GetPivot()
    local bottomOffsetY = lowestY - pivot0.Position.Y
    local targetBottomY = pad.Position.Y + pad.Size.Y/2
    -- XZ = กึ่งกลาง bbox ของโมเดลตรงกลาง pad (ไม่ขึ้นกับว่า pivot อยู่ตรงไหน) · Y = ชิ้นต่ำสุดแตะผิว pad · คงการหมุน (CEO 1 ต.ค. 2026)
    local bbCenter = visual:GetBoundingBox().Position
    visual:PivotTo(CFrame.new(pad.Position.X + (pivot0.Position.X - bbCenter.X), targetBottomY - bottomOffsetY, pad.Position.Z + (pivot0.Position.Z - bbCenter.Z)) * pivot0.Rotation)
    visual.Parent = room

    local _, actualSize = visual:GetBoundingBox()
    local actualHeight = actualSize.Y
    room:SetAttribute("Height", actualHeight)   -- ให้ client (แถบสถานะห้อง) วางป้ายเหนือยอดห้องถูกความสูง

    -- m8 s6: AuraRing ย้ายไป client RoomGradeFxController

    -- (ป้ายห้อง "Info" เดิม (ดาว+เกรด+รายได้) ถูกลบแล้ว 2026-08-13 — ใช้แถบสถานะห้องใหม่ RoomStatusController แทน)
end

-- ---------- ปุ่ม "จัดการห้อง" + attribute สำหรับ UI ----------
local function refreshPrompt(pad, slot)
    local prompt = pad:FindFirstChild("ManagePrompt")
    if not slot then
        pad:SetAttribute("Grade", nil)
        pad:SetAttribute("Tier", nil)
        pad:SetAttribute("ModelId", nil)
        if prompt then
            prompt.Enabled = false
            prompt.ObjectText = ""   -- ล้างชื่อห้องเดิม ไม่ให้ค้างโชว์หลังขาย/รีเซ็ต
        end
        return
    end
    pad:SetAttribute("Grade", slot.grade)      -- client อ่านไปคำนวณ/แสดงผลในหน้าต่าง
    pad:SetAttribute("Tier", slot.tier or 1)
    pad:SetAttribute("ModelId", slot.modelId)  -- ธีม/แบบห้อง ให้ client แสดงผลได้
    if prompt then
        prompt.Enabled = true
        local def = RoomDefs.Get(slot.grade)
        prompt.ActionText = "Manage Room"
        prompt.ObjectText = string.format("%s Lv.%d", def and def.name or "?", slot.tier or 1)
    end
end

-- ---------- ล็อก/ปลดล็อกช่อง ----------
local function costText(def)
    local parts = { "$" .. tostring(def.cash) }
    for matId, amt in pairs(def.materials or {}) do
        local m = MaterialDefs.Get(matId)
        table.insert(parts, (m and m.name or matId) .. " " .. amt)
    end
    return table.concat(parts, " + ")
end

local function refreshLock(pad, slotIndex, unlockedCount)
    local locked = slotIndex > unlockedCount
    pad:SetAttribute("Locked", locked)
    local unlockPrompt = pad:FindFirstChild("UnlockPrompt")
    local lockBb = pad:FindFirstChild("LockBB")
    if locked then
        pad.Color = Color3.fromRGB(50, 52, 58)
        pad.Transparency = 0.55
        local def = SlotUpgradeDefs.Get(slotIndex)
        if unlockPrompt then
            unlockPrompt.Enabled = (slotIndex == unlockedCount + 1) and def ~= nil
            if def then unlockPrompt.ObjectText = costText(def) end
        end
        if lockBb then
            lockBb.Enabled = true
            local lbl = lockBb:FindFirstChildWhichIsA("TextLabel")
            if lbl then
                if slotIndex == unlockedCount + 1 and def then
                    lbl.Text = "🔒 Unlock Slot\n" .. costText(def)
                else
                    lbl.Text = "🔒 Unlock previous slots first"
                end
            end
        end
    else
        -- คืนสีธรรมชาติของใบไม้ (บันทึกไว้ตอน createPlot) แทนสีเทา UI เดิม
        local origColor = pad:GetAttribute("OrigColor")
        local origTransparency = pad:GetAttribute("OrigTransparency")
        local origMaterial = pad:GetAttribute("OrigMaterial")
        pad.Color = origColor or Color3.fromRGB(95,100,110)
        pad.Transparency = origTransparency or 0.3
        if origMaterial and Enum.Material[origMaterial] then pad.Material = Enum.Material[origMaterial] end
        if unlockPrompt then unlockPrompt.Enabled = false end
        if lockBb then lockBb.Enabled = false end
    end
end

-- ---------- helper ----------
local function getOwnedPlot(player) return ownerToPlot[player.UserId] end

local function nextEmptySlot(plot, profile)
    local maxSlot = profile.Plot.UnlockedSlots or Config.StartingSlots
    for i = 1, maxSlot do
        local slotId = "slot" .. i
        if not profile.Plot.Slots[slotId] then
            return slotId, plot.Slots:FindFirstChild("SlotPad" .. i)
        end
    end
end

local function findPad(plot, slotId)
    for _, pad in ipairs(plot.Slots:GetChildren()) do
        if pad:GetAttribute("SlotId") == slotId then return pad end
    end
end

local function pushRoomItems(player)
    local profile = DataService.Get(player); if not profile then return end
    SyncRoomItems:FireClient(player, profile.RoomItems)
end

-- ---------- สุ่มเกรด ----------
-- 🗑️ ถอดออก 2026-09-19 — ยิง RollResult ให้ RollUI ซึ่งถูกลบถาวรออกจากเพลสไปแล้ว 2026-09-21
--[==[
local function fireRollResult(player, grade, modelId)
    local def = RoomDefs.Get(grade)
    local mdef = RoomModelDefs.Get(modelId) or RoomModelDefs.List[1]
    RollResult:FireClient(player, {
        grade = grade, name = def.name,
        income = def.income, price = def.price,
        chance = Economy.Chance(def, RoomDefs), color = def.color,
        modelId = modelId, theme = mdef.theme, roomType = mdef.roomType, modelName = mdef.displayName,
    })
end
--]==]

-- ============ ระบบสุ่ม 4 ห้องบน "แท่นแสดงห้อง 1-4" (สล็อตแมชชีน) ============
local ROOM_DISPLAY_MAXFP = 11   -- footprint สูงสุดของห้องที่โชว์บนแท่น

local function getOfferPads(plot)
    local visM = plot:FindFirstChild("แท่นสุ่มห้อง")
    local pads = {}
    if visM then for i = 1, 4 do pads[i] = visM:FindFirstChild("แท่นแสดงห้อง "..i, true) end end
    return pads
end

local function clearPadDisplay(pad)
    if not pad then return end
    for _, nm in ipairs({"OfferRoom", "OfferInfo", "BuyRoomPrompt"}) do
        local x = pad:FindFirstChild(nm); if x then x:Destroy() end
    end
end

-- โชว์โมเดลห้อง 3D ลอยเหนือแท่น · withBuy=true ตอน settle (ใส่ป้าย+prompt ซื้อ)
local function showRoomOnPad(pad, grade, modelId, withBuy)
    if not pad then return end
    local oldr = pad:FindFirstChild("OfferRoom"); if oldr then oldr:Destroy() end
    local info = getModelInfo(modelId); if not info then return end
    local visRoom = info.template:Clone()
    visRoom.Name = "OfferRoom"
    for _, p in ipairs(visRoom:GetDescendants()) do
        if p:IsA("BasePart") then p.Anchored = true; p.CanCollide = false; p.CanQuery = false; p.CastShadow = false end
    end
    visRoom:ScaleTo(math.min(1, ROOM_DISPLAY_MAXFP / info.footprint))
    -- หันประตูห้องเข้าหาปุ่มสุ่ม (กลางแท่น) — ผู้เล่นที่ปุ่มสุ่มเห็นหน้าห้อง
    local rotYaw = 0
    local standM = pad:FindFirstAncestor("แท่นสุ่มห้อง")
    local btn = standM and standM:FindFirstChild("ปุ่มสุ่ม", true)
    if info.doorAngle and btn then
        local d = btn.Position - pad.Position
        rotYaw = info.doorAngle - math.atan2(d.X, -d.Z)
    end
    local rotated = visRoom:GetPivot() * CFrame.Angles(0, rotYaw, 0)
    visRoom:PivotTo(rotated)
    local bbCenter = visRoom:GetBoundingBox().Position   -- XZ = กึ่งกลาง bbox เหนือกลาง pad (ไม่ขึ้นกับ pivot) · Y คงเดิม pivot = pad+8 (CEO 1 ต.ค. 2026)
    visRoom:PivotTo(CFrame.new(pad.Position + Vector3.new(rotated.Position.X - bbCenter.X, 8, rotated.Position.Z - bbCenter.Z)) * rotated.Rotation)
    visRoom.Parent = pad
    if withBuy then
        local def = RoomDefs.Get(grade)
        local bb = Instance.new("BillboardGui")
        bb.Name = "OfferInfo"; bb.Size = UDim2.fromScale(7, 2.6); bb.StudsOffset = Vector3.new(0, 14, 0)
        bb.AlwaysOnTop = true; bb.Parent = pad
        local lbl = Instance.new("TextLabel")
        lbl.Size = UDim2.fromScale(1,1); lbl.BackgroundTransparency = 1; lbl.TextScaled = true
        lbl.Font = Enum.Font.GothamBold; lbl.TextColor3 = def.color or Color3.new(1,1,1); lbl.TextStrokeTransparency = 0.3
        lbl.Text = string.format("%s\n$%s", def.name, NumberFormat.Abbreviate(def.price)); lbl.Parent = bb
        local pr = Instance.new("ProximityPrompt")
        pr.Name = "BuyRoomPrompt"; pr.ActionText = "Buy"; pr.ObjectText = "$"..NumberFormat.Abbreviate(def.price)
        pr.RequiresLineOfSight = false; pr.MaxActivationDistance = 10; pr.HoldDuration = 0.5   -- กดค้าง 0.5 วิ ซื้อ
        pr.KeyboardKeyCode = Enum.KeyCode.E; pr.Parent = pad
    end
end

-- 🎯 สุ่มเกรดห้อง 1 ครั้งพร้อมระบบ pity (Config.Pity) — จุดเดียวของเกมที่แตะตัวนับ profile.RollsSinceRare
--    ไม่ได้เกรดหายาก = +1 · ได้ = รีเซ็ต 0 · การปรับ weight/การันตีอยู่ใน Economy ทั้งหมด
--    ไม่มี profile (โหลดไม่ทัน) → ส่ง count = nil = สุ่มแบบเดิมเป๊ะ ไม่เสียหาย
local function rollGradeWithPity(profile, luck)
	local count = profile and (profile.RollsSinceRare or 0)
	local grade = Economy.Roll(RoomDefs, luck, count)
	if profile then
		profile.RollsSinceRare = Economy.IsRare(RoomDefs, grade) and 0 or ((profile.RollsSinceRare or 0) + 1)
	end
	return grade
end

-- กดปุ่มสุ่ม → สุ่ม 4 ห้อง โชว์สล็อตแมชชีนบนแท่นแสดงห้อง 1-4
function PlotService.DoRoll4(player)
    local plot = getOwnedPlot(player); if not plot then Notify:FireClient(player, "You don't have a plot") return end
    if rollBusy[player.UserId] then Notify:FireClient(player, "Still rolling…") return end   -- 🚫 อนิเมชันสุ่มยังทำงานอยู่ — ห้ามกดสุ่มซ้ำ
    -- ⏱ ด่านสำรองกันยิงรัว — ทิ้งเงียบตามสัญญา Modules/RateLimit:6 (check() → false = ไม่ error ไม่แจ้งผู้เล่น)
    --    key แยกเป็น "Roll4" แล้ว ไม่ปนกับ DoRoll เดิม (คูลดาวน์ 0.08) ที่ถอดออก 2026-09-19
    if not RateLimit.check(player, "Roll4", 0.5) then return end
    rollBusy[player.UserId] = true
    local pads = getOfferPads(plot)
    local offer = {}
    -- 🎲 โชคจากระดับแท่นสุ่ม (Config.RollerLevels) — ยิ่งอัปเกรดยิ่งได้เกรดสูงบ่อยขึ้น
    local rollProfile = DataService.Get(player)
    local rlv = math.clamp((rollProfile and rollProfile.RollerLevel) or 1, 1, #Config.RollerLevels)
    local luck = Config.RollerLevels[rlv].luck
    -- 🎯 pity นับทีละใบเรียงกันทั้ง 4 ใบ (กดสุ่ม 1 ครั้ง = 4 roll จริง)
    for i = 1, 4 do offer[i] = { grade = rollGradeWithPity(rollProfile, luck), modelId = RoomModelDefs.RandomId({ pool = "pull" }) } end   -- [CEO C3] แท่นสุ่ม = StandardRoom เท่านั้น
    rollOfferByUser[player.UserId] = offer
    local token = (rollAnimToken[player.UserId] or 0) + 1
    rollAnimToken[player.UserId] = token
    task.delay(3.7, function()
        if rollAnimToken[player.UserId] == token then
            Notify:FireClient(player, "🎲 4 rooms rolled — press E at a pad to buy")   -- ✅ บอกผู้เล่นว่าสุ่มครบแล้ว (ยิงครั้งเดียวหลัง 4 แท่น settle)
            rollBusy[player.UserId] = nil
        end
    end)   -- ปลดล็อกหลังอนิเมชันจบ (~3.45 วิ + margin)
    for i = 1, 4 do
        local pad = pads[i]
        if pad then
            clearPadDisplay(pad)
            pad:SetAttribute("OfferIndex", i)
            task.spawn(function()
                local delays = {0.05, 0.05, 0.05, 0.06, 0.06, 0.07, 0.08, 0.09, 0.1, 0.12, 0.14, 0.16, 0.19, 0.22, 0.26, 0.31, 0.37, 0.55 + i*0.13}   -- +~1.5 วิ (สปินนานขึ้น)
                for _, dl in ipairs(delays) do
                    if rollAnimToken[player.UserId] ~= token then return end
                    showRoomOnPad(pad, nil, RoomModelDefs.RandomId({ pool = "pull" }), false)
                    task.wait(dl)
                end
                if rollAnimToken[player.UserId] ~= token then return end
                showRoomOnPad(pad, offer[i].grade, offer[i].modelId, true)
            end)
        end
    end
end

-- เดินไปซื้อห้องที่แท่นแสดงห้อง → เข้าคลัง (RoomItems) เอาไปวางเองทีหลัง
function PlotService.BuyOfferAt(player, pad)
    if not getOwnedPlot(player) then return end
    local idx = pad and pad:GetAttribute("OfferIndex")
    local offer = rollOfferByUser[player.UserId]
    local entry = offer and idx and offer[idx]
    if not entry then Notify:FireClient(player, "This pad is empty — press Roll first"); return end
    local profile = DataService.Get(player); if not profile then return end
    local def = RoomDefs.Get(entry.grade)
    local itemKey = entry.grade.."_"..entry.modelId
    -- BAG-V3: rooms are uncapped (CEO Q8) but the 9,999 per-type cap holds — checked before the cash is taken
    local BagCategories = require(game:GetService("ReplicatedStorage").Modules.BagCategories)
    if BagCategories.Addable(profile, "room:" .. itemKey, 1) < 1 then
        Notify:FireClient(player, BagCategories.RefuseText(profile, "room:" .. itemKey, def.name)); return
    end
    if profile.Cash < def.price then Notify:FireClient(player, "Not enough money"); return end
    profile.Cash -= def.price
    profile.RoomItems[itemKey] = (profile.RoomItems[itemKey] or 0) + 1
    pushRoomItems(player); ToolService.Refresh(player); EconomyService.PushSync(player)
    Notify:FireClient(player, string.format("Received: %s — open Inventory to place it", def.name))
    offer[idx] = nil
    clearPadDisplay(pad)
end

-- 🗑️ ถอดออกทั้งบล็อก 2026-09-19 (DoRoll + TryBuyRoll) — เป็นระบบสุ่มทีละใบของ RollUI ซึ่งเข้าไม่ถึงจากในเกม
--    ระบบจริงที่ใช้อยู่คือ DoRoll4 (สุ่ม 4 ห้องบนแท่น) + BuyOfferAt ผ่าน BuyRoomPrompt — อย่าสับสนกับสองฟังก์ชันนี้
--[==[
-- กดแท่น = โชว์ผลล่าสุดที่ค้างอยู่ (ไม่สุ่มใหม่); forceNew = true เมื่อกด "สุ่มใหม่"
function PlotService.DoRoll(player, forceNew)
    if not getOwnedPlot(player) then return end
    -- มีผลค้างอยู่ และไม่ได้บังคับสุ่มใหม่ -> โชว์ผลเดิม
    if not forceNew and pendingRoll[player.UserId] then
        fireRollResult(player, pendingRoll[player.UserId], pendingRollModel[player.UserId])
        return
    end
    if not RateLimit.check(player, "Roll", 0.08) then return end
    -- 🎲 โชคจากระดับแท่นสุ่ม (Config.RollerLevels) — ดึงแบบเดียวกับ DoRoll4 ทุกประการ
    local rollProfile = DataService.Get(player)
    local rlv = math.clamp((rollProfile and rollProfile.RollerLevel) or 1, 1, #Config.RollerLevels)
    local luck = Config.RollerLevels[rlv].luck
    local grade = rollGradeWithPity(rollProfile, luck)   -- 🎯 pity นับรวมกับ DoRoll4 (ตัวนับเดียว)
    local modelId = RoomModelDefs.RandomId({ pool = "pull" })   -- [CEO C3] ห้องโซนได้จากคราฟเท่านั้น
    pendingRoll[player.UserId] = grade
    pendingRollModel[player.UserId] = modelId
    fireRollResult(player, grade, modelId)
end

-- ---------- ซื้อผลสุ่ม -> ลงช่องว่าง ----------
function PlotService.TryBuyRoll(player)
    local plot = getOwnedPlot(player); if not plot then return end
    local profile = DataService.Get(player); if not profile then return end
    local grade = pendingRoll[player.UserId]
    local modelId = pendingRollModel[player.UserId]
    if not grade or not modelId then Notify:FireClient(player, "Press Roll first"); return end
    local def = RoomDefs.Get(grade)
    if profile.Cash < def.price then Notify:FireClient(player, "Not enough money"); return end

    -- ซื้อแล้วได้ "ไอเทมห้อง" เก็บไว้ (ยังไม่วาง) ผู้เล่นไปวางเองทีหลัง
    profile.Cash -= def.price
    local itemKey = grade.."_"..modelId
    profile.RoomItems[itemKey] = (profile.RoomItems[itemKey] or 0) + 1
    pushRoomItems(player)
    ToolService.Refresh(player)
    EconomyService.PushSync(player)
    Notify:FireClient(player, string.format("Received: %s — open Inventory to place it", def.name))
    pendingRoll[player.UserId] = nil
    PlotService.DoRoll(player, true)
end
--]==]

-- วางไอเทมห้องลงช่องที่เลือก
function PlotService.RequestPlaceRoom(player, slotId, itemKey)
    if typeof(slotId) ~= "string" or typeof(itemKey) ~= "string" then return end
    local plot = getOwnedPlot(player); if not plot then return end
    local profile = DataService.Get(player); if not profile then return end
    local gradeStr, modelId = itemKey:match("^(%d+)_(.+)$")
    local gnum = gradeStr and tonumber(gradeStr)
    local def = gnum and RoomDefs.Get(gnum)
    if not def or not modelId then return end
    if (profile.RoomItems[itemKey] or 0) <= 0 then Notify:FireClient(player, "You don't have this room item"); return end
    if profile.Plot.Slots[slotId] then Notify:FireClient(player, "This slot already has a room"); return end
    local slotNum = tonumber(slotId:match("%d+"))
    local unlockedCount = profile.Plot.UnlockedSlots or Config.StartingSlots
    if not slotNum or slotNum > unlockedCount then Notify:FireClient(player, "This slot isn't unlocked yet"); return end
    local pad = findPad(plot, slotId); if not pad then return end

    profile.RoomItems[itemKey] -= 1
    if profile.RoomItems[itemKey] <= 0 then profile.RoomItems[itemKey] = nil end
    profile.Plot.Slots[slotId] = { grade = gnum, tier = 1, modelId = modelId }
    profile.Stats.Built += 1
    buildRoomVisual(pad, profile.Plot.Slots[slotId])
    refreshPrompt(pad, profile.Plot.Slots[slotId])
    pushRoomItems(player)
    ToolService.Refresh(player)
    Reputation.Invalidate(plot)   -- ห้องใหม่ → ชื่อเสียงเปลี่ยน
    EconomyService.PushSync(player)
    Notify:FireClient(player, string.format("Placed %s in the slot!", def.name))
end

-- ---------- อัปเกรดห้อง ----------
local function tryUpgrade(player, pad, slot)
    local profile = DataService.Get(player); if not profile then return end
    local def = RoomDefs.Get(slot.grade)
    if not def then Notify:FireClient(player, "This room can't be upgraded"); return end   -- [PLOT-256] grade ไม่มีใน RoomDefs (เช่น 9 เก่า): ไม่อัปเกรด ไม่หักเงิน
    local tier = slot.tier or 1
    if tier >= RoomDefs.MaxTier then Notify:FireClient(player, "Already at max upgrade"); return end
    local cost = Economy.UpgradeCost(def, tier)
    if profile.Cash < cost then Notify:FireClient(player, "Not enough money"); return end
    profile.Cash -= cost
    slot.tier = tier + 1
    buildRoomVisual(pad, slot)
    refreshPrompt(pad, slot)
    EconomyService.PushSync(player)
end

-- ---------- ขายห้อง ----------
local function trySell(player, pad, slotId, slot)
    local profile = DataService.Get(player); if not profile then return end
    -- [M7 CEO W4] ห้อง pool=pull (StandardRoom) หรือ modelId ไม่รู้จัก = ขายไม่ได้ ทิ้งได้อย่างเดียว (fail-closed ก่อนแตะเงิน/Slots)
    local mdef = RoomModelDefs.Get(slot.modelId)
    local def = RoomDefs.Get(slot.grade)
    if not mdef or mdef.pool == "pull" or not def then
        Notify:FireClient(player, "This room can't be sold — discard only")
        print("[Sell]", player.UserId, slotId, slot.modelId, "NOT_SELLABLE")
        return "NOT_SELLABLE"
    end
    local value = Economy.SellValue(def, slot.tier or 1, Config.SellRefundRate)
    profile.Cash += value
    profile.Plot.Slots[slotId] = nil
    local room = pad:FindFirstChild("Room")
    if room then room:Destroy() end
    refreshPrompt(pad, nil)
    EconomyService.PushSync(player)
    Notify:FireClient(player, string.format("Sold %s +$%s", def.name, NumberFormat.Abbreviate(value)))
    return "OK"
end

-- ---------- คำขอจากหน้าต่าง UI (ตรวจสิทธิ์เจ้าของ) ----------
function PlotService.RequestUpgrade(player, slotId)
    if typeof(slotId) ~= "string" then return end
    local plot = getOwnedPlot(player); if not plot then return end
    local profile = DataService.Get(player); if not profile then return end
    local slot = profile.Plot.Slots[slotId]; if not slot then return end
    local pad = findPad(plot, slotId); if not pad then return end
    tryUpgrade(player, pad, slot)
    Reputation.Invalidate(plot)   -- อัปเกรด tier → ชื่อเสียงเปลี่ยน
end

function PlotService.RequestSell(player, slotId)
    if typeof(slotId) ~= "string" then return end
    local plot = getOwnedPlot(player); if not plot then return end
    local profile = DataService.Get(player); if not profile then return end
    local slot = profile.Plot.Slots[slotId]; if not slot then return end
    local pad = findPad(plot, slotId); if not pad then return end
    local code = trySell(player, pad, slotId, slot)
    if code == "OK" then Reputation.Invalidate(plot) end   -- ขายห้อง → ชื่อเสียงลด (NOT_SELLABLE = ไม่มีอะไรเปลี่ยน)
    return code
end

-- [M7] ทิ้งห้องบนแปลง: ตรวจชุดเดียวกับ RequestSell · ใช้ได้ทุกห้อง · Cash +0
function PlotService.RequestDiscardPlacedRoom(player, slotId)
    if typeof(slotId) ~= "string" then return end
    local plot = getOwnedPlot(player); if not plot then return end
    local profile = DataService.Get(player); if not profile then return end
    local slot = profile.Plot.Slots[slotId]; if not slot then return end
    local pad = findPad(plot, slotId); if not pad then return end
    profile.Plot.Slots[slotId] = nil
    local room = pad:FindFirstChild("Room")
    if room then room:Destroy() end
    refreshPrompt(pad, nil)
    EconomyService.PushSync(player)
    Reputation.Invalidate(plot)
    print("[Discard]", player.UserId, slotId, slot.modelId)
    Notify:FireClient(player, "Room discarded")
    return "OK"
end

-- ---------- ปลดล็อกช่อง ----------
-- เทมเพลตต้นไม้ตามระดับ (ประกาศไว้บนสุด เพราะถูกใช้ทั้ง RequestUnlockSlot/buildTreeAndPads/UpgradeTree)
local PlotModelsFolder = waitFor(game:GetService("ServerStorage"), "PlotModels")

-- โมเดล interactable (ผู้ใช้สร้างใน workspace) — โหลดเป็น template ตอน Init แล้ว clone ต่อ plot ใน createPlot
local pedestalTemplate, craftTemplate   -- แท่นสุ่มห้อง / โต้ะคราฟของ (เลิกใช้ craftTemplate — คราฟย้ายไปแท่นคราฟไอเทม)
local teleportTemplate, upgradeStandTemplate, craftItemTemplate   -- จากโฟลเดอร์ "ตำแหน่งวางโมเดลต่างๆ" (Teleport / เเท่นอัปเกรด 5 / แท่นคราฟไอเทม)
local shopTemplate                      -- ร้านค้า (Shop) — โมเดลจากโฟลเดอร์เดียวกัน วางทุก plot
local bagUpgradeTemplate                -- ที่อัปเกรดกระเป๋า — โมเดลจากโฟลเดอร์เดียวกัน วางทุก plot
local DROP_ZONE_NAME = "โซนทดสอบไอเทมดรอปทั้งหมด"   -- 🌾 ชื่อ Part "ลานดรอปกลาง" ในแมพ (ลูกตรงของ Workspace)
local sharedDropPad                     -- 🌾 ลานดรอปกลางโซนเดียวที่ Plot1-8 ใช้ร่วมกัน (แบบ ข · CEO 2026-09-18) — ไม่ clone ลานลงแต่ละแปลงแล้ว
local upgradeStandTemplates = {}   -- แท่นอัปเกรดต้นไม้แยกตามระดับ [1..5] = เเท่นอัปเกรดต้นไม้ N (คง orient เดิม)
local upgradeRefYaw = 0            -- yaw ของ reference (per-level หันหน้าตามนี้)

local function getTreeTemplate(level)
    local name = Config.TreeLevels and Config.TreeLevels[level]
    return name and PlotModelsFolder and PlotModelsFolder:FindFirstChild(name) or nil
end

-- จำนวนช่องห้องสูงสุดของต้นไม้แต่ละระดับ (Level 1=6, Level 2=15)
local function maxSlotsForLevel(level)
    return (Config.SlotsPerTreeLevel and Config.SlotsPerTreeLevel[level]) or Config.SlotsPerPlot
end

function PlotService.RequestUnlockSlot(player, slotId)
    local plot = getOwnedPlot(player); if not plot then return end
    local profile = DataService.Get(player); if not profile then return end
    local current = profile.Plot.UnlockedSlots or Config.StartingSlots
    -- ความจุตามระดับต้นไม้ปัจจุบัน (Level 1=6, Level 2=15)
    local treeLevel = profile.Plot.TreeLevel or 1
    local capacity = maxSlotsForLevel(treeLevel)
    if current >= capacity then
        if getTreeTemplate(treeLevel + 1) then
            Notify:FireClient(player, "All slots unlocked for this tree level — upgrade the tree for more!")
        else
            Notify:FireClient(player, "All slots unlocked")
        end
        return
    end
    local target = current + 1
    -- ถ้าระบุ slotId มา ต้องตรงกับช่องถัดไปเท่านั้น (กันลัดคิว)
    if slotId and tonumber(tostring(slotId):match("%d+")) ~= target then return end
    local def = SlotUpgradeDefs.Get(target)
    if not def then return end
    if profile.Cash < def.cash then Notify:FireClient(player, "Not enough money"); return end
    for matId, amt in pairs(def.materials or {}) do
        if (profile.Inventory[matId] or 0) < amt then
            Notify:FireClient(player, "Not enough materials to unlock"); return
        end
    end
    profile.Cash -= def.cash
    for matId, amt in pairs(def.materials or {}) do
        profile.Inventory[matId] -= amt
    end
    profile.Plot.UnlockedSlots = target

    local pad = findPad(plot, "slot"..target)
    if pad then refreshLock(pad, target, target) end
    -- รีเฟรชช่องถัดไปด้วย (เผื่อมันเป็นช่องล็อกถัดไปที่ต้องโชว์ prompt)
    local nextPad = findPad(plot, "slot"..(target+1))
    if nextPad then refreshLock(nextPad, target+1, target) end

    EconomyService.PushSync(player)
    SyncInventory:FireClient(player, profile.Inventory)
    ToolService.Refresh(player)   -- ใช้วัตถุดิบไปปลดล็อก → อัปเดต hotbar
    Notify:FireClient(player, string.format("Unlocked slot %d!", target))
end

-- ---------- prompt รวมในแปลง (UI ห้องเปิดฝั่ง client เอง) ----------
-- ℹ️ RollPrompt ไม่อยู่ที่นี่แล้ว — ผูกที่ closure ของแต่ละแปลงตอนสร้าง (แบบ BagPrompt) กันยิงซ้ำ
local function onTriggered(prompt, player)
    if player:GetAttribute("ModalOpen") then return end -- TAG-6-FIX7: no world action while a window is open
    local part = prompt.Parent
    if not part then return end
    if prompt.Name == "BuyRoomPrompt" then
        local node2 = part
        while node2 and node2.Parent ~= plotsFolder do node2 = node2.Parent end
        if not node2 or node2:GetAttribute("OwnerId") ~= player.UserId then
            Notify:FireClient(player, "This isn't your pad"); return
        end
        PlotService.BuyOfferAt(player, part)
    elseif prompt.Name == "TreeUpgradePrompt" then
        -- prompt เกาะ Attachment ในลำต้น: Attachment -> ลำต้น(Part) -> Tree(Model) -> Plot(Model)
        local trunkPart = prompt.Parent and prompt.Parent.Parent
        local treeModel = trunkPart and trunkPart:FindFirstAncestorOfClass("Model")
        local plot = treeModel and treeModel:FindFirstAncestorOfClass("Model")
        if not plot or plot:GetAttribute("OwnerId") ~= player.UserId then
            Notify:FireClient(player, "This isn't your tree"); return
        end
        PlotService.UpgradeTree(player)
    elseif prompt.Name == "UnlockPrompt" then
        local pad = part
        local plot = pad:FindFirstAncestorOfClass("Model")
        if not plot or plot:GetAttribute("OwnerId") ~= player.UserId then
            Notify:FireClient(player, "This isn't your plot"); return
        end
        PlotService.RequestUnlockSlot(player, pad:GetAttribute("SlotId"))
    end
end

-- ---------- สร้าง plot ----------

-- ===== จำแนกพื้นผิวเดินของลูกค้า (PathfindingModifier ตอน runtime — ครอบทุกระดับ รวม L1/L2 ที่ template เดิมไม่มี) =====
-- ✅ เดินได้เท่านั้น: บันได/บันใด/ทางเดิน/กิ่ง/สะพาน/แกน (+ GuestRamp/EdgeCost ข้ามไว้)
-- ⛔ หลีกเลี่ยงสุดๆ (Label=Railing, cost สูงใน walkTo): ชื่อขึ้นต้น ราว / รั้ว (ราวบันได/ราวกั้น/รั้วไม้)
-- 🚫 หลีกเลี่ยง (Label=OffPath): ลำต้น/ใบไม้/ชิ้นอื่นๆ — เดินได้เฉพาะที่ระบุเท่านั้น
-- ===== CollisionGroup: ลำต้น/ใบไม้ ไม่ชนกับลูกค้า (กันตัวจม/ติดลำต้นตอนเดินบันไดวนชิด — ผู้เล่นยังชนปกติ) =====
local PhysicsService = game:GetService("PhysicsService")
pcall(function() PhysicsService:RegisterCollisionGroup("Guests") end)      -- เผื่อโหลดก่อน GuestService
pcall(function() PhysicsService:RegisterCollisionGroup("TreeSolid") end)
pcall(function() PhysicsService:CollisionGroupSetCollidable("Guests", "TreeSolid", false) end)
pcall(function() PhysicsService:CollisionGroupSetCollidable("Guests", "Guests", false) end)  -- 🔧 ลูกค้าไม่ชนกันเอง (กันคับคั่ง/ติดตอนโหลดหนักบนบันไดแคบ) — ยังชนลำต้น/ผู้เล่นปกติ

-- ===== สร้าง EdgeCost strips กันตกขอบ รอบ SlotPad (4 ด้าน) — สำหรับระดับที่ template ยังไม่มี (L1/L2) =====
-- strip: CanCollide=false, CanQuery=true, Transparency=1, PathfindingModifier Label=NoDrop (cost 300 → navmesh เลี่ยงขอบแท่น ลูกค้าไม่ตัดมุมตก) — ตามแพตเทิร์น L4 (4 strip/pad)
local function makeEdgeStrips(pad, parent)
    local sx, sy, sz = pad.Size.X, pad.Size.Y, pad.Size.Z
    local yOff = sy/2 + 1        -- ยกสูงเหนือผิว pad เล็กน้อย ให้คร่อมระดับ navmesh
    local inset = 1
    -- หา "ด้านประตู" (ทิศ FaceAngle) ในพิกัด local ของ pad → เว้น strip ด้านนั้น (ให้ลูกค้าเดินเข้า/ออกลื่น ไม่ติด NoDrop ตรงประตู)
    local skipAxis, skipSign = nil, nil
    local fa = pad:GetAttribute("FaceAngle")
    if fa then
        local doorWorld = Vector3.new(math.sin(fa), 0, -math.cos(fa))
        local ld = pad.CFrame:VectorToObjectSpace(doorWorld)
        if math.abs(ld.X) >= math.abs(ld.Z) then skipAxis, skipSign = "X", (ld.X >= 0 and 1 or -1)
        else skipAxis, skipSign = "Z", (ld.Z >= 0 and 1 or -1) end
    end
    local defs = {
        { "X",  1, Vector3.new(4, 2, sz), Vector3.new( sx/2 - inset, yOff, 0) },
        { "X", -1, Vector3.new(4, 2, sz), Vector3.new(-(sx/2 - inset), yOff, 0) },
        { "Z",  1, Vector3.new(sx, 2, 4), Vector3.new(0, yOff,  sz/2 - inset) },
        { "Z", -1, Vector3.new(sx, 2, 4), Vector3.new(0, yOff, -(sz/2 - inset)) },
    }
    for _, d in ipairs(defs) do
        if not (d[1] == skipAxis and d[2] == skipSign) then
            local s = Instance.new("Part")
            s.Name = "EdgeCost"
            s.Size = d[3]
            s.CFrame = pad.CFrame * CFrame.new(d[4])
            s.Anchored = true
            s.CanCollide = false
            s.CanQuery = true
            s.Transparency = 1
            local mod = Instance.new("PathfindingModifier")
            mod.Label = "NoDrop"
            mod.Parent = s
            s.Parent = parent
        end
    end
end

local function classifyGuestPath(part)
    local n = part.Name
    if n:match("^room%d") or n:match("^SlotPad") or n == "EdgeCost" or n == "GuestRamp" or n == "Base" then return nil end
    -- ตัวเลือกกรณีจำเป็นเท่านั้น: ราวบันได/ราวกั้น/รั้ว → Railing (cost สูงสุด 800)
    if n:sub(1, #"ราว") == "ราว" or n:sub(1, #"รั้ว") == "รั้ว" then return "Railing" end
    -- ทางเลือกลำดับ 1 (preferred): บันได/ทางเดิน/สะพาน → cost ต่ำสุด (ไม่ใส่ modifier = cost 1)
    if n:find("บันได") or n:find("บันใด") or n:find("ทางเดิน") or n:find("สะพาน") then return "WALKABLE" end
    -- ทางเลือกลำดับ 2 (secondary): แกน/กิ่ง → เดินได้แต่ cost สูงกว่า (Branch=10) ใช้เมื่อไม่มีลำดับ 1
    if n:find("กิ่ง") or n:find("แกน") or n:find("เเกน") then return "Branch" end
    return "OffPath"  -- ลำต้น/ใบไม้/Part/ไม่รู้จัก = หลีกเลี่ยง
end


local function applyGuestPathModifiers(tree)
    for _, part in ipairs(tree:GetDescendants()) do
        if part:IsA("BasePart") then
            local cls = classifyGuestPath(part)
            if cls ~= nil then
                for _, ch in ipairs(part:GetChildren()) do
                    if ch:IsA("PathfindingModifier") then ch:Destroy() end
                end
                if cls == "Railing" or cls == "OffPath" or cls == "Branch" then
                    local mod = Instance.new("PathfindingModifier")
                    mod.Label = cls
                    mod.Parent = part
                end
                -- ลำต้น/ใบไม้/ชิ้นประดับ (OffPath) ไม่ชนกับลูกค้า → ลูกค้าไม่ติด/จมลำต้น (ผู้ใช้สั่ง 2026-08-19)
                -- ⚠️ บันได/กิ่ง/ทางเดิน (walkable/Branch) ต้องชนได้เสมอ — ลูกค้ายืน/เดินบนนั้น · ผู้เล่นยังชนลำต้นปกติ (คนละกลุ่ม)
                -- 🚶 ลูกค้าเดินทะลุได้เฉพาะ "ลำต้น/ใบไม้" — ระบุชื่อชัดเจน ไม่กวาดทั้งคลาส OffPath
                -- ⚠️ เดิมใช้ `cls == "OffPath"` ซึ่งครอบทุกชิ้นที่ไม่ใช่บันได/กิ่ง/ราว ⇒ กวาด
                --    "แท่นวาปชั้นN" (จุดจอดลิฟต์) · "ฐาน" · Part/Union เข้าไปด้วย
                --    → ลูกค้าวาร์ปขึ้นลิฟต์แล้วยืนไม่ได้ ตกทันที (พบจาก Full test 2026-08-20:
                --      จุดตก 17/31 ครั้งกระจุกที่ Y ของแท่นวาปชั้น 2/3/4 พอดี)
                local nm = part.Name
                if nm:find("ลำต้น") or nm:find("ใบไม้") then
                    part.CollisionGroup = "TreeSolid"
                else
                    part.CollisionGroup = "Default"   -- reset กันค่าค้างจาก template/รอบก่อน
                end
            end
        end
    end
end

-- override ทิศประตู (FaceAngle world radians) เฉพาะ pad ที่ auto-detect (ศูนย์กลางกิ่ง) หันผิด
-- ทิศ world (dir = sin a, 0, -cos a):  0 = -Z ,  math.pi/2 = +X ,  math.pi = +Z ,  -math.pi/2 = -X
-- แก้ง่าย: ถ้า pad ไหนยังหันผิด แค่เพิ่ม/แก้ค่าที่นี่ (ต่อ level+slot)
local FACE_OVERRIDE = {
    -- เติมทิศที่ถูกต่อ level+slot ที่นี่ (world radians): 0=-Z, pi/2=+X, pi=+Z, -pi/2=-X
    -- (ว่าง) auto คำนวณถูกทุก pad แล้ว — ยืนยัน 2026-08-18: L2 15/15, L3 33/33 ทิศตรงกิ่ง           -- L2 slot3: หันเข้ากิ่ง1 (-Z)
    -- ⚠️ ห้ามใส่มุมโลกตรงๆ ที่นี่อีก (ไม่หมุนตาม HotelFaceAngle) — ถ้าต้องแก้ทิศ ใช้ FACE_ROTATE (delta จาก auto) แทน     -- L3 slot6: หันเข้ากิ่ง2 (+Z)
}

-- หมุนทิศประตูจากค่า auto (radians ที่ต้องหมุนเพิ่ม) — plot-independent (หมุนตามต้นเสมอ ถูกทุก plot)
-- ค่า: math.pi/2=90° · math.pi=180° · -math.pi/2 หรือ 3*math.pi/2=270°
local FACE_ROTATE = {
    [3] = { [6] = -math.pi/2 },   -- L3 slot6: auto ให้ 0° แต่กิ่งจริงอยู่ -57° → หมุน -90° (ยืนยัน 2026-08-18)
    [4] = { [6]=-math.pi/2, [19]=-math.pi/2, [25]=-math.pi/2, [30]=-math.pi/2, [42]=-math.pi/2 },  -- -90°
    [5] = { [6]=-math.pi/2, [9]=-math.pi/2, [19]=-math.pi/2, [25]=-math.pi/2, [30]=-math.pi/2, [42]=-math.pi/2 },  -- -90° (เหมือน L4)
}

-- สร้างต้นไม้ระดับที่กำหนด + แปลง room1..N เป็น SlotPad ครบชุด (prompt/billboard)
-- ใช้ทั้งตอน createPlot และตอนอัปเกรดต้นไม้ (ลบ Tree/Slots เก่าก่อนเรียกซ้ำ)
local function buildTreeAndPads(plot, level, originX, originZ, baseY, faceAngle)
    local template = getTreeTemplate(level) or getTreeTemplate(1)
    if not template then return nil end

    local tree = template:Clone()
    tree.Name = "Tree"
    -- หมุน "หน้า" หันเข้าหากลางแมพ (identity + faceAngle เหมือน baseline เดิม) ก่อนคำนวณ FaceAngle ของ pad → pad ถูกอัตโนมัติ
    local p0 = tree:GetPivot()
    tree:PivotTo(CFrame.new(p0.Position) * CFrame.Angles(0, faceAngle or 0, 0))
    local treeCf, treeSize = tree:GetBoundingBox()
    -- Y: align "ก้นโครงสร้าง" (ไม่รวม TeleportPart* ที่ยื่นต่ำกว่าลำต้น) ให้แตะผิวแท่น — กันต้นลอย (TP จมใต้แท่นได้ ไม่มีผล)
    local structBottom = math.huge
    for _, d in ipairs(tree:GetDescendants()) do
        if d:IsA("BasePart") and not d.Name:find("TeleportPart") then
            local c = d.CFrame
            local hy = 0.5*(math.abs(c.RightVector.Y)*d.Size.X + math.abs(c.UpVector.Y)*d.Size.Y + math.abs(c.LookVector.Y)*d.Size.Z)
            structBottom = math.min(structBottom, d.Position.Y - hy)
        end
    end
    if structBottom == math.huge then structBottom = treeCf.Position.Y - treeSize.Y/2 end
    -- กึ่งกลาง XZ → origin (จาก bbox) · ก้นโครงสร้าง → baseY (translate ล้วน คงการหมุน)
    local delta = Vector3.new(originX - treeCf.Position.X, (baseY or 0) - structBottom, originZ - treeCf.Position.Z)
    tree:PivotTo(tree:GetPivot() + delta)
    tree.Parent = plot
    applyGuestPathModifiers(tree)   -- จำแนกพื้นผิวเดิน/ห้ามเดิน ให้ครบทุกระดับ (กันเดินบนราว/รั้ว)
    plot:SetAttribute("TreeLevel", level)

    -- prompt อัปเกรดต้นไม้ที่โคนลำต้น (ต้องเกาะ Attachment ใกล้พื้น เพราะศูนย์กลางลำต้นอยู่สูงเกินระยะ prompt)
    local trunk = tree:FindFirstChild("ลำต้น")
    if trunk then
        local att = Instance.new("Attachment")
        att.Name = "UpgradeAttachment"
        att.Parent = trunk  -- ต้อง parent ก่อน ค่อยตั้ง WorldPosition (ไม่งั้นค่าจะถูกตีความเป็น local แล้วเพี้ยน)
        -- วางนอกผิวลำต้นด้านหน้า (-Z) เสมอ คำนวณจากขนาดลำต้นจริง (แต่ละระดับลำต้นอ้วนไม่เท่ากัน)
        att.WorldPosition = Vector3.new(trunk.Position.X, 5, trunk.Position.Z - trunk.Size.Z/2 - 4)

        local nxt = level + 1
        local hasNext = getTreeTemplate(nxt) ~= nil
        local upPrompt = Instance.new("ProximityPrompt")
        upPrompt.Name = "TreeUpgradePrompt"
        upPrompt.RequiresLineOfSight = false
        upPrompt.MaxActivationDistance = 30  -- ระยะกดกว้างขึ้น กดได้สะดวกจากรอบโคนต้น
        upPrompt.HoldDuration = 0.5
        upPrompt.KeyboardKeyCode = Enum.KeyCode.F  -- ใช้ F กันชนกับปุ่ม E ของ prompt อื่น
        if hasNext then
            local cost = (Config.TreeUpgradeCosts and Config.TreeUpgradeCosts[nxt]) or 0
            local repReq = (Config.TreeUpgradeRepReq and Config.TreeUpgradeRepReq[nxt]) or 0
            upPrompt.ActionText = "Upgrade Tree → Level "..nxt
            local slotsHere = (Config.SlotsPerTreeLevel and Config.SlotsPerTreeLevel[level]) or 0
            upPrompt.ObjectText = "$"..NumberFormat.Abbreviate(cost)..(repReq > 0 and ("  ⭐"..NumberFormat.Abbreviate(repReq)) or "")..(slotsHere > 0 and ("  🔓"..slotsHere) or "")  -- 🔓 = ต้องปลดล็อกช่องครบก่อน
            upPrompt.Enabled = false   -- ปิด: ย้ายอัปเกรดไปแท่นเหยียบอัปเกรด (popup)
        else
            upPrompt.ActionText = "Tree at max level"
            upPrompt.Enabled = false
        end
        upPrompt.Parent = att
    end

    -- แปลง room1..roomN เป็น SlotPad (ล้างของเก่าใน Slots ก่อนเสมอ)
    local slots = plot:FindFirstChild("Slots")
    if not slots then
        slots = Instance.new("Folder"); slots.Name = "Slots"; slots.Parent = plot
    else
        for _, oldPad in ipairs(slots:GetChildren()) do oldPad:Destroy() end
    end
    for i = 1, maxSlotsForLevel(level) do
        local pad
        for _, d in ipairs(tree:GetDescendants()) do
            if d.Name == "room"..i and d:IsA("BasePart") then pad = d; break end
        end
        if pad then
            -- ทิศหน้าห้อง: หันเข้าหา "กิ่งของตัวเอง" (คำนวณก่อนย้ายออกจากโมเดลกิ่ง เพราะ parent จะหาย)
            -- snap เข้าแนวขอบแท่น (0/90/180/270°) เพื่อให้ห้องวางขนานแท่นเสมอ เก็บเป็น attribute FaceAngle
            local faceAngle
            local branchModel = pad.Parent
            if branchModel and branchModel ~= tree and branchModel:IsA("Model") then
                local bCf = branchModel:GetBoundingBox()
                local d = Vector3.new(bCf.Position.X - pad.Position.X, 0, bCf.Position.Z - pad.Position.Z)
                if d.Magnitude > 1 then faceAngle = math.atan2(d.X, -d.Z) end
            end
            if not faceAngle then
                -- fallback: ทิศลำต้น (กรณี pad ไม่ได้อยู่ในโมเดลกิ่ง)
                local trunkP = tree:FindFirstChild("ลำต้น")
                if trunkP then
                    local d = Vector3.new(trunkP.Position.X - pad.Position.X, 0, trunkP.Position.Z - pad.Position.Z)
                    if d.Magnitude > 1 then faceAngle = math.atan2(d.X, -d.Z) end
                end
            end
            if faceAngle then
                local plv = pad.CFrame.LookVector
                local padAngle = math.atan2(plv.X, -plv.Z)
                local k = math.floor(((faceAngle - padAngle) / (math.pi/2)) + 0.5)
                pad:SetAttribute("FaceAngle", padAngle + k * (math.pi/2))
            end
            -- override เฉพาะ pad ที่ auto-detect หันผิด (ตั้งทิศ world ตรงๆ ชนะค่าที่คำนวณ)
            if FACE_OVERRIDE[level] and FACE_OVERRIDE[level][i] then
                pad:SetAttribute("FaceAngle", FACE_OVERRIDE[level][i])   -- ตั้งทิศ world ตรงๆ (เดิม)
            elseif FACE_ROTATE[level] and FACE_ROTATE[level][i] then
                pad:SetAttribute("FaceAngle", (pad:GetAttribute("FaceAngle") or 0) + FACE_ROTATE[level][i])   -- หมุนจาก auto (plot-independent)
            end

            pad.Name = "SlotPad"..i
            pad.Anchored = true
            pad:SetAttribute("SlotId", "slot"..i)
            -- จำสีธรรมชาติของใบไม้ไว้ (refreshLock จะย้อมสีตอนล็อก และคืนสีเดิมนี้ตอนปลดล็อก)
            pad:SetAttribute("OrigColor", pad.Color)
            pad:SetAttribute("OrigTransparency", pad.Transparency)
            pad:SetAttribute("OrigMaterial", pad.Material.Name)

            local mp = Instance.new("ProximityPrompt")
            mp.Name = "ManagePrompt"
            mp.RequiresLineOfSight = false; mp.MaxActivationDistance = 12; mp.HoldDuration = 0
            mp.KeyboardKeyCode = Enum.KeyCode.E
            mp.ActionText = "Manage Room"
            mp.Enabled = false
            mp.Parent = pad
            local pp = Instance.new("ProximityPrompt")
            pp.Name = "PlacePrompt"
            pp.RequiresLineOfSight = false; pp.MaxActivationDistance = 12; pp.HoldDuration = 0
            pp.KeyboardKeyCode = Enum.KeyCode.E
            pp.ActionText = "Place room here"
            pp.Enabled = false
            pp.Parent = pad

            local up = Instance.new("ProximityPrompt")
            up.Name = "UnlockPrompt"
            up.RequiresLineOfSight = false; up.MaxActivationDistance = 12; up.HoldDuration = 0.3
            up.KeyboardKeyCode = Enum.KeyCode.E
            up.ActionText = "Unlock"
            up.ObjectText = ""
            up.Enabled = false
            up.Parent = pad

            local lockBb = Instance.new("BillboardGui")
            lockBb.Name = "LockBB"; lockBb.Size = UDim2.fromScale(7, 2.4)
            lockBb.StudsOffset = Vector3.new(0, 3, 0); lockBb.AlwaysOnTop = true; lockBb.Enabled = false
            lockBb.Parent = pad
            local lockLbl = Instance.new("TextLabel")
            lockLbl.Size = UDim2.fromScale(1,1); lockLbl.BackgroundTransparency = 1
            lockLbl.TextColor3 = Color3.fromRGB(255,210,210); lockLbl.TextStrokeTransparency = 0.2
            lockLbl.TextScaled = true; lockLbl.Font = Enum.Font.GothamBold
            lockLbl.Text = "🔒"; lockLbl.Parent = lockBb

            pad.Parent = slots  -- ย้ายเข้า Slots folder (ตำแหน่งโลกจริงไม่เปลี่ยน แค่ hierarchy)
        end
    end

    -- EdgeCost strips กันตกขอบ: ลบที่ bake มาใน template (ถ้ามี — L3/L4/L5 มี 4 ด้าน/pad) แล้ว gen ใหม่ 3 ด้าน/pad (เว้นด้านประตู) — ใช้เหมือนกันทุกระดับ L1-L5
    for _, d in ipairs(tree:GetDescendants()) do
        if d:IsA("BasePart") and d.Name == "EdgeCost" then d:Destroy() end   -- (ไม่แตะ GuestRamp — คนละชื่อ)
    end
    for _, pad in ipairs(slots:GetChildren()) do
        if pad:IsA("BasePart") then makeEdgeStrips(pad, slots) end
    end

    return tree, treeSize
end

-- วางโมเดล interactable (clone) บนพื้น + สร้าง anchor Part (ล่องหน) ที่ผิวหน้า (-Z) สำหรับถือ prompt/billboard
-- คืน anchor (caller ตั้งชื่อ + ใส่ prompt) — โมเดลเป็นภาพ (คงการหมุนเดิม), anchor เป็นตัวโต้ตอบ (คงพฤติกรรม handler เดิม)
-- วางโมเดล interactable หมุนตาม faceAngle · localX=เยื้องข้าง, backEdge=ระยะขอบหลังจาก origin (ทิศหน้า -Z, ค่าลบ=ฝั่งหน้า)
local function placeInteractable(template, plot, originX, originZ, localX, backEdge, baseY, faceAngle)
    faceAngle = faceAngle or 0
    local _, origSize = template:GetBoundingBox()
    local halfDepth = origSize.Z / 2                -- ความลึกหน้า-หลังของโมเดล (แกน Z ก่อนหมุน)
    local rot = CFrame.Angles(0, faceAngle, 0)
    local frontDir = rot.LookVector                 -- ทิศ "หน้า" (-Z หมุนแล้ว)
    -- กึ่งกลางโมเดลในโลก: เยื้องข้าง localX + หน้า (backEdge - halfDepth) แล้วหมุนตาม faceAngle
    local off = rot:VectorToWorldSpace(Vector3.new(localX, 0, backEdge - halfDepth))
    local centerX, centerZ = originX + off.X, originZ + off.Z

    local vis = template:Clone()
    local p0 = vis:GetPivot()
    vis:PivotTo(CFrame.new(p0.Position) * rot * p0.Rotation)   -- หมุนโมเดลรอบ Y
    -- ก้นฐาน (part กว้างสุด) → baseY · กึ่งกลาง XZ → (centerX, centerZ)
    local cf, size = vis:GetBoundingBox()
    local baseBottom, bestArea = cf.Position.Y - size.Y/2, -1
    for _, d in ipairs(vis:GetDescendants()) do
        if d:IsA("BasePart") then
            local c2, s2 = d.CFrame, d.Size
            local hy = 0.5*(math.abs(c2.RightVector.Y)*s2.X+math.abs(c2.UpVector.Y)*s2.Y+math.abs(c2.LookVector.Y)*s2.Z)
            local area = (2*0.5*(math.abs(c2.RightVector.X)*s2.X+math.abs(c2.UpVector.X)*s2.Y+math.abs(c2.LookVector.X)*s2.Z)) * (2*0.5*(math.abs(c2.RightVector.Z)*s2.X+math.abs(c2.UpVector.Z)*s2.Y+math.abs(c2.LookVector.Z)*s2.Z))
            if area > bestArea then bestArea = area; baseBottom = d.Position.Y - hy end
        end
    end
    local target = Vector3.new(centerX, (baseY or 0) + (cf.Position.Y - baseBottom), centerZ)
    vis:PivotTo(vis:GetPivot() + (target - cf.Position))
    vis.Parent = plot

    local anchor = Instance.new("Part")
    anchor.Anchored = true; anchor.CanCollide = false; anchor.Transparency = 1
    anchor.Size = Vector3.new(4, 6, 4)
    anchor.Position = Vector3.new(centerX, (baseY or 0) + 3, centerZ) + frontDir * (halfDepth + 2)   -- ฝั่งหน้า (หันออกหากลางแมพ)
    anchor.Parent = plot
    return anchor
end

-- วางโมเดลจากโฟลเดอร์ "ตำแหน่งวางโมเดลต่างๆ": offset (localX,localZ เทียบ Plot) + หมุน relRot — ทั้งคู่หมุนตาม faceAngle · ก้นโครงสร้างแตะผิวแท่น · offset คงที่ทุกระดับ
local function placeFolderModel(template, plot, originX, originZ, localX, localZ, relRot, baseY, faceAngle)
    if not template then return nil end
    faceAngle = faceAngle or 0
    local vis = template:Clone()
    local off = CFrame.Angles(0, faceAngle, 0):VectorToWorldSpace(Vector3.new(localX, 0, localZ))
    local wx, wz = originX + off.X, originZ + off.Z
    local p0 = vis:GetPivot()
    vis:PivotTo(CFrame.new(wx, 0, wz) * CFrame.Angles(0, faceAngle + relRot, 0) * p0.Rotation)   -- XZ + yaw (faceAngle+relRot) · คงการหมุนตั้งตรงเดิมของโมเดล (กันโมเดลล้ม)
    local sb = math.huge
    -- ⚠️ ต้องนับ "ตัว vis เอง" ด้วย — บางโมเดลในโฟลเดอร์เป็น BasePart/UnionOperation เดี่ยว ไม่ใช่ Model
    --    (ที่อัปเกรดกระเป๋า = UnionOperation) · ถ้าวนแต่ GetDescendants จะได้ว่าง → ไม่ align ความสูง = จม/ลอย
    local parts = {}
    if vis:IsA("BasePart") then parts[#parts+1] = vis end
    for _, d in ipairs(vis:GetDescendants()) do if d:IsA("BasePart") then parts[#parts+1] = d end end
    for _, d in ipairs(parts) do
        local c = d.CFrame
        local hy = 0.5*(math.abs(c.RightVector.Y)*d.Size.X + math.abs(c.UpVector.Y)*d.Size.Y + math.abs(c.LookVector.Y)*d.Size.Z)
        sb = math.min(sb, d.Position.Y - hy)
    end
    if sb < math.huge then vis:PivotTo(vis:GetPivot() + Vector3.new(0, (baseY or 0) - sb, 0)) end   -- ก้น → ผิวแท่น
    vis.Parent = plot
    return vis
end

-- วางแท่นอัปเกรดต้นไม้ตามระดับ (เเท่นอัปเกรดต้นไม้ N) · offset/ทิศเดียวกับ reference (89,-76, relRot=0) · ลบตัวเก่าก่อน
-- ข้อมูลอัปเกรดต้นไม้ (สำหรับ popup ยืนยัน) — อ่าน profile + plot สด
-- ป้ายชื่อ interaction ลอยเหนือโมเดล (บนสุด bbox) — ใช้ร่วมทั้ง 4 จุด
local function addInteractionLabel(model, text)
    if not model then return end
    local existing = model:FindFirstChild("NameLabel")
    if existing then existing:Destroy() end
    local cf, sz = model:GetBoundingBox()
    local anchor = Instance.new("Part")
    anchor.Name = "NameLabel"; anchor.Anchored = true; anchor.CanCollide = false; anchor.CanQuery = false
    anchor.Transparency = 1; anchor.Size = Vector3.new(1,1,1)
    anchor.Position = Vector3.new(cf.Position.X, 45, cf.Position.Z)   -- ป้ายที่ Y=45 คงที่
    anchor.Parent = model
    local bb = Instance.new("BillboardGui")
    bb.Name = "Label"; bb.Size = UDim2.fromScale(27, 6.6); bb.StudsOffset = Vector3.new(0, 0, 0)   -- ใหญ่ 3 เท่า · แสดงที่ Y=50 เป๊ะ
    bb.AlwaysOnTop = false; bb.MaxDistance = 250; bb.Parent = anchor
    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.fromScale(1,1); lbl.BackgroundTransparency = 1; lbl.TextScaled = true
    lbl.Font = Enum.Font.GothamBold; lbl.TextColor3 = Color3.fromRGB(255,235,150); lbl.TextStrokeTransparency = 0.25
    lbl.Text = text; lbl.Parent = bb
end

local function computeUpgradeInfo(player, plot)
    local profile = DataService.Get(player)
    if not profile then return nil end
    local cur = profile.Plot.TreeLevel or 1
    local nxt = cur + 1
    return {
        cur = cur, nxt = nxt,
        hasNext = getTreeTemplate(nxt) ~= nil,
        cost = (Config.TreeUpgradeCosts and Config.TreeUpgradeCosts[nxt]) or 0,
        cash = profile.Cash or 0,
        repReq = (Config.TreeUpgradeRepReq and Config.TreeUpgradeRepReq[nxt]) or 0,
        rep = Reputation.ComputeFromPlot(plot),
        slotsNeed = (Config.SlotsPerTreeLevel and Config.SlotsPerTreeLevel[cur]) or 0,
        slotsUnlocked = profile.Plot.UnlockedSlots or 0,
    }
end

local function placeUpgradeStand(plot, level, originX, originZ, baseY, faceAngle)
    local old = plot:FindFirstChild("UpgradeStand")
    if old then old:Destroy() end
    local tmpl = upgradeStandTemplates[level] or upgradeStandTemplates[5] or upgradeStandTemplate
    if not tmpl then return nil end
    local lv2 = tmpl:GetPivot().LookVector
    local relRot = upgradeRefYaw - math.atan2(lv2.X, -lv2.Z)   -- หันหน้าให้ตรง reference (แต่ละระดับ orient ต่างกัน)
    local vis = placeFolderModel(tmpl, plot, originX, originZ, 78, -78, relRot, baseY, faceAngle)   -- offset ตรงโฟลเดอร์ (สมมาตร)
    if vis then
        vis.Name = "UpgradeStand"
        addInteractionLabel(vis, "🌳 Upgrade Tree")
        -- แท่นเหยียบอัปเกรด: เจ้าของเหยียบ → เด้ง popup ยืนยัน (debounce 2 วิ/คน)
        local pad = vis:FindFirstChild("แท่นเหยียบอัปเกรด", true)
        if pad then
            pad.CanTouch = true
            local lastTouch = {}   -- [userId] = os.clock() — ใช้ UserId ไม่ใช่ Player object เป็น key ไม่งั้นถือ reference คนที่ออกไปแล้วตลอดอายุเซิร์ฟ
            pad.Touched:Connect(function(hit)
                local plr = Players:GetPlayerFromCharacter(hit and hit.Parent)
                if not plr or plot:GetAttribute("OwnerId") ~= plr.UserId then return end
                local t = os.clock()
                local uid = plr.UserId
                if lastTouch[uid] and t - lastTouch[uid] < 2 then return end
                lastTouch[uid] = t
                local info = computeUpgradeInfo(plr, plot)
                if info then ShowTreeUpgrade:FireClient(plr, info) end
            end)
        end
    end
    return vis
end

-- ===== ระบบลิฟต์ (teleport ขึ้นชั้น) =====
-- จุดจอดในต้น: { [floorNum] = part } จากชิ้น "แท่นวาปชั้นN"
local function getElevatorStops(plot)
    local tree = plot:FindFirstChild("Tree")
    local stops = {}
    if tree then
        for _, d in ipairs(tree:GetDescendants()) do
            if d:IsA("BasePart") then
                local f = d.Name:match("^แท่นวาปชั้น(%d+)$")
                if f then stops[tonumber(f)] = d end
            end
        end
    end
    return stops
end

-- ชั้นของตำแหน่ง Y (ต่ำกว่าจุดจอดชั้น 2 = ชั้น 1)
local function floorOfY(stops, y)
    local best = 1
    for f, part in pairs(stops) do
        if y >= part.Position.Y - 12 and f > best then best = f end
    end
    return best
end


local function showElevatorMenu(player, plot)
    local floors = {1}
    for f in pairs(getElevatorStops(plot)) do floors[#floors+1] = f end
    table.sort(floors)
    ShowElevator:FireClient(player, floors)
end

-- เหยียบแท่นวาป → เปิดเมนู (เจ้าของ + พ้นคูลดาวน์ 3 วิ)
local function connectElevatorTouch(part, plot)
    if part:GetAttribute("ElevatorSet") then return end
    part:SetAttribute("ElevatorSet", true)
    part.CanTouch = true
    part.Touched:Connect(function(hit)
        local plr = Players:GetPlayerFromCharacter(hit and hit.Parent)
        if not plr or plot:GetAttribute("OwnerId") ~= plr.UserId then return end
        if not RateLimit.check(plr, "Elevator", 3) then return end   -- กันเหยียบซ้ำ 3 วิ
        showElevatorMenu(plr, plot)
    end)
end

-- ต่อการเหยียบที่จุดจอดแต่ละชั้น (เรียกหลังสร้าง/rebuild ต้น)
local function addStopPrompts(plot)
    for _, part in pairs(getElevatorStops(plot)) do
        connectElevatorTouch(part, plot)
    end
end

-- teleport player: floor<=1 = ลงพื้นหน้าลิฟต์ · floor N = จุดจอดชั้น N
function PlotService.ElevatorGo(player, floor)
    floor = tonumber(floor); if not floor then return end
    local plot = getOwnedPlot(player); if not plot then return end
    local char = player.Character; local hrp = char and char:FindFirstChild("HumanoidRootPart")
    if not hrp then return end
    RateLimit.stamp(player, "Elevator")   -- กันเหยียบซ้ำหลังวาร์ป 3 วิ (นับคูลดาวน์ใหม่เฉย ๆ ไม่ต้องตรวจ)
    if floor <= 1 then
        local tp = plot:FindFirstChild("TeleportStand")
        local base = plot:FindFirstChild("Base")
        if tp then
            local cf = tp:GetBoundingBox()
            hrp.CFrame = CFrame.new(cf.Position.X, (base and base.Position.Y or cf.Position.Y) + 3, cf.Position.Z)
        end
        return
    end
    local stop = getElevatorStops(plot)[floor]
    if not stop then Notify:FireClient(player, "No elevator to this floor"); return end
    hrp.CFrame = CFrame.new(stop.Position + Vector3.new(0, 4, 0))
end

-- วาง/ลบ แท่นลิฟต์พื้น (TeleportStand) ตามระดับต้น — เฉพาะ level>=3 (L1-2 ไม่มีชั้นบน ไม่ต้องใช้ลิฟต์)
local function setupTeleportStand(plot, level, originX, originZ, baseY, faceAngle)
    local old = plot:FindFirstChild("TeleportStand")
    if old then old:Destroy() end
    if (level or 1) < 3 then return end
    local teleportVis = placeFolderModel(teleportTemplate, plot, originX, originZ, -78, -78, 0, baseY, faceAngle)
    if teleportVis then
        teleportVis.Name = "TeleportStand"
        addInteractionLabel(teleportVis, "🔼 Elevator")
        local big, bv = nil, -1
        for _, d in ipairs(teleportVis:GetDescendants()) do if d:IsA("BasePart") then local v=d.Size.X*d.Size.Y*d.Size.Z; if v>bv then bv=v; big=d end end end
        if big then connectElevatorTouch(big, plot) end
    end
end

local function createPlot(index, originX, originZ, baseY, mapCenterX, mapCenterZ)
    local plot = Instance.new("Model"); plot.Name = "Plot" .. index
    -- มุมหันของโรงแรม: "หน้า" (-Z) หันเข้าหากลางแมพ · เก็บ attr ให้ rebuild (อัปเกรด) ใช้ซ้ำ
    local faceAngle = math.atan2(originX - (mapCenterX or originX), originZ - (mapCenterZ or originZ))
    faceAngle = math.round(faceAngle / (math.pi/2)) * (math.pi/2)   -- snap 90° (หันแบบห้องพัก: 4 ทิศหลัก เลือกทิศใกล้กลางสุด)
    plot:SetAttribute("HotelFaceAngle", faceAngle)

    -- จุดยึด/ป้ายชื่อเจ้าของ (invisible part ไว้ที่โคนต้นไม้)
    local base = Instance.new("Part")
    base.Name = "Base"; base.Anchored = true; base.CanCollide = false; base.Transparency = 1
    base.Size = Vector3.new(1,1,1)
    base.Position = Vector3.new(originX, (baseY or 0) + 0.5, originZ)
    base.Parent = plot; plot.PrimaryPart = base

    local signBb = Instance.new("BillboardGui")
    signBb.Name = "OwnerSign"; signBb.Size = UDim2.fromScale(10, 2.5)
    signBb.StudsOffset = Vector3.new(0, 6, 0); signBb.AlwaysOnTop = true; signBb.Parent = base
    local signLabel = Instance.new("TextLabel")
    signLabel.Name = "Label"; signLabel.Size = UDim2.fromScale(1,1)
    signLabel.BackgroundTransparency = 1; signLabel.TextColor3 = Color3.fromRGB(255,235,150)
    signLabel.TextStrokeTransparency = 0.3; signLabel.TextScaled = true
    signLabel.Font = Enum.Font.GothamBold; signLabel.Text = "Vacant (awaiting owner)"; signLabel.Parent = signBb

    -- ต้นไม้เริ่มต้น Level 1 (ถ้าโปรไฟล์เคยอัปเกรดไว้ AssignPlot จะ rebuild เป็นระดับจริงตอนเข้า)
    local tree, treeSize = buildTreeAndPads(plot, 1, originX, originZ, baseY, faceAngle)

    -- แท่นสุ่ม/โต๊ะคราฟต์: วางด้านหน้าโคนต้นไม้ (คำนวณจาก footprint จริงของต้นไม้)
    local treeFootprint = math.max(treeSize.X, treeSize.Z)
    local backEdgeZ = originZ - treeFootprint/2 - 10   -- ขอบหลังโมเดล อยู่หน้าโคนต้น 10 studs
    -- แท่นสุ่ม: วางด้วย offset โฟลเดอร์ (-116,-166) เหมือน interactable อื่น (สมมาตร) + สร้าง anchor "Pedestal" แยก (ระบบสุ่ม/spawn ใช้)
    local pedestal
    local pedVis = pedestalTemplate and placeFolderModel(pedestalTemplate, plot, originX, originZ, -126, -166, 0, baseY, faceAngle)   -- offset ใหม่ตามโมเดล 'จุดสุ่มห้อง' (เดิม -116)
    if pedVis then
        pedVis.Name = "แท่นสุ่มห้อง"
        local pcf = pedVis:GetBoundingBox()
        pedestal = Instance.new("Part"); pedestal.Anchored = true; pedestal.CanCollide = false; pedestal.Transparency = 1; pedestal.Size = Vector3.new(4,6,4)
        pedestal.Position = Vector3.new(pcf.Position.X, (baseY or 0) + 3, pcf.Position.Z)
        pedestal.Parent = plot
    else
        pedestal = Instance.new("Part")   -- fallback ถ้าโมเดลหาย
        pedestal.Anchored = true; pedestal.Shape = Enum.PartType.Cylinder; pedestal.Size = Vector3.new(5,7,7)
        local pFall = CFrame.Angles(0, faceAngle or 0, 0):VectorToWorldSpace(Vector3.new(-126, 0, -166))
        pedestal.CFrame = CFrame.new(originX + pFall.X, (baseY or 0) + 3, originZ + pFall.Z) * CFrame.Angles(0, faceAngle or 0, 0) * CFrame.Angles(0,0,math.rad(90))
        pedestal.Color = Color3.fromRGB(255,190,70); pedestal.Material = Enum.Material.Neon
        pedestal.Parent = plot
    end
    pedestal.Name = "Pedestal"
    addInteractionLabel(pedVis, "🎲 Room Roll")   -- ป้ายเหนือแท่นสุ่ม
    -- roll prompt: เกาะปุ่มสุ่มในโมเดล (ถ้ามี) · fallback = anchor Pedestal
    local rollHost = pedestal
    local pvis = plot:FindFirstChild("แท่นสุ่มห้อง")
    if pvis then local btn = pvis:FindFirstChild("ปุ่มสุ่ม", true); if btn then rollHost = btn end end
    local prompt = Instance.new("ProximityPrompt")
    prompt.Name = "RollPrompt"
    prompt.RequiresLineOfSight = false; prompt.MaxActivationDistance = 14; prompt.HoldDuration = 0
    prompt.ActionText = "Roll Room"; prompt.ObjectText = "Free"; prompt.Parent = rollHost
    -- 🎲 ผูกที่ closure ของแปลงนี้โดยตรง (แบบเดียวกับ BagPrompt) — onTriggered จึงไม่มีสาขา RollPrompt อีก กันยิงซ้ำ
    prompt.Triggered:Connect(function(player)
        if player:GetAttribute("ModalOpen") then return end -- TAG-6-FIX7: no world action while a window is open
        if PlotService.GetPlot(player) ~= plot then
            Notify:FireClient(player, "This isn't your pad")
            return
        end
        PlotService.DoRoll4(player)
    end)
    -- 🎲 ปุ่มอัปเกรดแท่นสุ่ม (ชิ้น "ปุ่มอัปเกรด" ในโมเดลจุดสุ่มห้อง) → popup ยืนยัน
    if pvis then
        local upBtn = pvis:FindFirstChild("ปุ่มอัปเกรด", true)
        if upBtn then
            local rp = Instance.new("ProximityPrompt")
            rp.Name = "RollerUpgradePrompt"
            rp.ActionText = "Upgrade Roller"; rp.ObjectText = "🎲 Luck"
            rp.RequiresLineOfSight = false; rp.MaxActivationDistance = 12; rp.HoldDuration = 0
            rp.Parent = upBtn
            rp.Triggered:Connect(function(player)
                if player:GetAttribute("ModalOpen") then return end -- TAG-6-FIX7: no world action while a window is open
                if PlotService.GetPlot(player) ~= plot then
                    Notify:FireClient(player, "That's not your roller")
                    return
                end
                local info = PlotService.RollerInfo(player)
                if info then Remotes.ShowRollerUpgrade:FireClient(player, info) end
            end)
        end
    end

    -- ===== โมเดลจากโฟลเดอร์ "ตำแหน่งวางโมเดลต่างๆ" (offset คงที่เทียบ Plot · หมุนตาม faceAngle) =====
    -- Teleport (ลิฟต์) — วางเป็นภาพก่อน (ยังไม่ต่อระบบ)
    setupTeleportStand(plot, 1, originX, originZ, baseY, faceAngle)   -- ลิฟต์พื้น: วางเฉพาะ level>=3 (L1-2 ไม่มีลิฟต์)
    addStopPrompts(plot)   -- เหยียบจุดจอดชั้น → เมนู (ถ้ามี)
    -- แท่นอัปเกรดต้นไม้ — เลือกโมเดลตามระดับต้น (createPlot = L1 เริ่มต้น · rebuild สลับตามระดับจริง)
    placeUpgradeStand(plot, 1, originX, originZ, baseY, faceAngle)
    -- แท่นคราฟไอเทม — แทนโต๊ะคราฟเดิม + ย้าย CraftPrompt มาที่นี่
    local craftVis = placeFolderModel(craftItemTemplate, plot, originX, originZ, 116, -166, 0, baseY, faceAngle)   -- relRot=0 · offset ตรงโฟลเดอร์ (สมมาตร)
    -- ร้านค้า (Shop) — offset ตรงตามที่ผู้ใช้วางไว้ในโฟลเดอร์เทียบแท่น Plot
    local shopVis = placeFolderModel(shopTemplate, plot, originX, originZ, -150, -82, 0, baseY, faceAngle)   -- offset วัดใหม่หลังจัด pivot ให้อยู่กลางโมเดล (เดิม -145,-88 ตอน pivot เยื้อง)
    if shopVis then
        shopVis.Name = "Shop"
        addInteractionLabel(shopVis, "🏪 Shop")
        -- ⚠️ prompt ต้องเกาะ Attachment ที่เราวางเอง ไม่ใช่ชิ้นใดชิ้นหนึ่งของโมเดล:
        --    (1) FindFirstChildWhichIsA เจอ NameLabel (anchor ป้ายชื่อ ลอย Y=45) → ระยะวัดจากบนฟ้า
        --    (2) ชิ้นใหญ่สุดอยู่ลึกในตัวเกวียน → prompt ถูกบังจนมองไม่เห็น
        --    ⇒ ใช้ Attachment ที่ "กลางร้าน สูงจากพื้น 6" คุมตำแหน่งได้แน่นอน
        local anchorPart = shopVis.PrimaryPart
        if not anchorPart then
            local bv = -1
            for _, d in ipairs(shopVis:GetDescendants()) do
                if d:IsA("BasePart") and d.Name ~= "NameLabel" then
                    local v = d.Size.X * d.Size.Y * d.Size.Z
                    if v > bv then bv, anchorPart = v, d end
                end
            end
        end
        if anchorPart then
            local scf = shopVis:GetBoundingBox()
            local att = Instance.new("Attachment")
            att.Name = "ShopPromptAttach"
            att.Parent = anchorPart
            att.WorldPosition = Vector3.new(scf.Position.X, (baseY or 0) + 6, scf.Position.Z)
            local pr = Instance.new("ProximityPrompt")
            pr.Name = "ShopPrompt"
            pr.ActionText = "Open Shop"; pr.ObjectText = "🏪 Shop"
            pr.RequiresLineOfSight = false; pr.MaxActivationDistance = 24; pr.HoldDuration = 0
            pr.Parent = att
            pr.Triggered:Connect(function(player)
                if player:GetAttribute("ModalOpen") then return end -- TAG-6-FIX7: no world action while a window is open
                if PlotService.GetPlot(player) ~= plot then
                    Notify:FireClient(player, "That's not your hotel's shop")
                    return
                end
                Remotes.SyncShop:FireClient(player, { Open = true })
            end)
        end
    end
    -- ที่อัปเกรดกระเป๋า — offset ตรงตามที่ผู้ใช้วางไว้ในโฟลเดอร์เทียบแท่น Plot
    local bagVis = placeFolderModel(bagUpgradeTemplate, plot, originX, originZ, -139, -108, 0, baseY, faceAngle)
    if bagVis then
        bagVis.Name = "ที่อัปเกรดกระเป๋า"
        local att = Instance.new("Attachment")
        att.Name = "BagPromptAttach"
        att.Parent = bagVis   -- Union เดี่ยว = เกาะตัวมันเองได้เลย
        att.WorldPosition = bagVis.Position + Vector3.new(0, bagVis.Size.Y/2 + 3, 0)   -- ลอยเหนือกล่อง กันถูกบัง
        local pr = Instance.new("ProximityPrompt")
        pr.Name = "BagPrompt"
        pr.ActionText = "Upgrade Bag"; pr.ObjectText = "🎒 Bag"
        pr.RequiresLineOfSight = false; pr.MaxActivationDistance = 16; pr.HoldDuration = 0
        pr.Enabled = require(game:GetService("ReplicatedStorage").Modules.BagCategories).LevelsEnabled()   -- BAG-V3 (CEO Q4): bag levels off = no upgrade prompt
        pr.Parent = att
        pr.Triggered:Connect(function(player)
            if player:GetAttribute("ModalOpen") then return end -- TAG-6-FIX7: no world action while a window is open
            if PlotService.GetPlot(player) ~= plot then
                Notify:FireClient(player, "That's not your bag station")
                return
            end
            Remotes.ShowBagUpgrade:FireClient(player)
        end)
    end
    -- 🌾 ลานดรอปวัตถุดิบ (CEO 2026-09-26): ตัด "ลานปลูก/ลานดรอปต่อแปลง" ออกหมด — createPlot ไม่สร้างอะไรเกี่ยวกับลานดรอปในแปลงแล้ว
    --    เลิกผูก ObjectValue "DropPadRef" ต่อแปลง: MaterialService ชี้ตรงไป Workspace."โซนทดสอบไอเทมดรอปทั้งหมด" ลานเดียว ไม่มี fallback ต่อแปลง
    --    (หมุด Workspace.พื้นที่เล่น.Plot1-8 ยังอยู่ครบ — Init อ่านพิกัดแปลงจากมัน)

    local craft
    if craftVis then
        craftVis.Name = "CraftItemStand"
        local ccf = craftVis:GetBoundingBox()
        craft = Instance.new("Part"); craft.Anchored=true; craft.CanCollide=false; craft.Transparency=1; craft.Size=Vector3.new(4,6,4)
        craft.Position = Vector3.new(ccf.Position.X, (baseY or 0) + 3, ccf.Position.Z)
        craft.Parent = plot
    else
        craft = Instance.new("Part")   -- fallback
        craft.Anchored = true; craft.Size = Vector3.new(8,5,6)
        local cFall = CFrame.Angles(0, faceAngle or 0, 0):VectorToWorldSpace(Vector3.new(65, 0, -(treeFootprint/2 + 20)))
        craft.Position = Vector3.new(originX + cFall.X, (baseY or 0) + 2.5, originZ + cFall.Z)
        craft.Color = Color3.fromRGB(120,85,50); craft.Material = Enum.Material.WoodPlanks
        craft.Parent = plot
    end
    craft.Name = "CraftStation"
    addInteractionLabel(craftVis, "🔨 Craft Table")   -- ป้ายเหนือโต๊ะคราฟ
    -- craft prompt: เกาะโต้ะในโมเดล (ถ้ามี) · fallback = CraftStation anchor
    local craftHost = craft
    if craftVis then local tb = craftVis:FindFirstChild("โต้ะ", true); if tb then craftHost = tb end end
    local cPrompt = Instance.new("ProximityPrompt")
    cPrompt.Name = "CraftPrompt"
    cPrompt.RequiresLineOfSight = false; cPrompt.MaxActivationDistance = 12; cPrompt.HoldDuration = 0
    cPrompt.KeyboardKeyCode = Enum.KeyCode.E
    cPrompt.ActionText = "Open Craft Table"; cPrompt.ObjectText = "Craft Rooms"; cPrompt.Parent = craftHost

    plot:SetAttribute("OwnerId", 0); plot.Parent = plotsFolder
    return plot
end

-- ---------- อัปเกรดต้นไม้ ----------
-- เปลี่ยนโมเดลต้นไม้เป็นระดับใหม่ + คืนสภาพห้องที่เคยวางไว้ตาม slotpad เดิม (ข้อมูลจาก profile)
local function rebuildTreeForLevel(plot, profile, level)
    local basePart = plot:FindFirstChild("Base")
    if not basePart then return false end
    Reputation.Invalidate(plot)   -- สร้างต้น/ช่องใหม่ → ชื่อเสียงเปลี่ยน (ครอบอัปต้น/ออกแปลง/assign)
    local originX, originZ = basePart.Position.X, basePart.Position.Z
    local baseY = basePart.Position.Y - 0.5   -- ผิว plot (Base ตั้งไว้ +0.5)
    local faceAngle = plot:GetAttribute("HotelFaceAngle") or 0

    local oldTree = plot:FindFirstChild("Tree")
    if oldTree then oldTree:Destroy() end

    local tree = buildTreeAndPads(plot, level, originX, originZ, baseY, faceAngle)
    if not tree then return false end

    placeUpgradeStand(plot, level, originX, originZ, baseY, faceAngle)   -- สลับแท่นอัปเกรดให้ตรงระดับต้นใหม่
    setupTeleportStand(plot, level, originX, originZ, baseY, faceAngle)   -- ลิฟต์พื้น: วาง/ลบตามระดับ (เฉพาะ L3+)
    addStopPrompts(plot)   -- prompt เรียกลิฟต์ที่จุดจอดชั้น (ต้นใหม่)

    -- คืนสภาพห้อง + สถานะล็อก/prompt ตามโปรไฟล์ (แบบเดียวกับ AssignPlot)
    local unlockedCount = profile.Plot.UnlockedSlots or Config.StartingSlots
    for i = 1, maxSlotsForLevel(level) do
        local slotId = "slot"..i
        local slot = profile.Plot.Slots[slotId]
        local pad = plot.Slots:FindFirstChild("SlotPad"..i)
        if slot and pad then buildRoomVisual(pad, slot) end
        if pad then
            refreshPrompt(pad, slot)
            refreshLock(pad, i, unlockedCount)
        end
    end
    Reputation.Invalidate(plot)   -- 🔧 FIX: invalidate ท้ายสุด (หลัง restore Grade ครบ) — กัน rep cache ค้างค่าต่ำหลัง rebuild/upgrade → โรงแรมได้ลูกค้าครบ
    return true
end

function PlotService.UpgradeTree(player)
    local plot = ownerToPlot[player.UserId]
    if not plot then return end
    local profile = DataService.Get(player)
    if not profile then return end

    local cur = profile.Plot.TreeLevel or 1
    local nxt = cur + 1
    if not getTreeTemplate(nxt) then
        Notify:FireClient(player, "Tree at max level")
        return
    end

    -- ⭐ ต้องปลดล็อกช่องของระดับปัจจุบันครบทุกช่องก่อน จึงอัปเกรดต้นได้
    local maxSlotsCur = (Config.SlotsPerTreeLevel and Config.SlotsPerTreeLevel[cur]) or 0
    local unlocked = profile.Plot.UnlockedSlots or 0
    if unlocked < maxSlotsCur then
        Notify:FireClient(player, string.format("🔓 Unlock all slots first (%d/%d) to upgrade the tree", unlocked, maxSlotsCur))
        return
    end

    local cost = (Config.TreeUpgradeCosts and Config.TreeUpgradeCosts[nxt]) or 0
    if profile.Cash < cost then
        Notify:FireClient(player, "Not enough money (need $"..NumberFormat.Abbreviate(cost)..")")
        return
    end

    -- ต้องมีชื่อเสียงถึงเกณฑ์ด้วย: ชื่อเสียงได้จากการวางห้อง ⇒ บังคับให้สร้างโรงแรมก่อน ไม่ใช่รัชเงินอย่างเดียว
    local repReq = (Config.TreeUpgradeRepReq and Config.TreeUpgradeRepReq[nxt]) or 0
    local curRep = Reputation.ComputeFromPlot(plot)
    if curRep < repReq then
        Notify:FireClient(player, string.format("⭐ Not enough reputation (need %s, have %s) — build/upgrade more rooms", NumberFormat.Abbreviate(repReq), NumberFormat.Abbreviate(curRep)))
        return
    end

    profile.Cash -= cost
    profile.Plot.TreeLevel = nxt

    -- รีเซ็ตลูกค้า+พนักงานต้อนรับก่อน rebuild: ล้างลูกค้าที่อยู่บนต้นขณะที่ Tree/SlotPad เก่ากำลังจะถูกทำลาย (กันลูกค้าค้าง/บัค/ลอย) + จัดพนักงานต้อนรับให้อยู่ตำแหน่งถูกหลังต้นใหม่
    GuestService.ResetPlot(plot)

    local ok = rebuildTreeForLevel(plot, profile, nxt)
    if not ok then
        -- rollback กันเงินหายฟรีถ้าสร้างไม่สำเร็จ
        profile.Cash += cost
        profile.Plot.TreeLevel = cur
        Notify:FireClient(player, "Upgrade failed")
        return
    end

    GuestService.RepositionReceptionist(plot)   -- รีตำแหน่งพนักงานต้อนรับให้ตรงกับต้นไม้ระดับใหม่ (raycast หาพื้นโล่งตามต้นใหม่ — ต้องเรียกหลัง rebuild เสร็จ)

    EconomyService.PushSync(player)
    Notify:FireClient(player, "🌳 Tree upgraded to Level "..nxt.."!")
end

-- 🧭 วาร์ปตัวละครไปยืนหน้าโต๊ะคราฟ (ชิ้นที่ CraftPrompt เกาะ) ของแปลงที่ระบุ · คืน true ถ้าวาร์ปสำเร็จ
-- ใช้ร่วมกัน 2 ทาง: respawn (AssignPlot) และปุ่ม Teleport บน HUD (PlotService.TeleportToOwnPlot)
local function teleportCharToPlot(char, plot)
    local hrp = char:FindFirstChild("HumanoidRootPart") or char:WaitForChild("HumanoidRootPart", 5)
    local base = plot:FindFirstChild("Base")
    local ped = plot:FindFirstChild("แท่นสุ่มห้อง")
    local craft = plot:FindFirstChild("CraftItemStand")
    -- 🔨 ลงหน้าโต๊ะคราฟ: ใช้ชิ้นที่ CraftPrompt เกาะ (= ชิ้นเดียวกับที่ CraftService.nearOwnCraftTable วัดระยะ)
    --    เดิมลงกึ่งกลางแท่นสุ่มห้อง↔CraftItemStand ห่างโต้ะ ~89 studs (prompt 12 / server 12+8) → วาร์ปมาแล้วคราฟไม่ได้ (แก้ 2026-09-28)
    local craftPrompt = plot:FindFirstChild("CraftPrompt", true)
    local craftHost = craftPrompt and craftPrompt.Parent
    if hrp and base and craftHost and craftHost:IsA("BasePart") then
        -- ยืนฝั่งด้านสั้นของโต๊ะที่หันเข้า Base ห่างขอบโต๊ะ 3.5 (≈8.9 จากกลางโต๊ะ · ไม่มี prompt E อื่นในระยะ วัดจริงทั้ง 8 แปลง) · หันหน้าเข้าโต๊ะ
        local look = craftHost.CFrame.LookVector * Vector3.new(1, 0, 1)
        look = look.Magnitude > 1e-3 and look.Unit or Vector3.new(0, 0, -1)
        local front = (look:Dot(base.Position - craftHost.Position) >= 0) and look or -look
        local flat = craftHost.Position + front * (craftHost.Size.Z/2 + 3.5)
        local target = Vector3.new(flat.X, base.Position.Y + 3, flat.Z)
        hrp.CFrame = CFrame.lookAt(target, Vector3.new(craftHost.Position.X, target.Y, craftHost.Position.Z))
        return true
    elseif hrp and base and ped and craft then
        -- fallback เดิม (แปลงที่ไม่มี CraftPrompt): กึ่งกลางระหว่างแท่นสุ่มห้อง กับ โต๊ะคราฟไอเทม · หันหน้าเข้าต้นไม้
        local pm, cm = ped:GetPivot().Position, craft:GetPivot().Position
        local target = Vector3.new((pm.X + cm.X)/2, base.Position.Y + 3, (pm.Z + cm.Z)/2)
        hrp.CFrame = CFrame.lookAt(target, Vector3.new(base.Position.X, target.Y, base.Position.Z))
        return true
    elseif hrp then
        local pedestal = plot:FindFirstChild("Pedestal")   -- fallback
        if pedestal then hrp.CFrame = CFrame.new(pedestal.Position + Vector3.new(0, 3, -8)); return true end
    end
    return false
end

-- ---------- จัดสรร ----------
function PlotService.AssignPlot(player, profile)
    local chosen
    for _, plot in ipairs(plotsFolder:GetChildren()) do
        if plot:GetAttribute("OwnerId") == 0 then chosen = plot break end
    end
    if not chosen then Notify:FireClient(player, "Server full (no free plot)"); return end

    chosen:SetAttribute("OwnerId", player.UserId)
    ownerToPlot[player.UserId] = chosen
    chosen.Base.OwnerSign.Label.Text = player.DisplayName .. "'s Hotel"

    -- ถ้าโปรไฟล์เคยอัปเกรดต้นไม้ไว้ -> เปลี่ยนโมเดลเป็นระดับจริง (rebuild ห้องในตัวแล้ว ข้าม loop ข้างล่าง)
    local savedLevel = profile.Plot.TreeLevel or 1
    if savedLevel > 1 and getTreeTemplate(savedLevel) then
        rebuildTreeForLevel(chosen, profile, savedLevel)
    else
    local unlockedCount = profile.Plot.UnlockedSlots or Config.StartingSlots
    for i = 1, maxSlotsForLevel(savedLevel) do
        local slotId = "slot"..i
        local slot = profile.Plot.Slots[slotId]
        local pad = chosen.Slots:FindFirstChild("SlotPad"..i)
        if slot and pad then buildRoomVisual(pad, slot) end
        if pad then
            refreshPrompt(pad, slot)
            refreshLock(pad, i, unlockedCount)
        end
    end
    end

    pushRoomItems(player)

    -- วาร์ปไปหน้าแท่นสุ่มของแปลงตัวเอง (ทั้งครั้งแรกและทุกครั้งที่ respawn)
    local function teleportToPedestal(char)
        -- 🧪 Studio + ปิด flag = ไม่วาร์ป (spawn ที่ Test Here เพื่อเทสจุดอื่น) — เกมจริง (ไม่ใช่ Studio) วาร์ปเสมอ ไม่กระทบ
        if game:GetService("RunService"):IsStudio() and Config.TeleportToPlotOnSpawn == false then return end
        teleportCharToPlot(char, chosen)
    end
    task.defer(function()
        local char = player.Character or player.CharacterAdded:Wait()
        teleportToPedestal(char)
    end)
    -- เก็บ connection ไว้ และตัดตัวเก่าก่อนทุกครั้ง — ไม่งั้น AssignPlot รอบสอง (rejoin เซิร์ฟเดิม) จะผูก handler ซ้อนแล้ว teleport ซ้ำ
    local prevConn = charAddedConn[player.UserId]
    if prevConn then prevConn:Disconnect() end
    charAddedConn[player.UserId] = player.CharacterAdded:Connect(teleportToPedestal)
end

function PlotService.ReleasePlot(player)
    local plot = ownerToPlot[player.UserId]
    if plot then
        -- ล้างลูกค้า/NPC ของแปลงก่อน (คนเก่าออกแล้ว ไม่ควรเหลือลูกค้าค้างบนต้นที่กำลังจะถูกทำลาย)
        -- ResetPlot กวาดครบกว่า handler PlayerRemoving ใน GuestService (ล้าง receptionQueue/reservedByPlot และคนที่กำลังเดินด้วย)
        GuestService.ResetPlot(plot)
        for _, opad in ipairs(getOfferPads(plot)) do clearPadDisplay(opad) end   -- ล้างห้องที่โชว์บนแท่นแสดงห้อง
        -- คืนต้นไม้เป็น Level 1 + สร้าง SlotPad ชุดใหม่ทั้งหมด
        -- ถ้าไม่ทำ ผู้เล่นคนถัดไปที่ได้แปลงนี้จะได้ต้นไม้ระดับสูงของคนเก่าฟรี
        -- (AssignPlot จะ rebuild ก็ต่อเมื่อโปรไฟล์มี TreeLevel > 1 เท่านั้น — โปรไฟล์ใหม่เป็น 1 จึงไม่ rebuild)
        rebuildTreeForLevel(plot, { Plot = { Slots = {}, UnlockedSlots = Config.StartingSlots } }, 1)
        plot.Base.OwnerSign.Label.Text = "Vacant (awaiting owner)"
        plot:SetAttribute("OwnerId", 0)
    end
    ownerToPlot[player.UserId] = nil
    -- pendingRoll/pendingRollModel ถอดออกพร้อมระบบสุ่มทีละใบ 2026-09-19 — ไม่มีตารางให้ล้างแล้ว
    rollOfferByUser[player.UserId] = nil
    rollAnimToken[player.UserId] = nil
    rollBusy[player.UserId] = nil
    -- คูลดาวน์ 4 ตัวของไฟล์นี้อยู่ใน Modules.RateLimit แล้ว — ล้างทีละ key ไม่ใช่ล้างทั้งคน (จะไปโดนคูลดาวน์ของ service อื่น)
    for _, k in ipairs({ "Roll4", "Elevator", "RollerUpgrade", "TeleportToPlot", "TeleportToGather" }) do RateLimit.clear(player, k) end
    local conn = charAddedConn[player.UserId]   -- ตัด handler CharacterAdded ทิ้ง (ไม่งั้นค้างตลอดอายุเซิร์ฟ + ซ้อนตอน rejoin)
    if conn then conn:Disconnect() end
    charAddedConn[player.UserId] = nil
end

function PlotService.GetPlot(player) return ownerToPlot[player.UserId] end

-- ---------- 🧭 ปุ่ม "Teleport to my plot" บน HUD ----------
-- server เป็นคนตรวจเองว่าคนขอมีแปลงจริง — client ส่งมาแค่ "กดแล้ว" ไม่มีพารามิเตอร์ให้ปลอม
function PlotService.TeleportToOwnPlot(player)
    local plot = getOwnedPlot(player)
    if not plot then Notify:FireClient(player, "You don't have a plot yet"); return end
    local char = player.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    if not hrp then return end
    if not RateLimit.check(player, "TeleportToPlot", 2) then return end   -- debounce 2 วิ/คน
    if not teleportCharToPlot(char, plot) then
        Notify:FireClient(player, "Can't find the landing spot on your plot right now")
    end
end

-- ---------- 🌾 ปุ่ม "ไปลานเก็บวัตถุดิบ" บน HUD (dl-023 ทางเลือก A) ----------
-- ลานดรอปกลางอยู่ห่างจุดเกิด ~4,900 studs และ pathfinding ตันที่ z≈-3430 ⇒ ไม่มีทางเดินไปถึง
-- ทางกลับ = ปุ่ม "Teleport to my plot" ใบเดิม (ใช้ remote RequestTeleportToPlot) ไม่ต้องเพิ่มปุ่มที่ 3
local GATHER_STAND_H = 4   -- ยกจุดยืนเหนือผิวลาน กัน HRP จมแผ่น 200×200 ตอนวาร์ป
-- หาจุดยืน "โล่ง" บนลาน: วนเป็นวงรอบกลางลาน แล้วเลือกจุดแรกที่ไม่มีต้นวัตถุดิบในรัศมี 6 (กันวาร์ปไปติดในต้นไม้)
local function findGatherSpot()
    if not (sharedDropPad and sharedDropPad:IsA("BasePart")) then return nil end
    local c = sharedDropPad.Position
    local standY = c.Y + sharedDropPad.Size.Y / 2 + GATHER_STAND_H
    local nodes = workspace:FindFirstChild("ResourceNodes")
    local params = OverlapParams.new()
    params.FilterType = Enum.RaycastFilterType.Include
    params.FilterDescendantsInstances = nodes and { nodes } or {}
    params.MaxParts = 1
    local half = math.max(sharedDropPad.Size.X / 2 - 12, 0)
    for _, r in ipairs({ 0, 14, 26, 38, 50, 62, 74 }) do
        for a = 0, 359, 45 do
            local rad = math.rad(a)
            local p = Vector3.new(
                math.clamp(c.X + math.cos(rad) * r, c.X - half, c.X + half),
                standY,
                math.clamp(c.Z + math.sin(rad) * r, c.Z - half, c.Z + half)
            )
            if (not nodes) or #workspace:GetPartBoundsInRadius(p, 6, params) == 0 then return p end
            if r == 0 then break end   -- จุดกลางลานมีจุดเดียว ไม่ต้องวนมุม
        end
    end
    return Vector3.new(c.X, standY, c.Z)   -- fallback: กลางลาน (แน่นจนไม่มีที่โล่ง)
end

-- server ตรวจเองทั้งหมด: client ส่งมาแค่ "กดแล้ว" ไม่มีพารามิเตอร์ให้ปลอม
function PlotService.TeleportToGatherZone(player)
    if not (player and player:IsA("Player") and player.Parent == Players) then return end   -- กันคนที่ออกไปแล้ว/ของปลอม
    local char = player.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    if not hrp then return end
    local hum = char:FindFirstChildWhichIsA("Humanoid")
    if not hum or hum.Health <= 0 then return end   -- ตายอยู่: ปล่อยให้ respawn ก่อน
    if not RateLimit.check(player, "TeleportToGather", 2) then return end   -- debounce 2 วิ/คน (ตรงกับปุ่มวาร์ปแปลง)
    local spot = findGatherSpot()
    if not spot then
        Notify:FireClient(player, "Gathering yard is not available on this map")
        return
    end
    hrp.CFrame = CFrame.new(spot)
    Notify:FireClient(player, "🌾 Warped to the gathering yard — hold E on a tree to collect")
end

-- ---------- 🎲 อัปเกรดแท่นสุ่มห้อง ----------
function PlotService.RollerInfo(player)
    local profile = DataService.Get(player); if not profile then return nil end
    local lv = math.clamp(profile.RollerLevel or 1, 1, #Config.RollerLevels)
    local cur = Config.RollerLevels[lv]
    local nxt = Config.RollerLevels[lv + 1]
    local function chance(grade, luck)
        return Economy.Chance(RoomDefs.Get(grade), RoomDefs, luck)
    end
    return {
        level = lv, maxLevel = #Config.RollerLevels,
        luck = cur.luck, nextLuck = nxt and nxt.luck or nil, cost = nxt and nxt.cost or nil,
        cash = profile.Cash or 0,
        ssNow  = chance(8, cur.luck), ssNext  = nxt and chance(8, nxt.luck) or nil,   -- เกรดสูงสุด SS (8) · ตัด SSS 1 ต.ค. 2026
        sNow   = chance(7, cur.luck), sNext   = nxt and chance(7, nxt.luck) or nil,
        fNow   = chance(1, cur.luck), fNext   = nxt and chance(1, nxt.luck) or nil,
    }
end

function PlotService.UpgradeRoller(player)
    local profile = DataService.Get(player); if not profile then return end
    local lv = math.clamp(profile.RollerLevel or 1, 1, #Config.RollerLevels)
    local nxt = Config.RollerLevels[lv + 1]
    if not nxt then
        Notify:FireClient(player, "🎲 Roller is already at max level")
        return
    end
    if (profile.Cash or 0) < nxt.cost then
        Notify:FireClient(player, "Not enough money (need $"..NumberFormat.Abbreviate(nxt.cost)..")")
        return
    end
    profile.Cash -= nxt.cost
    profile.RollerLevel = lv + 1
    EconomyService.PushSync(player)
    Notify:FireClient(player, string.format("🎲 Roller upgraded to Lv.%d — luck ×%.2f", lv + 1, nxt.luck))
end

-- ---------- RoomSync: อ่านห้องจาก Workspace."Hotel Room"."Standard Room" ทั้งโฟลเดอร์ (CEO 29 ก.ย.) ----------
-- CEO ใส่/แก้/เพิ่มโมเดลห้องในโฟลเดอร์นั้นแล้วเกมใช้ตามเอง: clone ทับ/เพิ่มเข้า RS.RoomModels ก่อนระบบไหนใช้ (เรียกบรรทัดแรกของ Init)
-- ต้นฉบับใน Workspace ไม่ย้าย/ไม่ซ่อน/ไม่ลบ · ห้องที่มีแค่ใน RS คงไว้เป็น fallback (ผู้เล่นที่เซฟ id นั้นไว้ไม่พัง)
-- ห้องใหม่ที่ RoomModelDefs ไม่มีแถว → RoomModelDefs.Register ให้ entry ค่าเริ่มต้น แล้วเข้า pool สุ่มเท่ากับห้องอื่น
-- 🏨 Blueprint Craft M1 (2026-10-02): เพลสเปลี่ยนชื่อ "Standard Room" → "Pull Room" · เพิ่มห้องโซน 90 ตัวจาก "Craft Room".<zone>.<Room|VIP Room>
--   ห้องโซน clone แล้วตั้งชื่อ = modelId ของ RoomModelDefs (อ่านตาม path ชื่อในแถว src ไม่พึ่งลำดับ GetChildren) · หาไม่เจอ = warn R4 (แบบนั้นไม่มีโมเดล)
local function syncCraftRooms(hr, seen)
    local cr = hr and hr:FindFirstChild("Craft Room")
    if not cr then warn("[RoomSync] ไม่พบ Workspace.\"Hotel Room\".\"Craft Room\" — ไม่มีห้องโซน") return 0 end
    local n, missing = 0, {}
    for _, d in ipairs(RoomModelDefs.List) do
        if d.pool == "craft" and d.src then
            local z = cr:FindFirstChild(d.zone)
            local f = z and z:FindFirstChild(d.srcFolder)
            local m = f and f:FindFirstChild(d.src)
            local copy = m and m:IsA("Model") and m:Clone()
            if copy then
                copy.Name = d.id
                local old = RoomModelsFolder:FindFirstChild(d.id)
                if old then old:Destroy() end
                copy.Parent = RoomModelsFolder
                seen[d.id] = true
                n += 1
            else
                table.insert(missing, d.id .. "=" .. tostring(d.src))
            end
        end
    end
    if #missing > 0 then warn("[RoomSync] R4 หาโมเดลห้องโซนไม่เจอ " .. #missing .. " ตัว: " .. table.concat(missing, ", ")) end
    return n
end

local function syncRoomModels()
    local hr = workspace:FindFirstChild("Hotel Room")
    local src = hr and (hr:FindFirstChild("Pull Room") or hr:FindFirstChild("Standard Room"))
    if not RoomModelsFolder then warn("[RoomSync] ไม่มี ReplicatedStorage.RoomModels — ข้าม sync") return end
    local n, replaced, added, seen, newDefs = 0, 0, 0, {}, {}
    if not src then warn("[RoomSync] ไม่พบ Workspace.\"Hotel Room\".\"Pull Room\" — ใช้ห้อง pull ใน RS.RoomModels เดิม") end
    for _, m in ipairs(src and src:GetChildren() or {}) do
        if m:IsA("Model") and not seen[m.Name] then
            local copy = m:Clone()
            if copy then
                seen[m.Name] = true
                local old = RoomModelsFolder:FindFirstChild(m.Name)
                if old then old:Destroy(); replaced += 1 else added += 1 end
                copy.Parent = RoomModelsFolder
                n += 1
                if RoomModelDefs.Register(m.Name) then table.insert(newDefs, m.Name) end
            else
                warn("[RoomSync] clone ไม่ได้ (Archivable=false?): " .. m.Name .. " — ใช้ตัวใน RS เดิม")
            end
        elseif m:IsA("Model") then
            warn("[RoomSync] ชื่อห้องซ้ำใน Pull Room ใช้ตัวแรกตัวเดียว: " .. m.Name)
        end
    end
    local craftN = syncCraftRooms(hr, seen)
    local fallback = {}
    for _, m in ipairs(RoomModelsFolder:GetChildren()) do
        if not seen[m.Name] then table.insert(fallback, m.Name) end
    end
    if #fallback > 0 then warn("[RoomSync] ห้องที่มีแค่ใน RS.RoomModels (คงไว้เป็น fallback): " .. table.concat(fallback, ", ")) end
    if #newDefs > 0 then warn("[RoomSync] ห้องใหม่ไม่มีแถวใน RoomModelDefs → ใช้ entry ค่าเริ่มต้น (สุ่มเท่ากัน): " .. table.concat(newDefs, ", ")) end
    print(("[RoomSync] from Workspace: %d pull rooms (replaced %d, added %d) + %d craft rooms, fallback %d"):format(n, replaced, added, craftN, #fallback))
end

function PlotService.Init()
    syncRoomModels()  -- 🏨 ต้องมาก่อนทุกอย่างที่ใช้ RoomModelsFolder / RoomModelDefs.RandomId
    Remotes.ConfirmRollerUpgrade.OnServerEvent:Connect(function(player)
        -- 🛡️ debounce 1 วิ/คน — ปุ่มฝั่ง client กดรัวได้ ไม่มีตัวนี้ handler ถูกยิงท่วม (แต่ละครั้ง serialize RollerInfo กลับ)
        if not RateLimit.check(player, "RollerUpgrade", 1) then return end
        PlotService.UpgradeRoller(player)
        local info = PlotService.RollerInfo(player)
        if info then Remotes.ShowRollerUpgrade:FireClient(player, info) end   -- รีเฟรช popup ให้เห็นระดับใหม่
    end)
    EconomyService = require(script.Parent.EconomyService)
    plotsFolder = workspace:FindFirstChild("Plots")
    if plotsFolder then plotsFolder:Destroy() end
    plotsFolder = Instance.new("Folder"); plotsFolder.Name = "Plots"; plotsFolder.Parent = workspace

    local spawn = workspace:FindFirstChildWhichIsA("SpawnLocation", true)
    local sx, sz = 0, 0
    if spawn then sx, sz = spawn.Position.X, spawn.Position.Z end
    -- ย้ายแท่นสุ่มตัว top-level (ถ้ามี) ออกจาก play world ให้ clean (template ใช้ clone จากโฟลเดอร์แทน)
    local wsPedestal = workspace:FindFirstChild("จุดสุ่มห้อง") or workspace:FindFirstChild("แท่นสุ่มห้อง")   -- ⚠️ ลูกตรงเท่านั้น (บรรทัดถัดไป "ย้าย" ออกจาก workspace — ห้ามค้นลึก ไม่งั้นจะไปย้ายตัวในโฟลเดอร์ที่ผู้ใช้จัดไว้)
    if wsPedestal then wsPedestal.Parent = game:GetService("ServerStorage") end
    -- โมเดล interactable จากโฟลเดอร์ "ตำแหน่งวางโมเดลต่างๆ" — CLONE เก็บเป็น template (เก็บโฟลเดอร์ไว้เป็น reference ไม่ย้าย)
    local refFolder = workspace:FindFirstChild("ตำแหน่งวางโมเดลต่างๆ")
    if refFolder then
        local SS = game:GetService("ServerStorage")
        local function cloneRef(nm) local m = refFolder:FindFirstChild(nm); if m then local c = m:Clone(); c.Parent = SS; return c end end
        teleportTemplate = cloneRef("Teleport")
        -- ชื่อจริงในโฟลเดอร์คือ "เเท่นอัปเกรดต้นไม้ 5" — ของเดิมเรียก "เเท่นอัปเกรด 5" ก่อน ซึ่งไม่มีจริง ⇒ คืน nil ทุกครั้งแล้วตกไป fallback (ตรวจโฟลเดอร์จริง 2026-09-18)
        upgradeStandTemplate = cloneRef("เเท่นอัปเกรดต้นไม้ 5")   -- reference (ทิศของแท่นอัปเกรด per-level)
        craftItemTemplate = cloneRef("แท่นคราฟไอเทม")
        -- ⚠️ ผู้ใช้เปลี่ยนชื่อโมเดลเป็น "จุดสุ่มห้อง" (2026-08-22) — ลองชื่อใหม่ก่อน แล้ว fallback ชื่อเดิม
        --    instance ที่วางลง plot ยังตั้งชื่อ "แท่นสุ่มห้อง" เหมือนเดิม จุดอื่นในโค้ดจึงไม่ต้องแก้
        pedestalTemplate = cloneRef("จุดสุ่มห้อง") or cloneRef("แท่นสุ่มห้อง")
        shopTemplate = cloneRef("Shop")   -- ร้านค้า: วางทุก plot ตาม offset ในโฟลเดอร์
        if shopTemplate then for _, d in ipairs(shopTemplate:GetDescendants()) do if d:IsA("BasePart") then d.Anchored = true end end end
        bagUpgradeTemplate = cloneRef("ที่อัปเกรดกระเป๋า")   -- ที่อัปเกรดกระเป๋า: วางทุก plot ตาม offset ในโฟลเดอร์
        -- 🌾 แบบ ข (CEO 2026-09-18): ลานดรอป = Part "โซนทดสอบไอเทมดรอปทั้งหมด" ใต้ Workspace โซนเดียว ใช้ร่วมทุกแปลง
        --    ⚠️ ห้ามใช้ cloneRef: มันค้นเฉพาะลูกของโฟลเดอร์ reference แต่โซนนี้เป็นลูกตรงของ Workspace → หาไม่เจอ (นี่คือบั๊ก "ลานดรอป 0 แปลง")
        --    หาในโฟลเดอร์ก่อน (เผื่อ CEO ลากเข้าไปทีหลัง) แล้วค่อย findWs ทั้ง workspace · ไม่ย้าย/ไม่ clone — ใช้ตัวจริงในแมพเลย
        sharedDropPad = refFolder:FindFirstChild(DROP_ZONE_NAME) or findWs(DROP_ZONE_NAME)
        if sharedDropPad and sharedDropPad:IsA("BasePart") then
            sharedDropPad.Anchored = true   -- ต้นฉบับในแมพ Anchored=false: แผ่น 200×200 CanCollide จะร่วงทันทีที่ Play ถ้าไม่ล็อก
        end
        if not sharedDropPad then
            warn("[PlotService] ไม่พบลานดรอปกลาง \"" .. DROP_ZONE_NAME .. "\" ใน Workspace — จะไม่มีวัตถุดิบเกิดเลย")   -- เดิมพังแบบเงียบสนิท
        end
        if bagUpgradeTemplate then
            if bagUpgradeTemplate:IsA("BasePart") then bagUpgradeTemplate.Anchored = true end   -- Union เดี่ยว: anchor ตัวเอง (ไม่มี descendants)
            for _, d in ipairs(bagUpgradeTemplate:GetDescendants()) do if d:IsA("BasePart") then d.Anchored = true end end
        end
        if pedestalTemplate then for _, d in ipairs(pedestalTemplate:GetDescendants()) do if d:IsA("BasePart") then d.Anchored = true end end end
        -- แท่นอัปเกรดต้นไม้แยกตามระดับ: clone เเท่นอัปเกรดต้นไม้ 1..5 จาก workspace + normalize ทิศให้ตรง reference (โฟลเดอร์)
        for lv = 1, 5 do
            local m = findWs("เเท่นอัปเกรดต้นไม้ "..lv)
            if m then
                local c = m:Clone(); c.Parent = SS   -- คง orient เดิม (ไม่ normalize)
                for _, d in ipairs(c:GetDescendants()) do if d:IsA("BasePart") then d.Anchored = true end end   -- anchor ทุกชิ้น — กันชิ้นย่อยตกกระจายตอน clone ลง Play
                c:SetAttribute("UpgradeSrcLevel", lv)   -- ติดระดับต้นทาง (เอาไว้ตรวจ/ดีบัก)
                upgradeStandTemplates[lv] = c
            end
        end
        -- ทิศ reference = เเท่นอัปเกรดต้นไม้ 5 (ต้นแบบ) — per-level อื่นหันตามนี้ (clone ตรงกับต้นแบบ)
        if upgradeStandTemplates[5] then local rlv = upgradeStandTemplates[5]:GetPivot().LookVector; upgradeRefYaw = math.atan2(rlv.X, -rlv.Z) end
    end

    -- วาง plot ตามตำแหน่ง Plot1-8 ในโมเดล "พื้นที่เล่น" (ผิวบนของแท่น) — fallback เป็นแถวเดิมถ้าไม่มี marker
    local mapZone = workspace:FindFirstChild("พื้นที่เล่น")
    local sumX, sumZ, cnt = 0, 0, 0   -- ศูนย์กลางแมพ = เฉลี่ยตำแหน่ง Plot1-8 (ให้โรงแรมหันเข้าหา)
    for i = 1, Config.PlotCount do
        local m = mapZone and mapZone:FindFirstChild("Plot" .. i)
        if m and m:IsA("BasePart") then sumX = sumX + m.Position.X; sumZ = sumZ + m.Position.Z; cnt = cnt + 1 end
    end
    local mapCenterX = cnt > 0 and sumX/cnt or 0
    local mapCenterZ = cnt > 0 and sumZ/cnt or 0
    local center = (Config.PlotCount + 1) / 2
    for i = 1, Config.PlotCount do
        local marker = mapZone and mapZone:FindFirstChild("Plot" .. i)
        if marker and marker:IsA("BasePart") then
            createPlot(i, marker.Position.X, marker.Position.Z, marker.Position.Y + marker.Size.Y/2, mapCenterX, mapCenterZ)
        else
            createPlot(i, sx + (i - center) * Config.PlotSpacing, sz + 45, 0)
        end
    end

    PPS.PromptTriggered:Connect(onTriggered)
    -- 🛡️ ทุก remote C→S ผ่าน RateLimit ก่อน (ยิงรัวไม่ทำให้ของเพิ่ม — handler ตรวจซ้ำอยู่แล้ว — แต่กิน CPU server ได้)
    -- 🗑️ ถอด handler ของระบบสุ่มทีละใบออก 2026-09-19 (remote 2 ตัวถูกลบถาวรแล้ว 2026-09-21)
    -- RequestRoll.OnServerEvent:Connect(function(p) PlotService.DoRoll(p, true) end)
    -- RequestBuyRoll.OnServerEvent:Connect(function(p) if RateLimit.check(p, "BuyRoll", RateLimit.Action) then PlotService.TryBuyRoll(p) end end)
    RequestUpgrade.OnServerEvent:Connect(function(p, slotId) if RateLimit.check(p, "Upgrade", RateLimit.Action) then PlotService.RequestUpgrade(p, slotId) end end)
    RequestSell.OnServerEvent:Connect(function(p, slotId) if RateLimit.check(p, "Sell", RateLimit.Action) then PlotService.RequestSell(p, slotId) end end)
    RequestDiscardPlacedRoom.OnServerEvent:Connect(function(p, slotId) if RateLimit.check(p, "Discard", RateLimit.Action) then PlotService.RequestDiscardPlacedRoom(p, slotId) end end)
    RequestPlaceRoom.OnServerEvent:Connect(function(p, slotId, grade) if RateLimit.check(p, "PlaceRoom", RateLimit.Action) then PlotService.RequestPlaceRoom(p, slotId, grade) end end)
    RequestUnlockSlot.OnServerEvent:Connect(function(p, slotId) if RateLimit.check(p, "UnlockSlot", RateLimit.Action) then PlotService.RequestUnlockSlot(p, slotId) end end)
    ConfirmTreeUpgrade.OnServerEvent:Connect(function(p) if RateLimit.check(p, "TreeUpgrade", 0.5) then PlotService.UpgradeTree(p) end end)   -- rebuild ต้นทั้งต้น = คำขอที่แพงที่สุดในไฟล์
    RequestElevatorGo.OnServerEvent:Connect(function(p, floor) if RateLimit.check(p, "ElevatorGo", RateLimit.Action) then PlotService.ElevatorGo(p, floor) end end)

    -- 🔄 client ขอ sync คลังห้องตอนพร้อม (แก้ race: push ตอน join หลุดก่อน client ต่อ handler → hotbar/คลังโชว์ x0)
    local RequestRoomSync = Remotes:FindFirstChild("RequestRoomSync")
    if not RequestRoomSync then
        RequestRoomSync = Instance.new("RemoteEvent"); RequestRoomSync.Name = "RequestRoomSync"; RequestRoomSync.Parent = Remotes
    end
    -- ⏱ 1 วิ: ตอบด้วย serialize คลังห้องทั้งก้อน · โดนคูลดาวน์ = ส่งตามหลัง 1 ครั้ง ไม่ทิ้งเงียบ
    --    (Craft/Inventory/Hotbar ขอพร้อมกันตอน join — ตัวที่โดนทิ้งแล้วต่อ handler ช้าจะค้าง x0) · คิวได้ 1 ตัวต่อคน ⇒ ยังไม่เกิน 1 push/วิ
    local roomSyncQueued = {}
    RequestRoomSync.OnServerEvent:Connect(function(p)
        if RateLimit.check(p, "RoomSync", RateLimit.Sync) then pushRoomItems(p)
        elseif not roomSyncQueued[p] then
            roomSyncQueued[p] = true
            task.delay(RateLimit.Sync, function()
                roomSyncQueued[p] = nil
                if p.Parent then RateLimit.stamp(p, "RoomSync"); pushRoomItems(p) end
            end)
        end
    end)

    -- 🧭 ปุ่ม Teleport บน HUD → วาร์ปกลับแปลงตัวเอง (สร้าง remote เองแบบเดียวกับ RequestRoomSync — ไม่ต้องแก้ game tree)
    local RequestTeleportToPlot = Remotes:FindFirstChild("RequestTeleportToPlot")
    if not RequestTeleportToPlot then
        RequestTeleportToPlot = Instance.new("RemoteEvent"); RequestTeleportToPlot.Name = "RequestTeleportToPlot"; RequestTeleportToPlot.Parent = Remotes
    end
    RequestTeleportToPlot.OnServerEvent:Connect(function(p) PlotService.TeleportToOwnPlot(p) end)   -- ⏱ 2 วิ อยู่ใน TeleportToOwnPlot เอง

    -- 🌾 ปุ่ม "ไปลานเก็บวัตถุดิบ" บน HUD → วาร์ปไปลานดรอปกลาง (สร้าง remote เองแบบเดียวกับข้างบน)
    local RequestTeleportToGatherZone = Remotes:FindFirstChild("RequestTeleportToGatherZone")
    if not RequestTeleportToGatherZone then
        RequestTeleportToGatherZone = Instance.new("RemoteEvent"); RequestTeleportToGatherZone.Name = "RequestTeleportToGatherZone"; RequestTeleportToGatherZone.Parent = Remotes
    end
    RequestTeleportToGatherZone.OnServerEvent:Connect(function(p) PlotService.TeleportToGatherZone(p) end)   -- ⏱ 2 วิ อยู่ใน TeleportToGatherZone เอง
end

return PlotService
