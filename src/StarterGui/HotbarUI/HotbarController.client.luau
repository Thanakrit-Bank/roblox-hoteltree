local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local CAS = game:GetService("ContextActionService")
local UIS = game:GetService("UserInputService")
local StarterGui = game:GetService("StarterGui")

-- ⏱ WaitForChild ทุกจุดมี timeout — ของไม่มาใน 10 วิ ให้ warn แล้วหยุด ดีกว่าค้างเงียบทั้งเซสชัน
local WAIT = 10
local function waitFor(parent, name)
    local inst = parent and parent:WaitForChild(name, WAIT)
    if not inst then
        warn(("[HotbarController] ไม่พบ %s ใน %s ภายใน %d วิ"):format(name, parent and parent:GetFullName() or "nil", WAIT))
    end
    return inst
end

local Modules = waitFor(RS, "Modules")
local RemotesM = waitFor(Modules, "Remotes")
local MaterialDefsM = waitFor(Modules, "MaterialDefs")
local RoomDefsM = waitFor(Modules, "RoomDefs")
local RoomIconM = waitFor(Modules, "RoomIconBuilder")
local ShopDefsM = waitFor(Modules, "ShopDefs")
local shopItems = {}
if not (RemotesM and MaterialDefsM and RoomDefsM and RoomIconM and ShopDefsM) then
    warn("[HotbarController] โมดูลที่จำเป็นไม่ครบ — หยุดทำงาน (hotbar จะไม่ขึ้น)")
    return
end

-- 📮 remote ทุกตัวผ่านตัวห่อกลาง — timeout+warn อยู่ใน Modules.Remotes จุดเดียว
local Remotes = require(RemotesM)
local SyncInventory = Remotes.get("SyncInventory")
local SyncRoomItems = Remotes.get("SyncRoomItems")
if not (SyncInventory and SyncRoomItems) then
    warn("[HotbarController] remote ที่จำเป็นไม่ครบ — หยุดทำงาน (hotbar จะไม่ขึ้น)")
    return
end
local MaterialDefs = require(MaterialDefsM)
local RoomDefs = require(RoomDefsM)
local RoomIconBuilder = require(RoomIconM)
local okRMD, RoomModelDefs = pcall(require, waitFor(Modules, "RoomModelDefs")); if not okRMD then warn("[HotbarController] RoomModelDefs โหลดไม่ได้ — ใช้ชื่อเกรดแทน"); RoomModelDefs = nil end
local ShopDefs = require(ShopDefsM)

local player = Players.LocalPlayer
local gui = script.Parent
local invDragBegin = waitFor(gui, "InvDragBegin")
if not invDragBegin then
    -- สร้างตัวสำรองแทน — สคริปต์จะได้ทำงานต่อ (แค่ลากจากกระเป๋าจะไม่มีสัญญาณมา)
    warn("[HotbarController] ไม่พบ InvDragBegin — สร้าง BindableEvent สำรองไว้กัน error")
    invDragBegin = Instance.new("BindableEvent")
    invDragBegin.Name = "InvDragBegin"
    invDragBegin.Parent = gui
end

-- 🎒 ขอพก/เลิกพกไอเทม — server เป็นคนสร้าง/ลบ Tool จริง (ลากเข้าช่องเฉยๆ ไม่มี Tool จะกดไม่ขึ้น)
local RequestCarryItem = Remotes.get("RequestCarryItem")
local RequestOffHand   = Remotes.get("RequestOffHand")   -- 🤚 ช่องมือซ้าย
local offKey = nil        -- key ของไอเทมที่ถือมือซ้าย (รูปแบบ "shop:<id>")
local function requestOffHand(itemId)
    if RequestOffHand then RequestOffHand:FireServer(itemId) end
end
local pendingCarry = {}   -- key → เวลาหมดอายุ: เพิ่งขอพก รอ Tool จาก server (อย่าเพิ่งล้างช่อง)
local suppress    = {}   -- key → เวลาหมดอายุ: เพิ่งสั่งเลิกพก (อย่าให้ autofill ดูดกลับขึ้นมา)
local reconcile   -- fwd: เก็บกวาดช่องหลัง pendingCarry/suppress หมดอายุ (ตัวจริงอยู่หลัง autofill)
local function requestCarry(addKey, removeKey)
    if not RequestCarryItem then return end
    -- 📜 ใบ Blueprint ไม่มี Tool — อย่าส่ง key ใบให้ server สร้าง/ลบ Tool
    if addKey and addKey:match("^blueprint:") then addKey = nil end
    if removeKey and removeKey:match("^blueprint:") then removeKey = nil end
    if not addKey and not removeKey then return end
    if addKey    then pendingCarry[addKey]    = os.clock() + 3 end
    if removeKey then suppress[removeKey]     = os.clock() + 3 ; pendingCarry[removeKey] = nil end
    RequestCarryItem:FireServer(addKey, removeKey)
    -- ⏳ ไม่มีลูปโพลคอยทุก 0.6 วิแล้ว — นัดเก็บกวาดครั้งเดียวตอน pending/suppress หมดอายุ
    --    (Tool ที่ขอไม่มาจริง = ล้างช่อง · เลิกพกไม่สำเร็จ = ดูดขึ้นช่องเดิม)
    task.delay(3.05, function() if reconcile then reconcile() end end)
