-- ระบบเก็บเกี่ยววัตถุดิบ: สุ่ม harvestable บน "ลานดรอปกลางลานเดียว" → กด E ที่ต้น → ต้นหาย + ของดรอปตกพื้น → เก็บของดรอป → คลัง · ต้น respawn (สุ่มตำแหน่งใหม่)
-- 🍬 craft v3 (2026-09-26 · CEO): ต้นยัง 5 ชนิด (2026-09-27: ต้นฉบับย้ายไป workspace."Hotel Material"."Base Drop"/<zone>) แต่ "ของดรอป = ชิ้นส่วนของต้นนั้น" ⇒ วัตถุดิบ 15 ชนิด
--    กด E ที่ต้น → สุ่มชิ้นส่วน 1 ชิ้นของต้นนั้นแบบโอกาสเท่ากัน (MaterialDefs.TreePieces) → clone ชิ้นนั้นลงพื้นเป็นของดรอป
--    MaterialId = ชื่อชิ้นส่วน · drop.Name = "Drop_"..ชื่อชิ้นส่วน · เทมเพลตของดรอป = ServerStorage.ItemDropModels.<id> (แบนชั้นเดียว 15 ตัว)
--    ใครก็กดต้น/เก็บของดรอปได้ (ไม่ผูกเจ้าของลาน) + server เช็คระยะ · ของดรอป 1 ชิ้น = วัตถุดิบสุ่ม 1-5 ถ่วงน้ำหนัก (Config.MaterialDropWeights)
--    ของดรอปหายเองใน Config.MaterialDropLifetime วิ · กระเป๋าเต็ม → ของยังอยู่บนพื้น + แจ้งผู้เล่น · ชิ้นผลลอยเข้าตัว (TweenService)
-- 🌾 จุดดรอป (2026-09-26 · CEO ตัดลานต่อแปลงออก) = Part **`โซนทดสอบไอเทมดรอปทั้งหมด`** ลูกตรงของ Workspace — ลานเดียวของทั้งเกม
--    ชี้ตรงไปลานกลาง **ไม่มี fallback ต่อแปลงอีกแล้ว** (เลิกอ่านลานประจำแปลง "จุดทดสอบดรอปวัตถุดิบ" และ ObjectValue "DropPadRef")
--    (โฟลเดอร์เก่า "ดรอปของเกรด N" ใน workspace **เลิกใช้แล้ว** — โค้ดที่อ่านโฟลเดอร์นั้นถูกลบออกหมดแล้ว 2026-08-23 · ตัวโฟลเดอร์ยังอยู่ในไฟล์)
local DROP_ZONE_NAME = "โซนทดสอบไอเทมดรอปทั้งหมด"   -- ลานดรอปกลางโซนเดียว (ลูกตรงของ Workspace)
local SRC_STASH_NAME = "_HarvestSources_Runtime"    -- ที่พักโฟลเดอร์ต้นฉบับตอนรัน (ใน ServerStorage) — ดูหมายเหตุที่ Init
-- 📦 (2026-09-27 · CEO ย้ายของ) ต้นฉบับอยู่ในโฟลเดอร์รวม: Workspace."Hotel Material"."Base Drop"/<zone> (ต้นดรอป) และ ."Item Drop"/<zone> (ชิ้นส่วน)
--    โค้ดเดิน "ทุก zone ลูก" ของกลุ่ม ⇒ zone ใหม่ในอนาคต (นอกจาก Sweet Zone / Bone zone / Duck zone / Cosmic Zone) ใช้ได้เองโดยไม่ต้องแก้โค้ดอีก
local MATERIAL_ROOT   = "Hotel Material"            -- โฟลเดอร์รวมต้นฉบับวัตถุดิบ (ลูกตรงของ Workspace)
local BASE_DROP_GROUP = "Base Drop"                 -- กลุ่ม "ต้นดรอป" — ลูกของมันคือ zone แต่ละโซน
local ITEM_DROP_GROUP = "Item Drop"                 -- กลุ่ม "ชิ้นส่วนของดรอป" — ลูกของมันคือ zone แต่ละโซน
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local SS = game:GetService("ServerStorage")
local PPS = game:GetService("ProximityPromptService")
local Debris = game:GetService("Debris")
local TweenService = game:GetService("TweenService")

local Config       = require(RS.Modules.Config)
local MaterialDefs = require(RS.Modules.MaterialDefs)
local DataService  = require(script.Parent.DataService)
local ToolService  = require(script.Parent.ToolService)  -- อัปเดต hotbar เมื่อเก็บวัตถุดิบ (ไม่ circular)
local BlueprintDefs = require(RS.Modules.BlueprintDefs)  -- M4: ดรอปใบ Blueprint ตอนเก็บต้น อัตรา = BlueprintDefs.DropChance (อ่านสดทุกครั้ง) · ค่าจริง 0.005 ถาวรตาม dl-048 (CEO 8 ธ.ค. 2026) — ดู BlueprintDefs:25
local bpRng = Random.new()  -- M4: RNG แยกของการทอยใบ — ห้ามใช้ RNG สุ่มชิ้นดรอปเดิม

local Notify         = RS.Remotes.Notify
local SyncInventory  = RS.Remotes.SyncInventory
local RateLimit      = require(RS.Modules.RateLimit)  -- DL-5d: RequestInventorySync cooldown
local HARVEST_MAX_DIST = 24   -- server เช็คระยะผู้เล่น↔โคนต้น (prompt 14 + รัศมีต้น + เผื่อ lag)
local DROP_SIZE = 2.2         -- ด้านยาวสุดของชิ้นผลที่ลอยเข้าตัว (studs)
local DROP_MODEL_SIZE = 3     -- ด้านยาวสุดของของดรอปที่วางบนพื้น (studs)
local PICKUP_MAX_DIST = 16    -- server เช็คระยะผู้เล่น↔ของดรอป (prompt 10 + เผื่อ lag)

local MaterialService = {}
local nodesFolder
local harvestTemplates    -- Folder ใน ServerStorage เก็บโมเดล harvestable ต้นฉบับ
local slopePool = {}       -- ชนิดที่ spawn บนจุดเอียง/ชันได้
local harvestRadius = {}   -- รัศมี footprint ต่อชนิด
local spawnRP              -- RaycastParams (หาพื้น)
local dropsFolder          -- workspace.MaterialDrops (ของดรอปที่ตกอยู่บนพื้น)
local dropTemplates        -- Folder ใน ServerStorage: ItemDropModels.<matId>.<แบบ 2–3 ตัว>

-- เอฟเฟกต์พาร์ทิเคิลตอนเก็บ (ระเบิดสั้นๆ แล้วลบ)
local function burstParticle(pos, color)
    local p = Instance.new("Part")
    p.Anchored = true; p.CanCollide = false; p.CanQuery = false; p.Transparency = 1
    p.Size = Vector3.new(1, 1, 1); p.Position = pos; p.Parent = workspace
    local pe = Instance.new("ParticleEmitter")
    pe.Color = ColorSequence.new(color or Color3.new(1, 1, 1))
    pe.Lifetime = NumberRange.new(0.4, 0.7)
    pe.Speed = NumberRange.new(7, 12)
    pe.SpreadAngle = Vector2.new(180, 180)
    pe.Acceleration = Vector3.new(0, -22, 0)
    pe.Rate = 0
    pe.Size = NumberSequence.new(0.7)
    pe.Rotation = NumberRange.new(0, 360)
    pe.Parent = p
    pe:Emit(16)
    Debris:AddItem(p, 1.2)
