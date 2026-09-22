local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local PPS = game:GetService("ProximityPromptService")
local UIS = game:GetService("UserInputService")
-- ⏱ WaitForChild ทุกจุดมี timeout — ของไม่มาใน 10 วิ ให้ warn แล้วหยุด ดีกว่าค้างเงียบทั้งเซสชัน
local WAIT = 10
local function waitFor(parent, name)
    local inst = parent and parent:WaitForChild(name, WAIT)
    if not inst then
        warn(("[CraftController] ไม่พบ %s ใน %s ภายใน %d วิ"):format(name, parent and parent:GetFullName() or "nil", WAIT))
    end
    return inst
end

local Modules = waitFor(RS, "Modules")
local RemotesM = waitFor(Modules, "Remotes")
local MaterialDefsM = waitFor(Modules, "MaterialDefs")
local RoomDefsM = waitFor(Modules, "RoomDefs")
local RoomCraftDefsM = waitFor(Modules, "RoomCraftDefs")
local NumberFormatM = waitFor(Modules, "NumberFormat")
local UILifeM = waitFor(Modules, "UILifecycle")   -- 🔁 ตัวช่วยปิด UI ตอนตาย/เกิดใหม่ (ไม่มีก็ยังเปิดหน้าคราฟต์ได้)
if not (RemotesM and MaterialDefsM and RoomDefsM and RoomCraftDefsM and NumberFormatM) then
    warn("[CraftController] โมดูลที่จำเป็นไม่ครบ — หยุดทำงาน (หน้าคราฟต์จะไม่เปิด)")
    return
end

-- 📮 remote ทุกตัวผ่านตัวห่อกลาง — timeout+warn อยู่ใน Modules.Remotes จุดเดียว
local Remotes = require(RemotesM)
local RequestCraft = Remotes.get("RequestCraft")
local SyncInventory = Remotes.get("SyncInventory")
local SyncRoomItems = Remotes.get("SyncRoomItems")
-- 💰 ยอดเงินสด — แบบเดียวกับ RoomManageController · ไม่บังคับ: ไม่มี remote นี้หน้าคราฟก็ยังเปิดได้ (server ยังกันเงินไม่พออยู่ดี)
local SyncData = Remotes.get("SyncData")
if not (RequestCraft and SyncInventory and SyncRoomItems) then
    warn("[CraftController] remote ที่จำเป็นไม่ครบ — หยุดทำงาน (หน้าคราฟต์จะไม่เปิด)")
    return
end
local MaterialDefs = require(MaterialDefsM)
local RoomDefs = require(RoomDefsM)
local RoomCraftDefs = require(RoomCraftDefsM)
local NumberFormat = require(NumberFormatM)
local UILifecycle = UILifeM and require(UILifeM)

local player = Players.LocalPlayer
local gui = script.Parent

local mats, roomItems = {}, {}
local currentCash = 0   -- 💰 ยอดเงินสดล่าสุดจาก SyncData — ใช้เทียบกับ RoomCraftDefs.cash
local detailGrade = nil

local COL = {
    bg = Color3.fromRGB(28,30,38), card = Color3.fromRGB(40,43,53), cardHover = Color3.fromRGB(52,56,70),
    green = Color3.fromRGB(70,170,90), gray = Color3.fromRGB(90,96,110),
}

-- แยกเงื่อนไข 2 ตัว เพื่อระบายสีได้ถูกบรรทัด (วัตถุดิบพอแต่เงินไม่พอ = แดงเฉพาะบรรทัดเงิน)
local function affordMats(recipe)
    for matId, amt in pairs(recipe.cost) do if (mats[matId] or 0) < amt then return false end end
    return true
end
local function affordCash(recipe)
    if not SyncData then return true end   -- ไม่รู้ยอดเงิน = ไม่บล็อกฝั่ง client (server เช็คซ้ำอยู่แล้ว)
    return currentCash >= (recipe.cash or 0)
end
local function affordable(recipe)
    return affordMats(recipe) and affordCash(recipe)
