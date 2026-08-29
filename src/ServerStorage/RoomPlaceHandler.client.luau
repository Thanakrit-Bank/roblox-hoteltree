local tool = script.Parent
local Players = game:GetService("Players")
local plr = Players.LocalPlayer
local mouse = plr:GetMouse()
local RS = game:GetService("ReplicatedStorage")
local RequestPlaceRoom = RS:WaitForChild("Remotes"):WaitForChild("RequestPlaceRoom")
tool.Activated:Connect(function()
    if tool:GetAttribute("Cat") ~= "room" then return end
    local target = mouse.Target
    if not target then return end
    local pad = target
    while pad and not (pad:IsA("BasePart") and pad:GetAttribute("SlotId")) do pad = pad.Parent end
    if not pad then return end
    local plot = pad.Parent and pad.Parent.Parent
    if not (plot and plot:GetAttribute("OwnerId") == plr.UserId) then return end
    if pad:FindFirstChild("Room") then return end
    RequestPlaceRoom:FireServer(pad:GetAttribute("SlotId"), tool:GetAttribute("Id"))
end)
