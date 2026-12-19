-- CraftController · M6 UI คราฟห้องใหม่ (RequestCraftRoom) · สร้างโดย Souta 5 ต.ค. 2026
-- ⚠️ ยัง Enabled=false — ตัวจริงยังเป็น CraftController เดิมจนถึง slice 8
-- CraftBook มาทาง push SyncCraftBook อย่างเดียว { learned={[bp_zone_<Zone>]=true}, blueprints={...} }
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")

local WAIT = 10
local function waitFor(parent, name)
    local inst = parent and parent:WaitForChild(name, WAIT)
    if not inst then
        warn(("[CraftController] ไม่พบ %s ภายใน %d วิ"):format(name, WAIT))
    end
    return inst
end

local Modules = waitFor(RS, "Modules")
local RemotesM = waitFor(Modules, "Remotes")
local RecipeDefsM = waitFor(Modules, "RecipeDefs")
local CoreTierDefsM = waitFor(Modules, "CoreTierDefs")
local RoomDesignDefsM = waitFor(Modules, "RoomDesignDefs")
local MaterialDefsM = waitFor(Modules, "MaterialDefs")
local NumberFormatM = waitFor(Modules, "NumberFormat")
if not (RemotesM and RecipeDefsM and CoreTierDefsM and RoomDesignDefsM and MaterialDefsM and NumberFormatM) then
    warn("[CraftController] โมดูลที่จำเป็นไม่ครบ — หยุดทำงาน")
    return
end
local Remotes = require(RemotesM)
local RecipeDefs = require(RecipeDefsM)
local CoreTierDefs = require(CoreTierDefsM)
local RoomDesignDefs = require(RoomDesignDefsM)
local MaterialDefs = require(MaterialDefsM)
local NumberFormat = require(NumberFormatM)
-- S9: ArchiveView (S6) = หน้า Archive ตัวเดียวกับกระเป๋า · ไม่มี/require พัง ⇒ ซ่อนปุ่ม Archive แต่โต๊ะคราฟยังใช้ได้
local ArchiveView = nil
do
    local m = waitFor(Modules, "ArchiveView")
    if m then
        local ok, mod = pcall(require, m)
        if ok then ArchiveView = mod else warn("[CraftController] require ArchiveView ไม่ผ่าน: " .. tostring(mod)) end
    end
end
local UILifecycle = nil
do
    local m = Modules:FindFirstChild("UILifecycle")
    if m then
        local ok, mod = pcall(require, m)
        if ok then UILifecycle = mod end
    end
end

local player = Players.LocalPlayer
local gui = script.Parent

-- remote: สร้างตอน CraftService.Init ⇒ ดึงใน task.spawn ไม่บล็อกสคริปต์
local RequestCraftRoom, CraftResult, SyncCraftBook, SyncInventory, SyncData = nil, nil, nil, nil, nil
task.spawn(function()
    RequestCraftRoom = Remotes.get("RequestCraftRoom", 15)
    CraftResult = Remotes.get("CraftResult", 15)
    SyncCraftBook = Remotes.get("SyncCraftBook", 15)
    SyncInventory = Remotes.get("SyncInventory", 15)
    SyncData = Remotes.get("SyncData", 15)
    if not (RequestCraftRoom and CraftResult and SyncCraftBook) then
        warn("[CraftController] remote คราฟห้องไม่ครบ — ปุ่มคราฟจะกดไม่ได้")
    end
end)

-- state (learned=nil = ยังไม่ได้ push แรก ⇒ UI แสดง "กำลังโหลด…")
local busy, reqSeq, pendingReq = false, 0, nil
local busyAt, MIN_LOCK = 0, 0.5        -- slice 13: ล็อกปุ่มคราฟขั้นต่ำ 0.5 วิ กันกดเบิ้ล
local inv, cash, learned = {}, 0, nil
local selZone, selDesign, selTier = nil, nil, nil

local COL = {
    bg = Color3.fromRGB(28,30,38), card = Color3.fromRGB(40,43,53), cardHover = Color3.fromRGB(52,56,70),
    green = Color3.fromRGB(70,170,90), gray = Color3.fromRGB(90,96,110),
}
-- @@m6:A
-- ===== ก้อน B1: พาเนล PanelM6 + header + Close + แถบแท็บ (ไม่มี remote ในก้อนนี้) =====
local panel = Instance.new("Frame")
panel.Name="PanelM6"; panel.AnchorPoint=Vector2.new(0.5,0.5); panel.Position=UDim2.fromScale(0.5,0.5)
panel.Size=UDim2.fromOffset(420,460); panel.BackgroundColor3=COL.bg; panel.BorderSizePixel=0; panel.Visible=false; panel.Parent=gui
do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,16); c.Parent=panel
   local st=Instance.new("UIStroke"); st.Color=Color3.fromRGB(70,75,90); st.Thickness=1.5; st.Parent=panel
   local p=Instance.new("UIPadding"); p.PaddingTop=UDim.new(0,14); p.PaddingBottom=UDim.new(0,12); p.PaddingLeft=UDim.new(0,14); p.PaddingRight=UDim.new(0,14); p.Parent=panel end