end
local function costStr(recipe)
    local parts={}
    for _, m in ipairs(MaterialDefs.List) do   -- เรียงตาม MaterialDefs (pairs สลับลำดับได้)
        local amt = recipe.cost[m.id]
        if amt then parts[#parts+1]=string.format("%s %d (have %d)", m.name, amt, mats[m.id] or 0) end
    end
    return table.concat(parts, ", ")
end
-- 💰 บรรทัดต้นทุนเงินสด — สูตรที่ไม่มี cash (หรือ cash = 0) คืน nil = ไม่ขึ้นบรรทัดนี้เลย
local function cashStr(recipe)
    local c = recipe.cash or 0
    if c <= 0 then return nil end
    local color = affordCash(recipe) and "#78dc96" or "#e06b6b"
    if not SyncData then
        return string.format('<font color="#c8cdd8">Money: $%s</font>', NumberFormat.Abbreviate(c))
    end
    return string.format('<font color="%s">Money: $%s (have $%s)</font>', color,
        NumberFormat.Abbreviate(c), NumberFormat.Abbreviate(currentCash))
end
-- จำนวนห้องเกรดนี้ที่มี — key จริงคือ "<grade>_<modelId>" (หลายแบบต่อเกรด) จึงต้องรวมทุก key
local function ownedOf(grade)
    local prefix, n = grade.."_", 0
    for key, c in pairs(roomItems) do if key:sub(1, #prefix)==prefix then n+=c end end
    return n
end
local function detailFor(grade)
    local recipe=RoomCraftDefs.Get(grade); local def=RoomDefs.Get(grade)
    if not recipe or not def then return end
    local ok=affordable(recipe)
    local costColor = affordMats(recipe) and "#78dc96" or "#e06b6b"
    local lines = {
        string.format("Income +$%s/s", NumberFormat.Abbreviate(def.income)),
        string.format('<font color="%s">Cost: %s</font>', costColor, costStr(recipe)),
    }
    local cash = cashStr(recipe)
    if cash then lines[#lines+1] = cash end
    lines[#lines+1] = string.format("Owned: %d", ownedOf(grade))
    return {
        title=def.name, color=def.color, grade=grade, affordable=ok,
        rich = table.concat(lines, "\n"),
    }
end

-- ===== พาเนล (สไตล์เดียวกับ InventoryUI) =====
local panel = Instance.new("Frame")
panel.Name="Panel"; panel.AnchorPoint=Vector2.new(0.5,0.5); panel.Position=UDim2.fromScale(0.5,0.5)
panel.Size=UDim2.fromOffset(380,430); panel.BackgroundColor3=COL.bg; panel.BorderSizePixel=0; panel.Visible=false; panel.Parent=gui
do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,16); c.Parent=panel
   local st=Instance.new("UIStroke"); st.Color=Color3.fromRGB(70,75,90); st.Thickness=1.5; st.Parent=panel
   local p=Instance.new("UIPadding"); p.PaddingTop=UDim.new(0,14); p.PaddingBottom=UDim.new(0,12); p.PaddingLeft=UDim.new(0,14); p.PaddingRight=UDim.new(0,14); p.Parent=panel end

local header = Instance.new("TextLabel")
header.Size=UDim2.new(1,-36,0,28); header.BackgroundTransparency=1; header.Font=Enum.Font.GothamBold
header.TextScaled=true; header.TextColor3=Color3.fromRGB(255,220,150); header.TextXAlignment=Enum.TextXAlignment.Left
header.Text="🔨 Craft Table — Rooms"; header.Parent=panel
do local cc=Instance.new("UITextSizeConstraint"); cc.MaxTextSize=20; cc.Parent=header end

local closeBtn = Instance.new("TextButton")
closeBtn.Name="Close"; closeBtn.AnchorPoint=Vector2.new(1,0); closeBtn.Position=UDim2.new(1,0,0,0); closeBtn.Size=UDim2.fromOffset(28,28)
closeBtn.Font=Enum.Font.GothamBold; closeBtn.Text="X"; closeBtn.TextScaled=true; closeBtn.TextColor3=Color3.new(1,1,1)
closeBtn.BackgroundColor3=Color3.fromRGB(180,60,60); closeBtn.BorderSizePixel=0; closeBtn.Parent=panel
do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,8); c.Parent=closeBtn end

local content = Instance.new("ScrollingFrame")
content.Name="Content"; content.Position=UDim2.fromOffset(0,40); content.Size=UDim2.new(1,0,1,-64); content.BackgroundTransparency=1
content.BorderSizePixel=0; content.ScrollBarThickness=4; content.CanvasSize=UDim2.new(); content.AutomaticCanvasSize=Enum.AutomaticSize.Y; content.Parent=panel
do local g=Instance.new("UIGridLayout"); g.CellSize=UDim2.fromOffset(104,118); g.CellPadding=UDim2.fromOffset(8,10); g.SortOrder=Enum.SortOrder.LayoutOrder; g.Parent=content
   local p=Instance.new("UIPadding"); p.PaddingTop=UDim.new(0,2); p.PaddingLeft=UDim.new(0,2); p.Parent=content end

local footer = Instance.new("TextLabel")
footer.AnchorPoint=Vector2.new(0.5,1); footer.Position=UDim2.new(0.5,0,1,0); footer.Size=UDim2.new(1,0,0,18); footer.BackgroundTransparency=1
footer.Font=Enum.Font.Gotham; footer.TextScaled=true; footer.TextColor3=Color3.fromRGB(150,155,170)
footer.Text="Hover to preview · click (or hold) a room to pin it, then craft"; footer.Parent=panel
do local cc=Instance.new("UITextSizeConstraint"); cc.MaxTextSize=12; cc.Parent=footer end

-- ===== detail popup (เลเยอร์แยก เหมือน InventoryUI) =====
local playerGui = waitFor(player, "PlayerGui")
if not playerGui then
    warn("[CraftController] ไม่พบ PlayerGui — หยุดทำงาน")
    return
end
local detailLayer = Instance.new("ScreenGui"); detailLayer.Name="CraftDetailLayer"; detailLayer.ResetOnSpawn=false; detailLayer.DisplayOrder=905; detailLayer.Parent=playerGui
local backdrop = Instance.new("TextButton"); backdrop.Size=UDim2.fromScale(1,1); backdrop.BackgroundColor3=Color3.new(0,0,0); backdrop.BackgroundTransparency=0.45; backdrop.Text=""; backdrop.AutoButtonColor=false; backdrop.Visible=false; backdrop.Parent=detailLayer
local popup = Instance.new("Frame"); popup.Name="Detail"; popup.AnchorPoint=Vector2.new(0.5,1); popup.Position=UDim2.new(0.5,0,0.84,0)
popup.Size=UDim2.fromOffset(380,112); popup.BackgroundColor3=Color3.fromRGB(34,37,47); popup.BorderSizePixel=0; popup.Visible=false; popup.Parent=detailLayer
do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,12); c.Parent=popup
   local p=Instance.new("UIPadding"); p.PaddingTop=UDim.new(0,10); p.PaddingBottom=UDim.new(0,10); p.PaddingLeft=UDim.new(0,12); p.PaddingRight=UDim.new(0,12); p.Parent=popup end
local popStroke=Instance.new("UIStroke"); popStroke.Thickness=2; popStroke.Parent=popup
local dSw=Instance.new("Frame"); dSw.Size=UDim2.fromOffset(14,14); dSw.Position=UDim2.fromOffset(0,4); dSw.BorderSizePixel=0; dSw.Parent=popup
do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,4); c.Parent=dSw end
local dTitle=Instance.new("TextLabel"); dTitle.Position=UDim2.fromOffset(20,0); dTitle.Size=UDim2.new(1,-130,0,22); dTitle.BackgroundTransparency=1
dTitle.Font=Enum.Font.GothamBold; dTitle.TextSize=17; dTitle.TextColor3=Color3.new(1,1,1); dTitle.TextXAlignment=Enum.TextXAlignment.Left; dTitle.Text=""; dTitle.Parent=popup
local dLines=Instance.new("TextLabel"); dLines.Position=UDim2.fromOffset(0,26); dLines.Size=UDim2.new(1,-96,1,-26); dLines.BackgroundTransparency=1
dLines.Font=Enum.Font.Gotham; dLines.TextSize=13; dLines.RichText=true; dLines.TextColor3=Color3.fromRGB(190,196,210)
dLines.TextXAlignment=Enum.TextXAlignment.Left; dLines.TextYAlignment=Enum.TextYAlignment.Top; dLines.TextWrapped=true; dLines.Text=""; dLines.Parent=popup
local dCraft=Instance.new("TextButton"); dCraft.AnchorPoint=Vector2.new(1,1); dCraft.Position=UDim2.new(1,0,1,0); dCraft.Size=UDim2.fromOffset(86,40)
dCraft.Font=Enum.Font.GothamBold; dCraft.TextScaled=true; dCraft.TextColor3=Color3.new(1,1,1); dCraft.BackgroundColor3=COL.green; dCraft.Text="Craft"; dCraft.BorderSizePixel=0; dCraft.Parent=popup
do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,8); c.Parent=dCraft
   local cc=Instance.new("UITextSizeConstraint"); cc.MaxTextSize=15; cc.Parent=dCraft end
