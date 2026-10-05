local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local PPS = game:GetService("ProximityPromptService")
local UIS = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")   -- ใช้หา GUI inset ตอนเทียบพิกัดเมาส์กับ AbsolutePosition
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
local BlueprintDefsM = waitFor(Modules, "BlueprintDefs")   -- 📜 ชื่อใบ Blueprint (ไม่มีก็ยังเปิดกระเป๋าได้)
if not (RemotesM and MaterialDefsM and RoomDefsM and RoomModelDefsM and RoomIconM
    and NumberFormatM and ShopDefsM) then
    warn("[InventoryController] โมดูลที่จำเป็นไม่ครบ — หยุดทำงาน (กระเป๋าจะไม่เปิด)")
    return
end

-- 📮 remote ทุกตัวผ่านตัวห่อกลาง — timeout+warn อยู่ใน Modules.Remotes จุดเดียว
local Remotes = require(RemotesM)
local shopItems = {}   -- ไอเทมจากร้าน (tab Items)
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
local SyncCraftBook = Remotes.get("SyncCraftBook")   -- 📜 ใบ Blueprint (M4) — ไม่บังคับ
if not SyncCraftBook then warn("[InventoryController] ไม่พบ SyncCraftBook — ใบ Blueprint จะไม่แสดง") end
local RequestUseBlueprint = Remotes.get("RequestUseBlueprint")   -- 📜 ปุ่ม Use ของใบ (M4 4b-2) — ไม่บังคับ: ไม่มี = ไม่โชว์ปุ่ม
local MaterialDefs = require(MaterialDefsM)
local RoomDefs = require(RoomDefsM)
local RoomModelDefs = require(RoomModelDefsM)
local RoomIconBuilder = require(RoomIconM)
local NumberFormat = require(NumberFormatM)
local ShopDefs = require(ShopDefsM)
local UILifecycle = UILifeM and require(UILifeM)
local BlueprintDefs = BlueprintDefsM and require(BlueprintDefsM)
local RecipeDefs = nil   -- ♻️ M7: preview/ตัดสินปุ่ม Recycle — ไม่บังคับ (ไม่มีหรือ require พัง = nil · ปุ่มยังเปิดได้แต่ไม่โชว์ ~k)
do local m = Modules:FindFirstChild("RecipeDefs"); if m then local ok, r = pcall(require, m); if ok and type(r) == "table" then RecipeDefs = r end end end

local player = Players.LocalPlayer
local gui = script.Parent
-- สะพานไป HotbarController (ลากจากกระเป๋ามาลงช่อง) — ไม่มีก็ยังเปิดกระเป๋าได้ แค่ลากไม่ได้
local invDragBegin = waitFor(waitFor(waitFor(player, "PlayerGui"), "HotbarUI"), "InvDragBegin")
if not invDragBegin then
    warn("[InventoryController] ไม่พบ InvDragBegin — ลากไอเทมจากกระเป๋าลง hotbar จะใช้ไม่ได้")
end

local mats, roomItems = {}, {}
local blueprints = {}   -- 📜 bpId → จำนวนใบ (SyncCraftBook.blueprints)
local currentTab = "materials"
local selectedGrade = nil
local enabledPrompts = {}
local renderContent

local COL = {
    bg = Color3.fromRGB(28,30,38), card = Color3.fromRGB(40,43,53), cardHover = Color3.fromRGB(52,56,70),
    tabOn = Color3.fromRGB(70,130,210), tabOff = Color3.fromRGB(52,56,68), green = Color3.fromRGB(70,170,90),
}
local ICON = {
    ["material:Wood"]="🪵", ["material:Stone"]="🪨", ["material:Iron"]="🔩",
}
local function iconFor(key) if ICON[key] then return ICON[key] elseif key:match("^room:") then return "🏠" elseif key:match("^blueprint:") then return "📜" elseif key:match("^shop:") then return "🧰" else return "📦" end end

