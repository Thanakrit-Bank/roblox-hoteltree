-- ระบบเก็บเกี่ยววัตถุดิบ: สุ่ม harvestable บนลานดรอปของแต่ละแปลง → กด E ที่ต้น → ต้นหาย + ของดรอปตกพื้น → เก็บของดรอป → คลัง · ต้น respawn (สุ่มตำแหน่งใหม่)
-- 🍬 craft v2 (2026-09-13): ต้นจาก workspace."Drop material" · ของดรอป = ลูก 2–3 แบบใน "Item drop material".ItemDrop_* (ดู MaterialDefs)
--    ใครก็กดต้น/เก็บของดรอปได้ (ไม่ผูกเจ้าของลาน) + server เช็คระยะ · ของดรอป 1 ชิ้น = วัตถุดิบสุ่ม Config.MaterialDropAmount
--    ของดรอปหายเองใน Config.MaterialDropLifetime วิ · กระเป๋าเต็ม → ของยังอยู่บนพื้น + แจ้งผู้เล่น · ชิ้นผลลอยเข้าตัว (TweenService)
-- 🌾 จุดดรอป (2026-09-18 · แบบ ข) = Part **`โซนทดสอบไอเทมดรอปทั้งหมด`** ใต้ Workspace — "ลานกลางโซนเดียว" ที่ Plot1-8 ใช้ร่วมกัน
--    resolve 3 ชั้นต่อแปลง: ลานประจำแปลง (ของเดิม ถ้ามี) → ObjectValue "DropPadRef" ที่ PlotService ผูกไว้ → Part กลางใต้ Workspace
--    (โฟลเดอร์เก่า "ดรอปของเกรด N" ใน workspace **เลิกใช้แล้ว** — โค้ดที่อ่านโฟลเดอร์นั้นถูกลบออกหมดแล้ว 2026-08-23 · ตัวโฟลเดอร์ยังอยู่ในไฟล์)
local DROP_PAD_NAME  = "จุดทดสอบดรอปวัตถุดิบ"      -- ลานประจำแปลงแบบเดิม (ยังรองรับถ้ามีคนวางไว้)
local DROP_PAD_REF   = "DropPadRef"                 -- ObjectValue ในแปลง ชี้ไปลานที่แปลงนั้นใช้จริง
local DROP_ZONE_NAME = "โซนทดสอบไอเทมดรอปทั้งหมด"   -- ลานกลางร่วม (fallback สุดท้าย หาตรงใต้ Workspace)
local SRC_STASH_NAME = "_HarvestSources_Runtime"    -- ที่พักโฟลเดอร์ต้นฉบับตอนรัน (ใน ServerStorage) — ดูหมายเหตุที่ Init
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

