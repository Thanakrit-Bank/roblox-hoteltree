-- 📮 Remotes — ตัวห่อกลางสำหรับดึง RemoteEvent/RemoteFunction ใน ReplicatedStorage.Remotes
--
-- ทำไมต้องมี: เดิม controller แต่ละตัวเขียน WaitForChild เอง คนละแบบ บางตัวไม่ใส่ timeout
-- remote หายไปตัวเดียวก็ทำให้สคริปต์นั้นค้างเงียบทั้งเซสชัน และไม่มีข้อความบอกว่าใครค้างอยู่ที่อะไร
-- ที่นี่รวม timeout + ข้อความ warn ไว้ "จุดเดียว" และดึงแบบ lazy (ดึงเฉพาะตัวที่ถูกขอ ตอนที่ถูกขอ)
-- → remote หายตัวเดียวจะกระทบเฉพาะฟีเจอร์ที่ใช้ตัวนั้น ไม่ลากทุก controller ค้างพร้อมกัน
--
-- วิธีใช้ (ฝั่ง client):
--   local Remotes  = require(ReplicatedStorage.Modules.Remotes)
--   local SyncData = Remotes.get("SyncData")       -- timeout ค่าเริ่มต้น 10 วิ
--   local X        = Remotes.get("X", 1)           -- กำหนด timeout เองได้ (วินาที)
--   if not SyncData then return end                -- ได้ nil ต้อง guard เอง อย่าเรียกต่อ
--
-- รูปแบบ timeout+warn ยึดตามที่ HotbarController / DevCashClient ทำไว้อยู่แล้ว

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DEFAULT_TIMEOUT = 10
local FOLDER_NAME = "Remotes"

local Remotes = {}
Remotes.DEFAULT_TIMEOUT = DEFAULT_TIMEOUT

local cache = {}    -- [name] = Instance — เก็บเฉพาะตัวที่หาเจอ (ไม่ cache ตัวที่หาไม่เจอ
                    -- เพราะ server อาจสร้าง remote ทีหลัง เช่น RequestTeleportToPlot)
local warned = {}   -- ["name|ผู้เรียก"] = true — warn จุดละครั้ง กัน output ท่วมเวลาถูกเรียกในลูป
local folder = nil

-- ชื่อสคริปต์ + บรรทัดที่เรียก Remotes.get เข้ามา
-- ไล่ขึ้นไปทีละชั้นจนเจอเฟรมแรกที่ไม่ใช่โมดูลนี้ — อย่า hard-code เลข level
-- (Luau นับเฟรมไม่ตรงที่คาด เช่นเจอ tail call จะยุบเฟรมทิ้ง ทำให้เลขคงที่เพี้ยนไป)
local MY_SOURCE = debug.info(1, "s")

local function callerTag()
	for level = 2, 8 do
		local src, line = debug.info(level, "sl")
		if src == nil then
			break
		end
		if src ~= MY_SOURCE and src ~= "" then
			return string.format("%s:%d", src, tonumber(line) or 0)
		end
	end
	return "ไม่ทราบสคริปต์ผู้เรียก (เรียกจาก command bar?)"
end

local function getFolder(timeout, who)
	if folder and folder.Parent then
		return folder
	end
	folder = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
	-- WaitForChild โยน error ถ้า timeout ≤ 0 — timeout 0 แปลว่า "ดูเดี๋ยวนี้ ไม่รอ"
	if not folder and timeout > 0 then
		folder = ReplicatedStorage:WaitForChild(FOLDER_NAME, timeout)
	end
	if not folder then
		local key = "<folder>|" .. who
		if not warned[key] then
			warned[key] = true
			warn(string.format(
				"[Remotes] ไม่พบโฟลเดอร์ ReplicatedStorage.%s ภายใน %g วิ — ผู้เรียก: %s (remote ทุกตัวจะได้ nil)",
				FOLDER_NAME, timeout, who))
		end
	end
	return folder
end

-- คืน RemoteEvent / RemoteFunction / UnreliableRemoteEvent ชื่อ `name`
-- หาไม่เจอภายใน `timeout` วิ → warn (ระบุชื่อ remote + สคริปต์และบรรทัดที่เรียก) แล้วคืน nil
function Remotes.get(name, timeout)
	if type(name) ~= "string" or name == "" then
		warn(string.format("[Remotes] get() ต้องการชื่อ remote เป็น string — ผู้เรียก: %s", callerTag()))
		return nil
	end

	local hit = cache[name]
	if hit and hit.Parent then
		return hit
	end
	cache[name] = nil

	local wait = math.max(tonumber(timeout) or DEFAULT_TIMEOUT, 0)
	local who = callerTag()

	local f = getFolder(wait, who)
	if not f then
		return nil
	end

	local inst = f:FindFirstChild(name)
	if not inst and wait > 0 then
		inst = f:WaitForChild(name, wait)
	end
	if not inst then
		local key = name .. "|" .. who
		if not warned[key] then
			warned[key] = true
			warn(string.format(
				"[Remotes] ไม่พบ remote \"%s\" ใน %s ภายใน %g วิ — ผู้เรียก: %s (ฟีเจอร์ที่ใช้ remote นี้จะไม่ทำงาน)",
				name, f:GetFullName(), wait, who))
		end
		return nil
	end

	if not (inst:IsA("RemoteEvent") or inst:IsA("RemoteFunction") or inst:IsA("UnreliableRemoteEvent")) then
		local key = name .. "|type|" .. who
		if not warned[key] then
			warned[key] = true
			warn(string.format(
				"[Remotes] %s ไม่ใช่ remote (เป็น %s) — ผู้เรียก: %s",
				inst:GetFullName(), inst.ClassName, who))
		end
		return nil
	end

	cache[name] = inst
	return inst
end

return Remotes
