-- InventoryController — กระเป๋า Inventory v2 (S7 · 11 ต.ค. 2026)
-- 2 แท็บ Rooms / Items · ปุ่ม 📚 Open Archive บนหัว (ArchiveView) · กองละ 99 (แบ่งช่องที่ UI) · แถบ Bag space (แท็บ Items)
-- ข้อความที่ผู้เล่นเห็น = ภาษาอังกฤษตาม CEO_APPROVAL_20261011 §2 · comment/warn เป็นไทยได้
-- test hook (Studio เท่านั้น): Panel.__TestSetTab = "rooms"|"items" ("materials" → "items") · InventoryUI.__TestViewportX = ความกว้างจอจำลอง (>0)
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local PPS = game:GetService("ProximityPromptService")
local UIS = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")   -- ใช้หา GUI inset ตอนเทียบพิกัดเมาส์กับ AbsolutePosition
local RunService = game:GetService("RunService")
-- ⏱ WaitForChild ทุกจุดมี timeout — ของไม่มาใน 10 วิ ให้ warn แล้วหยุด ดีกว่าค้างเงียบทั้งเซสชัน
local WAIT = 10
local function waitFor(parent, name)
    local inst = parent and parent:WaitForChild(name, WAIT)
    if not inst then
        warn(("[InventoryController] ไม่พบ %s ใน %s ภายใน %d วิ"):format(name, parent and parent:GetFullName() or "nil", WAIT))
    end
    return inst
end

local Modules = waitFor(RS, "Modules")
local RemotesM = waitFor(Modules, "Remotes")
local MaterialDefsM = waitFor(Modules, "MaterialDefs")
local RoomDefsM = waitFor(Modules, "RoomDefs")
local RoomModelDefsM = waitFor(Modules, "RoomModelDefs")
local RoomIconM = waitFor(Modules, "RoomIconBuilder")
local NumberFormatM = waitFor(Modules, "NumberFormat")
local ShopDefsM = waitFor(Modules, "ShopDefs")
local UILifeM = waitFor(Modules, "UILifecycle")   -- 🔁 ตัวช่วยปิด UI ตอนตาย/เกิดใหม่ (ไม่มีก็ยังเปิดกระเป๋าได้)
if not (RemotesM and MaterialDefsM and RoomDefsM and RoomModelDefsM and RoomIconM
    and NumberFormatM and ShopDefsM) then
    warn("[InventoryController] โมดูลที่จำเป็นไม่ครบ — หยุดทำงาน (กระเป๋าจะไม่เปิด)")
    return
end

-- 📮 remote ทุกตัวผ่านตัวห่อกลาง — timeout+warn อยู่ใน Modules.Remotes จุดเดียว
local Remotes = require(RemotesM)
local SyncInventory = Remotes.get("SyncInventory")
local SyncShop = Remotes.get("SyncShop")
local SyncRoomItems = Remotes.get("SyncRoomItems")
local RequestPlaceRoom = Remotes.get("RequestPlaceRoom")
local RequestRecycleRoom = Remotes.get("RequestRecycleRoom")
local RequestDiscardItem  = Remotes.get("RequestDiscardItem")
if not (SyncInventory and SyncShop and SyncRoomItems and RequestPlaceRoom and RequestRecycleRoom and RequestDiscardItem) then
    warn("[InventoryController] remote ที่จำเป็นไม่ครบ — หยุดทำงาน (กระเป๋าจะไม่เปิด)")
    return
end
local MaterialDefs = require(MaterialDefsM)
local RoomDefs = require(RoomDefsM)
local RoomModelDefs = require(RoomModelDefsM)
local RoomIconBuilder = require(RoomIconM)
local NumberFormat = require(NumberFormatM)
local ShopDefs = require(ShopDefsM)
local UILifecycle = UILifeM and require(UILifeM)
local function optRequire(name)   -- โมดูลไม่บังคับ: ไม่มี/require พัง = nil (กระเป๋ายังเปิดได้)
    local m = Modules:FindFirstChild(name); if not m then return nil end
    local ok, r = pcall(require, m)
    if ok and type(r) == "table" then return r end
    warn(("[InventoryController] require %s ไม่ได้: %s"):format(name, tostring(r)))
    return nil
end
local RecipeDefs = optRequire("RecipeDefs")       -- ♻️ M7: preview/ตัดสินปุ่ม Recycle (nil = ปุ่มเทา)
local CoreTierDefs = optRequire("CoreTierDefs")   -- 💎 tier/ชื่อ Core (nil = Core เรียงท้ายวัตถุดิบ ใช้ชื่อจาก MaterialDefs)
local ArchiveView = nil                            -- 📚 S6 · ไม่มี = ซ่อนปุ่ม Archive
do local m = Modules:WaitForChild("ArchiveView", WAIT)
   if m then local ok, r = pcall(require, m); if ok and type(r) == "table" then ArchiveView = r else warn("[InventoryController] require ArchiveView ไม่ได้: "..tostring(r)) end
   else warn("[InventoryController] ไม่พบ ArchiveView — ซ่อนปุ่ม Open Archive") end end

local player = Players.LocalPlayer
local gui = script.Parent
-- สะพานไป HotbarController (ลากจากกระเป๋ามาลงช่อง) — ไม่มีก็ยังเปิดกระเป๋าได้ แค่ลากไม่ได้
local invDragBegin = waitFor(waitFor(waitFor(player, "PlayerGui"), "HotbarUI"), "InvDragBegin")
if not invDragBegin then
    warn("[InventoryController] ไม่พบ InvDragBegin — ลากไอเทมจากกระเป๋าลง hotbar จะใช้ไม่ได้")
end

local STACK = 99          -- กองละ 99 (แบ่งช่องที่ UI เท่านั้น — server เก็บเป็นจำนวนรวม)
local MOBILE_W = 700      -- ViewportSize.X < 700 = มือถือ (เหมือน ArchiveView)
local DESK_W, DESK_H = 460, 560

local mats, roomItems, shopItems = {}, {}, {}
local bag = nil           -- SyncShop: { BagLevel, BagUnits, NextUnits } · nil = ยังไม่ sync
local currentTab = "rooms"
local roomSort = "room"   -- "room" | "grade" (จำในรอบเล่น)
local query = { rooms = "", items = "" }
local isMobile = false
local selectedGrade = nil
local enabledPrompts = {}
local renderContent

local COL = {
    bg = Color3.fromRGB(28,30,38), card = Color3.fromRGB(40,43,53), cardHover = Color3.fromRGB(52,56,70),
    tabOn = Color3.fromRGB(70,130,210), tabOff = Color3.fromRGB(52,56,68), green = Color3.fromRGB(70,170,90),
    field = Color3.fromRGB(18,20,26), fieldStroke = Color3.fromRGB(58,63,96), muted = Color3.fromRGB(150,155,170),
    arch = Color3.fromRGB(91,63,208), archStroke = Color3.fromRGB(164,139,255), gold = Color3.fromRGB(255,205,50),
    red = Color3.fromRGB(220,70,80), track = Color3.fromRGB(18,20,26),
}

-- ===== คีย์ / ชื่อ =====
local coreTierOf = {}     -- [Core_X] = tier (1..8) · ว่าง = ไม่มี CoreTierDefs
local coreNameOf = {}     -- [Core_X] = "X Core" (CoreTierDefs.src — ชื่อเดียวกับปุ่มบนโต๊ะคราฟ S9)
if CoreTierDefs and type(CoreTierDefs.Tiers) == "table" then
    for _, t in ipairs(CoreTierDefs.Tiers) do coreTierOf[t.id] = t.tier; coreNameOf[t.id] = t.src end
end
local function isCore(id) local d = MaterialDefs.Get(id); return (d and d.group == "core") or coreTierOf[id] ~= nil end
local function materialName(id) local d = MaterialDefs.Get(id); return coreNameOf[id] or (d and d.name) or id end
local function roomName(itemKey)   -- "<grade>_<modelId>" → "Strawberry Room (SS)" · ไม่รู้จัก = nil
    local gradeStr, modelId = itemKey:match("^(%d+)_(.+)$")
    local def = gradeStr and RoomDefs.Get(tonumber(gradeStr)); if not def then return nil end
    local mdef = RoomModelDefs.Get(modelId)
    return ((mdef and mdef.displayName) or modelId).." ("..def.name..")", def, mdef
