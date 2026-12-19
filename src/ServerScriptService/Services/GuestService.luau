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
-- 📊 Telemetry (Guest Path Audit รอบ 3 · 2026-10-07): วัดอย่างเดียว ไม่เปลี่ยนพฤติกรรม path
--    ต่อตัว (attribute บนโมเดลลูกค้า/คู่): TeleportCount · RecoveryJumpCount · StuckSec · PathJumpCount · DesignWarpCount · PartnerTeleportCount · LastTeleport
--    รวม (attribute บน ModuleScript นี้): TotalTeleports · TotalRecoveryJumps · TotalExited · TotalDestroyedMidPath
--    ตอนจบทุกตัว print "[GuestTelemetry] ..." 1 บรรทัด (ให้รอบสังเกตอ่านจาก console)
local function telAdd(inst, key, n)
    if inst then inst:SetAttribute(key, (inst:GetAttribute(key) or 0) + (n or 1)) end
end
local function telTeleport(model, why)
    telAdd(model, "TeleportCount"); telAdd(script, "TotalTeleports")
    if model then model:SetAttribute("LastTeleport", why) end
end
local function telStuck(model, sec)
    telAdd(model, "StuckSec", math.floor((sec or 0) * 10 + 0.5) / 10)
end
local function telRecoveryJump(model, stuckSec)
    telAdd(model, "RecoveryJumpCount"); telAdd(script, "TotalRecoveryJumps")
    telStuck(model, stuckSec)
end

-- 🚶 นโยบายเดิน (CEO 7 ต.ค. 2026 · Guest Path Audit รอบ 5): วาร์ปได้ที่เดียวคือลิฟต์
--    R2 ติด (ไม่คืบ ≥4 วิ) → กระโดด "ไปข้างหน้า" ตาม waypoint ถัดไป (MoveTo + Jump ใน frame เดียวกัน แรงกระโดดปกติ) ≤ JUMP_TRIES ครั้ง ห่าง ≥ JUMP_GAP วิ
--    R3 ยังไม่คืบอีก → unstuck = ย้ายไป "waypoint ถัดไป" (พื้น +3) ไม่ใช่ปลายทาง · จด UnstuckCount/LastUnstuck + TotalUnstuck
--    ลิฟต์นับแยก: LiftCount (ต่อตัว) + TotalLifts (รวม) · DesignWarpCount คงนับเหมือนเดิม
local JUMP_TRIES, JUMP_GAP = 3, 2
local function telLift(model)
    telAdd(model, "LiftCount"); telAdd(model, "DesignWarpCount"); telAdd(script, "TotalLifts")
end
local function telUnstuck(model, why)
    telAdd(model, "UnstuckCount"); telAdd(script, "TotalUnstuck")
    if model then model:SetAttribute("LastUnstuck", why) end
end
local function unstuckTo(model, hrp, groundPos, why)
    telUnstuck(model, why)
    hrp.CFrame = CFrame.new(groundPos + Vector3.new(0, 3, 0))   -- R3: ข้ามสิ่งกีดขวางไป waypoint ถัดไปเท่านั้น
end
local function newStuck() return { tries = 0, lastJump = -math.huge } end
-- เรียกเมื่อไม่คืบเกิน 4 วิ: คืน "jump" (R2 ทำแล้ว) / "unstuck" (ครบ N ครั้ง ให้ caller ทำ R3) / nil (ยังไม่ครบช่วงห่าง)
-- 🧱 รอบ 7 (CEO 8 ต.ค. A.1+2): ตรวจขอบตก — ยิง ray ลงจาก 4 ทิศรอบ pos (±X, ±Z ห่าง r) · pos = ระดับ HRP (≈ เท้า+3) ⇒ ray ยาว 3+EDGE_DEPTH
--    ทิศใดไม่เจอพื้น (CanCollide) ภายใน EDGE_DEPTH stud ใต้เท้า = "ใกล้ขอบ" · คืน (ใกล้ขอบ?, ผลรวมเวกเตอร์ทิศที่มีพื้น, rp)
local EDGE_DIRS = { Vector3.new(1, 0, 0), Vector3.new(-1, 0, 0), Vector3.new(0, 0, 1), Vector3.new(0, 0, -1) }
local EDGE_JUMP_R, EDGE_TRAIL_R, EDGE_SHIFT, EDGE_DEPTH = 3, 2.5, 2, 8
local function hasFloor(pos, rp) return workspace:Raycast(pos, Vector3.new(0, -(3 + EDGE_DEPTH), 0), rp) ~= nil end
local function edgeProbe(model, pos, r)
    local rp = RaycastParams.new(); rp.FilterType = Enum.RaycastFilterType.Exclude
    rp.FilterDescendantsInstances = { model }; rp.RespectCanCollide = true
    local edge, sum = false, Vector3.zero
    for _, d in ipairs(EDGE_DIRS) do
        if hasFloor(pos + d * r, rp) then sum += d else edge = true end
    end
    return edge, sum, rp
end
local function stuckStep(st, model, hum, wpPos, stuckSec)
    if os.clock() - st.lastJump < JUMP_GAP then return nil end
    if st.tries < JUMP_TRIES then
        local hE = model:FindFirstChild("HumanoidRootPart")
        if hE and edgeProbe(model, hE.Position, EDGE_JUMP_R) then   -- 🧱 A1 รอบ 7: ใกล้ขอบตก → ไม่กระโดด ข้ามไป R3 (unstuckTo waypoint/crumb ถัดไป) ทันที
            local ph8 = model:GetAttribute("Phase")   -- 🧱 รอบ 8 (CEO 8 ต.ค. ข้อ 1 ข): A1 เฉพาะขาออก 6-out/7-exit (คู่ได้ Phase ของตัวหลักทุกรอบลูป) · ขาอื่น = กระโดดตามรอบ 6
            if ph8 == "6-out" or ph8 == "7-exit" then
                telAdd(model, "EdgeJumpSkipped"); telAdd(script, "TotalEdgeJumpSkipped")
                st.tries = 0; st.lastJump = os.clock()
                return "unstuck"
            end
            telAdd(model, "EdgeJumpSkippedUp"); telAdd(script, "TotalEdgeJumpSkippedUp")   -- 📊 รอบ 8: ใกล้ขอบแต่ไม่ใช่ขาออก → ไม่ skip กระโดดตามเดิม (นับต่อครั้งที่กระโดด)
        end
        st.tries += 1; st.lastJump = os.clock()
        hum:MoveTo(wpPos); hum.Jump = true
        telRecoveryJump(model, stuckSec)
        return "jump"
    end
    st.tries = 0; st.lastJump = os.clock()
    return "unstuck"
end
-- จุดกึ่งกลางห้องบนผิวแท่น (ก้อน Room ถ้ามี ไม่งั้นกลาง pad)
local function roomCentreGround(pad)
    local room = pad:FindFirstChild("Room")
    local c = room and room.Position or pad.Position
    return Vector3.new(c.X, pad.Position.Y + pad.Size.Y / 2, c.Z)
end
local function isAtRoomCentre(model, pad)
    local h = model:FindFirstChild("HumanoidRootPart"); if not h then return false end
    local c = roomCentreGround(pad)
    return Vector3.new(h.Position.X - c.X, 0, h.Position.Z - c.Z).Magnitude <= 2
