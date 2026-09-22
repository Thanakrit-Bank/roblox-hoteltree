-- แถบสถานะห้อง (BillboardGui ลอยเหนือห้องของเจ้าของ) — ว่าง/มีคนพัก + แถบเวลาพัก + เกรด/เลเวล
-- โชว์เฉพาะตอนเข้าใกล้ (BillboardGui.MaxDistance) · ข้อมูล occupancy จาก SyncGuests
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
-- ⏱ WaitForChild ทุกจุดมี timeout — ของไม่มาใน 10 วิ ให้ warn แล้วหยุด ดีกว่าค้างเงียบทั้งเซสชัน
local WAIT = 10
local function waitFor(parent, name)
    local inst = parent and parent:WaitForChild(name, WAIT)
    if not inst then
        warn(("[RoomStatusController] ไม่พบ %s ใน %s ภายใน %d วิ"):format(name, parent and parent:GetFullName() or "nil", WAIT))
    end
    return inst
end

local Modules = waitFor(RS, "Modules")
local RemotesM = waitFor(Modules, "Remotes")
local RoomDefsM = waitFor(Modules, "RoomDefs")
local GuestDefsM = waitFor(Modules, "GuestDefs")
if not (RemotesM and RoomDefsM and GuestDefsM) then
    warn("[RoomStatusController] โมดูลที่จำเป็นไม่ครบ — หยุดทำงาน (แถบสถานะห้องจะไม่ขึ้น)")
    return
end

-- 📮 remote ทุกตัวผ่านตัวห่อกลาง — timeout+warn อยู่ใน Modules.Remotes จุดเดียว
local Remotes = require(RemotesM)
local SyncGuests = Remotes.get("SyncGuests")
local SyncReserved = Remotes.get("SyncReserved")
if not (SyncGuests and SyncReserved) then
    warn("[RoomStatusController] remote ที่จำเป็นไม่ครบ — หยุดทำงาน (แถบสถานะห้องจะไม่ขึ้น)")
    return
end
local RoomDefs = require(RoomDefsM)
local GuestDefs = require(GuestDefsM)
local player = Players.LocalPlayer

local MAX_DIST = 75
local occByPlot = {}   -- [plotIdx] = { [slotId] = {typeId, checkoutAt, stayTime} }
local resvByPlot = {}  -- [plotIdx] = { [slotId] = true } ห้องที่ถูกจอง (จาก SyncReserved)
local bars = {}        -- [pad] = { gui, gradeLbl, statusLbl, barBg, fill, slotId, plotIdx, conns, roomConn }
-- fwd: makeBar ผูก signal ตั้งแต่ตอนสร้างป้าย จึงต้องประกาศตัวแปรไว้ก่อนของจริงด้านล่าง
local updateBar, update, hookPad

SyncGuests.OnClientEvent:Connect(function(plotIdx, data)
    occByPlot[plotIdx] = data or {}
    if update then update() end   -- 🔔 ข้อมูลแขกมาถึง = วาดป้ายเลย (เดิมรอลูป 0.15 วิ)
end)

SyncReserved.OnClientEvent:Connect(function(plotIdx, data)
    resvByPlot[plotIdx] = data or {}
    if update then update() end
end)