local function detailFor(key)
    local cat, id = key:match("^(%a+):(.+)$")
    if cat=="material" then
        local d=MaterialDefs.Get(id); if not d then return end
        return { title=d.name, color=d.color, lines={ "Material for crafting rooms", "Owned: "..(mats[id] or 0).." pcs" } }
    elseif cat=="shop" then
        local d = ShopDefs.Get(id); if not d then return end
        -- 🏷️ บอกตาม tag — passive (ใส่มือซ้ายได้) / active (ต้องถือมือขวากดใช้)
        local tagLines = {}
        if ShopDefs.HasTag(d, ShopDefs.PASSIVE) then tagLines[#tagLines+1] = "🔵 Passive — works in main hand or off-hand" end
        if ShopDefs.HasTag(d, ShopDefs.ACTIVE)  then tagLines[#tagLines+1] = "🟠 Active — click to use (main hand only)" end
        return { title=d.name, color=d.color, lines={ d.desc or "", table.concat(tagLines, "\n"), "Owned: "..(shopItems[id] or 0) } }
    elseif cat=="room" then
        local gradeStr, modelId = id:match("^(%d+)_(.+)$")
        local g = gradeStr and tonumber(gradeStr)
        local d = g and RoomDefs.Get(g); if not d then return end
        local mdef = RoomModelDefs.Get(modelId)
        local themeLine = mdef and (mdef.theme.." • "..mdef.roomType) or "?"
        return { title=d.name, color=d.color, room=g, lines={ themeLine, "Income +$"..NumberFormat.Abbreviate(d.income).."/s", "Value $"..NumberFormat.Abbreviate(d.price), "Owned: "..(roomItems[id] or 0).." rooms" } }
    elseif cat=="blueprint" then
        -- 📜 ใบ Blueprint (M4): ข้อมูลจาก BlueprintDefs.ById (id/zone/name) · ไม่มีโมดูลหรือ id ไม่รู้จัก = nil เหมือน branch อื่น
        local d = BlueprintDefs and BlueprintDefs.ById and BlueprintDefs.ById[id]; if not d then return end
        return { title=d.name, color=Color3.fromRGB(70,110,170), lines={ "Use to learn the "..d.zone.." Zone room recipe (consumed on use)", "Owned: "..(tonumber(blueprints[id]) or 0).." pcs" } }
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
panel.Size=UDim2.fromOffset(380,470); panel.BackgroundColor3=COL.bg; panel.BorderSizePixel=0; panel.Visible=false; panel.Parent=gui
do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,16); c.Parent=panel
   local st=Instance.new("UIStroke"); st.Color=Color3.fromRGB(70,75,90); st.Thickness=1.5; st.Parent=panel
   local p=Instance.new("UIPadding"); p.PaddingTop=UDim.new(0,14); p.PaddingBottom=UDim.new(0,12); p.PaddingLeft=UDim.new(0,14); p.PaddingRight=UDim.new(0,14); p.Parent=panel end

local header = Instance.new("TextLabel")
header.Name="Header"; header.Size=UDim2.new(1,-36,0,28); header.BackgroundTransparency=1; header.Font=Enum.Font.GothamBold
header.TextScaled=true; header.TextColor3=Color3.fromRGB(255,225,130); header.TextXAlignment=Enum.TextXAlignment.Left; header.Text="🎒 Inventory"; header.Parent=panel
do local cc=Instance.new("UITextSizeConstraint"); cc.MaxTextSize=20; cc.Parent=header end

local closeBtn = Instance.new("TextButton")
closeBtn.Name="Close"; closeBtn.AnchorPoint=Vector2.new(1,0); closeBtn.Position=UDim2.new(1,0,0,0); closeBtn.Size=UDim2.fromOffset(28,28)
closeBtn.Font=Enum.Font.GothamBold; closeBtn.Text="X"; closeBtn.TextScaled=true; closeBtn.TextColor3=Color3.new(1,1,1)
closeBtn.BackgroundColor3=Color3.fromRGB(180,60,60); closeBtn.BorderSizePixel=0; closeBtn.Parent=panel
do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,8); c.Parent=closeBtn end

local tabBar = Instance.new("Frame")
tabBar.Name="TabBar"; tabBar.Position=UDim2.fromOffset(0,36); tabBar.Size=UDim2.new(1,0,0,38); tabBar.BackgroundTransparency=1; tabBar.Parent=panel
do local l=Instance.new("UIListLayout"); l.FillDirection=Enum.FillDirection.Horizontal; l.Padding=UDim.new(0,6); l.SortOrder=Enum.SortOrder.LayoutOrder; l.Parent=tabBar end   -- default เป็น Name จะเรียงผิด (Tab_items มาก่อน Tab_materials)

