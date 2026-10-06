-- GuestService: spawn ลูกค้า NPC เดินไปพักห้อง เข้าไปข้างในห้อง รอคิวถ้าห้องไม่ว่าง จ่ายเงิน checkout
local Players    = game:GetService("Players")
local RS         = game:GetService("ReplicatedStorage")
local PathfindingService = game:GetService("PathfindingService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")

local Config      = require(RS.Modules.Config)
local GuestDefs   = require(RS.Modules.GuestDefs)
local GuestAppearance = require(RS.Modules.GuestAppearance)
local RoomDefs    = require(RS.Modules.RoomDefs)
local RoomModelDefs = require(RS.Modules.RoomModelDefs)
local Economy     = require(RS.Modules.Economy)
local Reputation  = require(RS.Modules.Reputation)
local DataService = require(script.Parent.DataService)
local EconomyService = require(script.Parent.EconomyService)   -- dl-016: เพิ่มเงินผ่าน AddCash จุดเดียว (EconomyService ไม่ require GuestService = ไม่ circular)

local SyncData    = RS.Remotes.SyncData
local Notify      = RS.Remotes.Notify
local SyncGuests  = RS.Remotes.SyncGuests
-- ไม่ใช้ Instance.new(class, parent) ที่ deprecate แล้ว (ช้ากว่า + ตั้ง Parent ก่อนตั้งชื่อ = replicate ของชื่อ "RemoteEvent" ไปให้ client หนึ่งจังหวะ)
local SyncReserved = RS.Remotes:FindFirstChild("SyncReserved")
if not SyncReserved then
    SyncReserved = Instance.new("RemoteEvent")
    SyncReserved.Name = "SyncReserved"
    SyncReserved.Parent = RS.Remotes
end
local GuestPaid   = RS.Remotes.GuestPaid
local SyncQueueCount = RS.Remotes.SyncQueueCount

local NumberFormat = require(RS.Modules.NumberFormat)

local GuestService = {}

-- state
local guestsByPlot = {}   -- [plotIndex] = { [slotId] = guestData }   (คนที่ "อยู่ในห้องแล้ว" จองช่อง)
local queueByPlot  = {}   -- [plotIndex] = { [slotId] = { gid1, gid2, ... } }  (FIFO คิวรอช่องนั้น)
local guestModels  = {}   -- [guestId] = Model instance
local activeByPlot = {}   -- [plotIndex] = { [gid]=true }  นับทุกคนที่กำลังประมวลผลอยู่ (เดิน/รอคิว/อยู่ในห้อง)

