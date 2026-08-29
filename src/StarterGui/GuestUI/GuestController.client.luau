local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Remotes = RS:WaitForChild("Remotes")
local GuestPaid = Remotes:WaitForChild("GuestPaid")
local SyncData  = Remotes:WaitForChild("SyncData")
local RoomDefs = require(RS.Modules:WaitForChild("RoomDefs"))

local player = Players.LocalPlayer
local gui = script.Parent

-- ===== checkout pop-up (floating +$XX ตรงกลาง) =====
local popLayer = Instance.new("ScreenGui"); popLayer.Name="GuestPopLayer"; popLayer.ResetOnSpawn=false; popLayer.DisplayOrder=800; popLayer.Parent=player:WaitForChild("PlayerGui")

local function showCheckout(data)
    local lbl = Instance.new("TextLabel")
    lbl.AnchorPoint=Vector2.new(0.5,0.5); lbl.Position=UDim2.new(0.5,0,0.42,0)
    lbl.Size=UDim2.fromOffset(320,48); lbl.BackgroundTransparency=1
    lbl.Font=Enum.Font.GothamBold; lbl.TextSize=24; lbl.TextColor3=Color3.fromRGB(120,220,150)
    lbl.Text=string.format("%s +$%s", data.emoji, tostring(data.amount))
    lbl.Parent=popLayer
    do local cc=Instance.new("UITextSizeConstraint"); cc.MaxTextSize=28; cc.Parent=lbl end

    -- sub label
    local sub = Instance.new("TextLabel")
    sub.AnchorPoint=Vector2.new(0.5,0.5); sub.Position=UDim2.new(0.5,0,0.48,0)
    sub.Size=UDim2.fromOffset(280,22); sub.BackgroundTransparency=1
    sub.Font=Enum.Font.GothamMedium; sub.TextSize=14; sub.TextColor3=Color3.fromRGB(200,210,230)
    local roomDef = RoomDefs.Get(data.grade)
    sub.Text=string.format("%s checked out (Room %s)", data.name, roomDef and roomDef.name or "?")
    sub.Parent=popLayer

    -- float up + fade
    TweenService:Create(lbl, TweenInfo.new(1.2, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
        Position=UDim2.new(0.5,0,0.32,0), TextTransparency=1
    }):Play()
    TweenService:Create(sub, TweenInfo.new(1.2, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
        Position=UDim2.new(0.5,0,0.38,0), TextTransparency=1
    }):Play()
    task.delay(1.3, function() lbl:Destroy(); sub:Destroy() end)
end

GuestPaid.OnClientEvent:Connect(showCheckout)
