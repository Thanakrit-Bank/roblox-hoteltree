-- InventoryController — กระเป๋า Inventory v2 (S7 · 11 ต.ค. 2026)
-- BAG-V3 (17 Dec 2026): 4 tabs Materials / Usable / Equipment / Rooms (BagCategories) · cells cut by BagCategories.MaxStack · header = tab used/cap
--   worn items stay in the Equipment grid with an "E" badge · 📚 Open Archive บนหัว (ArchiveView) · bag levels off (no level text)
-- ข้อความที่ผู้เล่นเห็น = ภาษาอังกฤษตาม CEO_APPROVAL_20261011 §2 · comment/warn เป็นไทยได้
-- test hook (Studio เท่านั้น): Panel.__TestSetTab = "materials"|"usable"|"equipment"|"rooms" ("items" → "materials") · InventoryUI.__TestViewportX = ความกว้างจอจำลอง (>0)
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

local BagCategoriesM = waitFor(Modules, "BagCategories")   -- BAG-V3: same module as the server (category, stack, usage)
if not BagCategoriesM then warn("[InventoryController] ไม่พบ BagCategories — หยุดทำงาน (กระเป๋าจะไม่เปิด)"); return end
local BagCategories = require(BagCategoriesM)
local MOBILE_W = 700      -- ViewportSize.X < 700 = มือถือ (เหมือน ArchiveView)
local DESK_W, DESK_H = 460, 560

local mats, roomItems, shopItems = {}, {}, {}
local currentTab = BagCategories.DEFAULT   -- BAG-V3: default tab = materials (CEO Q10)
local roomSort = "room"   -- "room" | "grade" (จำในรอบเล่น)
local query = { materials = "", usable = "", equipment = "", rooms = "" }   -- search filters within the tab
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

-- ===== EUI-3 (15 Dec 2026): merged Character + Bag window — Character pane left, Bag pane right, red strip (InventoryUI.EquipPane) =====
-- The Bag rows move into EquipPane.BagPane. No EquipPane = the old single Bag window keeps working.
local equipPane = nil
do
    local m = gui:FindFirstChild("EquipPane") or gui:WaitForChild("EquipPane", WAIT)
    local ok, EP = pcall(function() return m and require(m) end)
    if ok and type(EP) == "table" then
        equipPane = EP.new(panel)
        for _, ch in ipairs({ tabBar, capBar, toolbar, content, emptyLbl, footer }) do ch.Parent = equipPane.BagPane end
        header.Text = "🎒 Character & Bag"
        equipPane:Wire(Remotes)
    else
        warn("[InventoryController] EquipPane ไม่พร้อม — ใช้หน้าต่างกระเป๋าแบบเดิม: "..tostring(EP))
    end
end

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
-- ===== EUI-4c (16 Dec 2026): Discard confirm window (addendum §2.6) — the only path that sends RequestDiscardItem =====
local CItemTags = optRequire("ItemTags")
local CEquipRules = optRequire("EquipRules")
local lastDropdownCell = nil   -- gamepad focus goes back to this Bag cell when the confirm closes
local function wornCount(ref)
    local eq = equipPane and equipPane.Equip
    local slots = type(eq) == "table" and type(eq.slots) == "table" and eq.slots or {}
    local n = 0
    for _, e in pairs(slots) do if type(e) == "table" and e.ref == ref then n += 1 end end
    return n
end
local function weaponOf(ref)   -- "w:<uid>" → uid, weapon entry, def
    local uid = ref:match("^w:(w%d+)$"); if not uid then return nil end
    local eq = equipPane and equipPane.Equip
    local w = type(eq) == "table" and type(eq.weapons) == "table" and eq.weapons[uid] or nil
    local def = type(w) == "table" and CItemTags and CItemTags.Get(w.d) or nil
    return uid, w, def
end
local function confirmOwned(ref)   -- what the Bag shows for this ref (worn copies are not in the Bag)
    local cat, id = ref:match("^(%a+):(.+)$")
    if cat == "w" then
        local uid, w = weaponOf(ref)
        return (uid and type(w) == "table" and wornCount(ref) == 0) and 1 or 0
    elseif cat == "material" then return tonumber(mats[id]) or 0
    elseif cat == "room" then return tonumber(roomItems[id]) or 0
    elseif cat == "shop" then return math.max(0, (tonumber(shopItems[id]) or 0) - wornCount(ref)) end
    return 0
end
local attachItemIconFwd = nil   -- EUI5-FIX6: set to attachItemIcon below (weapon model icon for the confirm header)
local function fillConfirmIcon(box, key)   -- same icon as the Bag cell (makeCell): colour + emoji, model view when it builds
    for _, ch in ipairs(box:GetChildren()) do if not ch:IsA("UICorner") then ch:Destroy() end end
    local emoji = Instance.new("TextLabel"); emoji.Name = "Emoji"; emoji.Size = UDim2.fromScale(1, 1); emoji.BackgroundTransparency = 1
    emoji.Font = Enum.Font.GothamBold; emoji.TextScaled = true; emoji.TextColor3 = Color3.new(1, 1, 1); emoji.ZIndex = 13; emoji.Text = iconFor(key); emoji.Parent = box
    local ok, vp = false, nil
    if key:match("^room:") then ok, vp = pcall(function() return RoomIconBuilder.Create(box, key:match("^room:%d+_(.+)$")) end)
    elseif key:match("^material:") then local def = MaterialDefs.Get(key:match("^material:(.+)$")); ok, vp = pcall(function() return def and RoomIconBuilder.CreateMaterial(box, def.icon) end)
    elseif key:match("^shop:") then ok, vp = pcall(function() return RoomIconBuilder.CreateShop(box, key:match("^shop:(.+)$")) end)
    elseif key:match("^w:") and attachItemIconFwd then ok, vp = pcall(attachItemIconFwd, box, key) end   -- EUI5-FIX6: weapon copy = EquipModels ViewportFrame, same as the Bag cell
    if ok and vp then emoji.Visible = false; if typeof(vp) == "Instance" and vp:IsA("GuiObject") then vp.ZIndex = 13 end end
end
local function openDiscardConfirm(key, r, focusCell)
    if not (equipPane and equipPane.Confirm) then return false end
    local cat, id, name, color = nil, nil, key, Color3.fromRGB(150, 95, 60)
    local irreversible = false
    local uid, w, wdef = weaponOf(key)
    if uid then
        cat, id, irreversible = "weapon", uid, true
        local lv = type(w) == "table" and (tonumber(w.l) or tonumber(w.level)) or nil
        name = ((wdef and wdef.name) or (type(w) == "table" and tostring(w.d)) or key) .. (lv and (" Lv " .. lv) or "")
    else
        cat, id = key:match("^(%a+):(.+)$")
        if not (cat == "material" or cat == "room" or cat == "shop") then return false end
        local d = detailFor(key)
        name = (d and d.title) or id
        if d and typeof(d.color) == "Color3" then color = d.color end
        irreversible = cat == "shop" and CEquipRules ~= nil and type(CEquipRules.IRREVERSIBLE_SHOP) == "table" and CEquipRules.IRREVERSIBLE_SHOP[id] == true
    end
    if type(r) == "table" and r.irreversible ~= nil then irreversible = r.irreversible == true end
    local vp = (equipPane.L and equipPane.L.vp) or workspace.CurrentCamera.ViewportSize
    local opened = equipPane:OpenConfirm({ cat = cat, id = id, ref = key, name = name, owned = confirmOwned(key), irreversible = irreversible,
        weapon = cat == "weapon", color = color, focus = focusCell }, vp, function(c, i, n) RequestDiscardItem:FireServer(c, i, n) end)
    if opened then fillConfirmIcon(equipPane.CParts.icon, key) end
    return opened
