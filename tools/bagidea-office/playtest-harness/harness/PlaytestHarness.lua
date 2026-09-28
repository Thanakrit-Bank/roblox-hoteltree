--[[
	HotelSuite Playtest Harness — M1 (ฝั่ง server)

	วิธีใช้: run.js จะ inject ไฟล์นี้เป็น Script ลง ServerScriptService ตอน Play แล้วอ่านผลจาก
	StringValue ชื่อ "PlaytestHarnessResult" (JSON) ที่ ServerScriptService — ไม่ต้องรันเองด้วยมือ

	สิ่งที่ตรวจ (ตรงกับการ์ด M1):
	  A (ก) แขกทั้ง 7 ชนิดใน GuestDefs.Types เกิดครบภายใน HighWindow วินาที
	  B (ข) celebrity ไม่เกิดเลยเมื่อโรงแรมไม่มีห้อง standard เกรด >= 8
	  C (ค) เงินที่ celebrity จ่ายคิดจาก payStandard (4.0) ไม่ใช่ payVip (8.0)
	  D (ง) GuestAppearance.CreateDescription คืนสีเสื้อคนละพูลต่อชนิด
	  E (จ) ไม่มี error ใน console ระหว่างช่วงสังเกตการณ์
	  F (ฉ) จำนวนแขกที่ active ไม่เกิน Reputation.GuestBudget ที่ Config กำหนด

	ข้อจำกัดที่ตั้งใจ (อ่าน README ประกอบ):
	  • ไม่แตะไฟล์/ค่าถาวรใน ReplicatedStorage / ServerStorage — แก้เฉพาะสถานะใน DataModel ของ Play
	  • เฟส LOW ตั้ง GuestDefs celebrity.minReputation = 0 ชั่วคราว เพื่อ "แยกตัวแปร":
	    ปิด gate ชื่อเสียงทิ้ง ให้เหลือ gate เกรดห้องอย่างเดียวเป็นตัวตัดสิน แล้วคืนค่าเดิมทันทีที่จบเฟส
	  • ก่อนจบ คืนโปรไฟล์ผู้เล่น (Cash / Plot.Slots / RoomItems / UnlockedSlots / Stats.Built) กลับตาม snapshot
]]

local HARNESS_VERSION = "M1.1"

local Players     = game:GetService("Players")
local RS          = game:GetService("ReplicatedStorage")
local SSS         = game:GetService("ServerScriptService")
local LogService  = game:GetService("LogService")
local HttpService = game:GetService("HttpService")

local Config          = require(RS.Modules.Config)
local GuestDefs       = require(RS.Modules.GuestDefs)
local GuestAppearance = require(RS.Modules.GuestAppearance)
local Reputation      = require(RS.Modules.Reputation)
local Economy         = require(RS.Modules.Economy)
local RoomDefs        = require(RS.Modules.RoomDefs)
local RoomModelDefs   = require(RS.Modules.RoomModelDefs)
local DataService     = require(SSS.Services.DataService)
local PlotService     = require(SSS.Services.PlotService)
local GuestService    = require(SSS.Services.GuestService)

-- ===== ค่าปรับได้ (run.js ตั้งเป็น attribute บน Script ก่อน parent) =====
local function opt(name, default)
	local v = script:GetAttribute(name)
	if v == nil then return default end
	return v
end
local LOW_WINDOW  = opt("LowWindow", 100)     -- วินาทีของเฟส LOW (ห้องเกรดต่ำ)
local HIGH_WINDOW = opt("HighWindow", 240)    -- วินาทีของเฟส HIGH (ห้องเกรด 9)
local SAMPLE      = opt("SampleInterval", 0.5)
local APPEARANCE_SAMPLES = opt("AppearanceSamples", 400)
local CLIENT_LINK_TIMEOUT = opt("ClientLinkTimeout", 45)

-- เลย์เอาต์ห้องของแต่ละเฟส (เกรดต่อช่อง) — ใช้ 6 ช่องของต้นไม้ระดับ 1
local LOW_GRADES  = { 2, 3, 7, 7, 7, 7 }   -- ไม่มีเกรด >= 8 เลย  → celebrity ต้องไม่เกิด
local HIGH_GRADES = { 2, 3, 9, 9, 9, 9 }   -- มีเกรด 9 (>=8)      → celebrity ต้องเกิดได้
local HIGH_TIER   = RoomDefs.MaxTier        -- ดัน tier ให้ชื่อเสียงถึง minReputation ของ celebrity (3000)