local tabs = {}
local tabOrder = { {id="materials", txt="Materials"}, {id="rooms", txt="Rooms"}, {id="items", txt="Items"} }
local function setTab(id)
    currentTab=id
    for tid, btn in pairs(tabs) do btn.BackgroundColor3 = (tid==id) and COL.tabOn or COL.tabOff end
    renderContent()
end

-- ===== Studio test hook =====
if game:GetService("RunService"):IsStudio() then
    panel:GetAttributeChangedSignal("__TestSetTab"):Connect(function()
        local id = panel:GetAttribute("__TestSetTab")
        if id then setTab(id) end
    end)
end
for i, t in ipairs(tabOrder) do
    local b=Instance.new("TextButton")
    b.Name="Tab_"..t.id; b.Size=UDim2.new(0.333,-4,1,0); b.BackgroundColor3=COL.tabOff; b.Font=Enum.Font.GothamBold
    b.TextScaled=true; b.TextColor3=Color3.new(1,1,1); b.Text=t.txt; b.BorderSizePixel=0; b.LayoutOrder=i; b.Parent=tabBar
    do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,8); c.Parent=b
       local cc=Instance.new("UITextSizeConstraint"); cc.MaxTextSize=14; cc.Parent=b end
    b.MouseButton1Click:Connect(function() setTab(t.id) end)
    tabs[t.id]=b
end

local content = Instance.new("ScrollingFrame")
content.Name="Content"; content.Position=UDim2.fromOffset(0,80); content.Size=UDim2.new(1,0,1,-104); content.BackgroundTransparency=1
content.BorderSizePixel=0; content.ScrollBarThickness=4; content.CanvasSize=UDim2.new(); content.AutomaticCanvasSize=Enum.AutomaticSize.Y; content.Parent=panel
do local g=Instance.new("UIGridLayout"); g.CellSize=UDim2.fromOffset(104,118); g.CellPadding=UDim2.fromOffset(8,10); g.SortOrder=Enum.SortOrder.LayoutOrder; g.Parent=content
   local p=Instance.new("UIPadding"); p.PaddingTop=UDim.new(0,2); p.PaddingLeft=UDim.new(0,2); p.Parent=content end

local footer = Instance.new("TextLabel")
footer.Name="Footer"; footer.AnchorPoint=Vector2.new(0.5,1); footer.Position=UDim2.new(0.5,0,1,0); footer.Size=UDim2.new(1,0,0,18)
footer.BackgroundTransparency=1; footer.Font=Enum.Font.Gotham; footer.TextScaled=true; footer.TextColor3=Color3.fromRGB(150,155,170); footer.Text=""; footer.Parent=panel
do local cc=Instance.new("UITextSizeConstraint"); cc.MaxTextSize=12; cc.Parent=footer end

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
local bUse     = mkBtn("Use",     0, COL.green,                  "Use")   -- 📜 ใบ Blueprint เท่านั้น (M4 4b-2)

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
    bUse.Visible=(cat=="blueprint" and RequestUseBlueprint~=nil)
    -- ต้องเช็ค d ก่อนใช้: เดิม detailFor คืน nil → Visible ถูก assign เป็น nil → error และ modal ไม่เปิดทั้งอัน
    -- ♻️ M7: ปุ่มเห็นทุกห้อง · เทา = ไม่ยิง (fail-closed) · ไม่แตะ bDiscard (StandardRoom ทิ้งได้)
    local rBlocked, rK = true, nil
    if cat=="room" then rBlocked, rK = recycleCheck(key:match("^room:(.+)$")) end
    recycleBlocked = rBlocked
    bRecycle.Visible=(cat=="room")
    if cat=="room" then
        if rBlocked then bRecycle.Text="Recycle ไม่ได้"; bRecycle.BackgroundColor3=Color3.fromRGB(90,90,90)
        else modLines.Text = modLines.Text.."\nRecycle: "..(rK and ("ได้คืน ~"..rK.." ชิ้น · ") or "").."ไม่คืน Core/เงิน" end
    end
    bDiscard.Visible=true
    backdrop.Visible=true; modal.Visible=true