end
-- เดินเส้นตรงสั้น (ทะลุประตู/ในห้อง) แบ่ง sub-waypoint ทุก 4 stud → R3 ก้าวข้ามได้ทีละช่วง ไม่วาร์ปถึงปลายทางรวดเดียว
-- goal = ตำแหน่งบนพื้น · คืน true เมื่อถึงในรัศมี radius (แนวราบ) · ตกต่ำกว่า minY → false
local function walkStraight(model, goal, radius, minY, why)
    local hum = model:FindFirstChildWhichIsA("Humanoid")
    local hrp = model:FindFirstChild("HumanoidRootPart")
    if not hum or not hrp then return false end
    local function dH(p)
        local h = model:FindFirstChild("HumanoidRootPart"); if not h then return math.huge end
        return Vector3.new(h.Position.X - p.X, 0, h.Position.Z - p.Z).Magnitude
    end
    local start = hrp.Position
    local flat = Vector3.new(goal.X - start.X, 0, goal.Z - start.Z)
    local n = math.max(1, math.ceil(flat.Magnitude / 4))
    local st = newStuck()
    for k = 1, n do
        local wpPos = (k == n) and goal or Vector3.new(start.X + flat.X * k / n, goal.Y, start.Z + flat.Z * k / n)
        local r = (k == n) and radius or 1.5
        hum:MoveTo(wpPos)
        local best, lastProg, t0, lastIssue = dH(wpPos), os.clock(), os.clock(), os.clock()
        while true do
            if model.Parent == nil then return false end
            local h = model:FindFirstChild("HumanoidRootPart"); if not h then return false end
            if minY and h.Position.Y < minY then return false end
            local d = dH(wpPos)
            if d <= r then break end
            if d < best - 1 then best = d; lastProg = os.clock(); st.tries = 0
            elseif os.clock() - lastProg > 4 then
                local act = stuckStep(st, model, hum, wpPos, os.clock() - lastProg)
                if act == "unstuck" then telStuck(model, os.clock() - lastProg); unstuckTo(model, h, wpPos, why); break end
            end
            if os.clock() - t0 > 40 then return false end   -- กันวนไม่รู้จบ (ไม่วาร์ป) ให้ caller ลองรอบใหม่
            if os.clock() - lastIssue > 2 then hum:MoveTo(wpPos); lastIssue = os.clock() end   -- MoveTo หมดอายุเอง 8 วิ
            task.wait(0.05)
        end
    end
    return dH(goal) <= radius + 0.5
end
local function telEnd(model, ext, countTotals)
    if not model then return end
    local phase = model:GetAttribute("Phase") or "none"
    if countTotals then telAdd(script, (phase == "7-exit") and "TotalExited" or "TotalDestroyedMidPath") end
    print(string.format("[GuestWalk] %s uc=%d lift=%d lastUnstuck=%s centre=%s exitFar=%s noPath=%d centreRespawn=%d exitRepath=%d exitMode=%s exitFall=%d slopeRepath=%d ejsUp=%d", model.Name, model:GetAttribute("UnstuckCount") or 0, model:GetAttribute("LiftCount") or 0, tostring(model:GetAttribute("LastUnstuck") or "-"), tostring(model:GetAttribute("CheckinAtCentre")), tostring(model:GetAttribute("ExitFar") or "-"), model:GetAttribute("NoPathCount") or 0, model:GetAttribute("CentreRespawnCount") or 0, model:GetAttribute("ExitRepathCount") or 0, tostring(model:GetAttribute("ExitMode") or "-"), model:GetAttribute("ExitFallCount") or 0, model:GetAttribute("ExitSlopeRepathCount") or 0, model:GetAttribute("EdgeJumpSkippedUp") or 0))   -- 📊 นโยบายเดิน 7 ต.ค. + รอบ 6 (8 ต.ค.) + รอบ 8 ejsUp
    if not model:GetAttribute("IsPartner") then   -- 🧱 รอบ 7 A2: crumb ชิดขอบที่ถูกเลื่อน/ข้าม (เฉพาะตัวหลัก — คู่ไม่ได้จดรอยเท้า)
        print(string.format("[GuestWalk] %s trail-edge adjust=%d skip=%d kept=%d", model.Name, model:GetAttribute("TrailEdgeAdjusted") or 0, model:GetAttribute("TrailEdgeSkipped") or 0, model:GetAttribute("TrailEdgeKeptNoClearance") or 0))
    end
    local h = model:FindFirstChild("HumanoidRootPart")
    local p = h and h.Position
    print(string.format("[GuestTelemetry] %s phaseAtEnd=%s tp=%d rj=%d stuckSec=%.1f exitedAt=%s pj=%d warp=%d ptp=%d last=%s ext=%s noRoom=%s",
        model.Name, tostring(phase), model:GetAttribute("TeleportCount") or 0, model:GetAttribute("RecoveryJumpCount") or 0,
        model:GetAttribute("StuckSec") or 0, p and string.format("%.1f,%.1f,%.1f", p.X, p.Y, p.Z) or "nil",
        model:GetAttribute("PathJumpCount") or 0, (model:GetAttribute("DesignWarpCount") or 0) + (model:GetAttribute("V2LastResortWarpCount") or 0),   -- C4-G: warp= = lift warps + v2 last-resort warps (v1: V2 count nil = 0, unchanged)
        model:GetAttribute("PartnerTeleportCount") or 0, tostring(model:GetAttribute("LastTeleport") or "-"),
        tostring(ext), tostring(model:GetAttribute("LeftNoRoom") == true)))
end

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
            -- 🚶 R2 (นโยบายเดิน 7 ต.ค.): หา path ไม่ได้ → ไม่จางหาย/ทำลายกลางทางแล้ว · กระโดดไปข้างหน้าทางจุดหมาย (แรงปกติ) ≤ JUMP_TRIES ครั้ง แล้วคำนวณใหม่
            if tries >= 3 + JUMP_TRIES then
                telAdd(model, "NoPathCount")   -- 📊
                return false   -- ยังหาไม่ได้ → caller วนรอบถัดไปเอง (ไม่วาร์ป ไม่ Destroy)
            end
            hum:MoveTo(targetPos); hum.Jump = true
            telRecoveryJump(model, 0)   -- 📊
            task.wait(JUMP_GAP)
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
    local st = newStuck()   -- 🚶 สถานะ R2 (จำนวนกระโดด/เวลากระโดดล่าสุด) ข้าม waypoint ได้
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
                telAdd(model, "PathJumpCount")   -- 📊
            end
        end
        local bestToWp = Vector3.new(hrp.Position.X - wp.Position.X, 0, hrp.Position.Z - wp.Position.Z).Magnitude   -- 🚶 ระยะถึง waypoint นี้ (ใช้วัดคืบหน้า R3)
        local t0 = os.clock()
        while os.clock() - t0 < wpTimeout do
            if model.Parent == nil then return false end
            local hrpNow = model:FindFirstChild("HumanoidRootPart")
            if not hrpNow then return false end
            if hrpNow.Position.Y < wp.Position.Y - 12 then return false end   -- ตกจากต้น (Y ต่ำกว่า waypoint มาก) → ออกจาก walkTo ให้ caller คำนวณเส้นใหม่จากจุดที่ตก
            -- 🚶 R2→R3 (นโยบายเดิน 7 ต.ค.): ไม่คืบ ≥4 วิ (ทั้งระยะถึงจุดหมายและถึง waypoint นี้ไม่ลด ≥1) → กระโดดไปข้างหน้าตาม waypoint นี้ ≤3 ครั้ง ห่าง ≥2 วิ
            --   → ยังไม่คืบ = unstuck ไป waypoint นี้ (ไม่ใช่ปลายทาง) แล้วเดิน waypoint ถัดไปต่อ · ถอด teleport 90 วิ / reset15 ไปปลายทางออกแล้ว
            local dTg = distTargetH()
            local dWp = Vector3.new(hrpNow.Position.X - wp.Position.X, 0, hrpNow.Position.Z - wp.Position.Z).Magnitude
            if dTg < bestToTarget - 1 or dWp < bestToWp - 1 then
                bestToTarget = math.min(bestToTarget, dTg); bestToWp = math.min(bestToWp, dWp)
                lastProgClock = os.clock(); lastRealProg = os.clock(); st.tries = 0
            elseif os.clock() - lastProgClock > 4 then
                if stuckStep(st, model, hum, wp.Position, os.clock() - lastProgClock) == "unstuck" then
                    telStuck(model, os.clock() - lastProgClock)
                    unstuckTo(model, hrpNow, wp.Position, "walkTo")   -- 📊
                    bestToTarget = distTargetH(); lastProgClock = os.clock()
                    break   -- อยู่ที่ waypoint นี้แล้ว → ไป waypoint ถัดไป
                end
            end
            -- ⚠️ วัดระยะถึง waypoint แบบ "แนวราบ (XZ)" ไม่รวม Y — เพราะ HRP ลอยเหนือพื้น navmesh ~2-3 studs ถ้าวัด 3D ระยะจะไม่เคยต่ำกว่า reachRadius → ไม่ break → stuck-detect เตะทุก waypoint = เดินยึกๆยักๆ
            local dxz = Vector3.new(hrpNow.Position.X - wp.Position.X, 0, hrpNow.Position.Z - wp.Position.Z).Magnitude
            if dxz <= reachRadius then break end
            task.wait(0.05)
        end
    end
    return true
