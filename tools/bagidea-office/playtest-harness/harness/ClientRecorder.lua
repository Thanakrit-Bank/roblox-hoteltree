--[[
	ClientRecorder — ฝั่ง client ของ harness (run.js inject เป็น LocalScript ลง PlayerGui ตอน Play)

	เหตุผลที่ต้องมี: GuestPaid เป็น RemoteEvent ที่ server ยิง "ไปหา client" เท่านั้น
	ฝั่ง server จึงดักยอดเงินที่ลูกค้าจ่ายตอน checkout เองไม่ได้ — ตัวนี้ฟังแล้วส่งกลับ
	ผ่าน RemoteEvent ชั่วคราวที่ server harness สร้างไว้ใน PlayerGui (ลบทิ้งเมื่อจบ)
]]

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")

local plr = Players.LocalPlayer
local pg = plr:WaitForChild("PlayerGui", 30)
local link = pg:WaitForChild("PlaytestHarnessLink", 60)
local report = link:WaitForChild("Report", 15)

report:FireServer("hello")

-- G (dl-017): SyncData ที่มาถึงล่าสุด — GuestService ยิง SyncData แล้วตามด้วย GuestPaid ในเฟรมเดียวกัน
-- ดังนั้นตอน GuestPaid มาถึง lastSync คือตัวที่ยิงตอนเช็คเอาท์ ส่วนตัวอื่นๆ คือรอบ 1 วิของ EconomyService
local remotes = RS:WaitForChild("Remotes", 15)
local lastSync = nil
local function hudIncomeText()
	for _, d in ipairs(pg:GetDescendants()) do
		if d:IsA("TextLabel") and string.match(d.Text, "^%+%$.*/s$") then return d.Text end
	end
	return nil
end
local syncData = remotes:WaitForChild("SyncData", 15)
if syncData then
	syncData.OnClientEvent:Connect(function(data)
		if type(data) ~= "table" or data.IncomePerSec == nil then return end
		local s = { cash = data.Cash, inc = data.IncomePerSec, t = os.clock() }
		lastSync = s
		task.delay(0.1, function()
			if s.consumed then return end   -- ตัวนี้ถูกผูกกับ checkout ไปแล้ว
			report:FireServer("sync", { cash = data.Cash, inc = data.IncomePerSec })
		end)
	end)
end

local guestPaid = remotes:WaitForChild("GuestPaid", 15)
guestPaid.OnClientEvent:Connect(function(data)
	if type(data) ~= "table" then return end
	local s = lastSync
	local syncInc, syncCash = nil, nil
	if s and os.clock() - s.t < 0.05 then
		s.consumed = true
		syncInc, syncCash = s.inc, s.cash
	end
	report:FireServer("paid", { name = data.name, amount = data.amount, grade = data.grade,
		syncInc = syncInc, syncCash = syncCash })
	task.delay(0.2, function()   -- ให้ HUDController อัปเดตป้ายก่อน แล้วค่อยอ่าน
		report:FireServer("hud", { text = hudIncomeText(), syncInc = syncInc })
	end)
end)