local header = Instance.new("TextLabel")
header.Name="Header"; header.Size=UDim2.new(1,-36,0,28); header.BackgroundTransparency=1; header.Font=Enum.Font.GothamBold
header.TextScaled=true; header.TextColor3=Color3.fromRGB(255,220,150); header.TextXAlignment=Enum.TextXAlignment.Left
header.Text="🔨 Craft Table"; header.Parent=panel
do local cc=Instance.new("UITextSizeConstraint"); cc.MaxTextSize=20; cc.Parent=header end

local closeBtn = Instance.new("TextButton")
closeBtn.Name="Close"; closeBtn.AnchorPoint=Vector2.new(1,0); closeBtn.Position=UDim2.new(1,0,0,0); closeBtn.Size=UDim2.fromOffset(28,28)
closeBtn.Font=Enum.Font.GothamBold; closeBtn.Text="X"; closeBtn.TextScaled=true; closeBtn.TextColor3=Color3.new(1,1,1)
closeBtn.BackgroundColor3=Color3.fromRGB(180,60,60); closeBtn.BorderSizePixel=0; closeBtn.Parent=panel
do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,8); c.Parent=closeBtn end

-- S9: ปุ่ม Archive บนหัว (desktop = ระหว่างชื่อกับ X · มือถือ = เต็มความกว้างใต้หัว — จัดใน applyLayout ก้อน B2)
local archBtn = Instance.new("TextButton")
archBtn.Name="Arch"; archBtn.AnchorPoint=Vector2.new(1,0); archBtn.Position=UDim2.new(1,-36,0,0); archBtn.Size=UDim2.fromOffset(196,28)
archBtn.Font=Enum.Font.GothamBold; archBtn.TextScaled=true; archBtn.TextColor3=Color3.new(1,1,1); archBtn.AutoButtonColor=true
archBtn.BackgroundColor3=Color3.fromRGB(90,70,150); archBtn.BorderSizePixel=0; archBtn.Visible=(ArchiveView ~= nil); archBtn.Parent=panel
do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,8); c.Parent=archBtn
   local cc=Instance.new("UITextSizeConstraint"); cc.MaxTextSize=14; cc.Parent=archBtn end
local function setArchCount(n, total)
    archBtn.Text = ("📚 Open Archive (%d / %d)"):format(tonumber(n) or 0, tonumber(total) or 0)
end
setArchCount(0, 0)

-- แถบแท็บ Rooms / Items (ปุ่มแค่สลับหน้า — ผูกคลิกใน B2)
local tabBar = Instance.new("Frame")
tabBar.Name="TabBar"; tabBar.Position=UDim2.fromOffset(0,36); tabBar.Size=UDim2.new(1,0,0,30); tabBar.BackgroundTransparency=1; tabBar.Parent=panel
do local l=Instance.new("UIListLayout"); l.FillDirection=Enum.FillDirection.Horizontal; l.Padding=UDim.new(0,8)
   l.SortOrder=Enum.SortOrder.LayoutOrder; l.Parent=tabBar end

local TABS = { "Rooms", "Items" }
local tabBtns = {}
for i, name in ipairs(TABS) do
    local b = Instance.new("TextButton")
    b.Name="Tab_"..name; b.LayoutOrder=i; b.Size=UDim2.new(0.5,-4,1,0); b.AutoButtonColor=true
    b.Font=Enum.Font.GothamBold; b.Text=name; b.TextScaled=true; b.TextColor3=Color3.new(1,1,1)
    b.BackgroundColor3=COL.card; b.BorderSizePixel=0; b.Parent=tabBar
    do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,8); c.Parent=b
       local cc=Instance.new("UITextSizeConstraint"); cc.MaxTextSize=16; cc.Parent=b end
    tabBtns[name] = b
end
local curTab = "Rooms"
-- @@m6:B1
-- ===== ก้อน B2: หน้า Rooms/Items + สลับแท็บ + openPanel/closePanel (ไม่มี remote ในก้อนนี้) =====
local pages = Instance.new("Frame")
pages.Name="Pages"; pages.Position=UDim2.fromOffset(0,74); pages.Size=UDim2.new(1,0,1,-74); pages.BackgroundTransparency=1; pages.Parent=panel

-- RoomsPage: ว่างไว้ก่อน (โซน = slice 5 · Core/ราคา/โอกาส = slice 6)
-- แท็บ Rooms = roomsTab ⊃ roomsPage (ScrollingFrame ของแถวทั้งหมด) + ปุ่มคราฟ (นอกส่วนเลื่อน · applyLayout ปักตำแหน่ง)
local roomsTab = Instance.new("Frame")
roomsTab.Name="RoomsTab"; roomsTab.Size=UDim2.fromScale(1,1); roomsTab.BackgroundTransparency=1; roomsTab.Visible=true; roomsTab.Parent=pages
local roomsPage = Instance.new("ScrollingFrame")
roomsPage.Name="RoomsPage"; roomsPage.Size=UDim2.fromScale(1,1); roomsPage.BackgroundTransparency=1; roomsPage.BorderSizePixel=0; roomsPage.Parent=roomsTab
roomsPage.CanvasSize=UDim2.fromOffset(0,290); roomsPage.ScrollingDirection=Enum.ScrollingDirection.Y; roomsPage.ScrollBarThickness=6
roomsPage.VerticalScrollBarInset=Enum.ScrollBarInset.ScrollBar   -- 290 = ล่างสุดของ OddsRow (264+22) + 4

