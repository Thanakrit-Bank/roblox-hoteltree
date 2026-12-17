-- หน้าต่างร้านค้า + popup อัปเกรดกระเป๋า (เปิดจาก ProximityPrompt ที่โมเดลในแปลงตัวเอง)
local Players = game:GetService("Players")
local RS      = game:GetService("ReplicatedStorage")
local player  = Players.LocalPlayer
local gui     = script.Parent

-- ⏱ WaitForChild ทุกจุดมี timeout — ของไม่มาใน 10 วิ ให้ warn แล้วหยุด ดีกว่าค้างเงียบทั้งเซสชัน
local WAIT = 10
local function waitFor(parent, name)
    local inst = parent and parent:WaitForChild(name, WAIT)
    if not inst then
        warn(("[ShopController] ไม่พบ %s ใน %s ภายใน %d วิ"):format(name, parent and parent:GetFullName() or "nil", WAIT))
    end
    return inst
end

local Modules         = waitFor(RS, "Modules")
local ConfigM         = waitFor(Modules, "Config")
local ShopDefsM       = waitFor(Modules, "ShopDefs")
local NumberFormatM   = waitFor(Modules, "NumberFormat")
local RoomIconM       = waitFor(Modules, "RoomIconBuilder")   -- ไอคอนโมเดลจริง (ViewportFrame)
local UILifeM         = waitFor(Modules, "UILifecycle")       -- 🔁 ตัวช่วยปิด UI ตอนตาย/เกิดใหม่ (ไม่มีก็ยังเปิดร้านได้)
local UIFitM          = waitFor(Modules, "UIFit")             -- 📱 RESP-1a: fit panels to phone/tablet (missing = desktop size)

local Remotes = waitFor(RS, "Remotes")
local SyncShop           = waitFor(Remotes, "SyncShop")
local ShowBagUpgrade     = waitFor(Remotes, "ShowBagUpgrade")
local RequestBuyShopItem = waitFor(Remotes, "RequestBuyShopItem")
local RequestBagUpgrade  = waitFor(Remotes, "RequestBagUpgrade")
if not (ConfigM and ShopDefsM and NumberFormatM and RoomIconM
    and SyncShop and ShowBagUpgrade and RequestBuyShopItem and RequestBagUpgrade) then
    warn("[ShopController] ของที่จำเป็นไม่ครบ — หยุดทำงาน (หน้าต่างร้านจะไม่เปิด)")
    return
end
local Config          = require(ConfigM)
local ShopDefs        = require(ShopDefsM)
local NumberFormat    = require(NumberFormatM)
local RoomIconBuilder = require(RoomIconM)
local UILifecycle     = UILifeM and require(UILifeM)
local UIFit           = UIFitM and require(UIFitM)

-- server clone โมเดลสินค้าตอน ShopService.Init — รอก่อนสร้างแถว (ไม่มาก็ไปต่อ ไอคอนจะว่างเฉยๆ)
if not waitFor(RS, "ShopModels") then
    warn("[ShopController] ไม่พบ ShopModels — แถวสินค้าจะไม่มีไอคอนโมเดล")
end

local state = { Items = {}, BagLevel = 1 }   -- BAG-V3: SyncShop sends Bags = { cats, perType, levels } (BagCap/BagSlots dropped)
local function perTypeCap() return (type(state.Bags) == "table" and tonumber(state.Bags.perType)) or 9999 end
local showBuy   -- forward: makeRow ใช้ก่อนที่ popup ยืนยันซื้อจะถูกประกาศด้านล่าง
local buyPop    -- forward: ปุ่มปิดร้าน (ด้านล่าง) อ้าง buyPop ก่อนที่ Frame จริงจะถูกสร้าง
local closeShop -- forward: ปุ่ม X อยู่ก่อน buyPop — ตัวปิดจริงประกาสหลัง popup ทั้งสองอัน

-- ===== หน้าต่างร้าน =====
local panel = Instance.new("Frame")
panel.Name = "ShopPanel"
panel.Size = UDim2.fromOffset(560, 430)
panel.AnchorPoint = Vector2.new(0.5, 0.5); panel.Position = UDim2.fromScale(0.5, 0.5)
panel.BackgroundColor3 = Color3.fromRGB(28, 30, 38)
panel.BorderSizePixel = 0; panel.Visible = false; panel.Active = true; panel.Parent = gui
do local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 12); c.Parent = panel end
do local st = Instance.new("UIStroke"); st.Color = Color3.fromRGB(255, 200, 90); st.Thickness = 2; st.Parent = panel end