end
local function refreshModal()
    if not modalOpen or not currentKey then return end
    local cat, id = currentKey:match("^(%a+):(.+)$")
    local count = if cat=="material" then (mats[id] or 0) elseif cat=="blueprint" then (tonumber(blueprints[id]) or 0) else (roomItems[id] or 0)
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
bUse.MouseButton1Click:Connect(function()   -- 📜 เรียนสูตรจากใบ · server ตรวจ/หักเอง แล้ว SyncCraftBook มารีเฟรช modal
    local id=currentKey and currentKey:match("^blueprint:(.+)$"); if id and RequestUseBlueprint then RequestUseBlueprint:FireServer(id) end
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
    local gradeStr, modelId = itemKey:match("^(%d+)_(.+)$")
    local def = gradeStr and RoomDefs.Get(tonumber(gradeStr))
    local mdef = modelId and RoomModelDefs.Get(modelId)
    local dispName = def and (mdef and (def.name.." "..mdef.roomType) or def.name) or "Room"
    bannerLbl.Text=string.format("🏗️ Placing: %s — go to an empty slot and press E", dispName)
    banner.Visible=true
end

-- ===== cell =====
local press, dragging, lpToken = nil, false, 0
local function makeCell(order, key, color, name, count)
    local cell = Instance.new("TextButton")
    cell.Name="Cell_"..key; cell.LayoutOrder=order; cell.BackgroundColor3=COL.card; cell.AutoButtonColor=false; cell.Text=""; cell.BorderSizePixel=0; cell.Parent=content
    local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,10); c.Parent=cell
    local icon=Instance.new("Frame"); icon.AnchorPoint=Vector2.new(0.5,0); icon.Position=UDim2.new(0.5,0,0,8); icon.Size=UDim2.fromOffset(64,64); icon.BackgroundColor3=color; icon.BorderSizePixel=0; icon.Parent=cell
    do local cc=Instance.new("UICorner"); cc.CornerRadius=UDim.new(0,12); cc.Parent=icon
       local st=Instance.new("UIStroke"); st.Color=Color3.fromRGB(255,255,255); st.Transparency=0.75; st.Thickness=1; st.Parent=icon end
    local emoji=Instance.new("TextLabel"); emoji.Size=UDim2.fromScale(1,1); emoji.BackgroundTransparency=1; emoji.Font=Enum.Font.GothamBold; emoji.TextScaled=true; emoji.Text=iconFor(key); emoji.TextColor3=Color3.new(1,1,1); emoji.Parent=icon
    do local cc=Instance.new("UITextSizeConstraint"); cc.MaxTextSize=34; cc.Parent=emoji end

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
    local nameLbl=Instance.new("TextLabel"); nameLbl.AnchorPoint=Vector2.new(0.5,0); nameLbl.Position=UDim2.new(0.5,0,0,76); nameLbl.Size=UDim2.new(1,-6,0,32); nameLbl.BackgroundTransparency=1
    nameLbl.Font=Enum.Font.GothamMedium; nameLbl.TextSize=12; nameLbl.TextWrapped=true; nameLbl.TextColor3=Color3.new(1,1,1); nameLbl.Text=name; nameLbl.Parent=cell
    if count~=nil then
        local badge=Instance.new("TextLabel"); badge.AnchorPoint=Vector2.new(1,0); badge.Position=UDim2.new(1,-6,0,6); badge.Size=UDim2.fromOffset(30,18); badge.BackgroundColor3=Color3.fromRGB(20,22,28)
        badge.Font=Enum.Font.GothamBold; badge.TextSize=12; badge.TextColor3=Color3.fromRGB(120,220,150); badge.Text="x"..count; badge.Parent=cell
        local cc=Instance.new("UICorner"); cc.CornerRadius=UDim.new(0,6); cc.Parent=badge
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
    -- คลิก = เปิด modal (พร้อมซ่อน tooltip)
    -- 🐛 2026-09-18: เดิมมี `if not dragging then` คร่อมอยู่ — เมาส์ขยับเกิน 8 px ระหว่างกด/ปล่อย → dragging=true (บรรทัด :429-437)
    --    → คลิกหายเงียบๆ ไม่มี error ไม่มี feedback (อาการที่รินเจอ: "กด cell แล้ว Modal.Visible ยัง false")
    --    การ์ดกันไม่จำเป็นเลย: MouseButton1Click ยิงเฉพาะตอนกดลง+ปล่อย "บนช่องเดิม" ถ้าลากไปปล่อยที่ hotbar มันไม่ยิงอยู่แล้ว
    cell.MouseButton1Click:Connect(function()
        hideTooltip(); showModal(key)
    end)
    return cell