end
local function refreshConfirm()
    if not (equipPane and equipPane.CState) then return end
    local ref = equipPane.CState.ref
    task.defer(function() if equipPane.CState and equipPane.CState.ref == ref then equipPane:UpdateConfirmOwned(ref, confirmOwned(ref)) end end)
end
if equipPane and equipPane.InitConfirm then
    equipPane:InitConfirm(detailLayer)
    UIS.InputBegan:Connect(function(inp)   -- Esc / gamepad B = Cancel (nothing sent); Enter is not bound
        if equipPane.CState and (inp.KeyCode == Enum.KeyCode.Escape or inp.KeyCode == Enum.KeyCode.ButtonB) then equipPane:CloseConfirm() end
    end)
    SyncInventory.OnClientEvent:Connect(refreshConfirm)
    SyncShop.OnClientEvent:Connect(refreshConfirm)
    SyncRoomItems.OnClientEvent:Connect(refreshConfirm)
    task.spawn(function() local se = Remotes.get("SyncEquipment", 15); if se then se.OnClientEvent:Connect(refreshConfirm) end end)
end
bDiscard.MouseButton1Click:Connect(function()
    if not currentKey then return end
    openDiscardConfirm(currentKey, nil, bDiscard)   -- EUI-4c: Rooms-tab modal Discard opens the confirm window (2-tap arm removed)
end)

-- ===== EUI-4a (16 Dec 2026): Items tab dropdown (EquipRules.ActionsFor) replaces the item modal; Rooms tab keeps the modal =====
local ItemTags = optRequire("ItemTags")
local EquipRules = optRequire("EquipRules")
local hotbarSlots = {}   -- SyncHotbar.slots (read only, for the Put on hotbar / Remove row)
task.spawn(function()
    local sh = Remotes.get("SyncHotbar", 15)
    if sh then sh.OnClientEvent:Connect(function(p) if type(p) == "table" and type(p.slots) == "table" then hotbarSlots = p.slots end end) end
end)
local function dropState()
    -- BAG-V3: no bag units any more; worn items count in equipment, so equip/unequip/swap never change bag usage (nothing greys on space)
    return { equip = (equipPane and equipPane.Equip) or {}, freeUnits = math.huge, hotbar = hotbarSlots,
        shopItems = shopItems, inventory = mats, roomItems = roomItems }
end
local function onDropdownPick(key, r, btn)
    if r.opensConfirm then equipPane:CloseDropdown(); openDiscardConfirm(key, r, lastDropdownCell); return end   -- EUI-4c: Discard row opens the confirm window, never fires itself
    if r.twoTap then   -- 2-tap "Sure?" arm: Recycle only (Q5 = A)
        if not btn:GetAttribute("Armed") then
            btn:SetAttribute("Armed", true); local lbl = btn:FindFirstChild("Label"); if lbl then lbl.Text = "Sure?" end
            task.delay(2, function() if btn.Parent then btn:SetAttribute("Armed", nil); if lbl then lbl.Text = r.label end end end)
            return
        end
    end
    equipPane:CloseDropdown()
    if type(r.remote) ~= "string" then return end
    task.spawn(function()
        local rem = Remotes.get(r.remote)
        if rem then rem:FireServer(table.unpack(r.args or {})) end
    end)
end
local function openItemDropdown(cell, key)
    if not (equipPane and EquipRules and EquipRules.ActionsFor and currentTab ~= "rooms") then return false end
    local ok, rows = pcall(EquipRules.ActionsFor, key, dropState())
    if not ok or type(rows) ~= "table" then warn("[InventoryController] ActionsFor: "..tostring(rows)); return false end
    lastDropdownCell = cell   -- EUI-4c: weapon Discard is live now (confirm window); focus returns to this cell
    local touch = UIS.TouchEnabled and not UIS.MouseEnabled
    local nameLbl = cell:FindFirstChild("ItemName")   -- FIX1: same name the desktop card shows
    local title = nameLbl and nameLbl:IsA("TextLabel") and nameLbl.Text or key
    local cnt = tonumber(cell:GetAttribute("Count")) or 1
    if cnt > 1 then title = title .. " x" .. cnt end
    equipPane:OpenDropdown(cell, key, rows, touch, function(r, btn) onDropdownPick(key, r, btn) end, title)
    return true
end
local function openWornDropdown(slot, cell)   -- EUI-4b: worn cell → Unequip / Swap hands / Move to Main hand (rows = ActionsFor "slot:<Slot>", never Discard)
    if not (equipPane and EquipRules and EquipRules.ActionsFor) then return end
    hideTooltip(); hideModal()
    local ref = "slot:"..slot
    local ok, rows = pcall(EquipRules.ActionsFor, ref, dropState())
    if not ok or type(rows) ~= "table" then warn("[InventoryController] ActionsFor: "..tostring(rows)); return end
    local nameLbl = cell:FindFirstChild("ItemName")   -- FIX1 title row = item name; empty / locked slot shows its header row only
    local title = (cell:GetAttribute("Ref") and nameLbl and nameLbl:IsA("TextLabel") and nameLbl.Text ~= "") and nameLbl.Text or nil
    local touch = UIS.TouchEnabled and not UIS.MouseEnabled
    equipPane:OpenDropdown(cell, ref, rows, touch, function(r, btn) onDropdownPick(ref, r, btn) end, title)
end
if equipPane then equipPane.OnWornTap = openWornDropdown end
do   -- any click outside the open dropdown closes it (a click on another cell opens that one instead)
    local ddAtBegan = nil
    UIS.InputBegan:Connect(function(inp)
        if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then ddAtBegan = equipPane and equipPane.Dropdown end
    end)
    UIS.InputEnded:Connect(function(inp)
        if not (inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch) then return end
        local dd, pos = ddAtBegan, inp.Position
        task.defer(function()
            if not (dd and equipPane and equipPane.Dropdown == dd) then return end
            local p, s = dd.AbsolutePosition, dd.AbsoluteSize
            if pos.X < p.X or pos.X > p.X + s.X or pos.Y < p.Y or pos.Y > p.Y + s.Y then equipPane:CloseDropdown() end
        end)
    end)
end

-- compat aliases (sync handlers ใช้)
local function hideDetail() hideModal() end
task.spawn(function()   -- EUI-4a: weapon copies / worn items change the Items list
    local se = Remotes.get("SyncEquipment", 15)
    if se then se.OnClientEvent:Connect(function() task.defer(function() if panel.Visible and currentTab ~= "rooms" then renderContent() end end) end) end
end)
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
local eSuppressClick, pressBegin = 0, nil   -- EUI-5a: set in the drag section below
-- EUI5-FIX3: one model-icon resolver for Bag cells and the drag ghost (worn cells have no ViewportFrame of their own)
-- itemId = worn-cell ItemId attribute, used when the ref carries no item id (weapons "w:<uid>")
-- EUI5-FIX4: weapons are not in ShopModels. Source order: EquipModels/ShopModels, then the player's own mounted look
-- (char.EquipLooks, always streamed in), then Workspace.Weapon (far from spawn, often not streamed in on the client)
local WEAPON_LOOK_MOUNTS = { Grip = true, OffGrip = true, Back1 = true, Back2 = true }   -- EquipLooks.Build mount names
local function weaponTemplate(def, id)
    local look = def.look or def.id or id
    for _, folderName in ipairs({ "EquipModels", "ShopModels" }) do
        local f = RS:FindFirstChild(folderName)
        local m = f and look and f:FindFirstChild(look)
        if m then return m end
    end
    local looks = player.Character and player.Character:FindFirstChild("EquipLooks")
    if looks then
        for _, c in ipairs(looks:GetChildren()) do
            local mount = c:GetAttribute("EquipLook")
            if WEAPON_LOOK_MOUNTS[mount] and c.Name == tostring(mount) .. "_" .. tostring(id) then return c end
        end
    end
    local w = workspace:FindFirstChild("Weapon")
    return w and (w:FindFirstChild(def.name or "") or w:FindFirstChild(def.id or "")) or nil