local header = Instance.new("TextLabel")
header.Size = UDim2.new(1, -70, 0, 42); header.Position = UDim2.fromOffset(16, 8)
header.BackgroundTransparency = 1; header.Font = Enum.Font.GothamBold; header.TextScaled = true
header.TextColor3 = Color3.fromRGB(255, 220, 130); header.TextXAlignment = Enum.TextXAlignment.Left
header.Text = "🏪 Shop"; header.Parent = panel
do local ct = Instance.new("UITextSizeConstraint"); ct.MaxTextSize = 26; ct.Parent = header end

local closeBtn = Instance.new("TextButton")
closeBtn.Size = UDim2.fromOffset(44, 44); closeBtn.Position = UDim2.new(1, -52, 0, 6)
closeBtn.BackgroundColor3 = Color3.fromRGB(190, 60, 60); closeBtn.Text = "X"
closeBtn.Font = Enum.Font.GothamBold; closeBtn.TextScaled = true; closeBtn.TextColor3 = Color3.new(1,1,1)
closeBtn.BorderSizePixel = 0; closeBtn.Parent = panel
do local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 8); c.Parent = closeBtn end
closeBtn.MouseButton1Click:Connect(function() closeShop() end)

local scroll = Instance.new("ScrollingFrame")
scroll.Size = UDim2.new(1, -24, 1, -66); scroll.Position = UDim2.fromOffset(12, 56)
scroll.BackgroundTransparency = 1; scroll.BorderSizePixel = 0
scroll.ScrollBarThickness = 6; scroll.CanvasSize = UDim2.new()
scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y; scroll.Parent = panel
do local l = Instance.new("UIListLayout"); l.Padding = UDim.new(0, 8); l.SortOrder = Enum.SortOrder.LayoutOrder; l.Parent = scroll end

-- 🏷️ แถบ tag (passive / active) — บอกว่าไอเทมทำงานแบบไหน · passive = ใส่ช่องมือซ้ายได้
local function makeTagChips(parent, def, x, y, h)
    local tags = ShopDefs.TagsOf(def)
    local cx = x
    for _, t in ipairs(tags) do
        local chip = Instance.new("TextLabel")
        chip.Size = UDim2.fromOffset(58, h); chip.Position = UDim2.fromOffset(cx, y)
        chip.BackgroundColor3 = ShopDefs.TagColor[t] or Color3.fromRGB(120,120,120)
        chip.BackgroundTransparency = 0.25; chip.BorderSizePixel = 0
        chip.Font = Enum.Font.GothamBold; chip.TextScaled = true
        chip.TextColor3 = Color3.fromRGB(255, 255, 255)
        chip.Text = t:upper(); chip.Parent = parent
        do local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 4); c.Parent = chip end
        do local ct = Instance.new("UITextSizeConstraint"); ct.MaxTextSize = 10; ct.Parent = chip end
        cx = cx + 62
    end
end