end
local function clearContent() for _, ch in ipairs(content:GetChildren()) do if ch:IsA("TextButton") or (ch:IsA("Frame") and ch.Name=="Empty") then ch:Destroy() end end end

function renderContent()
    clearContent()
    if currentTab=="materials" then
        footer.Text="Click/tap an item for details • drag to hotbar"
        local any=false
        for i, def in ipairs(MaterialDefs.List) do
            local c = mats[def.id] or 0
            if c > 0 then any=true; makeCell(i, "material:"..def.id, def.color, def.name, c) end
        end
        -- 📜 ใบ Blueprint (M4) ต่อท้ายวัตถุดิบ · 0 ใบ = ไม่โชว์ · bpId ที่ไม่อยู่ใน BlueprintDefs = ข้าม
        if BlueprintDefs then
            for i, bp in ipairs(BlueprintDefs.List) do
                local c = tonumber(blueprints[bp.id]) or 0
                if c > 0 then any=true; makeCell(1000+i, "blueprint:"..bp.id, Color3.fromRGB(70,110,170), bp.name, c) end
            end
        end
        if not any then
            local holder=Instance.new("Frame"); holder.Name="Empty"; holder.LayoutOrder=1; holder.Size=UDim2.fromOffset(320,60); holder.BackgroundTransparency=1; holder.Parent=content
            local lbl=Instance.new("TextLabel"); lbl.Size=UDim2.fromScale(1,1); lbl.BackgroundTransparency=1; lbl.Font=Enum.Font.Gotham; lbl.TextSize=14
            lbl.TextColor3=Color3.fromRGB(160,165,180); lbl.Text="No materials yet (gather at resource nodes)"; lbl.TextWrapped=true; lbl.Parent=holder
        end
    elseif currentTab=="items" then
        footer.Text="Items bought from the Shop • drag to hotbar"
        local any=false
        for order, def in ipairs(ShopDefs.List) do
            local c = shopItems[def.id] or 0
            if c > 0 then any=true; makeCell(order, "shop:"..def.id, def.color, def.name, c) end
        end
        if not any then
            local holder=Instance.new("Frame"); holder.Name="Empty"; holder.LayoutOrder=1; holder.Size=UDim2.fromOffset(320,60); holder.BackgroundTransparency=1; holder.Parent=content
            local lbl=Instance.new("TextLabel"); lbl.Size=UDim2.fromScale(1,1); lbl.BackgroundTransparency=1; lbl.Font=Enum.Font.Gotham; lbl.TextSize=14
            lbl.TextColor3=Color3.fromRGB(160,165,180); lbl.Text="No items yet (buy them at the Shop)"; lbl.TextWrapped=true; lbl.Parent=holder
        end
    else
        footer.Text="Click/tap a room for details and placement"
        local any=false
        for itemKey, count in pairs(roomItems) do
            if count and count > 0 then
                local gradeStr, modelId = itemKey:match("^(%d+)_(.+)$")
                local g = gradeStr and tonumber(gradeStr)
                local def = g and RoomDefs.Get(g)
                if def then
                    any=true
                    local mdef = RoomModelDefs.Get(modelId)
                    local dispName = mdef and (def.name.." "..mdef.roomType) or def.name
                    makeCell(g, "room:"..itemKey, def.color, dispName, count)
                end
            end
        end
        if not any then
            local holder=Instance.new("Frame"); holder.Name="Empty"; holder.LayoutOrder=1; holder.Size=UDim2.fromOffset(320,60); holder.BackgroundTransparency=1; holder.Parent=content
            local lbl=Instance.new("TextLabel"); lbl.Size=UDim2.fromScale(1,1); lbl.BackgroundTransparency=1; lbl.Font=Enum.Font.Gotham; lbl.TextSize=14
            lbl.TextColor3=Color3.fromRGB(160,165,180); lbl.Text="No room items yet (roll at pedestal / craft at table)"; lbl.TextWrapped=true; lbl.Parent=holder
        end
    end
end

