-- Popup ยืนยันอัปเกรดต้นไม้ (เด้งเมื่อเหยียบแท่นเหยียบอัปเกรด)
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local Remotes = RS:WaitForChild("Remotes")
local ShowTreeUpgrade = Remotes:WaitForChild("ShowTreeUpgrade")
local ConfirmTreeUpgrade = Remotes:WaitForChild("ConfirmTreeUpgrade")
local NumberFormat = require(RS:WaitForChild("Modules"):WaitForChild("NumberFormat"))

local gui = script.Parent   -- ScreenGui TreeUpgradeUI

local dim = Instance.new("Frame")
dim.Name = "Dim"; dim.Size = UDim2.fromScale(1,1); dim.BackgroundColor3 = Color3.new(0,0,0)
dim.BackgroundTransparency = 0.45; dim.Visible = false; dim.ZIndex = 1; dim.Parent = gui

local panel = Instance.new("Frame")
panel.Name = "Panel"; panel.AnchorPoint = Vector2.new(0.5,0.5); panel.Position = UDim2.fromScale(0.5,0.5)
panel.Size = UDim2.fromOffset(440, 360); panel.BackgroundColor3 = Color3.fromRGB(38,32,50); panel.ZIndex = 2; panel.Parent = dim
Instance.new("UICorner", panel).CornerRadius = UDim.new(0,16)
local stroke = Instance.new("UIStroke", panel); stroke.Color = Color3.fromRGB(120,90,200); stroke.Thickness = 2

local title = Instance.new("TextLabel")
title.BackgroundTransparency = 1; title.Size = UDim2.new(1,-20,0,50); title.Position = UDim2.fromOffset(10,12)
title.Font = Enum.Font.GothamBold; title.TextScaled = true; title.TextColor3 = Color3.fromRGB(255,220,120)
title.Text = "🌳 Upgrade Tree"; title.ZIndex = 3; title.Parent = panel

local sub = Instance.new("TextLabel")
sub.Name = "Sub"; sub.BackgroundTransparency = 1; sub.Size = UDim2.new(1,-20,0,32); sub.Position = UDim2.fromOffset(10,62)
sub.Font = Enum.Font.GothamMedium; sub.TextScaled = true; sub.TextColor3 = Color3.fromRGB(230,230,240); sub.ZIndex = 3; sub.Parent = panel

local cond = Instance.new("Frame")
cond.Name = "Cond"; cond.BackgroundTransparency = 1; cond.Size = UDim2.new(1,-40,0,150); cond.Position = UDim2.fromOffset(20,102); cond.ZIndex = 3; cond.Parent = panel
local layout = Instance.new("UIListLayout", cond); layout.Padding = UDim.new(0,8); layout.SortOrder = Enum.SortOrder.LayoutOrder

local function makeRow(order)
    local l = Instance.new("TextLabel")
    l.BackgroundColor3 = Color3.fromRGB(48,42,62); l.Size = UDim2.new(1,0,0,40); l.Font = Enum.Font.GothamMedium
    l.TextScaled = true; l.TextColor3 = Color3.fromRGB(255,255,255); l.TextXAlignment = Enum.TextXAlignment.Left
    l.LayoutOrder = order; l.ZIndex = 3; l.Parent = cond
    Instance.new("UICorner", l).CornerRadius = UDim.new(0,8)
    local p = Instance.new("UIPadding", l); p.PaddingLeft = UDim.new(0,12); p.PaddingRight = UDim.new(0,12)
    return l
end
local rowCash = makeRow(1)
local rowRep  = makeRow(2)
local rowSlot = makeRow(3)

local btnConfirm = Instance.new("TextButton")
btnConfirm.Name = "Confirm"; btnConfirm.Size = UDim2.new(0.5,-24,0,52); btnConfirm.Position = UDim2.new(0,16,1,-64)
btnConfirm.Font = Enum.Font.GothamBold; btnConfirm.TextScaled = true; btnConfirm.TextColor3 = Color3.new(1,1,1)
btnConfirm.Text = "Confirm"; btnConfirm.BackgroundColor3 = Color3.fromRGB(70,180,90); btnConfirm.ZIndex = 3; btnConfirm.Parent = panel
Instance.new("UICorner", btnConfirm).CornerRadius = UDim.new(0,10)

local btnCancel = Instance.new("TextButton")
btnCancel.Name = "Cancel"; btnCancel.Size = UDim2.new(0.5,-24,0,52); btnCancel.Position = UDim2.new(0.5,8,1,-64)
btnCancel.Font = Enum.Font.GothamBold; btnCancel.TextScaled = true; btnCancel.TextColor3 = Color3.new(1,1,1)
btnCancel.Text = "Cancel"; btnCancel.BackgroundColor3 = Color3.fromRGB(150,60,70); btnCancel.ZIndex = 3; btnCancel.Parent = panel
Instance.new("UICorner", btnCancel).CornerRadius = UDim.new(0,10)

local function setRow(row, ok, text)
    row.Text = (ok and "✅ " or "❌ ") .. text
    row.TextColor3 = ok and Color3.fromRGB(150,255,170) or Color3.fromRGB(255,150,150)
end

local function show(info)
    if not info then return end
    if not info.hasNext then
        sub.Text = "Tree is at max level"
        rowCash.Visible = false; rowRep.Visible = false; rowSlot.Visible = false
        btnConfirm.Visible = false
    else
        sub.Text = ("Level %d  →  Level %d"):format(info.cur, info.nxt)
        rowCash.Visible = true; rowRep.Visible = true; rowSlot.Visible = true; btnConfirm.Visible = true
        local okCash = info.cash >= info.cost
        local okRep = info.rep >= info.repReq
        local okSlot = info.slotsUnlocked >= info.slotsNeed
        setRow(rowCash, okCash, ("Cash  $%s / $%s"):format(NumberFormat.Abbreviate(info.cash), NumberFormat.Abbreviate(info.cost)))
        setRow(rowRep, okRep, ("Reputation  %s / %s"):format(NumberFormat.Abbreviate(info.rep), NumberFormat.Abbreviate(info.repReq)))
        setRow(rowSlot, okSlot, ("Unlocked Slots  %d / %d"):format(info.slotsUnlocked, info.slotsNeed))
        local allOk = okCash and okRep and okSlot
        btnConfirm.AutoButtonColor = allOk
        btnConfirm.Active = allOk
        btnConfirm.BackgroundColor3 = allOk and Color3.fromRGB(70,180,90) or Color3.fromRGB(80,80,90)
        btnConfirm.Text = allOk and "Confirm Upgrade" or "Requirements not met"
    end
    dim.Visible = true
end

ShowTreeUpgrade.OnClientEvent:Connect(show)
btnCancel.Activated:Connect(function() dim.Visible = false end)
btnConfirm.Activated:Connect(function()
    if not btnConfirm.Active then return end
    ConfirmTreeUpgrade:FireServer()
    dim.Visible = false
end)