local rows = {}
local function makeRow(def, order)
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, -8, 0, 74); row.BackgroundColor3 = Color3.fromRGB(40, 43, 52)
    row.BorderSizePixel = 0; row.LayoutOrder = order; row.Parent = scroll
    do local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 8); c.Parent = row end

    -- รูปสินค้า = โมเดลจริงจาก `RS.ShopModels` (fallback = แถบสีเดิม ถ้าหาโมเดลไม่เจอ)
    local iconHolder = Instance.new("Frame")
    iconHolder.Name = "Icon"; iconHolder.Size = UDim2.fromOffset(58, 58); iconHolder.Position = UDim2.fromOffset(8, 8)
    iconHolder.BackgroundColor3 = Color3.fromRGB(30, 32, 40); iconHolder.BorderSizePixel = 0; iconHolder.Parent = row
    do local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 7); c.Parent = iconHolder end
    do local st = Instance.new("UIStroke"); st.Color = def.color or Color3.fromRGB(90, 95, 110); st.Thickness = 1.5; st.Parent = iconHolder end
    local okIcon, vp = pcall(RoomIconBuilder.CreateShop, iconHolder, def.id)
    if not (okIcon and vp) then
        local sw = Instance.new("Frame")
        sw.AnchorPoint = Vector2.new(0.5, 0.5); sw.Position = UDim2.fromScale(0.5, 0.5); sw.Size = UDim2.fromOffset(26, 26)
        sw.BackgroundColor3 = def.color or Color3.fromRGB(200,200,200); sw.BorderSizePixel = 0; sw.Parent = iconHolder
        do local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 6); c.Parent = sw end
    end

    local nameL = Instance.new("TextLabel")
    nameL.Size = UDim2.new(1, -310, 0, 26); nameL.Position = UDim2.fromOffset(76, 8)
    nameL.BackgroundTransparency = 1; nameL.Font = Enum.Font.GothamBold; nameL.TextScaled = true
    nameL.TextColor3 = Color3.fromRGB(240, 240, 245); nameL.TextXAlignment = Enum.TextXAlignment.Left
    nameL.Text = def.name; nameL.Parent = row
    do local ct = Instance.new("UITextSizeConstraint"); ct.MaxTextSize = 18; ct.Parent = nameL end

    makeTagChips(row, def, 76, 52, 15)

    local descL = Instance.new("TextLabel")
    descL.Size = UDim2.new(1, -310, 0, 22); descL.Position = UDim2.fromOffset(76, 32)
    descL.BackgroundTransparency = 1; descL.Font = Enum.Font.Gotham; descL.TextScaled = true
    descL.TextColor3 = Color3.fromRGB(175, 180, 195); descL.TextXAlignment = Enum.TextXAlignment.Left
    descL.TextWrapped = true; descL.Text = def.desc or ""; descL.Parent = row
    do local ct = Instance.new("UITextSizeConstraint"); ct.MaxTextSize = 13; ct.Parent = descL end

    local ownL = Instance.new("TextLabel")
    ownL.Size = UDim2.fromOffset(80, 26); ownL.Position = UDim2.new(1, -232, 0, 24)
    ownL.BackgroundTransparency = 1; ownL.Font = Enum.Font.GothamBold; ownL.TextScaled = true
    ownL.TextColor3 = Color3.fromRGB(150, 210, 150); ownL.Text = "x0"; ownL.Parent = row
    do local ct = Instance.new("UITextSizeConstraint"); ct.MaxTextSize = 16; ct.Parent = ownL end

    local buyBtn = Instance.new("TextButton")
    buyBtn.Size = UDim2.fromOffset(80, 44); buyBtn.Position = UDim2.new(1, -84, 0, 15)
    buyBtn.BackgroundColor3 = Color3.fromRGB(70, 160, 90); buyBtn.Font = Enum.Font.GothamBold
    buyBtn.TextScaled = true; buyBtn.TextColor3 = Color3.new(1,1,1)
    buyBtn.Text = "$"..NumberFormat.Abbreviate(def.price); buyBtn.BorderSizePixel = 0; buyBtn.Parent = row
    do local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 7); c.Parent = buyBtn end
    do local ct = Instance.new("UITextSizeConstraint"); ct.MaxTextSize = 15; ct.Parent = buyBtn end
    buyBtn.MouseButton1Click:Connect(function() showBuy(def) end)   -- ยืนยันก่อนซื้อเสมอ


    return { row = row, own = ownL, buy = buyBtn, def = def }
end

for i, def in ipairs(ShopDefs.List) do
    if not def.hidden then rows[def.id] = makeRow(def, i) end   -- ของแจก (FlyingCarpet) ไม่โชว์ในร้าน
end

local function refresh()
    for id, r in pairs(rows) do
        local have = state.Items[id] or 0
        r.own.Text = "x"..have
        local maxStack = perTypeCap()   -- BUY-DUP: owned/equipped items stay buyable · BAG-V3: 9,999 per type (server also checks the category)
        local full = have >= maxStack
        r.buy.BackgroundColor3 = full and Color3.fromRGB(80, 84, 95) or Color3.fromRGB(70, 160, 90)
        r.buy.Text = full and "Owned" or ("$"..NumberFormat.Abbreviate(r.def.price))
    end
    header.Text = "🏪 Shop"
end

-- ===== popup ยืนยันซื้อรายไอเทม =====
-- ราคาสูงถึง $8M — กดปุ่มในแถวแล้วซื้อทันทีเสี่ยงพลาด จึงให้ยืนยันก่อนเสมอ
buyPop = Instance.new("Frame")   -- forward-declared ไว้บนสุดแล้ว (closeBtn ใช้ก่อนถึงบรรทัดนี้)
buyPop.Name = "BuyPopup"; buyPop.Size = UDim2.fromOffset(420, 300)
buyPop.AnchorPoint = Vector2.new(0.5, 0.5); buyPop.Position = UDim2.fromScale(0.5, 0.5)
buyPop.BackgroundColor3 = Color3.fromRGB(28, 30, 38); buyPop.BorderSizePixel = 0
buyPop.Visible = false; buyPop.Active = true; buyPop.ZIndex = 20; buyPop.Parent = gui
do local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 12); c.Parent = buyPop end
local buyStroke = Instance.new("UIStroke"); buyStroke.Color = Color3.fromRGB(255, 200, 90); buyStroke.Thickness = 2; buyStroke.Parent = buyPop