end

-- ♾️ (2026-10-01) กระเป๋าไม่จำกัดช่อง — สร้างช่องเพิ่มตามของจริง (ensureSlots) เกิน VISIBLE_MAX ช่องเลื่อนดูใน ScrollingFrame
local SLOTS = 0                 -- จำนวนช่องที่สร้างแล้ว (โตขึ้นเรื่อยๆ ไม่มีเพดาน)
local MIN_SHOWN = 3             -- โชว์อย่างน้อยเท่านี้ + เผื่อช่องว่างท้ายสุด 1 ช่องเสมอ (ไว้ลากของจากคลังมาใส่)
local VISIBLE_MAX = 8           -- กว้างสุดที่เห็นพร้อมกัน เกินนี้เลื่อนแนวนอน
local SyncShop = Remotes.get("SyncShop")
if not SyncShop then
    warn("[HotbarController] ไม่พบ SyncShop — ช่องตามระดับกระเป๋าจะไม่อัปเดต")
    return
end
local bagSlots = nil            -- ช่องที่ปลดแล้วตามระดับกระเป๋า (nil = ยังไม่ sync → แสดงครบ)
local slots, known = {}, {}
local equippedSlot = nil
local mats, roomItems = {}, {}
local blueprints = {}   -- 📜 bpId → จำนวนใบ (SyncCraftBook.blueprints) · ช่องใบเป็นช่องเสมือน ไม่มี Tool (M4 S4)
local okBPD, BlueprintDefs = pcall(require, waitFor(Modules, "BlueprintDefs")); if not okBPD then BlueprintDefs = nil end
local SyncCraftBook, RequestUseBlueprint = nil, nil   -- 📜 ผูกท้ายไฟล์ (Remotes.get มี timeout — ไม่บล็อก hotbar)
local slotFrames = {}
local press, drag = nil, nil
local equipSlot, startDrag, render, applyBagSlots

local function hideNative() pcall(function() StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false) end) end
hideNative()

local CARPET_COLOR = Color3.fromRGB(150,90,200)

local function keyOfTool(t)
    local cat = t:GetAttribute("Cat")
    if cat then return cat..":"..tostring(t:GetAttribute("Id")) end
    return "named:"..t.Name
end
local function containers()
    local c = { player:FindFirstChild("Backpack") }; if player.Character then table.insert(c, player.Character) end; return c
end
local function toolForKey(key)
    for _, cont in ipairs(containers()) do if cont then for _, t in ipairs(cont:GetChildren()) do
        if t:IsA("Tool") and keyOfTool(t)==key then return t end end end end
end
local function infoForKey(key)
    if not key then return nil end
    local cat, id = key:match("^(%a+):(.+)$")
    if cat=="material" then local d=MaterialDefs.Get(id); if d then return {name=d.name,color=d.color,count=mats[id] or 0} end
    elseif cat=="room" then local gradeStr=id:match("^(%d+)_"); local d=gradeStr and RoomDefs.Get(tonumber(gradeStr)); local modelId=id:match("^%d+_(.+)$"); local md=RoomModelDefs and modelId and RoomModelDefs.Get(modelId); if d then return {name=(md and md.displayName) or d.name,color=d.color,count=roomItems[id] or 0,room=true} end
    elseif cat=="shop" then local d=ShopDefs.Get(id); if d then return {name=d.name,color=d.color,count=shopItems[id] or 0} end
    elseif cat=="blueprint" then local d=BlueprintDefs and BlueprintDefs.ById and BlueprintDefs.ById[id]; if d then return {name="📜 "..d.name,color=Color3.fromRGB(70,110,170),count=tonumber(blueprints[id]) or 0,blueprint=true} end
    elseif cat=="named" then return {name=(id=="FlyingCarpet" and "Flying Carpet" or id), color=CARPET_COLOR, count=nil} end
end

