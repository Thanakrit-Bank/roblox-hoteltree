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

local guestPaid = RS:WaitForChild("Remotes", 15):WaitForChild("GuestPaid", 15)
guestPaid.OnClientEvent:Connect(function(data)
	if type(data) ~= "table" then return end
	report:FireServer("paid", { name = data.name, amount = data.amount, grade = data.grade })
end)
