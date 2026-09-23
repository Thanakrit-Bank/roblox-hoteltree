-- ระบบเก็บเกี่ยววัตถุดิบ: สุ่ม harvestable บนลานดรอปของแต่ละแปลง → เก็บด้วย E → คลัง → respawn (สุ่มตำแหน่งใหม่)
-- 🌾 จุดดรอปใหม่ (2026-08-23) = Part **`จุดทดสอบดรอปวัตถุดิบ`** ที่ PlotService clone ลงทุก plot
--    (โฟลเดอร์เก่า "ดรอปของเกรด N" ใน workspace **เลิกใช้แล้ว** — โค้ดที่อ่านโฟลเดอร์นั้นถูกลบออกหมดแล้ว 2026-08-23 · ตัวโฟลเดอร์ยังอยู่ในไฟล์)
local DROP_PAD_NAME = "จุดทดสอบดรอปวัตถุดิบ"
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local SS = game:GetService("ServerStorage")
local PPS = game:GetService("ProximityPromptService")
local Debris = game:GetService("Debris")

local Config       = require(RS.Modules.Config)
local MaterialDefs = require(RS.Modules.MaterialDefs)
local DataService  = require(script.Parent.DataService)
local ToolService  = require(script.Parent.ToolService)  -- อัปเดต hotbar เมื่อเก็บวัตถุดิบ (ไม่ circular)

local Notify         = RS.Remotes.Notify
local SyncInventory  = RS.Remotes.SyncInventory

local MaterialService = {}
local nodesFolder
local harvestTemplates    -- Folder ใน ServerStorage เก็บโมเดล harvestable ต้นฉบับ
local slopePool = {}       -- ชนิดที่ spawn บนจุดเอียง/ชันได้
local harvestRadius = {}   -- รัศมี footprint ต่อชนิด
local spawnRP              -- RaycastParams (หาพื้น)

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
local function makeNode(pos, grade, modelName, isFlat, ptCF, ptSize)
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
    prompt.ActionText = "Collect"
    prompt.ObjectText = def and def.name or "Material"
    prompt.KeyboardKeyCode = Enum.KeyCode.E
    prompt.Parent = holder

    node.Parent = nodesFolder
    return node
end

-- หาตำแหน่งในพื้นที่ของจุด (raycast พื้น + เว้นระยะจาก node ที่มีอยู่จริง) แล้ววาง 1 ชิ้น · คืน node/nil
local function trySpawnAt(ptCF, ptSize, grade, isFlat)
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
            if ok then return makeNode(gpos, grade, mnm, isFlat, ptCF, ptSize) end
        end
    end
    return nil
end

local function collect(node, player)
    local matId = node:GetAttribute("MaterialId")
    local def = MaterialDefs.Get(matId); if not def then return end
    local profile = DataService.Get(player); if not profile then return end
    if not profile.Inventory then profile.Inventory = {} end

    -- 🎒 เพดานต่อชนิดมาจากระดับกระเป๋า (Config.BagLevels) — ไม่ใช่ค่าคงที่เดิมแล้ว
    local ShopService = require(script.Parent.ShopService)
    local cap = ShopService.StackCap(profile)
    local cur = profile.Inventory[matId] or 0
    if cur >= cap then
        Notify:FireClient(player, string.format("%s storage full (%d) — upgrade your bag", def.name, cap))
        return   -- คลังเต็ม — ไม่เก็บ (node คงอยู่)
    end
    -- 🪓 โบนัสเครื่องมือที่ถืออยู่ (จอบ = พื้นดิน · ขวาน = ผลไม้บนต้น)
    local amt = (def.perCollect or Config.MaterialPerCollect or 1) * ShopService.HarvestMultiplier(player, matId)
    profile.Inventory[matId] = math.min(cur + math.floor(amt), cap)

    local grade  = node:GetAttribute("Grade") or 1
    local isFlat = node:GetAttribute("PadFlat")
    local ptCF   = node:GetAttribute("PtCF")
    local ptSize = node:GetAttribute("PtSize")
    local bpos   = node:GetAttribute("BasePos")
    node:Destroy()

    if bpos then burstParticle(bpos + Vector3.new(0, 2, 0), def.color) end
    MaterialService.PushInventory(player)
    ToolService.Refresh(player)
    Notify:FireClient(player, string.format("Collected %s +%d", def.name, amt))

    -- respawn: สุ่ม "ตำแหน่งใหม่" ในจุดเดิม (ไม่ซ้ำที่เดิม) + ชนิดตรงประเภทจุด
    task.delay(Config.MaterialRespawn or 8, function()
        if ptCF and ptSize then trySpawnAt(ptCF, ptSize, grade, isFlat) end
    end)