-- ItemsPage: ป้าย "Coming soon" อย่างเดียว
local itemsPage = Instance.new("TextLabel")
itemsPage.Name="ItemsPage"; itemsPage.Size=UDim2.fromScale(1,1); itemsPage.BackgroundTransparency=1; itemsPage.Visible=false
itemsPage.Font=Enum.Font.GothamBold; itemsPage.Text="Coming soon"; itemsPage.TextScaled=true
itemsPage.TextColor3=Color3.fromRGB(150,155,170); itemsPage.Parent=pages
do local cc=Instance.new("UITextSizeConstraint"); cc.MaxTextSize=22; cc.Parent=itemsPage end

local PAGES = { Rooms = roomsTab, Items = itemsPage }
local function setTab(name)
    if not PAGES[name] then return end
    curTab = name
    for n, pg in pairs(PAGES) do pg.Visible = (n == name) end
    for n, b in pairs(tabBtns) do b.BackgroundColor3 = (n == name) and COL.green or COL.card end
end
for name, b in pairs(tabBtns) do
    b.MouseButton1Click:Connect(function() setTab(name) end)
end

-- ก้อนถัดไปเติม hook ได้ (เช่น refreshZones / refreshCraftButton) ⇒ เรียกตอนเปิด/ปิด
local openHooks, closeHooks = {}, {}
local function openPanel()
    panel.Visible = true
    setTab(curTab)
    for _, f in ipairs(openHooks) do task.spawn(f) end
end
local function closePanel()
    panel.Visible = false
    for _, f in ipairs(closeHooks) do task.spawn(f) end
end
closeBtn.MouseButton1Click:Connect(closePanel)

-- S9: มือถือ = ViewportSize.X < 700 (เกณฑ์เดียวกับ ArchiveView · Studio ทดสอบได้ด้วย attribute __TestViewportX/__TestViewportY บน CraftUI)
-- ขนาดตามจอ (แพทเทิร์นเดียวกับ InventoryController): desktop = กล่อง 420×460 + UIScale หดเมื่อจอเตี้ย · มือถือ = เต็มพื้นที่ − 16 กว้าง ≤420
local MOBILE_W, MOBILE_H = 700, 450   -- จอเตี้ยกว่า 450 (โทรศัพท์แนวนอน เช่น 740×360 / 932×430) ก็ใช้เลย์เอาต์มือถือ
local DESK_W, DESK_H = 420, 460
local CRAFT_Y, CRAFT_H = 294, 40   -- ตำแหน่งปุ่มคราฟบน desktop (เท่าเดิม) · มือถือปักล่างสุดของแท็บ
local sizeCap = Instance.new("UISizeConstraint"); sizeCap.Parent = panel
local uiScale = Instance.new("UIScale"); uiScale.Parent = panel
local function applyLayout()
    local cam = workspace.CurrentCamera
    local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
    local testX = RunService:IsStudio() and tonumber(gui:GetAttribute("__TestViewportX")) or nil
    if testX and testX > 0 then vp = Vector2.new(testX, vp.Y) end
    local testY = RunService:IsStudio() and tonumber(gui:GetAttribute("__TestViewportY")) or nil
    if testY and testY > 0 then vp = Vector2.new(vp.X, testY) end
    local mobile = vp.X < MOBILE_W or vp.Y < MOBILE_H
    local shift = (mobile and archBtn.Visible) and 36 or 0   -- มือถือ: ปุ่ม Archive กินแถวใต้หัว ⇒ ดันแท็บ/หน้าลง
    if not archBtn.Visible or mobile then
        header.Size = UDim2.new(1,-36,0,28)
        archBtn.AnchorPoint = Vector2.new(0,0); archBtn.Position = UDim2.fromOffset(0,36); archBtn.Size = UDim2.new(1,0,0,28)
    else
        header.Size = UDim2.new(1,-240,0,28)
        archBtn.AnchorPoint = Vector2.new(1,0); archBtn.Position = UDim2.new(1,-36,0,0); archBtn.Size = UDim2.fromOffset(196,28)
    end
    local cb = roomsTab:FindFirstChild("CraftBtn")   -- ยังไม่มีตอนเรียกครั้งแรก ⇒ บรรทัดสร้างปุ่มเรียก applyLayout ซ้ำ
    if mobile then
        panel.Size = UDim2.new(1,-16,1,-16); sizeCap.MaxSize = Vector2.new(DESK_W, math.huge); uiScale.Scale = 1
        roomsPage.Size = UDim2.new(1,0,1,-(CRAFT_H + 6))   -- แถวเลื่อนได้ในพื้นที่ที่เหลือ ⇒ ปุ่มคราฟอยู่ในจอเสมอ
        if cb then cb.AnchorPoint = Vector2.new(0,1); cb.Position = UDim2.fromScale(0,1) end
    else
        panel.Size = UDim2.fromOffset(DESK_W, DESK_H); sizeCap.MaxSize = Vector2.new(math.huge, math.huge)
        uiScale.Scale = math.clamp((vp.Y - 58) / DESK_H, 0.6, 1)   -- 58 = GuiInset จริง (CraftUI ไม่ตั้ง IgnoreGuiInset)
        roomsPage.Size = UDim2.fromScale(1,1)
        if cb then cb.AnchorPoint = Vector2.new(0,0); cb.Position = UDim2.fromOffset(0,CRAFT_Y) end
    end
    tabBar.Position = UDim2.fromOffset(0, 36 + shift)
    pages.Position = UDim2.fromOffset(0, 74 + shift); pages.Size = UDim2.new(1,0,1,-(74 + shift))
