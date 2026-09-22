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

local toastQueue = {}
local showing = false
local function runToast()
    if showing then return end
    local msg = table.remove(toastQueue, 1)
    if not msg then return end
    showing = true
    toast.Text = msg
    TweenService:Create(toast, TweenInfo.new(0.3), {BackgroundTransparency = 0.1, TextTransparency = 0}):Play()
    task.delay(2.6, function()
        TweenService:Create(toast, TweenInfo.new(0.4), {BackgroundTransparency = 1, TextTransparency = 1}):Play()
        task.wait(0.5)
        showing = false
        runToast()
    end)
end

Notify.OnClientEvent:Connect(function(msg)
    table.insert(toastQueue, tostring(msg))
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