-- ปุ่มปิดหน้าที่ปักด้วยเมาส์ (ปักด้วยการกดค้างบนจอสัมผัสยังปิดด้วย backdrop เหมือนเดิม)
local dClose=Instance.new("TextButton"); dClose.Name="Unpin"; dClose.AnchorPoint=Vector2.new(1,0); dClose.Position=UDim2.new(1,0,0,0); dClose.Size=UDim2.fromOffset(22,22)
dClose.Font=Enum.Font.GothamBold; dClose.Text="X"; dClose.TextSize=13; dClose.TextColor3=Color3.new(1,1,1); dClose.BackgroundColor3=Color3.fromRGB(180,60,60); dClose.BorderSizePixel=0; dClose.Visible=false; dClose.Parent=popup
do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,6); c.Parent=dClose end

-- pinByMouse: ปักด้วยคลิกเมาส์ → ไม่มี backdrop (ให้คลิกช่องอื่นเพื่อสลับได้) + มีปุ่ม X · ปักด้วยกดค้าง (touch) = backdrop เหมือนเดิม
local detailPinned, pinByMouse, hideTok = false, false, 0
local hoverGrade, overPopup = nil, false
local function hideDetail() popup.Visible=false; backdrop.Visible=false; dClose.Visible=false; detailPinned=false; pinByMouse=false; detailGrade=nil end
local function scheduleHide() hideTok+=1; local t=hideTok; task.delay(0.12, function() if hideTok==t and not detailPinned and not hoverGrade and not overPopup then hideDetail() end end) end
local function showDetail(grade, pinned, byMouse)
    local d=detailFor(grade); if not d then return end
    detailGrade=grade; detailPinned = pinned and true or false; pinByMouse = detailPinned and byMouse and true or false
    dSw.BackgroundColor3=d.color; popStroke.Color=d.color
    dTitle.Text="🏠  "..d.title
    dLines.Text=d.rich
    if d.affordable then dCraft.BackgroundColor3=COL.green; dCraft.AutoButtonColor=true; dCraft.Active=true
    else dCraft.BackgroundColor3=COL.gray; dCraft.AutoButtonColor=false; dCraft.Active=false end
    backdrop.Visible=detailPinned and not pinByMouse; dClose.Visible=pinByMouse; popup.Visible=true