end
local camConn = nil
local function bindCamera()
    if camConn then camConn:Disconnect(); camConn = nil end
    local cam = workspace.CurrentCamera
    if cam then camConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(applyLayout) end
    applyLayout()
end
local camSwapConn = workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindCamera)
gui:GetAttributeChangedSignal("__TestViewportX"):Connect(applyLayout)
gui:GetAttributeChangedSignal("__TestViewportY"):Connect(applyLayout)
bindCamera()

-- คลิก: ซ่อนโต๊ะคราฟ → เปิด Archive · Back บน Archive เรียก openPanel คืน
archBtn.MouseButton1Click:Connect(function()
    if not ArchiveView then return end
    closePanel()
    ArchiveView.Open("CraftTable", openPanel)
end)
-- ตัวนับ: ค่าแรกจาก Count() แล้วตาม Changed (ยิงหลังทุก SyncCraftBook)
local archConn = nil
if ArchiveView then
    setArchCount(ArchiveView.Count())
    archConn = ArchiveView.Changed.Event:Connect(setArchCount)
end
gui.Destroying:Connect(function()
    if archConn then archConn:Disconnect() end
    if camConn then camConn:Disconnect() end
    camSwapConn:Disconnect()
end)
-- ตาย/เกิดใหม่ = ปิดเอง (เหมือนตัวเดิม)
if UILifecycle then UILifecycle.bindClose(closePanel) end
-- TAG-6-FIX6 W: the craft table is a modal window (CEO: no walking, no attack while open)
do
    local mlM = RS:FindFirstChild("Modules") and RS.Modules:FindFirstChild("ModalLock")
    local ok, ModalLock = pcall(function() return mlM and require(mlM) end)
    if ok and ModalLock then ModalLock.watch("Craft", panel, closePanel) end
end
setTab(curTab)
-- @@m6:B
-- ===== ก้อน C1: ปุ่ม 9 โซน (จาก RoomDesignDefs) + ล็อกตาม learned (ไม่มี remote ในก้อนนี้) =====
-- "<Zone> Zone" → "<Zone>" ⇒ คีย์ล็อก "bp_zone_<Zone>" (ตรงคีย์ BlueprintDefs)
local function zoneKey(z)
    return (string.gsub(z, " Zone$", ""))
end
local function zoneUnlocked(z)
    return learned ~= nil and learned["bp_zone_" .. zoneKey(z)] == true
end

-- ลำดับโซนตาม RoomDesignDefs.List (1→45) — ไม่พิมพ์ชื่อโซนเองในโค้ด
local ZONES, zoneSeen = {}, {}
for _, d in ipairs(RoomDesignDefs.List) do
    if d.zone and not zoneSeen[d.zone] and RoomDesignDefs.ByZone[d.zone] then
        zoneSeen[d.zone] = true; table.insert(ZONES, d.zone)
    end
end

local zoneGrid = Instance.new("Frame")
zoneGrid.Name="ZoneGrid"; zoneGrid.Size=UDim2.new(1,0,0,92); zoneGrid.BackgroundTransparency=1; zoneGrid.Parent=roomsPage
do local g=Instance.new("UIGridLayout"); g.CellSize=UDim2.new(1/3,-6,0,28); g.CellPadding=UDim2.fromOffset(8,4)
   g.SortOrder=Enum.SortOrder.LayoutOrder; g.Parent=zoneGrid end

local zoneBtns = {}
for i, z in ipairs(ZONES) do
    local b = Instance.new("TextButton")
    b.Name="Zone_"..zoneKey(z); b.LayoutOrder=i; b.AutoButtonColor=false; b.Active=false
    b.Font=Enum.Font.GothamBold; b.TextScaled=true; b.TextColor3=Color3.new(1,1,1)
    b.BackgroundColor3=COL.gray; b.BorderSizePixel=0; b.Parent=zoneGrid
    do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,8); c.Parent=b
       local cc=Instance.new("UITextSizeConstraint"); cc.MaxTextSize=14; cc.Parent=b end
    zoneBtns[z] = b
end

