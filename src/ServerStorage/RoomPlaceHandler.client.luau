local tool = script.Parent
local Players = game:GetService("Players")
local plr = Players.LocalPlayer
local mouse = plr:GetMouse()
local RS = game:GetService("ReplicatedStorage")
-- ⏱ WaitForChild มี timeout — ของไม่มาใน 10 วิ ให้ warn แล้วหยุด ดีกว่าค้างเงียบทั้งเซสชัน
local WAIT = 10
local Remotes = RS:WaitForChild("Remotes", WAIT)
local RequestPlaceRoom = Remotes and Remotes:WaitForChild("RequestPlaceRoom", WAIT)
if not RequestPlaceRoom then
    warn(("[RoomPlaceHandler] ไม่พบ ReplicatedStorage.Remotes.RequestPlaceRoom ภายใน %d วิ — หยุดทำงาน (วางห้องจะไม่ทำงาน)"):format(WAIT))
    return
end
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