end
popup.MouseEnter:Connect(function() overPopup=true; hideTok+=1 end)
popup.MouseLeave:Connect(function() overPopup=false; if not detailPinned then scheduleHide() end end)
backdrop.MouseButton1Click:Connect(hideDetail)
dClose.MouseButton1Click:Connect(hideDetail)
dCraft.MouseButton1Click:Connect(function()
    if detailGrade and dCraft.Active then RequestCraft:FireServer(detailGrade) end
end)

-- ===== cell (เหมือน InventoryUI) =====
local press, lpToken = nil, 0
local function makeCell(order, grade)
    local def=RoomDefs.Get(grade)
    local cell=Instance.new("TextButton")
    cell.Name="Craft_"..grade; cell.LayoutOrder=order; cell.BackgroundColor3=COL.card; cell.AutoButtonColor=false; cell.Text=""; cell.BorderSizePixel=0; cell.Parent=content
    local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,10); c.Parent=cell
    local icon=Instance.new("Frame"); icon.AnchorPoint=Vector2.new(0.5,0); icon.Position=UDim2.new(0.5,0,0,8); icon.Size=UDim2.fromOffset(64,64); icon.BackgroundColor3=def.color; icon.BorderSizePixel=0; icon.Parent=cell
    do local cc=Instance.new("UICorner"); cc.CornerRadius=UDim.new(0,12); cc.Parent=icon
       local st=Instance.new("UIStroke"); st.Color=Color3.new(1,1,1); st.Transparency=0.75; st.Thickness=1; st.Parent=icon end
    local emoji=Instance.new("TextLabel"); emoji.Size=UDim2.fromScale(1,1); emoji.BackgroundTransparency=1; emoji.Font=Enum.Font.GothamBold; emoji.TextScaled=true; emoji.Text="🏠"; emoji.TextColor3=Color3.new(1,1,1); emoji.Parent=icon
    do local cc=Instance.new("UITextSizeConstraint"); cc.MaxTextSize=34; cc.Parent=emoji end
    local nameLbl=Instance.new("TextLabel"); nameLbl.AnchorPoint=Vector2.new(0.5,0); nameLbl.Position=UDim2.new(0.5,0,0,76); nameLbl.Size=UDim2.new(1,-6,0,32); nameLbl.BackgroundTransparency=1
    nameLbl.Font=Enum.Font.GothamMedium; nameLbl.TextSize=12; nameLbl.TextWrapped=true; nameLbl.TextColor3=Color3.new(1,1,1); nameLbl.Text=def.name; nameLbl.Parent=cell
    -- owned badge
    local badge=Instance.new("TextLabel"); badge.Name="Badge"; badge.AnchorPoint=Vector2.new(1,0); badge.Position=UDim2.new(1,-6,0,6); badge.Size=UDim2.fromOffset(30,18); badge.BackgroundColor3=Color3.fromRGB(20,22,28)
    badge.Font=Enum.Font.GothamBold; badge.TextSize=12; badge.TextColor3=Color3.fromRGB(120,220,150); badge.Text=""; badge.Parent=cell
    do local cc=Instance.new("UICorner"); cc.CornerRadius=UDim.new(0,6); cc.Parent=badge end

    -- ปักอยู่ = hover ช่องอื่นไม่เปลี่ยนหน้า (เดิมลากเมาส์จาก F ไปปุ่ม Craft ผ่านช่อง B แล้วหน้าเปลี่ยนเป็น B)
    cell.MouseEnter:Connect(function() cell.BackgroundColor3=COL.cardHover; if not press then hoverGrade=grade; if not detailPinned then showDetail(grade, false) end end end)
    cell.MouseLeave:Connect(function() cell.BackgroundColor3=COL.card; if hoverGrade==grade then hoverGrade=nil end; scheduleHide() end)
    cell.InputBegan:Connect(function(inp)
        if inp.UserInputType==Enum.UserInputType.Touch then
            press=grade; lpToken+=1; local myTok=lpToken
            task.delay(0.35, function() if press==grade and lpToken==myTok then showDetail(grade, true) end end)
        elseif inp.UserInputType==Enum.UserInputType.MouseButton1 then
            -- คลิกเมาส์: ช่องเดิมที่ปักอยู่ = เลิกปัก · ช่องอื่น = ปักช่องใหม่
            if detailPinned and detailGrade==grade then hideDetail() else showDetail(grade, true, true) end
        end
    end)
    return { cell=cell, badge=badge }
