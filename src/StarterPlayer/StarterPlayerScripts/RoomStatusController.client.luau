-- แถบสถานะห้อง (BillboardGui ลอยเหนือห้องของเจ้าของ) — ว่าง/มีคนพัก + แถบเวลาพัก + เกรด/เลเวล
-- โชว์เฉพาะตอนเข้าใกล้ (BillboardGui.MaxDistance) · ข้อมูล occupancy จาก SyncGuests
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local Modules = RS:WaitForChild("Modules")
local RoomDefs = require(Modules:WaitForChild("RoomDefs"))
local GuestDefs = require(Modules:WaitForChild("GuestDefs"))
local Remotes = RS:WaitForChild("Remotes")
local SyncGuests = Remotes:WaitForChild("SyncGuests")
local player = Players.LocalPlayer

local MAX_DIST = 75
local occByPlot = {}   -- [plotIdx] = { [slotId] = {typeId, checkoutAt, stayTime} }
local resvByPlot = {}  -- [plotIdx] = { [slotId] = true } ห้องที่ถูกจอง (จาก SyncReserved)
local bars = {}        -- [pad] = { gui, gradeLbl, statusLbl, barBg, fill, slotId, plotIdx }

SyncGuests.OnClientEvent:Connect(function(plotIdx, data)
    occByPlot[plotIdx] = data or {}
end)

local SyncReserved = Remotes:WaitForChild("SyncReserved")
SyncReserved.OnClientEvent:Connect(function(plotIdx, data)
    resvByPlot[plotIdx] = data or {}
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
                  slotId=pad:GetAttribute("SlotId"), plotIdx=plotIdx }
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
        if not pad.Parent then b.gui:Destroy(); bars[pad] = nil end
    end
    local plot = ownPlot(); if not plot then return end
    local plotIdx = tonumber(plot.Name:match("%d+")) or 0
    local slots = plot:FindFirstChild("Slots"); if not slots then return end
    for _, pad in ipairs(slots:GetChildren()) do
        if pad:IsA("BasePart") and pad:GetAttribute("SlotId") and not bars[pad] then makeBar(pad, plotIdx) end
    end
end

local function update()
    for pad, b in pairs(bars) do
        if pad.Parent then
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

task.spawn(function()
    local t = 0
    while true do
        update()
        t += 0.15
        if t >= 2 then t = 0; rescan() end
        task.wait(0.15)
    end
end)
rescan()