end
local function weaponViewport(host, id)   -- same framing as RoomIconBuilder.CreateShop (3/4 view, FOV 30, distance 2.2)
    local def = ItemTags and ItemTags.Get(id)
    local src = def and weaponTemplate(def, id)
    if not src or not (src:IsA("BasePart") or src:FindFirstChildWhichIsA("BasePart", true)) then return nil end   -- not streamed in = no model
    local clone = src:Clone()
    for _, d in ipairs(clone:GetDescendants()) do
        if d:IsA("LuaSourceContainer") or d:IsA("JointInstance") or d:IsA("WeldConstraint") or d:IsA("Constraint") then d:Destroy() end
    end
    if clone:IsA("BasePart") then local m = Instance.new("Model"); clone.Parent = m; m.PrimaryPart = clone; clone = m end
    local vp = Instance.new("ViewportFrame"); vp.Name = "ModelIcon"; vp.BackgroundTransparency = 1; vp.Size = UDim2.fromScale(1, 1)
    local wm = Instance.new("WorldModel"); wm.Parent = vp
    clone.Parent = wm
    local cam = Instance.new("Camera"); cam.FieldOfView = 30; cam.Parent = vp; vp.CurrentCamera = cam
    local cf, size = clone:GetBoundingBox()
    cam.CFrame = CFrame.new(cf.Position + Vector3.new(1, 0.6, 1).Unit * math.max(size.X, size.Y, size.Z) * 2.2, cf.Position)
    vp.Parent = host
    return vp
end
local function attachItemIcon(host, key, itemId)
    local vpOk, vp = false, nil
    local wUid, wEntry = weaponOf(key)   -- Bag / hotbar weapon copy: def id comes from the synced weapon entry
    if wUid and type(wEntry) == "table" and (type(itemId) ~= "string" or itemId == "") then itemId = tostring(wEntry.d) end
    if key:match("^room:") then
        vpOk, vp = pcall(function() return RoomIconBuilder.Create(host, key:match("^room:%d+_(.+)$")) end)
    elseif key:match("^material:") then
        vpOk, vp = pcall(function() local def = MaterialDefs.Get(key:match("^material:(.+)$")); return def and RoomIconBuilder.CreateMaterial(host, def.icon) end)
    elseif key:match("^shop:") then
        vpOk, vp = pcall(function() return RoomIconBuilder.CreateShop(host, key:match("^shop:(.+)$")) end)
    elseif type(itemId) == "string" and itemId ~= "" then
        vpOk, vp = pcall(function() return RoomIconBuilder.CreateShop(host, itemId) end)
        if not (vpOk and vp) then vpOk, vp = pcall(weaponViewport, host, itemId) end
    end
    return (vpOk and vp) or nil
end
attachItemIconFwd = attachItemIcon
-- key = คีย์ฐาน ("room:<itemKey>" / "material:<id>" / "shop:<id>") — press/drag/modal/Place/Recycle ใช้ตัวนี้เสมอ
-- cellName = ชื่อช่องที่แตกกองแล้ว (Cell_<key>#<i>)
-- wornSlot/wornId (BAG-V3, CEO Q7): a worn item shown in the Equipment grid — "E" badge, tap = the worn-slot menu, no drag
local function makeCell(order, key, cellName, color, name, count, gradeTxt, gradeColor, wornSlot, wornId)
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
    if attachItemIcon(icon, key, wornId) then emoji.Visible = false end
    local nameLbl=Instance.new("TextLabel"); nameLbl.Name="ItemName"; nameLbl.AnchorPoint=Vector2.new(0.5,0); nameLbl.Position=UDim2.new(0.5,0,0,76); nameLbl.Size=UDim2.new(1,-6,0,32); nameLbl.BackgroundTransparency=1
    nameLbl.Font=Enum.Font.GothamMedium; nameLbl.TextSize=12; nameLbl.TextWrapped=true; nameLbl.TextColor3=Color3.new(1,1,1); nameLbl.Text=name; nameLbl.Parent=cell
    local badge=Instance.new("TextLabel"); badge.Name="Count"; badge.AnchorPoint=Vector2.new(1,0); badge.Position=UDim2.new(1,-6,0,6); badge.Size=UDim2.fromOffset(30,18); badge.BackgroundColor3=Color3.fromRGB(20,22,28)
    badge.Font=Enum.Font.GothamBold; badge.TextSize=12; badge.TextColor3=Color3.fromRGB(120,220,150); badge.Text="x"..count; badge.Parent=cell
    corner(badge, 6)
    local cellMax = BagCategories.MaxStack(key)
    if cellMax > 1 and count >= cellMax then   -- BAG-V3: full cell for this category (99 / 10 / 99; equipment is 1 per cell, no badge)
        local mx=Instance.new("TextLabel"); mx.Name="Max"; mx.Position=UDim2.fromOffset(0,6); mx.Size=UDim2.fromOffset(34,16); mx.BackgroundColor3=COL.gold
        mx.Font=Enum.Font.GothamBlack; mx.TextSize=11; mx.TextColor3=Color3.fromRGB(26,28,35); mx.Text="MAX"; mx.Parent=cell
        corner(mx, 6)
    end
    if gradeTxt then   -- 💎 ป้ายเกรดของ Core (มุมล่างขวาของไอคอน)
        local gb=Instance.new("TextLabel"); gb.Name="Grade"; gb.AnchorPoint=Vector2.new(1,1); gb.Position=UDim2.new(1,4,1,4); gb.Size=UDim2.fromOffset(26,16); gb.ZIndex=3
        gb.BackgroundColor3=gradeColor or COL.tabOff; gb.Font=Enum.Font.GothamBlack; gb.TextSize=11; gb.TextColor3=Color3.new(1,1,1); gb.Text=gradeTxt; gb.Parent=icon
        corner(gb, 5)
    end
    if wornSlot then   -- BAG-V3 (CEO Q7): worn item stays visible with an equipped badge on its icon
        cell:SetAttribute("Equipped", wornSlot); cell:SetAttribute("Ref", key)
        local eb=Instance.new("TextLabel"); eb.Name="Equipped"; eb.AnchorPoint=Vector2.new(0,1); eb.Position=UDim2.new(0,-4,1,4); eb.Size=UDim2.fromOffset(18,16); eb.ZIndex=3
        eb.BackgroundColor3=COL.tabOn; eb.Font=Enum.Font.GothamBlack; eb.TextSize=11; eb.TextColor3=Color3.new(1,1,1); eb.Text="E"; eb.Parent=icon
        corner(eb, 5)
    end
    local function onTap()
        hideTooltip()
        if wornSlot then openWornDropdown(wornSlot, cell) elseif not openItemDropdown(cell, key) then showModal(key) end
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
        if wornSlot then return end   -- worn cell: tap only (MouseButton1Click), never a drag source
        if pressBegin and pressBegin(key, "bag", cell, inp, onTap) then return end   -- EUI-5a/5b: mouse + touch → hold/drag engine; EUI5-FIX3 still press = click
        if inp.UserInputType==Enum.UserInputType.MouseButton1 or inp.UserInputType==Enum.UserInputType.Touch then
            press={key=key, sx=inp.Position.X, sy=inp.Position.Y}; dragging=false
        end
    end)
    -- คลิก = เปิด modal (พร้อมซ่อน tooltip) · MouseButton1Click ยิงเฉพาะกด+ปล่อยบนช่องเดิม ลากไป hotbar จึงไม่ยิง (บั๊ก 2026-09-18)
    cell.MouseButton1Click:Connect(function()
        if os.clock() < eSuppressClick then return end   -- EUI-5a: release after a drag
        onTap()   -- EUI-4a: item tabs = dropdown · BAG-V3: worn cell = worn-slot menu
    end)
    if equipPane and equipPane.L and equipPane.L.compact then   -- EUI-4a: phone 44 px grid cell (icon + count only)
        icon.Size=UDim2.fromOffset(36,36); icon.Position=UDim2.new(0.5,0,0,4); nameLbl.Visible=false
        badge.Size=UDim2.fromOffset(22,14); badge.TextSize=10; badge.Position=UDim2.new(1,-1,0,1); badge.ZIndex=4
        local mx=cell:FindFirstChild("Max"); if mx then mx.Visible=false end
    end
    return cell