-- ไอคอนโมเดลจริงของสินค้าที่กำลังจะซื้อ (สร้างใหม่ทุกครั้งใน showBuy)
local buyIcon = Instance.new("Frame")
buyIcon.Name = "Icon"; buyIcon.Size = UDim2.fromOffset(62, 62); buyIcon.Position = UDim2.fromOffset(16, 16)
buyIcon.BackgroundColor3 = Color3.fromRGB(36, 39, 48); buyIcon.BorderSizePixel = 0; buyIcon.ZIndex = 21; buyIcon.Parent = buyPop
do local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 9); c.Parent = buyIcon end
local buyIconStroke = Instance.new("UIStroke"); buyIconStroke.Color = Color3.fromRGB(255, 200, 90); buyIconStroke.Thickness = 1.5; buyIconStroke.Parent = buyIcon

local buyTitle = Instance.new("TextLabel"); buyTitle.Name = "Title"
buyTitle.Size = UDim2.new(1, -104, 0, 36); buyTitle.Position = UDim2.fromOffset(90, 28)
buyTitle.BackgroundTransparency = 1; buyTitle.Font = Enum.Font.GothamBold; buyTitle.TextScaled = true
buyTitle.TextColor3 = Color3.fromRGB(245, 245, 250); buyTitle.ZIndex = 21; buyTitle.Text = ""
buyTitle.TextXAlignment = Enum.TextXAlignment.Left; buyTitle.Parent = buyPop
do local ct = Instance.new("UITextSizeConstraint"); ct.MaxTextSize = 24; ct.Parent = buyTitle end

local buyBody = Instance.new("TextLabel"); buyBody.Name = "Body"
buyBody.Size = UDim2.new(1, -32, 0, 136); buyBody.Position = UDim2.fromOffset(16, 88)
buyBody.BackgroundTransparency = 1; buyBody.Font = Enum.Font.Gotham; buyBody.TextScaled = true
buyBody.TextColor3 = Color3.fromRGB(210, 215, 228); buyBody.TextWrapped = true
buyBody.TextYAlignment = Enum.TextYAlignment.Top; buyBody.ZIndex = 21; buyBody.Text = ""
buyBody.Parent = buyPop
do local ct = Instance.new("UITextSizeConstraint"); ct.MaxTextSize = 16; ct.Parent = buyBody end

local buyNo = Instance.new("TextButton"); buyNo.Name = "Cancel"
buyNo.Size = UDim2.fromOffset(160, 46); buyNo.Position = UDim2.fromOffset(30, 232)
buyNo.BackgroundColor3 = Color3.fromRGB(90, 94, 105); buyNo.Font = Enum.Font.GothamBold
buyNo.TextScaled = true; buyNo.TextColor3 = Color3.new(1,1,1); buyNo.Text = "Cancel"
buyNo.BorderSizePixel = 0; buyNo.ZIndex = 21; buyNo.Parent = buyPop
do local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 8); c.Parent = buyNo end
do local ct = Instance.new("UITextSizeConstraint"); ct.MaxTextSize = 18; ct.Parent = buyNo end
buyNo.MouseButton1Click:Connect(function() buyPop.Visible = false end)

local buyYes = Instance.new("TextButton"); buyYes.Name = "Confirm"
buyYes.Size = UDim2.fromOffset(200, 46); buyYes.Position = UDim2.fromOffset(200, 232)
buyYes.BackgroundColor3 = Color3.fromRGB(70, 160, 90); buyYes.Font = Enum.Font.GothamBold
buyYes.TextScaled = true; buyYes.TextColor3 = Color3.new(1,1,1); buyYes.Text = "Buy"
buyYes.BorderSizePixel = 0; buyYes.ZIndex = 21; buyYes.Parent = buyPop
do local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 8); c.Parent = buyYes end
do local ct = Instance.new("UITextSizeConstraint"); ct.MaxTextSize = 18; ct.Parent = buyYes end

