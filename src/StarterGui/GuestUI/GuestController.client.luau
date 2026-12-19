local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

-- ⏱ WaitForChild ทุกจุดมี timeout — ของไม่มาใน 10 วิ ให้ warn แล้วหยุด ดีกว่าค้างเงียบทั้งเซสชัน
local WAIT = 10
local function waitFor(parent, name)
    local inst = parent and parent:WaitForChild(name, WAIT)
    if not inst then
        warn(("[GuestController] ไม่พบ %s ใน %s ภายใน %d วิ"):format(name, parent and parent:GetFullName() or "nil", WAIT))
    end
    return inst
end

local Remotes = waitFor(RS, "Remotes")
local GuestPaid = waitFor(Remotes, "GuestPaid")
local SyncData  = waitFor(Remotes, "SyncData")
local RoomDefsModule = waitFor(waitFor(RS, "Modules"), "RoomDefs")
if not (GuestPaid and SyncData and RoomDefsModule) then
    warn("[GuestController] ของที่จำเป็นไม่ครบ — หยุดทำงาน (ป้ายจ่ายเงินแขกจะไม่เด้ง)")
    return
end
local RoomDefs = require(RoomDefsModule)
local NumberFormat = require(RS:WaitForChild("Modules"):WaitForChild("NumberFormat"))

local player = Players.LocalPlayer
local gui = script.Parent

-- ===== checkout pop-up (floating +$XX ตรงกลาง) =====
local playerGui = waitFor(player, "PlayerGui")
if not playerGui then
    warn("[GuestController] ไม่พบ PlayerGui — หยุดทำงาน")
    return
end
local popLayer = Instance.new("ScreenGui"); popLayer.Name="GuestPopLayer"; popLayer.ResetOnSpawn=false; popLayer.DisplayOrder=800; popLayer.Parent=playerGui

-- Spec B: จอเตี้ยและมี HUD.Toast โชว์อยู่จริง (เช่น 2 บรรทัด 68 px) → เลื่อนป้ายทั้งคู่ลงด้วย holder ให้ขอบบนตัวหนังสือหลักห่างขอบล่าง toast ≥ 8 px ตลอดการลอย
local function toastHolder()
    local hud = playerGui:FindFirstChild("ToastLayer") or playerGui:FindFirstChild("HUD")   -- BAG3-EQFULL-PLOTSHOP: HUDController moves Toast into ToastLayer
    -- BAG3-PH2-FIX: the pop goes below the lowest visible toast row (row 1 Toast, row 2 GuestToast)
    if not (hud and hud:IsA("ScreenGui") and hud.Enabled) then return nil end
    local bottom = nil
    for _, name in ipairs({"Toast", "GuestToast"}) do
        local row = hud:FindFirstChild(name)
        if row and row:IsA("TextLabel") and row.Visible and row.TextTransparency < 1 then
            local b = row.AbsolutePosition.Y + row.AbsoluteSize.Y - popLayer.AbsolutePosition.Y
            if not bottom or b > bottom then bottom = b end
        end
    end
    if not bottom then return nil end
    local dy = math.ceil(bottom + 8 + 14 - 96)  -- 96 = จุดสูงสุดของศูนย์กลางป้ายหลัก, 14 = ครึ่งความสูง TextBounds จริง 28
    if dy <= 0 then return nil end
    local h = Instance.new("Frame"); h.Name="CheckoutPopHolder"; h.BackgroundTransparency=1; h.Size=UDim2.fromScale(1,1); h.Position=UDim2.fromOffset(0,dy); h.Parent=popLayer
    return h
end

-- Spec A: แขกยังอยู่ใน Workspace → ป้ายสองบรรทัดเดิมลอยเหนือหัวแขก (BillboardGui ใต้ PlayerGui, Adornee = Head/PrimaryPart)
local function guestAnchor(guest)
    if typeof(guest) ~= "Instance" or not guest:IsA("Model") or not guest:IsDescendantOf(workspace) then return nil end
    local head = guest:FindFirstChild("Head")
    if head and head:IsA("BasePart") then return head end
    return guest.PrimaryPart
end

-- fix1: GuestBB ที่ป้ายเหนือหัวซ่อนอยู่ (ฝั่ง client) { n = ป้ายที่ยังลอย, want = ค่า Enabled ล่าสุดจาก server, conn }
local tagHold = {}