local Notify         = RS.Remotes.Notify
local SyncInventory  = RS.Remotes.SyncInventory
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
local function flyDrop(matId, fromPos, hrp)
    local folder = RS:FindFirstChild("MaterialModels")
    local src = folder and folder:FindFirstChild(matId)
    if not (src and src:IsA("BasePart")) then return end
    local p = src:Clone()
    p.Anchored = true; p.CanCollide = false; p.CanQuery = false; p.CanTouch = false
    p.Size = p.Size * (DROP_SIZE / math.max(p.Size.X, p.Size.Y, p.Size.Z))
    p.CFrame = CFrame.new(fromPos)
    p.Parent = workspace
    Debris:AddItem(p, 2)   -- กันค้างถ้า tween ถูกตัดกลางทาง
    local up = TweenService:Create(p, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
        { CFrame = CFrame.new(fromPos + Vector3.new(0, 3, 0)) * CFrame.Angles(0, math.pi, 0) })
    up.Completed:Connect(function()
        if not (p.Parent and hrp.Parent) then p:Destroy(); return end
        local fly = TweenService:Create(p, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
            { CFrame = hrp.CFrame, Size = p.Size * 0.3 })
        fly.Completed:Connect(function() p:Destroy() end)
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

-- สุ่มชนิดแบบถ่วงน้ำหนัก: ต้นไม้ (flat-only) รวม treeShare, ที่เหลือ (1-treeShare)
local function pickHarvest(pool, treeShare)
    local trees, others = {}, {}
    for _, m in ipairs(pool) do
        if MaterialDefs.HarvestFlatOnly and MaterialDefs.HarvestFlatOnly[m] then trees[#trees+1] = m else others[#others+1] = m end
    end
    if #trees == 0 then return others[math.random(1, #others)] end
    if #others == 0 then return trees[math.random(1, #trees)] end
    if math.random() < treeShare then return trees[math.random(1, #trees)] else return others[math.random(1, #others)] end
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

    node:SetAttribute("MaterialId", matId)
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
    prompt.MaxActivationDistance = 14
    prompt.HoldDuration = 0.3
    prompt.ActionText = "Harvest"
    prompt.ObjectText = def and def.name or "Material"
    prompt.KeyboardKeyCode = Enum.KeyCode.E
    prompt.Parent = holder

    node.Parent = nodesFolder
    return node
end

-- หาตำแหน่งในพื้นที่ของจุด (raycast พื้น + เว้นระยะจาก node ที่มีอยู่จริง) แล้ววาง 1 ชิ้น · คืน node/nil
local function trySpawnAt(ptCF, ptSize, grade, isFlat, plotName)
    local pool = isFlat and MaterialDefs.HarvestModels or slopePool
    if #pool == 0 then return nil end
    local gap = Config.HarvestMinSpacing or 3
    local treeShare = Config.HarvestTreeShare or 0.8
    for _ = 1, 14 do
        local ox = (math.random() - 0.5) * ptSize.X * 0.7
        local oz = (math.random() - 0.5) * ptSize.Z * 0.7
        local top = ptCF * CFrame.new(ox, ptSize.Y/2 + 2, oz)
        local hit = workspace:Raycast(top.Position, Vector3.new(0, -150, 0), spawnRP)
        if hit then
            local gpos = hit.Position
            local mnm = pickHarvest(pool, treeShare)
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

-- ของดรอป 1 ชิ้น: สุ่มแบบจาก ItemDropModels[matId] → เด้งจากกลางต้นลงพื้นรอบโคน (tween) · หายเองเมื่อครบ MaterialDropLifetime
local function spawnDrop(matId, basePos, fromY)
    local set = dropTemplates and dropTemplates:FindFirstChild(matId)
    local variants = set and set:GetChildren() or {}
    if #variants == 0 or not (dropsFolder and dropsFolder.Parent) then return end

    local drop = Instance.new("Model")
    drop.Name = "Drop_" .. matId
    local body = variants[math.random(1, #variants)]:Clone()
    body.Parent = drop
    local parts = body:IsA("BasePart") and { body } or {}
    for _, p in ipairs(body:GetDescendants()) do
        if p:IsA("BasePart") then parts[#parts+1] = p end
    end
    if #parts == 0 then drop:Destroy(); return end
    for _, p in ipairs(parts) do
        p.Anchored = true; p.CanCollide = false; p.CanTouch = false; p.CanQuery = false   -- ไม่ขวาง raycast ตอน spawn ต้น
    end
    drop.PrimaryPart = parts[1]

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

    local range = Config.MaterialDropAmount or { 1, 5 }
    local lifetime = Config.MaterialDropLifetime or 60
    drop:SetAttribute("MaterialId", matId)
    drop:SetAttribute("Amount", math.random(range[1], range[2]))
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

    -- 🎒 เพดานต่อชนิดมาจากระดับกระเป๋า (Config.BagLevels)
    local ShopService = require(script.Parent.ShopService)
    local cap = ShopService.StackCap(profile)
    local cur = profile.Inventory[matId] or 0
    if cur >= cap then
        Notify:FireClient(player, string.format("%s storage full (%d) — upgrade your bag", def.name, cap))
        return   -- กระเป๋าเต็ม — ของยังอยู่บนพื้น
    end
    -- 🪓 โบนัสเครื่องมือที่ถืออยู่ตอนเก็บ (จอบ = พื้นดิน · ขวาน = ผลไม้บนต้น)
    local amount = drop:GetAttribute("Amount") or 1
    local mult = ShopService.HarvestMultiplier(player, matId)
    local space = cap - cur   -- ที่ว่างในกระเป๋า — อย่างน้อย 1 เสมอ (ผ่านเช็ค cur >= cap มาแล้ว)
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
        Notify:FireClient(player, string.format("Collected %s +%d — bag full (%d), %d left on the ground", def.name, add, cap, left))
    else
        drop:Destroy()
        burstParticle(pos, def.color)
        flyDrop(matId, pos, hrp)
        Notify:FireClient(player, string.format("Collected %s +%d", def.name, add))
    end
    MaterialService.PushInventory(player)
    ToolService.Refresh(player)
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
        burstParticle(bpos + Vector3.new(0, 2, 0), def.color)
        spawnDrop(matId, bpos, (bpos.Y + top.Y) / 2)   -- ผลหลุดจากกลางต้น
    end

    -- respawn: สุ่ม "ตำแหน่งใหม่" ในจุดเดิม (ไม่ซ้ำที่เดิม) + ชนิดตรงประเภทจุด
    task.delay(Config.MaterialRespawn or 8, function()
        if ptCF and ptSize then trySpawnAt(ptCF, ptSize, grade, isFlat, plotName) end
    end)
end

function MaterialService.PushInventory(player)
    local profile = DataService.Get(player); if not profile then return end
    SyncInventory:FireClient(player, profile.Inventory)
end

-- 🔁 ย้ายวัตถุดิบชุดเทสเก่า (test1-4) → ชุดขนม · key เก่าถูกลบ · ไม่เกินเพดานกระเป๋า (ทำซ้ำได้ ไม่มีผลถ้าไม่มี key เก่า)
-- ⚠️ ชุดเทสที่เคยใช้จริงมีแค่ test1-4 (แครอต/ดอกไม้/ต้นไม้เล็ก/ต้นไม้ใหญ่ — ยืนยันจาก audit 2026-09-10)
--    `mint` เป็นวัตถุดิบตัวที่ 5 ที่มาพร้อมชุดขนม **ไม่เคยมี id เทสของตัวเอง** — ใส่ test5 ไว้เผื่อโปรไฟล์เก่าที่อาจหลุดมา
--    (idempotent — โปรไฟล์ที่ไม่มี key นั้นก็ไม่เกิดอะไรขึ้น จึงใส่ไว้ได้โดยไม่มีความเสี่ยง)
local LEGACY_IDS = { test1 = "macaron", test2 = "cottoncandy", test3 = "candy", test4 = "orangecake", test5 = "mint" }
local function migrateLegacy(profile)
    local inv = profile and profile.Inventory; if not inv then return end
    local cap
    for old, new in pairs(LEGACY_IDS) do
        local n = inv[old]
        if n ~= nil then
            if not MaterialDefs.Get(new) then
                -- id ปลายทางหายไปจาก MaterialDefs (โดนเปลี่ยนชื่อ?) — ไม่ย้าย ไม่ลบ ของผู้เล่นคงไว้ แล้วแจ้งให้เห็น
                warn(("[MaterialService] migrateLegacy: ไม่รู้จัก id ปลายทาง '%s' (จาก '%s') — ข้ามไว้ ไม่แตะของในคลังผู้เล่น"):format(tostring(new), tostring(old)))
            else
                cap = cap or require(script.Parent.ShopService).StackCap(profile)
                inv[old] = nil
                if n > 0 then inv[new] = math.min((inv[new] or 0) + n, cap) end
            end
        end
    end
end

function MaterialService.OnPlayerReady(player, profile)
    migrateLegacy(profile)   -- ก่อน ToolService.OnPlayerReady (Main เรียกตามลำดับ) ⇒ hotbar เห็น id ใหม่เลย
    MaterialService.PushInventory(player)
end

local function onTriggered(prompt, player)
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

function MaterialService.Init()
    -- 1) เตรียม template: ต้น (workspace."Drop material") → ServerStorage.HarvestModels
    --                     ชิ้นผลที่ดรอป (workspace."Item drop material") → ReplicatedStorage.MaterialModels[id] (ไอคอน/ของในมือ/ชิ้นที่ลอย)
    local old = SS:FindFirstChild("HarvestModels"); if old then old:Destroy() end
    harvestTemplates = Instance.new("Folder"); harvestTemplates.Name = "HarvestModels"; harvestTemplates.Parent = SS

    local iconOld = RS:FindFirstChild("MaterialModels"); if iconOld then iconOld:Destroy() end
    local iconF = Instance.new("Folder"); iconF.Name = "MaterialModels"; iconF.Parent = RS
    local dropOld = SS:FindFirstChild("ItemDropModels"); if dropOld then dropOld:Destroy() end
    dropTemplates = Instance.new("Folder"); dropTemplates.Name = "ItemDropModels"; dropTemplates.Parent = SS
    local treeSrc = workspace:FindFirstChild(MaterialDefs.HarvestFolder)
    local dropSrc = workspace:FindFirstChild(MaterialDefs.DropFolder)
    for _, d in ipairs(MaterialDefs.List) do
        local m = treeSrc and treeSrc:FindFirstChild(d.model, true)
        if m then m:Clone().Parent = harvestTemplates
        else warn(("[MaterialService] ไม่พบต้น %s ใน workspace.%s"):format(d.model, MaterialDefs.HarvestFolder)) end
        local folder = dropSrc and dropSrc:FindFirstChild(d.itemDrop, true)
        local piece = folder and folder:FindFirstChild(d.dropPart, true)
        if piece and piece:IsA("BasePart") then
            local c = piece:Clone(); c.Name = d.icon; c.Anchored = false; c.CanCollide = false; c.Parent = iconF
        else warn(("[MaterialService] ไม่พบชิ้นดรอป %s.%s"):format(d.itemDrop, d.dropPart)) end
        -- 🍬 แบบของดรอปบนพื้น = ลูกทุกตัวในโฟลเดอร์ ItemDrop_* (clone เท่านั้น — ต้นฉบับไม่ถูกแก้)
        local set = Instance.new("Folder"); set.Name = d.id; set.Parent = dropTemplates
        for _, v in ipairs(folder and folder:GetChildren() or {}) do
            if v:IsA("BasePart") or v:IsA("Model") then v:Clone().Parent = set end
        end
        if #set:GetChildren() == 0 then warn(("[MaterialService] ไม่พบแบบของดรอปใน %s"):format(d.itemDrop)) end
    end
    -- ซ่อนโฟลเดอร์ต้นฉบับจากโลกตอนเล่น — ⚠️ "ย้าย" เข้า ServerStorage ไม่ใช่ :Destroy() (2026-09-18)
    --    ของเดิมใช้ :Destroy() ซึ่งปลอดภัยเฉพาะตอน Play (คนละ datamodel) แต่ถ้ามีใครเผลอรัน Init นี้ในโหมด Edit
    --    โมเดลต้นฉบับของเจ้าของจะถูกลบถาวร · ย้ายแทน = ผลตอนเล่นเหมือนเดิมทุกอย่าง (ServerStorage ไม่ replicate ให้ client
    --    และ template ถูก clone ไปหมดแล้วก่อนถึงบรรทัดนี้) แต่ของต้นฉบับยังอยู่ ลากกลับเข้า Workspace ได้
    if treeSrc or dropSrc then
        local stash = SS:FindFirstChild(SRC_STASH_NAME)
        if not stash then
            stash = Instance.new("Folder"); stash.Name = SRC_STASH_NAME; stash.Parent = SS
        end
        if treeSrc then treeSrc.Parent = stash end
        if dropSrc then dropSrc.Parent = stash end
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

    -- 3) ลานดรอปของแต่ละแปลง — แบบ ข: ทุกแปลง resolve ไปที่ลานกลาง Part เดียวกัน (PlotService ผูก DropPadRef ไว้ตอน Init — รันก่อน MaterialService เสมอ)
    --    ⚠️ ไม่ตั้ง CanQuery=false เหมือน marker เก่า — ลานนี้เป็น "พื้นจริง" ต้องให้ raycast ชนผิวบน ไม่งั้น harvestable จะจมลงแท่น
    if #MaterialDefs.HarvestModels > 0 and #harvestTemplates:GetChildren() == 0 then
        warn("[MaterialService] ไม่พบต้นวัตถุดิบใน workspace.\"" .. MaterialDefs.HarvestFolder .. "\" — จะไม่มีวัตถุดิบเกิด")
    end
    local dropGrade = Config.HarvestPlotGrade or 1
    local plotMax = Config.HarvestMaxPerPlot or 8
    local plots = workspace:FindFirstChild("Plots")
    local sharedPad = workspace:FindFirstChild(DROP_ZONE_NAME)   -- แบบ ข: ลานกลางร่วมทุกแปลง
    local padCount, padsUsed, nodeCount = 0, 0, 0
    local spawned = {}   -- ลานที่ spawn ไปแล้ว — ลานร่วมต้องเกิดของชุดเดียว ไม่ใช่วนซ้ำ 8 รอบทับที่เดิม
    if plots then
        for _, plot in ipairs(plots:GetChildren()) do
            local ref = plot:FindFirstChild(DROP_PAD_REF)
            local pad = plot:FindFirstChild(DROP_PAD_NAME) or (ref and ref.Value) or sharedPad
            if pad and pad:IsA("BasePart") then
                padCount += 1
                if not spawned[pad] then
                    spawned[pad] = true
                    padsUsed += 1
                    local isFlat = math.deg(math.acos(math.clamp(pad.CFrame.UpVector:Dot(Vector3.new(0,1,0)), -1, 1))) < flatMax
                    local n = math.clamp(math.floor((pad.Size.X * pad.Size.Z) / areaPer + 0.5), 1, plotMax)
                    for _ = 1, n do
                        if trySpawnAt(pad.CFrame, pad.Size, dropGrade, isFlat, plot.Name) then nodeCount += 1 end
                    end
                end
            end
        end
    end
    print(("[MaterialService] ลานดรอป %d แปลง · ลานจริง %d ลาน · เกิด harvestable %d ชิ้น"):format(padCount, padsUsed, nodeCount))
    if padCount == 0 then   -- เดิมเงียบสนิท: log ขึ้น 0 แปลง แต่ไม่มี warn ให้สังเกต
        warn(("[MaterialService] ไม่พบลานดรอปสักแปลง — หา Part \"%s\" ใต้ Workspace ก็ไม่เจอ (วัตถุดิบจะไม่เกิด)"):format(DROP_ZONE_NAME))
    end

    PPS.PromptTriggered:Connect(onTriggered)
end

return MaterialService