-- วาดสถานะใหม่: learned=nil ⇒ "กำลังโหลด…" · ล็อก ⇒ เทา + 🔒 + กดไม่ได้ · ปลด ⇒ กดได้ (โซนที่เลือก = เขียว)
-- (ตัวกดใน C2 เช็ก zoneUnlocked ซ้ำ ไม่พึ่ง Active อย่างเดียว)
local function refreshZones()
    for _, z in ipairs(ZONES) do
        local b = zoneBtns[z]
        if learned == nil then
            b.Text = "Loading…"; b.Active = false; b.AutoButtonColor = false
            b.BackgroundColor3 = COL.gray; b.TextTransparency = 0.4
        elseif zoneUnlocked(z) then
            b.Text = zoneKey(z) .. " Zone"; b.Active = true; b.AutoButtonColor = true; b.TextTransparency = 0
            b.BackgroundColor3 = (selZone == z) and COL.green or COL.card
        else
            b.Text = "🔒 " .. zoneKey(z) .. " Zone"; b.Active = false; b.AutoButtonColor = false
            b.BackgroundColor3 = COL.gray; b.TextTransparency = 0.4
        end
    end
end
table.insert(openHooks, refreshZones)
refreshZones()
-- @@m6:C1
-- ===== ก้อน C2: เลือกโซน → 5 design (ByZone · ชื่อจาก name) + ตัวฟัง SyncCraftBook (ก้อนนี้ไม่ยิงอะไรขึ้น server) =====
local designGrid = Instance.new("Frame")
designGrid.Name="DesignGrid"; designGrid.Position=UDim2.fromOffset(0,100); designGrid.Size=UDim2.new(1,0,0,60)
designGrid.BackgroundTransparency=1; designGrid.Parent=roomsPage
do local g=Instance.new("UIGridLayout"); g.CellSize=UDim2.new(1/3,-6,0,28); g.CellPadding=UDim2.fromOffset(8,4)
   g.SortOrder=Enum.SortOrder.LayoutOrder; g.Parent=designGrid end

local designBtns = {}
local function refreshDesigns()
    for _, b in ipairs(designBtns) do b:Destroy() end
    table.clear(designBtns)
    if not selZone then return end
    for i, d in ipairs(RoomDesignDefs.ByZone[selZone] or {}) do
        local b = Instance.new("TextButton")
        b.Name="Design_"..i; b.LayoutOrder=i; b.AutoButtonColor=true
        b.Font=Enum.Font.Gotham; b.Text=d.name or d.id; b.TextScaled=true; b.TextColor3=Color3.new(1,1,1)
        b.BackgroundColor3=(selDesign == d.id) and COL.green or COL.card; b.BorderSizePixel=0; b.Parent=designGrid
        do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,8); c.Parent=b
           local cc=Instance.new("UITextSizeConstraint"); cc.MaxTextSize=13; cc.Parent=b end
        b.MouseButton1Click:Connect(function()
            if not selZone or not zoneUnlocked(selZone) then return end
            selDesign = d.id
            refreshDesigns()
        end)
        table.insert(designBtns, b)
    end
end

-- กดโซน: เฉพาะโซนที่ปลดแล้ว · เปลี่ยนโซน ⇒ ล้าง selDesign
for z, b in pairs(zoneBtns) do
    b.MouseButton1Click:Connect(function()
        if not zoneUnlocked(z) then return end
        if selZone ~= z then selZone, selDesign = z, nil end
        refreshZones(); refreshDesigns()
    end)
end
table.insert(openHooks, refreshDesigns)

-- push จาก server: { learned={[bp_zone_<Zone>]=true}, blueprints={...} } · โซนที่เลือกอยู่โดนล็อกทีหลัง ⇒ ล้างที่เลือก
local function onCraftBook(t)
    if type(t) ~= "table" then return end
    learned = (type(t.learned) == "table") and t.learned or {}
    if selZone and not zoneUnlocked(selZone) then selZone, selDesign = nil, nil end
    refreshZones(); refreshDesigns()
end
-- remote มาจาก task.spawn ในก้อน A (Remotes.get ทีละตัว ≤15 วิ) ⇒ รอแบบมีเพดาน ไม่ error ถ้าไม่มา
task.spawn(function()
    local t0 = os.clock()
    while not SyncCraftBook and os.clock() - t0 < 50 do task.wait(0.25) end
    if SyncCraftBook then
        SyncCraftBook.OnClientEvent:Connect(onCraftBook)
        local pull = Remotes.get("RequestCraftBookSync", 15); if pull then pull:FireServer() end   -- ขอซ้ำหลังผูกตัวฟังแล้ว กัน push ตอนโหลดหลุด
    else
        warn("[CraftController] ไม่มี SyncCraftBook — ปุ่มโซนจะค้าง \"กำลังโหลด…\"")
    end
end)
-- @@m6:C
-- ===== ก้อน D1: ปุ่ม Core ตาม CoreTierDefs + ราคา (RecipeDefs.CashFor) + ช่องวัตถุดิบ (ไม่มี remote ในก้อนนี้) =====
-- Core อยู่ใน profile.Inventory คีย์ = CoreTierDefs.Tiers[i].id (แบบเดียวกับ CraftService CORE_ID) ⇒ ไม่พิมพ์ชื่อ Core เอง
local CORE_ID = {}
local CORE_SRC = {}   -- S9: ชื่อที่ผู้เล่นเห็น = CoreTierDefs.src ("A Core") ตรงกับกระเป๋า
for _, t in ipairs(CoreTierDefs.Tiers) do CORE_ID[t.tier] = t.id; CORE_SRC[t.tier] = t.src end
local function matName(id)
    local ok, row = pcall(MaterialDefs.Get, id)
    return (ok and type(row) == "table" and row.name) or tostring(id)