local function showAboveGuest(data, part)
    local bb = Instance.new("BillboardGui"); bb.Name="CheckoutPopGuest"; bb.ResetOnSpawn=false
    bb.Size=UDim2.fromOffset(320,96); bb.StudsOffsetWorldSpace=Vector3.new(0,2.5,0)
    bb.AlwaysOnTop=true; bb.LightInfluence=0; bb.Adornee=part
    local lbl = Instance.new("TextLabel")
    lbl.AnchorPoint=Vector2.new(0.5,0.5); lbl.Position=UDim2.new(0.5,0,0,52)
    lbl.Size=UDim2.fromOffset(320,48); lbl.BackgroundTransparency=1
    lbl.Font=Enum.Font.GothamBold; lbl.TextSize=24; lbl.TextColor3=Color3.fromRGB(120,220,150)
    lbl.TextStrokeColor3=Color3.fromRGB(15,15,20); lbl.TextStrokeTransparency=0
    lbl.Text=string.format("%s +$%s", data.emoji, NumberFormat.Abbreviate(tonumber(data.amount) or 0))
    lbl.Parent=bb
    do local cc=Instance.new("UITextSizeConstraint"); cc.MaxTextSize=28; cc.Parent=lbl end
    local sub = Instance.new("TextLabel")
    sub.AnchorPoint=Vector2.new(0.5,0.5); sub.Position=UDim2.new(0.5,0,0,76)
    sub.Size=UDim2.fromOffset(280,22); sub.BackgroundTransparency=1
    sub.Font=Enum.Font.GothamMedium; sub.TextSize=14; sub.TextColor3=Color3.fromRGB(200,210,230)
    sub.TextStrokeColor3=Color3.fromRGB(15,15,20); sub.TextStrokeTransparency=0
    local roomDef = RoomDefs.Get(data.grade)
    sub.Text=string.format("%s checked out (Room %s)", data.name, roomDef and roomDef.name or "?")
    sub.Parent=bb
    bb.Parent=playerGui
    local tag = data.guest:FindFirstChild("GuestBB", true)
    local hold = tag and tag:IsA("BillboardGui") and tagHold[tag] or nil
    if tag and tag:IsA("BillboardGui") and not hold then
        hold = { n = 0, want = tag.Enabled }
        tagHold[tag] = hold
        tag.Enabled = false
        hold.conn = tag:GetPropertyChangedSignal("Enabled"):Connect(function()
            if tag.Enabled then hold.want = true; tag.Enabled = false end
        end)
    end
    if hold then hold.n += 1 end
    local ti = TweenInfo.new(1.2, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
    TweenService:Create(lbl, ti, {Position=UDim2.new(0.5,0,0,28), TextTransparency=1}):Play()
    TweenService:Create(sub, ti, {Position=UDim2.new(0.5,0,0,52), TextTransparency=1}):Play()
    task.delay(1.3, function() bb:Destroy() end)
    if hold then task.delay(1.3, function()
        hold.n -= 1
        if hold.n > 0 then return end
        hold.conn:Disconnect(); tagHold[tag] = nil
        if hold.want and tag.Parent then tag.Enabled = true end
    end) end
end

local function showCheckout(data)
    local guestPart = guestAnchor(data.guest)
    if guestPart then showAboveGuest(data, guestPart); return end
    local short = popLayer.AbsoluteSize.Y < 500  -- จอเตี้ย (มือถือแนวนอน): ใช้ pixel ให้ป้ายลอยไม่ถึงขอบล่าง HUD.Toast (y 76)
    local lbl = Instance.new("TextLabel")
    lbl.AnchorPoint=Vector2.new(0.5,0.5); lbl.Position=short and UDim2.new(0.5,0,0,104) or UDim2.new(0.5,0,0.30,0)
    lbl.Size=UDim2.fromOffset(320,48); lbl.BackgroundTransparency=1
    lbl.Font=Enum.Font.GothamBold; lbl.TextSize=24; lbl.TextColor3=Color3.fromRGB(120,220,150)
    lbl.TextStrokeColor3=Color3.fromRGB(15,15,20); lbl.TextStrokeTransparency=0
    lbl.Text=string.format("%s +$%s", data.emoji, NumberFormat.Abbreviate(tonumber(data.amount) or 0))
    lbl.Parent=popLayer
    local holder = short and toastHolder() or nil
    if holder then lbl.Parent=holder end
    do local cc=Instance.new("UITextSizeConstraint"); cc.MaxTextSize=28; cc.Parent=lbl end

    -- sub label
    local sub = Instance.new("TextLabel")
    sub.AnchorPoint=Vector2.new(0.5,0.5); sub.Position=short and UDim2.new(0.5,0,0,124) or UDim2.new(0.5,0,0.36,0)
    sub.Size=UDim2.fromOffset(280,22); sub.BackgroundTransparency=1
    sub.Font=Enum.Font.GothamMedium; sub.TextSize=14; sub.TextColor3=Color3.fromRGB(200,210,230)
    sub.TextStrokeColor3=Color3.fromRGB(15,15,20); sub.TextStrokeTransparency=0
    local roomDef = RoomDefs.Get(data.grade)
    sub.Text=string.format("%s checked out (Room %s)", data.name, roomDef and roomDef.name or "?")
    sub.Parent=popLayer
    if holder then sub.Parent=holder end

    -- float up + fade
    TweenService:Create(lbl, TweenInfo.new(1.2, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
        Position=short and UDim2.new(0.5,0,0,96) or UDim2.new(0.5,0,0.20,0), TextTransparency=1
    }):Play()
    TweenService:Create(sub, TweenInfo.new(1.2, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
        Position=short and UDim2.new(0.5,0,0,116) or UDim2.new(0.5,0,0.26,0), TextTransparency=1
    }):Play()
    task.delay(1.3, function() lbl:Destroy(); sub:Destroy() end)
    if holder then task.delay(1.3, function() holder:Destroy() end) end
end

GuestPaid.OnClientEvent:Connect(showCheckout)