end

-- 🍬 ชิ้นผลที่ดรอป (MaterialModels[id]) เด้งขึ้นแล้วลอยเข้าหาผู้เล่น — tween ล้วน ไม่ใช้ physics
-- 🍬 craft v3: MaterialModels[id] เป็น Model ได้แล้ว (OrangeBushes = Model + Union 2 ชิ้น) ⇒ ห่อ BasePart เป็น Model ให้เหมือนกันหมด แล้ว tween ด้วย PivotTo
local function flyDrop(matId, fromPos, hrp)
    local folder = RS:FindFirstChild("MaterialModels")
    local src = folder and folder:FindFirstChild(matId)
    if not src then return end
    local m = src:Clone()
    if m:IsA("BasePart") then
        local wrap = Instance.new("Model"); m.Parent = wrap; wrap.PrimaryPart = m; m = wrap
    end
    local first
    for _, p in ipairs(m:GetDescendants()) do
        if p:IsA("BasePart") then
            p.Anchored = true; p.CanCollide = false; p.CanQuery = false; p.CanTouch = false
            first = first or p
        end
    end
    if not first then m:Destroy(); return end
    if not m.PrimaryPart then m.PrimaryPart = first end
    local ext = m:GetExtentsSize()
    local longest = math.max(ext.X, ext.Y, ext.Z)
    if longest > 0 then m:ScaleTo(DROP_SIZE / longest) end
    m:PivotTo(CFrame.new(fromPos))
    m.Parent = workspace
    Debris:AddItem(m, 2)   -- กันค้างถ้า tween ถูกตัดกลางทาง
    local cv = Instance.new("CFrameValue")
    cv.Value = CFrame.new(fromPos)
    cv.Changed:Connect(function(v) if m.Parent then m:PivotTo(v) end end)
    local up = TweenService:Create(cv, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
        { Value = CFrame.new(fromPos + Vector3.new(0, 3, 0)) * CFrame.Angles(0, math.pi, 0) })
    up.Completed:Connect(function()
        if not (m.Parent and hrp.Parent) then cv:Destroy(); m:Destroy(); return end
        local fly = TweenService:Create(cv, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Value = hrp.CFrame })
        fly.Completed:Connect(function() cv:Destroy(); m:Destroy() end)
        fly:Play()
    end)
    up:Play()
end

-- world-AABB จริง (จุดต่ำสุด/กึ่งกลางจริง) — ไม่พึ่ง GetBoundingBox ที่บางโมเดล box เอียง → คำนวณฐานผิด (จม/ลอย)
local function worldAABB(node)
    local mn = Vector3.new(math.huge, math.huge, math.huge)
    local mx = -mn
    local parts = node:IsA("BasePart") and { node } or node:GetDescendants()
    for _, p in ipairs(parts) do
        if p:IsA("BasePart") then
            local pc, ps = p.CFrame, p.Size
            local hx = 0.5*(math.abs(pc.RightVector.X)*ps.X + math.abs(pc.UpVector.X)*ps.Y + math.abs(pc.LookVector.X)*ps.Z)
            local hy = 0.5*(math.abs(pc.RightVector.Y)*ps.X + math.abs(pc.UpVector.Y)*ps.Y + math.abs(pc.LookVector.Y)*ps.Z)
            local hz = 0.5*(math.abs(pc.RightVector.Z)*ps.X + math.abs(pc.UpVector.Z)*ps.Y + math.abs(pc.LookVector.Z)*ps.Z)
            mn = Vector3.new(math.min(mn.X, pc.Position.X-hx), math.min(mn.Y, pc.Position.Y-hy), math.min(mn.Z, pc.Position.Z-hz))
            mx = Vector3.new(math.max(mx.X, pc.Position.X+hx), math.max(mx.Y, pc.Position.Y+hy), math.max(mx.Z, pc.Position.Z+hz))
        end
    end
    return mn, mx
end