end

function MaterialService.PushInventory(player)
    local profile = DataService.Get(player); if not profile then return end
    SyncInventory:FireClient(player, profile.Inventory)
end

function MaterialService.OnPlayerReady(player, profile)
    MaterialService.PushInventory(player)
end

local function onTriggered(prompt, player)
    if prompt.Name ~= "HarvestPrompt" then return end
    local node = prompt.Parent
    while node and node.Parent ~= nodesFolder do node = node.Parent end
    if node then collect(node, player) end
end

function MaterialService.Init()
    -- 1) เตรียม template harvestable (clone จาก workspace "เทสดรอป" → ServerStorage) + icon models → ReplicatedStorage
    local old = SS:FindFirstChild("HarvestModels"); if old then old:Destroy() end
    harvestTemplates = Instance.new("Folder"); harvestTemplates.Name = "HarvestModels"; harvestTemplates.Parent = SS

    local src = workspace:FindFirstChild("เทสดรอป")
    if src then
        for _, modelName in ipairs(MaterialDefs.HarvestModels) do
            local m = src:FindFirstChild(modelName)
            if m then local c = m:Clone(); c.Parent = harvestTemplates end
        end
        -- icon models (วัตถุดิบ...) → ReplicatedStorage.MaterialModels (สำหรับ ViewportFrame ในอนาคต)
        local iconOld = RS:FindFirstChild("MaterialModels"); if iconOld then iconOld:Destroy() end
        local iconF = Instance.new("Folder"); iconF.Name = "MaterialModels"; iconF.Parent = RS
        for _, d in ipairs(MaterialDefs.List) do
            local m = d.icon and src:FindFirstChild(d.icon)
            if m then local c = m:Clone(); c.Parent = iconF end
        end
        src:Destroy()   -- ซ่อนโฟลเดอร์เทสจากเกม (master ยังอยู่ใน edit mode)
    end

    -- 2) โฟลเดอร์เก็บ node
    local existing = workspace:FindFirstChild("ResourceNodes"); if existing then existing:Destroy() end
    nodesFolder = Instance.new("Folder"); nodesFolder.Name = "ResourceNodes"; nodesFolder.Parent = workspace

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

    -- 3) ลานดรอปของแต่ละแปลง (PlotService clone ไว้ใน workspace.Plots ตอน Init — รันก่อน MaterialService เสมอ)
    --    ⚠️ ไม่ตั้ง CanQuery=false เหมือน marker เก่า — ลานนี้เป็น "พื้นจริง" ต้องให้ raycast ชนผิวบน ไม่งั้น harvestable จะจมลงแท่น
    if #MaterialDefs.HarvestModels > 0 and #harvestTemplates:GetChildren() == 0 then
        warn("[MaterialService] ไม่พบโมเดล harvestable ในโฟลเดอร์ 'workspace.เทสดรอป' — จะไม่มีวัตถุดิบเกิด")
    end
    local dropGrade = Config.HarvestPlotGrade or 1
    local plotMax = Config.HarvestMaxPerPlot or 8
    local plots = workspace:FindFirstChild("Plots")
    local padCount, nodeCount = 0, 0
    if plots then
        for _, plot in ipairs(plots:GetChildren()) do
            local pad = plot:FindFirstChild(DROP_PAD_NAME)
            if pad and pad:IsA("BasePart") then
                padCount += 1
                local isFlat = math.deg(math.acos(math.clamp(pad.CFrame.UpVector:Dot(Vector3.new(0,1,0)), -1, 1))) < flatMax
                local n = math.clamp(math.floor((pad.Size.X * pad.Size.Z) / areaPer + 0.5), 1, plotMax)
                for _ = 1, n do
                    if trySpawnAt(pad.CFrame, pad.Size, dropGrade, isFlat) then nodeCount += 1 end
                end
            end
        end
    end
    print(("[MaterialService] ลานดรอป %d แปลง · เกิด harvestable %d ชิ้น"):format(padCount, nodeCount))

    PPS.PromptTriggered:Connect(onTriggered)
end

return MaterialService