local T0 = os.clock()
local function now() return math.floor((os.clock() - T0) * 10) / 10 end

-- ===== ที่เก็บผล (run.js อ่านจากตรงนี้) =====
local out = SSS:FindFirstChild("PlaytestHarnessResult")
if not out then
	out = Instance.new("StringValue")
	out.Name = "PlaytestHarnessResult"
	out.Parent = SSS
end

local state = {
	version   = HARNESS_VERSION,
	status    = "starting",
	phase     = "boot",
	startedAt = os.time(),
	placeId   = game.PlaceId,
	log       = {},
	errors    = {},
	warnings  = {},
	env       = {},
	phases    = {},
	payments  = {},
	checks    = {},
}

local function publish()
	local ok, encoded = pcall(HttpService.JSONEncode, HttpService, state)
	if ok then out.Value = encoded end
end

local function note(fmt, ...)
	local msg = select("#", ...) > 0 and string.format(fmt, ...) or fmt
	table.insert(state.log, string.format("[%7.1fs] %s", now(), msg))
	print("[Harness] " .. msg)
	publish()
end

-- ===== เก็บ error/warning จาก console (จ) =====
LogService.MessageOut:Connect(function(message, messageType)
	if string.sub(message, 1, 10) == "[Harness] " then return end   -- ข้อความของ harness เอง
	local row = { at = now(), phase = state.phase, text = string.sub(message, 1, 400) }
	if messageType == Enum.MessageType.MessageError then
		table.insert(state.errors, row)
	elseif messageType == Enum.MessageType.MessageWarning then
		table.insert(state.warnings, row)
	end
end)

-- ===== helper =====
local function colorKey(c)
	return string.format("%d,%d,%d", math.round(c.R * 255), math.round(c.G * 255), math.round(c.B * 255))
end

local function deepCopy(v)
	if type(v) ~= "table" then return v end
	local t = {}
	for k, val in pairs(v) do t[k] = deepCopy(val) end
	return t
end

local function waitFor(fn, timeout, label)
	local deadline = os.clock() + (timeout or 30)
	while os.clock() < deadline do
		local ok, v = pcall(fn)
		if ok and v then return v end
		task.wait(0.25)
	end
	state.status = "error"
	state.error = "timeout waiting for " .. tostring(label)
	publish()
	error(state.error, 0)
end

-- ===== สภาพแวดล้อม: ผู้เล่น + แปลง =====
local player = waitFor(function() return Players:GetPlayers()[1] end, 90, "player")
local plot   = waitFor(function() return PlotService.GetPlot(player) end, 90, "plot")
local plotIdx = tonumber(plot.Name:match("%d+")) or 0
local profile = waitFor(function() return DataService.Get(player) end, 60, "profile")
note("player=%s plot=%s (idx=%d)", player.Name, plot.Name, plotIdx)

local treeLevel = plot:GetAttribute("TreeLevel") or 1
state.env = {
	player     = player.Name,
	userId     = player.UserId,
	plot       = plot.Name,
	plotIdx    = plotIdx,
	treeLevel  = treeLevel,
	lowWindow  = LOW_WINDOW,
	highWindow = HIGH_WINDOW,
	guestTypes = (function()
		local ids = {}
		for _, gt in ipairs(GuestDefs.Types) do table.insert(ids, gt.id) end
		return ids
	end)(),
}

-- snapshot โปรไฟล์ (คืนก่อนจบเสมอ)
local snapshot = {
	Cash          = profile.Cash,
	RoomItems     = deepCopy(profile.RoomItems),
	Slots         = deepCopy(profile.Plot.Slots),
	UnlockedSlots = profile.Plot.UnlockedSlots,
	Built         = profile.Stats and profile.Stats.Built or 0,
}
-- หลักฐานเรื่องเงิน: ค่าก่อนเริ่ม / ที่เติมให้ตัวเอง / ตอนจบก่อนคืน / หลังคืน
state.env.cashStart = snapshot.Cash
note("cash at start: %d", snapshot.Cash)