end

local function iconFor(key) if key:match("^room:") then return "🏠" elseif key:match("^shop:") then return "🧰" elseif key:match("^material:Core_") then return "💎" else return "📦" end end

local function detailFor(key)
    local cat, id = key:match("^(%a+):(.+)$")
    if cat=="material" then
        local d=MaterialDefs.Get(id); if not d then return end
        local first = isCore(id) and "Core for crafting rooms" or "Material for crafting rooms"
        return { title=materialName(id), color=d.color, lines={ first, "Owned: "..(mats[id] or 0).." pcs" } }
    elseif cat=="shop" then
        local d = ShopDefs.Get(id); if not d then return end
        -- 🏷️ บอกตาม tag — passive (ใส่มือซ้ายได้) / active (ต้องถือมือขวากดใช้)
        local tagLines = {}
        if ShopDefs.HasTag(d, ShopDefs.PASSIVE) then tagLines[#tagLines+1] = "🔵 Passive — works in main hand or off-hand" end
        if ShopDefs.HasTag(d, ShopDefs.ACTIVE)  then tagLines[#tagLines+1] = "🟠 Active — click to use (main hand only)" end
        return { title=d.name, color=d.color, lines={ d.desc or "", table.concat(tagLines, "\n"), "Owned: "..(shopItems[id] or 0) } }
    elseif cat=="room" then
        local title, d, mdef = roomName(id); if not title then return end
        local lines = { (mdef and mdef.theme) or "?", "Income +$"..NumberFormat.Abbreviate(d.income).."/s" }
        if d.grade == #RoomDefs.Grades then lines[#lines+1] = "Top grade" end
        lines[#lines+1] = "Value $"..NumberFormat.Abbreviate(d.price)
        lines[#lines+1] = "Owned: "..(roomItems[id] or 0).." rooms"
        return { title=title, color=d.color, room=d.grade, lines=lines }
    end
end

-- ===== ปุ่มเปิดคลัง =====
local toggle = Instance.new("TextButton")
toggle.Name="Toggle"; toggle.AnchorPoint=Vector2.new(1,0.5); toggle.Position=UDim2.new(1,-16,0.5,-30)   -- ฝั่งขวา (สลับกับ Reputation/Guest/Queue ที่ย้ายไปซ้าย 2026-08-21)
toggle.Size=UDim2.fromOffset(170,44); toggle.BackgroundColor3=COL.tabOn; toggle.Font=Enum.Font.GothamBold
toggle.TextScaled=true; toggle.TextColor3=Color3.new(1,1,1); toggle.Text="🎒 Inventory"; toggle.BorderSizePixel=0; toggle.Parent=gui
do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,10); c.Parent=toggle
   local cc=Instance.new("UITextSizeConstraint"); cc.MaxTextSize=16; cc.Parent=toggle
   local p=Instance.new("UIPadding"); p.PaddingLeft=UDim.new(0,8); p.PaddingRight=UDim.new(0,8); p.Parent=toggle end

-- ===== พาเนล =====
local panel = Instance.new("Frame")
panel.Name="Panel"; panel.AnchorPoint=Vector2.new(0.5,0.5); panel.Position=UDim2.fromScale(0.5,0.5)
panel.Size=UDim2.fromOffset(DESK_W,DESK_H); panel.BackgroundColor3=COL.bg; panel.BorderSizePixel=0; panel.Visible=false; panel.Parent=gui
do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,16); c.Parent=panel
   local st=Instance.new("UIStroke"); st.Color=Color3.fromRGB(70,75,90); st.Thickness=1.5; st.Parent=panel
   local p=Instance.new("UIPadding"); p.PaddingTop=UDim.new(0,14); p.PaddingBottom=UDim.new(0,12); p.PaddingLeft=UDim.new(0,14); p.PaddingRight=UDim.new(0,14); p.Parent=panel end
local sizeCap = Instance.new("UISizeConstraint"); sizeCap.Parent = panel
local uiScale = Instance.new("UIScale"); uiScale.Parent = panel

local function maxText(p, n) local cc=Instance.new("UITextSizeConstraint"); cc.MaxTextSize=n; cc.Parent=p end
local function corner(p, r) local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,r); c.Parent=p end

local header = Instance.new("TextLabel")
header.Name="Header"; header.Size=UDim2.new(1,-36,0,28); header.BackgroundTransparency=1; header.Font=Enum.Font.GothamBold
header.TextScaled=true; header.TextColor3=Color3.fromRGB(255,225,130); header.TextXAlignment=Enum.TextXAlignment.Left; header.Text="🎒 Inventory"; header.Parent=panel
maxText(header, 20)

local closeBtn = Instance.new("TextButton")
closeBtn.Name="Close"; closeBtn.AnchorPoint=Vector2.new(1,0); closeBtn.Position=UDim2.new(1,0,0,0); closeBtn.Size=UDim2.fromOffset(28,28)
closeBtn.Font=Enum.Font.GothamBold; closeBtn.Text="✕"; closeBtn.TextScaled=true; closeBtn.TextColor3=Color3.new(1,1,1)
closeBtn.BackgroundColor3=Color3.fromRGB(180,60,60); closeBtn.BorderSizePixel=0; closeBtn.Parent=panel
corner(closeBtn, 8)

-- 📚 ปุ่ม .arch (พื้น #5b3fd0 ขอบ #a48bff 2px) · desktop = บนหัว · มือถือ = เต็มความกว้างใต้หัว (applyLayout)
local archBtn = Instance.new("TextButton")
archBtn.Name="Archive"; archBtn.BackgroundColor3=COL.arch; archBtn.BorderSizePixel=0; archBtn.AutoButtonColor=true
archBtn.Font=Enum.Font.GothamBold; archBtn.TextScaled=true; archBtn.TextColor3=Color3.new(1,1,1); archBtn.Text="📚 Open Archive"
archBtn.Visible = ArchiveView ~= nil; archBtn.Parent=panel
corner(archBtn, 8); maxText(archBtn, 14)
do local st=Instance.new("UIStroke"); st.Color=COL.archStroke; st.Thickness=2; st.ApplyStrokeMode=Enum.ApplyStrokeMode.Border; st.Parent=archBtn
   local p=Instance.new("UIPadding"); p.PaddingLeft=UDim.new(0,8); p.PaddingRight=UDim.new(0,8); p.Parent=archBtn end
local function refreshArchCount()
    if not ArchiveView then return end
    local ok, n, total = pcall(ArchiveView.Count)
    if ok then archBtn.Text = ("📚 Open Archive (%d / %d)"):format(n or 0, total or 0) end
end

local tabBar = Instance.new("Frame")
tabBar.Name="TabBar"; tabBar.Size=UDim2.new(1,0,0,36); tabBar.BackgroundTransparency=1; tabBar.Parent=panel
do local l=Instance.new("UIListLayout"); l.FillDirection=Enum.FillDirection.Horizontal; l.Padding=UDim.new(0,8); l.SortOrder=Enum.SortOrder.LayoutOrder; l.Parent=tabBar end

-- 🎒 แถบความจุ (แท็บ Items เท่านั้น)
local capBar = Instance.new("Frame")
capBar.Name="CapBar"; capBar.Size=UDim2.new(1,0,0,40); capBar.BackgroundTransparency=1; capBar.Visible=false; capBar.Parent=panel
local capTitle = Instance.new("TextLabel")
capTitle.Name="Title"; capTitle.Size=UDim2.new(0.45,0,0,20); capTitle.BackgroundTransparency=1; capTitle.Font=Enum.Font.GothamBold
capTitle.TextScaled=true; capTitle.TextColor3=Color3.new(1,1,1); capTitle.TextXAlignment=Enum.TextXAlignment.Left; capTitle.Text=""; capTitle.Parent=capBar
maxText(capTitle, 14)
local capValue = Instance.new("TextLabel")
capValue.Name="Value"; capValue.AnchorPoint=Vector2.new(1,0); capValue.Position=UDim2.new(1,0,0,0); capValue.Size=UDim2.new(0.55,0,0,20)
capValue.BackgroundTransparency=1; capValue.Font=Enum.Font.GothamMedium; capValue.TextScaled=true; capValue.TextColor3=Color3.fromRGB(200,205,220)
capValue.TextXAlignment=Enum.TextXAlignment.Right; capValue.Text=""; capValue.Parent=capBar
maxText(capValue, 13)
local capTrack = Instance.new("Frame")
capTrack.Name="Track"; capTrack.Position=UDim2.fromOffset(0,26); capTrack.Size=UDim2.new(1,0,0,10); capTrack.BackgroundColor3=COL.track; capTrack.BorderSizePixel=0; capTrack.Parent=capBar
corner(capTrack, 5)
local capFill = Instance.new("Frame")
capFill.Name="Fill"; capFill.Size=UDim2.fromScale(0,1); capFill.BackgroundColor3=COL.green; capFill.BorderSizePixel=0; capFill.Parent=capTrack
corner(capFill, 5)

-- 🔍 ค้นหา + ⇅ เรียง
local toolbar = Instance.new("Frame")
toolbar.Name="Toolbar"; toolbar.Size=UDim2.new(1,0,0,30); toolbar.BackgroundTransparency=1; toolbar.Parent=panel
local search = Instance.new("TextBox")
search.Name="Search"; search.BackgroundColor3=COL.field; search.BorderSizePixel=0; search.Font=Enum.Font.Gotham; search.TextScaled=true
search.TextColor3=Color3.new(1,1,1); search.PlaceholderColor3=COL.muted; search.TextXAlignment=Enum.TextXAlignment.Left
search.ClearTextOnFocus=false; search.Text=""; search.Size=UDim2.new(1,-178,1,0); search.Parent=toolbar
corner(search, 8); maxText(search, 13)
do local st=Instance.new("UIStroke"); st.Color=COL.fieldStroke; st.Thickness=1; st.ApplyStrokeMode=Enum.ApplyStrokeMode.Border; st.Parent=search
   local p=Instance.new("UIPadding"); p.PaddingLeft=UDim.new(0,8); p.PaddingRight=UDim.new(0,8); p.Parent=search end
local sortBtn = Instance.new("TextButton")
sortBtn.Name="Sort"; sortBtn.AnchorPoint=Vector2.new(1,0); sortBtn.Position=UDim2.new(1,0,0,0); sortBtn.Size=UDim2.new(0,170,1,0)
sortBtn.BackgroundColor3=COL.tabOff; sortBtn.BorderSizePixel=0; sortBtn.Font=Enum.Font.GothamMedium; sortBtn.TextScaled=true
sortBtn.TextColor3=Color3.new(1,1,1); sortBtn.RichText=true; sortBtn.Text=""; sortBtn.Parent=toolbar
corner(sortBtn, 8); maxText(sortBtn, 13)
do local p=Instance.new("UIPadding"); p.PaddingLeft=UDim.new(0,6); p.PaddingRight=UDim.new(0,6); p.Parent=sortBtn end

local content = Instance.new("ScrollingFrame")
content.Name="Content"; content.BackgroundTransparency=1
content.BorderSizePixel=0; content.ScrollBarThickness=4; content.CanvasSize=UDim2.new(); content.AutomaticCanvasSize=Enum.AutomaticSize.Y; content.Parent=panel
local grid = Instance.new("UIGridLayout"); grid.CellSize=UDim2.fromOffset(100,118); grid.CellPadding=UDim2.fromOffset(8,10); grid.SortOrder=Enum.SortOrder.LayoutOrder; grid.Parent=content
do local p=Instance.new("UIPadding"); p.PaddingTop=UDim.new(0,2); p.PaddingLeft=UDim.new(0,2); p.PaddingRight=UDim.new(0,6); p.Parent=content end

-- ข้อความว่าง/ค้นหาไม่เจอ — วางทับพื้นที่กริด (อยู่นอก UIGridLayout จะได้ไม่ถูกบีบเป็นขนาดช่อง)
local emptyLbl = Instance.new("TextLabel")
emptyLbl.Name="Empty"; emptyLbl.BackgroundColor3=COL.field; emptyLbl.BorderSizePixel=0; emptyLbl.Font=Enum.Font.Gotham; emptyLbl.TextSize=14
emptyLbl.TextColor3=Color3.fromRGB(160,165,180); emptyLbl.TextWrapped=true; emptyLbl.Text=""; emptyLbl.Visible=false; emptyLbl.Parent=panel
corner(emptyLbl, 10)
do local st=Instance.new("UIStroke"); st.Color=COL.fieldStroke; st.Thickness=1; st.ApplyStrokeMode=Enum.ApplyStrokeMode.Border; st.Parent=emptyLbl
   local p=Instance.new("UIPadding"); p.PaddingLeft=UDim.new(0,12); p.PaddingRight=UDim.new(0,12); p.Parent=emptyLbl end

local footer = Instance.new("TextLabel")
footer.Name="Footer"; footer.AnchorPoint=Vector2.new(0.5,1); footer.Position=UDim2.new(0.5,0,1,0); footer.Size=UDim2.new(1,0,0,18)
footer.BackgroundTransparency=1; footer.Font=Enum.Font.Gotham; footer.TextScaled=true; footer.TextColor3=COL.muted; footer.Text=""; footer.Parent=panel
maxText(footer, 12)

-- แบนเนอร์โหมดวาง
local banner = Instance.new("Frame")
banner.Name="Banner"; banner.AnchorPoint=Vector2.new(0.5,0); banner.Position=UDim2.new(0.5,0,0,140); banner.Size=UDim2.fromOffset(380,50)
banner.BackgroundColor3=Color3.fromRGB(40,90,150); banner.BorderSizePixel=0; banner.Visible=false; banner.Parent=gui
do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,10); c.Parent=banner
   local sc=Instance.new("UISizeConstraint"); sc.MaxSize=Vector2.new(560,60); sc.Parent=banner end
local bannerLbl = Instance.new("TextLabel")
bannerLbl.Position=UDim2.fromOffset(10,0); bannerLbl.Size=UDim2.new(1,-90,1,0); bannerLbl.BackgroundTransparency=1
bannerLbl.Font=Enum.Font.GothamMedium; bannerLbl.TextScaled=true; bannerLbl.TextColor3=Color3.new(1,1,1)
bannerLbl.TextXAlignment=Enum.TextXAlignment.Left; bannerLbl.Text=""; bannerLbl.Parent=banner
do local cc=Instance.new("UITextSizeConstraint"); cc.MaxTextSize=15; cc.Parent=bannerLbl end
local cancelBtn = Instance.new("TextButton")
cancelBtn.AnchorPoint=Vector2.new(1,0.5); cancelBtn.Position=UDim2.new(1,-8,0.5,0); cancelBtn.Size=UDim2.fromOffset(72,36)
cancelBtn.Font=Enum.Font.GothamBold; cancelBtn.TextScaled=true; cancelBtn.TextColor3=Color3.new(1,1,1)
cancelBtn.BackgroundColor3=Color3.fromRGB(180,60,60); cancelBtn.Text="Cancel"; cancelBtn.BorderSizePixel=0; cancelBtn.Parent=banner
do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,8); c.Parent=cancelBtn
   local cc=Instance.new("UITextSizeConstraint"); cc.MaxTextSize=14; cc.Parent=cancelBtn end