end
local function have(id) return id and tonumber(inv[id]) or 0 end
local function mkRow(name, y, h, cell)
    local f = Instance.new("Frame")
    f.Name=name; f.Position=UDim2.fromOffset(0,y); f.Size=UDim2.new(1,0,0,h); f.BackgroundTransparency=1; f.Parent=roomsPage
    if cell then local g=Instance.new("UIGridLayout"); g.CellSize=cell; g.CellPadding=UDim2.fromOffset(4,0)
        g.SortOrder=Enum.SortOrder.LayoutOrder; g.Parent=f end
    return f
end
local function mkCell(class, parent, name, order)
    local l = Instance.new(class)
    l.Name=name; l.LayoutOrder=order; l.Size=UDim2.fromScale(1,1); l.BackgroundColor3=COL.card; l.BorderSizePixel=0
    l.Font=Enum.Font.GothamBold; l.TextScaled=true; l.TextColor3=Color3.new(1,1,1); l.Parent=parent
    do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,6); c.Parent=l
       local cc=Instance.new("UITextSizeConstraint"); cc.MaxTextSize=12; cc.Parent=l end
    return l
end
-- แถว Core (y 168): จำนวนปุ่ม = CoreTierDefs.MaxGrade · กด ⇒ selTier แล้วเรียก selHooks (D2 เติม refreshCraftButton)
local selHooks, coreBtns, matSlots = {}, {}, {}
local coreRow = mkRow("CoreRow", 168, 30, UDim2.new(1/CoreTierDefs.MaxGrade, -4, 1, 0))
local priceLbl = mkCell("TextLabel", mkRow("PriceRow", 202, 20), "Price", 1)
local matRow = mkRow("MatRow", 226, 34, UDim2.new(1/5, -4, 1, 0))   -- วัตถุดิบสูงสุด 4 ช่อง + Core 1 ช่อง
for i = 1, 5 do matSlots[i] = mkCell("TextLabel", matRow, "Slot_"..i, i); matSlots[i].Visible = false end
-- วาดใหม่: Core (ชื่อจาก id + จำนวนในคลัง) · ราคา · วัตถุดิบ มี/ต้องการ (แดง = ไม่พอ)
local function refreshCost()
    for tier, b in pairs(coreBtns) do
        b.Text = (CORE_SRC[tier] or tostring(tier)) .. " ×" .. have(CORE_ID[tier])
        b.BackgroundColor3 = (selTier == tier) and COL.green or COL.card
    end
    local recipe = selDesign and RecipeDefs.Get(selDesign)
    local price = recipe and selTier and RecipeDefs.CashFor(selDesign, selTier)
    priceLbl.Text = "💰 Price: " .. (price and NumberFormat.Abbreviate(price) or "—")
    local list = {}
    if recipe then
        for id, q in pairs(recipe.pieces or {}) do table.insert(list, { id = id, q = q }) end
        table.sort(list, function(a, b) return a.id < b.id end)
        if selTier then table.insert(list, { id = CORE_ID[selTier], q = recipe.core or RecipeDefs.CoreQty }) end
    end
    for i, s in ipairs(matSlots) do
        local e = list[i]; s.Visible = e ~= nil
        if e then s.Text = matName(e.id) .. "\n" .. have(e.id) .. "/" .. e.q
            s.TextColor3 = (have(e.id) >= e.q) and Color3.new(1,1,1) or Color3.fromRGB(255,110,110) end
    end
end
for tier = 1, CoreTierDefs.MaxGrade do
    local b = mkCell("TextButton", coreRow, "Core_"..tier, tier); b.AutoButtonColor = true; coreBtns[tier] = b
    b.MouseButton1Click:Connect(function()
        selTier = tier; refreshCost()
        for _, f in ipairs(selHooks) do f() end
    end)
end
table.insert(openHooks, refreshCost); refreshCost()
-- @@m6:D1
-- ===== ก้อน D2: ตารางโอกาส (CoreTierDefs.GradeOdds) + ปุ่มคราฟเทา + ตัวฟัง SyncInventory/SyncData (ยังไม่ยิงอะไรขึ้น server — ผูกปุ่มคราฟใน slice 7) =====
local oddsRow, oddsCells = mkRow("OddsRow", 264, 22, UDim2.new(1/3, -4, 1, 0)), {}
local function refreshOdds()   -- จำนวนแถวตามที่ GradeOdds คืน (1-3) · % = p*100 ตอนรัน
    for _, c in ipairs(oddsCells) do c:Destroy() end; table.clear(oddsCells)
    if not selTier then return end
    for i, o in ipairs(CoreTierDefs.GradeOdds(selTier) or {}) do
        local c = mkCell("TextLabel", oddsRow, "Odds_"..i, i)
        c.Text = ("Grade %s · %s%%"):format(tostring(o.grade), string.format("%g", o.p * 100)); table.insert(oddsCells, c)
    end