-- ===== สะพานฝั่ง client: รับ GuestPaid กลับมาที่ server (ค) =====
-- server สร้างได้แต่ "ตัว instance" — ตัว LocalScript ที่มี .Source ให้ run.js inject ผ่าน execute_luau (Client)
local clientReady = false
local payments = {}
-- G (dl-017): ข้อมูลที่ client ส่งกลับ — gState.on = true เฉพาะช่วงสังเกตการณ์ของ G
local gState = { on = false, checkouts = {}, ticks = {}, huds = {} }
state.incomeG = gState

local playerGui = waitFor(function() return player:FindFirstChildOfClass("PlayerGui") end, 60, "PlayerGui")
local oldLink = playerGui:FindFirstChild("PlaytestHarnessLink")
if oldLink then oldLink:Destroy() end
local link = Instance.new("ScreenGui")
link.Name = "PlaytestHarnessLink"
link.ResetOnSpawn = false
link.Enabled = false
local report = Instance.new("RemoteEvent")
report.Name = "Report"
report.Parent = link
link.Parent = playerGui
report.OnServerEvent:Connect(function(plr, kind, data)
	if plr ~= player then return end
	if kind == "hello" then
		clientReady = true
		note("client recorder linked")
	elseif kind == "paid" and type(data) == "table" then
		local row = { at = now(), phase = state.phase, name = tostring(data.name),
			amount = tonumber(data.amount) or 0, grade = tonumber(data.grade) or 0 }
		table.insert(payments, row)
		table.insert(state.payments, row)
		if gState.on then
			-- ค่าที่ต้องเป็น ณ วินาทีเช็คเอาท์ (server คำนวณเองจากโปรไฟล์ตอนนั้น)
			local expect = Economy.TotalIncome(profile.Plot.Slots, RoomDefs)
			local c = { at = now(), name = row.name, amount = row.amount, grade = row.grade,
				syncInc = tonumber(data.syncInc), syncCash = tonumber(data.syncCash),
				expect = expect, cashNow = profile.Cash }
			table.insert(gState.checkouts, c)
			note("G hb checkout#%d %s paid=%d syncInc=%s expect=%s cash=%s",
				#gState.checkouts, c.name, c.amount, tostring(c.syncInc), tostring(expect), tostring(c.syncCash))
		end
		publish()
	elseif kind == "sync" and type(data) == "table" and gState.on then
		table.insert(gState.ticks, { at = now(), inc = tonumber(data.inc), cash = tonumber(data.cash),
			expect = Economy.TotalIncome(profile.Plot.Slots, RoomDefs) })
		if #gState.ticks > 200 then table.remove(gState.ticks, 1) end
	elseif kind == "hud" and type(data) == "table" and gState.on then
		table.insert(gState.huds, { at = now(), text = data.text and tostring(data.text) or nil,
			syncInc = tonumber(data.syncInc) })
	end
end)
state.status = "awaiting-client"
note("link ready at PlayerGui.PlaytestHarnessLink.Report — waiting for client recorder")
publish()

local linkDeadline = os.clock() + CLIENT_LINK_TIMEOUT
while not clientReady and os.clock() < linkDeadline do task.wait(0.25) end
if not clientReady then note("WARNING: client recorder never linked — check C will have no data") end

-- ===== จัดสภาพห้องของแปลง =====
local function slotIdsSorted()
	local ids = {}
	for _, pad in ipairs(plot.Slots:GetChildren()) do
		local sid = pad:GetAttribute("SlotId")
		if sid and pad.Name:match("^SlotPad%d+$") then table.insert(ids, sid) end
	end
	table.sort(ids, function(a, b)
		return (tonumber(a:match("%d+")) or 0) < (tonumber(b:match("%d+")) or 0)
	end)
	return ids
end

local function clearRooms()
	for slotId in pairs(deepCopy(profile.Plot.Slots)) do
		PlotService.RequestSell(player, slotId)
	end
	Reputation.Invalidate(plot)
end

-- วางห้องตามเกรดที่กำหนด แล้วอัปเกรด tier ผ่านทางของเกมเอง (RequestPlaceRoom / RequestUpgrade)
local layoutTierByGrade = {}
local function applyLayout(grades, tier)
	GuestService.ResetPlot(plot)   -- ล้างแขกที่ค้างอยู่ก่อน (ทางเดียวกับตอนอัปเกรดต้นไม้)
	task.wait(1)
	clearRooms()

	local ids = slotIdsSorted()
	profile.Plot.UnlockedSlots = math.max(profile.Plot.UnlockedSlots or 0, #grades)
	for _, pad in ipairs(plot.Slots:GetChildren()) do
		if pad:GetAttribute("SlotId") then pad:SetAttribute("Locked", false) end
	end

	local modelId = RoomModelDefs.List[1].id
	local placed = 0
	for i, g in ipairs(grades) do
		local slotId = ids[i]
		if slotId then
			local key = g .. "_" .. modelId
			profile.RoomItems[key] = (profile.RoomItems[key] or 0) + 1   -- แจกไอเทมห้องให้ตัวเอง (เครื่องมือเทส)
			PlotService.RequestPlaceRoom(player, slotId, key)
			if profile.Plot.Slots[slotId] then placed += 1 end
		end
	end

	if tier and tier > 1 then
		-- ต้นทุนอัปเกรดรวม ~700M — Studio เริ่มที่ Config.StartingCash (100B) อยู่แล้ว เติมเฉพาะตอนไม่พอ
		if profile.Cash < 2e9 then
			note("topping up cash for tier upgrades (was %d)", profile.Cash)
			state.env.cashToppedUpFrom = profile.Cash
			profile.Cash = 2e9
			state.env.cashToppedUpTo = profile.Cash
		end
		for _, slotId in ipairs(ids) do
			local slot = profile.Plot.Slots[slotId]
			if slot then
				local guard = 0
				while (slot.tier or 1) < tier and guard < RoomDefs.MaxTier + 2 do
					local before = slot.tier or 1
					PlotService.RequestUpgrade(player, slotId)
					guard += 1
					if (slot.tier or 1) == before then break end   -- อัปไม่ขึ้น (เงินไม่พอ/ตันแล้ว)
				end
			end
		end
	end

	Reputation.Invalidate(plot)
	task.wait(0.5)
	local rep = Reputation.ComputeFromPlot(plot)
	local rooms = Reputation.RoomCountFromPlot(plot)
	note("layout applied: %d/%d rooms, tier=%s, rep=%d, budget=%d",
		placed, #grades, tostring(tier), rep, Reputation.GuestBudget(rep, rooms, treeLevel))
	for _, g in ipairs(grades) do layoutTierByGrade[g] = tier or 1 end
	return rep, rooms
end

-- ===== สังเกตการณ์ 1 เฟส =====
local seenGuest = {}   -- [model.Name] = true (กันนับซ้ำข้ามเฟส)

local function observe(name, duration)
	local ph = {
		name = name, window = duration, counts = {}, firstSeen = {},
		samples = 0, maxActive = 0, budget = 0, rep = 0, rooms = 0, overBudget = {},
		-- ทะลุงบ "ทั้งที่ตัวนับของเกมเองยังไม่เกิน" = โมเดลในโลกมีมากกว่าที่ GuestService ลงทะเบียนไว้
		overWhileGameUnderBudget = 0,
	}
	state.phases[name] = ph
	state.phase = name
	state.status = "observing:" .. name
	note("phase %s started (%.0fs)", name, duration)

	local t0 = os.clock()
	local lastPublish = 0
	while os.clock() - t0 < duration do
		local active = 0
		for _, m in ipairs(workspace:GetChildren()) do
			if m:IsA("Model") and m:GetAttribute("OwnerPlotIdx") == plotIdx and not m:GetAttribute("IsPartner") then
				active += 1
				local tid = m:GetAttribute("GuestType")
				if tid and not seenGuest[m.Name] then
					seenGuest[m.Name] = true
					ph.counts[tid] = (ph.counts[tid] or 0) + 1
					if ph.firstSeen[tid] == nil then
						ph.firstSeen[tid] = math.floor((os.clock() - t0) * 10) / 10
					end
				end
			end
		end

		local rep    = Reputation.ComputeFromPlot(plot)
		local rooms  = Reputation.RoomCountFromPlot(plot)
		local budget = Reputation.GuestBudget(rep, rooms, plot:GetAttribute("TreeLevel") or 1)
		ph.rep, ph.rooms, ph.budget = rep, rooms, budget
		ph.samples += 1
		if active > ph.maxActive then ph.maxActive = active end
		if active > budget then
			-- LastGuestCount = ตัวนับของ GuestService เอง (นับจาก activeByPlot) ที่ sync ลง attribute ทุกรอบ spawn loop
			-- ถ้าโลกมีแขกมากกว่าตัวนับนี้ แปลว่ามีโมเดลที่เกิดแล้วแต่ยังไม่ถูกลงทะเบียนเข้างบ
			local counted = plot:GetAttribute("LastGuestCount") or -1
			if counted >= 0 and counted <= budget then
				ph.overWhileGameUnderBudget += 1
			end
			table.insert(ph.overBudget, {
				at = math.floor((os.clock() - t0) * 10) / 10,
				active = active, budget = budget, counted = counted,
			})
		end

		if os.clock() - lastPublish > 2 then lastPublish = os.clock(); publish() end
		task.wait(SAMPLE)
	end

	note("phase %s done: %s", name, HttpService:JSONEncode(ph.counts))
	publish()
	return ph
end

-- ===== ตัวตรวจ =====
local function addCheck(id, key, expected, actual, pass, notes)
	table.insert(state.checks, {
		id = id, key = key, expected = expected, actual = actual,
		pass = pass and true or false, notes = notes,
	})
	publish()
end

-- D (ง): สีเสื้อของแต่ละชนิดต้องมาจากคนละพูล (เคยบั๊ก: 4 ชนิดตกไปใช้พูล normal ทั้งหมด)
local function checkAppearance()
	local types = { "backpacker", "business", "couple", "celebrity", "normal" }
	local sets, keys = {}, {}
	for _, tid in ipairs(types) do
		local set, list = {}, {}
		for _ = 1, APPEARANCE_SAMPLES do
			local hd = GuestAppearance.CreateDescription(tid)
			local k = colorKey(hd.TorsoColor)
			if not set[k] then set[k] = true; table.insert(list, k) end
			hd:Destroy()
		end
		table.sort(list)
		sets[tid] = set
		keys[tid] = list
	end
	local overlaps = {}
	for i = 1, #types do
		for j = i + 1, #types do
			local a, b = types[i], types[j]
			for k in pairs(sets[a]) do
				if sets[b][k] then table.insert(overlaps, string.format("%s∩%s=%s", a, b, k)) end
			end
		end
	end
	local empty = {}
	for _, tid in ipairs(types) do
		if #keys[tid] == 0 then table.insert(empty, tid) end
	end
	local pass = #overlaps == 0 and #empty == 0
	addCheck("D", "shirt-color-pools-are-distinct",
		"backpacker/business/couple/celebrity (+normal) ใช้พูลสีเสื้อคนละชุด ไม่ทับกันเลย",
		HttpService:JSONEncode(keys),
		pass,
		#overlaps > 0 and ("ทับกัน: " .. table.concat(overlaps, ", ")) or
			string.format("สุ่มชนิดละ %d ครั้ง ไม่พบสีซ้ำข้ามชนิด", APPEARANCE_SAMPLES))
end

-- G (dl-017): IncomePerSec ตอนเช็คเอาท์ต้องไม่เป็น 0 และตรงกับ Economy.TotalIncome
local INCOME_WINDOW = opt("IncomeWindow", 150)
local function checkIncomeAtCheckout()
	note("G: start")
	-- โปรไฟล์ 66 ห้อง: DataService.Load ตอน IsStudio เติม RoomItems "9_<model>" ให้ถึง 66 ต่อแบบ
	GuestService.ResetPlot(plot)
	task.wait(1)
	clearRooms()
	local ids = slotIdsSorted()
	profile.Plot.UnlockedSlots = math.max(profile.Plot.UnlockedSlots or 0, #ids)
	for _, pad in ipairs(plot.Slots:GetChildren()) do
		if pad:GetAttribute("SlotId") then pad:SetAttribute("Locked", false) end
	end
	local placed, source = 0, "DataService.Load(IsStudio)"
	for k, sid in ipairs(ids) do
		local modelId = RoomModelDefs.List[((k - 1) % #RoomModelDefs.List) + 1].id
		local key = "9_" .. modelId
		if (profile.RoomItems[key] or 0) < 1 then
			-- fallback แบบเดียวกับ Remotes.DbgLoad (server ยิง FireServer เองไม่ได้ จึงแจกไอเทมตรงนี้)
			profile.RoomItems[key] = 1
			source = "DbgLoad-fallback"
		end
		PlotService.RequestPlaceRoom(player, sid, key)
		if profile.Plot.Slots[sid] then placed += 1 end
		if k % 8 == 0 then task.wait() end
	end
	Reputation.Invalidate(plot)
	state.env.incomeG = { slots = #ids, placed = placed, source = source, window = INCOME_WINDOW }
	note("G hb setup: placed %d/%d grade-9 rooms via %s, TotalIncome=%s",
		placed, #ids, source, tostring(Economy.TotalIncome(profile.Plot.Slots, RoomDefs)))

	-- สอดแนม EconomyService.AddCash (ตารางโมดูลเดียวกับที่ GuestService ใช้) — คืนของเดิมเสมอ
	local EconomyService = require(SSS.Services.EconomyService)
	local origAdd = EconomyService.AddCash
	gState.addCash = {}
	if type(origAdd) == "function" then
		EconomyService.AddCash = function(p, amount, ...)
			if gState.on and p == profile then
				table.insert(gState.addCash, { at = now(), amount = tonumber(amount) })
			end
			return origAdd(p, amount, ...)
		end
	end

	state.phase = "income"
	state.status = "observing:income"
	gState.on = true
	local t0, lastHb = os.clock(), os.clock()
	while os.clock() - t0 < INCOME_WINDOW do
		task.wait(1)
		if os.clock() - lastHb >= 30 then
			lastHb = os.clock()
			local last = gState.ticks[#gState.ticks]
			note("G hb %.0fs: checkouts=%d ticks=%d lastTickInc=%s addCash=%d",
				os.clock() - t0, #gState.checkouts, #gState.ticks,
				last and tostring(last.inc) or "-", #gState.addCash)
		end
	end
	gState.on = false
	task.wait(0.5)   -- ให้แถว hud ที่หน่วง 0.2 วิมาถึงก่อน
	EconomyService.AddCash = origAdd
	note("G hb window done: checkouts=%d ticks=%d", #gState.checkouts, #gState.ticks)

	-- เทียบทีละ checkout: (1) = Economy.TotalIncome (2) ไม่เป็น 0 (3) = ค่ารอบ 1 วิของ EconomyService
	-- (4) HUD ไม่ขึ้น +$0/s (5) เงินขึ้นผ่าน AddCash ด้วยยอดเท่ากับที่จ่าย
	local rows, bad = {}, 0
	for i, c in ipairs(gState.checkouts) do
		local tick = nil
		for _, t in ipairs(gState.ticks) do
			if t.at <= c.at + 1.5 and t.at >= c.at - 1.5 then tick = t end
		end
		local hud = nil
		for _, h in ipairs(gState.huds) do
			if h.at >= c.at and h.at <= c.at + 2 and h.syncInc == c.syncInc then hud = h; break end
		end
		local viaAdd = false
		for _, a in ipairs(gState.addCash) do
			if a.amount and math.abs(a.amount - c.amount) < 1 and math.abs(a.at - c.at) <= 1.5 then viaAdd = true end
		end
		local okEq   = c.syncInc ~= nil and math.abs(c.syncInc - c.expect) < 1e-6
		local okNz   = c.syncInc ~= nil and c.syncInc ~= 0
		local okTick = tick ~= nil and tick.inc ~= nil and c.syncInc ~= nil and math.abs(tick.inc - c.syncInc) < 1e-6
		local okHud  = hud ~= nil and hud.text ~= nil and not string.match(hud.text, "^%+%$0/s$")
		local pass = okEq and okNz and okTick and okHud and viaAdd
		if not pass then bad += 1 end
		table.insert(rows, string.format("#%d %s paid=%d syncInc=%s expect=%s tick=%s hud=%s addCash=%s %s",
			i, c.name, c.amount, tostring(c.syncInc), tostring(c.expect),
			tick and tostring(tick.inc) or "-", hud and tostring(hud.text) or "-",
			viaAdd and "yes" or "no", pass and "OK" or "FAIL"))
	end
	gState.rows = rows
	gState.bad = bad
	return rows, bad
end

-- ===== ลำดับการรัน =====
local celebrityDef = GuestDefs.ById.celebrity
local savedMinRep = celebrityDef.minReputation

local function run()
	-- ---------- เฟส LOW: ไม่มีห้องเกรด >= 8 ----------
	state.status = "setup:low"
	applyLayout(LOW_GRADES, 1)
	celebrityDef.minReputation = 0   -- แยกตัวแปร: ปิด gate ชื่อเสียง เหลือ gate เกรดห้องล้วนๆ
	note("celebrity.minReputation %s -> 0 (isolating the room-grade gate)", tostring(savedMinRep))
	local low = observe("low", LOW_WINDOW)
	celebrityDef.minReputation = savedMinRep
	note("celebrity.minReputation restored to %s", tostring(savedMinRep))

	-- ---------- เฟส HIGH: ห้องเกรด 9 + ชื่อเสียงถึงเกณฑ์จริง ----------
	state.status = "setup:high"
	local repHigh = applyLayout(HIGH_GRADES, HIGH_TIER)
	local high = observe("high", HIGH_WINDOW)

	-- ---------- สรุปผล ----------
	state.status = "evaluating"
	state.phase = "evaluate"

	-- A (ก) ครบ 7 ชนิด
	local missing, seenList = {}, {}
	for _, gt in ipairs(GuestDefs.Types) do
		if (high.counts[gt.id] or 0) > 0 then
			table.insert(seenList, string.format("%s@%.1fs×%d", gt.id, high.firstSeen[gt.id] or -1, high.counts[gt.id]))
		else
			table.insert(missing, gt.id)
		end
	end
	addCheck("A", "all-7-guest-types-spawn",
		string.format("ครบทั้ง %d ชนิดภายใน %ds", #GuestDefs.Types, HIGH_WINDOW),
		table.concat(seenList, ", "),
		#missing == 0,
		#missing > 0 and ("ไม่เกิด: " .. table.concat(missing, ", ")) or nil)

	-- B (ข) celebrity ไม่เกิดเมื่อไม่มีห้องเกรด >= 8
	local celLow = low.counts.celebrity or 0
	local controlLow = 0
	for tid, c in pairs(low.counts) do if tid ~= "celebrity" then controlLow += c end end
	addCheck("B", "celebrity-needs-standard-grade-8",
		string.format("celebrity = 0 ตัว (ห้องสูงสุดเกรด %d) และมีแขกชนิดอื่นเกิดจริงเป็นตัวคุม",
			math.max(table.unpack(LOW_GRADES))),
		string.format("celebrity=%d, แขกชนิดอื่นรวม=%d (rep=%d)", celLow, controlLow, low.rep),
		celLow == 0 and controlLow > 0,
		celLow > 0 and "celebrity เกิดทั้งที่ไม่มีห้องเกรด>=8" or
			(controlLow == 0 and "ไม่มีแขกเกิดเลย — ตัวคุมไม่ผ่าน แปลผลเรื่อง celebrity ไม่ได้" or
			string.format("celebrity เกิดได้ในเฟส high %d ตัว", high.counts.celebrity or 0)))

	-- C (ค) เรตเงินของ celebrity
	local stayMult = (Config.GuestStayByTree or {})[treeLevel] or 1
	local celPays, celDetail, celBad = 0, {}, 0
	for _, p in ipairs(payments) do
		if p.name == celebrityDef.name then
			celPays += 1
			local tier = layoutTierByGrade[p.grade] or 1
			local def = RoomDefs.Get(p.grade)
			local income = def and Economy.RoomIncome(def, tier) or 0
			local stayLo = math.max(1, math.floor(celebrityDef.stayMin * stayMult))
			local stayHi = math.max(1, math.floor(celebrityDef.stayMax * stayMult))
			local stdLo = math.floor(income * stayLo * celebrityDef.payStandard)
			local stdHi = math.floor(income * stayHi * celebrityDef.payStandard)
			local vipLo = math.floor(income * stayLo * celebrityDef.payVip)
			local vipHi = math.floor(income * stayHi * celebrityDef.payVip)
			local inStd = p.amount >= stdLo and p.amount <= stdHi
			local inVip = p.amount >= vipLo and p.amount <= vipHi
			if not inStd or inVip then celBad += 1 end
			table.insert(celDetail, string.format(
				"grade%d tier%d จ่าย %d (เรต4.0 => %d..%d, เรต8.0 => %d..%d) %s",
				p.grade, tier, p.amount, stdLo, stdHi, vipLo, vipHi, inStd and "OK" or "OUT"))
		end
	end
	addCheck("C", "celebrity-paid-at-standard-rate-4",
		string.format("ยอดจ่ายอยู่ในช่วงเรต payStandard=%.1f ไม่ใช่ payVip=%.1f (ห้องที่ได้เป็นห้องธรรมดา)",
			celebrityDef.payStandard, celebrityDef.payVip),
		celPays > 0 and table.concat(celDetail, " | ") or "ไม่มี celebrity เช็คเอาท์ในหน้าต่างเวลานี้",
		celPays > 0 and celBad == 0,
		celPays == 0 and (clientReady
			and "ไม่มีข้อมูล: ไม่มี celebrity ทันเช็คเอาท์ใน HighWindow (ขยาย --high ได้)"
			or "ไม่มีข้อมูล: client recorder ไม่ติด") or nil)

	-- D (ง)
	checkAppearance()

	-- E (จ) ไม่มี error ใน console ระหว่างเฟส
	local phaseErrors = {}
	for _, e in ipairs(state.errors) do
		if e.phase == "low" or e.phase == "high" then table.insert(phaseErrors, e.text) end
	end
	addCheck("E", "no-console-errors-during-run",
		"0 error ระหว่างเฟส low/high",
		string.format("%d error (warning %d รายการ ไม่นับ)", #phaseErrors, #state.warnings),
		#phaseErrors == 0,
		#phaseErrors > 0 and table.concat(phaseErrors, " || ") or nil)

	-- F (ฉ) ไม่เกินงบแขกต่อแปลง
	local over = #low.overBudget + #high.overBudget
	local firstOver = low.overBudget[1] or high.overBudget[1]
	local unregistered = low.overWhileGameUnderBudget + high.overWhileGameUnderBudget
	addCheck("F", "guest-count-within-budget",
		"จำนวนแขกที่ active <= Reputation.GuestBudget(rep, rooms, treeLevel) ทุกครั้งที่วัด",
		string.format("low: สูงสุด %d/งบ %d · high: สูงสุด %d/งบ %d (วัด %d ครั้ง)",
			low.maxActive, low.budget, high.maxActive, high.budget, low.samples + high.samples),
		over == 0,
		firstOver and string.format(
			"ทะลุงบ %d ครั้ง ครั้งแรก active=%d budget=%d (LastGuestCount ของเกมตอนนั้น=%s) · %d/%d ครั้งที่ทะลุ ตัวนับของเกมเองยังไม่เกินงบ = มีโมเดลในโลกที่ยังไม่ถูกลงทะเบียนเข้างบ",
			over, firstOver.active, firstOver.budget, tostring(firstOver.counted), unregistered, over) or nil)

	-- G (dl-017) IncomePerSec ตอนเช็คเอาท์
	local gRows, gBad = checkIncomeAtCheckout()
	local gN = #gRows
	addCheck("G", "income-per-sec-nonzero-at-checkout",
		"ทุก checkout: SyncData.IncomePerSec = Economy.TotalIncome(slots) ≠ 0 = ค่ารอบ 1 วิของ EconomyService, HUD ไม่ขึ้น +$0/s, เงินเข้าผ่าน EconomyService.AddCash (อย่างน้อย 3 checkout)",
		gN > 0 and table.concat(gRows, " | ") or "ไม่มี checkout ในหน้าต่าง income",
		gN >= 3 and gBad == 0,
		gN < 3 and string.format("ช่องว่าง: checkout แค่ %d ครั้ง (ต้อง >= 3) — ขยาย IncomeWindow", gN)
			or (gBad > 0 and string.format("ไม่ผ่าน %d/%d checkout", gBad, gN) or nil))

	state.env.repHigh = repHigh
	state.env.stayMult = stayMult
end

local ok, err = pcall(run)

-- ===== คืนสภาพ =====
celebrityDef.minReputation = savedMinRep
pcall(function()
	GuestService.ResetPlot(plot)
	clearRooms()
	profile.Cash          = snapshot.Cash
	profile.RoomItems     = snapshot.RoomItems
	profile.Plot.Slots    = snapshot.Slots
	profile.Plot.UnlockedSlots = snapshot.UnlockedSlots
	if profile.Stats then profile.Stats.Built = snapshot.Built end
	if link then link:Destroy() end
end)

if ok then
	local passed, total = 0, #state.checks
	for _, c in ipairs(state.checks) do if c.pass then passed += 1 end end
	state.summary = { passed = passed, total = total, failed = total - passed }
	state.status = "done"
	note("DONE %d/%d passed", passed, total)
else
	state.status = "error"
	state.error = tostring(err)
	note("ERROR %s", tostring(err))
end
state.finishedAt = os.time()
state.phase = "finished"
publish()
