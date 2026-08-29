local RS = game:GetService("ReplicatedStorage")
local TextChatService = game:GetService("TextChatService")
local rem = RS:WaitForChild("DevCashGrant", 30)
if not rem then return end
task.spawn(function()
    local cmd = TextChatService:WaitForChild("DevMoneyCommand", 30)
    if not cmd then return end
    cmd.Triggered:Connect(function()
        rem:FireServer()
    end)
    print("[DevCashClient] เชื่อม /money แล้ว")
end)