end
local function clearContent() for _, ch in ipairs(content:GetChildren()) do if ch:IsA("TextButton") then ch:Destroy() end end end

-- n ชิ้น → ช่องละไม่เกิน size (⌈n/size⌉ ช่อง) · BAG-V3: size = BagCategories.MaxStack(key)
local function eachStack(n, size, fn)
    local i, left = 0, n
    while left > 0 do
        i += 1
        local c = math.min(size, left)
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

-- item tabs (BAG-V3): worn (Equipment) → weapon copies → shop equipment → Core (SS→F) → ของร้าน (ราคาสูง→ต่ำ) → วัตถุดิบ
--   then only the keys whose BagCategories.CategoryOf == cat
local SLOT_ORDER = {}
for i, s in ipairs((ItemTags and ItemTags.SLOTS) or {}) do SLOT_ORDER[s] = i end
local function itemEntries(cat)
    local list = {}
    local eq = equipPane and equipPane.Equip or nil
    local worn = {}
    if eq and type(eq.slots) == "table" then
        for slot, e in pairs(eq.slots) do
            if type(e) == "table" and type(e.ref) == "string" then
                worn[e.ref] = true
                local sid = e.ref:match("^shop:(.+)$")
                local def = (sid and ShopDefs.Get(sid)) or (ItemTags and ItemTags.Get(sid and e.ref or tostring(e.id))) or nil
                list[#list+1] = { key=e.ref, name=(def and def.name) or tostring(e.id), n=1, color=(def and def.color) or Color3.fromRGB(150,95,60),
                    group=-1, a=SLOT_ORDER[slot] or 99, b=0, worn=slot, wornId=(not sid) and tostring(e.id) or nil }
            end
        end
    end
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
        local d = ShopDefs.Get(id)   -- ShopItems = bag pieces only (worn ones left it on the server; they are listed above)
        local eqGroup = ItemTags and ItemTags.IsEquipment and ItemTags.IsEquipment(ItemTags.Get("shop:"..id)) and 0.5 or 2
        if n > 0 and d then list[#list+1] = { key="shop:"..id, name=d.name, n=n, color=d.color, group=eqGroup, a=-(tonumber(d.price) or 0), b=0 } end
    end
    if eq and type(eq.weapons) == "table" and ItemTags then   -- EUI-4a: weapon copies first ("w:<uid>")
        for uid, w in pairs(eq.weapons) do
            local ref = "w:"..tostring(uid)
            local def = type(w) == "table" and ItemTags.Get(w.d) or nil
            if def and not worn[ref] then list[#list+1] = { key=ref, name=def.name or tostring(w.d), n=1, color=Color3.fromRGB(150,95,60), group=0, a=0, b=tostring(def.name) } end
        end
    end
    table.sort(list, function(x, y)
        if x.group ~= y.group then return x.group < y.group end
        if x.a ~= y.a then return x.a < y.a end
        if x.b ~= y.b then return x.b < y.b end
        return x.key < y.key
    end)
    local out = {}
    for _, e in ipairs(list) do
        if BagCategories.CategoryOf(e.key) == cat then out[#out+1] = e end
    end
    return out
end

-- BAG-V3: the synced copies in save shape, so the header uses BagCategories.Usage (the server's formula, no copy)
local function clientProfile()
    local eq = equipPane and equipPane.Equip or nil
    local weapons, equipment = {}, {}
    if eq and type(eq.weapons) == "table" then for uid in pairs(eq.weapons) do weapons[tostring(uid)] = true end end
    if eq and type(eq.slots) == "table" then
        for s, e in pairs(eq.slots) do
            if type(e) == "table" and type(e.ref) == "string" then
                equipment[s] = e.ref
                local uid = e.ref:match("^w:(.+)$"); if uid then weapons[uid] = true end
            end
        end
    end
    return { Inventory = mats, ShopItems = shopItems, RoomItems = roomItems, Weapons = weapons, Equipment = equipment }
end
-- header of the open tab: capped = used / cap (+ Full / Over) and a bar · uncapped (rooms, OPEN-1 nil caps) = count only
local function refreshCapBar()
    local cat = BagCategories.ById[currentTab]; if not cat then return end
    local u = BagCategories.Usage(clientProfile())[currentTab]
    local prefix = isMobile and (cat.icon .. " ") or ""
    capTitle.Text = cat.label
    if u.cap then
        capValue.Text = prefix .. ("%d / %d%s"):format(u.used, u.cap, u.over and " · Over" or (u.full and " · Full" or ""))
    else
        capValue.Text = prefix .. ("%d pcs"):format(u.used)
    end
    capValue.TextColor3 = u.full and COL.red or Color3.fromRGB(200,205,220)
    capTrack.Visible = u.cap ~= nil
    capFill.BackgroundColor3 = u.full and COL.red or COL.green
    capFill.Size = UDim2.fromScale((u.cap and u.cap > 0) and math.clamp(u.used / u.cap, 0, 1) or 0, 1)
    capBar:SetAttribute("Category", currentTab); capBar:SetAttribute("Used", u.used); capBar:SetAttribute("Cap", u.cap)
    capBar:SetAttribute("Full", u.full); capBar:SetAttribute("Over", u.over)
end

local function showEmpty(text)
    emptyLbl.Visible = text ~= nil and text ~= ""; emptyLbl.Text = text or ""
end

function renderContent()
    if equipPane then equipPane:CloseDropdown() end   -- EUI-4a: cells are rebuilt, the anchor is gone
    clearContent()
    local q = lower(trimmed(query[currentTab]))
    local list
    refreshCapBar()
    if currentTab ~= "rooms" then
        footer.Text = "Click/tap an item for details • drag to hotbar"
        list = itemEntries(currentTab)
    else
        footer.Text = "Click/tap a room for details and placement"
        list = roomEntries()
    end
    local order, shown = 0, 0
    for _, e in ipairs(list) do
        if q == "" or string.find(lower(e.name), q, 1, true) then
            shown += 1
            local tag = e.worn and ("@" .. e.worn) or ""   -- a worn cell never shares a name with a bag cell of the same key
            eachStack(e.n, BagCategories.MaxStack(e.key), function(i, c)
                order += 1
                makeCell(order, e.key, "Cell_"..e.key..tag.."#"..i, e.color, e.name, c, e.gradeTxt, e.gradeColor, e.worn, e.wornId)
            end)
        end
    end
    local EMPTY = {
        materials = "No materials yet — gather drops or mine Cores.",
        usable = "No usable items yet — buy potions at the Shop.",
        equipment = "No equipment yet — buy tools at the Shop.",
        rooms = "No rooms yet — roll one at the pedestal or craft one at the Craft Table.",
    }
    if #list == 0 then
        showEmpty(EMPTY[currentTab] or "Nothing here yet.")
    elseif shown == 0 then
        showEmpty(('No results for "%s".'):format(trimmed(query[currentTab])))
    else
        showEmpty(nil)
    end
end

-- ===== แท็บ / เรียง / ค้นหา =====
local tabs = {}
local tabOrder = {}   -- BAG-V3 (CEO Q10): 4 tabs from BagCategories.List, no dropdown, no "All"
for _, c in ipairs(BagCategories.List) do tabOrder[#tabOrder+1] = { id=c.id, txt=c.label, icon=c.icon } end
local settingSearch = false

local function refreshSortText()
    -- RichText ตัวหนาเฉพาะโหมดที่ใช้อยู่ · ContentText = ถ้อยคำที่ CEO ล็อกเป๊ะ
    if currentTab ~= "rooms" then
        sortBtn.Text = isMobile and "⇅ Grade" or "⇅ Sort: Grade (High → Low)"
    else
        local r, g = "Room", "Grade"
        if roomSort == "grade" then g = "<b>Grade</b>" else r = "<b>Room</b>" end
        sortBtn.Text = (isMobile and "⇅ " or "⇅ Sort: ")..r.." ⇄ "..g
    end
    sortBtn:SetAttribute("SortMode", currentTab ~= "rooms" and "grade" or roomSort)
end

local function layoutStack()
    local y
    if equipPane and equipPane.L then   -- EUI-3: header row on the panel, Bag rows inside BagPane (box set by EquipPane:Apply)
        local L = equipPane.L
        local hh, compact = L.headerH, L.compact
        closeBtn.Size = UDim2.fromOffset(hh, hh)
        local archW = compact and L.charW or 210
        if compact then   -- phone: no title; Archive above the Character column, tabs + search/sort in the header row
            header.Visible = false
            -- EUI4B-FIX2: Character column is on the right on phones, so Archive sits above it (left of Close), tabs start at x 0
            archBtn.AnchorPoint = Vector2.new(0,0); archBtn.Position = UDim2.fromOffset(L.charX,6); archBtn.Size = UDim2.fromOffset(archW-hh-6,32)
            -- BAG-V3: the 4 icon tabs take the whole bag width in the header row; search (+ sort on Rooms) moves beside the tab header
            local tabW = L.charX - L.gapX
            tabBar.Parent = panel; tabBar.Position = UDim2.fromOffset(0,6); tabBar.Size = UDim2.fromOffset(tabW,32)
            toolbar.Parent = equipPane.BagPane; toolbar.Position = UDim2.new(0.5,2,0,0); toolbar.Size = UDim2.new(0.5,-2,0,26)
            sortBtn.Visible = currentTab == "rooms"
            search.Size = sortBtn.Visible and UDim2.new(1,-56,1,0) or UDim2.new(1,0,1,0); sortBtn.Size = UDim2.new(0,50,1,0)
            capBar.Size = UDim2.new(0.5,-2,0,26); capTitle.Visible = false
            capTrack.Position = UDim2.fromOffset(0,20); capTrack.Size = UDim2.new(1,0,0,4)
            grid.CellSize = UDim2.fromOffset(44,44); grid.CellPadding = UDim2.fromOffset(4,4)   -- EUI-4a phone grid
            y = 0
        else
            header.Visible = true
            tabBar.Parent = equipPane.BagPane; toolbar.Parent = equipPane.BagPane
            archBtn.AnchorPoint = Vector2.new(1,0); archBtn.Position = UDim2.new(1,-(hh+8),0,6); archBtn.Size = UDim2.fromOffset(archW,32)
            header.Position = UDim2.fromOffset(0,8); header.Size = archBtn.Visible and UDim2.new(1,-(hh+16+archW),0,28) or UDim2.new(1,-(hh+8),0,28)
            sortBtn.Visible = true
            search.Size = UDim2.new(1,-178,1,0); sortBtn.Size = UDim2.new(0,170,1,0)
            capBar.Size = UDim2.new(1,0,0,40); capTitle.Visible = true
            capTrack.Position = UDim2.fromOffset(0,26); capTrack.Size = UDim2.new(1,0,0,10)
            tabBar.Position = UDim2.fromOffset(0,0); tabBar.Size = UDim2.new(1,0,0,36); toolbar.Size = UDim2.new(1,0,0,30)
            grid.CellSize = UDim2.fromOffset(100,118); grid.CellPadding = UDim2.fromOffset(8,10)   -- desktop keeps the cards
            y = 44
        end
        for _, t in ipairs(tabOrder) do local b = tabs[t.id]; if b then b.Text = compact and t.icon or t.txt end end
        -- BAG-V3: every tab has a header (capBar = this tab's used/cap); the old "⚔️ Weapons n/cap" line is retired (Equipment n/50 replaces it)
        equipPane.WeaponsHeader.Visible = false
        capBar.Visible = true; capBar.Position = UDim2.fromOffset(0,y)
        y += compact and 30 or 46
        if not compact then toolbar.Position = UDim2.fromOffset(0,y); y += 38 end
        footer.Size = UDim2.new(1,0,0,compact and 14 or 18)
        content.Position = UDim2.fromOffset(0,y); content.Size = UDim2.new(1,0,1,-(y+(compact and 16 or 22)))
        emptyLbl.Position = UDim2.fromOffset(0,y+4); emptyLbl.Size = UDim2.new(1,0,0,64)
        return
    end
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
    capBar.Visible = true; capBar.Position = UDim2.fromOffset(0,y); y += 46   -- BAG-V3: header on every tab
    toolbar.Position = UDim2.fromOffset(0,y); y += 38
    content.Position = UDim2.fromOffset(0,y); content.Size = UDim2.new(1,0,1,-(y+22))
    emptyLbl.Position = UDim2.fromOffset(0,y+4); emptyLbl.Size = UDim2.new(1,0,0,64)
end

local function setTab(id)
    if id == "items" then id = BagCategories.DEFAULT end   -- กัน harness เก่า (แท็บ Items เดิม) พัง
    if not BagCategories.ById[id] then warn("[InventoryController] ไม่รู้จักแท็บ "..tostring(id)); return end
    currentTab = id
    for tid, btn in pairs(tabs) do btn.BackgroundColor3 = (tid==id) and COL.tabOn or COL.tabOff end
    settingSearch = true; search.Text = query[id]; settingSearch = false
    search.PlaceholderText = "🔍 Search " .. string.lower(BagCategories.ById[id].name) .. "…"
    refreshSortText(); layoutStack(); renderContent()
end

for i, t in ipairs(tabOrder) do
    local b=Instance.new("TextButton")
    b.Name="Tab_"..t.id; b.Size=UDim2.new(1/#tabOrder,-6,1,0); b.BackgroundColor3=COL.tabOff; b.Font=Enum.Font.GothamBold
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
    if equipPane then   -- EUI-3: window box through UIFit (EquipPane:Apply); compact = phone landscape
        local L = equipPane:Apply(Vector2.new(x, h))
        isMobile = L.compact
        sizeCap.MaxSize = Vector2.new(math.huge, math.huge)
        grid.CellSize = UDim2.new(L.compact and 1/3 or 1/4, -8, 0, 118)
        refreshSortText(); layoutStack()
        return
    end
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

-- ===== EUI-5a (16 Dec 2026): mouse press-and-hold drag, contract §D/§E + addendum §1.2 =====
-- Rules come from EquipRules.DropAllowed only. Touch keeps the old path until EUI-5b.
local DRAG = { HOLD_MS = 350, MOVE_PX_MOUSE = 8, MOVE_PX_TOUCH = 10 }   -- contract §E rule 5
local GREEN, RED = Color3.fromRGB(90, 220, 120), Color3.fromRGB(235, 80, 80)
local eDrag = nil      -- live drag: { ref, kind, cell, targets, hover }
local ePress = nil     -- mouse press on a window cell: { ref, kind, cell, sx, sy, tok }
local eTok = 0
local dragLayer, dragSink, dragGhost
local function ensureDragLayer()
    if dragLayer and dragLayer.Parent then return end
    dragLayer = Instance.new("ScreenGui"); dragLayer.Name = "EUI5_DragLayer"; dragLayer.ResetOnSpawn = false
    dragLayer.IgnoreGuiInset = true; dragLayer.DisplayOrder = 1000; dragLayer.Parent = player:WaitForChild("PlayerGui")
    dragSink = Instance.new("Frame"); dragSink.Name = "DragSink"; dragSink.Size = UDim2.fromScale(1, 1)
    dragSink.BackgroundTransparency = 1; dragSink.Active = true; dragSink.Visible = false; dragSink.Parent = dragLayer   -- §E rule 2: eats input during a drag
    dragGhost = Instance.new("TextLabel"); dragGhost.Name = "DragGhost"; dragGhost.Size = UDim2.fromOffset(56, 56)
    dragGhost.AnchorPoint = Vector2.new(0.5, 0.5); dragGhost.BackgroundColor3 = COL.card; dragGhost.BackgroundTransparency = 0.15
    dragGhost.TextScaled = true; dragGhost.Font = Enum.Font.GothamBold; dragGhost.TextColor3 = Color3.new(1, 1, 1)
    dragGhost.Visible = false; dragGhost.ZIndex = 5; dragGhost.Parent = dragLayer
    corner(dragGhost, 10)
end
local function guiRect(g)   -- screen rect in GetMouseLocation space
    -- EUI5-FIX1: AbsolutePosition is measured below the top inset in every ScreenGui (IgnoreGuiInset only moves the canvas),
    -- so the inset is always added. HotbarUI ignores the inset, and skipping it put every HUD target 58 px too high.
    return g.AbsolutePosition + game:GetService("GuiService"):GetGuiInset(), g.AbsoluteSize
end
local function collectTargets()   -- { {name, gui} } — hand/worn/hotbar first, Bag last (Bag pane is the big fallback)
    local list = {}
    for _, slot in ipairs({ "MainHand", "OffHand", "Accessory1", "Accessory2" }) do
        local c = panel:FindFirstChild("Worn_" .. slot, true)
        if c and c:IsA("GuiObject") then table.insert(list, { name = slot, gui = c }) end
    end
    local hud = player.PlayerGui:FindFirstChild("HotbarUI")
    if hud then
        for _, h in ipairs({ "HandMain", "HandOff" }) do
            local g = hud:FindFirstChild(h, true)
            if g and g:IsA("GuiObject") then table.insert(list, { name = h, gui = g }) end
        end
        for i = 1, 5 do
            local g = hud:FindFirstChild("Slot" .. i, true)
            if g and g:IsA("GuiObject") then table.insert(list, { name = "Hotbar" .. i, gui = g }) end
        end
    end
    local bp = equipPane and equipPane.BagPane
    if bp then table.insert(list, { name = "Bag", gui = bp }) end
    return list
end
local function targetAt(x, y)
    for _, t in ipairs(eDrag and eDrag.targets or {}) do
        local g = t.gui
        if g.Parent and g.Visible and g.AbsoluteSize.X > 0 then
            local p, z = guiRect(g)
            local clip = g.Parent:IsA("ScrollingFrame") and g.Parent or nil   -- hotbar slots scrolled out of view are not targets
            local cp, cz = p, z
            if clip then cp, cz = guiRect(clip) end
            if x >= p.X and x <= p.X + z.X and y >= p.Y and y <= p.Y + z.Y
                and x >= cp.X and x <= cp.X + cz.X and y >= cp.Y and y <= cp.Y + cz.Y then return t end
        end
    end
    return nil
end
local function paintTargets()   -- §D: green = allowed, red + 🔒 = refused with text, silent refusals get no stroke
    local st = dropState()
    for _, t in ipairs(eDrag.targets) do
        local ok, r = pcall(EquipRules.DropAllowed, eDrag.ref, eDrag.kind, t.name, st)
        t.row = ok and r or nil
        if ok and r and (r.enabled or not r.silent) then
            local f = Instance.new("Frame"); f.Name = "DragTargetMark"; f.BackgroundTransparency = 1
            f.Size = UDim2.new(1, -4, 1, -4); f.Position = UDim2.fromOffset(2, 2); f.ZIndex = 8; f.Parent = t.gui
            local sk = Instance.new("UIStroke"); sk.Name = "DragTargetStroke"; sk.Thickness = 2
            sk.Color = r.enabled and GREEN or RED; sk.Parent = f
            if not r.enabled then
                local lk = Instance.new("TextLabel"); lk.Name = "DragLock"; lk.Text = "🔒"; lk.BackgroundTransparency = 1
                lk.Size = UDim2.fromOffset(18, 18); lk.TextScaled = true; lk.ZIndex = 9; lk.Parent = f
            end
            t.mark = f
        end
    end
end
local function clearTargets()
    for _, t in ipairs(eDrag and eDrag.targets or {}) do
        if t.mark then t.mark:Destroy(); t.mark = nil end
    end
end
local function dragStart(x, y)
    local p = ePress; ePress = nil
    if not p or eDrag or not EquipRules or not EquipRules.DropAllowed then return end
    if equipPane and equipPane.ConfirmOpen and equipPane:ConfirmOpen() then return end   -- drag layer off while Discard confirm is open
    if not panel.Visible then return end
    eDrag = { ref = p.ref, kind = p.kind, cell = p.cell, targets = collectTargets(), input = p.input, sx = p.sx, sy = p.sy, click = p.click, moved = false }
    ensureDragLayer()
    local srcKey = p.ref   -- EUI-5b: ghost icon for HUD sources too
    if p.kind == "worn" then srcKey = p.cell:GetAttribute("Ref") or ""
    elseif p.kind == "hand" then
        local wc = panel:FindFirstChild("Worn_" .. (string.match(p.ref, "^slot:(%w+)$") or ""), true)
        srcKey = wc and wc:GetAttribute("Ref") or ""
    elseif p.kind == "hotbar" then srcKey = hotbarSlots[tonumber(string.match(p.ref, "^hotbar:(%d+)$")) or 0] or "" end
    local okI, ic = pcall(iconFor, srcKey)
    if p.input then   -- EUI-5b, §E touch: the lifted cell scales to 1.08
        local sc = Instance.new("UIScale"); sc.Name = "DragLiftScale"; sc.Scale = 1.08; sc.Parent = p.cell; eDrag.lift = sc
    end
    dragGhost.Text = (okI and type(ic) == "string") and ic or "📦"
    for _, ch in ipairs(dragGhost:GetChildren()) do if ch:IsA("ViewportFrame") then ch:Destroy() end end
    local vp = p.cell:FindFirstChildWhichIsA("ViewportFrame", true)   -- EUI5-FIX1: the ghost shows the cell's model icon, not the emoji fallback
    if vp and vp.Visible and not (vp.Parent:IsA("GuiObject") and not vp.Parent.Visible) then
        local c = vp:Clone(); c.AnchorPoint = Vector2.new(0.5, 0.5); c.Position = UDim2.fromScale(0.5, 0.5)
        c.Size = UDim2.fromScale(0.9, 0.9); c.ZIndex = dragGhost.ZIndex + 1; c.Parent = dragGhost
        dragGhost.Text = ""
    else   -- EUI5-FIX3: no model in the source cell (worn / hand / hotbar) → same resolver as the Bag cell
        local idCell = (p.kind == "worn" and p.cell) or (p.kind == "hand" and panel:FindFirstChild("Worn_" .. (string.match(p.ref, "^slot:(%w+)$") or ""), true)) or nil
        local gv = attachItemIcon(dragGhost, srcKey, idCell and idCell:GetAttribute("ItemId") or nil)
        if gv then
            gv.AnchorPoint = Vector2.new(0.5, 0.5); gv.Position = UDim2.fromScale(0.5, 0.5)
            gv.Size = UDim2.fromScale(0.9, 0.9); gv.ZIndex = dragGhost.ZIndex + 1
            dragGhost.Text = ""
        end
    end
    dragSink.Visible = true; dragGhost.Visible = true; dragGhost.Position = UDim2.fromOffset(x, y)
    content.ScrollingEnabled = false   -- §E rule 1
    hideTooltip(); hideDetail(); if equipPane then equipPane:CloseDropdown() end
    paintTargets()
end
local function dragMove(x, y)
    if not eDrag then return end
    dragGhost.Position = UDim2.fromOffset(x, y)
    if not eDrag.moved and eDrag.sx then   -- EUI5-FIX3: real movement past the threshold makes this a drag, not a click
        local lim = eDrag.input and DRAG.MOVE_PX_TOUCH or DRAG.MOVE_PX_MOUSE
        local dx, dy = x - eDrag.sx, y - eDrag.sy
        if dx*dx+dy*dy > lim*lim then eDrag.moved = true end
    end
    local t = targetAt(x, y)
    if t ~= eDrag.hover then
        local old = eDrag.hover
        if old and old.mark then old.mark.DragTargetStroke.Thickness = 2 end
        if t and t.mark then t.mark.DragTargetStroke.Thickness = 4 end
        eDrag.hover = t
    end
end
local function hotbarOp()   -- EUI-5b: HotbarController's instant hotbar change (with rollback)
    local hud = player.PlayerGui:FindFirstChild("HotbarUI")
    local b = hud and hud:FindFirstChild("EUI5_HotbarOp")
    return (b and b:IsA("BindableEvent")) and b or nil
end
local function dragDrop(x, y, cancel)
    local d = eDrag
    if not d then return end
    local t = (not cancel) and targetAt(x, y) or nil
    clearTargets()
    eDrag = nil
    if d.lift then d.lift:Destroy() end
    dragSink.Visible = false; dragGhost.Visible = false
    content.ScrollingEnabled = true
    eSuppressClick = os.clock() + 0.3   -- the release after a drag never opens a dropdown
    if not t then return end   -- outside window and hotbar = silent cancel
    local ok, r = pcall(EquipRules.DropAllowed, d.ref, d.kind, t.name, dropState())   -- fresh state at drop time
    if not ok or type(r) ~= "table" then return end
    local op = (r.enabled and (r.remote == "RequestHotbarPlace" or r.remote == "RequestHotbarClear")) and hotbarOp() or nil
    if op then   -- EUI-5b: the hotbar slot changes at once; HotbarController rolls it back if the server refuses
        local a = r.args or {}
        if r.remote == "RequestHotbarPlace" then op:Fire("place", a[1], a[2]) else op:Fire("clear", a[1]) end
    elseif r.enabled and type(r.remote) == "string" then
        task.spawn(function()
            local rem = Remotes.get(r.remote)
            if rem then rem:FireServer(table.unpack(r.args or {})) end
        end)
    elseif r.reason and equipPane then
        equipPane:ShowMessage(r.reason, "bad")   -- refused: strip text, no remote, item stays in its cell
    end
end
local function touchPt(inp)   -- EUI-5b: InputObject.Position has no top inset; the engine works in GetMouseLocation space
    return Vector2.new(inp.Position.X, inp.Position.Y) + game:GetService("GuiService"):GetGuiInset()
end
pressBegin = function(ref, kind, cell, inp, click)   -- mouse + touch (EUI-5b); true = the new engine owns this press; click = EUI5-FIX3
    local touch = inp.UserInputType == Enum.UserInputType.Touch
    if inp.UserInputType ~= Enum.UserInputType.MouseButton1 and not touch then return false end
    if not (EquipRules and EquipRules.DropAllowed) then return false end
    if equipPane and equipPane.ConfirmOpen and equipPane:ConfirmOpen() then return true end
    if eDrag or (touch and ePress) then return true end   -- §E rule 4: one pointer
    eTok += 1
    local tok = eTok
    local m = touchPt(inp)   -- EUI5-FIX3: the press's own point; GetMouseLocation() can still be the old spot and read as movement
    ePress = { ref = ref, kind = kind, cell = cell, sx = m.X, sy = m.Y, tok = tok, input = touch and inp or nil, click = click }
    task.delay(DRAG.HOLD_MS / 1000, function()   -- §E: held ≥ 350 ms without moving past the move threshold → lift
        if ePress and ePress.tok == tok then
            local p = touch and touchPt(inp) or UIS:GetMouseLocation()
            dragStart(p.X, p.Y)
        end
    end)
    return true
end

-- ===== global drag/longpress resolver =====
UIS.InputChanged:Connect(function(inp)
    if inp.UserInputType~=Enum.UserInputType.MouseMovement and inp.UserInputType~=Enum.UserInputType.Touch then return end
    if inp.UserInputType==Enum.UserInputType.MouseMovement and (ePress or eDrag) then   -- EUI-5a: moved > 8 px = lift (§E mouse)
        local m = UIS:GetMouseLocation()
        if ePress and not ePress.input then
            local dx, dy = m.X-ePress.sx, m.Y-ePress.sy
            if dx*dx+dy*dy > DRAG.MOVE_PX_MOUSE*DRAG.MOVE_PX_MOUSE then dragStart(m.X, m.Y) end
        end
        if eDrag and not eDrag.input then dragMove(m.X, m.Y) end
        return
    end
    if inp.UserInputType==Enum.UserInputType.Touch and (ePress or eDrag) then   -- EUI-5b, §E touch: > 10 px before the hold = scroll; one pointer
        if ePress and ePress.input == inp then
            local m = touchPt(inp)
            local dx, dy = m.X-ePress.sx, m.Y-ePress.sy
            if dx*dx+dy*dy > DRAG.MOVE_PX_TOUCH*DRAG.MOVE_PX_TOUCH then ePress = nil end   -- the Bag scrolls; this press never lifts
        elseif eDrag and eDrag.input == inp then
            local m = touchPt(inp); dragMove(m.X, m.Y)
        end
        return
    end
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
    if inp.UserInputType==Enum.UserInputType.MouseButton1 then   -- EUI-5a: drop
        if ePress and not ePress.input then ePress = nil end
        if eDrag and not eDrag.input then
            local m = UIS:GetMouseLocation()
            local d = eDrag
            if d.moved then dragDrop(m.X, m.Y, false)
            else   -- EUI5-FIX3: lifted by the hold timer but never moved past the threshold = a click, however long the hold
                dragDrop(m.X, m.Y, true)
                if d.click then eSuppressClick = os.clock() + 0.3; d.click()
                elseif d.kind == "worn" and equipPane and equipPane.OnWornTap then
                    eSuppressClick = 0; equipPane.OnWornTap(string.match(d.ref, "^slot:(%w+)$"), d.cell); eSuppressClick = os.clock() + 0.3
                end
            end
        end
    end
    if inp.UserInputType==Enum.UserInputType.Touch then   -- EUI-5b: touch drop, only the finger that started it
        if ePress and ePress.input == inp then ePress = nil end
        if eDrag and eDrag.input == inp then
            local m, d = touchPt(inp), eDrag
            if d.moved then dragDrop(m.X, m.Y, false)
            else   -- EUI5-FIX6: a still finger lifted by the hold timer is a tap (same rule as the mouse, EUI5-FIX3)
                dragDrop(m.X, m.Y, true)
                if d.click then eSuppressClick = os.clock() + 0.3; d.click()
                elseif d.kind == "worn" and equipPane and equipPane.OnWornTap then
                    eSuppressClick = 0; equipPane.OnWornTap(string.match(d.ref, "^slot:(%w+)$"), d.cell); eSuppressClick = os.clock() + 0.3
                end
            end
        end
    end
end)
GuiService.MenuOpened:Connect(function()   -- EUI5-FIX5: the Roblox menu opening cancels a live drag (same cancel path; Esc is no longer a drag key)
    if eDrag then dragDrop(0, 0, true) end
end)
local function syncWindowDrag()   -- EUI-5b: while the window is open, HotbarController hands HUD presses to this engine
    local hud = player.PlayerGui:FindFirstChild("HotbarUI")
    if hud then hud:SetAttribute("EUI5_WindowDrag", panel.Visible) end
end
panel:GetPropertyChangedSignal("Visible"):Connect(function()   -- window closed mid-drag = cancel
    syncWindowDrag()
    if not panel.Visible then ePress = nil; if eDrag then dragDrop(0, 0, true) end end
end)
task.spawn(function()   -- EUI-5b: HUD sources (hotbar Slot1..5, HandMain, HandOff) while the window is open
    local hud = player:WaitForChild("PlayerGui"):WaitForChild("HotbarUI", 10)
    local ev = hud and hud:WaitForChild("EUI5_HudPress", 10)
    if not (ev and ev:IsA("BindableEvent")) then warn("[InventoryController] EUI5_HudPress missing - HUD drag with the window open is off"); return end
    syncWindowDrag()
    ev.Event:Connect(function(ref, kind, g, inp)
        if panel.Visible and type(ref) == "string" and typeof(g) == "Instance" and typeof(inp) == "Instance" then pressBegin(ref, kind, g, inp) end
    end)
end)
if equipPane then   -- EUI-5a: worn cells are drag sources too (addendum §1.2); the Tap button keeps its click → dropdown
    for _, slot in ipairs({ "MainHand", "OffHand", "Accessory1", "Accessory2" }) do
        local c = panel:FindFirstChild("Worn_" .. slot, true)
        local tap = c and c:FindFirstChild("Tap")
        if tap then tap.InputBegan:Connect(function(inp)
            if c:GetAttribute("Ref") then pressBegin("slot:" .. slot, "worn", c, inp) end
        end) end
    end
    local wornTap = equipPane.OnWornTap
    equipPane.OnWornTap = function(slot, cell) if os.clock() >= eSuppressClick and wornTap then wornTap(slot, cell) end end
end

-- ===== events =====
local function openPanel() panel.Visible=true; refreshArchCount(); renderContent() end
local function closePanel() panel.Visible=false; hideTooltip(); hideDetail(); if equipPane then equipPane:CloseDropdown(); if equipPane.CloseConfirm then equipPane:CloseConfirm() end end end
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
-- TAG-6-FIX5 A: the bag panel is a modal window (no walking, no damage while open)
do
    local mlM = RS:FindFirstChild("Modules") and RS.Modules:FindFirstChild("ModalLock")
    local ok, ModalLock = pcall(function() return mlM and require(mlM) end)
    if ok and ModalLock then ModalLock.watch("Inventory", panel, closePanel) end
    if ok and ModalLock and equipPane and equipPane.Confirm then ModalLock.watch("DiscardConfirm", equipPane.Confirm, function() equipPane:CloseConfirm() end) end   -- EUI-4c: stacked on the Inventory, closes the swap gate
end
-- EUI4B-FIX1: Roblox's Self View window (CoreGui, top-left, voice/camera on) sits over Worn_MainHand on phones and eats taps; hide it while the bag is open, restore on close
do
    local StarterGui = game:GetService("StarterGui")
    local selfViewWas = nil
    panel:GetPropertyChangedSignal("Visible"):Connect(function()
        if panel.Visible then
            if selfViewWas == nil then
                local okGet, was = pcall(function() return StarterGui:GetCoreGuiEnabled(Enum.CoreGuiType.SelfView) end)
                selfViewWas = okGet and was or false
            end
            pcall(function() StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.SelfView, false) end)
        elseif selfViewWas ~= nil then
            local restore = selfViewWas
            selfViewWas = nil
            if restore then pcall(function() StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.SelfView, true) end) end
        end
    end)
end

PPS.PromptTriggered:Connect(function(prompt)
    if prompt.Name~="PlacePrompt" or not selectedGrade then return end
    local pad=prompt.Parent; local slotId=pad and pad:GetAttribute("SlotId")
    if slotId then RequestPlaceRoom:FireServer(slotId, selectedGrade); exitPlacement() end
end)

SyncInventory.OnClientEvent:Connect(function(t) if type(t)=="table" then mats=t
    if panel.Visible and currentTab~="rooms" then renderContent() end
    if currentKey and currentKey:match("^material:") then refreshPopup() end
end end)
task.spawn(function() local r = Remotes.get("RequestInventorySync", 15); if r then r:FireServer() end end) -- DL-5d: ask for the inventory snapshot now that the handler above is connected
SyncRoomItems.OnClientEvent:Connect(function(t)
    if type(t)=="table" then roomItems=t
        if panel.Visible and currentTab=="rooms" then renderContent() end   -- other tabs: header counts are per tab, rooms only change here
        if selectedGrade and (roomItems[selectedGrade] or 0)<=0 then exitPlacement() end
        if currentKey and currentKey:match("^room:") then refreshPopup() end
    end
end)
-- 🧰 ไอเทมร้าน (ShopService.PushSync: Items / Bags) · BAG-V3: header counts come from BagCategories.Usage on the synced copies
SyncShop.OnClientEvent:Connect(function(t)
    if type(t) ~= "table" or t.Items == nil then return end
    shopItems = t.Items
    if panel.Visible and currentTab ~= "rooms" then renderContent() end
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
setTab(BagCategories.DEFAULT)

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