local pendingBuy = nil
buyYes.MouseButton1Click:Connect(function()
    if pendingBuy then RequestBuyShopItem:FireServer(pendingBuy) end
    buyPop.Visible = false
end)

function showBuy(def)
    pendingBuy = def.id
    for _, c in ipairs(buyIcon:GetChildren()) do
        if not (c:IsA("UICorner") or c:IsA("UIStroke")) then c:Destroy() end
    end
    pcall(function() RoomIconBuilder.CreateShop(buyIcon, def.id) end)
    buyIconStroke.Color = def.color or Color3.fromRGB(255, 200, 90)
    buyStroke.Color = def.color or Color3.fromRGB(255, 200, 90)
    buyTitle.Text = def.name
    local have = state.Items[def.id] or 0
    local maxStack = perTypeCap()   -- BUY-DUP: owned/equipped items stay buyable
    -- 🏷️ อธิบายตาม tag — ไอเทมที่มีทั้งสอง tag จะขึ้นทั้งสองบรรทัด
    local lines = {}
    if ShopDefs.HasTag(def, ShopDefs.PASSIVE) then
        lines[#lines+1] = "• Passive — works while held, in your main hand or off-hand."
    end
    if ShopDefs.HasTag(def, ShopDefs.ACTIVE) then
        lines[#lines+1] = "• Active — click to use (must be in your main hand)."
    end
    if #lines == 0 then lines[1] = "• No effect" end
    buyBody.Text = string.format("%s\n\n%s\n\nOwned: %d\nPrice: $%s",
        def.desc or "", table.concat(lines, "\n"), have, NumberFormat.Abbreviate(def.price))
    local full = have >= maxStack
    buyYes.Visible = not full
    buyYes.Text = "Buy  $"..NumberFormat.Abbreviate(def.price)
    buyNo.Text = full and "Close" or "Cancel"
    buyPop.Visible = true
end

-- ปิดร้าน (ปุ่ม X ด้านหัวและตอนตาย/เกิดใหม่ใช้ตัวเดียวกัน)
function closeShop()
    panel.Visible = false
    buyPop.Visible = false
end

-- ===== popup อัปเกรดกระเป๋า =====
local bagPop = Instance.new("Frame")
bagPop.Name = "BagPopup"; bagPop.Size = UDim2.fromOffset(400, 230)
bagPop.AnchorPoint = Vector2.new(0.5, 0.5); bagPop.Position = UDim2.fromScale(0.5, 0.5)
bagPop.BackgroundColor3 = Color3.fromRGB(28, 30, 38); bagPop.BorderSizePixel = 0
bagPop.Visible = false; bagPop.Active = true; bagPop.ZIndex = 20; bagPop.Parent = gui
do local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 12); c.Parent = bagPop end
do local st = Instance.new("UIStroke"); st.Color = Color3.fromRGB(140, 200, 255); st.Thickness = 2; st.Parent = bagPop end

local bagTitle = Instance.new("TextLabel")
bagTitle.Size = UDim2.new(1, -24, 0, 40); bagTitle.Position = UDim2.fromOffset(12, 12)
bagTitle.BackgroundTransparency = 1; bagTitle.Font = Enum.Font.GothamBold; bagTitle.TextScaled = true
bagTitle.TextColor3 = Color3.fromRGB(180, 220, 255); bagTitle.Text = "🎒 Upgrade Bag"; bagTitle.ZIndex = 21; bagTitle.Parent = bagPop
do local ct = Instance.new("UITextSizeConstraint"); ct.MaxTextSize = 24; ct.Parent = bagTitle end

local bagBody = Instance.new("TextLabel")
bagBody.Size = UDim2.new(1, -24, 0, 100); bagBody.Position = UDim2.fromOffset(12, 54)
bagBody.BackgroundTransparency = 1; bagBody.Font = Enum.Font.Gotham; bagBody.TextScaled = true
bagBody.TextColor3 = Color3.fromRGB(225, 228, 238); bagBody.TextWrapped = true; bagBody.Text = ""
bagBody.ZIndex = 21; bagBody.Parent = bagPop
do local ct = Instance.new("UITextSizeConstraint"); ct.MaxTextSize = 16; ct.Parent = bagBody end

local bagNo = Instance.new("TextButton"); bagNo.Name = "Cancel"
bagNo.Size = UDim2.fromOffset(150, 44); bagNo.Position = UDim2.fromOffset(30, 168)
bagNo.BackgroundColor3 = Color3.fromRGB(90, 94, 105); bagNo.Font = Enum.Font.GothamBold
bagNo.TextScaled = true; bagNo.TextColor3 = Color3.new(1,1,1); bagNo.Text = "Cancel"
bagNo.BorderSizePixel = 0; bagNo.ZIndex = 21; bagNo.Parent = bagPop
do local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 8); c.Parent = bagNo end
local function closeBag() bagPop.Visible = false end
bagNo.MouseButton1Click:Connect(closeBag)