local bar = Instance.new("Frame")
bar.Name="Bar"; bar.AnchorPoint=Vector2.new(0.5,1); bar.Position=UDim2.new(0.5,0,1,-10)
-- กว้าง = 8 ช่อง + ช่อง off-hand + ช่องว่างคั่นกลาง (รวม padding แล้วห่างเท่า 1 ช่องพอดี)
bar.Size=UDim2.fromOffset((VISIBLE_MAX+1)*58 + 46 + VISIBLE_MAX*6 + 6, 66); bar.BackgroundTransparency=1; bar.Parent=gui
do local l=Instance.new("UIListLayout"); l.FillDirection=Enum.FillDirection.Horizontal; l.Padding=UDim.new(0,6); l.HorizontalAlignment=Enum.HorizontalAlignment.Center; l.VerticalAlignment=Enum.VerticalAlignment.Top; l.SortOrder=Enum.SortOrder.LayoutOrder; l.Parent=bar end
-- ♾️ ช่องกระเป๋าอยู่ใน ScrollingFrame (ช่องมือซ้ายอยู่นอก ไม่เลื่อนหาย) — กว้างตามจำนวนช่องที่โชว์ สูงสุด VISIBLE_MAX
local slotScroll = Instance.new("ScrollingFrame")
slotScroll.Name="SlotScroll"; slotScroll.LayoutOrder=1; slotScroll.BackgroundTransparency=1; slotScroll.BorderSizePixel=0
slotScroll.Size=UDim2.fromOffset(VISIBLE_MAX*58 + (VISIBLE_MAX-1)*6, 66)
slotScroll.ScrollingDirection=Enum.ScrollingDirection.X; slotScroll.AutomaticCanvasSize=Enum.AutomaticSize.X
slotScroll.CanvasSize=UDim2.new(0,0,0,0); slotScroll.ScrollBarThickness=6; slotScroll.ScrollBarImageColor3=Color3.fromRGB(140,150,170)
slotScroll.HorizontalScrollBarInset=Enum.ScrollBarInset.None; slotScroll.Parent=bar
do local l=Instance.new("UIListLayout"); l.FillDirection=Enum.FillDirection.Horizontal; l.Padding=UDim.new(0,6); l.SortOrder=Enum.SortOrder.LayoutOrder; l.Parent=slotScroll end

local toast = Instance.new("TextLabel")
toast.AnchorPoint=Vector2.new(0.5,1); toast.Position=UDim2.new(0.5,0,1,-104); toast.Size=UDim2.fromOffset(280,24)
toast.BackgroundTransparency=1; toast.Font=Enum.Font.GothamMedium; toast.TextScaled=true; toast.TextColor3=Color3.fromRGB(255,230,140); toast.Text=""; toast.Parent=gui
do local cc=Instance.new("UITextSizeConstraint"); cc.MaxTextSize=14; cc.Parent=toast end
local toastTok=0
local function showToast(m) toast.Text=m; toastTok+=1; local t=toastTok; task.delay(1.5,function() if t==toastTok then toast.Text="" end end) end

local ghostLayer = Instance.new("ScreenGui"); ghostLayer.Name="HBDragGhost"; ghostLayer.IgnoreGuiInset=true
ghostLayer.DisplayOrder=1000; ghostLayer.ResetOnSpawn=false
local playerGui = waitFor(player, "PlayerGui")
if not playerGui then
    warn("[HotbarController] ไม่พบ PlayerGui — หยุดทำงาน")
    return
end
ghostLayer.Parent=playerGui
local ghost = Instance.new("Frame"); ghost.Size=UDim2.fromOffset(52,52); ghost.AnchorPoint=Vector2.new(0.5,0.5)
ghost.BackgroundColor3=Color3.fromRGB(50,54,66); ghost.BackgroundTransparency=0.15; ghost.Visible=false; ghost.Parent=ghostLayer
do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,9); c.Parent=ghost
   local st=Instance.new("UIStroke"); st.Color=Color3.fromRGB(255,215,90); st.Thickness=2; st.Parent=ghost end
local ghostSw=Instance.new("Frame"); ghostSw.AnchorPoint=Vector2.new(0.5,0.5); ghostSw.Position=UDim2.fromScale(0.5,0.5); ghostSw.Size=UDim2.fromOffset(22,22); ghostSw.BorderSizePixel=0; ghostSw.Parent=ghost
do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,6); c.Parent=ghostSw end

