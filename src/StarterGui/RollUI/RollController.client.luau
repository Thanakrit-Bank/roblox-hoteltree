local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local NumberFormat = require(RS:WaitForChild("Modules"):WaitForChild("NumberFormat"))
local RoomIconBuilder = require(RS:WaitForChild("Modules"):WaitForChild("RoomIconBuilder"))
local RoomDefs = require(RS:WaitForChild("Modules"):WaitForChild("RoomDefs"))

local Remotes        = RS:WaitForChild("Remotes")
local RequestRoll    = Remotes:WaitForChild("RequestRoll")
local RollResult     = Remotes:WaitForChild("RollResult")
local RequestBuyRoll = Remotes:WaitForChild("RequestBuyRoll")
local SyncData       = Remotes:WaitForChild("SyncData")

local gui = script.Parent
local currentCash = 0
local currentPrice = math.huge

-- ===== UI =====
local dim = Instance.new("Frame")
dim.Name = "Dim"; dim.Size = UDim2.fromScale(1,1)
dim.BackgroundColor3 = Color3.new(0,0,0); dim.BackgroundTransparency = 0.45
dim.Visible = false; dim.Parent = gui

local panel = Instance.new("Frame")
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.Position = UDim2.fromScale(0.5, 0.5)
panel.Size = UDim2.new(0.85, 0, 0.6, 0)
panel.BackgroundColor3 = Color3.fromRGB(26, 30, 38)
panel.BorderSizePixel = 0; panel.Parent = dim
do
    local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0,18); c.Parent = panel
    local s = Instance.new("UIStroke"); s.Color = Color3.fromRGB(255,215,120); s.Thickness = 2; s.Transparency = 0.4; s.Parent = panel
    local sc = Instance.new("UISizeConstraint"); sc.MaxSize = Vector2.new(440, 480); sc.MinSize = Vector2.new(260, 320); sc.Parent = panel
    local pad = Instance.new("UIPadding")
    pad.PaddingTop = UDim.new(0,14); pad.PaddingBottom = UDim.new(0,14)
    pad.PaddingLeft = UDim.new(0,14); pad.PaddingRight = UDim.new(0,14); pad.Parent = panel
end

local title = Instance.new("TextLabel")
title.BackgroundTransparency = 1
title.Size = UDim2.new(1, -40, 0, 32)
title.Font = Enum.Font.GothamBold
title.Text = "🎲 Roll Room"
title.TextColor3 = Color3.fromRGB(255,225,130)
title.TextXAlignment = Enum.TextXAlignment.Left
title.TextScaled = true; title.Parent = panel

local closeBtn = Instance.new("TextButton")
closeBtn.AnchorPoint = Vector2.new(1,0)
closeBtn.Position = UDim2.new(1,0,0,0); closeBtn.Size = UDim2.new(0,32,0,32)
closeBtn.Font = Enum.Font.GothamBold; closeBtn.Text = "X"
closeBtn.TextColor3 = Color3.new(1,1,1); closeBtn.TextScaled = true
closeBtn.BackgroundColor3 = Color3.fromRGB(180,60,60); closeBtn.Parent = panel
do local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0,10); c.Parent = closeBtn end

-- การ์ดผลสุ่ม
local card = Instance.new("Frame")
card.Position = UDim2.new(0,0,0,42)
card.Size = UDim2.new(1,0,1,-110)
card.BackgroundColor3 = Color3.fromRGB(38,43,54)
card.BorderSizePixel = 0; card.Parent = panel
do local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0,14); c.Parent = card end

local colorBar = Instance.new("Frame")
colorBar.Name = "ColorBar"
colorBar.Size = UDim2.new(1,0,0,10)
colorBar.BackgroundColor3 = Color3.fromRGB(150,165,180)
colorBar.BorderSizePixel = 0; colorBar.Parent = card
do local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0,14); c.Parent = colorBar end