local function getOwnedPlots()
    local plots = workspace:FindFirstChild("Plots"); if not plots then return {} end
    local out = {}
    for _, p in ipairs(plots:GetChildren()) do
        local uid = p:GetAttribute("OwnerId")
        if uid and uid ~= 0 then
            local player = Players:GetPlayerByUserId(uid)
            if player then out[#out+1] = { plot=p, player=player, uid=uid } end
        end
    end
    return out
end

-- ห้อง VIP ไหม (ดูจาก ModelId ลงท้าย _vip — candy_..._vip = VIP, standard1/2 = ธรรมดา)
local function padIsVip(pad)
    local mid = pad:GetAttribute("ModelId")
    return mid ~= nil and tostring(mid):find("_vip") ~= nil
end

-- ห้องนี้ "ตรงสเปคโดยตรง" กับลูกค้าไหม (ไม่นับการเจรจา)
local function directMatch(gt, pad, grade)
    local vip = padIsVip(pad)
    if gt.class ~= "vip" then
        return grade >= gt.minGrade and grade <= gt.maxGrade   -- any: ห้องไหนก็ได้ในช่วงเกรด
    end
    if vip and grade >= gt.minGrade and grade <= gt.maxGrade then return true end   -- ได้ห้อง VIP ตรงเกรด
    if gt.fallback == "direct" and (not vip) and grade >= (gt.stdMinGrade or gt.minGrade) then
        return true   -- คู่รัก: ห้องธรรมดาเกรด≥stdMinGrade ก็รับ
    end
    return false
end

-- หา pad ที่ลูกค้า "อาจได้พัก" (ตรงสเปค หรือเป็นเป้าเจรจา) — gate ว่าจะ spawn ไหม
local function findTargetSlot(plot, guestType)
    local slots = plot:FindFirstChild("Slots"); if not slots then return nil, nil end
    local direct, negot = {}, {}
    for _, pad in ipairs(slots:GetChildren()) do
        if pad:IsA("BasePart") then
            local slotId = pad:GetAttribute("SlotId")
            local grade  = pad:GetAttribute("Grade")
            if slotId and grade then
                if directMatch(guestType, pad, grade) then
                    table.insert(direct, { slotId = slotId, pad = pad })
                elseif guestType.class == "vip" and guestType.fallback == "negotiate" and (not padIsVip(pad)) then
                    table.insert(negot, { slotId = slotId, pad = pad })   -- ห้องธรรมดา = เป้าเจรจา (VIP/พรีเมียม)
                end
            end
        end
    end
    local pool = (#direct > 0) and direct or negot
    if #pool == 0 then return nil, nil end
    local pick = pool[math.random(1, #pool)]
    return pick.slotId, pick.pad
end

local guestCounter = 0

-- ===== พนักงานต้อนรับ + คิวเช็คอินหน้าบันได =====
local receptionQueue = {}   -- plotIdx -> { gid, ... } (FIFO คิวเดียวต่อแปลง)
local reservedByPlot = {}   -- plotIdx -> { [slotId]=gid } ห้องที่ถูกจองแล้ว (กำลังเดินขึ้น) กันจ่ายซ้ำ

-- pipeline: เวลาเดินขึ้นถึงห้องโดยประมาณของต้นไม้ระดับนี้ (วินาที)
-- ใช้ตัดสินว่าห้องที่ "กำลังจะว่าง" ปล่อยให้คนถัดไปเดินขึ้นไปรอได้แล้วหรือยัง
local function pipelineLead(plot)
    local lv = plot:GetAttribute("TreeLevel") or 1
    local t = Config.GuestPipelineLeadByTree or {}
    return t[lv] or Config.GuestPipelineLead or 15
end

-- เพดานเวลารอห้องว่างหน้าห้อง (safety) — เกินนี้ = คนเก่าค้างผิดปกติ → ปล่อยจอง + re-queue
local PIPELINE_WAIT_MAX = Config.GuestPipelineWaitMax or 90

local RECEPTIONIST_TYPE = { id="normal", name="Receptionist", emoji="🛎️", walkSpeed=16, stayMin=1, stayMax=1, payMult=0, minGrade=1, maxGrade=99, color=Color3.fromRGB(255, 220, 120) }

-- คืนตำแหน่งพื้นที่ local offset (หมุนตาม HotelFaceAngle) จาก base + raycast หาพื้นจริง (exclude tree/slots/guests/pedestal → โดนแท่น plot)
local function groundAtLocal(plot, localX, localZ)
    local base = plot:FindFirstChild("Base")
    local bp = base and base.Position or Vector3.new()
    local fa = plot:GetAttribute("HotelFaceAngle") or 0
    local off = CFrame.Angles(0, fa, 0):VectorToWorldSpace(Vector3.new(localX, 0, localZ))
    local wx, wz = bp.X + off.X, bp.Z + off.Z
    local rp = RaycastParams.new(); rp.FilterType = Enum.RaycastFilterType.Exclude
    local ex = {}
    for _, m in ipairs(workspace:GetChildren()) do
        if m:IsA("Model") and m.Name:sub(1,6) == "Guest_" then ex[#ex+1] = m end
    end
    local tree = plot:FindFirstChild("Tree"); if tree then ex[#ex+1] = tree end
    local rec = plot:FindFirstChild("Receptionist"); if rec then ex[#ex+1] = rec end
    local slotsF = plot:FindFirstChild("Slots"); if slotsF then ex[#ex+1] = slotsF end
    local ped = plot:FindFirstChild("Pedestal"); if ped then ex[#ex+1] = ped end
    rp.FilterDescendantsInstances = ex
    local hit = workspace:Raycast(Vector3.new(wx, bp.Y + 90, wz), Vector3.new(0, -320, 0), rp)
    local y = hit and (hit.Position.Y + 3.2) or (bp.Y + 3.2)
    return Vector3.new(wx, y, wz)
end

-- หา "ตีนบันได" (local X กลางบันได, local Z ขอบหน้า) ของต้นปัจจุบัน → scale ตามระดับอัตโนมัติ · cache ต่อ tree (weak, rebuild=คีย์ใหม่)
local stairFootCache = setmetatable({}, { __mode = "k" })
local function stairFootLocal(plot)
    local tree = plot:FindFirstChild("Tree")
    if tree and stairFootCache[tree] then return stairFootCache[tree][1], stairFootCache[tree][2] end
    local base = plot:FindFirstChild("Base")
    local fa = plot:GetAttribute("HotelFaceAngle") or 0
    local fx, fz = 16, -93   -- fallback (อิง L5) ถ้าหาบันไดไม่เจอ
    if base and tree then
        local low, lowY = nil, math.huge
        for _, d in ipairs(tree:GetDescendants()) do
            if d:IsA("BasePart") and (d.Name:find("บันใด") or d.Name:find("บันได")) and not d.Name:find("ราว") then
                local bottom = d.Position.Y - d.Size.Y/2
                if bottom < lowY then lowY = bottom; low = d end
            end
        end
        if low then
            local relC = CFrame.Angles(0, -fa, 0):VectorToWorldSpace(low.Position - base.Position)
            local bc = CFrame.Angles(0, -fa, 0) * (low.CFrame - low.CFrame.Position)
            local hz = 0.5*(math.abs(bc.RightVector.Z)*low.Size.X + math.abs(bc.UpVector.Z)*low.Size.Y + math.abs(bc.LookVector.Z)*low.Size.Z)
            fx, fz = relC.X, relC.Z - hz
        end
    end
    if tree then stairFootCache[tree] = {fx, fz} end
    return fx, fz
end

-- ตำแหน่ง NPC ต้อนรับ: เยื้องขวาจากตีนบันได (scale ตามระดับ = อิงตีนบันไดจริงต่อ tree) หมุนตาม HotelFaceAngle
local RECEP_SIDE = 29     -- เยื้องขวาจากกลางบันได (local +X) — พลิก -29 ถ้าต้องการอีกฝั่ง
local RECEP_AHEAD = 7     -- หน้าตีนบันไดเล็กน้อย (local -Z)
local function receptionAnchorPos(plot)
    local fx, fz = stairFootLocal(plot)
    return groundAtLocal(plot, fx + RECEP_SIDE, fz - RECEP_AHEAD)
end

-- จุดเกิดลูกค้า (= ทางเข้า+ทางออก): ตรงหน้าบันได ห่างไปสุดขอบ plot — ❗คงที่ ไม่ scale ตามระดับ (ขอบ plot เท่ากันทุกระดับ)
local SPAWN_ALIGN = 16     -- เยื้องตรงหน้าบันได (local X, อิง L5)
local SPAWN_EDGE = 180     -- ระยะออกจากต้นไม้ไปทางขอบ plot (ปรับ 240→180 เมื่อ 2026-08-19 ลดเวลาเดินเข้า-ออกที่ไม่สร้างมูลค่า)
local function guestSpawnPos(plot)
    return groundAtLocal(plot, SPAWN_ALIGN, -SPAWN_EDGE)
end

-- จุดหน้าบันได (หลัง check-in ก่อน pathfinding ขึ้น): ตีนบันได (scale ตามระดับ) + หน้า 20 studs · หมุนตาม faceAngle
local STAIRFRONT_AHEAD = 20    -- หน้าตีนบันได 20 studs
local function stairFrontPos(plot)
    local fx, fz = stairFootLocal(plot)
    return groundAtLocal(plot, fx, fz - STAIRFRONT_AHEAD)
end

-- แถวคิว "ด้านหน้า" พนักงาน (ทิศที่พนักงานหัน = HotelFaceAngle) เว้น 4 studs/คน — หัวคิวใกล้พนักงาน ท้ายแถวออกไปทางลูกค้ามา
local function receptionQueuePos(plot, index)
    local anchor = receptionAnchorPos(plot)
    local fa = plot:GetAttribute("HotelFaceAngle") or 0
    local frontDir = CFrame.Angles(0, fa, 0).LookVector
    return anchor + frontDir * (6 + (index - 1) * 4)
end

-- อนิเมชันเดิน/ยืน สำหรับ NPC (server-controlled)
-- หมายเหตุ: Animate LocalScript มาตรฐานของ Roblox ใช้ไม่ได้กับ NPC ที่ server เป็นเจ้าของ physics
-- (Humanoid.Running ฯลฯ fire เฉพาะฝั่งที่เป็นเจ้าของ physics เท่านั้น - คือ server ไม่ใช่ client ที่ LocalScript รันอยู่)
-- จึงเล่นแอนิเมชันเองฝั่ง server โดยตรง ใช้ asset id เดียวกับที่ Animate script มาตรฐานใช้ (idle/walk ค่า weight สูงสุด)
local IDLE_ANIM_ID = "rbxassetid://507766388"
local WALK_ANIM_ID = "rbxassetid://507777826"

local function setupGuestAnimations(model, humanoid)
    local animator = humanoid:FindFirstChildWhichIsA("Animator")
    if not animator then return end

    local idleAnimObj = Instance.new("Animation"); idleAnimObj.AnimationId = IDLE_ANIM_ID
    local walkAnimObj = Instance.new("Animation"); walkAnimObj.AnimationId = WALK_ANIM_ID

    local okIdle, idleTrack = pcall(function() return animator:LoadAnimation(idleAnimObj) end)
    local okWalk, walkTrack = pcall(function() return animator:LoadAnimation(walkAnimObj) end)
    if not (okIdle and okWalk) then return end

    -- ปรับความเร็ว walk animation ให้ตรงกับ WalkSpeed จริง (16 = ความเร็วมาตรฐานที่ animation นี้ออกแบบไว้)
    -- กันเท้าไถล/ก้าวไม่ตรงจังหวะเดินจริง ซึ่งทำให้ดูไม่เป็นธรรมชาติ
    pcall(function() walkTrack:AdjustSpeed(humanoid.WalkSpeed / 16) end)

    idleTrack.Priority = Enum.AnimationPriority.Idle
    walkTrack.Priority = Enum.AnimationPriority.Movement
    idleTrack:Play()

    humanoid.Running:Connect(function(speed)
        if not model.Parent then return end
        if speed > 0.5 then
            if not walkTrack.IsPlaying then walkTrack:Play(0.2) end
            if idleTrack.IsPlaying then idleTrack:Stop(0.2) end
        else
            if not idleTrack.IsPlaying then idleTrack:Play(0.2) end
            if walkTrack.IsPlaying then walkTrack:Stop(0.2) end
        end
    end)
end

-- ===== สุ่มอวตาร์จาก UserId จริงบน Roblox (พร้อม pool แคช + fallback) =====
local REAL_AVATAR_MIN_UID = 1
local REAL_AVATAR_MAX_UID = 300000000
local REAL_AVATAR_FETCH_TIMEOUT = 5
local REAL_AVATAR_POOL_MAX = 15

local avatarPool = {}       -- { HumanoidDescription, ... } ที่โหลดสำเร็จแล้ว
local poolGrowing = false   -- กันโหลดซ้อนกันหลายตัวพร้อมกัน

local function fetchDescriptionWithTimeout(userId, timeoutSec)
    local completed, ok, result = false, false, nil
    task.spawn(function()
        ok, result = pcall(function()
            return Players:GetHumanoidDescriptionFromUserId(userId)
        end)
        completed = true
    end)
    local t0 = os.clock()
    while not completed and os.clock() - t0 < timeoutSec do task.wait(0.1) end
    if not completed then return false, "timeout" end
    return ok, result
end

-- โหลดอวตาร์จริงเพิ่มเข้า pool แบบ background (ไม่บล็อกการ spawn ลูกค้า)
local function growAvatarPoolAsync()
    if poolGrowing or #avatarPool >= REAL_AVATAR_POOL_MAX then return end
    poolGrowing = true
    task.spawn(function()
        local uid = math.random(REAL_AVATAR_MIN_UID, REAL_AVATAR_MAX_UID)
        local ok, hd = fetchDescriptionWithTimeout(uid, REAL_AVATAR_FETCH_TIMEOUT)
        if ok and hd then
            table.insert(avatarPool, hd)
        end
        poolGrowing = false
    end)
end

-- หยิบอวตาร์จริงจาก pool แบบสุ่ม (nil ถ้ายังไม่มีเลย)
local function getRandomRealDescription()
    if #avatarPool == 0 then return nil end
    local src = avatarPool[math.random(1, #avatarPool)]
    return src:Clone()
end

-- CollisionGroup: ลูกค้าไม่ชนกันเอง (กันติดค้างในซอกทางเดินแคบบนต้นไม้)
local PhysicsService = game:GetService("PhysicsService")
pcall(function()
    PhysicsService:RegisterCollisionGroup("Guests")
    PhysicsService:CollisionGroupSetCollidable("Guests", "Guests", false)
end)


local function makeGuestModel(guestType, spawnPos)
    guestCounter += 1
    local gid = "G"..guestCounter

    -- CEO ข้อ 11[c] (6 ต.ค.): class ไม่ใช่ vip = อวตาร์จริง 50% / PALETTES ตาม class 50% (hd=nil → CreateDescription → PALETTES[typeId])
    local hd = (guestType.class ~= "vip" and math.random() < 0.5) and getRandomRealDescription() or nil
    local usedRealAvatar = hd ~= nil
    if not hd then hd = GuestAppearance.CreateDescription(guestType.id) end
    growAvatarPoolAsync()  -- แอบขยาย pool ต่อเนื่อง (fire-and-forget ไม่บล็อก)

    -- ล้าง animation ที่ผูกมากับอวตาร์จริง (เกมมักไม่มีสิทธิ์ใช้ animation pack ของ user คนอื่น → spam error ใน log)
    -- เหลือแค่ appearance; guest เล่น idle/walk เองผ่าน setupGuestAnimations (asset 507766388/507777826)
    if hd then
        for _, ap in ipairs({"IdleAnimation","WalkAnimation","RunAnimation","JumpAnimation","FallAnimation","SwimAnimation","ClimbAnimation","MoodAnimation"}) do
            pcall(function() hd[ap] = 0 end)
        end
    end

    local ok, model = pcall(function()
        return Players:CreateHumanoidModelFromDescription(hd, Enum.HumanoidRigType.R15)
    end)

    if not ok or not model then
        -- fallback กันเหตุขัดข้อง (เช่น asset โหลดไม่ทัน): กลับไปใช้ Part ก้อนเดียวแบบเดิม
        model = Instance.new("Model")
        local body = Instance.new("Part"); body.Name="HumanoidRootPart"
        body.Size=Vector3.new(1,2,1); body.Anchored=false; body.CanCollide=true
        body.Color=guestType.color; body.Material=Enum.Material.SmoothPlastic; body.Parent=model
        local hum = Instance.new("Humanoid"); hum.Parent=model
        model.PrimaryPart = body
    end
    model.Name = "Guest_"..gid
    do local h0 = model:FindFirstChildWhichIsA("Humanoid"); if h0 then h0.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None end end

    -- ทุกชิ้นส่วนของ NPC อยู่กลุ่ม Guests (ไม่ชนกันเอง)
    for _, part in ipairs(model:GetDescendants()) do
        if part:IsA("BasePart") then part.CollisionGroup = "Guests" end
    end

    -- ลบ Animate script ที่ CreateHumanoidModelFromDescription แถมมา (ก่อนโมเดล replicate)
    -- client รัน Animate แล้ว spam โหลด animation ของ bundle/emote ที่เกมไม่มีสิทธิ์ (เช่น 1239927101) → log ท่วม + SyncGuests queue ล้น
    -- NPC เล่น idle/walk ผ่าน server-side Animator (setupGuestAnimations) อยู่แล้ว ไม่ต้องใช้ Animate ฝั่ง client
    for _, d in ipairs(model:GetDescendants()) do
        if (d:IsA("LocalScript") or d:IsA("Script")) and d.Name == "Animate" then d:Destroy() end
    end

    local hrp = model:FindFirstChild("HumanoidRootPart")
    if hrp then
        hrp.CFrame = CFrame.new(spawnPos)
        -- บังคับให้ server เป็นเจ้าของ physics เสมอ (กัน Roblox auto-assign ให้ client ใกล้เคียง
        -- ซึ่งจะทำให้คำสั่ง MoveTo ที่ server สั่งไม่มีผลจริง)
        pcall(function() hrp:SetNetworkOwner(nil) end)
    end
    model.PrimaryPart = hrp

    local humanoid = model:FindFirstChildWhichIsA("Humanoid")
    if humanoid then
        humanoid.WalkSpeed = 16   -- ขาเข้า/ทั่วไป (ปรับ 12→16 เมื่อ 2026-08-19 ลดเวลาเดินขอบแปลง · = ความเร็วที่ walk animation ออกแบบไว้พอดี)
        humanoid.MaxHealth = 100; humanoid.Health = 100
        humanoid.AutoJumpEnabled = false   -- กันกระโดดอัตโนมัติที่ขอบขั้นบันไดตอนเดินลง → พุ่งหลุดขอบตก (walkTo สั่ง jump เองเฉพาะตอนจำเป็น)
    end

    -- ตั้งแอนิเมชันเดิน/ยืนให้ NPC (server-side)
    if humanoid then setupGuestAnimations(model, humanoid) end

    -- Billboard เหนือหัว (ผูกกับ Head เพราะ R15 avatar สูงกว่า Part เดิมมาก)
    local head = model:FindFirstChild("Head")
    local adornPart = head or hrp
    local bb = Instance.new("BillboardGui"); bb.Name="GuestBB"
    bb.Size=UDim2.fromOffset(180,48); bb.StudsOffset=Vector3.new(0,2.3,0)
    bb.AlwaysOnTop=false; bb.Adornee=adornPart; bb.Parent=model
    local lblType=Instance.new("TextLabel"); lblType.Name="LblType"; lblType.Size=UDim2.new(1,0,0.5,0); lblType.BackgroundTransparency=1; lblType.Font=Enum.Font.GothamBold; lblType.TextScaled=true; lblType.TextColor3=guestType.color; lblType.TextStrokeTransparency=0.4; lblType.Text=guestType.emoji.." "..guestType.name; lblType.Parent=bb; do local ct=Instance.new("UITextSizeConstraint"); ct.MaxTextSize=15; ct.Parent=lblType end
    local lbl=Instance.new("TextLabel"); lbl.Name="Lbl"; lbl.Size=UDim2.new(1,0,0.5,0); lbl.Position=UDim2.new(0,0,0.5,0)
    lbl.BackgroundTransparency=1; lbl.Font=Enum.Font.GothamBold; lbl.TextScaled=true
    lbl.TextColor3=Color3.fromRGB(235,238,245); lbl.TextStrokeTransparency=0.4; lbl.Text=""; lbl.Parent=bb
    do local cc=Instance.new("UITextSizeConstraint"); cc.MaxTextSize=14; cc.Parent=lbl end

    -- 🎩 Accessory ตามชนิดลูกค้า — ต่อสาย GuestAppearance.CreateAccessories (2026-09-20 ข้อ 3)
    --   ก่อนหน้านี้ ACCESSORY_BUILDERS มีครบทั้ง 7 ชนิดแต่ไม่มี call site ในทั้งเกม ⇒ หมวก/โบว์/เนคไทไม่เคยขึ้นตัวเลย
    --   ใส่ให้ "ทุกตัว" ไม่ว่าหน้าตาจะมาจาก pool อวตาร์ผู้เล่นจริง (:287) หรือ PALETTES (:289) — จุดนี้อยู่หลังทั้งสองทาง
    --   ข้ามเฉพาะ fallback Part ก้อนเดียว (:305-312) ที่ไม่มี Head/UpperTorso ⇒ ไม่มี HatAttachment/NeckAttachment ให้เกาะ (ใส่ไปก็ร่วงทิ้ง)
    --   builder สร้างแค่ 1-2 Part ไม่ yield ⇒ ไม่ถ่วงเวลา spawn · ห่อ pcall ไว้: builder พัง = warn แล้วปล่อยลูกค้าออกมาหัวโล้าน ไม่ล้มทั้งตัว
    if humanoid and model:FindFirstChild("Head") then
        local okAcc, errAcc = pcall(function()
            for _, acc in ipairs(GuestAppearance.CreateAccessories(guestType.id) or {}) do
                if typeof(acc) == "Instance" and acc:IsA("Accessory") then
                    -- accessory เกิดหลังลูปตั้ง CollisionGroup ข้างบน (:317-319) ⇒ ต้องตั้งเอง ไม่งั้นหมวกไปชนลูกค้าตัวอื่น
                    for _, p in ipairs(acc:GetDescendants()) do
                        if p:IsA("BasePart") then p.CollisionGroup = "Guests" end
                    end
                    humanoid:AddAccessory(acc)
                end
            end
        end)
        if not okAcc then
            warn("[GuestService] ใส่ accessory ให้ " .. tostring(guestType.id) .. " ไม่สำเร็จ: " .. tostring(errAcc))
        end
    end

    model:SetAttribute("GuestClass", guestType.class)
    model:SetAttribute("UsedRealAvatar", usedRealAvatar == true)
    model.Parent=workspace
    return model, gid
end

local function roomLabel(pad)
    if not pad then return "Room" end
    local grade = pad:GetAttribute("Grade"); local tier = pad:GetAttribute("Tier") or 1
    local mid = pad:GetAttribute("ModelId")
    local gd = grade and RoomDefs.Get(grade)
    local md = mid and RoomModelDefs.Get(mid)
    local nm = (md and md.roomType) or "Room"
    return string.format("%s %s Lv.%d", nm, gd and gd.name or "?", tier)
end

local function setGuestLabel(model, text)
    local bb = model:FindFirstChild("GuestBB", true)
    local lbl = bb and bb:FindFirstChild("Lbl")
    if lbl then lbl.Text = text end
end

local function waitMoveTo(model, hum, pos, t)
    if model.Parent == nil then return true end
    hum:MoveTo(pos)
    local done = false
    local conn = hum.MoveToFinished:Connect(function() done = true end)
    local t0 = os.clock()
    while not done and os.clock() - t0 < (t or 8) do
        if model.Parent == nil then conn:Disconnect(); return true end
        task.wait(0.1)
    end
    conn:Disconnect()
    return done
end

-- คำนวณเส้นทาง พร้อม timeout (ComputeAsync เองไม่มี timeout ในตัว ถ้าค้างจะบล็อกตลอดไปถ้าไม่ทำแบบนี้)
local function computePathWithTimeout(path, startPos, endPos, timeoutSec)
    local completed, ok = false, false
    task.spawn(function()
        ok = pcall(function() path:ComputeAsync(startPos, endPos) end)
        completed = true
    end)
    local t0 = os.clock()
    while not completed and os.clock() - t0 < timeoutSec do task.wait(0.1) end
    if not completed then return false end -- หมดเวลาคำนวณ ถือว่าล้มเหลว ใช้ fallback แทน
    return ok and path.Status == Enum.PathStatus.Success
end

local function walkTo(model, targetPos, timeout, totalBudget, depth)
    local hrp = model:FindFirstChild("HumanoidRootPart"); if not hrp then return false end
    local hum = model:FindFirstChildWhichIsA("Humanoid"); if not hum then return false end
    local startClock = os.clock()

    -- Railing=800 (cost สูงมาก แต่ "มีขอบเขต" ไม่ใช่ math.huge): หลีกเลี่ยงราว/รั้วสุดๆ แต่ยอมข้ามได้ถ้าไม่มีทางอื่นจริงๆ
    -- (math.huge = บล็อกแข็ง → ห้องที่เข้าได้ทางเดียวคือข้ามราวจะกลายเป็นเข้าไม่ถึง เช่น L2/L3 ที่ยังไม่มี GuestRamp — ดู PROJECT_HANDOFF §4)
    -- 800 >> OffPath 50 & NoDrop 300 ⇒ pathfinding เลือกทางที่เลี่ยงราวเสมอถ้ามี (L1/L4/L5 ที่มี ramp → 0 ราว), ข้ามเฉพาะกรณีสุดวิสัย
    -- WaypointSpacing=6 (default 4): waypoint ห่างขึ้น เดินลื่นขึ้น · ⚠️ ยิ่งยาว ยิ่งตัดข้ามราวมากขึ้น (8→เดินบนราว 15%, 6→~สมดุล, 4=default ราวต่ำสุดแต่กระตุกกว่า) — ปรับได้
    local path = PathfindingService:CreatePath({ AgentRadius=2.0, AgentHeight=5, AgentCanJump=true, WaypointSpacing = 6, Costs = { Railing = 800, Branch = 10, OffPath = 50, NoDrop = 300 } })
    -- 🔁 หา path ไม่ได้ → ลองคำนวณใหม่ "ทุก 0.6 วิ"
    --    ครบ "ครั้งที่ 4" (≈2.4 วิ) ยังหาไม่ได้ → ยกเลิกทั้งหมด: จางหาย + ทำลายทิ้ง (ทั้งบนต้นไม้และบนพื้น)
    --    เหตุผล: บนที่สูงเดินตรง = ตกแน่นอน · ปล่อยยืนค้างไว้ = กินงบลูกค้าถาวรโดยไม่สร้างรายได้ ⇒ ตัดจบดีกว่า
    local pathOk = computePathWithTimeout(path, hrp.Position, targetPos, 5)
    local tries = 0
    while not pathOk do
        if model.Parent == nil then return false end
        if totalBudget and (os.clock() - startClock) > totalBudget then return false end
        local hNow = model:FindFirstChild("HumanoidRootPart")
        if not hNow then return false end
        tries = tries + 1
        if tries >= 4 then
            -- หา path ไม่ได้จริงๆ → จางหาย + ทำลายทิ้ง
            -- (caller ทุกจุดเช็ค model.Parent == nil อยู่แล้ว → ปล่อยห้องที่จอง/ล้าง state ให้เอง)
            for _, prt in ipairs(model:GetDescendants()) do
                if prt:IsA("BasePart") and prt.Name ~= "HumanoidRootPart" then prt.Transparency = 1
                elseif prt:IsA("Decal") then prt.Transparency = 1 end
            end
            local bbOut = model:FindFirstChild("GuestBB", true)
            if bbOut then bbOut.Enabled = false end
            task.wait(0.3)
            if model.Parent then model:Destroy() end
            return false
        end
        task.wait(0.6)
        local h2 = model:FindFirstChild("HumanoidRootPart")
        if not h2 then return false end
        pathOk = computePathWithTimeout(path, h2.Position, targetPos, 5)
    end
    local waypoints = path:GetWaypoints()
    -- ตัวจับ "ติดเกิน 4 วิ" ระดับทั้งเส้น: ไม่คืบเข้าใกล้จุดหมายรวมเกิน 3 วิ → ทิ้ง path เดิม คำนวณใหม่ทันที (กันติดกิ่ง/ต้นไม้/เดินงึกงัก)
    local function distTargetH() local h=model:FindFirstChild("HumanoidRootPart"); return h and Vector3.new(h.Position.X-targetPos.X,0,h.Position.Z-targetPos.Z).Magnitude or math.huge end
    local bestToTarget = distTargetH()
    local lastProgClock = os.clock()
    local resetCount = 0  -- นับครั้งที่ติด 4 วิ (ครบ 15 → teleport)
    local lastRealProg = os.clock()  -- เวลาคืบเข้าจุดหมายจริงครั้งล่าสุด (ไม่รีเซ็ตตอนกระโดด) — เกิน 90 วิ = บังคับ teleport
    for idx, wp in ipairs(waypoints) do
        if model.Parent == nil then return false end
        if totalBudget and (os.clock() - startClock) > totalBudget then
            return false  -- หมดงบเวลารวม ให้ caller ตัดสินใจ (เช่น teleport แทน)
        end
        hum:MoveTo(wp.Position)
        -- ไม่รอให้หยุดสนิทที่ทุก waypoint (สาเหตุอาการเดินกระตุก/ติดขัด) —
        -- ไปต่อ waypoint ถัดไปทันทีที่เข้าใกล้พอ ให้การเดินต่อเนื่องเป็นธรรมชาติ
        -- (จุดสุดท้ายให้แม่นกว่า เพราะเป็นจุดหมายจริงที่ต้องยืนตรงนั้น)
        local isLast = (idx == #waypoints)
        local reachRadius = isLast and 2.5 or 3  -- เกาะเส้นแน่น กันตัดมุมตกขอบรอยต่อกิ่ง (มี nudge-skip คอยปลดตอนติด ไม่ยืนแช่เหมือนก่อน)
        local wpTimeout = timeout or 8
        -- ขาขึ้น: กระโดดเฉพาะ "ต่างระดับสูงเกินก้าว" (>3 studs) เท่านั้น
        -- ตัดเงื่อนไขช่องกว้างแนวราบออกแล้ว (อิงโมเดล: ลูกค้าเดินถึงจุดหมายได้โดยไม่ต้องกระโดดข้ามช่องแคบ) · ขั้นบันไดปกติ (เตี้ย) เดินขึ้นเองไม่กระโดด
        if wp.Action == Enum.PathWaypointAction.Jump then
            local prev = waypoints[idx-1]
            if prev and (wp.Position - prev.Position).Y > 3.0 then
                hum.Jump = true
            end
        end
        local t0 = os.clock()
        while os.clock() - t0 < wpTimeout do
            if model.Parent == nil then return false end
            local hrpNow = model:FindFirstChild("HumanoidRootPart")
            if not hrpNow then return false end
            if hrpNow.Position.Y < wp.Position.Y - 12 then return false end   -- ตกจากต้น (Y ต่ำกว่า waypoint มาก) → ออกจาก walkTo ให้ caller คำนวณเส้นใหม่จากจุดที่ตก
            -- ติดเกิน 4 วิ (ไม่คืบเข้าใกล้จุดหมาย) → reset: กระโดดไปข้างหน้า 1 ครั้ง แล้วเดิน path เดิมต่อ (ไม่หา path ใหม่) · ครบ 5 ครั้ง → teleport
            local dTg = distTargetH()
            if dTg < bestToTarget - 1 then bestToTarget = dTg; lastProgClock = os.clock(); lastRealProg = os.clock()
            elseif os.clock() - lastRealProg > 90 then
                hrpNow.CFrame = CFrame.new(targetPos + Vector3.new(0, 2, 0))  -- ไม่คืบหน้าจริงเกิน 60 วิ → บังคับ teleport
                return true
            elseif os.clock() - lastProgClock > 4 then
                resetCount = resetCount + 1
                if resetCount >= 15 then
                    hrpNow.CFrame = CFrame.new(targetPos + Vector3.new(0, 2, 0))  -- reset ครบ 15 ครั้ง → teleport ไปจุดหมายทันที
                    return true
                end
                hum.Jump = true
                hum:MoveTo(wp.Position)
                lastProgClock = os.clock()
            end
            -- ⚠️ วัดระยะถึง waypoint แบบ "แนวราบ (XZ)" ไม่รวม Y — เพราะ HRP ลอยเหนือพื้น navmesh ~2-3 studs ถ้าวัด 3D ระยะจะไม่เคยต่ำกว่า reachRadius → ไม่ break → stuck-detect เตะทุก waypoint = เดินยึกๆยักๆ
            local dxz = Vector3.new(hrpNow.Position.X - wp.Position.X, 0, hrpNow.Position.Z - wp.Position.Z).Magnitude
            if dxz <= reachRadius then break end
            task.wait(0.05)
        end
    end
    return true
end

-- เดินลงจากบนต้นไปจุดออก โดย "ย้อน path ขาขึ้น" (คำนวณ exit→targetTop = ใช้บันได แล้วเดินย้อน) —
-- กัน pathfinding ขาลงเลือก "กระโดดตกลงตรงๆ" (AgentCanJump ทำให้ทางตกตรงถูกกว่าบันได → ตกต้นไม้ เช่น L1 slot5-6)
local function walkDownReversed(model, exitPos, targetTop)
    local hrp = model:FindFirstChild("HumanoidRootPart"); if not hrp then return false end
    local hum = model:FindFirstChildWhichIsA("Humanoid"); if not hum then return false end
    local path = PathfindingService:CreatePath({ AgentRadius=2.0, AgentHeight=5, AgentCanJump=true, WaypointSpacing=6, Costs = { Railing = 800, Branch = 10, OffPath = 50, NoDrop = 300 } })
    local ok = computePathWithTimeout(path, exitPos, targetTop, 5)   -- คำนวณทิศขาขึ้น (ใช้บันได)
    if not ok then return false end
    local wps = path:GetWaypoints()
    -- ตัวจับ "ติดเกิน 4 วิ" ขาลง: ไม่คืบเข้าใกล้จุดออก (exit) เกิน 3 วิ → คืน false ให้ caller re-path ใหม่
    local function distExitH() local h=model:FindFirstChild("HumanoidRootPart"); return h and Vector3.new(h.Position.X-exitPos.X,0,h.Position.Z-exitPos.Z).Magnitude or math.huge end
    local bestToExit = distExitH()
    local lastProgD = os.clock()
    local resetCount = 0  -- นับจำนวนครั้งที่ติด 4 วิ (ครบ 15 → teleport)
    local lastRealProgD = os.clock()  -- เวลาคืบหน้าจริงครั้งล่าสุด — เกิน 90 วิ = บังคับ teleport
    -- ย้อน+ข้าม waypoint บนสุด (หน้าห้อง): เช็คเอาท์แล้ว spawn บนกิ่ง → ไปจุดถัดไปเลย ไม่วนกลับมาหน้าห้อง
    for idx = math.max(1, #wps - 1), 1, -1 do   -- ย้อน: จากใกล้ targetTop ลงไป exit (ล่าง) = เส้นเดียวกับขาขึ้น
        if model.Parent == nil then return false end
        local wp = wps[idx]
        hum:MoveTo(wp.Position)
        -- ขาลง: กระโดดเมื่อ "ลงต่างระดับสูงเกิน 3 studs" (เทียบ waypoint ที่เพิ่งผ่านซึ่งอยู่สูงกว่า) — ช่วยลงขั้นสูงไม่ติดขอบ/ไม่ค้าง
        local upperWp = wps[idx+1]
        -- ขาลง: กระโดดเฉพาะ waypoint ที่ path สั่ง Jump จริง และต่างระดับ >3 (Action gate) — กันกระโดดหลุดขอบบันไดตอนลง → ตก/ติดกิ่ง (ตามที่ memory เตือน: pure>3 ทำให้ตกจริง)
        if upperWp and wp.Action == Enum.PathWaypointAction.Jump and (upperWp.Position.Y - wp.Position.Y) > 3.0 then
            hum.Jump = true
        end
        local reachRadius = (idx == 1) and 2.5 or 3
        local t0 = os.clock()
        while os.clock() - t0 < 8 do
            if model.Parent == nil then return false end
            local hrpNow = model:FindFirstChild("HumanoidRootPart"); if not hrpNow then return false end
            if hrpNow.Position.Y < wp.Position.Y - 12 then return false end  -- ตกจากต้น (Y ต่ำกว่า waypoint มาก) → ออกจาก walkDownReversed ให้ caller re-path จากพื้นใหม่ (กันเดินตามเส้นเดิมชนต้นที่พื้น)
            local dEx = distExitH()
            if dEx < bestToExit - 1 then bestToExit = dEx; lastProgD = os.clock(); lastRealProgD = os.clock()
            elseif os.clock() - lastRealProgD > 90 then
                hrpNow.CFrame = CFrame.new(exitPos + Vector3.new(0, 2, 0))  -- ไม่คืบหน้าจริงเกิน 60 วิ → บังคับ teleport
                return true
            elseif os.clock() - lastProgD > 4 then
                resetCount = resetCount + 1
                if resetCount >= 15 then
                    hrpNow.CFrame = CFrame.new(exitPos + Vector3.new(0, 2, 0))  -- reset ครบ 15 ครั้ง → teleport ไปจุดออกทันที
                    return true
                end
                -- reset path (ขาลง): กระโดดไปข้างหน้า 1 ครั้ง แล้วเดินต่อ "path เดิม (ขาเข้า)" — ไม่คำนวณ path ใหม่ (กันเลือกทางตกลงตรง)
                hum.Jump = true
                hum:MoveTo(wp.Position)
                lastProgD = os.clock()
            end
            local dxz = Vector3.new(hrpNow.Position.X - wp.Position.X, 0, hrpNow.Position.Z - wp.Position.Z).Magnitude
            if dxz <= reachRadius then break end
            task.wait(0.05)
        end
    end
    return true
end

-- (getEntrancePos ลบแล้ว — ทางออกใช้ guestSpawnPos)

-- ทิศ "หน้าห้อง" = ทิศจาก pad เข้าหาลำต้น (ทิศที่โมเดลห้องถูกหมุนให้ประตูหัน ใน PlotService.buildRoomVisual)
-- fallback เป็นทิศหน้า pad ถ้าหาลำต้นไม่เจอ
local function padFaceDir(pad)
    -- ทิศหน้าห้องจาก attribute FaceAngle (หันเข้าหากิ่งของตัวเอง คำนวณตอนสร้างต้นไม้ ทิศเดียวกับที่ห้องถูกหมุน)
    local a = pad:GetAttribute("FaceAngle")
    if a then
        return Vector3.new(math.sin(a), 0, -math.cos(a))
    end
    -- fallback: ทิศลำต้น snap แนวแท่น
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
            local aa = padAngle + k * (math.pi/2)
            return Vector3.new(math.sin(aa), 0, -math.cos(aa))
        end
    end
    return pad.CFrame.LookVector
end

-- จุดยืนหน้าห้อง: ขอบแท่นด้านที่ประตูหันออก (ห้องถูก scale เล็กกว่าแท่น เหลือขอบทางเดินรอบ)
-- เดินไปหน้าห้อง (ทนทาน + มีงบเวลา): "เข้าใกล้พอ = ถือว่าถึง" (เข้าห้องต่อเนื่อง ไม่ยืนแช่ตอน final approach),
-- ลองด้านประตูก่อน→อีก 3 ด้าน→RouteAnchor; หมดงบ ~12 วิ ยังไม่ถึง → teleport จุดหน้าห้อง (กันยืนแช่นานตอน path ติด/ล้มเหลว)
-- ===== ลิฟต์ (NPC) — จุดจอดในต้น "แท่นวาปชั้นN" =====
local function getElevStops(plot)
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

-- แผนลิฟต์ของ pad: nil = ชั้น 1 (เดินปกติ) · else {floor, stopPos, ground}
local function guestElevatorPlan(plot, pad)
    if not plot or not pad then return nil end
    local stops = getElevStops(plot)
    if not next(stops) then return nil end
    local floor = 1
    -- ห้องที่อยู่ "ต่ำกว่าจุดจอดไม่เกิน 50 studs" ให้ใช้ลิฟต์จุดจอดนั้น (แล้วเดินลงสั้นๆ)
    -- เดิม -12 = รับเฉพาะห้องที่อยู่ระดับจุดจอดพอดี → ห้องบนบันไดวนที่สูงเกือบถึงชั้น (Y100-110) ตกเป็น"เดิน" 148 waypoints ≈74วิ → ลูกค้ากองตีนบันได
    for f, part in pairs(stops) do
        if pad.Position.Y >= part.Position.Y - 50 and f > floor then floor = f end
    end
    if floor <= 1 then return nil end
    local stop = stops[floor]; if not stop then return nil end
    local tp = plot:FindFirstChild("TeleportStand")
    local base = plot:FindFirstChild("Base")
    local ground
    if tp then local cf = tp:GetBoundingBox(); ground = Vector3.new(cf.Position.X, (base and base.Position.Y or cf.Position.Y) + 3, cf.Position.Z) end
    return { floor = floor, stopPos = stop.Position + Vector3.new(0, 4, 0), ground = ground }
end

-- 🌿 จุดยืน "บนกิ่งหน้าห้อง" = เยื้องจากหน้าประตูออกไปตามทิศประตู 8 studs แล้ว raycast ลงหาผิวกิ่งจริง
--    (ตรรกะเดียวกับ exitRoom ที่ใช้ปล่อยลูกค้าออกจากห้อง) · ประตูหันเข้าหากิ่งเสมอ ⇒ จุดนี้คือกิ่งที่รองรับห้องนี้
--    กิ่งเป็นทางเดินหลักที่ navmesh เชื่อมถึงง่าย ต่างจาก "หน้าประตู" ที่อยู่บนแท่นซึ่ง path มักอ้อมไกล
local function branchPosForPad(model, pad)
    local frontOffset = (math.min(pad.Size.X, pad.Size.Z) / 2) - 4
    local probe = pad.Position + padFaceDir(pad) * (frontOffset + 8)
    local plotModel = pad:FindFirstAncestorOfClass("Model")
    local slotsFolder = plotModel and plotModel:FindFirstChild("Slots")
    local rp = RaycastParams.new()
    rp.FilterType = Enum.RaycastFilterType.Exclude
    local filter = { model }
    if slotsFolder then table.insert(filter, slotsFolder) end   -- ทะลุ pad/ห้อง/EdgeCost → โดนผิวกิ่งจริงใน Tree
    rp.FilterDescendantsInstances = filter
    local hit = workspace:Raycast(probe + Vector3.new(0, 10, 0), Vector3.new(0, -40, 0), rp)
    if hit then return hit.Position + Vector3.new(0, 3, 0) end
    return nil
end

local function walkToPadFront(model, pad)
    local a0 = pad:GetAttribute("FaceAngle")
    local frontOffset = (math.min(pad.Size.X, pad.Size.Z) / 2) - 4
    local function frontTarget(da)
        if not a0 then return pad.Position + padFaceDir(pad) * frontOffset end
        local a = a0 + da
        return pad.Position + Vector3.new(math.sin(a), 0, -math.cos(a)) * frontOffset
    end
    -- 🚪 เข้าห้องทาง "หน้าประตู" (FaceAngle) เท่านั้น — เดินเข้าจุดหน้าประตู + ต้องยืน "ฝั่งประตู" ก่อนถือว่าถึง
    --    (เดิมลอง 4 ด้าน + วัดถึงศูนย์กลาง ทำให้ลูกค้าเข้าห้องด้านข้าง/ด้านหลังได้)
    local function padDistH()
        local hrp = model:FindFirstChild("HumanoidRootPart")
        if not hrp then return math.huge end
        return (Vector3.new(hrp.Position.X, 0, hrp.Position.Z) - Vector3.new(pad.Position.X, 0, pad.Position.Z)).Magnitude
    end
    local arriveDist = frontOffset + 6
    -- ยืนฝั่งประตูแล้วหรือยัง (กรวย ±72° รอบทิศประตู) — ใช้จัดแนวก่อนเดินทะลุเข้าไป
    local function onFrontSide()
        local hrp = model:FindFirstChild("HumanoidRootPart")
        if not hrp then return false end
        local v = hrp.Position - pad.Position
        v = Vector3.new(v.X, 0, v.Z)
        if v.Magnitude < 1 then return true end
        local dir = a0 and Vector3.new(math.sin(a0), 0, -math.cos(a0)) or padFaceDir(pad)
        return v.Unit:Dot(dir) > 0.3
    end

    -- ===== ขั้น 1: เช็คอินเสร็จ → เดินตรงไปห้องเลย (ไม่แวะกิ่งแล้ว — 2026-08-20 ตาม user) =====
    model:SetAttribute("Phase", "3-walkUp")
    local dirs = a0 and { 0, math.pi/2, -math.pi/2, math.pi } or { 0 }
    local bestDist = padDistH()
    local noProgress = 0
    for attempt = 1, 8 do
        if model.Parent == nil then return false end
        if padDistH() <= arriveDist then break end   -- ถึงหน้าห้องแล้ว → ไปขั้นทะลุประตู
        if attempt % 5 == 0 then
            -- สำรองตอนติดจริง: แวะ "กิ่งของห้อง" ก่อน (จุดที่ navmesh เข้าถึงง่าย) แล้วค่อยลองใหม่
            local bp = branchPosForPad(model, pad)
            if bp then walkTo(model, bp, 12) end
        else
            walkTo(model, frontTarget(dirs[((attempt - 1) % #dirs) + 1]), 12)
        end
        local d = padDistH()
        if d < bestDist - 3 then bestDist = d; noProgress = 0 else noProgress = noProgress + 1 end
        if noProgress >= 4 then break end
    end

    -- ===== ขั้น 2: เดิน "ทะลุประตู" เข้าไปกลางห้อง (เส้นตรง ไม่ใช้ pathfinding) =====
    -- ประตูตั้ง CanCollide=false ไว้แล้ว → เดินผ่านบานประตูเข้าไปได้จริง
    -- ระยะสั้นมาก (แค่ครึ่งแท่น) จึงใช้ MoveTo ตรงๆ ปลอดภัยกว่าและไม่เปลืองการคำนวณ path
    model:SetAttribute("Phase", "3c-enter")
    local hrpIn = model:FindFirstChild("HumanoidRootPart")
    local humIn = model:FindFirstChildWhichIsA("Humanoid")
    local insideWalk = pad.Position + Vector3.new(0, pad.Size.Y / 2 + 3, 0)   -- กลางแท่น บนผิวที่ยืนได้
    if hrpIn and humIn then
        -- จัดแนวให้อยู่ "ฝั่งประตู" ก่อน เพื่อให้เส้นทางตรงผ่านบานประตูพอดี (ไม่มุดเข้าทางผนัง)
        if not onFrontSide() then
            hrpIn.CFrame = CFrame.new(frontTarget(0) + Vector3.new(0, 2, 0))
            task.wait(0.1)
        end
        humIn:MoveTo(insideWalk)
        local t0 = os.clock()
        while os.clock() - t0 < 6 do
            if model.Parent == nil then return false end
            local h = model:FindFirstChild("HumanoidRootPart")
            if not h then return false end
            local dxz = (Vector3.new(h.Position.X, 0, h.Position.Z)
                       - Vector3.new(insideWalk.X, 0, insideWalk.Z)).Magnitude
            if dxz <= 3 then break end            -- ทะลุประตูถึงกลางห้องแล้ว → ให้ enterRoom fade ต่อ
            if h.Position.Y < pad.Position.Y - 10 then return false end   -- ตกจากแท่น
            task.wait(0.05)
        end
    end
    return true
end

local function doorPos(pad)
    local frontOffset = (math.min(pad.Size.X, pad.Size.Z) / 2) - 4  -- ขอบแท่นด้านหน้า เว้นระยะ 4 studs กันตกขอบ
    return pad.Position + padFaceDir(pad) * frontOffset
end

-- จุดในห้อง (ใช้ตำแหน่งก้อนห้องจริง ถ้ายังไม่มีก็ใช้เหนือ pad)
local function insidePos(pad)
    local room = pad:FindFirstChild("Room")
    if room then return room.Position end
    return pad.Position + Vector3.new(0, 3, 0)
end

-- กระจายตำแหน่งยืนคิวเฉพาะ "ครึ่งหน้าฝั่งประตู" (ฝั่งลำต้น = ฝั่งที่มีกิ่งรองรับ)
-- เดิมกระจายรอบวงเต็ม ทำให้บางคนได้จุดหลังห้อง/ขอบนอก แล้วปีนข้ามห้องไปตกปลายกิ่ง
local function queueStandPos(pad, index)
    local dirF = padFaceDir(pad)  -- ทิศหน้าห้อง (เข้าหาลำต้น)
    local radius = (math.min(pad.Size.X, pad.Size.Z) / 2) - 9  -- เว้นขอบ 9 studs: การเดินจัดคิวทั้งหมดห่างขอบแท่น กัน waypoint เลียบขอบแล้วพลาดตก
    -- กางพัดรอบทิศหน้า: สลับซ้าย-ขวาทีละ 0.45 rad จำกัด ±1.3 rad (ครึ่งหน้าเท่านั้น)
    local k = math.ceil((index - 1) / 2)
    local side = (index % 2 == 0) and 1 or -1
    local spread = math.clamp(k * 0.4 * side, -0.8, 0.8)  -- พัดแคบ ±0.8 rad: ทุกจุดใกล้ประตู ไม่ต้องเดินอ้อมห้องเลียบขอบแท่น
    local baseA = math.atan2(dirF.X, dirF.Z)
    local a = baseA + spread
    local offset = Vector3.new(math.sin(a) * radius, 0, math.cos(a) * radius)
    return pad.Position + offset
end

local function fadeModel(model, transparency, duration)
    for _, part in ipairs(model:GetDescendants()) do
        -- ข้าม HumanoidRootPart เสมอ (เป็นกล่องเทาที่ใช้ทำฟิสิกส์เท่านั้น ไม่ควรมองเห็นเด็ดขาด
        -- ปกติ Transparency=1 อยู่แล้วโดย default ไม่ควรถูก tween ให้กลับมามองเห็น)
        if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
            TweenService:Create(part, TweenInfo.new(duration or 0.35), { Transparency = transparency }):Play()
        end
    end
end

-- เดินเข้าไปข้างในห้อง (จางหาย + ย้ายไปกลางห้อง + ปิด billboard)
local function enterRoom(model, pad)
    if model.Parent == nil then return end
    local hum = model:FindFirstChildWhichIsA("Humanoid")
    local hrp = model.PrimaryPart
    if not hum or not hrp then return end
    local bb = model:FindFirstChild("GuestBB", true)
    if bb then bb.Enabled = false end
    fadeModel(model, 1, 0.35)
    task.wait(0.35)
    if model.Parent == nil then return end
    hum.PlatformStand = true
    -- ปกติลูกค้า "เดินทะลุประตูเข้ามาเอง" แล้ว (walkToPadFront ขั้น 3c) → ไม่ต้องวาร์ปซ้ำ
    -- วาร์ปเฉพาะกรณีเข้าไม่ถึงจริงๆ (ติด/หมดเวลา) เพื่อกันลูกค้าค้างนอกห้อง
    local target = insidePos(pad)
    local dxz = (Vector3.new(hrp.Position.X, 0, hrp.Position.Z)
               - Vector3.new(target.X, 0, target.Z)).Magnitude
    if dxz > 5 then hrp.CFrame = CFrame.new(target) end
end

-- ออกจากห้อง (ย้ายไป "บนกิ่งของห้อง" + จางขึ้น + เปิด billboard)
-- ออกจากห้อง: **ปรากฏตัวกลางห้อง** (จุดเดิมที่จางหายไปตอนเข้า) แล้วให้ caller เดินทะลุประตูออกมาเอง
-- (เดิมวาร์ปไปโผล่บนกิ่ง — เปลี่ยน 2026-08-20 ตาม user ให้ออกทางเดียวกับที่เข้ามา)
local function exitRoom(model, pad, guestType)
    if model.Parent == nil then return end
    local hum = model:FindFirstChildWhichIsA("Humanoid")
    local hrp = model.PrimaryPart
    if not hum or not hrp then return end
    -- ยืนบนผิวแท่นกลางห้องให้ชัดเจน (กันค้างลอย/จมจากตอน PlatformStand)
    hrp.CFrame = CFrame.new(pad.Position + Vector3.new(0, pad.Size.Y / 2 + 3, 0))
    hum.PlatformStand = false
    hum.WalkSpeed = 12   -- ⚠️ ขาออกช้ากว่าขาเข้า (16) — กันพุ่งหลุดขอบตอนเลี้ยวโค้งบันได/กิ่ง (แก้อาการตก 2026-08-20)
    local bb = model:FindFirstChild("GuestBB", true)
    if bb then bb.Enabled = true end
    fadeModel(model, 0, 0.35)     -- จางกลับมาปรากฏตัวกลางห้อง
    task.wait(0.35)
end

-- เดิน "ทะลุประตูออกมา" หน้าห้อง (ตรงข้ามกับตอนเข้า) — เส้นตรงสั้นๆ ไม่ใช้ pathfinding
-- จบตรงหน้าประตูพอดี = จุดเริ่มเดียวกับที่ walkDownReversed/ลิฟต์ใช้ ⇒ ลงทางเดิมกับที่ขึ้นมา
local function walkOutOfRoom(model, pad)
    if model.Parent == nil then return end
    local hum = model:FindFirstChildWhichIsA("Humanoid")
    if not hum then return end
    local target = doorPos(pad)
    hum:MoveTo(target)
    local t0 = os.clock()
    while os.clock() - t0 < 5 do
        if model.Parent == nil then return end
        local h = model:FindFirstChild("HumanoidRootPart")
        if not h then return end
        local dxz = (Vector3.new(h.Position.X, 0, h.Position.Z)
                   - Vector3.new(target.X, 0, target.Z)).Magnitude
        if dxz <= 3 then break end
        if h.Position.Y < pad.Position.Y - 10 then return end   -- หลุดแท่น → ให้ขั้นถัดไปจัดการ
        task.wait(0.05)
    end
end

local function syncGuestsToPlayer(player, plotIdx)
    local data = guestsByPlot[plotIdx] or {}
    SyncGuests:FireClient(player, plotIdx, data)
end

-- รวมจำนวนคนต่อคิวทั้งหมดในแปลง (ทุกห้องรวมกัน) + แยกรายห้อง ส่งให้เจ้าของแปลง
local function syncQueueCount(player, plotIdx)
    local total = 0
    local q = queueByPlot[plotIdx]
    if q then
        for slotId, list in pairs(q) do
            total += #list
        end
    end
    local rq = receptionQueue[plotIdx]
    if rq then total += #rq end  -- นับคิวเช็คอินหน้า NPC ด้วย
    SyncQueueCount:FireClient(player, total)  -- คิวรวมทุกห้อง (แสดง UI ซ้ายจอ)
end

-- สร้าง NPC พนักงานต้อนรับของแปลง (ครั้งเดียว ยืนนิ่งข้างตีนบันได หันหน้าหาแถวคิว)
-- 🔒 ล็อกกันสร้างพนักงานซ้อน: makeGuestModel "yield" (โหลด avatar จากเซิร์ฟเวอร์)
--    ระหว่างรอนั้น coroutine ลูกค้าตัวอื่น/ResetPlot เรียกซ้ำจะผ่านเช็ค "มีแล้วหรือยัง" ได้ → เกิดซ้อน
--    (เห็นชัดตอนอัปเกรดต้นไม้: ResetPlot ทำลายตัวเก่าแล้วสร้างใหม่ พร้อมกับลูกค้าที่ spawn เข้ามาเรียกซ้ำ)
local receptionistBusy = setmetatable({}, { __mode = "k" })   -- [plot] = true ระหว่างกำลังสร้าง

local function ensureReceptionist(plot)
    if plot:FindFirstChild("Receptionist") then return end
    if receptionistBusy[plot] then return end   -- กำลังสร้างอยู่ (ยัง yield) — ห้ามสร้างซ้อน
    receptionistBusy[plot] = true
    local ok, err = pcall(function()
        local model = makeGuestModel(RECEPTIONIST_TYPE, Vector3.new(0, 5000, 0))
        -- คำนวณตำแหน่ง "หลัง" yield — ถ้าเพิ่งอัปเกรดต้น จะได้พิกัดตามต้นใหม่ (ไม่ใช่ต้นเก่า)
        local pos = receptionAnchorPos(plot)
        -- ตรวจซ้ำหลัง yield: อาจมีตัวอื่นสร้างเสร็จก่อน หรือ plot ถูกรีเซ็ต/ปล่อยไปแล้ว
        if plot.Parent == nil or plot:FindFirstChild("Receptionist") then
            model:Destroy()
            return
        end
        model.Name = "Receptionist"
        setGuestLabel(model, "Available")
        local hrp = model:FindFirstChild("HumanoidRootPart")
        if hrp then
            -- หันหน้าทิศเดียวกับ plot (hotel front = HotelFaceAngle) → พนักงานทุกแปลงหันสอดคล้องกัน
            local fa = plot:GetAttribute("HotelFaceAngle") or 0
            hrp.CFrame = CFrame.new(pos) * CFrame.Angles(0, fa, 0)
            hrp.Anchored = true  -- ยืนนิ่งกับที่ตลอด
        end
        model.Parent = plot
    end)
    receptionistBusy[plot] = nil
    if not ok then warn("[GuestService] ensureReceptionist error: " .. tostring(err)) end
end

-- 🚶 เสียลูกค้า "ก่อนเข้าห้อง" (เจรจาไม่สำเร็จ / ไม่มีห้อง VIP) → เดินกลับออกไปทางเดิมแล้วค่อยหาย
--    (ไม่จางหายคาที่หน้าพนักงาน — ให้ดูเป็นธรรมชาติเหมือนเดินออกจากโรงแรมไปเอง)
--    ตอนนี้ลูกค้ายืน "บนพื้น" แถวเคาน์เตอร์อยู่แล้ว จึงเดินตรงออกได้เลย ไม่ต้องลงจากต้น/ใช้ลิฟต์
local function leaveWithoutRoom(model, plot)
    if model.Parent == nil then return end
    setGuestLabel(model, "🚶 Leaving")
    local exitPos = guestSpawnPos(plot) + Vector3.new(math.random(-3, 3), 0, math.random(-3, 3))
    local function exitDistH()
        local hrp = model:FindFirstChild("HumanoidRootPart")
        if not hrp then return math.huge end
        return (Vector3.new(hrp.Position.X, 0, hrp.Position.Z) - Vector3.new(exitPos.X, 0, exitPos.Z)).Magnitude
    end
    local bestD, noProg = exitDistH(), 0
    for _ = 1, 6 do                      -- progress-based กันค้าง (เหมือน fallback ขาออกปกติ)
        if model.Parent == nil then return end
        if exitDistH() <= 14 then break end
        walkTo(model, exitPos, 12)
        local d = exitDistH()
        if d < bestD - 3 then bestD = d; noProg = 0 else noProg = noProg + 1 end
        if noProg >= 3 then break end
    end
    if model.Parent == nil then return end
    if exitDistH() > 18 then             -- เดินไม่ถึงในงบเวลา → วาร์ปกันค้าง แล้วค่อยหาย
        local hrp = model:FindFirstChild("HumanoidRootPart")
        if hrp then hrp.CFrame = CFrame.new(exitPos + Vector3.new(0, 2, 0)) end
    end
    fadeModel(model, 1, 0.5)
    local bb = model:FindFirstChild("GuestBB", true)
    if bb then bb.Enabled = false end
    task.wait(0.5)
end

local function spawnGuest(entry, guestType)
    local plot, player = entry.plot, entry.player
    local plotIdx = tonumber(plot.Name:match("%d+")) or 0

    -- 🎟 จองสล็อตงบ "ก่อน" จะมีการยิลด์ใดๆ (makeGuestModel โหลดอวตาร์จริง = ยิลด์ยาว)
    --    เดิมลงทะเบียน activeByPlot หลังโหลดเสร็จ → master loop รอบถัดไป (ทุก 0.5s) นับไม่เห็นคนที่กำลังโหลด
    --    แล้ว spawn ทับซ้อน ⇒ active ทะลุงบ (harness full3: active 11 / งบ 10 จำนวน 32 ครั้ง)
    --    จองด้วยคีย์ชั่วคราว แล้วสลับเป็น gid จริงตอนโมเดลเกิด — คืนสล็อตทันทีถ้า spawn ไม่สำเร็จ
    if not activeByPlot[plotIdx] then activeByPlot[plotIdx] = {} end
    guestCounter += 1
    local reserveKey = "R"..guestCounter   -- คนละ namespace กับ gid ("G"..n) จึงชนกันไม่ได้
    activeByPlot[plotIdx][reserveKey] = guestType.id
    local function releaseReserve()
        if activeByPlot[plotIdx] then activeByPlot[plotIdx][reserveKey] = nil end
    end

    -- หาห้องเป้าหมาย (grade ตรง) — ไม่สนว่าง แค่เช็คว่ามีห้องประเภทนี้ในแปลงไหม
    local slotId, pad = findTargetSlot(plot, guestType)
    if not slotId then releaseReserve(); return end  -- ไม่มีห้องเกรดนี้เลยในแปลง -> ไม่ spawn

    local base = plot:FindFirstChild("Base")
    -- เกิดบนพื้นโล่งหน้าบันได (สแกนพ้นฐานต้น — L5 ต้นใหญ่จะเลื่อนจุดเกิดออกไม่ให้เกิดในเนื้อบันได)
    local spawnJitter = Vector3.new(math.random(-3,3), 0, math.random(-3,3))
    local spawnPos = (base and guestSpawnPos(plot) or Vector3.new(0,5,0)) + spawnJitter

    local model, gid = makeGuestModel(guestType, spawnPos)
    guestModels[gid] = model
    model:SetAttribute("OwnerPlotIdx", plotIdx)  -- ติดเจ้าของแปลงไว้บนโมเดล — ให้ ResetPlot กวาดลูกค้าทุกคนของแปลงได้แม้อยู่ระหว่างเดินกลับ (ไม่อยู่ใน state table แล้ว)
    model:SetAttribute("GuestType", guestType.id)  -- ชนิดลูกค้า (normal/vip/premium) — ใช้ดูสถิติ/ดีบัก
    -- 💕 คู่รัก: เกิดเป็น "คู่" — สร้างเพื่อนอีก 1 ตัวเดินตาม แต่ **นับเป็นลูกค้า 1 คน** ในทุกระบบ
    --    (ไม่ลงทะเบียน activeByPlot/guestsByPlot → ไม่กินงบลูกค้า ไม่ยึดห้องเพิ่ม ไม่จ่ายเงินซ้ำ)
    if guestType.spawnPartner then
        task.spawn(function()
            local partner = makeGuestModel(guestType, spawnPos + Vector3.new(3, 0, 0))
            if model.Parent == nil then partner:Destroy(); return end   -- ตัวหลักหายไประหว่างโหลดอวตาร
            partner.Name = "Partner_" .. gid
            partner:SetAttribute("OwnerPlotIdx", plotIdx)   -- ให้ ResetPlot กวาดด้วยตอนอัปเกรดต้น
            partner:SetAttribute("IsPartner", true)
            local pbb = partner:FindFirstChild("GuestBB", true)
            if pbb then pbb.Enabled = false end             -- ป้ายมีอันเดียว (เหนือตัวหลัก)
            local phum = partner:FindFirstChildWhichIsA("Humanoid")
            if phum then phum.WalkSpeed = 18 end   -- เร็วกว่าตัวหลัก (16) นิดหน่อยให้ตามทัน
            -- ชิ้นอ้างอิงความโปร่งใสของตัวหลัก (ซิงก์ตอน fade เข้า/ออกห้อง)
            local refPart = model:FindFirstChild("UpperTorso") or model:FindFirstChild("Torso")
                or model:FindFirstChildWhichIsA("BasePart")
            while partner.Parent and model.Parent do
                local mh = model:FindFirstChild("HumanoidRootPart")
                local ph = partner:FindFirstChild("HumanoidRootPart")
                if mh and ph then
                    local target = mh.CFrame * CFrame.new(3.2, 0, 0.6)   -- ยืนเคียงข้างทางขวา
                    local dist = (ph.Position - target.Position).Magnitude
                    if dist > 14 then ph.CFrame = target                  -- หลุด/ตัวหลักวาร์ป (ลิฟต์/เข้าห้อง) → ตามทันที
                    elseif dist > 1.5 and phum then phum:MoveTo(target.Position) end  -- เดินตาม (เล่นอนิเมชันเอง)
                end
                if refPart then
                    local t = refPart.Transparency
                    for _, p in ipairs(partner:GetDescendants()) do
                        if p:IsA("BasePart") and p.Name ~= "HumanoidRootPart" then p.Transparency = t end
                    end
                end
                task.wait(0.15)
            end
            if partner.Parent then partner:Destroy() end   -- ตัวหลักหาย → คู่หายตาม
        end)
    end

    if not guestsByPlot[plotIdx] then guestsByPlot[plotIdx] = {} end
    if not queueByPlot[plotIdx] then queueByPlot[plotIdx] = {} end
    if not activeByPlot[plotIdx] then activeByPlot[plotIdx] = {} end
    activeByPlot[plotIdx][gid] = guestType.id   -- นับทันที (เก็บ typeId เพื่อนับแยกประเภท) กันสปอนซ้ำระหว่างเดิน
    releaseReserve()   -- สลับคีย์จอง → gid จริง: ใส่ก่อนถอน จึงไม่มีจังหวะไหนที่คนนี้ "นับหาย" ไปจากงบ

    task.spawn(function()
        local function cleanupActive()
            if activeByPlot[plotIdx] then activeByPlot[plotIdx][gid] = nil end
        end

        local function body()
            -- ===== ทุกคนต้องเช็คอินกับพนักงานต้อนรับก่อน =====
            ensureReceptionist(plot)
            local rq = receptionQueue[plotIdx]
            if not rq then rq = {}; receptionQueue[plotIdx] = rq end
            if not reservedByPlot[plotIdx] then reservedByPlot[plotIdx] = {} end

            -- 🔁 retry loop (safety กัน deadlock): ถ้ารอห้องนานเกิน PIPELINE_WAIT_MAX (คนเก่าค้าง)
            -- → ปล่อยจอง + วนกลับเข้าคิวใหม่ (re-queue — ลูกค้าไม่หายไป, ไม่บล็อก cap ถาวร)
            while true do
            table.insert(rq, gid)
            setGuestLabel(model, "⏳ Waiting to check in")
            syncQueueCount(player, plotIdx)

            local assignedSlotId, assignedPad = nil, nil
            local lastQueueIdx = nil
            while true do
                if model.Parent == nil then
                    local idx = table.find(rq, gid); if idx then table.remove(rq, idx) end
                    syncQueueCount(player, plotIdx)
                    return
                end
                local myIdx = table.find(rq, gid) or 1
                if myIdx ~= lastQueueIdx then
                    lastQueueIdx = myIdx
                    walkTo(model, receptionQueuePos(plot, myIdx), 6)
                end
                if myIdx == 1 then
                    -- หัวคิว: พนักงานเช็คห้องว่างที่เกรดตรงความต้องการ (ไม่มีคนพัก + ไม่ถูกจอง)
                    -- 🛠️ พนักงานเช็คห้องตามสเปคชนิดลูกค้า (คลาส VIP/ธรรมดา + เกรด) + pipeline + เจรจา
                    -- state อาจถูกล้างระหว่างนี้ (ผู้เล่นออก → ReleasePlot) → เลิกอย่างสุภาพ ไม่ index nil
                    if not guestsByPlot[plotIdx] or not reservedByPlot[plotIdx] then return end
                    local directFree, directSoon, stdFree = {}, {}, {}
                    local slots = plot:FindFirstChild("Slots")
                    local lead = pipelineLead(plot)
                    if slots then
                        for _, p2 in ipairs(slots:GetChildren()) do
                            if p2:IsA("BasePart") then
                                local sid = p2:GetAttribute("SlotId")
                                local g2 = p2:GetAttribute("Grade")
                                if sid and g2 and not reservedByPlot[plotIdx][sid] then
                                    local occ = guestsByPlot[plotIdx][sid]
                                    if directMatch(guestType, p2, g2) then
                                        if not occ then
                                            table.insert(directFree, { slotId = sid, pad = p2 })
                                        elseif occ.checkoutAt and (occ.checkoutAt - os.time()) <= lead then
                                            table.insert(directSoon, { slotId = sid, pad = p2 })
                                        end
                                    elseif guestType.class == "vip" and guestType.fallback == "negotiate"
                                        and (not padIsVip(p2)) and (not occ) then
                                        table.insert(stdFree, { slotId = sid, pad = p2, grade = g2 })  -- ห้องธรรมดาว่าง = เป้าเจรจา
                                    end
                                end
                            end
                        end
                    end

                    if #directFree > 0 then
                        local pick = directFree[math.random(1, #directFree)]
                        assignedSlotId, assignedPad = pick.slotId, pick.pad
                        reservedByPlot[plotIdx][assignedSlotId] = gid
                        table.remove(rq, 1); syncQueueCount(player, plotIdx); break
                    elseif #directSoon > 0 then
                        local pick = directSoon[math.random(1, #directSoon)]
                        assignedSlotId, assignedPad = pick.slotId, pick.pad
                        reservedByPlot[plotIdx][assignedSlotId] = gid
                        table.remove(rq, 1); syncQueueCount(player, plotIdx); break
                    elseif guestType.fallback == "negotiate" and #stdFree > 0 then
                        -- 💬 เจรจา: สุ่มครั้งเดียวกับห้องธรรมดา "เกรดสูงสุด" ที่ว่าง
                        local best = stdFree[1]
                        for _, c in ipairs(stdFree) do if c.grade > best.grade then best = c end end
                        reservedByPlot[plotIdx][best.slotId] = gid   -- กันคนอื่นแย่งระหว่างเจรจา
                        table.remove(rq, 1); syncQueueCount(player, plotIdx)
                        setGuestLabel(model, "💬 Negotiating...")
                        task.wait(1)
                        if model.Parent == nil then reservedByPlot[plotIdx][best.slotId] = nil; return end
                        local chance = math.clamp(
                            (Config.NegotiateBaseChance or 0.05)
                            + best.grade * (Config.NegotiatePerGrade or 0.06)
                            + (guestType.negotiateBonus or 0),
                            0, (Config.NegotiateMaxChance or 0.9))
                        if math.random() < chance then
                            assignedSlotId, assignedPad = best.slotId, best.pad
                            setGuestLabel(model, "😊 Deal accepted!")
                            break   -- สำเร็จ → เข้าห้องธรรมดานั้น (จ่ายเรตธรรมดา)
                        else
                            reservedByPlot[plotIdx][best.slotId] = nil
                            setGuestLabel(model, "😞 Negotiation failed")
                            task.wait(1)
                            leaveWithoutRoom(model, plot)   -- เดินกลับจุดเกิดแล้วค่อยหาย
                            return   -- เสียลูกค้า
                        end
                    elseif guestType.fallback == "none" then
                        -- 🌟 เซเลบ: ไม่มีห้อง VIP ว่าง/จะว่าง → เสียลูกค้าทันที (ไม่รอ ไม่เจรจา)
                        table.remove(rq, 1); syncQueueCount(player, plotIdx)
                        setGuestLabel(model, "😞 No VIP room")
                        task.wait(1)
                        leaveWithoutRoom(model, plot)   -- เดินกลับจุดเกิดแล้วค่อยหาย
                        return
                    end
                end
                task.wait(1.2)  -- ไม่มีห้องว่าง -> รอคิวต่อ เช็คซ้ำทุก 1.2 วิ
            end

            -- ⚠️ ต้องตั้งป้าย "หลัง" assign เท่านั้น — ก่อนหน้านี้ pad ยังเป็นห้องเป้าหมายตอน spawn (ไม่ใช่ห้องที่ได้จริง)
            slotId, pad = assignedSlotId, assignedPad
            setGuestLabel(model, "🚶 Going to " .. roomLabel(pad))

            -- เช็คอินเสร็จ: เดินบนพื้นไปหน้าบันได (ห่างตีนบันได ~10 studs) ก่อน แล้วค่อยเริ่มขึ้นบันไดตามทางจนถึงห้อง
            local baseP = plot:FindFirstChild("Base")
            if baseP then
                model:SetAttribute("Phase", "1-stair")
                walkTo(model, stairFrontPos(plot), 8)   -- หน้าบันได ห่างตีนบันได 20 studs (หมุนตาม faceAngle) ก่อน pathfinding ขึ้น
                if model.Parent == nil then reservedByPlot[plotIdx][slotId] = nil; return end
            end

            -- 🛄 ห้องชั้น 2+ = ใช้ลิฟต์: เดินเข้าลิฟต์พื้น → วาร์ปจุดจอด → เดินไปห้อง (ชั้นเดียวกัน navmesh ถึง)
            local elevUp = guestElevatorPlan(plot, pad)
            if elevUp then
                model:SetAttribute("Phase", "2-elev")
                if elevUp.ground then walkTo(model, elevUp.ground, 6) end
                if model.Parent == nil then reservedByPlot[plotIdx][slotId] = nil; return end
                local hrpUp = model:FindFirstChild("HumanoidRootPart")
                if hrpUp then hrpUp.CFrame = CFrame.new(elevUp.stopPos); task.wait(0.2) end
            end

            -- เดินขึ้นไปหน้าห้องที่ได้รับมอบหมาย
            model:SetAttribute("Phase", "3-walkUp")
            walkToPadFront(model, pad)
            if model.Parent == nil then
                reservedByPlot[plotIdx][slotId] = nil
                return
            end

            -- pipeline: ถ้าถูกจองล่วงหน้าตอนคนเก่ายังไม่เช็คเอาท์ ให้ยืนรอหน้าห้องจนห้องว่างจริง
            -- (ห้ามเขียน guestsByPlot ทับคนเก่าเด็ดขาด — checkout ของเขาจะล้าง entry ของเราทิ้ง)
            local roomReady = true
            if guestsByPlot[plotIdx][slotId] then
                setGuestLabel(model, "🚪 Waiting for room")
                model:SetAttribute("Phase", "4-wait")
                -- ยืนรอห้องว่าง — มี safety timeout: เกิน PIPELINE_WAIT_MAX (คนเก่าค้างผิดปกติ) → re-queue
                local waitStart = os.clock()
                while guestsByPlot[plotIdx][slotId] do
                    if model.Parent == nil then
                        reservedByPlot[plotIdx][slotId] = nil
                        return
                    end
                    if os.clock() - waitStart > PIPELINE_WAIT_MAX then roomReady = false; break end
                    task.wait(0.3)
                end
            end

            if roomReady then
                setGuestLabel(model, "🚶 Going to " .. roomLabel(pad))
                break   -- ✅ ได้ห้อง → ออกจาก retry loop ไปเข้าห้อง
            end

            -- ⏱️ timeout: ห้องไม่ว่างสักที (คนเก่าค้าง) → ปล่อยจอง + วนกลับเข้าคิวใหม่ (assignment เลือกห้องอื่น/เดิม)
            reservedByPlot[plotIdx][slotId] = nil
            end   -- ปิด retry loop

            -- จองช่อง + เข้าห้อง
            local grade = pad:GetAttribute("Grade") or 1
            local tier  = pad:GetAttribute("Tier") or 1
            local def   = RoomDefs.Get(grade)
            -- ⏱️ เวลาพัก scale ตามระดับต้นไม้ — ต้นสูง = เดินทางนาน ถ้าพักเท่าเดิมจะเสียเวลาไปกับ transit เกินไป
            --    (ผลพลอยได้: รายได้/คน เพิ่มตามด้วย เพราะ pay = income × stayTime × rate)
            local lvStay = plot:GetAttribute("TreeLevel") or 1
            local stayMult = (Config.GuestStayByTree or {})[lvStay] or 1
            local stayTime = math.max(1, math.floor(math.random(guestType.stayMin, guestType.stayMax) * stayMult))

            guestsByPlot[plotIdx][slotId] = {
                id=gid, typeId=guestType.id, grade=grade, tier=tier,
                checkoutAt = os.time() + stayTime, stayTime=stayTime,
            }
            reservedByPlot[plotIdx][slotId] = nil  -- เข้าห้องจริงแล้ว ยกเลิกสถานะจอง
            syncGuestsToPlayer(player, plotIdx)

            model:SetAttribute("Phase", "5-in")
            enterRoom(model, pad)
            -- ไม่ล้าง active ตรงนี้แล้ว: ให้ activeByPlot ครอบคลุมทั้งวงจรชีวิต (เดิน/รอคิว/ในห้อง/เดินกลับ)
            -- เพื่อให้เพดาน cap สะท้อนจำนวน NPC จริงในแปลง (ล้างครั้งเดียวตอนจบ coroutine)
            task.wait(stayTime)

            if model.Parent == nil then
                if guestsByPlot[plotIdx] then guestsByPlot[plotIdx][slotId]=nil end
                return
            end

            -- checkout
            local payment = 0
            if def then
                local roomVip = padIsVip(pad)
                local rate = roomVip and (guestType.payVip or guestType.payStandard or 0)
                    or (guestType.payStandard or guestType.payVip or 0)
                payment = math.floor(Economy.RoomIncome(def, tier) * stayTime * rate)
            end
            local profile = DataService.Get(player)
            if profile then
                EconomyService.AddCash(profile, payment)   -- dl-016: ผ่านด่าน NaN/inf/ติดลบ จุดเดียว (เดิมเขียน profile.Cash ตรง)
                -- dl-017: ส่ง IncomePerSec ค่าเดียวกับ EconomyService tick (เดิมยิง 0 ทับ → HUD กระพริบ +$0/s ทุก checkout)
                SyncData:FireClient(player, { Cash=profile.Cash, IncomePerSec=profile.Plot and Economy.TotalIncome(profile.Plot.Slots, RoomDefs) or nil })
                GuestPaid:FireClient(player, {
                    emoji=guestType.emoji, name=guestType.name,
                    amount=payment, grade=grade,
                })
                Notify:FireClient(player, string.format(
                    "%s %s checkout — +$%s",
                    guestType.emoji, guestType.name, NumberFormat.Abbreviate(payment)
                ))
            end

            if guestsByPlot[plotIdx] then guestsByPlot[plotIdx][slotId]=nil end
            syncGuestsToPlayer(player, plotIdx)

            exitRoom(model, pad, guestType)              -- ปรากฏตัวกลางห้อง
            if model.Parent == nil then return end
            walkOutOfRoom(model, pad)                    -- เดินทะลุประตูออกมาหน้าห้อง (ทางเดียวกับที่เข้ามา)
            if model.Parent == nil then return end

            -- ความเร็วขาลง = 12 (ช้ากว่าขาขึ้น 16) ลด corner-cut ตอนเลี้ยวโค้งบันได
            local humDown = model:FindFirstChildWhichIsA("Humanoid")
            if humDown then humDown.WalkSpeed = 12 end   -- ขาลง 12 (ช้ากว่าขาขึ้น) กันตกจากต้นไม้
    setGuestLabel(model, "🚶 Leaving")

            -- เดินกลับลงหน้าบันได ด้วย pathfinding (navmesh พาลงบันไดเดิม + EdgeCost กันตกขอบ) —
            -- ปลอดภัยกว่า breadcrumb straight-line ที่ตัดมุมบันไดแล้วตก (ทางลงต้นไม้ = เส้นเดียวกับขาขึ้นโดยธรรมชาติ)
            -- ทางออก = จุด spawn ของลูกค้าเอง (หมุนตาม faceAngle, หน้าบันไดสุดขอบ plot)
            local exitPos = guestSpawnPos(plot) + Vector3.new(math.random(-3,3), 0, math.random(-3,3))
            local function exitDistH()
                local hrp = model:FindFirstChild("HumanoidRootPart")
                if not hrp then return math.huge end
                return (Vector3.new(hrp.Position.X, 0, hrp.Position.Z) - Vector3.new(exitPos.X, 0, exitPos.Z)).Magnitude
            end
            -- 🛄 ห้องชั้น 2+ = ลงลิฟต์: เดินไปแท่นวาปชั้น → วาร์ปลงพื้น (ข้าม walkDownReversed ที่ปีนลงไม่ได้)
            local elevDown = guestElevatorPlan(plot, pad)
            local reached
            if elevDown then
                walkTo(model, elevDown.stopPos, 6)
                if model.Parent == nil then return end
                local hrpDn = model:FindFirstChild("HumanoidRootPart")
                if hrpDn and elevDown.ground then hrpDn.CFrame = CFrame.new(elevDown.ground); task.wait(0.2) end
                reached = false   -- ลงพื้นแล้ว → ให้ loop ข้างล่างเดินไป exit ตรงๆ
            else
                -- ชั้น 1: เดินลง "ย้อน path ขาขึ้น" (ใช้บันไดเหมือนตอนขึ้น)
                reached = walkDownReversed(model, exitPos, doorPos(pad))
            end
            if not reached then
                -- fallback: ย้อนไม่สำเร็จ (คำนวณ/เดินไม่ครบ) → progress-based เดินตรง กันค้าง
                local bestD = exitDistH(); local noProg = 0
                for attempt = 1, 10 do
                    if model.Parent == nil then return end
                    if exitDistH() <= 14 then break end
                    walkTo(model, exitPos, 15)
                    local d = exitDistH()
                    if d < bestD - 3 then bestD = d; noProg = 0 else noProg = noProg + 1 end
                    if noProg >= 4 then break end
                end
            end
            reached = exitDistH() <= 18
            if model.Parent then
                if not reached then
                    -- เดินไม่ทันภายในงบเวลา (เช่น เส้นทางซับซ้อน/ไกลเกิน) -> teleport ไปจุดหมายกันค้าง
                    local hrp2 = model:FindFirstChild("HumanoidRootPart")
                    if hrp2 then hrp2.CFrame = CFrame.new(exitPos + Vector3.new(0, 2, 0)) end
                end
                fadeModel(model, 1, 0.5)
                local bb2 = model:FindFirstChild("GuestBB", true)
                if bb2 then bb2.Enabled = false end
                task.wait(0.5)
            end
        end

        local ok, err = pcall(body)
        if not ok then warn("[GuestService] guest error: "..tostring(err)) end
        cleanupActive()
        if guestsByPlot[plotIdx] and guestsByPlot[plotIdx][slotId] and guestsByPlot[plotIdx][slotId].id == gid then
            guestsByPlot[plotIdx][slotId] = nil
            syncGuestsToPlayer(player, plotIdx)
        end
        if model.Parent then model:Destroy() end
        guestModels[gid] = nil
    end)
end

function GuestService.OnPlayerReady(player, profile) end

-- ===== รีเซ็ตลูกค้า+NPC ของแปลง (เรียกตอนอัปเกรดต้นไม้) =====
-- ทำลายลูกค้าทุกคนของแปลงนี้ (กำลังเดิน/รอคิว/อยู่ในห้อง) + ล้าง state + สร้างพนักงานต้อนรับใหม่ให้ยืนตำแหน่งถูก
-- เหตุผล: ตอนอัปเกรด rebuildTreeForLevel จะทำลาย Tree/SlotPad เก่า ถ้าลูกค้ายังอ้างถึง pad เก่า/อยู่บนกิ่งเก่า จะค้าง/ตก/บัค
function GuestService.ResetPlot(plot)
    if not plot then return end
    local plotIdx = tonumber(plot.Name:match("%d+")) or 0

    -- รวบรวม gid ของทุกคนในแปลงนี้ (คนเดิน+รอคิว+อยู่ในห้อง)
    local gids = {}
    if activeByPlot[plotIdx] then for gid in pairs(activeByPlot[plotIdx]) do gids[gid] = true end end
    if guestsByPlot[plotIdx] then for _, g in pairs(guestsByPlot[plotIdx]) do if g and g.id then gids[g.id] = true end end end
    if receptionQueue[plotIdx] then for _, gid in ipairs(receptionQueue[plotIdx]) do gids[gid] = true end end
    if queueByPlot[plotIdx] then for _, q in pairs(queueByPlot[plotIdx]) do for _, gid in ipairs(q) do gids[gid] = true end end end

    -- ทำลายโมเดลลูกค้าทั้งหมด (coroutine ของแต่ละคนจะเห็น model.Parent==nil แล้ว return เองอย่างปลอดภัย)
    for gid in pairs(gids) do
        local m = guestModels[gid]
        if m then m:Destroy() end
        guestModels[gid] = nil
    end

    -- กวาดจาก workspace โดยตรงด้วย attribute OwnerPlotIdx: จับลูกค้าที่หลุดจาก state table แล้ว
    -- (โดยเฉพาะคนเช็คเอาท์แล้วกำลังเดินกลับ — activeByPlot ล้างตอนเข้าห้อง, guestsByPlot ล้างตอน checkout จึงไม่เหลือใน state)
    for _, m in ipairs(workspace:GetChildren()) do
        if m:IsA("Model") and m:GetAttribute("OwnerPlotIdx") == plotIdx then
            m:Destroy()
        end
    end

    -- ล้าง state ทั้งหมดของแปลง
    guestsByPlot[plotIdx] = {}
    queueByPlot[plotIdx]  = {}
    activeByPlot[plotIdx] = {}
    receptionQueue[plotIdx] = {}
    reservedByPlot[plotIdx] = {}

    -- อัปเดต UI เจ้าของแปลง (คิว=0, ไม่มีแขกในห้อง)
    local player = Players:GetPlayerByUserId(plot:GetAttribute("OwnerId") or 0)
    if player then
        syncGuestsToPlayer(player, plotIdx)
        syncQueueCount(player, plotIdx)
    end

    -- สร้างพนักงานต้อนรับใหม่ให้ยืนตำแหน่งถูก (ตำแหน่ง base-relative คงเดิม แต่สร้างใหม่กัน physics ค้างหลัง rebuild)
    local oldRec = plot:FindFirstChild("Receptionist")
    if oldRec then oldRec:Destroy() end
    ensureReceptionist(plot)
end

-- รีตำแหน่งพนักงานต้อนรับ (เรียกหลังอัปเกรดต้นไม้ = ต้นใหม่สร้างเสร็จแล้ว → raycast หาพื้นโล่งตามต้นใหม่)
function GuestService.RepositionReceptionist(plot)
    if not plot then return end
    -- ✅ ย้ายตัวเดิมแทนการ destroy+สร้างใหม่ (สร้างใหม่ = yield = เสี่ยงซ้อนกับตัวที่ ResetPlot กำลังสร้าง)
    local rec = plot:FindFirstChild("Receptionist")
    if rec then
        local hrp = rec:FindFirstChild("HumanoidRootPart")
        if hrp then
            local fa = plot:GetAttribute("HotelFaceAngle") or 0
            hrp.CFrame = CFrame.new(receptionAnchorPos(plot)) * CFrame.Angles(0, fa, 0)
        end
        return
    end
    ensureReceptionist(plot)   -- ไม่มีตัวเดิม (หรือกำลังสร้างอยู่ — lock กันซ้อนให้แล้ว)
end

function GuestService.Init()
    -- pre-warm pool อวตาร์จริงตั้งแต่เริ่มเซิร์ฟเวอร์ (โหลด background หลายตัวพร้อมกัน ไม่บล็อก)
    for i = 1, 5 do growAvatarPoolAsync() end

    -- 🔧 DEBUG (Studio): DbgLoad — set Grade SS (8 = เกรดสูงสุด) ทุก pad + Invalidate (heavy-load test)
    local RunService = game:GetService("RunService")
    if RunService:IsStudio() then   -- dl-018: ไม่สร้าง remote นี้ในเกมจริงเลย (เดิมสร้างนอก guard → exploiter เห็น/ยิงได้)
        local rem = game.ReplicatedStorage.Remotes:FindFirstChild("DbgLoad") or Instance.new("RemoteEvent")
        rem.Name = "DbgLoad"; rem.Parent = game.ReplicatedStorage.Remotes
        rem.OnServerEvent:Connect(function(plr)
            if not RunService:IsStudio() then return end
            local plot
            for _, p in ipairs(workspace.Plots:GetChildren()) do
                if p:GetAttribute("OwnerId") == plr.UserId then plot = p break end
            end
            if not plot then return end
            -- 🏠 วาง "ห้องจริง" ผ่าน PlotService (ได้ RoomVisual + ประตู + Room.Height ครบเหมือนผู้เล่นวางเอง)
            --    เดิมตั้งแค่ attribute Grade/Tier → ไม่มีโมเดลห้อง = เทสในสภาพที่ไม่มีผนัง/ประตูจริง (แก้ 2026-08-20)
            --    require แบบ lazy ตรงนี้ (ไม่ใช่หัวไฟล์) เพราะ PlotService require GuestService อยู่แล้ว = กัน circular
            local PlotSvc = require(script.Parent.PlotService)
            -- ปลดล็อกทุกช่องก่อน (เครื่องมือเทส — เตรียมสภาพให้ครบเหมือนโรงแรมเต็มระดับ)
            local prof = DataService.Get(plr)
            if prof and prof.Plot then
                local lv = plot:GetAttribute("TreeLevel") or 1
                local maxSlots = (Config.SlotsPerTreeLevel or {})[lv] or Config.SlotsPerPlot or 6
                prof.Plot.UnlockedSlots = math.max(prof.Plot.UnlockedSlots or 0, maxSlots)
                for _, pad in ipairs(plot.Slots:GetChildren()) do
                    if pad:GetAttribute("SlotId") then pad:SetAttribute("Locked", false) end
                end
            end
            local ids = {}
            for _, pad in ipairs(plot.Slots:GetChildren()) do
                local sid = pad:GetAttribute("SlotId")
                if sid and pad.Name:match("^SlotPad%d+$") then ids[#ids+1] = sid end
            end
            table.sort(ids, function(a, b)
                return (tonumber(a:match("%d+")) or 0) < (tonumber(b:match("%d+")) or 0)
            end)
            local n = 0
            for k, sid in ipairs(ids) do
                -- หมุนใช้โมเดลห้องให้ครบทุกแบบ (id ต้องตรงชื่อ instance ใน RoomModels)
                local modelId = RoomModelDefs.List[((k - 1) % #RoomModelDefs.List) + 1].id
                PlotSvc.RequestPlaceRoom(plr, sid, "8_" .. modelId)
                n = n + 1
                if k % 8 == 0 then task.wait() end   -- แบ่งเฟรม กันค้างตอน 66 ห้อง
            end
            Reputation.Invalidate(plot)
            print("[DbgLoad] SS x"..n.." + Invalidate")
        end)
    end  -- if RunService:IsStudio()

    -- master loop: spawn ต่อแปลงตามชื่อเสียง (ตัวจับเวลาแยกต่อแปลงต่อชนิด)
    -- ชื่อเสียงสูง → spawn เร็วขึ้น (effect 1), ปลดล็อกชนิดเกรดสูง (effect 2), เกรดสูงมาถี่ขึ้น (effect 3 ผ่าน repAffinity)
    task.spawn(function()
        local nextSpawn = {}  -- [plotIdx][typeId] = os.clock() ครั้งถัดไปที่จะ spawn
        local lastRep = {}    -- [plotIdx] = ค่า rep ล่าสุดที่ sync (ส่งเฉพาะตอนเปลี่ยน)
        local lastReserved = {}  -- [plotIdx] = key ห้องที่ถูกจองล่าสุด (ส่งเฉพาะตอนเปลี่ยน)
        while true do
            task.wait(0.5)
            for _, entry in ipairs(getOwnedPlots()) do
                local plot = entry.plot
                local plotIdx = tonumber(plot.Name:match("%d+")) or 0
                local rep = Reputation.ComputeFromPlot(plot)
                -- sync ชื่อเสียงไป UI เมื่อค่าเปลี่ยน (ครอบคลุมทั้งวาง/ขาย/อัปเกรดห้อง/อัปเกรดต้น)
                if lastRep[plotIdx] ~= rep then
                    lastRep[plotIdx] = rep
                    SyncData:FireClient(entry.player, { Reputation = rep })
                end
                -- sync จำนวนลูกค้า (activeByPlot = ทั้งวงจรชีวิต) เมื่อเปลี่ยน
                local gcount = 0
                if activeByPlot[plotIdx] then for _ in pairs(activeByPlot[plotIdx]) do gcount = gcount + 1 end end
                if plot:GetAttribute("LastGuestCount") ~= gcount then
                    plot:SetAttribute("LastGuestCount", gcount)
                    SyncData:FireClient(entry.player, { GuestCount = gcount })
                end
                -- sync ห้องที่ถูกจอง (ลูกค้ากำลังเดินขึ้น ยังไม่เข้าห้อง) → แถบสถานะโชว์ "ถูกจอง"
                local resvSet, resvKey = {}, ""
                if reservedByPlot[plotIdx] then
                    local ks = {}
                    for sid in pairs(reservedByPlot[plotIdx]) do resvSet[sid] = true; ks[#ks+1] = sid end
                    table.sort(ks); resvKey = table.concat(ks, ",")
                end
                if lastReserved[plotIdx] ~= resvKey then
                    lastReserved[plotIdx] = resvKey
                    SyncReserved:FireClient(entry.player, plotIdx, resvSet)
                end
                local spawnMult = Reputation.SpawnMult(rep)
                -- 🎯 งบลูกค้า "รวมทุกชนิด" ต่อแปลง (แทน cap ต่อชนิดเดิม ที่ ×7 ชนิด = NPC ระเบิด)
                --    ผูกกับจำนวนห้องจริง + ระดับต้น (ต้นสูงเดินนาน ต้องการคนมากขึ้นเพื่อ occupancy เท่ากัน)
                local roomCount = Reputation.RoomCountFromPlot(plot)
                local budget = Reputation.GuestBudget(rep, roomCount, plot:GetAttribute("TreeLevel") or 1)
                local shareCap = Reputation.TypeShareCap(budget)   -- กันชนิดเดียวยึดงบหมด
                local totalActive, byType = 0, {}
                if activeByPlot[plotIdx] then
                    for _, tid in pairs(activeByPlot[plotIdx]) do
                        totalActive += 1
                        byType[tid] = (byType[tid] or 0) + 1
                    end
                end
                nextSpawn[plotIdx] = nextSpawn[plotIdx] or {}

                -- ⭐ P1: แจกสล็อตตาม "ค้างคิวนานสุด" ไม่ใช่ลำดับใน GuestDefs.Types (เดิม backpacker/normal หัวแถวกินงบหมด)
                --    รอบที่ 1 = เก็บชนิดที่ปลดล็อกแล้ว (rep ≥ minReputation) และถึงคิว พร้อมเวลาค้างคิว os.clock()-nt
                local dueList = {}
                for _, gt in ipairs(GuestDefs.Types) do
                    if rep >= (gt.minReputation or 0) then
                        -- effect 2: ปลดล็อกแล้ว
                        local nt = nextSpawn[plotIdx][gt.id]
                        if not nt then
                            nextSpawn[plotIdx][gt.id] = os.clock() + math.random() * gt.spawnInterval
                            nt = nextSpawn[plotIdx][gt.id]
                        end
                        local waited = os.clock() - nt
                        if waited >= 0 then dueList[#dueList + 1] = { gt = gt, waited = waited } end
                    else
                        nextSpawn[plotIdx][gt.id] = nil  -- ยังไม่ปลดล็อก: รีเซ็ตตัวจับเวลา
                    end
                end
                --    รอบที่ 2 = ค้างคิวนานสุดได้สล็อตก่อน — ชนิด interval ยาว (celebrity 60s) สะสมเวลาค้างได้มากกว่า จึงไม่อดตายท้ายแถว
                table.sort(dueList, function(a, b) return a.waited > b.waited end)
                for _, due in ipairs(dueList) do
                    local gt = due.gt
                    -- 🎯 เช็คงบ "ก่อน" แตะตัวจับเวลา — เดิมรีเซ็ต nextSpawn ทิ้งแม้งบเต็ม
                    --    ชนิดที่ถึงคิวตอนงบเต็มจึงเสียคิวฟรีไปอีก 1 interval เต็ม แล้วชนิดอื่นแย่งงบไปก่อน
                    --    = อาการ A ในรายงาน (premium/celebrity หายสลับกันทุกรอบ)
                    --    งบเต็ม = "ยังไม่ถึงคิว" เฉยๆ ไม่ใช่ "ใช้คิวไปแล้ว" → ปล่อย nt ค้างไว้ ลองใหม่รอบหน้า (0.5s)
                    -- activeByPlot ครอบคลุมทั้งวงจรชีวิตแล้ว (spawn→ทำลาย) จึงนับที่เดียว ไม่บวก guestsByPlot ซ้ำ
                    if totalActive < budget and (byType[gt.id] or 0) < shareCap then
                        -- effect 1+3: รอบถัดไป = interval / (spawnMult * affinity)
                        -- affinity โตตามชื่อเสียง (rep ต่ำ ≈ ไม่มีผล) — ตรง design: "ชื่อเสียงยิ่งสูง ลูกค้าเกรดสูงยิ่งมาถี่"
                        local affinity = Reputation.AffinityMult(rep, gt.repAffinity)
                        local eff = gt.spawnInterval / (spawnMult * affinity)
                        nextSpawn[plotIdx][gt.id] = os.clock() + eff + math.random() * 1.5   -- เลื่อนเฉพาะตอน spawn จริง
                        totalActive += 1                                   -- จองงบทันที (หลายชนิดในรอบเดียวไม่ทะลุ)
                        byType[gt.id] = (byType[gt.id] or 0) + 1
                        task.spawn(spawnGuest, entry, gt)
                    end
                end
            end
        end
    end)

    -- cleanup เมื่อผู้เล่นออก: ลบเฉพาะแขกของแปลงตัวเอง (ไม่กระทบคนอื่น)
    Players.PlayerRemoving:Connect(function(player)
        local plot
        for _, p in ipairs(workspace.Plots:GetChildren()) do
            if p:GetAttribute("OwnerId") == player.UserId then plot = p break end
        end
        if not plot then return end
        local plotIdx = tonumber(plot.Name:match("%d+")) or 0
        if guestsByPlot[plotIdx] then
            for slotId, g in pairs(guestsByPlot[plotIdx]) do
                local m = guestModels[g.id]; if m then m:Destroy() end
                guestModels[g.id] = nil
            end
            guestsByPlot[plotIdx] = {}   -- ⚠️ ตั้ง {} ไม่ใช่ nil — guest coroutine ที่ยังรันอยู่จะ index ต่อได้ (เดิม nil → error "index nil with 'slot1'")
        end
        if queueByPlot[plotIdx] then
            for slotId, q in pairs(queueByPlot[plotIdx]) do
                for _, gid in ipairs(q) do
                    local m = guestModels[gid]; if m then m:Destroy() end
                    guestModels[gid] = nil
                end
            end
            queueByPlot[plotIdx] = nil
        end
        activeByPlot[plotIdx] = nil
    end)
end

return GuestService