local function makeSlot(i)
    local sf = Instance.new("TextButton")
    sf.Name="Slot"..i; sf.Size=UDim2.fromOffset(58,58); sf.BackgroundColor3=Color3.fromRGB(30,32,40)
    sf.AutoButtonColor=false; sf.Text=""; sf.BorderSizePixel=0; sf.LayoutOrder=i; sf.Parent=slotScroll
    local corner=Instance.new("UICorner"); corner.CornerRadius=UDim.new(0,9); corner.Parent=sf
    local stroke=Instance.new("UIStroke"); stroke.Color=Color3.fromRGB(70,75,90); stroke.Thickness=2; stroke.Parent=sf
    local numLbl=Instance.new("TextLabel"); numLbl.Size=UDim2.fromOffset(14,14); numLbl.Position=UDim2.fromOffset(3,2); numLbl.BackgroundTransparency=1
    numLbl.Font=Enum.Font.GothamBold; numLbl.TextScaled=true; numLbl.TextColor3=Color3.fromRGB(150,155,170); numLbl.Text=tostring(i); numLbl.TextXAlignment=Enum.TextXAlignment.Left; numLbl.Parent=sf
    local sw=Instance.new("Frame"); sw.AnchorPoint=Vector2.new(0.5,0); sw.Position=UDim2.new(0.5,0,0,15); sw.Size=UDim2.fromOffset(20,20); sw.BackgroundColor3=Color3.fromRGB(60,63,75); sw.BorderSizePixel=0; sw.Visible=false; sw.Parent=sf
    do local cc=Instance.new("UICorner"); cc.CornerRadius=UDim.new(0,6); cc.Parent=sw end
    local iconHolder=Instance.new("Frame"); iconHolder.Name="IconHolder"; iconHolder.AnchorPoint=Vector2.new(0.5,0); iconHolder.Position=UDim2.new(0.5,0,0,6); iconHolder.Size=UDim2.fromOffset(32,32); iconHolder.BackgroundTransparency=1; iconHolder.Visible=false; iconHolder.Parent=sf
    local nameLbl=Instance.new("TextLabel"); nameLbl.AnchorPoint=Vector2.new(0.5,1); nameLbl.Position=UDim2.new(0.5,0,1,-12); nameLbl.Size=UDim2.new(1,-4,0,13); nameLbl.BackgroundTransparency=1
    nameLbl.Font=Enum.Font.GothamMedium; nameLbl.TextScaled=true; nameLbl.TextColor3=Color3.new(1,1,1); nameLbl.Text=""; nameLbl.Parent=sf
    do local cc=Instance.new("UITextSizeConstraint"); cc.MaxTextSize=10; cc.Parent=nameLbl end
    local countLbl=Instance.new("TextLabel"); countLbl.AnchorPoint=Vector2.new(1,1); countLbl.Position=UDim2.new(1,-3,1,-1); countLbl.Size=UDim2.fromOffset(28,13); countLbl.BackgroundTransparency=1
    countLbl.Font=Enum.Font.GothamBold; countLbl.TextScaled=true; countLbl.TextColor3=Color3.fromRGB(120,220,150); countLbl.TextXAlignment=Enum.TextXAlignment.Right; countLbl.Text=""; countLbl.Parent=sf
    do local cc=Instance.new("UITextSizeConstraint"); cc.MaxTextSize=12; cc.Parent=countLbl end
    slotFrames[i] = { frame=sf, stroke=stroke, swatch=sw, iconHolder=iconHolder, nameLbl=nameLbl, countLbl=countLbl }
    sf.InputBegan:Connect(function(inp)
        if (inp.UserInputType==Enum.UserInputType.MouseButton1 or inp.UserInputType==Enum.UserInputType.Touch) and slots[i] then
            press = { slot=i, sx=inp.Position.X, sy=inp.Position.Y }
        end
    end)
end
-- สร้างช่องให้ครบ n ช่อง (ไม่ลดลง — ช่องที่เกินแค่ซ่อนใน applyBagSlots)
local function ensureSlots(n)
    while SLOTS < n do SLOTS += 1; makeSlot(SLOTS) end
end
ensureSlots(VISIBLE_MAX)

-- 🤚 ช่องมือซ้าย (ซ้ายสุดของบาร์) — ไม่นับเป็นช่องกระเป๋า และกดเลขเรียกไม่ได้ (ถือเฉยๆ เอา effect)
local offSlot = {}
do
    local sf = Instance.new("TextButton")
    sf.Name="OffHand"; sf.Size=UDim2.fromOffset(58,58); sf.BackgroundColor3=Color3.fromRGB(26,30,44)
    sf.AutoButtonColor=false; sf.Text=""; sf.BorderSizePixel=0; sf.LayoutOrder=-1; sf.Parent=bar   -- ซ้ายสุด (ก่อนช่องว่างคั่น)
    do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,9); c.Parent=sf end
    local stroke=Instance.new("UIStroke"); stroke.Color=Color3.fromRGB(90,140,190); stroke.Thickness=2; stroke.Parent=sf
    local tag=Instance.new("TextLabel"); tag.Size=UDim2.fromOffset(26,12); tag.Position=UDim2.fromOffset(3,2); tag.BackgroundTransparency=1
    tag.Font=Enum.Font.GothamBold; tag.TextScaled=true; tag.TextColor3=Color3.fromRGB(120,170,220); tag.Text="OFF"
    tag.TextXAlignment=Enum.TextXAlignment.Left; tag.Parent=sf
    local iconHolder=Instance.new("Frame"); iconHolder.Name="IconHolder"; iconHolder.AnchorPoint=Vector2.new(0.5,0)
    iconHolder.Position=UDim2.new(0.5,0,0,6); iconHolder.Size=UDim2.fromOffset(32,32); iconHolder.BackgroundTransparency=1
    iconHolder.Visible=false; iconHolder.Parent=sf
    local nameLbl=Instance.new("TextLabel"); nameLbl.AnchorPoint=Vector2.new(0.5,1); nameLbl.Position=UDim2.new(0.5,0,1,-2)
    nameLbl.Size=UDim2.new(1,-4,0,13); nameLbl.BackgroundTransparency=1; nameLbl.Font=Enum.Font.GothamMedium
    nameLbl.TextScaled=true; nameLbl.TextColor3=Color3.fromRGB(190,215,240); nameLbl.Text=""; nameLbl.Parent=sf
    do local cc=Instance.new("UITextSizeConstraint"); cc.MaxTextSize=10; cc.Parent=nameLbl end
    offSlot = { frame=sf, stroke=stroke, iconHolder=iconHolder, nameLbl=nameLbl }
    -- ช่องว่างคั่นระหว่าง off-hand กับ hotbar — กว้าง 46 + padding 6×2 = 58 (เท่า 1 ช่องพอดี)
    local gap = Instance.new("Frame")
    gap.Name="OffHandGap"; gap.Size=UDim2.fromOffset(46,58); gap.BackgroundTransparency=1
    gap.BorderSizePixel=0; gap.LayoutOrder=0; gap.Parent=bar
    sf.InputBegan:Connect(function(inp)
        if (inp.UserInputType==Enum.UserInputType.MouseButton1 or inp.UserInputType==Enum.UserInputType.Touch) and offKey then
            press = { slot="off", sx=inp.Position.X, sy=inp.Position.Y }
        end
    end)