end
local craftBtn = Instance.new("TextButton")
craftBtn.Name="CraftBtn"; craftBtn.Position=UDim2.fromOffset(0,294); craftBtn.Size=UDim2.new(1,0,0,40); craftBtn.BorderSizePixel=0
craftBtn.Font=Enum.Font.GothamBold; craftBtn.TextScaled=true; craftBtn.TextColor3=Color3.new(1,1,1); craftBtn.Parent=roomsTab; applyLayout()   -- นอก roomsPage (เลื่อน) ⇒ applyLayout ปักตำแหน่งตามจอ
do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,10); c.Parent=craftBtn
   local cc=Instance.new("UITextSizeConstraint"); cc.MaxTextSize=18; cc.Parent=craftBtn end
-- เหตุผลที่กดไม่ได้ (nil = กดได้) · server เช็กซ้ำทุกข้อเสมอ
local function craftBlock()
    if busy then return "Crafting…" end
    if not (selDesign and selTier) then return "Pick a room + Core" end
    if not (selZone and zoneUnlocked(selZone)) then return "🔒 Zone locked" end
    local recipe = RecipeDefs.Get(selDesign)
    if not recipe or RecipeDefs.IsEnabled(selDesign) == false then return "This room can't be crafted right now" end
    if have(CORE_ID[selTier]) < (recipe.core or RecipeDefs.CoreQty) then return "No Core" end
    for id, q in pairs(recipe.pieces or {}) do if have(id) < q then return "Missing materials" end end
    local price = RecipeDefs.CashFor(selDesign, selTier)
    if not price or cash < price then return "Not enough cash" end
    return nil
end
local function refreshCraftButton()
    refreshOdds()
    local why = craftBlock()
    craftBtn.Active = (why == nil); craftBtn.AutoButtonColor = (why == nil)
    craftBtn.BackgroundColor3 = why and COL.gray or COL.green
    craftBtn.TextTransparency = why and 0.3 or 0
    craftBtn.Text = why or "🔨 Craft"
end
local function refreshAll() refreshCost(); refreshCraftButton() end
-- เลือก design: ปุ่มถูกสร้างใหม่ทุกครั้งที่ C2 วาด ⇒ ฟัง ChildAdded/Removed + ผูกคลิกของปุ่มใหม่ (รวบเป็น defer ครั้งเดียว ไม่แก้ก้อน C)
local queued = false
local function queueRefresh()
    if queued then return end
    queued = true; task.defer(function() queued = false; refreshAll() end)
end
designGrid.ChildAdded:Connect(function(ch)
    if ch:IsA("GuiButton") then ch.MouseButton1Click:Connect(queueRefresh) end
    queueRefresh()
end)
designGrid.ChildRemoved:Connect(queueRefresh)
table.insert(selHooks, refreshCraftButton); table.insert(openHooks, refreshCraftButton)
-- push จาก server: SyncInventory = profile.Inventory ทั้งก้อน · SyncData = { Cash, IncomePerSec } (remote มาจาก task.spawn ในก้อน A)
task.spawn(function()
    local t0 = os.clock()
    while not (SyncInventory and SyncData) and os.clock() - t0 < 50 do task.wait(0.25) end
    if SyncInventory then SyncInventory.OnClientEvent:Connect(function(t) if type(t) == "table" then inv = t; refreshAll() end end)
        task.spawn(function() local r = Remotes.get("RequestInventorySync", 15); if r then r:FireServer() end end) -- DL-5d: ask for the inventory snapshot now that the handler above is connected
    else warn("[CraftController] ไม่มี SyncInventory — จำนวน Core/วัตถุดิบจะเป็น 0") end
    if SyncData then SyncData.OnClientEvent:Connect(function(d) if type(d) == "table" and tonumber(d.Cash) then cash = d.Cash; refreshCraftButton() end end)
    else warn("[CraftController] ไม่มี SyncData — ปุ่มคราฟจะเทา \"เงินไม่พอ\"") end
end)
refreshCraftButton()
-- @@m6:D
-- ===== ก้อน E1: ปุ่มคราฟ → RequestCraftRoom(reqId, designId, coreTier) + busy + timeout 5 วิ =====
-- ข้อความชั่วคราวบน craftBtn (ไม่เพิ่มแถวใน roomsPage) · flashSeq กันข้อความเก่ามาทับข้อความใหม่
local flashSeq = 0
local function flash(text, color, sec)
    flashSeq += 1
    local my = flashSeq
    craftBtn.Text = text; craftBtn.TextTransparency = 0
    if color then craftBtn.BackgroundColor3 = color end
    task.delay(sec or 2, function()
        if flashSeq == my and not busy then refreshCraftButton() end
    end)
