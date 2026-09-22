local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local PPS = game:GetService("ProximityPromptService")

-- ⏱ WaitForChild ทุกจุดมี timeout — ของไม่มาใน 10 วิ ให้ warn แล้วหยุด ดีกว่าค้างเงียบทั้งเซสชัน
local WAIT = 10
local function waitFor(parent, name)
    local inst = parent and parent:WaitForChild(name, WAIT)
    if not inst then
        warn(("[RoomManageController] ไม่พบ %s ใน %s ภายใน %d วิ"):format(name, parent and parent:GetFullName() or "nil", WAIT))
    end
    return inst
end

local Modules = waitFor(RS, "Modules")
local ConfigM = waitFor(Modules, "Config")
local RoomDefsM = waitFor(Modules, "RoomDefs")
local RoomModelDefsM = waitFor(Modules, "RoomModelDefs")
local EconomyM = waitFor(Modules, "Economy")
local NumberFormatM = waitFor(Modules, "NumberFormat")
local UILifeM = waitFor(Modules, "UILifecycle")   -- 🔁 ตัวช่วยปิด UI ตอนตาย/เกิดใหม่ (ไม่มีก็ยังเปิดแผงได้)

local Remotes = waitFor(RS, "Remotes")
local RequestUpgrade = waitFor(Remotes, "RequestUpgrade")
local RequestSell = waitFor(Remotes, "RequestSell")
local SyncData = waitFor(Remotes, "SyncData")
if not (ConfigM and RoomDefsM and RoomModelDefsM and EconomyM and NumberFormatM
    and RequestUpgrade and RequestSell and SyncData) then
    warn("[RoomManageController] ของที่จำเป็นไม่ครบ — หยุดทำงาน (แผงจัดการห้องจะไม่เปิด)")
    return
end
local Config = require(ConfigM)
local RoomDefs = require(RoomDefsM)
local RoomModelDefs = require(RoomModelDefsM)
local Economy = require(EconomyM)
local NumberFormat = require(NumberFormatM)
local UILifecycle = UILifeM and require(UILifeM)

local player = Players.LocalPlayer
local gui = script.Parent

local currentCash = Config.StartingCash
local openPad = nil
local attrConns = {}
local sellConfirm = false
local sellResetToken = 0

-- ===== window (auto height) =====
local window = Instance.new("Frame")
window.Name = "Window"; window.AnchorPoint = Vector2.new(0.5,0.5)
window.Position = UDim2.fromScale(0.5,0.5); window.Size = UDim2.fromOffset(330, 0)
window.AutomaticSize = Enum.AutomaticSize.Y
window.BackgroundColor3 = Color3.fromRGB(28,30,38); window.BorderSizePixel = 0
window.Visible = false; window.Parent = gui
do
    local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,14); c.Parent=window
    local s=Instance.new("UIStroke"); s.Color=Color3.fromRGB(70,75,90); s.Thickness=1.5; s.Parent=window
    local p=Instance.new("UIPadding"); p.PaddingTop=UDim.new(0,16); p.PaddingBottom=UDim.new(0,16); p.PaddingLeft=UDim.new(0,16); p.PaddingRight=UDim.new(0,16); p.Parent=window
    local l=Instance.new("UIListLayout"); l.SortOrder=Enum.SortOrder.LayoutOrder; l.Padding=UDim.new(0,7); l.HorizontalAlignment=Enum.HorizontalAlignment.Center; l.Parent=window
end

local function lbl(order,h,font,color,maxText)
    local l=Instance.new("TextLabel"); l.LayoutOrder=order; l.Size=UDim2.new(1,0,0,h)
    l.BackgroundTransparency=1; l.Font=font; l.TextScaled=true; l.Text=""; l.TextColor3=color; l.Parent=window
    local cc=Instance.new("UITextSizeConstraint"); cc.MaxTextSize=maxText; cc.Parent=l
    return l
end
local title = lbl(1,28,Enum.Font.GothamBold,Color3.new(1,1,1),22)
local subtitle = lbl(2,18,Enum.Font.Gotham,Color3.fromRGB(180,185,200),14)
local incomeLabel = lbl(3,22,Enum.Font.GothamMedium,Color3.fromRGB(120,220,150),16)

local function makeButton(name,order,color,h)
    local b=Instance.new("TextButton"); b.Name=name; b.LayoutOrder=order; b.Size=UDim2.new(1,0,0,h)
    b.BackgroundColor3=color; b.Font=Enum.Font.GothamBold; b.TextScaled=true; b.Text=""; b.TextColor3=Color3.new(1,1,1); b.BorderSizePixel=0; b.Parent=window
    local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,10); c.Parent=b
    local cc=Instance.new("UITextSizeConstraint"); cc.MaxTextSize=16; cc.Parent=b
    local p=Instance.new("UIPadding"); p.PaddingLeft=UDim.new(0,8); p.PaddingRight=UDim.new(0,8); p.Parent=b
    return b