-- ===== detail layer (tooltip hover + modal click) =====
local detailLayer = Instance.new("ScreenGui"); detailLayer.Name="InvDetailLayer"; detailLayer.ResetOnSpawn=false; detailLayer.DisplayOrder=900; detailLayer.ZIndexBehavior=Enum.ZIndexBehavior.Sibling; detailLayer.Parent=player.PlayerGui

-- --- TOOLTIP (hover) ---
local tooltip = Instance.new("Frame"); tooltip.Name="Tooltip"
tooltip.AnchorPoint=Vector2.new(0.5,1); tooltip.Position=UDim2.new(0.5,0,0.78,0)
tooltip.Size=UDim2.fromOffset(280,70); tooltip.BackgroundColor3=Color3.fromRGB(34,37,47); tooltip.BorderSizePixel=0; tooltip.Visible=false; tooltip.Parent=detailLayer
do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,10); c.Parent=tooltip
   local st=Instance.new("UIStroke"); st.Thickness=1.5; st.Parent=tooltip
   local p=Instance.new("UIPadding"); p.PaddingTop=UDim.new(0,8); p.PaddingBottom=UDim.new(0,8); p.PaddingLeft=UDim.new(0,10); p.PaddingRight=UDim.new(0,10); p.Parent=tooltip end
