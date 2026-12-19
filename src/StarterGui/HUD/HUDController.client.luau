local RS = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Players = game:GetService("Players")

-- ⏱ WaitForChild ทุกจุดมี timeout — ของไม่มาใน 10 วิ ให้ warn แล้วหยุด ดีกว่าค้างเงียบทั้งเซสชัน
local WAIT = 10
local function waitFor(parent, name)
    local inst = parent and parent:WaitForChild(name, WAIT)
    if not inst then
        warn(("[HUDController] ไม่พบ %s ใน %s ภายใน %d วิ"):format(name, parent and parent:GetFullName() or "nil", WAIT))
    end
    return inst
end

local Modules = waitFor(RS, "Modules")
local RemotesModule = waitFor(Modules, "Remotes")
local NumberFormatModule = waitFor(Modules, "NumberFormat")
if not (RemotesModule and NumberFormatModule) then
    warn("[HUDController] โมดูลที่จำเป็นไม่ครบ — หยุดทำงาน (HUD จะไม่อัปเดต)")
    return
end

-- 📮 remote ทุกตัวผ่านตัวห่อกลาง — timeout+warn อยู่ใน Modules.Remotes จุดเดียว
local Remotes = require(RemotesModule)
local SyncData = Remotes.get("SyncData")
local Notify = Remotes.get("Notify")
local SyncQueueCount = Remotes.get("SyncQueueCount")
if not (SyncData and Notify and SyncQueueCount) then
    warn("[HUDController] remote ที่จำเป็นไม่ครบ — หยุดทำงาน (HUD จะไม่อัปเดต)")
    return
end
local NumberFormat = require(NumberFormatModule)

local gui = script.Parent
local cashLabel = gui.CashPanel.Cash
local incLabel = gui.CashPanel.Income
local toast = gui.Toast
-- BAG3-EQFULL-PLOTSHOP: toasts get their own layer above every window (HUD=0 drew under ShopUI/CraftUI/InventoryUI=100,
-- Tree/Elevator=200, InvDetailLayer=900); below both drag ghosts: HBDragGhost (1000) and EUI5_DragLayer (1000), both above ToastLayer 950. GuestController looks for ToastLayer first.
-- BAG3-PH2-FIX: ToastLayer holds two rows: row 1 Toast (non-guest, queued) and row 2 GuestToast (guest checkouts, coalesced).
do
    local layer = Instance.new("ScreenGui")
    layer.Name = "ToastLayer"; layer.ResetOnSpawn = false; layer.DisplayOrder = 950
    layer.IgnoreGuiInset = gui.IgnoreGuiInset; layer.ScreenInsets = gui.ScreenInsets; layer.ZIndexBehavior = gui.ZIndexBehavior
    layer.Parent = gui.Parent
    toast.Parent = layer
    -- BAG3-PH2-FIX row 2: GuestToast = same style as Toast at ~80% size, directly under row 1 (kind "guest" only).
    local g = toast:Clone()
    g.Name = "GuestToast"; g.Active = false; g.Text = ""
    g.BackgroundTransparency = 1; g.TextTransparency = 1
    g.Size = UDim2.fromOffset(math.floor(toast.Size.X.Offset * 0.8), math.floor(toast.Size.Y.Offset * 0.8))
    local gc = g:FindFirstChildOfClass("UISizeConstraint")
    if gc then gc.MaxSize = Vector2.new(math.floor(gc.MaxSize.X * 0.8), math.floor(gc.MaxSize.Y * 0.8)) end
    g.Parent = layer
end
local guestToast = toast.Parent:FindFirstChild("GuestToast")
local GUEST_ROW_GAP = 4
-- row 2 follows row 1's real bottom edge (44 px one line, 68 px two lines) so the rows never overlap
local function placeGuestToast()
    guestToast.Position = UDim2.new(0.5, 0, 0, toast.Position.Y.Offset + toast.AbsoluteSize.Y + GUEST_ROW_GAP)
end
toast:GetPropertyChangedSignal("AbsoluteSize"):Connect(placeGuestToast)
placeGuestToast()
local queuePanel = waitFor(gui, "QueuePanel")
local queueLabel = waitFor(queuePanel, "Label")
local repPanel = waitFor(gui, "ReputationPanel")
local repLabel = waitFor(repPanel, "Label")
local guestPanel = waitFor(gui, "GuestPanel")
local guestLabel = waitFor(guestPanel, "Label")
if not (queuePanel and queueLabel and repLabel and guestLabel) then
    warn("[HUDController] แผงใน HUD ไม่ครบ — หยุดทำงาน")
    return
