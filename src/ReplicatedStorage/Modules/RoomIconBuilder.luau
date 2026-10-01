-- สร้าง ViewportFrame แสดงโมเดลห้องจริงเป็นไอคอน (ใช้ร่วมกันทั้ง InventoryUI/RollUI)
local RoomIconBuilder = {}
local RS = game:GetService("ReplicatedStorage")
-- ⏱ timeout 10 วิ — โมดูลนี้ถูก require จาก controller ฝั่ง client หลายตัว ถ้าค้างตรงนี้ UI ดับทั้งเกม
local RoomModelsFolder = RS:WaitForChild("RoomModels", 10)
if not RoomModelsFolder then
    warn("[RoomIconBuilder] ไม่พบ ReplicatedStorage.RoomModels ภายใน 10 วิ — ไอคอนห้องจะว่าง (PlotService.Init เป็นคนสร้างโฟลเดอร์นี้)")
end

-- ทิศ "ด้านหน้า" ของโมเดล = จากศูนย์กลาง → ชิ้น "ประตู" (snap เข้าแกน 90° ให้ตรงกับ PlotService.computeDoorAngle)
-- คืน Vector3 แนวราบ (XZ) หรือ nil ถ้าหาประตูไม่เจอ/ใกล้ศูนย์กลางเกินไป
local DOOR_CANDIDATE_NAMES = { "Door", "ประตู", "DoorsideOrange", "ส้มหน้าประตู" }  -- ต้องตรงกับ PlotService.DOOR_CANDIDATE_NAMES
local function computeFrontDir(model)
    local cf, size = model:GetBoundingBox()
    local footprint = math.max(size.X, size.Z)
    local minDist = math.max(3, footprint * 0.12)
    for _, doorName in ipairs(DOOR_CANDIDATE_NAMES) do
        local door
        for _, d in ipairs(model:GetDescendants()) do
            if d.Name == doorName then door = d; break end
        end
        if door then
            local doorCf = (door:IsA("BasePart") and door.CFrame)
                or (door:IsA("Model") and door:GetPivot()) or nil
            if doorCf then
                -- 🔑 ใช้ทิศที่ประตูหันจริง (ตรงกับ PlotService.computeDoorAngle) — เวกเตอร์ center→ประตู เพี้ยนถ้าโมเดลไม่สมมาตร
                local function snapDir(v)
                    v = Vector3.new(v.X, 0, v.Z)
                    if v.Magnitude < 0.1 then return nil end
                    local ang = math.atan2(v.Unit.X, v.Unit.Z)
                    ang = math.floor((ang / (math.pi/2)) + 0.5) * (math.pi/2)
                    return Vector3.new(math.sin(ang), 0, math.cos(ang))
                end
                local byFacing = snapDir(doorCf.LookVector)
                local dp = door:IsA("BasePart") and door.Position or (door:GetBoundingBox()).Position
                local byPos = snapDir(dp - cf.Position)
                if byPos and (dp - cf.Position) * Vector3.new(1,0,1) ~= Vector3.zero then
                    local d3 = Vector3.new(dp.X - cf.Position.X, 0, dp.Z - cf.Position.Z)
                    if d3.Magnitude >= minDist and byFacing and byFacing:Dot(byPos) < 0.1 then
                        return byPos   -- ขัดแย้งกัน → เชื่อฝั่งผนัง
                    end
                end
                if byFacing then return byFacing end
            end
        end
    end
    return nil
end

local RoomModelDefs = require(script.Parent.RoomModelDefs)
local modelCache = {}
local function getModel(modelId)
    if modelId and modelCache[modelId] then return modelCache[modelId] end
    -- ค้นที่เดียวกับ RoomModelDefs.Get() (RS.RoomModels แล้ว Workspace."Hotel Room"."Standard Room") — ห้องที่ replicate มาช้าก็เจอ
    local m = type(modelId) == "string" and RoomModelDefs.FindModel(modelId) or nil
    if m then modelCache[modelId] = m; return m end
    -- fallback กัน modelId ไม่พบ — ไม่แคช ห้องจริงมาถึงเมื่อไหร่ครั้งหน้าได้ไอคอนของห้องจริง
    return RoomModelsFolder and RoomModelsFolder:GetChildren()[1] or nil