local ttStroke = tooltip:FindFirstChildWhichIsA("UIStroke")
local ttSw=Instance.new("Frame"); ttSw.Size=UDim2.fromOffset(10,10); ttSw.Position=UDim2.fromOffset(0,3); ttSw.BorderSizePixel=0; ttSw.Parent=tooltip
do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,3); c.Parent=ttSw end
local ttTitle=Instance.new("TextLabel"); ttTitle.Position=UDim2.fromOffset(14,0); ttTitle.Size=UDim2.new(1,-14,0,20); ttTitle.BackgroundTransparency=1
ttTitle.Font=Enum.Font.GothamBold; ttTitle.TextSize=14; ttTitle.TextColor3=Color3.new(1,1,1); ttTitle.TextXAlignment=Enum.TextXAlignment.Left; ttTitle.Text=""; ttTitle.Parent=tooltip
local ttLines=Instance.new("TextLabel"); ttLines.Position=UDim2.fromOffset(0,22); ttLines.Size=UDim2.new(1,0,0,40); ttLines.BackgroundTransparency=1
ttLines.Font=Enum.Font.Gotham; ttLines.TextSize=12; ttLines.TextColor3=Color3.fromRGB(175,180,200); ttLines.TextXAlignment=Enum.TextXAlignment.Left; ttLines.TextYAlignment=Enum.TextYAlignment.Top; ttLines.TextWrapped=true; ttLines.Text=""; ttLines.Parent=tooltip

-- --- MODAL (click) ---
local backdrop = Instance.new("TextButton"); backdrop.Name="Backdrop"; backdrop.Size=UDim2.fromScale(1,1)
backdrop.BackgroundColor3=Color3.new(0,0,0); backdrop.BackgroundTransparency=0.45; backdrop.Text=""; backdrop.AutoButtonColor=false; backdrop.Visible=false; backdrop.ZIndex=1; backdrop.Parent=detailLayer
local modal = Instance.new("Frame"); modal.Name="Modal"
modal.AnchorPoint=Vector2.new(0.5,0.5); modal.Position=UDim2.fromScale(0.5,0.5)
modal.Size=UDim2.fromOffset(320,240); modal.BackgroundColor3=Color3.fromRGB(34,37,47); modal.BorderSizePixel=0; modal.Visible=false; modal.Parent=detailLayer
modal.Active = true
modal.ZIndex = 2   -- อยู่เหนือ backdrop ชัดเจน (ZIndexBehavior=Sibling ลูกใน Modal จึงลอยตาม Modal ทั้งชั้น)
do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,14); c.Parent=modal
   local st=Instance.new("UIStroke"); st.Thickness=2; st.Parent=modal
   local p=Instance.new("UIPadding"); p.PaddingTop=UDim.new(0,14); p.PaddingBottom=UDim.new(0,12); p.PaddingLeft=UDim.new(0,14); p.PaddingRight=UDim.new(0,14); p.Parent=modal end
local modStroke = modal:FindFirstChildWhichIsA("UIStroke")
local modClose=Instance.new("TextButton"); modClose.AnchorPoint=Vector2.new(1,0); modClose.Position=UDim2.new(1,0,0,0); modClose.Size=UDim2.fromOffset(28,28)
modClose.Font=Enum.Font.GothamBold; modClose.TextScaled=true; modClose.Text="✕"; modClose.TextColor3=Color3.new(1,1,1); modClose.BackgroundColor3=Color3.fromRGB(80,84,96); modClose.BorderSizePixel=0; modClose.Parent=modal
do local cc=Instance.new("UICorner"); cc.CornerRadius=UDim.new(0,7); cc.Parent=modClose end
local modSw=Instance.new("Frame"); modSw.Name="Swatch"; modSw.Size=UDim2.fromOffset(16,16); modSw.Position=UDim2.fromOffset(0,2); modSw.BorderSizePixel=0; modSw.Parent=modal
do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,4); c.Parent=modSw end
local modTitle=Instance.new("TextLabel"); modTitle.Position=UDim2.fromOffset(22,0); modTitle.Size=UDim2.new(1,-52,0,26); modTitle.BackgroundTransparency=1
modTitle.Font=Enum.Font.GothamBold; modTitle.TextSize=19; modTitle.TextColor3=Color3.new(1,1,1); modTitle.TextXAlignment=Enum.TextXAlignment.Left; modTitle.Text=""; modTitle.Parent=modal
local modLines=Instance.new("TextLabel"); modLines.Position=UDim2.fromOffset(0,34); modLines.Size=UDim2.new(1,0,0,88); modLines.BackgroundTransparency=1
modLines.Font=Enum.Font.Gotham; modLines.TextSize=13; modLines.TextColor3=Color3.fromRGB(190,196,210); modLines.TextXAlignment=Enum.TextXAlignment.Left; modLines.TextYAlignment=Enum.TextYAlignment.Top; modLines.TextWrapped=true; modLines.Text=""; modLines.Parent=modal
local btnRow=Instance.new("Frame"); btnRow.Name="Buttons"; btnRow.AnchorPoint=Vector2.new(0.5,1); btnRow.Position=UDim2.new(0.5,0,1,-8); btnRow.Size=UDim2.new(1,-16,0,42); btnRow.BackgroundTransparency=1; btnRow.Parent=modal
do local l=Instance.new("UIListLayout"); l.FillDirection=Enum.FillDirection.Horizontal; l.HorizontalAlignment=Enum.HorizontalAlignment.Right; l.Padding=UDim.new(0,6); l.Parent=btnRow end
local function mkBtn(name, order, color, txt)
    local b=Instance.new("TextButton"); b.Name=name; b.LayoutOrder=order; b.Size=UDim2.new(0.31,0,1,0)
    b.BackgroundColor3=color; b.Font=Enum.Font.GothamBold; b.TextScaled=true
    b.TextColor3=Color3.new(1,1,1); b.Text=txt; b.BorderSizePixel=0; b.Visible=false; b.Parent=btnRow
    local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,8); c.Parent=b
    local cc=Instance.new("UITextSizeConstraint"); cc.MaxTextSize=15; cc.Parent=b; return b
end
local bPlace   = mkBtn("Place",   1, COL.green,                  "Place")
local bRecycle = mkBtn("Recycle", 2, Color3.fromRGB(70,120,200), "Recycle")
local bDiscard = mkBtn("Discard", 3, Color3.fromRGB(180,70,70),  "Discard")

-- state
local currentKey, modalOpen = nil, false
local hoverKey, overTooltip = nil, false
local hideTok, discardArm, discardTok = 0, false, 0
local recycleArm, recycleTok, recycleBlocked = false, 0, true   -- ♻️ M7: recycleBlocked = ปุ่มเทา (showModal ตั้งค่า)
local enterPlacement  -- fwd

-- d: ส่งของที่ detailFor คืนมาแล้วเข้ามาได้ (จุดเรียกที่คำนวณไว้แล้วจะได้ไม่ต้องเรียกซ้ำ)
local function fillDetail(key, titleLbl, linesLbl, swFrame, strokeInst, d)
    d = d or detailFor(key); if not d then return end
    if swFrame then swFrame.BackgroundColor3=d.color end
    if strokeInst then strokeInst.Color=d.color end
    titleLbl.Text=iconFor(key).."  "..d.title
    linesLbl.Text=table.concat(d.lines, "\n")
end

-- TOOLTIP funcs
local function hideTooltip() tooltip.Visible=false end
local function scheduleHideTooltip()
    hideTok+=1; local t=hideTok
    task.delay(0.12, function() if hideTok==t and not hoverKey and not overTooltip then hideTooltip() end end)