end

local function renderOff()
    local inf = offKey and infoForKey(offKey) or nil
    if inf then
        offSlot.nameLbl.Text = inf.name
        if offSlot.iconKey ~= offKey then
            if offSlot.iconObj then offSlot.iconObj:Destroy() end
            offSlot.iconObj = RoomIconBuilder.CreateShop(offSlot.iconHolder, offKey:match("^shop:(.+)$"))
            offSlot.iconKey = offKey
        end
        offSlot.iconHolder.Visible = (offSlot.iconObj ~= nil)
    else
        offSlot.nameLbl.Text = ""
        offSlot.iconHolder.Visible = false
        if offSlot.iconObj then offSlot.iconObj:Destroy(); offSlot.iconObj=nil; offSlot.iconKey=nil end
    end
end

function render()
    renderOff()
    for i=1,SLOTS do
        local sfi=slotFrames[i]; local key=slots[i]
        -- 🎒 ของหมดหรือ Tool ถูกลบไปแล้ว → ล้างช่องทิ้ง
        --    (infoForKey อ่านจาก "คลัง" ไม่ใช่ Tool ที่พกจริง ถ้าไม่ล้างช่องจะค้างโชว์ x0 แล้วกดไม่ขึ้น)
        -- 📜 ช่องใบ Blueprint ไม่มี Tool — ล้างเมื่อจำนวนใบเหลือ 0 (ไม่ค้าง x0)
        local bpId = key and key:match("^blueprint:(.+)$")
        if key and ((bpId and (tonumber(blueprints[bpId]) or 0) <= 0) or (not bpId and not toolForKey(key))) then
            local waiting = pendingCarry[key]
            if waiting and os.clock() < waiting then
                -- เพิ่งลากเข้าช่อง — รอ server สร้าง Tool ก่อน อย่าเพิ่งล้าง
            else
                pendingCarry[key] = nil
                slots[i] = nil ; known[key] = nil ; key = nil   -- ล้าง known ด้วย — ถ้าซื้อชนิดนี้ใหม่ autofill จะได้วางช่องให้อีก
                if equippedSlot == i then equippedSlot = nil end
            end
        end
        local inf=infoForKey(key)
        if inf then
            sfi.nameLbl.Text=inf.name
            local isRoom = key:match("^room:") and true or false
            local isMat  = key:match("^material:") and true or false
            local isShop = key:match("^shop:") and true or false
            if isRoom or isMat or isShop then
                -- ไอคอน ViewportFrame โมเดลจริง (ห้อง/วัตถุดิบ) — cache ตาม key กัน rebuild ทุก render
                sfi.swatch.Visible=false
                if sfi.iconKey ~= key then
                    if sfi.iconObj then sfi.iconObj:Destroy() end
                    if isRoom then
                        sfi.iconObj = RoomIconBuilder.Create(sfi.iconHolder, key:match("^room:%d+_(.+)$"))
                    elseif isShop then
                        sfi.iconObj = RoomIconBuilder.CreateShop(sfi.iconHolder, key:match("^shop:(.+)$"))
                    else
                        local def = MaterialDefs.Get(key:match("^material:(.+)$"))
                        sfi.iconObj = def and RoomIconBuilder.CreateMaterial(sfi.iconHolder, def.icon) or nil
                    end
                    sfi.iconKey = key
                end
                sfi.iconHolder.Visible = (sfi.iconObj ~= nil)
                if sfi.iconObj == nil then sfi.swatch.Visible=true; sfi.swatch.BackgroundColor3=inf.color end
            else
                if sfi.iconObj then sfi.iconObj:Destroy(); sfi.iconObj=nil; sfi.iconKey=nil end
                sfi.iconHolder.Visible=false
                sfi.swatch.Visible=true; sfi.swatch.BackgroundColor3=inf.color
            end
            if inf.count~=nil then sfi.countLbl.Text="x"..tostring(inf.count); sfi.countLbl.TextColor3 = inf.count>0 and Color3.fromRGB(120,220,150) or Color3.fromRGB(200,90,90)
            else sfi.countLbl.Text="" end
        else
            sfi.swatch.Visible=false; sfi.iconHolder.Visible=false; sfi.nameLbl.Text=""; sfi.countLbl.Text=""
            if sfi.iconObj then sfi.iconObj:Destroy(); sfi.iconObj=nil; sfi.iconKey=nil end
        end
        sfi.stroke.Color = (equippedSlot==i) and Color3.fromRGB(255,215,90) or Color3.fromRGB(70,75,90)
        sfi.stroke.Thickness = (equippedSlot==i) and 3 or 2
    end
    -- 🎒 จำนวนช่องที่โชว์ขึ้นกับ bagSlots + ช่องสุดท้ายที่มีของ ⇒ อัปท้าย render ทุกครั้ง (เดิมโพลทุก 0.5 วิ)
    if applyBagSlots then applyBagSlots() end