local function makeBar(pad, plotIdx)
    local bb = Instance.new("BillboardGui")
    bb.Name = "RoomStatusBar"; bb.Adornee = pad
    bb.Size = UDim2.fromOffset(180, 67); bb.StudsOffset = Vector3.new(0, 15, 0)
    bb.MaxDistance = MAX_DIST; bb.LightInfluence = 0; bb.AlwaysOnTop = true; bb.Parent = pad
    local frame = Instance.new("Frame"); frame.Size = UDim2.fromScale(1,1)
    frame.BackgroundColor3 = Color3.fromRGB(22,24,32); frame.BackgroundTransparency = 0.1
    frame.BorderSizePixel = 0; frame.Parent = bb
    Instance.new("UICorner", frame).CornerRadius = UDim.new(0,8)
    local stk = Instance.new("UIStroke", frame); stk.Color = Color3.fromRGB(60,64,78); stk.Thickness = 1
    local pd = Instance.new("UIPadding", frame)
    pd.PaddingTop=UDim.new(0,4); pd.PaddingBottom=UDim.new(0,4); pd.PaddingLeft=UDim.new(0,7); pd.PaddingRight=UDim.new(0,7)
    local ll = Instance.new("UIListLayout", frame); ll.Padding=UDim.new(0,2); ll.SortOrder=Enum.SortOrder.LayoutOrder
    local gradeLbl = Instance.new("TextLabel"); gradeLbl.LayoutOrder=1; gradeLbl.Size=UDim2.new(1,0,0,20)
    gradeLbl.BackgroundTransparency=1; gradeLbl.Font=Enum.Font.GothamBold; gradeLbl.TextScaled=true
    gradeLbl.TextColor3=Color3.new(1,1,1); gradeLbl.Parent=frame
    Instance.new("UITextSizeConstraint", gradeLbl).MaxTextSize = 18
    local statusLbl = Instance.new("TextLabel"); statusLbl.LayoutOrder=2; statusLbl.Size=UDim2.new(1,0,0,17)
    statusLbl.BackgroundTransparency=1; statusLbl.Font=Enum.Font.GothamMedium; statusLbl.TextScaled=true; statusLbl.Parent=frame
    Instance.new("UITextSizeConstraint", statusLbl).MaxTextSize = 16
    local barBg = Instance.new("Frame"); barBg.LayoutOrder=3; barBg.Size=UDim2.new(1,0,0,8)
    barBg.BackgroundColor3=Color3.fromRGB(48,52,62); barBg.BorderSizePixel=0; barBg.Parent=frame
    Instance.new("UICorner", barBg).CornerRadius = UDim.new(1,0)
    local fill = Instance.new("Frame"); fill.Size=UDim2.new(1,0,1,0); fill.BackgroundColor3=Color3.fromRGB(120,220,150)
    fill.BorderSizePixel=0; fill.Parent=barBg
    Instance.new("UICorner", fill).CornerRadius = UDim.new(1,0)
    bars[pad] = { gui=bb, gradeLbl=gradeLbl, statusLbl=statusLbl, barBg=barBg, fill=fill,
                  slotId=pad:GetAttribute("SlotId"), plotIdx=plotIdx, conns={} }
    hookPad(pad)                        -- 🔔 ป้ายนี้ขยับตาม signal ของ pad/ห้องของมันเอง
    updateBar(pad, bars[pad])           -- เติมข้อความครั้งแรกทันที (เดิมรอลูปรอบถัดไป)
end

-- ตัด connection ของป้ายที่ถูกทิ้ง — ช่อง/ห้องเกิดดับได้ตลอด ห้ามปล่อยค้าง
local function unhookBar(b)
    for _, c in ipairs(b.conns or {}) do if c then c:Disconnect() end end
    if b.conns then table.clear(b.conns) end
    if b.roomConn then b.roomConn:Disconnect(); b.roomConn = nil end
end

-- ค่าที่ updateBar อ่านจริง: Locked/Grade/Tier ของ pad · การมี-ไม่มีชิ้น Room · attribute Height ของห้อง
function hookPad(pad)
    local b = bars[pad]; if not b then return end
    local function ping() updateBar(pad, bars[pad]) end
    for _, attr in ipairs({"Locked", "Grade", "Tier"}) do
        table.insert(b.conns, pad:GetAttributeChangedSignal(attr):Connect(ping))
    end
    local function hookRoom(room)
        if b.roomConn then b.roomConn:Disconnect(); b.roomConn = nil end
        if room then b.roomConn = room:GetAttributeChangedSignal("Height"):Connect(ping) end
    end
    table.insert(b.conns, pad.ChildAdded:Connect(function(c) if c.Name == "Room" then hookRoom(c); ping() end end))
    table.insert(b.conns, pad.ChildRemoved:Connect(function(c) if c.Name == "Room" then hookRoom(nil); ping() end end))
    hookRoom(pad:FindFirstChild("Room"))
end

local function ownPlot()
    local plots = workspace:FindFirstChild("Plots"); if not plots then return nil end
    for _, p in ipairs(plots:GetChildren()) do
        if p:GetAttribute("OwnerId") == player.UserId then return p end
    end
    return nil
end

local function rescan()
    for pad, b in pairs(bars) do
        if not pad.Parent then unhookBar(b); b.gui:Destroy(); bars[pad] = nil end
    end
    local plot = ownPlot(); if not plot then return end
    local plotIdx = tonumber(plot.Name:match("%d+")) or 0
    local slots = plot:FindFirstChild("Slots"); if not slots then return end
    for _, pad in ipairs(slots:GetChildren()) do
        if pad:IsA("BasePart") and pad:GetAttribute("SlotId") and not bars[pad] then makeBar(pad, plotIdx) end
    end
end