end
local function showTooltip(key)
    fillDetail(key, ttTitle, ttLines, ttSw, ttStroke)
    tooltip.Visible=true
end
tooltip.MouseEnter:Connect(function() overTooltip=true; hideTok+=1 end)
tooltip.MouseLeave:Connect(function() overTooltip=false; scheduleHideTooltip() end)

-- MODAL funcs
local function resetDiscard()
    discardArm=false; discardTok+=1; bDiscard.Text="Discard"; bDiscard.BackgroundColor3=Color3.fromRGB(180,70,70)
end
local function resetRecycle()   -- ♻️ M7: ยืนยัน 2 จังหวะแบบเดียวกับ Discard (Shino option A)
    recycleArm=false; recycleTok+=1; bRecycle.Text="Recycle"; bRecycle.BackgroundColor3=Color3.fromRGB(70,120,200)
end
local function hideModal()
    modal.Visible=false; backdrop.Visible=false; modalOpen=false; currentKey=nil; resetDiscard(); resetRecycle()
end
-- ♻️ M7: ตัดสินปุ่ม Recycle แบบเดียวกับ server (CraftService.recycleRoom) → คืน (เทา?, k|nil)
-- modelId parse จาก itemKey เท่านั้น ห้ามเดาจากชื่อ · ไม่รู้จัก / pool "pull" / ไม่มีสูตร = เทา
local function recycleCheck(ik)
    local gradeStr, modelId = (ik or ""):match("^(%d+)_(.+)$")
    local mdef = modelId and RoomModelDefs.Get(modelId)
    if not mdef or mdef.pool == "pull" then return true, nil end
    if RecipeDefs and RecipeDefs.Get then
        local ok, rec = pcall(RecipeDefs.Get, mdef.design)
        if not (ok and type(rec) == "table" and type(rec.total) == "number" and rec.total > 0) then return true, nil end
        local rate = RecipeDefs.Recycle and tonumber(RecipeDefs.Recycle.rate)
        return false, rate and math.floor(rec.total * rate) or nil
    end
    return true, nil   -- ไม่มี RecipeDefs (โหลดไม่ได้) = เทา (fail-closed)
end
local function showModal(key)
    currentKey=key; modalOpen=true; resetDiscard(); resetRecycle()
    local cat=key:match("^(%a+):")
    local d=detailFor(key)   -- เรียกครั้งเดียวจริง ๆ แล้วส่งต่อให้ fillDetail (เดิมเรียกซ้ำ 3 รอบ) · คืน nil ได้ถ้าเจอ grade ที่ไม่รู้จัก
    if d then
        fillDetail(key, modTitle, modLines, modSw, modStroke, d)
    else
        -- ไอเทม/grade ที่ไม่รู้จัก: ไม่มีข้อมูลให้เติม — เปิด modal ได้ตามปกติ แต่ต้องไม่ค้างข้อความของชิ้นก่อนหน้า
        warn("[InventoryController] ไม่รู้จักไอเทม "..tostring(key).." — เปิดหน้ารายละเอียดแบบว่าง")
        modTitle.Text=iconFor(key).."  "..key
        modLines.Text=""
    end
    bPlace.Visible=(cat=="room")
    -- ต้องเช็ค d ก่อนใช้: เดิม detailFor คืน nil → Visible ถูก assign เป็น nil → error และ modal ไม่เปิดทั้งอัน
    -- ♻️ M7: ปุ่มเห็นทุกห้อง · เทา = ไม่ยิง (fail-closed) · ไม่แตะ bDiscard (StandardRoom ทิ้งได้)
    local rBlocked, rK = true, nil
    if cat=="room" then rBlocked, rK = recycleCheck(key:match("^room:(.+)$")) end
    recycleBlocked = rBlocked
    bRecycle.Visible=(cat=="room")
    if cat=="room" then
        if rBlocked then bRecycle.Text="Can't recycle"; bRecycle.BackgroundColor3=Color3.fromRGB(90,90,90)
        else modLines.Text = modLines.Text.."\n"..(rK and ("Recycle: get back ~%d pieces · Core and cash are not returned"):format(rK) or "Recycle: Core and cash are not returned") end
    end
    bDiscard.Visible=true
    backdrop.Visible=true; modal.Visible=true
end
local function refreshModal()
    if not modalOpen or not currentKey then return end
    local cat, id = currentKey:match("^(%a+):(.+)$")
    local count = if cat=="material" then (mats[id] or 0) elseif cat=="shop" then (shopItems[id] or 0) else (roomItems[id] or 0)
    if count>0 then showModal(currentKey) else hideModal() end
end
modClose.MouseButton1Click:Connect(hideModal)
-- 🖱 คลิก backdrop ให้ปิดหน้าได้เฉพาะเมื่อจุดคลิกอยู่ "นอก" กรอบ Modal จริง ๆ
-- ลูกใน Modal เป็น TextLabel (Active=false, InputSink=None) จึงไม่ดักคลิกเอง คลิกกลางเนื้อความเลยลอดลงมาถึง backdrop แล้วปิดหน้าไปเอง
-- เช็คขอบเขตแบบนี้ทนกว่าไล่ตั้ง Active=true ทีละลูก — ลูกที่เพิ่มทีหลังไม่ต้องตามแก้
local function clickInsideModal()
    if not modal.Visible then return false end
    local m = UIS:GetMouseLocation() - GuiService:GetGuiInset()   -- GetMouseLocation นับรวมแถบบน, AbsolutePosition ไม่นับ
    local p, s = modal.AbsolutePosition, modal.AbsoluteSize
    return m.X >= p.X and m.X <= p.X + s.X and m.Y >= p.Y and m.Y <= p.Y + s.Y
end
backdrop.MouseButton1Click:Connect(function()
    if clickInsideModal() then return end
    hideModal()
end)
bPlace.MouseButton1Click:Connect(function()
    local ik=currentKey and currentKey:match("^room:(.+)$"); hideModal(); if ik then enterPlacement(ik) end
end)
bRecycle.MouseButton1Click:Connect(function()
    local ik=currentKey and currentKey:match("^room:(.+)$"); if not ik or recycleBlocked then return end   -- ♻️ M7: เทา = ไม่ยิง
    if not recycleArm then   -- กดครั้งแรก = Sure? (2 วิ) · ยิงเฉพาะกดซ้ำภายในเวลา
        recycleArm=true; bRecycle.Text="Sure?"; bRecycle.BackgroundColor3=Color3.fromRGB(210,120,40)
        recycleTok+=1; local t=recycleTok; task.delay(2, function() if recycleTok==t and recycleArm then resetRecycle() end end)
    else
        RequestRecycleRoom:FireServer(ik); resetRecycle()
    end
end)
bDiscard.MouseButton1Click:Connect(function()
    if not currentKey then return end
    if not discardArm then
        discardArm=true; bDiscard.Text="Sure?"; bDiscard.BackgroundColor3=Color3.fromRGB(210,120,40)
        discardTok+=1; local t=discardTok; task.delay(2, function() if discardTok==t and discardArm then resetDiscard() end end)
    else
        local cat,id=currentKey:match("^(%a+):(.+)$"); if cat and id then RequestDiscardItem:FireServer(cat,id,1) end; resetDiscard()
    end
end)

-- compat aliases (sync handlers ใช้)
local function hideDetail() hideModal() end
local function refreshPopup() refreshModal() end

-- ===== placement =====

local function getOwnPlot()
    local plots = workspace:FindFirstChild("Plots"); if not plots then return nil end
    for _, p in ipairs(plots:GetChildren()) do if p:GetAttribute("OwnerId")==player.UserId then return p end end
end
local function disablePrompts() for _, pr in ipairs(enabledPrompts) do if pr and pr.Parent then pr.Enabled=false end end; table.clear(enabledPrompts) end
local function exitPlacement() selectedGrade=nil; banner.Visible=false; disablePrompts() end
function enterPlacement(itemKey)
    disablePrompts(); selectedGrade=itemKey; panel.Visible=false
    local plot=getOwnPlot()
    if plot then for _, pad in ipairs(plot.Slots:GetChildren()) do
        if pad:IsA("BasePart") and not pad:FindFirstChild("Room") and not pad:GetAttribute("Locked") then
            local pp=pad:FindFirstChild("PlacePrompt"); if pp then pp.Enabled=true; table.insert(enabledPrompts, pp) end
        end end end
    local dispName = roomName(itemKey) or "Room"
    bannerLbl.Text=string.format("🏗️ Placing: %s — go to an empty slot and press E", dispName)
    banner.Visible=true