end

-- core: สร้าง ViewportFrame จาก template (Model หรือ BasePart) · useDoorFront=true จัดกล้องตามประตู, false=มุม 3/4 ทั่วไป
-- distMult = ระยะกล้องเป็นกี่เท่าของด้านที่ยาวสุด (default 1.35 = ค่าเดิมของไอคอนห้อง/วัตถุดิบ)
--   🔑 FOV 30° ⇒ ความสูงที่มองเห็น = 2·d·tan15° ≈ 0.54·d ⇒ d = 1.35·maxExtent เห็นแค่ ~72% ของตัวโมเดล (โดนครอบขอบ)
local function buildViewport(parent, template, useDoorFront, distMult)
    if not template then return nil end
    local vp = Instance.new("ViewportFrame")
    vp.Name = "ModelIcon"
    vp.BackgroundTransparency = 1
    vp.Size = UDim2.fromScale(1, 1)
    vp.Parent = parent

    local worldModel = Instance.new("WorldModel")
    worldModel.Parent = vp

    local clone = template:Clone()
    for _, d in ipairs(clone:GetDescendants()) do
        if d:IsA("Script") or d:IsA("LocalScript") then d:Destroy() end
    end
    -- ถ้าเป็น BasePart (Union) ห่อด้วย Model ก่อน (WorldModel/GetBoundingBox ต้องการ Model)
    if clone:IsA("BasePart") then
        local m = Instance.new("Model"); clone.Parent = m; m.PrimaryPart = clone; clone = m
    end
    clone.Parent = worldModel

    local camera = Instance.new("Camera")
    camera.FieldOfView = 30
    camera.Parent = vp
    vp.CurrentCamera = camera

    local cf, size = clone:GetBoundingBox()
    local center = cf.Position
    local maxExtent = math.max(size.X, size.Y, size.Z)
    local camDir
    if useDoorFront then
        local front = computeFrontDir(clone)
        if front then
            camDir = (CFrame.Angles(0, math.rad(45), 0):VectorToWorldSpace(front) + Vector3.new(0, 0.55, 0)).Unit
        else
            camDir = Vector3.new(1, 0.55, 1).Unit
        end
    else
        camDir = Vector3.new(1, 0.6, 1).Unit  -- มุม 3/4 ทั่วไป (วัตถุดิบไม่มีประตู)
    end
    camera.CFrame = CFrame.new(center + camDir * maxExtent * (distMult or 1.35), center)
    return vp
end

-- ไอคอนห้อง (จัดกล้องตามประตู 45°) · คืน ViewportFrame หรือ nil
function RoomIconBuilder.Create(parent, modelId)
    return buildViewport(parent, getModel(modelId), true)
end

-- ไอคอนวัตถุดิบ (มุม 3/4 ทั่วไป) — โมเดลจาก ReplicatedStorage.MaterialModels (สร้างตอน MaterialService.Init)
function RoomIconBuilder.CreateMaterial(parent, iconName)
    if not iconName then return nil end
    local folder = RS:FindFirstChild("MaterialModels")
    local m = folder and folder:FindFirstChild(iconName)
    return buildViewport(parent, m, false)
end

-- ไอเทมจากร้าน (ShopModels) — ใช้โมเดลจริงเป็นไอคอนเหมือนวัตถุดิบ/ห้อง
function RoomIconBuilder.CreateShop(parent, itemId)
    if not itemId then return nil end
    local folder = RS:FindFirstChild("ShopModels")
    local m = folder and folder:FindFirstChild(itemId)
    -- 2.2 = เห็นทั้งชิ้นพอดี (ขวดยา/คบเพลิงทรงสูง ถ้าใช้ 1.35 จะโดนครอบหัว-ท้าย)
    return buildViewport(parent, m, false, 2.2)
end

return RoomIconBuilder
