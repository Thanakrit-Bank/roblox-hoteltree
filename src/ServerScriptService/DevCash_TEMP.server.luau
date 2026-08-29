-- ⚠️ TEMP DEV CHEAT — /money = +500B ให้ผู้เล่นทุกคนที่เชื่อมอยู่ (เทสเท่านั้น)
-- client จับ /money (TextChatCommand.Triggered ยิงฝั่ง client) → ยิง RemoteEvent → server เพิ่มเงิน
-- 🔒 เพิ่มเงินเฉพาะเมื่อผู้สั่ง = เจ้าของเกม (game.CreatorId) หรืออยู่ใน Studio
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local SSS = game:GetService("ServerScriptService")
local TextChatService = game:GetService("TextChatService")
local DataService = require(SSS.Services.DataService)
local EconomyService = require(SSS.Services.EconomyService)

local AMOUNT = 500000000000  -- 500B
-- whitelist บัญชี dev ที่สั่ง /money ได้ (เพิ่ม UserId ได้ตามต้องการ)
local DEV_IDS = { [126803623] = true, [928558088] = true }

local function authorized(userId)
    return RunService:IsStudio() or DEV_IDS[userId] == true or userId == game.CreatorId
end

local function grantAll(byName)
    local n = 0
    for _, p in ipairs(Players:GetPlayers()) do
        local data = DataService.Get(p)
        if data then
            data.Cash += AMOUNT
            pcall(function() EconomyService.PushSync(p) end)
            n += 1
        end
    end
    print(string.format("[DevCash] +500B granted to %d profiles (by %s)", n, tostring(byName)))
end

-- RemoteEvent: client ยิงเข้ามาเมื่อพิมพ์ /money
local rem = RS:FindFirstChild("DevCashGrant")
if rem then rem:Destroy() end
rem = Instance.new("RemoteEvent")
rem.Name = "DevCashGrant"
rem.Parent = RS
rem.OnServerEvent:Connect(function(player)
    print("[DevCash] remote received from "..player.Name.." uid="..tostring(player.UserId))
    if authorized(player.UserId) then grantAll(player.Name)
    else print("[DevCash] NOT authorized uid="..tostring(player.UserId).." creator="..tostring(game.CreatorId)) end
end)

-- ลงทะเบียน TextChatCommand /money (ให้ recognized) — .Triggered ฝั่ง client จะจับเอง
local madeCmd = false
pcall(function()
    if TextChatService.ChatVersion == Enum.ChatVersion.TextChatService then
        local ex = TextChatService:FindFirstChild("DevMoneyCommand")
        if ex then ex:Destroy() end
        local cmd = Instance.new("TextChatCommand")
        cmd.Name = "DevMoneyCommand"
        cmd.PrimaryAlias = "/money"
        cmd.SecondaryAlias = "/addcash"
        cmd.Parent = TextChatService
        madeCmd = true
    end
end)

print("[DevCash] พร้อม (v3 remote) · TextChatCommand="..tostring(madeCmd))