end

-- ===== cell =====
local press, dragging, lpToken = nil, false, 0
-- key = คีย์ฐาน ("room:<itemKey>" / "material:<id>" / "shop:<id>") — press/drag/modal/Place/Recycle ใช้ตัวนี้เสมอ
-- cellName = ชื่อช่องที่แตกกองแล้ว (Cell_<key>#<i>)
local function makeCell(order, key, cellName, color, name, count, gradeTxt, gradeColor)
    local cell = Instance.new("TextButton")
    cell.Name=cellName; cell.LayoutOrder=order; cell.BackgroundColor3=COL.card; cell.AutoButtonColor=false; cell.Text=""; cell.BorderSizePixel=0; cell.Parent=content
    cell:SetAttribute("Key", key); cell:SetAttribute("Count", count)
    local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,10); c.Parent=cell
    local icon=Instance.new("Frame"); icon.AnchorPoint=Vector2.new(0.5,0); icon.Position=UDim2.new(0.5,0,0,8); icon.Size=UDim2.fromOffset(64,64); icon.BackgroundColor3=color; icon.BorderSizePixel=0; icon.Parent=cell
    do local cc=Instance.new("UICorner"); cc.CornerRadius=UDim.new(0,12); cc.Parent=icon
       local st=Instance.new("UIStroke"); st.Color=Color3.fromRGB(255,255,255); st.Transparency=0.75; st.Thickness=1; st.Parent=icon end
    local emoji=Instance.new("TextLabel"); emoji.Size=UDim2.fromScale(1,1); emoji.BackgroundTransparency=1; emoji.Font=Enum.Font.GothamBold; emoji.TextScaled=true; emoji.Text=iconFor(key); emoji.TextColor3=Color3.new(1,1,1); emoji.Parent=icon
    maxText(emoji, 34)

    -- ViewportFrame โมเดลจริงแทนอิโมจิ (fallback เป็นอิโมจิถ้าสร้างไม่สำเร็จ)
    if key:match("^room:") then
        local modelId = key:match("^room:%d+_(.+)$")
        local vpOk, vp = pcall(function() return RoomIconBuilder.Create(icon, modelId) end)
        if vpOk and vp then emoji.Visible = false end
    elseif key:match("^material:") then
        local matId = key:match("^material:(.+)$")
        local def = MaterialDefs.Get(matId)
        local vpOk, vp = pcall(function() return def and RoomIconBuilder.CreateMaterial(icon, def.icon) end)
        if vpOk and vp then emoji.Visible = false end
    elseif key:match("^shop:") then
        local itemId = key:match("^shop:(.+)$")
        local vpOk, vp = pcall(function() return RoomIconBuilder.CreateShop(icon, itemId) end)
        if vpOk and vp then emoji.Visible = false end
    end
    local nameLbl=Instance.new("TextLabel"); nameLbl.Name="ItemName"; nameLbl.AnchorPoint=Vector2.new(0.5,0); nameLbl.Position=UDim2.new(0.5,0,0,76); nameLbl.Size=UDim2.new(1,-6,0,32); nameLbl.BackgroundTransparency=1
    nameLbl.Font=Enum.Font.GothamMedium; nameLbl.TextSize=12; nameLbl.TextWrapped=true; nameLbl.TextColor3=Color3.new(1,1,1); nameLbl.Text=name; nameLbl.Parent=cell
    local badge=Instance.new("TextLabel"); badge.Name="Count"; badge.AnchorPoint=Vector2.new(1,0); badge.Position=UDim2.new(1,-6,0,6); badge.Size=UDim2.fromOffset(30,18); badge.BackgroundColor3=Color3.fromRGB(20,22,28)
    badge.Font=Enum.Font.GothamBold; badge.TextSize=12; badge.TextColor3=Color3.fromRGB(120,220,150); badge.Text="x"..count; badge.Parent=cell
    corner(badge, 6)
    if count >= STACK then   -- กองเต็ม 99
        local mx=Instance.new("TextLabel"); mx.Name="Max"; mx.Position=UDim2.fromOffset(0,6); mx.Size=UDim2.fromOffset(34,16); mx.BackgroundColor3=COL.gold
        mx.Font=Enum.Font.GothamBlack; mx.TextSize=11; mx.TextColor3=Color3.fromRGB(26,28,35); mx.Text="MAX"; mx.Parent=cell
        corner(mx, 6)
    end
    if gradeTxt then   -- 💎 ป้ายเกรดของ Core (มุมล่างขวาของไอคอน)
        local gb=Instance.new("TextLabel"); gb.Name="Grade"; gb.AnchorPoint=Vector2.new(1,1); gb.Position=UDim2.new(1,4,1,4); gb.Size=UDim2.fromOffset(26,16); gb.ZIndex=3
        gb.BackgroundColor3=gradeColor or COL.tabOff; gb.Font=Enum.Font.GothamBlack; gb.TextSize=11; gb.TextColor3=Color3.new(1,1,1); gb.Text=gradeTxt; gb.Parent=icon
        corner(gb, 5)
    end
    -- hover: highlight + tooltip (PC)
    cell.MouseEnter:Connect(function()
        cell.BackgroundColor3=COL.cardHover
        if not dragging then hoverKey=key; showTooltip(key) end
    end)
    cell.MouseLeave:Connect(function()
        cell.BackgroundColor3=COL.card
        if hoverKey==key then hoverKey=nil end; scheduleHideTooltip()
    end)
    -- กด = เริ่ม drag track
    cell.InputBegan:Connect(function(inp)
        if inp.UserInputType==Enum.UserInputType.MouseButton1 or inp.UserInputType==Enum.UserInputType.Touch then
            press={key=key, sx=inp.Position.X, sy=inp.Position.Y}; dragging=false
        end
    end)
    -- คลิก = เปิด modal (พร้อมซ่อน tooltip) · MouseButton1Click ยิงเฉพาะกด+ปล่อยบนช่องเดิม ลากไป hotbar จึงไม่ยิง (บั๊ก 2026-09-18)
    cell.MouseButton1Click:Connect(function()
        hideTooltip(); showModal(key)
    end)
    return cell
end
local function clearContent() for _, ch in ipairs(content:GetChildren()) do if ch:IsA("TextButton") then ch:Destroy() end end end

-- n ชิ้น → ช่องละไม่เกิน 99 (⌈n/99⌉ ช่อง)
local function eachStack(n, fn)
    local i, left = 0, n
    while left > 0 do
        i += 1
        local c = math.min(STACK, left)
        fn(i, c)
        left -= c
    end
end

-- ===== ลำดับคงที่ของวัตถุดิบ (โซนตาม MaterialDefs.Zones แล้วตามลำดับใน List) =====
local matListIdx, matZoneIdx = {}, {}
do local zoneIdx = {}
   for i, z in ipairs(MaterialDefs.Zones or {}) do zoneIdx[z] = i end
   for i, m in ipairs(MaterialDefs.List) do
       matListIdx[m.id] = i
       local t = MaterialDefs.TreeByModel and MaterialDefs.TreeByModel[m.tree]
       matZoneIdx[m.id] = (t and zoneIdx[t.zone]) or math.huge
   end end

local function lower(s) return string.lower(s or "") end
local function trimmed(s) return (string.gsub(s or "", "^%s*(.-)%s*$", "%1")) end