end

local function slotOfKey(key) for i=1,SLOTS do if slots[i]==key then return i end end end
local function firstEmpty()
    for i=1,SLOTS do if not slots[i] then return i end end
    ensureSlots(SLOTS+1) ; return SLOTS   -- ♾️ ไม่มีช่องว่าง = เพิ่มช่องใหม่ (ไม่มี "กระเป๋าเต็ม")
end
local function autofill()
    for _, cont in ipairs(containers()) do if cont then for _, t in ipairs(cont:GetChildren()) do
        if t:IsA("Tool") then local key=keyOfTool(t)
            local hushed = suppress[key] and os.clock() < suppress[key]
            if not known[key] and not hushed then known[key]=true; local e=firstEmpty(); if e then slots[e]=key end end
        end end end end
    render()
end
function reconcile() autofill() end   -- autofill เรียก render() ท้ายสุดอยู่แล้ว (ต้องอยู่หลัง autofill — จะมองเห็น upvalue)

local function slotUnderPoint(x, y)
    for i=1,SLOTS do
        local f = slotFrames[i].frame; local ap, as = f.AbsolutePosition, f.AbsoluteSize
        -- ช่องที่เลื่อนออกนอกกรอบ ScrollingFrame (ถูก clip) ห้ามนับเป็นเป้าวาง
        local cp, cs = slotScroll.AbsolutePosition, slotScroll.AbsoluteSize
        local inClip = x>=cp.X and x<=cp.X+cs.X and y>=cp.Y and y<=cp.Y+cs.Y
        if f.Visible and inClip and x>=ap.X and x<=ap.X+as.X and y>=ap.Y and y<=ap.Y+as.Y then return i end
    end
    local f = offSlot.frame; local ap, as = f.AbsolutePosition, f.AbsoluteSize
    if x>=ap.X and x<=ap.X+as.X and y>=ap.Y and y<=ap.Y+as.Y then return "off" end
end
local function moveGhost(x,y) ghost.Position = UDim2.fromOffset(x,y) end
function startDrag(key, source, x, y)
    drag = { key=key, source=source }
    local inf = infoForKey(key)
    ghostSw.BackgroundColor3 = inf and inf.color or Color3.fromRGB(120,120,120)
    ghost.Visible = true; moveGhost(x,y)
end
local function endDrag() drag=nil; ghost.Visible=false end
local function resolveDrop(x,y)
    local target = slotUnderPoint(x,y)

    -- 🤚 ลากจากช่องมือซ้าย
    if drag.source=="off" then
        local key = offKey
        if target == "off" then render() ; return end          -- วางที่เดิม = ไม่เกิดอะไร
        offKey = nil ; requestOffHand(nil)
        if type(target)=="number" and key then                 -- ย้ายมามือขวา (สร้าง Tool ให้)
            local prev = slots[target]
            requestCarry(key, prev)
            if prev then known[prev] = nil end
            slots[target] = key ; known[key] = true
        end
        render() ; return
    end

    -- 🤚 ลากมาลงช่องมือซ้าย (รับเฉพาะไอเทมร้านที่ถือแล้วมีผล — server เป็นคนตรวจซ้ำ)
    if target == "off" then
        local key = drag.key
        local itemId = key and key:match("^shop:(.+)$")
        -- 🏷️ รับเฉพาะ tag "passive" (server ก็ตรวจซ้ำ — ที่นี่เพื่อบอกเหตุผลทันที)
        if itemId and not ShopDefs.HasTag(itemId, ShopDefs.PASSIVE) then
            local d = ShopDefs.Get(itemId)
            showToast((d and d.name or "This item") .. " has no passive effect")
            render() ; return
        end
        if itemId then
            requestOffHand(itemId)
            offKey = key
            if drag.source ~= "inv" then                        -- มาจากช่อง hotbar → ช่องนั้นว่าง (server เอาออกจากชุดที่พกให้)
                local i = tonumber(drag.source:match("^hotbar:(%d+)$"))
                if i then slots[i] = nil ; known[key] = nil ; suppress[key] = os.clock() + 3 end
            end
        else
            showToast("Only passive Shop items can go in the off-hand")
        end
        render() ; return
    end

    if drag.source=="inv" then
        -- ลากจากคลังมาลงช่อง
        if target then
            local newKey, prev = drag.key, slots[target]
            local onBar = slotOfKey(newKey)
            if onBar then
                -- มีอยู่บนบาร์อยู่แล้ว = แค่สลับตำแหน่ง (ไม่ต้องยุ่ง server)
                slots[onBar] = prev ; slots[target] = newKey
            else
                -- ของใหม่เข้าช่อง — ถ้าช่องนั้นมีของอยู่ก็เอาออกจากชุดพกแทนกัน
                requestCarry(newKey, prev)
                if prev then known[prev] = nil end
                slots[target] = newKey ; known[newKey] = true
            end
        end
    else
        local i = tonumber(drag.source:match("^hotbar:(%d+)$"))
        if i then
            if target and target~=i then slots[i],slots[target] = slots[target],slots[i]
            elseif not target then
                -- ลากออกนอกบาร์ = เลิกพก (ของยังอยู่ในคลัง) ⇒ ช่องว่างให้ของชิ้นอื่น
                local key = slots[i]
                slots[i] = nil
                if key then known[key] = nil ; requestCarry(nil, key) end
            end
        end
    end
    render()