end
local function releaseBusy()
    busy = false; pendingReq = nil
end
craftBtn.MouseButton1Click:Connect(function()
    if busy then return end
    local why = craftBlock()          -- เช็กซ้ำตอนกด ไม่พึ่ง Active อย่างเดียว
    if why ~= nil then refreshCraftButton(); return end
    if not RequestCraftRoom then
        warn("[CraftController] ยังไม่มี RequestCraftRoom — ยิงไม่ได้")
        flash("Not ready — try again", COL.gray, 2); return
    end
    busy = true; reqSeq += 1; pendingReq = reqSeq; busyAt = os.clock()
    local myReq = reqSeq
    refreshCraftButton()              -- craftBlock คืน "กำลังคราฟ…" เองเมื่อ busy
    RequestCraftRoom:FireServer(myReq, selDesign, selTier)
    task.delay(5, function()
        if pendingReq ~= myReq then return end
        releaseBusy()
        flash("Server didn't respond — try again", COL.gray, 2)
        refreshCost()
    end)
end)
-- @@m6:E1
-- ===== ก้อน E2: ตัวฟัง CraftResult (เฉพาะ reqId ของเรา) + ข้อความไทยตาม code =====
-- code ครบตาม CraftService.RequestCraftRoom สด (slice 7 ขั้น 1) · code ที่ไม่รู้จัก ⇒ fallback
local CODE_MSG = {
    BUSY = "Already crafting — please wait",
    THROTTLED = "Too fast — try again",
    DUPLICATE = "Duplicate request — try again",
    BAD_ARGS = "Invalid selection — pick the room/Core again",
    NOT_READY = "Still loading your data",
    TOO_FAR = "You must be at the Craft Table on your own plot",
    NOT_LEARNED = "🔒 You haven't learned this zone's Blueprint yet",
    DISABLED = "This room can't be crafted right now",
    MISSING_ITEMS = "Missing materials",
    NO_CORE = "No Core",
    NOT_ENOUGH_CASH = "Not enough cash",
}
local function failText(r)
    local code = tostring(r.code)
    local msg = CODE_MSG[code] or ("Craft failed (" .. code .. ")")
    if code == "MISSING_ITEMS" and type(r.missing) == "table" then
        local id, q = next(r.missing)
        if id then msg = msg .. ": " .. matName(id) .. " short by " .. tostring(q) end
    elseif code == "NOT_ENOUGH_CASH" and tonumber(r.need) then
        msg = msg .. " (need " .. NumberFormat.Abbreviate(r.need) .. ")"
    end
    return msg
end
local function onCraftResult(r)
    if type(r) ~= "table" or pendingReq == nil or r.reqId ~= pendingReq then return end   -- Recycle/Blueprint ส่ง reqId=nil
    pendingReq = nil                  -- slice 13: รับผล reqId นี้แล้ว (watchdog 5 วิจะข้ามเอง)
    local function finish()
        releaseBusy()
        refreshAll()
        if r.ok then
            local txt = ("✅ Crafted Grade %s%s room · paid 💰%s"):format(tostring(r.grade), r.vip and " ⭐VIP" or "",
                tonumber(r.paid) and NumberFormat.Abbreviate(r.paid) or "—")
            flash(txt, COL.green, 2.5)
        else
            flash("❌ " .. failText(r), Color3.fromRGB(170, 70, 70), 2.5)
        end
    end
    local left = MIN_LOCK - (os.clock() - busyAt)   -- ปลด busy เมื่อได้ผลแล้ว และครบ 0.5 วิจากตอนกด
    if left > 0 then task.delay(left, finish) else finish() end
end
task.spawn(function()
    local t0 = os.clock()
    while not CraftResult and os.clock() - t0 < 50 do task.wait(0.25) end
    if CraftResult then CraftResult.OnClientEvent:Connect(onCraftResult)
    else warn("[CraftController] ไม่มี CraftResult — ผลคราฟจะไม่แสดง (ปลด busy ด้วย timeout)") end
end)
-- @@m6:E2
-- ===== ก้อน E3: CraftPrompt ในแปลงตัวเอง ⇒ openPanel (แพทเทิร์นเดียวกับ CraftController เดิม) =====
-- CraftBook: server push ตอนโหลด + client ขอ RequestCraftBookSync เอง 1 ครั้งหลังผูกตัวฟัง (ก้อน C2) — learned=nil ⇒ C1 โชว์ "กำลังโหลด…" จนกว่า SyncCraftBook มาถึง
local PPS = game:GetService("ProximityPromptService")
PPS.PromptTriggered:Connect(function(prompt)
    if prompt.Name ~= "CraftPrompt" then return end
    -- เปิดได้เฉพาะโต๊ะในแปลงตัวเอง (server เช็กเจ้าของ+ระยะซ้ำตอนคราฟ = TOO_FAR)
    local plots = workspace:FindFirstChild("Plots")
    local plot = prompt.Parent
    while plot and plot.Parent ~= plots do plot = plot.Parent end
    if not plot or plot:GetAttribute("OwnerId") ~= player.UserId then return end
    openPanel()
end)
-- @@m6:E