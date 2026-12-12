-- เมนูเลือกชั้นลิฟต์ (เด้งเมื่อกด ElevatorPrompt)
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
-- ⏱ WaitForChild ทุกจุดมี timeout — ของไม่มาใน 10 วิ ให้ warn แล้วหยุด ดีกว่าค้างเงียบทั้งเซสชัน
local WAIT = 10
local function waitFor(parent, name)
    local inst = parent and parent:WaitForChild(name, WAIT)
    if not inst then
        warn(("[ElevatorController] ไม่พบ %s ใน %s ภายใน %d วิ"):format(name, parent and parent:GetFullName() or "nil", WAIT))
    end
    return inst
end

local Remotes = waitFor(RS, "Remotes")
local ShowElevator = waitFor(Remotes, "ShowElevator")
local RequestElevatorGo = waitFor(Remotes, "RequestElevatorGo")
local Modules = waitFor(RS, "Modules")
local UIFitM = Modules and waitFor(Modules, "UIFit") -- 📱 RESP-1b: fit the panel to phone/tablet (missing = desktop size)
local UIFit = UIFitM and require(UIFitM)
if not (ShowElevator and RequestElevatorGo) then
    warn("[ElevatorController] ของที่จำเป็นไม่ครบ — หยุดทำงาน (เมนูลิฟต์จะไม่เด้ง)")
    return
end

local gui = script.Parent

local dim = Instance.new("Frame")
dim.Name = "Dim"; dim.Size = UDim2.fromScale(1,1); dim.BackgroundColor3 = Color3.new(0,0,0)
dim.BackgroundTransparency = 0.5; dim.Visible = false; dim.ZIndex = 1; dim.Parent = gui

local panel = Instance.new("Frame")
panel.Name = "Panel"; panel.AnchorPoint = Vector2.new(0.5,0.5); panel.Position = UDim2.fromScale(0.5,0.5)
panel.Size = UDim2.fromOffset(300, 400); panel.BackgroundColor3 = Color3.fromRGB(32,36,48); panel.ZIndex = 2; panel.Parent = dim
Instance.new("UICorner", panel).CornerRadius = UDim.new(0,16)
local stroke = Instance.new("UIStroke", panel); stroke.Color = Color3.fromRGB(90,150,220); stroke.Thickness = 2
panel.Active = true -- 📱 RESP-1c (O1): a drag on the bare panel edge must not move the character
if UIFit then
    UIFit.fit(panel, 300, 400, { mobileFull = true }) -- phone: 300 x usable height at scale 1; list (1,-120) and Close (1,-52) follow
end

local title = Instance.new("TextLabel")
title.BackgroundTransparency = 1; title.Size = UDim2.new(1,-20,0,50); title.Position = UDim2.fromOffset(10,10)
title.Font = Enum.Font.GothamBold; title.TextScaled = true; title.TextColor3 = Color3.fromRGB(150,200,255)
title.Text = "Select Floor"; title.ZIndex = 3; title.Parent = panel

local list = Instance.new("ScrollingFrame")
list.Name = "List"; list.BackgroundTransparency = 1; list.BorderSizePixel = 0
list.Size = UDim2.new(1,-24,1,-120); list.Position = UDim2.fromOffset(12,66); list.ScrollBarThickness = 6
list.CanvasSize = UDim2.new(); list.AutomaticCanvasSize = Enum.AutomaticSize.Y; list.ZIndex = 3; list.Parent = panel
local layout = Instance.new("UIListLayout", list); layout.Padding = UDim.new(0,8); layout.SortOrder = Enum.SortOrder.LayoutOrder

local btnClose = Instance.new("TextButton")
btnClose.Name = "Close"; btnClose.Size = UDim2.new(1,-24,0,44); btnClose.Position = UDim2.new(0,12,1,-52)
btnClose.Font = Enum.Font.GothamBold; btnClose.TextScaled = true; btnClose.TextColor3 = Color3.new(1,1,1)
btnClose.Text = "Close"; btnClose.BackgroundColor3 = Color3.fromRGB(120,60,70); btnClose.ZIndex = 3; btnClose.Parent = panel
Instance.new("UICorner", btnClose).CornerRadius = UDim.new(0,10)
btnClose.Activated:Connect(function() dim.Visible = false end)

local function makeFloorButton(floor, order)
    local b = Instance.new("TextButton")
    b.Size = UDim2.new(1,0,0,52); b.Font = Enum.Font.GothamBold; b.TextScaled = true; b.TextColor3 = Color3.new(1,1,1)
    b.BackgroundColor3 = (floor == 1) and Color3.fromRGB(70,110,90) or Color3.fromRGB(55,80,120)
    b.Text = "Floor "..floor
    b.LayoutOrder = order; b.ZIndex = 3; b.Parent = list
    Instance.new("UICorner", b).CornerRadius = UDim.new(0,10)
    b.Activated:Connect(function()
        RequestElevatorGo:FireServer(floor)
        dim.Visible = false
    end)
end

ShowElevator.OnClientEvent:Connect(function(floors)
    for _, c in ipairs(list:GetChildren()) do if c:IsA("TextButton") then c:Destroy() end end
    if typeof(floors) == "table" then
        for i, f in ipairs(floors) do makeFloorButton(f, i) end
    end
    dim.Visible = true
end)