-- ===== global drag/longpress resolver =====
UIS.InputChanged:Connect(function(inp)
    if inp.UserInputType~=Enum.UserInputType.MouseMovement and inp.UserInputType~=Enum.UserInputType.Touch then return end
    if press and not dragging then
        local dx,dy = inp.Position.X-press.sx, inp.Position.Y-press.sy
        if dx*dx+dy*dy > 64 then
            dragging=true; lpToken+=1; hideDetail()
            if invDragBegin then invDragBegin:Fire(press.key) end   -- 📜 ใบลงช่อง hotbar ได้แล้ว (M4 S4: ช่องเสมือน ไม่มี Tool · กด = RequestUseBlueprint)
        end
    end
end)
UIS.InputEnded:Connect(function(inp)
    if inp.UserInputType==Enum.UserInputType.MouseButton1 or inp.UserInputType==Enum.UserInputType.Touch then
        press=nil; dragging=false; lpToken+=1
    end
end)

-- ===== events =====
toggle.MouseButton1Click:Connect(function() panel.Visible = not panel.Visible; if panel.Visible then renderContent() else hideDetail() end end)
-- ⌨️ กด B เปิด/ปิดคลัง (ข้ามถ้ากำลังพิมพ์/โต้ตอบกับ UI อื่น)
game:GetService("UserInputService").InputBegan:Connect(function(input, gp)
    if gp then return end
    if input.KeyCode == Enum.KeyCode.B then
        panel.Visible = not panel.Visible
        if panel.Visible then renderContent() else hideDetail() end
    end
end)
local function closePanel() panel.Visible=false; hideTooltip(); hideDetail() end
closeBtn.MouseButton1Click:Connect(closePanel)
cancelBtn.MouseButton1Click:Connect(exitPlacement)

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
    if panel.Visible and currentTab=="materials" then renderContent() end
    if currentKey and currentKey:match("^material:") then refreshPopup() end
end end)
SyncRoomItems.OnClientEvent:Connect(function(t)
    if type(t)=="table" then roomItems=t
        if panel.Visible and currentTab=="rooms" then renderContent() end
        if selectedGrade and (roomItems[selectedGrade] or 0)<=0 then exitPlacement() end
        if currentKey and currentKey:match("^room:") then refreshPopup() end
    end
end)
-- ♻️ M7: ผล Recycle (reqId==nil · reqId มีค่า = ผลคราฟ ไม่ใช่ของเรา) — CraftResult สร้างตอน server Init จึงรอแบบมี timeout ใน thread แยก ไม่มา = ข้าม
task.spawn(function()
    local CraftResult = Remotes.get("CraftResult", 15); if not CraftResult then return end
    CraftResult.OnClientEvent:Connect(function(res)
        if type(res) ~= "table" or res.reqId ~= nil then return end
        local msg = res.ok and "Recycle สำเร็จ" or ("Recycle ไม่สำเร็จ: "..tostring(res.code or "?"))
        footer.Text = msg
        if modalOpen and currentKey and currentKey:match("^room:") then modLines.Text = modLines.Text.."\n"..msg end
    end)
end)
-- 📜 ใบ Blueprint (M4) — ไม่มี remote ก็ยังเปิดกระเป๋าได้ แค่ไม่โชว์ใบ
if SyncCraftBook then SyncCraftBook.OnClientEvent:Connect(function(t)
    if type(t) ~= "table" or type(t.blueprints) ~= "table" then return end
    blueprints = t.blueprints
    if panel.Visible and currentTab == "materials" then renderContent() end
    if currentKey and currentKey:match("^blueprint:") then refreshPopup() end
end) end

setTab("materials")


-- ขอ sync คลังห้องตอนพร้อม (กัน push แรกตอน join หลุด → hotbar โชว์ x0)
local RequestRoomSync = Remotes.get("RequestRoomSync")
if RequestRoomSync then
    task.defer(function() RequestRoomSync:FireServer() end)
end

-- 🧰 ไอเทมจากร้าน (tab Items)
SyncShop.OnClientEvent:Connect(function(t)
    if type(t) ~= "table" or t.Items == nil then return end
    shopItems = t.Items
    if panel.Visible and currentTab == "items" then renderContent() end
end)
-- ขอ sync เองหลังต่อ handler (push ตอน join มาก่อน controller พร้อม จะหลุด)
do
    local RequestShopSync = Remotes.get("RequestShopSync")
    if RequestShopSync then
        pcall(function() RequestShopSync:FireServer() end)
    end
end