-- อัปเดต "ป้ายเดียว" — ถูกเรียกจาก signal ของค่าที่ป้ายนั้นอ่าน (เดิมไล่ใหม่ทั้งหมดทุก 0.15 วิ)
function updateBar(pad, b)
    do
        if pad and b and pad.Parent then
            local locked = pad:GetAttribute("Locked")
            local grade = pad:GetAttribute("Grade")
            local roomPart = pad:FindFirstChild("Room")
            -- โชว์เฉพาะห้องที่วางแล้ว (มี Grade + โมเดล Room) — ช่องว่าง/ช่องล็อก = ซ่อน
            if locked or not grade or not roomPart then
                b.gui.Enabled = false
            else
                b.gui.Enabled = true
                b.gui.Adornee = roomPart
                local rh = roomPart:GetAttribute("Height") or roomPart.Size.Y   -- ความสูงจริงของห้อง (candy model เป็นลูกของ Room part 1×1×1)
                b.gui.StudsOffset = Vector3.new(0, rh/2 + 3, 0)   -- ลอยเหนือยอดห้อง
                do
                    local def = RoomDefs.Get(grade); local tier = pad:GetAttribute("Tier") or 1
                    b.gradeLbl.Text = string.format("%s · Lv %d", def and def.name or "?", tier)
                    b.gradeLbl.TextColor3 = def and def.color or Color3.new(1,1,1)
                    local occ = occByPlot[b.plotIdx] and occByPlot[b.plotIdx][b.slotId]
                    if occ and occ.checkoutAt then
                        local gt = GuestDefs.Get(occ.typeId)
                        local remain = occ.checkoutAt - os.time(); if remain < 0 then remain = 0 end
                        b.statusLbl.Text = string.format("%s Staying · %ds", gt and gt.emoji or "🔴", math.floor(remain))
                        b.statusLbl.TextColor3 = Color3.fromRGB(255,150,150)
                        b.barBg.Visible = true
                        local frac = (occ.stayTime and occ.stayTime > 0) and (remain / occ.stayTime) or 0
                        b.fill.Size = UDim2.new(math.clamp(frac,0,1), 0, 1, 0)
                        b.fill.BackgroundColor3 = (frac > 0.5 and Color3.fromRGB(120,220,150))
                            or (frac > 0.2 and Color3.fromRGB(240,190,90)) or Color3.fromRGB(230,110,90)
                    elseif resvByPlot[b.plotIdx] and resvByPlot[b.plotIdx][b.slotId] then
                        b.statusLbl.Text = "📋 Reserved"; b.statusLbl.TextColor3 = Color3.fromRGB(240,190,90)
                        b.barBg.Visible = false
                    else
                        b.statusLbl.Text = "🟢 Vacant"; b.statusLbl.TextColor3 = Color3.fromRGB(120,220,150)
                        b.barBg.Visible = false
                    end
                end
            end
        end
    end
end

function update()
    for pad, b in pairs(bars) do updateBar(pad, b) end
end

-- 🔔 เดิม: ลูปไล่ทุกป้ายทุก 0.15 วิ และ rescan ทุก 2 วิ
--    ตอนนี้: ป้ายขยับตาม signal ของค่าที่มันอ่าน (attribute ของ pad/ห้อง + remote SyncGuests/SyncReserved)
--    เหลือ tick วินาทีละครั้งไว้ "เดินเลขถอยหลัง" อย่างเดียว เพราะ os.time() ไม่มี signal ให้ฟัง
--    และแตะเฉพาะป้ายที่ Enabled อยู่ + มีแขกพักจริงเท่านั้น (ป้ายว่าง/ซ่อนอยู่ไม่ถูกแตะ)
task.spawn(function()
    while true do
        task.wait(1)
        for pad, b in pairs(bars) do
            if pad.Parent and b.gui.Enabled then
                local occ = occByPlot[b.plotIdx] and occByPlot[b.plotIdx][b.slotId]
                if occ and occ.checkoutAt then updateBar(pad, b) end
            end
        end
    end
end)

-- โครงสร้างแปลง: ช่องถูกเพิ่ม/รื้อ หรือแปลงเปลี่ยนเจ้าของ = สแกนใหม่ (เดิมโพลทุก 2 วิ)
local plotConns = {}
local function hookOwnPlot()
    for _, c in ipairs(plotConns) do if c then c:Disconnect() end end
    table.clear(plotConns)
    local plot = ownPlot(); if not plot then return end
    local slots = plot:FindFirstChild("Slots"); if not slots then return end
    table.insert(plotConns, slots.ChildAdded:Connect(function() task.defer(rescan) end))
    table.insert(plotConns, slots.ChildRemoved:Connect(function() task.defer(rescan) end))
end

local function onPlotChanged()
    rescan()
    hookOwnPlot()
end

do
    local plots = workspace:WaitForChild("Plots", WAIT)
    if not plots then
        warn("[RoomStatusController] ไม่พบ workspace.Plots ภายใน 10 วิ — แถบสถานะห้องจะไม่ขึ้น")
    else
        local function watchPlot(p) p:GetAttributeChangedSignal("OwnerId"):Connect(onPlotChanged) end
        for _, p in ipairs(plots:GetChildren()) do watchPlot(p) end
        plots.ChildAdded:Connect(function(p) watchPlot(p); onPlotChanged() end)
        plots.ChildRemoved:Connect(onPlotChanged)
    end
end

onPlotChanged()