local function roomEntries()
    local modelIdx = {}
    for i, d in ipairs(RoomModelDefs.List) do modelIdx[d.id] = i end
    local list = {}
    for itemKey, count in pairs(roomItems) do
        local n = tonumber(count) or 0
        if n > 0 then
            local name, def = roomName(itemKey)
            if name then
                local modelId = itemKey:match("^%d+_(.+)$")
                list[#list+1] = { key="room:"..itemKey, name=name, n=n, grade=def.grade, color=def.color, model=modelIdx[modelId] or math.huge }
            end
        end
    end
    table.sort(list, function(a, b)
        if roomSort == "grade" then
            if a.grade ~= b.grade then return a.grade > b.grade end
            if a.model ~= b.model then return a.model < b.model end
        else
            if a.model ~= b.model then return a.model < b.model end
            if a.grade ~= b.grade then return a.grade > b.grade end
        end
        return a.key < b.key
    end)
    return list
end

-- Items: Core (SS→F) → ของร้าน (ราคาสูง→ต่ำ) → วัตถุดิบ (โซน แล้วลำดับใน List)
local function itemEntries()
    local list = {}
    for id, count in pairs(mats) do
        local n = tonumber(count) or 0
        local d = MaterialDefs.Get(id)
        if n > 0 and d then
            if isCore(id) then
                local tier = coreTierOf[id] or 0
                local g = RoomDefs.Get(tier)
                list[#list+1] = { key="material:"..id, name=materialName(id), n=n, color=d.color, group=1, a=-tier, b=matListIdx[id] or 0,
                    gradeTxt=g and g.name or nil, gradeColor=g and g.color or nil }
            else
                list[#list+1] = { key="material:"..id, name=d.name, n=n, color=d.color, group=3, a=matZoneIdx[id] or math.huge, b=matListIdx[id] or 0 }
            end
        end
    end
    for id, count in pairs(shopItems) do
        local n = tonumber(count) or 0
        local d = ShopDefs.Get(id)
        if n > 0 and d then list[#list+1] = { key="shop:"..id, name=d.name, n=n, color=d.color, group=2, a=-(tonumber(d.price) or 0), b=0 } end
    end
    table.sort(list, function(x, y)
        if x.group ~= y.group then return x.group < y.group end
        if x.a ~= y.a then return x.a < y.a end
        if x.b ~= y.b then return x.b < y.b end
        return x.key < y.key
    end)
    return list
end

-- ยูนิตที่ใช้ = Σ Inventory + Σ ShopItems (สูตรเดียวกับ ShopService.ItemUnits / /bag — รวม id ที่ไม่รู้จักด้วย)
local function usedUnits()
    local used = 0
    for _, n in pairs(mats) do used += math.max(0, tonumber(n) or 0) end
    for _, n in pairs(shopItems) do used += math.max(0, tonumber(n) or 0) end
    return used
end
local function refreshCapBar()
    local used = usedUnits()
    if not bag then
        capTitle.Text = "🎒 Bag space"; capValue.Text = "Loading…"; capValue.TextColor3 = Color3.fromRGB(200,205,220)
        capFill.Size = UDim2.fromScale(0,1); return
    end
    local lv, cap = bag.level, bag.units
    capTitle.Text = ("🎒 Bag space Lv%d"):format(lv)
    local full = used >= cap
    if full then
        capValue.Text = ("%d / %d · Full"):format(used, cap)
    elseif bag.nextUnits then
        capValue.Text = ("%d / %d units · Lv%d = %d"):format(used, cap, lv + 1, bag.nextUnits)
    else
        capValue.Text = ("%d / %d units · Max level"):format(used, cap)
    end
    capValue.TextColor3 = full and COL.red or Color3.fromRGB(200,205,220)
    capFill.BackgroundColor3 = full and COL.red or COL.green
    capFill.Size = UDim2.fromScale(cap > 0 and math.clamp(used / cap, 0, 1) or 1, 1)
    capBar:SetAttribute("Used", used); capBar:SetAttribute("Cap", cap); capBar:SetAttribute("Full", full)
end

local function showEmpty(text)
    emptyLbl.Visible = text ~= nil and text ~= ""; emptyLbl.Text = text or ""
end

function renderContent()
    clearContent()
    local q = lower(trimmed(query[currentTab]))
    local list
    if currentTab == "items" then
        footer.Text = "Click/tap an item for details • drag to hotbar"
        refreshCapBar()
        list = itemEntries()
    else
        footer.Text = "Click/tap a room for details and placement"
        list = roomEntries()
    end
    local order, shown = 0, 0
    for _, e in ipairs(list) do
        if q == "" or string.find(lower(e.name), q, 1, true) then
            shown += 1
            eachStack(e.n, function(i, c)
                order += 1
                makeCell(order, e.key, "Cell_"..e.key.."#"..i, e.color, e.name, c, e.gradeTxt, e.gradeColor)
            end)
        end
    end
    if #list == 0 then
        showEmpty(currentTab == "items" and "No items yet — gather materials, mine Cores or buy at the Shop."
            or "No rooms yet — roll one at the pedestal or craft one at the Craft Table.")
    elseif shown == 0 then
        showEmpty(('No results for "%s".'):format(trimmed(query[currentTab])))
    else
        showEmpty(nil)
    end
end

-- ===== แท็บ / เรียง / ค้นหา =====
local tabs = {}
local tabOrder = { {id="rooms", txt="🏨 Rooms"}, {id="items", txt="🎒 Items"} }
local settingSearch = false

local function refreshSortText()
    -- RichText ตัวหนาเฉพาะโหมดที่ใช้อยู่ · ContentText = ถ้อยคำที่ CEO ล็อกเป๊ะ
    if currentTab == "items" then
        sortBtn.Text = isMobile and "⇅ Grade" or "⇅ Sort: Grade (High → Low)"
    else
        local r, g = "Room", "Grade"
        if roomSort == "grade" then g = "<b>Grade</b>" else r = "<b>Room</b>" end
        sortBtn.Text = (isMobile and "⇅ " or "⇅ Sort: ")..r.." ⇄ "..g
    end
    sortBtn:SetAttribute("SortMode", currentTab == "items" and "grade" or roomSort)
end

local function layoutStack()
    local y
    if isMobile then
        header.Size = UDim2.new(1,-36,0,28)
        archBtn.AnchorPoint = Vector2.new(0,0); archBtn.Position = UDim2.fromOffset(0,38); archBtn.Size = UDim2.new(1,0,0,34)
        y = archBtn.Visible and 80 or 38
        search.Size = UDim2.new(1,-118,1,0); sortBtn.Size = UDim2.new(0,110,1,0)
    else
        archBtn.AnchorPoint = Vector2.new(1,0); archBtn.Position = UDim2.new(1,-36,0,0); archBtn.Size = UDim2.fromOffset(210,28)
        header.Size = archBtn.Visible and UDim2.new(1,-252,0,28) or UDim2.new(1,-36,0,28)
        y = 38
        search.Size = UDim2.new(1,-178,1,0); sortBtn.Size = UDim2.new(0,170,1,0)
    end
    tabBar.Position = UDim2.fromOffset(0,y); y += 44
    capBar.Visible = currentTab == "items"
    if capBar.Visible then capBar.Position = UDim2.fromOffset(0,y); y += 46 end
    toolbar.Position = UDim2.fromOffset(0,y); y += 38
    content.Position = UDim2.fromOffset(0,y); content.Size = UDim2.new(1,0,1,-(y+22))
    emptyLbl.Position = UDim2.fromOffset(0,y+4); emptyLbl.Size = UDim2.new(1,0,0,64)
end

local function setTab(id)
    if id == "materials" then id = "items" end   -- กัน harness เก่า (3 แท็บ) พัง
    if id ~= "rooms" and id ~= "items" then warn("[InventoryController] ไม่รู้จักแท็บ "..tostring(id)); return end
    currentTab = id
    for tid, btn in pairs(tabs) do btn.BackgroundColor3 = (tid==id) and COL.tabOn or COL.tabOff end
    settingSearch = true; search.Text = query[id]; settingSearch = false
    search.PlaceholderText = id == "items" and "🔍 Search items…" or "🔍 Search rooms…"
    refreshSortText(); layoutStack(); renderContent()
end

for i, t in ipairs(tabOrder) do
    local b=Instance.new("TextButton")
    b.Name="Tab_"..t.id; b.Size=UDim2.new(0.5,-4,1,0); b.BackgroundColor3=COL.tabOff; b.Font=Enum.Font.GothamBold
    b.TextScaled=true; b.TextColor3=Color3.new(1,1,1); b.Text=t.txt; b.BorderSizePixel=0; b.LayoutOrder=i; b.Parent=tabBar
    corner(b, 8); maxText(b, 14)
    b.MouseButton1Click:Connect(function() setTab(t.id) end)
    tabs[t.id]=b
end

sortBtn.MouseButton1Click:Connect(function()
    if currentTab ~= "rooms" then return end   -- Items มีโหมดเดียว (ปุ่มแสดงสถานะ)
    roomSort = (roomSort == "room") and "grade" or "room"
    refreshSortText(); renderContent()
end)
search:GetPropertyChangedSignal("Text"):Connect(function()
    if settingSearch then return end
    query[currentTab] = search.Text
    renderContent()
end)

-- ===== ขนาดตามจอ (desktop = กล่องคงที่ + UIScale หดเมื่อจอเตี้ย · มือถือ = เต็มความสูง กว้าง ≤520) =====
local function viewport()
    local cam = workspace.CurrentCamera
    local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
    local x = vp.X
    if RunService:IsStudio() then   -- 🧪 __TestViewportX (>0) แทนความกว้างจอจริง · Studio เท่านั้น
        local t = tonumber(gui:GetAttribute("__TestViewportX"))
        if t and t > 0 then x = t end
    end
    return x, vp.Y
end
local function applyLayout()
    local x, h = viewport()
    isMobile = x < MOBILE_W
    if isMobile then
        panel.Size = UDim2.new(1,-16,1,-16); sizeCap.MaxSize = Vector2.new(520, math.huge); uiScale.Scale = 1
        grid.CellSize = UDim2.new(1/3,-8,0,118)
    else
        panel.Size = UDim2.fromOffset(DESK_W, DESK_H); sizeCap.MaxSize = Vector2.new(math.huge, math.huge)
        uiScale.Scale = math.clamp((h - 40) / DESK_H, 0.6, 1)
        grid.CellSize = UDim2.new(1/4,-8,0,118)
    end
    refreshSortText(); layoutStack()
end
local camConn = nil
local function bindCamera()
    if camConn then camConn:Disconnect(); camConn = nil end
    local cam = workspace.CurrentCamera
    if cam then camConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(applyLayout) end
    applyLayout()
end
workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindCamera)

-- ===== Studio test hook =====
if RunService:IsStudio() then
    panel:GetAttributeChangedSignal("__TestSetTab"):Connect(function()
        local id = panel:GetAttribute("__TestSetTab")
        if id then setTab(id) end
    end)
    gui:GetAttributeChangedSignal("__TestViewportX"):Connect(applyLayout)
end

-- ===== global drag/longpress resolver =====
UIS.InputChanged:Connect(function(inp)
    if inp.UserInputType~=Enum.UserInputType.MouseMovement and inp.UserInputType~=Enum.UserInputType.Touch then return end
    if press and not dragging then
        local dx,dy = inp.Position.X-press.sx, inp.Position.Y-press.sy
        if dx*dx+dy*dy > 64 then
            dragging=true; lpToken+=1; hideDetail()
            if invDragBegin then invDragBegin:Fire(press.key) end   -- คีย์ฐานเสมอ (ช่องที่ 2 ของกองก็ส่ง room:<key> เดียวกัน)
        end
    end
end)
UIS.InputEnded:Connect(function(inp)
    if inp.UserInputType==Enum.UserInputType.MouseButton1 or inp.UserInputType==Enum.UserInputType.Touch then
        press=nil; dragging=false; lpToken+=1
    end
end)

-- ===== events =====
local function openPanel() panel.Visible=true; refreshArchCount(); renderContent() end
local function closePanel() panel.Visible=false; hideTooltip(); hideDetail() end
local function togglePanel() if panel.Visible then closePanel() else openPanel() end end
toggle.MouseButton1Click:Connect(togglePanel)
-- ⌨️ กด B เปิด/ปิดคลัง (ข้ามถ้ากำลังพิมพ์/โต้ตอบกับ UI อื่น)
UIS.InputBegan:Connect(function(input, gp)
    if gp then return end
    if input.KeyCode == Enum.KeyCode.B then togglePanel() end
end)
closeBtn.MouseButton1Click:Connect(closePanel)
cancelBtn.MouseButton1Click:Connect(exitPlacement)

-- 📚 ซ่อนกระเป๋า → เปิด Archive · Back = เปิดกระเป๋ากลับมา
archBtn.MouseButton1Click:Connect(function()
    if not ArchiveView then return end
    closePanel()
    ArchiveView.Open("Inventory", openPanel)
end)
if ArchiveView and ArchiveView.Changed then ArchiveView.Changed.Event:Connect(refreshArchCount) end
refreshArchCount()

-- 💀 ตาย/เกิดใหม่ = ปิดกระเป๋า+tooltip+modal และ "ยกเลิกโหมดวางห้อง" ด้วย
--    exitPlacement ล้าง selectedGrade + ซ่อนแบนเนอร์ + ปิด PlacePrompt ที่เปิดค้างไว้ (ไม่ใช่แค่ซ่อน)
if UILifecycle then
    UILifecycle.bindClose(closePanel)
    UILifecycle.bindClose(exitPlacement)
end

PPS.PromptTriggered:Connect(function(prompt)
    if prompt.Name~="PlacePrompt" or not selectedGrade then return end
    local pad=prompt.Parent; local slotId=pad and pad:GetAttribute("SlotId")
    if slotId then RequestPlaceRoom:FireServer(slotId, selectedGrade); exitPlacement() end
end)

SyncInventory.OnClientEvent:Connect(function(t) if type(t)=="table" then mats=t
    if panel.Visible and currentTab=="items" then renderContent() end
    if currentKey and currentKey:match("^material:") then refreshPopup() end
end end)
SyncRoomItems.OnClientEvent:Connect(function(t)
    if type(t)=="table" then roomItems=t
        if panel.Visible and currentTab=="rooms" then renderContent() end
        if selectedGrade and (roomItems[selectedGrade] or 0)<=0 then exitPlacement() end
        if currentKey and currentKey:match("^room:") then refreshPopup() end
    end
end)
-- 🧰 ไอเทมร้าน + ระดับกระเป๋า (ShopService.PushSync: Items / BagLevel / BagUnits / NextUnits)
SyncShop.OnClientEvent:Connect(function(t)
    if type(t) ~= "table" or t.Items == nil then return end
    shopItems = t.Items
    local lv, units = tonumber(t.BagLevel), tonumber(t.BagUnits)
    if lv and units then bag = { level = lv, units = units, nextUnits = tonumber(t.NextUnits) } end
    if panel.Visible and currentTab == "items" then renderContent() end
    if currentKey and currentKey:match("^shop:") then refreshPopup() end
end)
-- ♻️ M7: ผล Recycle (reqId==nil · reqId มีค่า = ผลคราฟ ไม่ใช่ของเรา) — CraftResult สร้างตอน server Init จึงรอแบบมี timeout ใน thread แยก ไม่มา = ข้าม
task.spawn(function()
    local CraftResult = Remotes.get("CraftResult", 15); if not CraftResult then return end
    CraftResult.OnClientEvent:Connect(function(res)
        if type(res) ~= "table" or res.reqId ~= nil then return end
        local msg = res.ok and "Recycled" or ("Recycle failed: "..tostring(res.code or "?"))
        footer.Text = msg
        if modalOpen and currentKey and currentKey:match("^room:") then modLines.Text = modLines.Text.."\n"..msg end
    end)
end)

bindCamera()
setTab("rooms")

-- ขอ sync คลังห้องตอนพร้อม (กัน push แรกตอน join หลุด → hotbar โชว์ x0)
local RequestRoomSync = Remotes.get("RequestRoomSync")
if RequestRoomSync then
    task.defer(function() RequestRoomSync:FireServer() end)
end
-- ขอ sync ร้านเองหลังต่อ handler (push ตอน join มาก่อน controller พร้อม จะหลุด)
do
    local RequestShopSync = Remotes.get("RequestShopSync")
    if RequestShopSync then
        pcall(function() RequestShopSync:FireServer() end)
    end
end