end

UIS.InputChanged:Connect(function(inp)
    if inp.UserInputType~=Enum.UserInputType.MouseMovement and inp.UserInputType~=Enum.UserInputType.Touch then return end
    local x,y = inp.Position.X, inp.Position.Y
    if press and not drag then
        local dx,dy = x-press.sx, y-press.sy
        if (dx*dx+dy*dy) > 64 then
            if press.slot == "off" then startDrag(offKey, "off", x, y)
            else startDrag(slots[press.slot], "hotbar:"..press.slot, x, y) end
        end
    end
    if drag then moveGhost(x,y) end
end)
UIS.InputEnded:Connect(function(inp)
    if inp.UserInputType~=Enum.UserInputType.MouseButton1 and inp.UserInputType~=Enum.UserInputType.Touch then return end
    local x,y = inp.Position.X, inp.Position.Y
    if drag then resolveDrop(x,y); endDrag()
    elseif press and press.slot ~= "off" then equipSlot(press.slot) end   -- ช่องมือซ้ายคลิกไม่มีผล (ถือเฉยๆ)
    press=nil
end)

invDragBegin.Event:Connect(function(key)
    if not key then return end
    local mp = UIS:GetMouseLocation()
    startDrag(key, "inv", mp.X, mp.Y)
end)

local function updateEquippedHighlight()
    equippedSlot=nil; local char=player.Character
    if char then local eq=char:FindFirstChildWhichIsA("Tool"); if eq then equippedSlot=slotOfKey(keyOfTool(eq)) end end
    render()
end
function equipSlot(i)
    local key=slots[i]; if not key then return end
    -- 📜 ช่องใบ = ใช้ใบ (server ตรวจ/หักเอง แล้ว SyncCraftBook มาอัปจำนวน)
    local bpId = key:match("^blueprint:(.+)$")
    if bpId then if RequestUseBlueprint then RequestUseBlueprint:FireServer(bpId) end return end
    local char=player.Character; if not char then return end
    local hum=char:FindFirstChildWhichIsA("Humanoid"); if not hum then return end
    local eq=char:FindFirstChildWhichIsA("Tool")
    if eq and keyOfTool(eq)==key then hum:UnequipTools()
    else local tool=toolForKey(key); if tool then hum:EquipTool(tool) else showToast("ไม่มีไอเทมนี้แล้ว") end end
end

local keyMap={Enum.KeyCode.One,Enum.KeyCode.Two,Enum.KeyCode.Three,Enum.KeyCode.Four,Enum.KeyCode.Five,Enum.KeyCode.Six,Enum.KeyCode.Seven,Enum.KeyCode.Eight}
for i,kc in ipairs(keyMap) do
    CAS:BindAction("HBSlot"..i, function(_,st) if st==Enum.UserInputState.Begin then equipSlot(i) end return Enum.ContextActionResult.Sink end, false, kc)
end

local function hookChar(char)
    -- Tool เข้า Character ตรง ๆ (server สั่งให้พก) — ต้อง autofill ด้วย ไม่ใช่แค่หาช่องที่ถืออยู่
    char.ChildAdded:Connect(function(c) if c:IsA("Tool") then task.wait(); autofill(); updateEquippedHighlight() end end)
    char.ChildRemoved:Connect(function(c) if c:IsA("Tool") then task.wait(); updateEquippedHighlight() end end)
    task.wait(0.4); autofill(); updateEquippedHighlight()