end

SyncData.OnClientEvent:Connect(function(data)
    if data.Cash ~= nil then
        cashLabel.Text = "$" .. NumberFormat.Abbreviate(data.Cash)
    end
    if data.IncomePerSec ~= nil then
        incLabel.Text = "+$" .. NumberFormat.Abbreviate(data.IncomePerSec) .. "/s"
    end
    if data.Reputation ~= nil then
        repLabel.Text = "⭐ Reputation: " .. NumberFormat.Abbreviate(data.Reputation)
    end
    if data.GuestCount ~= nil then
        guestLabel.Text = "👥 Guests: " .. tostring(data.GuestCount)
    end
end)

SyncQueueCount.OnClientEvent:Connect(function(count)
    count = tonumber(count) or 0
    queueLabel.Text = string.format("⏳ Queue: %d", count)
    queuePanel.Visible = count > 0
end)

-- 🎨 S5: สี toast ตาม kind — kind อื่น/ไม่มี = สีเดิมของ Toast · helper ล้วน (ไม่แตะ instance) เพื่อเทสด้วย loadstring ได้
local TOAST_KINDS = {
    bp_learned = {bg = Color3.fromHex("1b2d20"), stroke = Color3.fromHex("38b000")},
    bp_known = {bg = Color3.fromHex("1d2238"), stroke = Color3.fromHex("6c7bd0")},
}