local bagYes = Instance.new("TextButton"); bagYes.Name = "Confirm"
bagYes.Size = UDim2.fromOffset(150, 44); bagYes.Position = UDim2.fromOffset(220, 168)
bagYes.BackgroundColor3 = Color3.fromRGB(70, 160, 90); bagYes.Font = Enum.Font.GothamBold
bagYes.TextScaled = true; bagYes.TextColor3 = Color3.new(1,1,1); bagYes.Text = "Upgrade"
bagYes.BorderSizePixel = 0; bagYes.ZIndex = 21; bagYes.Parent = bagPop
do local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 8); c.Parent = bagYes end
bagYes.MouseButton1Click:Connect(function()
    RequestBagUpgrade:FireServer()
    closeBag()
end)

local function showBag()
    local lv = state.BagLevel or 1
    if type(state.Bags) == "table" and state.Bags.levels == false then   -- BAG-V3 (CEO Q4): bag levels are off — no level text, no upgrade
        bagBody.Text = "Bag upgrades are off for now."
        bagYes.Visible = false
    elseif state.NextCost and state.NextUnits then
        -- 🎒 (2026-10-12 S10) กระเป๋านับความจุเป็น units — เพดานต่อชนิด (BagCap) ไม่โชว์ในหน้านี้แล้ว
        bagBody.Text = string.format("Bag Lv.%d → Lv.%d\n\nCapacity  %d → %d units\n\nCost: $%s",
            lv, lv + 1, state.BagUnits or 0, state.NextUnits,
            NumberFormat.Abbreviate(state.NextCost))
        bagYes.Visible = true
    else
        bagBody.Text = string.format("Bag is at max level (Lv.%d)\n\nCapacity %d units", lv, state.BagUnits or 0)
        bagYes.Visible = false
    end
    bagPop.Visible = true
end

SyncShop.OnClientEvent:Connect(function(t)
    if type(t) ~= "table" then return end
    if t.Open then
        panel.Visible = true
        refresh()
        return
    end
    for k, v in pairs(t) do state[k] = v end
    -- 🎒 ที่ Lv สูงสุด server ส่ง NextUnits/NextCost เป็น nil ซึ่ง pairs ข้ามไป — ตั้งตรงๆ กันค่าของเลเวลก่อนค้าง
    if t.BagLevel ~= nil then
        state.BagUnits, state.NextUnits, state.NextCost = t.BagUnits, t.NextUnits, t.NextCost
        state.Bags = t.Bags
    end
    refresh()
    if bagPop.Visible then showBag() end
end)

ShowBagUpgrade.OnClientEvent:Connect(showBag)

-- 📱 RESP-1a: phone keeps the full 560 width and fits height (CEO 57); popups shrink only if needed
if UIFit then
    UIFit.fit(panel, 560, 430, { mobileFull = true })
    UIFit.fit(buyPop, 420, 300)
    UIFit.fit(bagPop, 400, 230)
end

-- 💀 ตาย/เกิดใหม่ = ปิดทุกบานของร้านเอง (ScreenGui ตั้ง ResetOnSpawn = false จึงไม่ปิดให้)
if UILifecycle then
    UILifecycle.bindClose(closeShop)
    UILifecycle.bindClose(closeBag)
end
-- TAG-6-FIX6 W: the shop window and the bag-upgrade popup are modal windows (CEO: no walking, no attack while open)
do
    local mlM = RS:FindFirstChild("Modules") and RS.Modules:FindFirstChild("ModalLock")
    local ok, ModalLock = pcall(function() return mlM and require(mlM) end)
    if ok and ModalLock then
        ModalLock.watch("Shop", panel, closeShop)
        ModalLock.watch("ShopBag", bagPop, closeBag)
    end
end


-- ขอ sync เองหลังต่อ handler (กัน push ตอน join หลุด)
do
    local RequestShopSync = waitFor(Remotes, "RequestShopSync")
    if RequestShopSync then
        pcall(function() RequestShopSync:FireServer() end)
    end
end