end
if player.Character then hookChar(player.Character) end
player.CharacterAdded:Connect(function(c) hideNative(); hookChar(c) end)

local function onSync() autofill(); render() end
SyncInventory.OnClientEvent:Connect(function(t) if type(t)=="table" then mats=t; onSync() end end)
SyncRoomItems.OnClientEvent:Connect(function(t) if type(t)=="table" then roomItems=t; onSync() end end)

-- 🎒 ของเข้า/ออกกระเป๋า = เหตุการณ์ (เดิมโพล autofill ทุก 0.6 วิ)
--    เกิดใหม่หนี่ง = Backpack ใบใหม่ ⇒ ผูกใหม่ทุกใบ และ :Disconnect ใบเก่าเสมอ (กัน connection ค้าง)
local packConns = {}
local function autofillSoon() task.defer(autofill) end   -- รอให้ attribute Cat/Id ของ Tool มาครบก่อนอ่าน
local function hookBackpack()
    for _, c in ipairs(packConns) do c:Disconnect() end
    table.clear(packConns)
    local pack = player:FindFirstChild("Backpack")
    if not pack then return end
    table.insert(packConns, pack.ChildAdded:Connect(function(c) if c:IsA("Tool") then autofillSoon() end end))
    table.insert(packConns, pack.ChildRemoved:Connect(function(c) if c:IsA("Tool") then autofillSoon() end end))
end
hookBackpack()
player.ChildAdded:Connect(function(c) if c:IsA("Backpack") then hookBackpack(); autofillSoon() end end)


render()


-- ขอ sync คลังห้องตอนพร้อม (กัน push แรกตอน join หลุด → hotbar โชว์ x0)
local RequestRoomSync = Remotes.get("RequestRoomSync")
if RequestRoomSync then
    task.defer(function() RequestRoomSync:FireServer() end)
end

-- 🎒 แสดงช่อง hotbar ตามระดับกระเป๋า — ช่องที่ยังไม่ปลดจะถูกซ่อน
-- เผื่อ 1 ช่องให้ของที่ไม่นับโควตากระเป๋า (เช่น Flying Carpet) และไม่ซ่อนช่องที่มีของอยู่จริง
-- ♾️ (2026-10-01) ไม่จำกัดช่องแล้ว: โชว์ = ช่องสุดท้ายที่มีของ + ช่องว่าง 1 ช่อง (อย่างน้อย MIN_SHOWN) — bagSlots จาก SyncShop ไม่ใช้เป็นเพดานอีก
--    เกิน VISIBLE_MAX → ScrollingFrame เลื่อนดู (AutomaticCanvasSize X)
function applyBagSlots()
    local used = 0
    for k = 1, SLOTS do
        if slots[k] then used = k end          -- ช่องสุดท้ายที่มีของอยู่จริง
    end
    local shown = math.max(MIN_SHOWN, used + 1)
    ensureSlots(shown)
    for k = 1, SLOTS do
        local sf = slotFrames[k]
        if sf and sf.frame then sf.frame.Visible = (k <= shown) end
    end
    local v = math.min(shown, VISIBLE_MAX)
    slotScroll.Size = UDim2.fromOffset(v*58 + (v-1)*6, 66)
    bar.Size = UDim2.fromOffset(58 + 46 + slotScroll.Size.X.Offset + 12, 66)
end

SyncShop.OnClientEvent:Connect(function(t)
    if type(t) ~= "table" then return end
    if t.Items then shopItems = t.Items end
    if t.OffHand ~= nil then
        offKey = (t.OffHand ~= false) and ("shop:" .. t.OffHand) or nil
        render()
    end
    if t.BagSlots == nil then return end
    bagSlots = t.BagSlots
    if t.Items then shopItems = t.Items end
    applyBagSlots()
end)

-- (เดิมมีลูปเรียก applyBagSlots ทุก 0.5 วิ — ย้ายไปท้าย render() แล้ว ช่องเปลี่ยนเมื่อไรก็อัปเมื่อนั้น)

-- ขอ sync เองหลังต่อ handler (push ตอน join มาก่อน controller พร้อม จะหลุด)
do
    local RequestShopSync = Remotes.get("RequestShopSync")
    if RequestShopSync then
        pcall(function() RequestShopSync:FireServer() end)
    end
end

-- 📜 ใบ Blueprint ใน hotbar (M4 S4) — จำนวนจาก SyncCraftBook · ไม่มี remote = ช่องใบไม่ทำงาน (warn)
task.spawn(function()
    SyncCraftBook = Remotes.get("SyncCraftBook")
    RequestUseBlueprint = Remotes.get("RequestUseBlueprint")
    if not SyncCraftBook then warn("[HotbarController] ไม่พบ SyncCraftBook — ช่องใบ Blueprint จะไม่แสดง") return end
    SyncCraftBook.OnClientEvent:Connect(function(t)
        if type(t) ~= "table" or type(t.blueprints) ~= "table" then return end
        blueprints = t.blueprints; render()
    end)
end)