end

-- ===== GuestMoverV2 bridge (C3, 15 Oct 2026) — defined here, wired at the call sites in C4 =====
local MoverV2 = nil                                   -- lazy: V2 is never loaded while the flag is OFF
local V2_CFG = { CollisionGroup = "Guests" }          -- keep V2 defaults AgentRadius 2.5 / WaypointSpacing 4 (INTEG §6)
local movers = setmetatable({}, { __mode = "k" })     -- one mover per guest model
local function v2Anchors(model)                       -- W2b-2a: link ends of this guest's own tree, for MoverV2 AnchorPoints
    local idx, out = model:GetAttribute("OwnerPlotIdx"), {}
    local plots = workspace:FindFirstChild("Plots")
    for _, p in ipairs(plots and plots:GetChildren() or {}) do
        local tree = tonumber(p.Name:match("%d+")) == idx and p:FindFirstChild("Tree")
        for _, d in ipairs(tree and tree:GetDescendants() or {}) do
            if d:IsA("PathfindingLink") and d.Attachment0 and d.Attachment1 then
                table.insert(out, d.Attachment0.WorldPosition); table.insert(out, d.Attachment1.WorldPosition)
            end
        end
    end
    return out
end
local function v2Walk(model, target, timeoutSec)
    if not MoverV2 then MoverV2 = require(script.Parent.Parent.GuestMoverV2) end
    local mover = movers[model]
    if not mover then local c = table.clone(V2_CFG); c.AnchorPoints = v2Anchors(model); mover = MoverV2.new(model, c); movers[model] = mover end
    local done, ok, reason = false, false, nil
    local cA = mover.Arrived:Once(function() done, ok = true, true end)
    local cF = mover.Failed:Once(function(r) done, reason = true, r end)
    mover:MoveTo(target)
    local t0 = os.clock()
    while not done do
        if model.Parent == nil then reason = "Gone"; break end             -- V2 fires nothing on removal (V2 _alive)
        if os.clock() - t0 > (timeoutSec or 95) then reason = "Timeout"; mover:Stop(); break end
        task.wait(0.1)
    end
    cA:Disconnect(); cF:Disconnect()
    if reason == "NoPath" then telAdd(model, "NoPathCount")
    elseif reason == "NoFloor" then telAdd(model, "V2NoFloorCount")
    elseif reason == "Stuck" then telAdd(model, "V2StuckCount")          -- no warp on Stuck until the CEO picks A/B (INTEG §5)
    elseif reason == "Timeout" then telAdd(model, "V2TimeoutCount") end
    return ok, reason
end
local function walkV(model, pos, t)                   -- the single switch point; C4 routes the 8 call sites here
    if model:GetAttribute("Mover") == "v2" then return v2Walk(model, pos) end
    return walkTo(model, pos, t)
end
local function destroyMover(model)
    local m = movers[model]
    if m then movers[model] = nil; pcall(function() m:Destroy() end) end