end

local upgradeBtn = makeButton("Upgrade", 50, Color3.fromRGB(64,132,220), 48)
local sellBtn = makeButton("Sell", 51, Color3.fromRGB(196,86,72), 44)
local closeBtn = makeButton("Close", 52, Color3.fromRGB(70,74,86), 32)
closeBtn.Text = "Close"

local function disconnectAttrs()
    for _,c in ipairs(attrConns) do c:Disconnect() end
    table.clear(attrConns)
end
local function close()
    disconnectAttrs(); openPad=nil; sellConfirm=false; window.Visible=false
end

local function render()
    if not openPad then return end
    local grade = openPad:GetAttribute("Grade")
    if not grade then close(); return end
    local tier = openPad:GetAttribute("Tier") or 1
    local modelId = openPad:GetAttribute("ModelId")
    local def = RoomDefs.Get(grade)
    if not def then close(); return end

    title.Text = def.name; title.TextColor3 = def.color
    local mdef = RoomModelDefs.Get(modelId)
    local themePrefix = mdef and (mdef.theme.." "..mdef.roomType.." • ") or ""
    subtitle.Text = string.format("%sLevel %d / %d", themePrefix, tier, RoomDefs.MaxTier)
    incomeLabel.Text = string.format("Income +$%s/s", NumberFormat.Abbreviate(Economy.RoomIncome(def, tier)))

    -- upgrade
    if tier >= RoomDefs.MaxTier then
        upgradeBtn.Text="Max Level (MAX)"; upgradeBtn.BackgroundColor3=Color3.fromRGB(80,84,96); upgradeBtn.AutoButtonColor=false; upgradeBtn.Active=false
    else
        local cost = Economy.UpgradeCost(def, tier)
        upgradeBtn.Text=string.format("Upgrade → Level %d    $%s", tier+1, NumberFormat.Abbreviate(cost))
        upgradeBtn.Active=true; upgradeBtn.AutoButtonColor=true
        upgradeBtn.BackgroundColor3 = (currentCash>=cost) and Color3.fromRGB(64,132,220) or Color3.fromRGB(90,96,110)
    end

    -- sell
    local value = Economy.SellValue(def, tier, Config.SellRefundRate)
    if sellConfirm then
        sellBtn.Text=string.format("Press again to confirm  +$%s", NumberFormat.Abbreviate(value)); sellBtn.BackgroundColor3=Color3.fromRGB(225,70,60)
    else
        sellBtn.Text=string.format("Sell  +$%s", NumberFormat.Abbreviate(value)); sellBtn.BackgroundColor3=Color3.fromRGB(196,86,72)
    end

end

local function open(pad)
    disconnectAttrs(); openPad=pad; sellConfirm=false; window.Visible=true; render()
    for _, attr in ipairs({"Tier"}) do
        table.insert(attrConns, pad:GetAttributeChangedSignal(attr):Connect(render))
    end
    table.insert(attrConns, pad:GetAttributeChangedSignal("Grade"):Connect(function()
        if not openPad then return end
        if openPad:GetAttribute("Grade")==nil then close() else render() end
    end))
end

PPS.PromptTriggered:Connect(function(prompt, plr)
    if prompt.Name ~= "ManagePrompt" then return end
    local pad = prompt.Parent
    if not pad then return end
    local plot = pad.Parent and pad.Parent.Parent
    if plot and plot:GetAttribute("OwnerId") == player.UserId then open(pad) end
end)

upgradeBtn.MouseButton1Click:Connect(function()
    if not openPad or not upgradeBtn.Active then return end
    RequestUpgrade:FireServer(openPad:GetAttribute("SlotId"))
end)
sellBtn.MouseButton1Click:Connect(function()
    if not openPad then return end
    if not sellConfirm then
        sellConfirm=true; sellResetToken+=1; local t=sellResetToken; render()
        task.delay(3,function() if t==sellResetToken and sellConfirm then sellConfirm=false; render() end end)
    else
        sellConfirm=false; RequestSell:FireServer(openPad:GetAttribute("SlotId"))
    end
end)
closeBtn.MouseButton1Click:Connect(close)

SyncData.OnClientEvent:Connect(function(d)
    if d and d.Cash then currentCash=d.Cash; if window.Visible then render() end end
end)

-- 💀 ตาย/เกิดใหม่ = ปิดเอง ใช้ close() ตัวเดิม (ตัด attrConns + ล้าง openPad/sellConfirm ครบอยู่แล้ว)
if UILifecycle then UILifecycle.bindClose(close) end