end

local cells = {}
for i, recipe in ipairs(RoomCraftDefs.List) do cells[recipe.grade] = makeCell(i, recipe.grade) end

UIS.InputEnded:Connect(function(inp)
    if inp.UserInputType==Enum.UserInputType.Touch then press=nil; lpToken+=1 end
end)

local function refreshCells()
    for grade, c in pairs(cells) do
        local n = ownedOf(grade)
        c.badge.Text = n>0 and ("x"..n) or ""
        c.badge.Visible = n>0   -- ไม่มีห้อง = ซ่อน badge (เดิมค้างเป็นกล่องดำว่าง)
    end
end

local function closePanel() panel.Visible=false; hideDetail() end
closeBtn.MouseButton1Click:Connect(closePanel)

-- 💀 ตาย/เกิดใหม่ = ปิดเอง (ScreenGui ตั้ง ResetOnSpawn = false จึงไม่ปิดให้) — detail layer อยู่ใน hideDetail แล้ว
if UILifecycle then UILifecycle.bindClose(closePanel) end

SyncInventory.OnClientEvent:Connect(function(t) if type(t)=="table" then mats=t
    if panel.Visible then refreshCells(); if detailGrade then showDetail(detailGrade, detailPinned, pinByMouse) end end end end)
SyncRoomItems.OnClientEvent:Connect(function(t) if type(t)=="table" then roomItems=t
    if panel.Visible then refreshCells(); if detailGrade then showDetail(detailGrade, detailPinned, pinByMouse) end end end end)
-- 💰 ยอดเงินเปลี่ยน → รีเฟรชหน้าคราฟด้วย (ปุ่ม Craft เปิด/ปิดตามเงินที่มีจริง)
if SyncData then
    SyncData.OnClientEvent:Connect(function(d) if type(d)=="table" and d.Cash then currentCash=d.Cash
        if panel.Visible then refreshCells(); if detailGrade then showDetail(detailGrade, detailPinned, pinByMouse) end end end end)
end

PPS.PromptTriggered:Connect(function(prompt)
    if prompt.Name~="CraftPrompt" then return end
    -- เปิดได้เฉพาะโต๊ะในแปลงตัวเอง (server เช็คเจ้าของ+ระยะซ้ำอีกชั้นตอนคราฟ)
    local plots = workspace:FindFirstChild("Plots")
    local plot = prompt.Parent
    while plot and plot.Parent ~= plots do plot = plot.Parent end
    if not plot or plot:GetAttribute("OwnerId") ~= player.UserId then return end
    panel.Visible=true; refreshCells()
end)


-- ขอ sync คลังห้องตอนพร้อม (กัน push แรกตอน join หลุด → hotbar โชว์ x0)
local RequestRoomSync = Remotes.get("RequestRoomSync")
if RequestRoomSync then
    task.defer(function() RequestRoomSync:FireServer() end)
end