-- กรอบแสดงโมเดลห้องจริงที่สุ่มได้ (ViewportFrame ใส่เข้าไปตอนได้ผลสุ่ม)
local iconFrame = Instance.new("Frame")
iconFrame.Name = "IconFrame"; iconFrame.AnchorPoint = Vector2.new(0.5,0)
iconFrame.Position = UDim2.new(0.5,0,0,16); iconFrame.Size = UDim2.new(0.82,0,0.4,0)
iconFrame.BackgroundColor3 = Color3.fromRGB(20,22,28); iconFrame.BorderSizePixel = 0; iconFrame.Parent = card
do local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0,12); c.Parent = iconFrame end
local currentViewport = nil
-- ป้าย 🎲 หมุนระหว่างสุ่ม + เส้นเรืองแสงตอนเผยผล
local spinLbl = Instance.new("TextLabel")
spinLbl.Name = "Spin"; spinLbl.Size = UDim2.fromScale(1,1); spinLbl.BackgroundTransparency = 1
spinLbl.Font = Enum.Font.GothamBold; spinLbl.Text = "🎲"; spinLbl.TextScaled = true; spinLbl.Visible = false; spinLbl.Parent = iconFrame
local iconGlow = Instance.new("UIStroke"); iconGlow.Color = Color3.new(1,1,1); iconGlow.Thickness = 0; iconGlow.Transparency = 1; iconGlow.Parent = iconFrame

local nameLbl = Instance.new("TextLabel")
nameLbl.BackgroundTransparency = 1
nameLbl.Position = UDim2.new(0,0,0.44,0); nameLbl.Size = UDim2.new(1,0,0.13,0)
nameLbl.Font = Enum.Font.GothamBold; nameLbl.Text = "Press to Roll!"
nameLbl.TextColor3 = Color3.new(1,1,1); nameLbl.TextScaled = true; nameLbl.Parent = card

local chanceLbl = Instance.new("TextLabel")
chanceLbl.BackgroundTransparency = 1
chanceLbl.Position = UDim2.new(0,0,0.58,0); chanceLbl.Size = UDim2.new(1,0,0.1,0)
chanceLbl.Font = Enum.Font.GothamMedium; chanceLbl.Text = ""
chanceLbl.TextColor3 = Color3.fromRGB(200,200,210); chanceLbl.TextScaled = true; chanceLbl.Parent = card

local incomeLbl = Instance.new("TextLabel")
incomeLbl.BackgroundTransparency = 1
incomeLbl.Position = UDim2.new(0,0,0.69,0); incomeLbl.Size = UDim2.new(1,0,0.1,0)
incomeLbl.Font = Enum.Font.GothamBold; incomeLbl.Text = ""
incomeLbl.TextColor3 = Color3.fromRGB(150,220,160); incomeLbl.TextScaled = true; incomeLbl.Parent = card

local priceLbl = Instance.new("TextLabel")
priceLbl.BackgroundTransparency = 1
priceLbl.Position = UDim2.new(0,0,0.8,0); priceLbl.Size = UDim2.new(1,0,0.1,0)
priceLbl.Font = Enum.Font.GothamBold; priceLbl.Text = ""
priceLbl.TextColor3 = Color3.fromRGB(255,225,130); priceLbl.TextScaled = true; priceLbl.Parent = card

-- ปุ่มล่าง
local rerollBtn = Instance.new("TextButton")
rerollBtn.AnchorPoint = Vector2.new(0,1)
rerollBtn.Position = UDim2.new(0,0,1,0); rerollBtn.Size = UDim2.new(0.48,0,0,52)
rerollBtn.Font = Enum.Font.GothamBold; rerollBtn.Text = "Reroll (Free)"
rerollBtn.TextColor3 = Color3.new(1,1,1); rerollBtn.TextScaled = true
rerollBtn.BackgroundColor3 = Color3.fromRGB(70,120,200); rerollBtn.Parent = panel
do local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0,12); c.Parent = rerollBtn
   local p = Instance.new("UIPadding"); p.PaddingLeft=UDim.new(0,6); p.PaddingRight=UDim.new(0,6); p.Parent = rerollBtn end

local buyBtn = Instance.new("TextButton")
buyBtn.AnchorPoint = Vector2.new(1,1)
buyBtn.Position = UDim2.new(1,0,1,0); buyBtn.Size = UDim2.new(0.48,0,0,52)
buyBtn.Font = Enum.Font.GothamBold; buyBtn.Text = "Buy"
buyBtn.TextColor3 = Color3.new(1,1,1); buyBtn.TextScaled = true
buyBtn.BackgroundColor3 = Color3.fromRGB(70,170,90); buyBtn.Parent = panel
do local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0,12); c.Parent = buyBtn
   local p = Instance.new("UIPadding"); p.PaddingLeft=UDim.new(0,6); p.PaddingRight=UDim.new(0,6); p.Parent = buyBtn end