local function escapeRich(s)
    return (s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

-- คืน (text, twoLine) · ตัดที่ \n ตัวแรก: บรรทัดแรกตัวหนา บรรทัดสองบังคับ weight Regular (ฟอนต์ Toast เป็น GothamBold ทั้งป้าย)
local function formatToast(msg, kind)
    local icon = (type(kind) == "string" and string.find(kind, "^bp_")) and "📜 " or ""
    local nl = string.find(msg, "\n", 1, true)
    if not nl then
        return icon .. msg, false
    end
    local line1 = escapeRich(string.sub(msg, 1, nl - 1))
    local line2 = escapeRich(string.sub(msg, nl + 1))
    return icon .. "<b>" .. line1 .. "</b>\n<font weight=\"Regular\">" .. line2 .. "</font>", true
end

-- คืน (bg, stroke) ของ kind ที่รู้จัก · nil = ใช้สีเดิม
local function pickToastColours(kind)
    local c = type(kind) == "string" and TOAST_KINDS[kind]
    if c then
        return c.bg, c.stroke
    end
    return nil, nil
end
-- 🎨 end helpers

local TOAST_TWO_LINE_HEIGHT = 68
local toastSizeConstraint = toast:FindFirstChildOfClass("UISizeConstraint")
local TOAST_DEFAULT = {
    bg = toast.BackgroundColor3,
    size = toast.Size,
    maxSize = toastSizeConstraint and toastSizeConstraint.MaxSize,
}
local toastStroke = Instance.new("UIStroke")
toastStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
toastStroke.Thickness = 2
toastStroke.Transparency = 1
toastStroke.Enabled = false
toastStroke.Parent = toast

-- รีเซ็ตกลับค่าเดิมก่อนทุกใบ กันสี/ขนาดของใบ bp_* ค้างไปใบถัดไป
local function resetToastStyle()
    toast.RichText = false
    toast.BackgroundColor3 = TOAST_DEFAULT.bg
    toast.Size = TOAST_DEFAULT.size
    if toastSizeConstraint then
        toastSizeConstraint.MaxSize = TOAST_DEFAULT.maxSize
    end
    toastStroke.Enabled = false
    toastStroke.Transparency = 1
end

-- BAG3-PH2-FIX (CEO option ค): row 1 = Toast, every kind except "guest", FIFO; 4 kept = 1 on screen + 3 queued.
-- A 5th drops the oldest queued item, never the one on screen.
local TOAST_QUEUE_CAP = 3
local toastQueue = {}
local showing = false
local function runToast()
    if showing then return end
    local item = table.remove(toastQueue, 1)
    if not item then return end
    showing = true
    resetToastStyle()
    local text, twoLine = formatToast(item.msg, item.kind)
    local bg, stroke = pickToastColours(item.kind)
    toast.RichText = twoLine
    toast.Text = text
    if bg then
        toast.BackgroundColor3 = bg
        toastStroke.Color = stroke
        toastStroke.Enabled = true
    end
    if twoLine then
        toast.Size = UDim2.new(TOAST_DEFAULT.size.X, UDim.new(0, TOAST_TWO_LINE_HEIGHT))
        if toastSizeConstraint then
            toastSizeConstraint.MaxSize = Vector2.new(TOAST_DEFAULT.maxSize.X, TOAST_TWO_LINE_HEIGHT)
        end
    end
    TweenService:Create(toast, TweenInfo.new(0.3), {BackgroundTransparency = 0.1, TextTransparency = 0}):Play()
    TweenService:Create(toastStroke, TweenInfo.new(0.3), {Transparency = 0}):Play()
    task.delay(2.6, function()
        TweenService:Create(toast, TweenInfo.new(0.4), {BackgroundTransparency = 1, TextTransparency = 1}):Play()
        TweenService:Create(toastStroke, TweenInfo.new(0.4), {Transparency = 1}):Play()
        task.wait(0.5)
        showing = false
        runToast()
    end)
end


-- BAG3-PH2-FIX row 2: guest checkouts, no queue. Each guest Notify adds to the running total, restarts the 2.6 s hold;
-- the total and count reset once the label has faded.
local guestTotal, guestCount, guestSeq = 0, 0, 0
local guestFade = nil
local function guestText(total, n)
    return string.format("+$%s · %d %s", NumberFormat.Abbreviate(total), n, n == 1 and "guest" or "guests")
end
local function showGuest(amount)
    amount = tonumber(amount)
    if not amount or amount ~= amount or amount < 0 or amount == math.huge then amount = 0 end
    guestTotal += amount
    guestCount += 1
    guestSeq += 1
    local seq = guestSeq
    guestToast.Text = guestText(guestTotal, guestCount)
    if guestFade then guestFade:Cancel(); guestFade = nil end
    TweenService:Create(guestToast, TweenInfo.new(0.3), {BackgroundTransparency = 0.1, TextTransparency = 0}):Play()
    task.delay(2.6, function()
        if seq ~= guestSeq then return end
        guestFade = TweenService:Create(guestToast, TweenInfo.new(0.4), {BackgroundTransparency = 1, TextTransparency = 1})
        guestFade:Play()
        task.wait(0.5)
        if seq ~= guestSeq then return end
        guestFade = nil
        guestTotal, guestCount = 0, 0
    end)
end

-- Notify(msg, kind, amount?) · amount is read only for kind "guest" (GuestService checkout)
Notify.OnClientEvent:Connect(function(msg, kind, amount)
    if kind == "guest" then
        showGuest(amount)
        return
    end
    table.insert(toastQueue, {msg = tostring(msg), kind = kind})
    if #toastQueue > TOAST_QUEUE_CAP then
        table.remove(toastQueue, 1)
    end
    runToast()
end)

-- ===== 🧭 ปุ่มวาร์ปกลับแปลงตัวเอง =====
-- มุมล่างซ้าย เหนือแถบ hotbar (hotbar อยู่กึ่งกลางจอล่าง ช่องสูง 58px ที่ offset -10 → ปุ่มนี้จึงไม่ทับช่องไหน)
local RequestTeleportToPlot = Remotes.get("RequestTeleportToPlot")

local tpBtn = Instance.new("TextButton")
tpBtn.Name = "TeleportToPlot"
tpBtn.AnchorPoint = Vector2.new(0, 1)
tpBtn.Position = UDim2.new(0, 16, 1, -88)
tpBtn.Size = UDim2.fromOffset(186, 44)
tpBtn.BackgroundColor3 = Color3.fromRGB(70, 120, 200)
tpBtn.Font = Enum.Font.GothamBold; tpBtn.TextScaled = true
tpBtn.TextColor3 = Color3.new(1, 1, 1)
tpBtn.Text = "🧭 Teleport to my plot"
tpBtn.BorderSizePixel = 0; tpBtn.AutoButtonColor = true
tpBtn.Parent = gui
do local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 10); c.Parent = tpBtn end
do local st = Instance.new("UIStroke"); st.Color = Color3.fromRGB(130, 175, 245); st.Thickness = 2; st.Parent = tpBtn end
do local ct = Instance.new("UITextSizeConstraint"); ct.MaxTextSize = 16; ct.Parent = tpBtn end

if not RequestTeleportToPlot then
    tpBtn.Visible = false
    -- ตัวห่อ Remotes warn ชื่อ remote ให้แล้ว ที่นี่บอกแค่ผลกระทบกับ UI (PlotService.Init เป็นคนสร้าง remote นี้)
    warn("[HUDController] ไม่มี RequestTeleportToPlot — ซ่อนปุ่มวาร์ปไว้ก่อน")