-- 🌏 (2026-09-28 · CEO dl-027) สุ่มชนิดแบบ "ทุกโซนอัตราเท่ากัน" — สุ่มโซน uniform ก่อน แล้วค่อยสุ่ม uniform เฉพาะต้นในโซนนั้น
--    เลิกใช้ 2 ถัง tree/ground + Config.HarvestTreeShare เป็นตัวกำหนดอัตราแล้ว (สูตรเก่าทำให้ Sweet Zone เหลือ 16.3% ตอนเปิด 8 โซนใหม่)
--    ⚠️ constraint flatOnly ยังคงเหมือนเดิมทุกบรรทัด: ตัวกรองอยู่ที่ "pool" ที่ trySpawnAt ส่งเข้ามา (จุดชัน = slopePool ที่ไม่มีต้น flatOnly เลย)
--    ⇒ ถ้าโซนไหนไม่เหลือต้นที่ลงจุดนี้ได้เลย โซนนั้นจะหลุดออกจากการสุ่มรอบนั้นไป (โซนที่เหลือยัง uniform กันเอง ไม่เอียงน้ำหนักไปที่โซนที่มีต้นเยอะ)
local function pickHarvest(pool)
    local zones, byZone = {}, {}
    for _, m in ipairs(pool) do
        local z = (MaterialDefs.HarvestZone and MaterialDefs.HarvestZone[m]) or "?"
        local b = byZone[z]
        if not b then b = {}; byZone[z] = b; zones[#zones+1] = z end
        b[#b+1] = m
    end
    if #zones == 0 then return nil end
    local bucket = byZone[zones[math.random(1, #zones)]]
    return bucket[math.random(1, #bucket)]
end

-- สร้าง harvest node ที่ pos (ฐานแนบพื้น pos.Y) · prompt เกาะ "โคน" (กดจากพื้นได้)
local function makeNode(pos, grade, modelName, isFlat, ptCF, ptSize, plotName)
    if not (nodesFolder and nodesFolder.Parent and harvestTemplates) then return end
    local list = MaterialDefs.HarvestModels
    modelName = modelName or list[math.random(1, #list)]
    local tmpl = harvestTemplates:FindFirstChild(modelName)
    if not tmpl then return end
    local matId = MaterialDefs.HarvestModelToId[modelName]
    if not matId then return end

    local node = tmpl:Clone()
    node.Name = "Harvest_" .. modelName
    if node:IsA("BasePart") then node.Anchored = true
    else for _, p in ipairs(node:GetDescendants()) do if p:IsA("BasePart") then p.Anchored = true end end end

    -- วาง "จุดต่ำสุดจริง" แนบพื้น pos.Y + กึ่งกลาง XZ (แก้จม/ลอย)
    local minv, maxv = worldAABB(node)
    node:PivotTo(node:GetPivot() + Vector3.new(pos.X - (minv.X+maxv.X)/2, pos.Y - minv.Y, pos.Z - (minv.Z+maxv.Z)/2))

    node:SetAttribute("MaterialId", matId)                     -- id ชิ้น "หลัก" ของต้น (ใช้ทำชื่อ/สีบน prompt) — ของดรอปจริงสุ่มตอนกด E
    node:SetAttribute("TreeModel", modelName)                  -- 🍬 craft v3: ต้นชนิดไหน → harvest() สุ่มชิ้นส่วนจาก MaterialDefs.TreePieces[TreeModel]
    node:SetAttribute("Grade", grade)
    node:SetAttribute("PadFlat", isFlat and true or false)
    node:SetAttribute("BasePos", pos)                          -- ตำแหน่งฐาน (เช็คระยะกันทับ)
    node:SetAttribute("Radius", harvestRadius[modelName] or 8)
    if ptCF then node:SetAttribute("PtCF", ptCF) end           -- CFrame ของจุด (ให้ respawn สุ่มตำแหน่งใหม่)
    if ptSize then node:SetAttribute("PtSize", ptSize) end
    if plotName then node:SetAttribute("PlotName", plotName) end   -- แปลงของลาน (ให้ respawn ลงลานเดิม — ไม่ได้จำกัดคนกด)

    -- prompt ที่ "โคน" (ผู้เล่นยืนพื้นกดเก็บได้ ไม่ต้องปีนไปหาใบด้านบน)
    local holder = Instance.new("Part")
    holder.Name = "PromptHolder"
    holder.Anchored = true; holder.CanCollide = false; holder.CanQuery = false
    holder.Transparency = 1; holder.Size = Vector3.new(1, 1, 1)
    holder.CFrame = CFrame.new(pos.X, pos.Y + 2, pos.Z)
    holder.Parent = node
    local def = MaterialDefs.Get(matId)
    local prompt = Instance.new("ProximityPrompt")
    prompt.Name = "HarvestPrompt"
    prompt.RequiresLineOfSight = false
    prompt.MaxActivationDistance = (harvestRadius[modelName] or 8) + 4.5   -- CEO ข้อ 10 (6 ต.ค.): r + 4.5 · r ตัวเดียวกับ Radius/ระยะห่าง (harvestRadius)
    prompt.HoldDuration = 0.3
    prompt.ActionText = "Harvest"
    prompt.ObjectText = def and def.name or "Material"
    prompt.KeyboardKeyCode = Enum.KeyCode.E
    prompt.Parent = holder

    node.Parent = nodesFolder
    return node
end

-- หาตำแหน่งในพื้นที่ของจุด (raycast พื้น + เว้นระยะจาก node ที่มีอยู่จริง) แล้ววาง 1 ชิ้น · คืน node/nil
local function trySpawnAt(ptCF, ptSize, grade, isFlat, plotName, poolOverride)   -- poolOverride: ใช้เฉพาะ _debugRespawn (Studio) · ทางเกมส่ง 5 ตัว = เหมือนเดิม
    local pool = poolOverride or (isFlat and MaterialDefs.HarvestModels or slopePool)
    if #pool == 0 then return nil end
    local gap = Config.HarvestMinSpacing or 3
    for _ = 1, 14 do
        local ox = (math.random() - 0.5) * ptSize.X * 0.7
        local oz = (math.random() - 0.5) * ptSize.Z * 0.7
        local top = ptCF * CFrame.new(ox, ptSize.Y/2 + 2, oz)
        local hit = workspace:Raycast(top.Position, Vector3.new(0, -150, 0), spawnRP)
        if hit then
            local gpos = hit.Position
            local mnm = pickHarvest(pool)
            local myR = harvestRadius[mnm] or 8
            local ok = true
            for _, other in ipairs(nodesFolder:GetChildren()) do
                local op = other:GetAttribute("BasePos")
                if op and (op - gpos).Magnitude < (myR + (other:GetAttribute("Radius") or 8) + gap) then ok = false break end
            end
            if ok then return makeNode(gpos, grade, mnm, isFlat, ptCF, ptSize, plotName) end
        end
    end
    return nil
end

-- ---------- 🍬 ของดรอป (craft v2) ----------
-- จุดพื้นใต้ pos (ไม่ชนต้น/ของดรอป/ตัวผู้เล่น)
local function groundAt(pos)
    local rp = RaycastParams.new()
    rp.FilterType = Enum.RaycastFilterType.Exclude
    local ignore = { nodesFolder, dropsFolder }
    for _, pl in ipairs(Players:GetPlayers()) do
        if pl.Character then ignore[#ignore+1] = pl.Character end
    end
    rp.FilterDescendantsInstances = ignore
    local hit = workspace:Raycast(pos + Vector3.new(0, 8, 0), Vector3.new(0, -60, 0), rp)
    return hit and hit.Position or pos
end

local function refreshDropText(drop)
    local def = MaterialDefs.Get(drop:GetAttribute("MaterialId"))
    local prompt = drop:FindFirstChild("PickupPrompt", true)
    if prompt then prompt.ObjectText = string.format("%s x%d", def and def.name or "Material", drop:GetAttribute("Amount") or 1) end
end

-- ของดรอป 1 ชิ้น = "ชิ้นส่วนของต้น" ชิ้นนั้น (ServerStorage.ItemDropModels.<id>) → เด้งจากกลางต้นลงพื้นรอบโคน (tween) · หายเองเมื่อครบ MaterialDropLifetime
local function spawnDrop(matId, basePos, fromY)
    local tmpl = dropTemplates and dropTemplates:FindFirstChild(matId)
    if not tmpl or not (dropsFolder and dropsFolder.Parent) then return end

    local drop = Instance.new("Model")
    drop.Name = "Drop_" .. matId   -- 🍬 craft v3: ชื่อของดรอป = Drop_<ชื่อชิ้นส่วน>
    local body = tmpl:Clone()
    body.Parent = drop
    local parts = body:IsA("BasePart") and { body } or {}
    for _, p in ipairs(body:GetDescendants()) do
        if p:IsA("BasePart") then parts[#parts+1] = p end
    end
    if #parts == 0 then drop:Destroy(); return end
    for _, p in ipairs(parts) do
        p.Anchored = true; p.CanCollide = false; p.CanTouch = false; p.CanQuery = false   -- ไม่ขวาง raycast ตอน spawn ต้น
        -- 📐 มาตรฐาน CEO: ชิ้นตกแต่งที่ CanCollide=false ใช้ CollisionFidelity = Box ได้ (Precise สงวนให้ของที่ชนจริง) · Part ธรรมดาไม่มี property นี้
        pcall(function() p.CollisionFidelity = Enum.CollisionFidelity.Box end)
    end
    drop.PrimaryPart = parts[1]
    -- OrangeBushes เป็น Model (Union 2 ชิ้น) — ตั้ง PrimaryPart ให้ body ด้วย เพื่อให้ PickupPrompt/PivotTo มีชิ้นอ้างอิงแน่นอน
    if body:IsA("Model") and not body.PrimaryPart then body.PrimaryPart = parts[1] end

    -- ปรับขนาดให้ด้านยาวสุด = DROP_MODEL_SIZE แล้วหมุนสุ่มรอบแกนโลก
    local mn, mx = worldAABB(drop)
    local longest = math.max(mx.X - mn.X, mx.Y - mn.Y, mx.Z - mn.Z)
    if longest > 0 then drop:ScaleTo(DROP_MODEL_SIZE / longest) end
    local pv = drop:GetPivot()
    drop:PivotTo(CFrame.new(pv.Position) * CFrame.Angles(0, math.random() * math.pi * 2, 0) * pv.Rotation)

    -- จุดตก: วงรอบโคน 3–6 studs · ฐานจริงแนบพื้น
    local ang, r = math.random() * math.pi * 2, 3 + math.random() * 3
    local ground = groundAt(basePos + Vector3.new(math.cos(ang) * r, 0, math.sin(ang) * r))
    mn, mx = worldAABB(drop)
    pv = drop:GetPivot()
    local land = pv + Vector3.new(ground.X - (mn.X + mx.X) / 2, ground.Y - mn.Y, ground.Z - (mn.Z + mx.Z) / 2)
    local start = land + Vector3.new(basePos.X - ground.X, math.max(fromY - ground.Y, 3), basePos.Z - ground.Z)

    local lifetime = Config.MaterialDropLifetime or 60
    drop:SetAttribute("MaterialId", matId)
    -- 🎲 craft v3: สุ่ม 1-5 ถ่วงน้ำหนัก 45/30/15/7.5/2.5 (Config.MaterialDropWeights) — เลิกใช้ math.random(1,5) แบนราบ
    drop:SetAttribute("Amount", Config.RollMaterialDropAmount and Config.RollMaterialDropAmount() or math.random(1, 5))
    drop:SetAttribute("ExpiresAt", workspace:GetServerTimeNow() + lifetime)

    local prompt = Instance.new("ProximityPrompt")
    prompt.Name = "PickupPrompt"
    prompt.RequiresLineOfSight = false
    prompt.MaxActivationDistance = 10
    prompt.HoldDuration = 0
    prompt.ActionText = "Pick up"
    prompt.KeyboardKeyCode = Enum.KeyCode.E
    prompt.Parent = drop.PrimaryPart
    refreshDropText(drop)

    drop:PivotTo(start)
    drop.Parent = dropsFolder
    -- เด้งลงพื้น: tween CFrameValue แล้ว PivotTo ตาม (tween Model ตรงๆ ไม่ได้)
    local cv = Instance.new("CFrameValue")
    cv.Value = start
    cv.Changed:Connect(function(v) if drop.Parent then drop:PivotTo(v) end end)
    local tw = TweenService:Create(cv, TweenInfo.new(0.7, Enum.EasingStyle.Bounce, Enum.EasingDirection.Out), { Value = land })
    tw.Completed:Connect(function() cv:Destroy() end)
    tw:Play()

    -- ⏳ หายเองเมื่อครบเวลา (จางออกสั้นๆ) — ถ้าถูกเก็บไปก่อนแล้ว drop.Parent = nil ก็ไม่ทำอะไร
    task.delay(lifetime, function()
        if not drop.Parent then return end
        prompt.Enabled = false
        for _, p in ipairs(parts) do
            TweenService:Create(p, TweenInfo.new(0.4), { Transparency = 1 }):Play()
        end
        Debris:AddItem(drop, 0.45)
    end)
    return drop
end

-- เก็บของดรอป (ใครก็เก็บได้) → เข้ากระเป๋าตามเพดาน · เต็ม = ของอยู่บนพื้นต่อ + แจ้ง
local function pickup(drop, player)
    local matId = drop:GetAttribute("MaterialId")
    local def = MaterialDefs.Get(matId); if not def then return end
    local profile = DataService.Get(player); if not profile then return end
    if not profile.Inventory then profile.Inventory = {} end
    local pos = drop:GetPivot().Position
    local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
    if not hrp or (hrp.Position - pos).Magnitude > PICKUP_MAX_DIST then return end

    -- BAG-V3: room = BagCategories.Addable (materials category room + 9,999 per type); the multiplier only fills that room
    local ShopService = require(script.Parent.ShopService)
    local BagCategories = require(game:GetService("ReplicatedStorage").Modules.BagCategories)
    local key = "material:" .. matId
    local cur = profile.Inventory[matId] or 0
    -- 🪓 โบนัสเครื่องมือที่ถืออยู่ตอนเก็บ (จอบ = พื้นดิน · ขวาน = ผลไม้บนต้น)
    local amount = drop:GetAttribute("Amount") or 1
    local mult = ShopService.HarvestMultiplier(player, matId)
    local space = BagCategories.Addable(profile, key, math.max(1, math.ceil(amount * mult)))
    if space < 1 then
        Notify:FireClient(player, BagCategories.RefuseText(profile, key, def.name))
        return   -- กระเป๋าเต็ม — ของยังอยู่บนพื้น
    end
    -- space = ที่ว่างในกระเป๋า (ยูนิต) — อย่างน้อย 1 เสมอ (ผ่านเช็ค space < 1 มาแล้ว)
    -- 🧮 นับไปข้างหน้า: "หยิบจากพื้นกี่ชิ้น (taken)" → "เข้ากระเป๋ากี่ชิ้น (add)" → "เหลือบนพื้น = amount - taken"
    --    เดิมคำนวณย้อนกลับ `left = amount - math.ceil(add / mult)` — จำนวนที่เหลือมาจากการหารกลับด้วยตัวคูณ
    --    ทันทีที่ตัวคูณไม่ใช่จำนวนเต็ม (เช่น value = 1.5 ใน ShopDefs) `ceil` จะปัดขึ้นกินชิ้นบนพื้นเกินที่หยิบไปจริง
    --    (ตอนนี้ harvest ทั้ง 2 ชิ้นใน ShopDefs เป็น value = 2 → ผลลัพธ์เท่าเดิมทุกเคส การแก้นี้คือกันไว้ตอนปรับสมดุล)
    local taken = math.min(amount, math.floor(space / mult))   -- หยิบเท่าที่กระเป๋ารับได้เต็มชิ้น
    local add = math.floor(taken * mult)
    if taken < amount and add < space then
        taken += 1        -- ยังมีที่ว่างแต่ไม่พอเต็มชิ้น → หยิบอีกชิ้นแล้วรับเท่าที่ใส่ไหว (กระเป๋าเต็มพอดี)
        add = space
    end
    if add < 1 then return end   -- กันอนาคต: ถ้าวันหนึ่งมีตัวคูณ < 1 แล้วคำนวณได้ 0 ชิ้น อย่าหยิบของบนพื้นไปฟรี ๆ
    profile.Inventory[matId] = cur + add
    local left = amount - taken   -- เหลือบนพื้น = ของที่ไม่ได้หยิบไปจริง ไม่ใช่ตัวเลขที่หารกลับมา
    if left > 0 then
        drop:SetAttribute("Amount", left)   -- ใส่ได้ไม่หมด → ส่วนที่เหลือยังอยู่บนพื้น
        refreshDropText(drop)
        -- ถึงบรรทัดนี้ได้ = หยิบไปไม่หมด แปลว่ากระเป๋าเต็มพอดี (add = space) ข้อความ bag full จึงตรงเสมอ
        Notify:FireClient(player, string.format("Collected %s +%d — %s, %d left on the ground", def.name, add, BagCategories.RefuseText(profile, key, def.name), left))
    else
        drop:Destroy()
        burstParticle(pos, def.color)
        flyDrop(matId, pos, hrp)
        Notify:FireClient(player, string.format("Collected %s +%d", def.name, add))
    end
    MaterialService.PushInventory(player)
    ToolService.Refresh(player)
end

-- 📘 ทอยใบ Blueprint 1 ครั้ง (ย้ายออกจาก harvest ทั้งก้อน เงื่อนไขเดิมทุกตัว · 12 ต.ค. 2026 dl-043) — harvest และ /bproll (DebugCommands, Studio เท่านั้น) เรียกตัวเดียวกัน
--    คืน status, learnedNow · status = "noprofile" (bpId/โปรไฟล์ไม่มี) | "blocked" (เรียนแล้ว + DropIfLearned=false ไม่ทอย) | "miss" | "hit"
function MaterialService._rollBlueprint(player, bpId, bpTree)
    local data = bpId and BlueprintDefs.ById[bpId] and DataService.Get(player)
    if not data then return "noprofile", false end
    if DataService.HasLearned(data, bpId) and BlueprintDefs.DropIfLearned == false then return "blocked", false end
    if not (bpRng:NextNumber() < (tonumber(BlueprintDefs.DropChance) or 0)) then return "miss", false end
    local ok, code = DataService.LearnBlueprint(data, bpId)   -- เรียนซ้ำ (DropIfLearned=true) = ALREADY_LEARNED ไม่มีของเข้า
    local msg, kind = DataService.LearnNotice(bpId, code)
    if msg then Notify:FireClient(player, msg, kind) end
    if ok then
        local sync = RS.Remotes:FindFirstChild("SyncCraftBook")   -- สร้างตอน CraftService.Init · ไม่มีก็ข้าม
        if sync then sync:FireClient(player, DataService.CraftBook(data)) end
        ToolService.Refresh(player)
        print(string.format("[BPLearn] %d %s %s", player.UserId, tostring(bpTree), bpId))
    end
    return "hit", ok
end

-- 🧪 Studio เท่านั้น (/bprespawn ใน DebugCommands): บังคับเกิด node ของโซน zoneName (nil = ทุกโซน) บนลานกลาง count ชิ้นต่อโซน ผ่าน trySpawnAt ตัวเดิม (pool = ต้นของโซนนั้น)
--    ลานเต็ม (~25 ต้นตามระยะห่าง) อาจได้น้อยกว่า count · คืน { [ชื่อโซน] = จำนวนที่เกิด }, ResourceNodes ก่อน, หลัง · เกมจริงคืน nil
-- ต้นของโซน z ที่ลงจุดนี้ได้ (จุดชันตัด flatOnly ออก เหมือน slopePool) — Init (โซนละ 1 ต้นก่อน) และ _debugRespawn ใช้ตัวเดียวกัน
local function zonePool(z, isFlat)
    local pool = {}
    for _, m in ipairs(MaterialDefs.ZoneTrees[z] or {}) do
        if harvestTemplates:FindFirstChild(m) and (isFlat or not MaterialDefs.HarvestFlatOnly[m]) then pool[#pool+1] = m end
    end
    return pool
end

function MaterialService._debugRespawn(zoneName, count)
    if not game:GetService("RunService"):IsStudio() then return nil end
    local pad = workspace:FindFirstChild(DROP_ZONE_NAME)
    if not (pad and pad:IsA("BasePart") and nodesFolder and nodesFolder.Parent and harvestTemplates) then return nil end
    local isFlat = math.deg(math.acos(math.clamp(pad.CFrame.UpVector:Dot(Vector3.new(0,1,0)), -1, 1))) < (Config.HarvestFlatMaxAngle or 10)
    local before, made = #nodesFolder:GetChildren(), {}
    for _, z in ipairs(MaterialDefs.Zones) do
        if zoneName == nil or z == zoneName then
            local pool = zonePool(z, isFlat)
            made[z] = 0
            for _ = 1, 40 do
                if made[z] >= count or #pool == 0 then break end
                if trySpawnAt(pad.CFrame, pad.Size, Config.HarvestPlotGrade or 1, isFlat, nil, pool) then made[z] += 1 end
            end
        end
    end
    return made, before, #nodesFolder:GetChildren()
end

-- 🔁 TR-1 (15 ต.ค. 2026 · CEO ข้อ 4 = ก): respawn ที่ trySpawnAt ลงไม่ได้ (ลานเกือบเต็ม ~25 ต้น ลงได้แค่ 1.5–7% ต่อครั้ง) ลองใหม่ทุก RESPAWN_RETRY_EVERY วิ จนกว่าจะลง
--    trySpawnAt/pool/ระยะห่างเดิมทุกตัว · 1 ต้นที่ถูกเก็บ = retry ค้าง 1 ตัว (task.delay ต่อกันทีละครั้ง ไม่วนถี่)
--    หยุดเมื่อ ResourceNodes ถูกแทน/หาย, ลานกลางหาย หรือเซิร์ฟเวอร์กำลังปิด · log 1 บรรทัดต่อต้นที่ต้อง retry · ResourceNodes.TreeRespawnRetryCount = จำนวนครั้งที่ retry สะสม
local RESPAWN_RETRY_EVERY = 5
local shuttingDown = false

local function respawnWithRetry(ptCF, ptSize, grade, isFlat, plotName)
    local folder, t0, attempts = nodesFolder, os.clock(), 0
    local function attempt()
        if shuttingDown or folder ~= nodesFolder or not (folder and folder.Parent) or not workspace:FindFirstChild(DROP_ZONE_NAME) then
            if attempts > 0 then
                print(("[MaterialService] TreeRespawnRetry หยุด zone=%s attempts=%d secs=%.1f (ลาน/โฟลเดอร์หาย หรือเซิร์ฟเวอร์ปิด)"):format(DROP_ZONE_NAME, attempts, os.clock() - t0))
            end
            return
        end
        attempts += 1
        local node = trySpawnAt(ptCF, ptSize, grade, isFlat, plotName)
        if node then
            if attempts > 1 then
                local z = (MaterialDefs.HarvestZone and MaterialDefs.HarvestZone[node:GetAttribute("TreeModel")]) or "?"
                print(("[MaterialService] TreeRespawnRetry zone=%s tree=%s attempts=%d secs=%.1f"):format(z, tostring(node:GetAttribute("TreeModel")), attempts, os.clock() - t0))
            end
            return
        end
        folder:SetAttribute("TreeRespawnRetryCount", (folder:GetAttribute("TreeRespawnRetryCount") or 0) + 1)
        task.delay(RESPAWN_RETRY_EVERY, attempt)
    end
    attempt()
end

-- กด E ที่ต้น (ใครก็กดได้): ต้นหาย → ของดรอปตกพื้นรอบโคน (ยังไม่เข้ากระเป๋า) → ต้นเกิดใหม่ตำแหน่งสุ่ม
local function harvest(node, player)
    local matId = node:GetAttribute("MaterialId")
    local def = MaterialDefs.Get(matId); if not def then return end
    local bpos = node:GetAttribute("BasePos")
    local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
    if not hrp or (bpos and (hrp.Position - bpos).Magnitude > HARVEST_MAX_DIST) then return end

    local grade    = node:GetAttribute("Grade") or 1
    local isFlat   = node:GetAttribute("PadFlat")
    local ptCF     = node:GetAttribute("PtCF")
    local ptSize   = node:GetAttribute("PtSize")
    local plotName = node:GetAttribute("PlotName")
    local _, top = worldAABB(node)
    node:Destroy()

    if bpos then
        -- 🍬 craft v3: สุ่ม "ชิ้นส่วน 1 ชิ้น" ของต้นนี้แบบโอกาสเท่ากัน แล้วดรอปชิ้นนั้น (v2 ดรอป id เดียวต่อต้น)
        local treeModel = node:GetAttribute("TreeModel") or def.model
        local pieces = treeModel and MaterialDefs.TreePieces and MaterialDefs.TreePieces[treeModel]
        local pieceId = (pieces and #pieces > 0) and pieces[math.random(1, #pieces)] or matId
        local pieceDef = MaterialDefs.Get(pieceId) or def
        burstParticle(bpos + Vector3.new(0, 2, 0), pieceDef.color)
        spawnDrop(pieceId, bpos, (bpos.Y + top.Y) / 2)   -- ผลหลุดจากกลางต้น
    end

    -- 📘 Blueprint (M4 §3.4 · Inventory v2 S3): ทอยใบโซนของต้นนี้หลัง server ยืนยันเก็บต้นสำเร็จ · ได้ใบ = เรียนทันที (LearnBlueprint) ไม่เข้ากระเป๋า · bpRng แยก (ไม่แตะ math.random ของชิ้นดรอป) · DropChance อ่านสดทุกครั้ง · ไม่ yield
    do
        local bpTree = node:GetAttribute("TreeModel") or def.model
        local tdef = bpTree and MaterialDefs.TreeByModel and MaterialDefs.TreeByModel[bpTree]
        local bpId = tdef and BlueprintDefs.ForZone(tdef.zone)   -- ผ่าน ZoneKey เท่านั้น → "bp_zone_"..key
        MaterialService._rollBlueprint(player, bpId, bpTree)   -- gate HasLearned/DropIfLearned → ทอย DropChance → LearnBlueprint (เงื่อนไขเดิมทุกตัว)
    end

    -- respawn: สุ่ม "ตำแหน่งใหม่" ในจุดเดิม (ไม่ซ้ำที่เดิม) + ชนิดตรงประเภทจุด · ลงไม่ได้ = retry จนลง (TR-1 respawnWithRetry)
    if ptCF and ptSize then
        task.delay(Config.MaterialRespawn or 8, respawnWithRetry, ptCF, ptSize, grade, isFlat, plotName)
    end
end

function MaterialService.PushInventory(player)
    local profile = DataService.Get(player); if not profile then return end
    SyncInventory:FireClient(player, profile.Inventory)
end

-- 🔁 ย้ายวัตถุดิบชุดเทสเก่า (test1-4) → ชุดขนม · key เก่าถูกลบ · ไม่ clamp (Inventory v2 grandfather: ห้ามลบของ) (ทำซ้ำได้ ไม่มีผลถ้าไม่มี key เก่า)
-- ⚠️ ชุดเทสที่เคยใช้จริงมีแค่ test1-4 (แครอต/ดอกไม้/ต้นไม้เล็ก/ต้นไม้ใหญ่ — ยืนยันจาก audit 2026-09-10)
--    `mint` เป็นวัตถุดิบตัวที่ 5 ที่มาพร้อมชุดขนม **ไม่เคยมี id เทสของตัวเอง** — ใส่ test5 ไว้เผื่อโปรไฟล์เก่าที่อาจหลุดมา
--    (idempotent — โปรไฟล์ที่ไม่มี key นั้นก็ไม่เกิดอะไรขึ้น จึงใส่ไว้ได้โดยไม่มีความเสี่ยง)
-- 🍬 craft v3 (2026-09-26 · CEO): id ชุดขนม 5 ตัวของ craft v2 ถูกแทนด้วย "ชื่อชิ้นส่วน" 15 ชื่อ ⇒ ย้ายไป "ชิ้นหลัก" ของต้นนั้น ของเก่าผู้เล่นจึงไม่หาย
--    test1-5 ชี้ตรงไปชิ้นหลักในตารางเดียวกันนี้ (ไม่ต้องย้าย 2 ทอด — migrateLegacy วนครั้งเดียว ลำดับ pairs ไม่แน่นอน)
local LEGACY_IDS = {
    test1 = "MacaronPink", test2 = "CottonCandyFruits", test3 = "CandyStick", test4 = "OrangeCake", test5 = "IceCreamMint",
    macaron = "MacaronPink", cottoncandy = "CottonCandyFruits", candy = "CandyStick", mint = "IceCreamMint", orangecake = "OrangeCake",
}
local function migrateLegacy(profile)
    local inv = profile and profile.Inventory; if not inv then return end
    for old, new in pairs(LEGACY_IDS) do
        local n = inv[old]
        if n ~= nil then
            if not MaterialDefs.Get(new) then
                -- id ปลายทางหายไปจาก MaterialDefs (โดนเปลี่ยนชื่อ?) — ไม่ย้าย ไม่ลบ ของผู้เล่นคงไว้ แล้วแจ้งให้เห็น
                warn(("[MaterialService] migrateLegacy: ไม่รู้จัก id ปลายทาง '%s' (จาก '%s') — ข้ามไว้ ไม่แตะของในคลังผู้เล่น"):format(tostring(new), tostring(old)))
            else
                inv[old] = nil
                if n > 0 then inv[new] = (inv[new] or 0) + n end
            end
        end
    end
end

function MaterialService.OnPlayerReady(player, profile)
    migrateLegacy(profile)   -- ก่อน ToolService.OnPlayerReady (Main เรียกตามลำดับ) ⇒ hotbar เห็น id ใหม่เลย
    MaterialService.PushInventory(player)
end

local function onTriggered(prompt, player)
    if player:GetAttribute("ModalOpen") then return end -- TAG-6-FIX7: no world action while a window is open
    if prompt.Name == "HarvestPrompt" then
        local node = prompt.Parent
        while node and node.Parent ~= nodesFolder do node = node.Parent end
        if node then harvest(node, player) end
    elseif prompt.Name == "PickupPrompt" then
        local drop = prompt.Parent
        while drop and drop.Parent ~= dropsFolder do drop = drop.Parent end
        if drop then pickup(drop, player) end
    end
end

-- 📦 รวม "รากที่ใช้ค้นเทมเพลต" ของกลุ่มหนึ่ง = ทุก zone ลูกใต้ Workspace.<MATERIAL_ROOT>.<groupName>
--    + fallback โฟลเดอร์ชื่อเดิมที่เป็นลูกตรงของ Workspace (เผื่อเพลสไหนยังไม่ได้ย้าย) · stash = สิ่งที่ต้องซ่อนเข้า ServerStorage ตอนเล่น
local function collectSources(groupName, legacyName)
    local src = { roots = {}, stash = {} }
    local hub = workspace:FindFirstChild(MATERIAL_ROOT)
    local group = hub and hub:FindFirstChild(groupName)
    if group then
        for _, zone in ipairs(group:GetChildren()) do src.roots[#src.roots + 1] = zone end
        src.stash[#src.stash + 1] = group
    end
    local legacy = legacyName and workspace:FindFirstChild(legacyName)
    if legacy then
        src.roots[#src.roots + 1] = legacy
        src.stash[#src.stash + 1] = legacy
    end
    return src
end

-- หาโมเดล/ชิ้นส่วนชื่อ name ในรากใดก็ได้ (recursive — โครงในแต่ละ zone ไม่เหมือนกัน) · ไม่เจอที่ไหนเลยคืน nil
local function findSource(src, name)
    if not name then return nil end
    for _, root in ipairs(src.roots) do
        local hit = root:FindFirstChild(name, true)
        if hit then return hit end
    end
    return nil
end

function MaterialService.Init()
    -- DL-5d: client pull for the inventory snapshot (same pattern as RequestEquipSync, EUI5-FIX2).
    -- Each client controller fires it once after its own SyncInventory handler is connected, so a join push
    -- that arrived before the UI was ready is sent again. Pulls inside the cooldown get ONE trailing push
    -- instead of being dropped (3 controllers fire within the same second at join).
    local reqInvSync = SyncInventory.Parent:FindFirstChild("RequestInventorySync")
    if not reqInvSync then
        reqInvSync = Instance.new("RemoteEvent")
        reqInvSync.Name = "RequestInventorySync"
        reqInvSync.Parent = SyncInventory.Parent
    end
    local invSyncPending = {}   -- [userId] = true while a trailing push is scheduled
    reqInvSync.OnServerEvent:Connect(function(plr)
        if RateLimit.check(plr, "InvSync", RateLimit.Sync) then
            MaterialService.PushInventory(plr)
            return
        end
        local uid = plr.UserId
        if invSyncPending[uid] then return end
        invSyncPending[uid] = true
        task.delay(RateLimit.Sync, function()
            invSyncPending[uid] = nil
            if plr.Parent then
                RateLimit.stamp(plr, "InvSync")
                MaterialService.PushInventory(plr)
            end
        end)
    end)

    -- 1) เตรียม template: ต้น (workspace."Hotel Material"."Base Drop"/<zone> · fallback workspace."Drop material") → ServerStorage.HarvestModels
    --                     ชิ้นผลที่ดรอป (workspace."Hotel Material"."Item Drop"/<zone> · fallback workspace."Item drop material") → ReplicatedStorage.MaterialModels[id] (ไอคอน/ของในมือ/ชิ้นที่ลอย)
    local old = SS:FindFirstChild("HarvestModels"); if old then old:Destroy() end
    harvestTemplates = Instance.new("Folder"); harvestTemplates.Name = "HarvestModels"; harvestTemplates.Parent = SS

    local iconOld = RS:FindFirstChild("MaterialModels"); if iconOld then iconOld:Destroy() end
    local iconF = Instance.new("Folder"); iconF.Name = "MaterialModels"; iconF.Parent = RS
    local dropOld = SS:FindFirstChild("ItemDropModels"); if dropOld then dropOld:Destroy() end
    dropTemplates = Instance.new("Folder"); dropTemplates.Name = "ItemDropModels"; dropTemplates.Parent = SS
    local treeSrc = collectSources(BASE_DROP_GROUP, MaterialDefs.HarvestFolder)
    local dropSrc = collectSources(ITEM_DROP_GROUP, MaterialDefs.DropFolder)
    -- 🌳 ต้น 5 ชนิด (ตัวที่ spawn บนลาน) — 1 ต้น 1 เทมเพลต (เดิมวน List ซึ่งตอนนี้มี 15 แถว จะ clone ต้นซ้ำ)
    local knownTree = {}
    for _, t in ipairs(MaterialDefs.Trees) do
        knownTree[t.model] = true
        local m = findSource(treeSrc, t.model)
        if m then m:Clone().Parent = harvestTemplates
        else warn(("[MaterialService] ไม่พบต้น %s ใน workspace.%s.%s/<zone> (fallback workspace.%s ก็ไม่เจอ)"):format(t.model, MATERIAL_ROOT, BASE_DROP_GROUP, MaterialDefs.HarvestFolder)) end
    end
    -- ℹ️ โมเดลใน zone ที่ยังไม่มี item def (Bone/Duck/Cosmic zone ฯลฯ) = เรื่องปกติของโซนที่ยังไม่ทำ def ⇒ แค่ print ไม่ warn และไม่หยุดทำงาน
    local noDef = {}
    for _, root in ipairs(treeSrc.roots) do
        for _, m in ipairs(root:GetChildren()) do
            if not knownTree[m.Name] then noDef[#noDef + 1] = root.Name .. "/" .. m.Name end
        end
    end
    if #noDef > 0 then
        print(("[MaterialService] ℹ️ ข้ามโมเดลที่ยังไม่มี item def %d ชิ้น (ปกติ ไม่ใช่ error): %s"):format(#noDef, table.concat(noDef, ", ")))
    end
    -- 🍬 craft v3: 1 id = 1 ชิ้นส่วน ⇒ เทมเพลตของดรอป "แบนชั้นเดียว" ชื่อ = id (ไม่ใช่โฟลเดอร์รวม 2-3 แบบแบบ v2)
    --    หาชิ้นใน ItemDrop_<ต้น> ก่อน (ชุดที่ CEO จัดไว้) → ไม่เจอค่อยหยิบจากโมเดลต้นตรงๆ (ชื่อลูกตรงกันทุกชิ้น) · clone เท่านั้น ต้นฉบับไม่ถูกแก้
    for _, d in ipairs(MaterialDefs.List) do
        local folder = findSource(dropSrc, d.itemDrop)
        local treeModel = findSource(treeSrc, d.model)
        local piece = (folder and folder:FindFirstChild(d.id)) or (treeModel and treeModel:FindFirstChild(d.id))
        if piece and (piece:IsA("BasePart") or piece:IsA("Model")) then
            local tmpl = piece:Clone(); tmpl.Name = d.id; tmpl.Parent = dropTemplates
            local ic = piece:Clone(); ic.Name = d.icon        -- ไอคอน/ของในมือ/ชิ้นที่ลอยเข้าตัว (icon = id)
            if ic:IsA("BasePart") then ic.Anchored = false; ic.CanCollide = false end
            for _, p in ipairs(ic:GetDescendants()) do if p:IsA("BasePart") then p.Anchored = false; p.CanCollide = false end end
            if ic:IsA("Model") and not ic.PrimaryPart then ic.PrimaryPart = ic:FindFirstChildWhichIsA("BasePart", true) end
            ic.Parent = iconF
        else
            warn(("[MaterialService] ไม่พบชิ้นส่วน '%s' ทั้งใน %s และในโมเดลต้น %s — ไอเทมนี้จะไม่มีของดรอป/ไอคอน"):format(tostring(d.id), tostring(d.itemDrop), tostring(d.model)))
        end
    end
    -- ซ่อนโฟลเดอร์ต้นฉบับจากโลกตอนเล่น — ⚠️ "ย้าย" เข้า ServerStorage ไม่ใช่ :Destroy() (2026-09-18)
    --    ของเดิมใช้ :Destroy() ซึ่งปลอดภัยเฉพาะตอน Play (คนละ datamodel) แต่ถ้ามีใครเผลอรัน Init นี้ในโหมด Edit
    --    โมเดลต้นฉบับของเจ้าของจะถูกลบถาวร · ย้ายแทน = ผลตอนเล่นเหมือนเดิมทุกอย่าง (ServerStorage ไม่ replicate ให้ client
    --    และ template ถูก clone ไปหมดแล้วก่อนถึงบรรทัดนี้) แต่ของต้นฉบับยังอยู่ ลากกลับเข้า Workspace ได้
    local toStash = {}
    for _, inst in ipairs(treeSrc.stash) do toStash[#toStash + 1] = inst end
    for _, inst in ipairs(dropSrc.stash) do toStash[#toStash + 1] = inst end
    if #toStash > 0 then
        local stash = SS:FindFirstChild(SRC_STASH_NAME)
        if not stash then
            stash = Instance.new("Folder"); stash.Name = SRC_STASH_NAME; stash.Parent = SS
        end
        for _, inst in ipairs(toStash) do inst.Parent = stash end
    end

    -- 2) โฟลเดอร์เก็บ node
    local existing = workspace:FindFirstChild("ResourceNodes"); if existing then existing:Destroy() end
    nodesFolder = Instance.new("Folder"); nodesFolder.Name = "ResourceNodes"; nodesFolder.Parent = workspace
    local oldDrops = workspace:FindFirstChild("MaterialDrops"); if oldDrops then oldDrops:Destroy() end
    dropsFolder = Instance.new("Folder"); dropsFolder.Name = "MaterialDrops"; dropsFolder.Parent = workspace

    local areaPer = Config.HarvestAreaPerItem or 500
    local flatMax = Config.HarvestFlatMaxAngle or 10

    -- รัศมี footprint + slopePool (module — respawn ใช้ด้วย)
    harvestRadius = {}
    for _, mnm in ipairs(MaterialDefs.HarvestModels) do
        local t = harvestTemplates:FindFirstChild(mnm)
        if t then local a, b = worldAABB(t); harvestRadius[mnm] = math.max(b.X - a.X, b.Z - a.Z) / 2 end
    end
    slopePool = {}
    for _, mnm in ipairs(MaterialDefs.HarvestModels) do
        if not (MaterialDefs.HarvestFlatOnly and MaterialDefs.HarvestFlatOnly[mnm]) then slopePool[#slopePool+1] = mnm end
    end

    spawnRP = RaycastParams.new()
    spawnRP.FilterType = Enum.RaycastFilterType.Exclude
    spawnRP.FilterDescendantsInstances = { nodesFolder }

    -- 3) ลานดรอป "ลานกลางลานเดียว" (2026-09-26 · CEO สั่งตัดลานต่อแปลงออกหมด)
    --    ชี้ตรงไป Workspace.<DROP_ZONE_NAME> — ไม่วน workspace.Plots ไม่อ่านลานประจำแปลง ไม่อ่าน ObjectValue "DropPadRef" อีกแล้ว
    --    ⚠️ ไม่ตั้ง CanQuery=false เหมือน marker เก่า — ลานนี้เป็น "พื้นจริง" ต้องให้ raycast ชนผิวบน ไม่งั้น harvestable จะจมลงแท่น
    if #MaterialDefs.HarvestModels > 0 and #harvestTemplates:GetChildren() == 0 then
        warn("[MaterialService] ไม่พบต้นวัตถุดิบใน workspace.\"" .. MATERIAL_ROOT .. "\".\"" .. BASE_DROP_GROUP .. "\"/<zone> — จะไม่มีวัตถุดิบเกิด")
    end
    local dropGrade = Config.HarvestPlotGrade or 1
    local padMax = Config.HarvestMaxPerPlot or 8
    local pad = workspace:FindFirstChild(DROP_ZONE_NAME)
    if pad and pad:IsA("BasePart") then
        pad.Anchored = true   -- แผ่น 200×200 CanCollide: ไม่ล็อกจะร่วงทันทีที่ Play (PlotService ล็อกให้อยู่แล้ว — ย้ำกันลำดับ Init สลับ)
        local isFlat = math.deg(math.acos(math.clamp(pad.CFrame.UpVector:Dot(Vector3.new(0,1,0)), -1, 1))) < flatMax
        local n = math.clamp(math.floor((pad.Size.X * pad.Size.Z) / areaPer + 0.5), 1, padMax)
        local nodeCount = 0
        -- 🌱 (12 ต.ค. 2026 · Bone Zone เกิด 0/7) ลานจุได้แค่ ~25–31 ต้น (ระยะห่าง 8 + รัศมีจริง) โซนต้นใหญ่จึงแพ้การสุ่มจนได้ 0 ⇒ ลงโซนละ 1 ต้นตอนลานยังว่าง ที่เหลือสุ่ม uniform ตาม dl-027 เหมือนเดิม
        for _, z in ipairs(MaterialDefs.Zones) do
            local zp = zonePool(z, isFlat)
            if #zp > 0 and trySpawnAt(pad.CFrame, pad.Size, dropGrade, isFlat, nil, zp) then nodeCount += 1 end
        end
        for _ = 1, n do
            if trySpawnAt(pad.CFrame, pad.Size, dropGrade, isFlat, nil) then nodeCount += 1 end
        end
        print(("[MaterialService] ลานดรอปกลาง \"%s\" %dx%d · ตั้งเป้า %d ชิ้น · เกิด harvestable %d ชิ้น"):format(pad.Name, math.floor(pad.Size.X), math.floor(pad.Size.Z), n, nodeCount))
        -- 🌱 CEO 6 ต.ค. รอบ 4 (G2): เตือนเมื่อโซนใดได้ harvestable 0 ชิ้นหลังจบ spawn — log อย่างเดียว ไม่เปลี่ยนพฤติกรรม (เป้าต่อโซน = n / จำนวนโซน)
        do
            local zoneN, zoneList = {}, {}
            for _, m in ipairs(MaterialDefs.HarvestModels) do
                local z = (MaterialDefs.HarvestZone and MaterialDefs.HarvestZone[m]) or "?"
                if zoneN[z] == nil then zoneN[z] = 0; zoneList[#zoneList + 1] = z end
            end
            for _, node in ipairs(nodesFolder:GetChildren()) do
                local z = (MaterialDefs.HarvestZone and MaterialDefs.HarvestZone[node:GetAttribute("TreeModel")]) or "?"
                zoneN[z] = (zoneN[z] or 0) + 1
            end
            for _, z in ipairs(zoneList) do
                if zoneN[z] == 0 then warn(("[MaterialService] โซน %s เกิด 0 ชิ้น (เป้า %d)"):format(z, math.floor(n / #zoneList + 0.5))) end
            end
        end
    else
        warn(("[MaterialService] ไม่พบลานดรอปกลาง Part \"%s\" ใต้ Workspace (วัตถุดิบจะไม่เกิดเลย)"):format(DROP_ZONE_NAME))
    end

    PPS.PromptTriggered:Connect(onTriggered)
    game:BindToClose(function() shuttingDown = true end)   -- TR-1: retry respawn หยุดตอนเซิร์ฟเวอร์ปิด
end

return MaterialService