-- ===== ตรรกะ =====
local function refreshBuy()
    local afford = currentCash >= currentPrice
    buyBtn.AutoButtonColor = afford
    buyBtn.Active = afford
    buyBtn.BackgroundColor3 = afford and Color3.fromRGB(70,170,90) or Color3.fromRGB(80,80,90)
    buyBtn.Text = afford and ("Buy  $" .. NumberFormat.Abbreviate(currentPrice)) or "Not enough $"
end

-- แอนิเมชันสุ่ม (gacha): หมุนสุ่มสี/ชื่อเร็ว→ช้า แล้วเผยผลจริง (pop + เรืองแสงตามความหายาก)
local animToken = 0
local function playRollAnim(data, token)
    if currentViewport then currentViewport:Destroy(); currentViewport = nil end
    currentPrice = math.huge   -- กันกดซื้อระหว่างหมุน
    spinLbl.Visible = true; spinLbl.Rotation = 0
    incomeLbl.Text = ""; priceLbl.Text = ""; chanceLbl.Text = ""; nameLbl.Text = "🎲 Rolling..."
    rerollBtn.Active = false; rerollBtn.AutoButtonColor = false
    buyBtn.Active = false; buyBtn.AutoButtonColor = false; buyBtn.BackgroundColor3 = Color3.fromRGB(80,80,90); buyBtn.Text = "..."
    iconGlow.Thickness = 0; iconGlow.Transparency = 1
    if not dim.Visible then dim.Visible = true end

    -- หมุนสุ่ม: cycle สี/ชื่อเกรดสุ่ม เร็ว→ช้า (ease-out)
    local t, interval, rot = 0, 0.035, 0
    while t < 1.15 do
        if animToken ~= token then return end
        local g = RoomDefs.Get(math.random(1, 9))
        if g then colorBar.BackgroundColor3 = g.color; nameLbl.Text = "🎲 " .. g.name end
        rot = rot + 42; spinLbl.Rotation = rot
        task.wait(interval)
        t = t + interval
        interval = math.min(interval * 1.16, 0.2)
    end
    if animToken ~= token then return end

    -- เผยผลจริง
    spinLbl.Visible = false
    colorBar.BackgroundColor3 = data.color
    nameLbl.Text = data.name
    chanceLbl.Text = string.format("%s  •  Chance %.1f%%", data.modelName or "", data.chance)
    incomeLbl.Text = "+$" .. NumberFormat.Abbreviate(data.income) .. "/s"
    priceLbl.Text = "Price $" .. NumberFormat.Abbreviate(data.price)
    currentPrice = data.price
    local vpOk, vp = pcall(function() return RoomIconBuilder.Create(iconFrame, data.modelId) end)
    if vpOk then currentViewport = vp end

    -- pop กรอบไอคอน
    iconFrame.Size = UDim2.new(0.6,0,0.28,0)
    TweenService:Create(iconFrame, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {Size = UDim2.new(0.82,0,0.4,0)}):Play()
    -- เรืองแสงตามความหายาก (chance ต่ำ = แรง/นาน)
    local rare = math.clamp((30 - (data.chance or 30)) / 30, 0, 1)
    iconGlow.Color = data.color
    iconGlow.Transparency = 0
    iconGlow.Thickness = 3 + rare * 8
    TweenService:Create(iconGlow, TweenInfo.new(0.6 + rare * 0.7), { Thickness = 0, Transparency = 1 }):Play()

    rerollBtn.Active = true; rerollBtn.AutoButtonColor = true
    refreshBuy()
end

RollResult.OnClientEvent:Connect(function(data)
    animToken += 1
    task.spawn(playRollAnim, data, animToken)
end)

SyncData.OnClientEvent:Connect(function(data)
    if data.Cash ~= nil then
        currentCash = data.Cash
        if dim.Visible then refreshBuy() end
    end
end)

rerollBtn.MouseButton1Click:Connect(function() RequestRoll:FireServer() end)
buyBtn.MouseButton1Click:Connect(function()
    if currentCash >= currentPrice then RequestBuyRoll:FireServer() end
end)
closeBtn.MouseButton1Click:Connect(function() dim.Visible = false end)