end
-- ===== end GuestMoverV2 bridge =====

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
    local st = newStuck()   -- 🚶 สถานะ R2 ขาลง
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
            telAdd(model, "PathJumpCount")   -- 📊
        end
        local reachRadius = (idx == 1) and 2.5 or 3
        local bestToWp = Vector3.new(hrp.Position.X - wp.Position.X, 0, hrp.Position.Z - wp.Position.Z).Magnitude   -- 🚶 ระยะถึง waypoint นี้ (ใช้วัดคืบหน้า R3)
        local t0 = os.clock()
        while os.clock() - t0 < 8 do
            if model.Parent == nil then return false end
            local hrpNow = model:FindFirstChild("HumanoidRootPart"); if not hrpNow then return false end
            if hrpNow.Position.Y < wp.Position.Y - 12 then return false end  -- ตกจากต้น (Y ต่ำกว่า waypoint มาก) → ออกจาก walkDownReversed ให้ caller re-path จากพื้นใหม่ (กันเดินตามเส้นเดิมชนต้นที่พื้น)
            -- 🚶 R2→R3 ขาลง (นโยบายเดิน 7 ต.ค.): ไม่คืบ ≥4 วิ → กระโดดไปข้างหน้าตาม waypoint นี้ (path เดิม ไม่คำนวณใหม่) ≤3 ครั้ง ห่าง ≥2 วิ
            --   → ยังไม่คืบ = unstuck ไป waypoint นี้ (ไม่ใช่จุดออก) แล้วเดินต่อ · ถอด teleport 90 วิ / reset15 ไปจุดออกแล้ว
            local dEx = distExitH()
            local dWp = Vector3.new(hrpNow.Position.X - wp.Position.X, 0, hrpNow.Position.Z - wp.Position.Z).Magnitude
            if dEx < bestToExit - 1 or dWp < bestToWp - 1 then
                bestToExit = math.min(bestToExit, dEx); bestToWp = math.min(bestToWp, dWp)
                lastProgD = os.clock(); lastRealProgD = os.clock(); st.tries = 0
            elseif os.clock() - lastProgD > 4 then
                if stuckStep(st, model, hum, wp.Position, os.clock() - lastProgD) == "unstuck" then
                    telStuck(model, os.clock() - lastProgD)
                    unstuckTo(model, hrpNow, wp.Position, "walkDown")   -- 📊
                    bestToExit = distExitH(); lastProgD = os.clock()
                    break   -- อยู่ที่ waypoint นี้แล้ว → ไป waypoint ถัดไป (ลงต่อ)
                end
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
            if bp then walkV(model, bp, 12) end
        else
            walkV(model, frontTarget(dirs[((attempt - 1) % #dirs) + 1]), 12)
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
        -- 🚶 R1 (นโยบายเดิน 7 ต.ค.): ถอดวาร์ปจัดแนวแล้ว — ยังไม่อยู่ฝั่งประตู → เดิน (pathfinding อ้อมห้อง) ไปหน้าประตูเอง
        if not onFrontSide() then
            walkV(model, frontTarget(0), 8)
            if model.Parent == nil then return false end
        end
        -- 🚶 R4: เดินทะลุประตูเข้าไปถึง "กึ่งกลางห้อง" เอง (≤2 stud แนวราบ) — ติด → R2 กระโดด → R3 ก้าวข้ามทีละช่วง 4 stud
        if not walkStraight(model, roomCentreGround(pad), 2, pad.Position.Y - 10, "3c-enter") then return false end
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
    -- 🚶 R4 (นโยบายเดิน 7 ต.ค.): ถอดวาร์ปเข้ากลางห้อง (dxz > 5) แล้ว — caller ยืนยันว่าเดินถึงกลางห้องเองก่อน (CheckinAtCentre) แล้วค่อย fade/PlatformStand ตรงนี้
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
    -- 🚶 R1 (นโยบายเดิน 7 ต.ค.): ไม่ย้ายไปกลางแท่นแล้ว (ลูกค้าเดินถึงกลางห้องเองตั้งแต่เช็คอิน) — ตั้งตัวตรงบนผิวแท่น ณ จุด XZ เดิม (ไม่นับเป็นวาร์ป)
    hrp.CFrame = CFrame.new(Vector3.new(hrp.Position.X, pad.Position.Y + pad.Size.Y / 2 + 3, hrp.Position.Z))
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
    -- 🚶 R2/R3 (นโยบายเดิน 7 ต.ค.): เดินออกทางประตูแบบมีตัวกู้ติด (กระโดดไปข้างหน้า → ก้าวข้ามทีละช่วง) แทน MoveTo 5 วิเฉยๆ
    walkStraight(model, Vector3.new(target.X, pad.Position.Y + pad.Size.Y / 2, target.Z), 3, pad.Position.Y - 10, "walkOut")
end

-- 👣 รอยเท้าขาขึ้น (นโยบายเดิน รอบ 6 · CEO 8 ต.ค. 2026): จดตำแหน่ง HRP ตัวหลักทุก TRAIL_STEP stud ตั้งแต่ spawn จนถึงก่อนเข้าห้อง (Phase 5-in) ไม่ล้างตลอดการเข้าพัก
--    จดเฉพาะตอนยืนบนพื้นจริง (FloorMaterial ~= Air และไม่ PlatformStand) · เดินกลับมาจุดเดิม = ตัดช่วงวนทิ้ง · เกิน TRAIL_CAP = เก็บแบบเว้นจุด
--    ลิฟต์ (LiftCount เปลี่ยน) = marker "ข้ามด้วยลิฟต์" → ขึ้น segment ใหม่ (segs[1] = พื้น, segs[2] = ชั้นบนหลังลิฟต์)
local TRAIL_STEP, TRAIL_CAP, EXIT_REACH = 3, 400, 14   -- EXIT_REACH = เกณฑ์ถึงจุดออกเดิม (loop เดิม break ที่ ≤14)
local guestTrails = setmetatable({}, { __mode = "k" })   -- [model] = { segs = { {Vector3, ...}, ... } }
local function startTrail(model)
    local tr = { segs = { {} } }
    guestTrails[model] = tr
    task.spawn(function()
        local lift = model:GetAttribute("LiftCount") or 0
        local prevPos = nil
        while model.Parent do
            local ph = model:GetAttribute("Phase")
            if ph == "5-in" or ph == "6-out" or ph == "7-exit" then break end   -- ถึงห้อง/เริ่มออก = หยุดจด (รอยเท้ายังอยู่)
            local lc = model:GetAttribute("LiftCount") or 0
            if lc ~= lift then lift = lc; table.insert(tr.segs, {}) end
            local h = model:FindFirstChild("HumanoidRootPart")
            local hum = model:FindFirstChildWhichIsA("Humanoid")
            if h and hum and not hum.PlatformStand and hum.FloorMaterial ~= Enum.Material.Air then
                local seg = tr.segs[#tr.segs]
                local p = h.Position
                local last = seg[#seg]
                if not last or (last - p).Magnitude >= TRAIL_STEP then
                    local cut
                    for j = 1, #seg - 2 do
                        local q = seg[j]
                        if math.abs(q.Y - p.Y) < 2.5 and Vector3.new(q.X - p.X, 0, q.Z - p.Z).Magnitude < 2.5 then cut = j; break end
                    end
                    if cut then
                        for k = #seg, cut + 1, -1 do seg[k] = nil end
                    else
                        -- 🧱 A2 รอบ 7: crumb ชิดขอบ (ทิศใดไม่มีพื้นใน EDGE_DEPTH) → เลื่อนเข้าหาฝั่งที่มีพื้น EDGE_SHIFT stud · จุดใหม่ไม่มีพื้น/มีผนังขวาง = ไม่จด crumb นี้
                        --    ขอบตรงข้ามกันพอดี (ผลรวมทิศที่มีพื้น = 0 เช่น ทางแคบ) → จดจุดเดิม (เลื่อนไม่ได้ช่วย)
                        local edge, sum, rp = edgeProbe(model, p, EDGE_TRAIL_R)
                        if edge and sum.Magnitude > 0.01 then
                            local q = p + sum.Unit * EDGE_SHIFT
                            if hasFloor(q, rp) and not workspace:Raycast(p, q - p, rp) then
                                -- 🧱 W2b-2n (CEO 9 ธ.ค. ทาง A): จุดที่เลื่อนต้องว่างรอบตัว r 1.5 (ไม่นับตัวแขก + พื้นใต้จุด) · ไม่ว่าง (เช่นชิดราวบันได) = คงจุดเดิม p
                                local fq = workspace:Raycast(q, Vector3.new(0, -(3 + EDGE_DEPTH), 0), rp)
                                local op = OverlapParams.new(); op.FilterType = Enum.RaycastFilterType.Exclude
                                op.FilterDescendantsInstances = { model, fq and fq.Instance }; op.RespectCanCollide = true
                                local ball = Instance.new("Part"); ball.Shape = Enum.PartType.Ball; ball.Size = Vector3.new(3, 3, 3); ball.CFrame = CFrame.new(q)
                                local clear = #workspace:GetPartsInPart(ball, op) == 0
                                ball:Destroy()
                                if clear then
                                    p = q; telAdd(model, "TrailEdgeAdjusted")
                                else
                                    telAdd(model, "TrailEdgeKeptNoClearance")
                                end
                            else
                                p = nil; telAdd(model, "TrailEdgeSkipped")
                            end
                        end
                        if p and last and prevPos and (prevPos - last).Magnitude >= 1 and (p - prevPos).Magnitude >= 0.5 and workspace:Spherecast(last, 1.0, p - last, rp) then table.insert(seg, prevPos); telAdd(model, "TrailCornerInserted") end
                        if p then table.insert(seg, p) end
                        if #seg > TRAIL_CAP then
                            local thin = {}
                            for k = 1, #seg, 2 do table.insert(thin, seg[k]) end
                            if thin[#thin] ~= seg[#seg] then table.insert(thin, seg[#seg]) end
                            tr.segs[#tr.segs] = thin
                        end
                    end
                end
                prevPos = h.Position
            end
            task.wait(0.15)
        end
    end)
end
local function trailSegs(model)
    local tr = guestTrails[model]
    return tr and tr.segs or {}
end
-- crumb ที่ใกล้ pos ที่สุด แต่ห่าง ≥ minD (กัน respawn ซ้ำจุดที่ติดอยู่)
local function nearestCrumb(seg, pos, minD)
    local best, bd = nil, math.huge
    for _, c in ipairs(seg or {}) do
        local d = (c - pos).Magnitude
        if d >= (minD or 0) and d < bd then best, bd = c, d end
    end
    return best
end
-- R5: crumb ล่าสุดที่ลูกค้าเคยยืนจริง โดย Y ไม่ต่ำกว่า pad.Y-10 และห่างขอบแท่น (แนวราบ) ≤ 10 stud
local function trailCrumbNearPad(model, pad)
    local segs = trailSegs(model)
    local minY = pad.Position.Y - 10
    for s = #segs, 1, -1 do
        local seg = segs[s]
        for i = #seg, 1, -1 do
            local c = seg[i]
            if c.Y >= minY then
                local lp = pad.CFrame:PointToObjectSpace(c)
                local dx = math.max(math.abs(lp.X) - pad.Size.X / 2, 0)
                local dz = math.max(math.abs(lp.Z) - pad.Size.Z / 2, 0)
                if math.sqrt(dx * dx + dz * dz) <= 10 then return c end
            end
        end
    end
    return nil
end
-- เดินย้อนรอยเท้า seg (เริ่มที่ crumb ใกล้ตัวที่สุด ย้อนไปจุดแรก) ทีละ crumb · R2/R3 เดิม: ไม่คืบ 4 วิ → กระโดด ≤3 → unstuck ไป crumb นี้
-- คืน "ok" (ถึง crumb แรก) / "fell" (ตก/หลุดแนว/ไม่คืบนาน = เส้นเดิมใช้ไม่ได้ ให้ caller หาเส้นใหม่) / "gone"
-- 🪂 รอบ 7 (CEO 8 ต.ค. C): แยก "ตกจริง" ออกจาก "ลงทางลาด" ตอน Y ต่ำกว่า crumb เป้าหมาย > 6
--    ตกจริง = ใน ~0.6 วิล่าสุด Y ลด ≥ 10 ภายใน FALL_WIN วิ หรือ FloorMaterial = Air ต่อเนื่อง ≥ FALL_AIR วิ → ExitFallCount + FellAtRepath(ΔY) แล้วคืน "fell"
--    ลงลาด (มีพื้นใต้เท้า) → ไม่คืน "fell" ไล่ crumb ที่เหลือที่ใกล้ตัวสุด (ไม่สูงกว่าตัว > 6 · แนวราบ ≤ 12) · หาไม่ได้ = ExitSlopeRepathCount แล้วคืน "fell" ให้ caller repath
local FALL_WIN, FALL_DY, FALL_AIR = 0.2, -10, 0.2
local function followTrail(model, seg, why)
    local hum = model:FindFirstChildWhichIsA("Humanoid")
    local hrp = model:FindFirstChild("HumanoidRootPart")
    if not hum or not hrp then return "gone" end
    if not seg or #seg == 0 then return "fell" end
    local si, sd = #seg, math.huge
    for i, c in ipairs(seg) do local d = (c - hrp.Position).Magnitude; if d < sd then si, sd = i, d end end
    local function dH(h, p) return Vector3.new(h.Position.X - p.X, 0, h.Position.Z - p.Z).Magnitude end
    local st = newStuck()
    local hist = {}   -- { t, y, air } ~0.6 วิล่าสุด
    local function fallCheck()
        local worst, airT0, airMax = 0, nil, 0
        for x = 1, #hist do
            local A = hist[x]
            if A.air then airT0 = airT0 or A.t; airMax = math.max(airMax, A.t - airT0) else airT0 = nil end
            for y = x + 1, #hist do
                if hist[y].t - A.t > FALL_WIN then break end
                worst = math.min(worst, hist[y].y - A.y)
            end
        end
        return (worst <= FALL_DY or airMax >= FALL_AIR), worst
    end
    local i = si
    while i >= 1 do
        local c = seg[i]
        local nextI = i - 1
        local h0 = model:FindFirstChild("HumanoidRootPart"); if not h0 then return "gone" end
        hum:MoveTo(c)
        local best, lastProg, lastIssue, t0 = dH(h0, c), os.clock(), os.clock(), os.clock()
        while true do
            if model.Parent == nil then return "gone" end
            local h = model:FindFirstChild("HumanoidRootPart"); if not h then return "gone" end
            local nowT = os.clock()
            table.insert(hist, { t = nowT, y = h.Position.Y, air = (hum.FloorMaterial == Enum.Material.Air) })
            while #hist > 0 and nowT - hist[1].t > 0.6 do table.remove(hist, 1) end
            local d = dH(h, c)
            if d <= 2 then break end
            if h.Position.Y < c.Y - 6 then
                local fell, dy = fallCheck()
                if fell then   -- ตกจริง
                    telAdd(model, "ExitFallCount"); telAdd(script, "TotalExitFalls")
                    model:SetAttribute("FellAtRepath", math.floor(dy * 10 + 0.5) / 10)
                    return "fell"
                end
                if hum.FloorMaterial ~= Enum.Material.Air then   -- ลงลาด: มีพื้นใต้เท้า (กลางอากาศแต่ยังไม่เข้าเกณฑ์ตก = รอ tick ถัดไป)
                    local nj, nd = nil, math.huge
                    for j = i - 1, 1, -1 do
                        local q = seg[j]
                        if q.Y - h.Position.Y <= 6 and dH(h, q) <= 12 then
                            local dq = (q - h.Position).Magnitude; if dq < nd then nj, nd = j, dq end
                        end
                    end
                    if not nj then
                        telAdd(model, "ExitSlopeRepathCount"); telAdd(script, "TotalExitSlopeRepaths")
                        return "fell"
                    end
                    nextI = nj; break
                end
            else
                local near = math.huge
                for j = i, 1, -1 do
                    local dj = dH(h, seg[j]); if dj < near then near = dj end
                    if near <= 12 then break end
                end
                if near > 12 then return "fell" end   -- หลุดแนว: ห่างแนวราบจาก crumb ที่เหลือทุกจุด > 12 stud
                if d < best - 1 then best = d; lastProg = os.clock(); st.tries = 0
                elseif os.clock() - lastProg > 4 then
                    local act = stuckStep(st, model, hum, c, os.clock() - lastProg)
                    if act == "jump" then local cp = seg[i + 1]; print(string.format("[ExitStall] %s pos=(%.1f,%.1f,%.1f) crumb=%d/%d c=(%.1f,%.1f,%.1f) cPrev=%s", model.Name, h.Position.X, h.Position.Y, h.Position.Z, i, #seg, c.X, c.Y, c.Z, cp and string.format("(%.1f,%.1f,%.1f)", cp.X, cp.Y, cp.Z) or "-")) end
                    if act == "unstuck" then
                        telStuck(model, os.clock() - lastProg)
                        unstuckTo(model, h, c - Vector3.new(0, 2, 0), why)   -- R3 ไป crumb นี้ (crumb = ตำแหน่ง HRP ⇒ -2 แล้ว unstuckTo +3)
                        break
                    end
                end
            end
            if os.clock() - t0 > 30 then return "fell" end   -- crumb เดียวเกิน 30 วิ = เส้นเดิมใช้ไม่ได้
            if os.clock() - lastIssue > 2 then hum:MoveTo(c); lastIssue = os.clock() end   -- MoveTo หมดอายุเอง 8 วิ
            task.wait(0.05)
        end
        i = nextI
    end
    return "ok"
end
-- 🚪 ขาออก (รอบ 6 · CEO 8 ต.ค. ข้อ 2): ย้อนรอยเท้าขาขึ้น → ตก/เส้นเดิมใช้ไม่ได้ = pathfinding ใหม่ไป exitPos ทันที (ExitRepathCount)
--    ไม่มีเพดาน: path ใหม่ไม่คืบ 3 รอบติด → respawn ไป crumb ใกล้สุดที่เคยยืนจริง (≥4 stud จากจุดติด) แล้วย้อนรอยต่อ (ExitRespawnCount)
--    คืนเมื่อ exitDistH ≤ EXIT_REACH เท่านั้น (หรือโมเดลหาย) — ไม่มีจางหายกลางทางแล้ว · ExitFar = ระยะตอนถึงจริง · ExitMode = "trail"/"repath"
local function walkExit(model, exitPos, seg)
    local isV2 = model:GetAttribute("Mover") == "v2"
    local function exitDistH()
        local h = model:FindFirstChild("HumanoidRootPart"); if not h then return math.huge end
        return Vector3.new(h.Position.X - exitPos.X, 0, h.Position.Z - exitPos.Z).Magnitude
    end
    local function repathed() telAdd(model, "ExitRepathCount"); telAdd(script, "TotalExitRepaths") end
    -- C4-G: v2 last-resort warp target. nearestCrumb(seg, pos, 4) = closest crumb >= 4 studs in ANY direction, so it could land in the same pocket (C4-S3 G11: 7 studs) or behind the guest.
    --   v2 rule: only crumbs further down the trail toward the exit (index below the stuck crumb AND below the last warp's crumb), >= V2W_OUT*(1+esc) studs flat from the stuck point.
    --   A new stall within V2W_SAME studs (flat) of the last warp's stuck point or landing = esc + 1. No crumb qualifies = seg[1] (if >= 4 studs away), then exitPos once. Index 0 = exitPos.
    local V2W_OUT, V2W_SAME = 12, 10
    local v2Prev, v2PrevAt, v2PrevTo, v2Esc = math.huge, nil, nil, 0
    local function v2WarpTarget(pos)
        local function flat(a, b) return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude end
        if v2PrevAt and (flat(pos, v2PrevAt) <= V2W_SAME or flat(pos, v2PrevTo) <= V2W_SAME) then v2Esc += 1 else v2Esc = 0 end
        local n = seg and #seg or 0
        local si, sd = n, math.huge
        for i = 1, n do local dd = (seg[i] - pos).Magnitude; if dd < sd then si, sd = i, dd end end
        local top, need, j = math.min(si, v2Prev) - 1, V2W_OUT * (1 + v2Esc), nil
        -- W2b-1 fix C: prefer the highest-index crumb >= 6 studs BELOW the stuck point; otherwise the old flat rule, but never a crumb > 6 studs above it. Fallback below unchanged.
        for i = top, 1, -1 do if seg[i].Y <= pos.Y - 6 then j = i; break end end
        if not j then for i = top, 1, -1 do if seg[i].Y <= pos.Y + 6 and flat(seg[i], pos) >= need then j = i; break end end end
        if not j and top >= 1 and flat(seg[1], pos) >= 4 then j = 1 end
        local to = j and seg[j] or nil
        if not to and v2Prev ~= 0 then j = 0; to = exitPos + Vector3.new(0, 2, 0) end
        if not to then return nil end
        v2Prev, v2PrevAt, v2PrevTo = j, pos, to
        return to
    end
    local mode = "repath"
    if seg and #seg > 0 then
        do   -- C4-F: v2 walks the trail back too, same followTrail as v1; was C4 'if not isV2 then'
        local r = followTrail(model, seg, "exitTrail")
        if r == "gone" or model.Parent == nil then return end
        if r == "ok" then mode = "trail" else repathed() end
        end
    else
        repathed()   -- ไม่มีรอยเท้าให้ย้อน (เช่น ลิฟต์ลงไม่มี TeleportStand) → หาเส้นใหม่ตั้งแต่แรก
    end
    local bestD, fails, rounds = exitDistH(), 0, 0
    while model.Parent ~= nil and exitDistH() > EXIT_REACH do
        if not model:FindFirstChild("HumanoidRootPart") then return end
        rounds += 1
        mode = "repath"
        walkV(model, exitPos, 15)
        if model.Parent == nil then return end
        local d = exitDistH()
        if d < bestD - 3 then bestD = d; fails = 0 else fails += 1 end
        do   -- C4-F: v2 gets the exit respawn too (nearest crumb >= 4 studs) as its last-resort warp; was C4 'if not isV2 then'
        if fails >= 3 and d > EXIT_REACH then
            fails = 0
            local h2 = model:FindFirstChild("HumanoidRootPart")
            local p = h2 and nearestCrumb(seg, h2.Position, 4)
            if isV2 and h2 then p = v2WarpTarget(h2.Position) end   -- C4-G: v2 picks a crumb further down the route (rule above walkExit loop), escalating on a repeat stall
            if h2 and p then
                if isV2 then   -- C4-F: v2 last-resort warp (CEO 15 Oct item 2 = ข): count it + one log line for Rin
                    telAdd(model, "V2LastResortWarpCount"); telAdd(script, "TotalV2LastResortWarps")
                    print(string.format("[RRWARP] [V2Warp] %s phase=%s from=(%.1f,%.1f,%.1f) to=(%.1f,%.1f,%.1f) n=%d esc=%d crumb=%d/%d", model.Name, tostring(model:GetAttribute("Phase")), h2.Position.X, h2.Position.Y, h2.Position.Z, p.X, p.Y + 1, p.Z, model:GetAttribute("V2LastResortWarpCount") or 0, v2Esc, v2Prev, seg and #seg or 0))   -- C4-G: exactly one [RRWARP] line per warp (RR logger skips its own jump line on the tick this counter rises)
                end
                h2.CFrame = CFrame.new(p + Vector3.new(0, 1, 0))   -- respawn จุดใกล้เคียงบนรอยเท้าจริง (CEO 8 ต.ค.) — ไม่ใช่จุดออก
                telAdd(model, "ExitRespawnCount"); telAdd(script, "TotalExitRespawns")
                task.wait(0.3)
                local r = followTrail(model, seg, "exitTrail")
                if r == "gone" or model.Parent == nil then return end
                if r == "ok" then mode = "trail" else repathed() end
            end
            bestD = exitDistH()
        end
        end
        if rounds % 10 == 0 then
            print(string.format("[GuestWalk] %s exit-loop round=%d respawn=%d dist=%d", model.Name, rounds, model:GetAttribute("ExitRespawnCount") or 0, math.floor(exitDistH())))
        end
        task.wait(0.1)
    end
    if model.Parent == nil then return end
    model:SetAttribute("ExitFar", math.floor(exitDistH()))   -- 📊 รอบ 6: ระยะห่างจุดออกตอนจางหายจริง (≤ EXIT_REACH เสมอ)
    model:SetAttribute("ExitMode", mode)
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
    model:SetAttribute("Phase", "6-out"); model:SetAttribute("LeftNoRoom", true)   -- 📊 ขาออก (ไม่ได้ห้อง)
    setGuestLabel(model, "🚶 Leaving")
    local exitPos = guestSpawnPos(plot) + Vector3.new(math.random(-3, 3), 0, math.random(-3, 3))
    local function exitDistH()
        local hrp = model:FindFirstChild("HumanoidRootPart")
        if not hrp then return math.huge end
        return (Vector3.new(hrp.Position.X, 0, hrp.Position.Z) - Vector3.new(exitPos.X, 0, exitPos.Z)).Magnitude
    end
    -- 🚪 รอบ 6 (CEO 8 ต.ค. ข้อ 2): เดินย้อนรอยเท้าขาเข้า (spawn → คิวเคาน์เตอร์) กลับจุดออก · ตก/เส้นเดิมใช้ไม่ได้ → หาเส้นใหม่ทันที
    --    ถอด "exitDist>18 → จางหายตรงที่ยืน" แล้ว — walkExit คืนเมื่อถึงจุดออกจริง (≤ EXIT_REACH) เท่านั้น
    local segs = trailSegs(model)
    walkExit(model, exitPos, segs[#segs])
    if model.Parent == nil then return end
    model:SetAttribute("Phase", "7-exit")   -- 📊 ถึงจุดออก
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
    local useV2 = script:GetAttribute("UseMoverV2")                  -- Studio override, no script edit needed
    if useV2 == nil then useV2 = Config.GuestMoverV2 == true end      -- shipped default OFF
    model:SetAttribute("Mover", useV2 and "v2" or "v1")               -- read once; a guest never changes mover mid-trip
    guestModels[gid] = model
    model:SetAttribute("OwnerPlotIdx", plotIdx)  -- ติดเจ้าของแปลงไว้บนโมเดล — ให้ ResetPlot กวาดลูกค้าทุกคนของแปลงได้แม้อยู่ระหว่างเดินกลับ (ไม่อยู่ใน state table แล้ว)
    model:SetAttribute("GuestType", guestType.id)  -- ชนิดลูกค้า (normal/vip/premium) — ใช้ดูสถิติ/ดีบัก
    startTrail(model)   -- 👣 รอบ 6: จดรอยเท้าขาขึ้นตั้งแต่ spawn (ใช้เดินย้อนตอนออก + จุด respawn ใกล้ห้อง)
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
            local exitCrumbs, pst, pBest, pLastProg, pLift = {}, newStuck(), math.huge, os.clock(), (model:GetAttribute("LiftCount") or 0)   -- 🚶 สถานะเดินตามของคู่
            local passedHold = false
            local pIdx, pList, pFirst = 0, nil, nil   -- 👣 W2b-2u F1: cursor เดินหน้าทางเดียวของคู่บนลิสต์ crumb
            model:SetAttribute("PartnerFollowMode", "trail")   -- 👣 B ก2 รอบ 7 (CEO 8 ต.ค.): คู่เดินตามรอยเท้าตัวหลัก ตัด offset ด้านข้าง (เดิม CFrame.new(3.2, 0, 0.6)) ทิ้ง
            local function flat(p, q) return Vector3.new(p.X - q.X, 0, p.Z - q.Z).Magnitude end
            while partner.Parent and model.Parent do
                local mh = model:FindFirstChild("HumanoidRootPart")
                local mPhase = model:GetAttribute("Phase")   -- 📊 คู่ได้ Phase เดียวกับตัวหลัก (แยกด้วย IsPartner)
                if partner:GetAttribute("Phase") ~= mPhase then partner:SetAttribute("Phase", mPhase) end
                local ph = partner:FindFirstChild("HumanoidRootPart")
                if mh and ph then
                    local mp = mh.Position
                    local dist = (ph.Position - mp).Magnitude   -- ระยะถึงตัวหลัก (ไม่มี offset แล้ว)
                    local lift = model:GetAttribute("LiftCount") or 0
                    if lift ~= pLift then
                        -- 🚶 R1 (นโยบายเดิน 7 ต.ค.): ตัวหลักขึ้น/ลงลิฟต์ → คู่ขึ้นลิฟต์ไปด้วย (วาร์ปที่อนุญาตจุดเดียว · จุดลงข้างตัวหลักแบบเดิม)
                        pLift = lift; telLift(partner); ph.CFrame = mh.CFrame * CFrame.new(3.2, 0, 0.6)
                        table.clear(exitCrumbs); pst.tries = 0; pBest = math.huge; pLastProg = os.clock()
                        pIdx = 0   -- W2b-2u F1: ลิฟต์ = ลิสต์ใหม่ → หา crumb ใกล้สุดใหม่
                    else
                        -- 👣 B ก2: เป้า = crumb ของตัวหลัก · ขาขึ้น = guestTrails ชุดเดียวกับ startTrail · ขาออก = รอยขาออกของตัวหลัก (คู่จดเองหลังตัวหลักพ้นหน้าประตู)
                        local hold = model:GetAttribute("PartnerHold")   -- หน้าประตู doorPos(pad) ตั้งตอนตัวหลัก 5-in
                        local list, head
                        if mPhase == "6-out" or mPhase == "7-exit" then
                            if not passedHold and (not hold or flat(mp, hold) <= 5) then passedHold = true end
                            local mhum = model:FindFirstChildWhichIsA("Humanoid")
                            if passedHold and mhum and not mhum.PlatformStand and mhum.FloorMaterial ~= Enum.Material.Air
                                and (#exitCrumbs == 0 or (exitCrumbs[#exitCrumbs] - mp).Magnitude >= TRAIL_STEP) then
                                table.insert(exitCrumbs, mp); if #exitCrumbs > 80 then table.remove(exitCrumbs, 1) end
                            end
                            list = exitCrumbs; head = #list
                        else
                            local segs = trailSegs(model)
                            list = segs[#segs] or {}; head = #list
                            if mPhase == "5-in" and hold and head > 0 then   -- ตัวหลักอยู่ในห้อง → ปลายทาง = crumb ที่ใกล้หน้าประตูที่สุด (ไม่ตามเข้าห้อง)
                                local hd = math.huge
                                for ci = 1, #list do local d = (list[ci] - hold).Magnitude; if d < hd then head, hd = ci, d end end
                            end
                        end
                        local goal
                        if head > 0 then
                            local bi, bd = 1, math.huge
                            for ci = 1, head do local d = (list[ci] - ph.Position).Magnitude; if d < bd then bi, bd = ci, d end end
                            -- 👣 W2b-2u F1 (CEO 9 ธ.ค.): cursor pIdx เดินหน้าทางเดียว แทน bi+1 → คู่ผ่านทุก crumb รวม corner crumb
                            if list ~= pList then pList, pIdx = list, 0   -- สลับลิสต์ (ขาขึ้น↔ขาออก / segment ใหม่ / thin) = หาใหม่
                            elseif list == exitCrumbs and pFirst and list[1] ~= pFirst then pIdx = math.max(pIdx - 1, 0) end   -- exitCrumbs ตัดหัวที่ 80
                            pFirst = list[1]
                            pIdx = math.min(pIdx, head)   -- ลิสต์หด (loop-cut / ลิฟต์ clear / ปลายทาง 5-in)
                            if pIdx > 1 then   -- หลุดรอย: ห่างเส้น crumb ก่อนหน้า→เป้า >2 แนวราบ = fallback
                                local a, b, pp = list[pIdx - 1], list[pIdx], ph.Position
                                local ab, ap = Vector3.new(b.X - a.X, 0, b.Z - a.Z), Vector3.new(pp.X - a.X, 0, pp.Z - a.Z)
                                local t = (ab.Magnitude > 0.01) and math.clamp(ap:Dot(ab) / ab:Dot(ab), 0, 1) or 0
                                if (ap - ab * t).Magnitude > 2 then pIdx = 0 end
                            end
                            if pIdx < 1 or bd > 12 then pIdx = bi end   -- fallback = crumb ใกล้สุด (เหมือนเดิมตอนไกล >12)
                            if pIdx < head and flat(ph.Position, list[pIdx]) <= 2 and math.abs(ph.Position.Y - list[pIdx].Y) <= 3 then
                                pIdx += 1; pBest = math.huge; pLastProg = os.clock()   -- F2: ผ่าน crumb = คืบ
                            end
                            goal = list[pIdx]
                        end
                        -- หยุด MoveTo (ไม่ดันผนัง/ไม่ดันตัวหลัก/ไม่ rj): ยังไม่มีรอย · ใกล้ตัวหลัก ≤5 แนวราบ (นอกห้อง) · ถึง crumb ปลายทางแล้ว (≤2)
                        local holding = (goal == nil)
                            or (mPhase ~= "5-in" and flat(ph.Position, mp) <= 5)
                            or (goal == list[head] and flat(ph.Position, goal) <= 2)
                        if holding then
                            if phum then phum:MoveTo(ph.Position) end
                            pBest = math.huge; pLastProg = os.clock(); pst.tries = 0
                        else
                            if phum then phum:MoveTo(goal) end
                            -- R2/R3 (คงเดิม) เฉพาะตอนห่างตัวหลัก >14: ไม่คืบ ≥4 วิ → stuckStep (ผ่าน A1: ใกล้ขอบไม่กระโดด) → unstuck ไป crumb เป้า (ไม่ใช่ข้างตัวหลัก)
                            local gd = (ph.Position - goal).Magnitude   -- W2b-2u F2: คืบ = ระยะถึง crumb เป้า (≤14 จากตัวหลักยังรีเซ็ตเหมือนเดิม)
                            if dist <= 14 then pBest = math.huge; pLastProg = os.clock(); pst.tries = 0
                            elseif gd < pBest - 1 then pBest = gd; pLastProg = os.clock(); pst.tries = 0
                            elseif os.clock() - pLastProg > 4 and phum then
                                if stuckStep(pst, partner, phum, goal, os.clock() - pLastProg) == "unstuck" then
                                    telStuck(partner, os.clock() - pLastProg)
                                    unstuckTo(partner, ph, goal - Vector3.new(0, 3, 0), (ph.Position.Y < mp.Y - 5) and "partner-fall" or "partner-follow")   -- 📊
                                    telAdd(model, "PartnerUnstuckCount")
                                    pBest = math.huge; pLastProg = os.clock()
                                end
                            end
                        end
                    end
                end
                if refPart then
                    local t = refPart.Transparency
                    for _, p in ipairs(partner:GetDescendants()) do
                        if p:IsA("BasePart") and p.Name ~= "HumanoidRootPart" then p.Transparency = t end
                    end
                end
                task.wait(0.15)
            end
            pcall(telEnd, partner, partner.Parent == nil, false)   -- 📊 คู่ไม่นับเข้ายอดรวม (ลูกค้า 1 คน)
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
                    walkV(model, receptionQueuePos(plot, myIdx), 6)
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
                walkV(model, stairFrontPos(plot), 8)   -- หน้าบันได ห่างตีนบันได 20 studs (หมุนตาม faceAngle) ก่อน pathfinding ขึ้น
                if model.Parent == nil then reservedByPlot[plotIdx][slotId] = nil; return end
            end

            -- 🛄 ห้องชั้น 2+ = ใช้ลิฟต์: เดินเข้าลิฟต์พื้น → วาร์ปจุดจอด → เดินไปห้อง (ชั้นเดียวกัน navmesh ถึง)
            local elevUp = guestElevatorPlan(plot, pad)
            if elevUp then
                model:SetAttribute("Phase", "2-elev")
                if elevUp.ground then walkV(model, elevUp.ground, 6) end
                if model.Parent == nil then reservedByPlot[plotIdx][slotId] = nil; return end
                local hrpUp = model:FindFirstChild("HumanoidRootPart")
                if hrpUp then telLift(model); hrpUp.CFrame = CFrame.new(elevUp.stopPos); task.wait(0.2) end   -- 📊 ลิฟต์ = วาร์ปตามดีไซน์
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

            -- 🚶 R4 (นโยบายเดิน 7 ต.ค.): เช็คอินได้เมื่อ "เดินเอง" ถึงกึ่งกลางห้อง ≤2 stud (แนวราบ) เท่านั้น — ไม่วาร์ปเข้าห้อง
            -- 🚶 R5 (รอบ 6 · CEO 8 ต.ค. ข้อ 1): ไม่มีเพดานรอบ · ไม่ปล่อยเช็คอินนอกกลางห้อง · ไม่ให้ออก · ไม่ Destroy
            --   ทุกรอบ = เดินวนหาเส้นใหม่จากตำแหน่งปัจจุบัน (walkToPadFront) · พลาดครบทุก 3 รอบ = respawn จุดใกล้เคียงแล้วหาเส้นใหม่
            --   จุด respawn: หน้าประตูบนผิวแท่น (frontTarget(0) = doorPos) 2 ครั้งแรก → ต่อจากนั้น crumb ล่าสุดที่เคยยืนจริงใกล้แท่น (ไม่มี = หน้าประตู)
            local centreOk = isAtRoomCentre(model, pad)
            local cRounds, cFails, cFront = 0, 0, 0
            while not centreOk and model.Parent ~= nil do
                if not model:FindFirstChild("HumanoidRootPart") then break end
                cRounds += 1
                model:SetAttribute("CentreRoundCount", cRounds)   -- 📊
                walkToPadFront(model, pad)
                if model.Parent == nil then break end
                centreOk = isAtRoomCentre(model, pad)
                if not centreOk then
                    cFails += 1
                    if cFails % 3 == 0 and not workspace:GetAttribute("RR_NoCentreRespawn") then   -- C4-G (CEO 15 Oct item 1 = A): test switch; attribute absent = unchanged
                        local hrpC = model:FindFirstChild("HumanoidRootPart")
                        local spot = (cFront >= 2) and trailCrumbNearPad(model, pad) or nil
                        if spot then
                            spot = spot - Vector3.new(0, 2, 0)   -- crumb = ตำแหน่ง HRP → ลดลงใกล้พื้น
                        else
                            local dp = doorPos(pad); cFront += 1
                            spot = Vector3.new(dp.X, pad.Position.Y + pad.Size.Y / 2, dp.Z)
                        end
                        if hrpC then
                            hrpC.CFrame = CFrame.new(spot + Vector3.new(0, 3, 0))   -- respawn จุดใกล้เคียง (CEO 8 ต.ค. อนุญาต) — นับแยกจาก unstuck
                            telAdd(model, "CentreRespawnCount"); telAdd(script, "TotalCentreRespawns")   -- 📊
                            task.wait(0.3)
                        end
                    end
                    if cRounds % 10 == 0 then
                        print(string.format("[GuestWalk] %s centre-loop round=%d respawn=%d", model.Name, cRounds, model:GetAttribute("CentreRespawnCount") or 0))
                    end
                end
                task.wait(0.1)
            end
            if model.Parent == nil then reservedByPlot[plotIdx][slotId] = nil; return end
            model:SetAttribute("CheckinAtCentre", centreOk)   -- 📊 รอบ 6: ต้องเป็น true เสมอ (false ได้เฉพาะ HRP หายผิดปกติ)

            guestsByPlot[plotIdx][slotId] = {
                id=gid, typeId=guestType.id, grade=grade, tier=tier,
                checkoutAt = os.time() + stayTime, stayTime=stayTime,
            }
            reservedByPlot[plotIdx][slotId] = nil  -- เข้าห้องจริงแล้ว ยกเลิกสถานะจอง
            syncGuestsToPlayer(player, plotIdx)

            model:SetAttribute("Phase", "5-in")
            model:SetAttribute("PartnerHold", doorPos(pad))   -- 👣 B ก2 รอบ 7: จุดหน้าประตูให้คู่หยุดรอ (ไม่ตามเข้าห้อง/ไม่ดันผนัง)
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
                    guest=model,
                })
                -- BAG3-PH2-FIX: kind "guest" + numeric amount → HUD row 2 sums checkouts without parsing text
                Notify:FireClient(player, string.format(
                    "%s %s checkout — +$%s",
                    guestType.emoji, guestType.name, NumberFormat.Abbreviate(payment)
                ), "guest", payment)
            end

            if guestsByPlot[plotIdx] then guestsByPlot[plotIdx][slotId]=nil end
            syncGuestsToPlayer(player, plotIdx)

            model:SetAttribute("Phase", "6-out")   -- 📊 เริ่มออกจากห้อง (PlatformStand true→false ใน exitRoom)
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
            -- 👣 รอบ 6 (CEO 8 ต.ค. ข้อ 2): ขาออก = เดินย้อนรอยเท้าขาขึ้น (แทน walkDownReversed / walkTo ตรง) · ตก/เส้นเดิมใช้ไม่ได้ → หาเส้นใหม่ทันที
            local segs = trailSegs(model)
            local groundSeg = segs[#segs]
            if elevDown then
                -- ชั้นบน: ย้อนรอยเท้าช่วงหลังลิฟต์กลับไปจุดจอด → เดินเข้าจุดจอด → ลงลิฟต์ (วาร์ปที่อนุญาตจุดเดียว)
                if #segs >= 2 then
                    if model:GetAttribute("Mover") ~= "v2" then   -- C4: v2 skips the upper trail and walks straight to the stop
                    local r = followTrail(model, segs[#segs], "exitTrailUp")
                    if model.Parent == nil then return end
                    if r ~= "ok" then telAdd(model, "ExitRepathCount"); telAdd(script, "TotalExitRepaths") end   -- 📊 walkTo จุดจอดข้างล่าง = เส้นใหม่
                    end
                end
                walkV(model, elevDown.stopPos, 6)
                if model.Parent == nil then return end
                local hrpDn = model:FindFirstChild("HumanoidRootPart")
                if hrpDn and elevDown.ground then telLift(model); hrpDn.CFrame = CFrame.new(elevDown.ground); task.wait(0.2) end   -- 📊 ลิฟต์ = วาร์ปตามดีไซน์
                -- ลงพื้นแล้ว → ย้อนรอยเท้าช่วงก่อนขึ้นลิฟต์ · ไม่มี TeleportStand (ลงลิฟต์ไม่ได้) → ไม่มีรอยให้ย้อน = หาเส้นใหม่
                if elevDown.ground then
                    groundSeg = (#segs >= 2) and segs[#segs - 1] or segs[1]
                else
                    groundSeg = nil
                end
            end
            walkExit(model, exitPos, groundSeg)   -- คืนเมื่อถึงจุดออกจริง (≤ EXIT_REACH) เท่านั้น — ถอด "exitDist>18 → จางหายตรงที่ยืน" แล้ว
            if model.Parent then
                model:SetAttribute("Phase", "7-exit")   -- 📊 ถึงจุดออก ก่อนจาง+Destroy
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
        pcall(telEnd, model, model.Parent == nil, true)   -- 📊 สรุป 1 บรรทัด + ยอดรวม (ext=true = ถูกทำลายจากข้างนอกก่อนถึงตรงนี้)
        destroyMover(model)   -- C3: free the V2 mover (no-op for v1 guests)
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