else
    -- debounce ฝั่ง client 2 วิ ให้ตรงกับฝั่ง server (PlotService.TeleportToOwnPlot) — server เป็นตัวตัดสินจริง
    local lastTp = 0
    tpBtn.MouseButton1Click:Connect(function()
        local t = os.clock()
        if t - lastTp < 2 then return end
        lastTp = t
        RequestTeleportToPlot:FireServer()
    end)
end

-- ===== 🌾 ปุ่มไปลานเก็บวัตถุดิบกลาง (dl-023 ทางเลือก A) =====
-- วางเหนือปุ่มวาร์ปแปลง (ปุ่มนั้นสูง 44 ที่ offset -88 ⇒ กินถึง -132) · ปุ่มนี้จึงเริ่ม -136 ไม่ทับกัน
-- ทางกลับโรงแรม = กดปุ่ม 🧭 ตัวบน (ไม่ต้องมีปุ่มที่ 3)
local RequestTeleportToGatherZone = Remotes.get("RequestTeleportToGatherZone")

local gzBtn = Instance.new("TextButton")
gzBtn.Name = "TeleportToGatherZone"
gzBtn.AnchorPoint = Vector2.new(0, 1)
gzBtn.Position = UDim2.new(0, 16, 1, -136)
gzBtn.Size = UDim2.fromOffset(186, 44)
gzBtn.BackgroundColor3 = Color3.fromRGB(70, 150, 95)
gzBtn.Font = Enum.Font.GothamBold; gzBtn.TextScaled = true
gzBtn.TextColor3 = Color3.new(1, 1, 1)
gzBtn.Text = "🌳 Go to gathering yard"
gzBtn.BorderSizePixel = 0; gzBtn.AutoButtonColor = true

-- TAG-6-FIX4 D (CEO option ก): phone only, teleport buttons moved off the left column (FIX5 F layout below).
-- Tablet / PC / gamepad keep -88 / -136.
local tpCamConn = nil
local function layoutTeleports()
    local cam = workspace.CurrentCamera
    local phone = cam ~= nil and cam.ViewportSize.Y < 500 and game:GetService("UserInputService").TouchEnabled
    if phone then
        -- TAG-6-FIX5 F: one row above the hotbar, right of the left panels (x 186) so neither button covers
        -- Reputation/Guest/Queue, the thumbstick, Jump, Sprint, Attack or the hotbar (gap >= 4 px to each).
        tpBtn.Size = UDim2.fromOffset(140, 44)
        gzBtn.Size = UDim2.fromOffset(140, 44)
        tpBtn.Position = UDim2.new(0, 190, 1, -70)
        gzBtn.Position = UDim2.new(0, 334, 1, -70)
        return
    end
    tpBtn.Size = UDim2.fromOffset(186, 44)
    gzBtn.Size = UDim2.fromOffset(186, 44)
    tpBtn.Position = UDim2.new(0, 16, 1, -88)
    gzBtn.Position = UDim2.new(0, 16, 1, -136)
end
local function hookTeleportCamera()
    if tpCamConn then tpCamConn:Disconnect() end
    local cam = workspace.CurrentCamera
    tpCamConn = cam and cam:GetPropertyChangedSignal("ViewportSize"):Connect(layoutTeleports) or nil
    layoutTeleports()
end
workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(hookTeleportCamera)
hookTeleportCamera()
gzBtn.Parent = gui
do local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 10); c.Parent = gzBtn end
do local st = Instance.new("UIStroke"); st.Color = Color3.fromRGB(140, 215, 165); st.Thickness = 2; st.Parent = gzBtn end
do local ct = Instance.new("UITextSizeConstraint"); ct.MaxTextSize = 16; ct.Parent = gzBtn end

if not RequestTeleportToGatherZone then
    gzBtn.Visible = false
    warn("[HUDController] ไม่มี RequestTeleportToGatherZone — ซ่อนปุ่มไปลานเก็บวัตถุดิบไว้ก่อน")
else
    -- debounce ฝั่ง client 2 วิ ให้ตรงกับ RateLimit "TeleportToGather" ฝั่ง server — server เป็นตัวตัดสินจริง
    local lastGz = 0
    gzBtn.MouseButton1Click:Connect(function()
        local t = os.clock()
        if t - lastGz < 2 then return end
        lastGz = t
        RequestTeleportToGatherZone:FireServer()
    end)
end
