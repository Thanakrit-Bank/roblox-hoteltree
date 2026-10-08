-- รายได้ passive + รายได้ออฟไลน์ + sync ตัวเลขไป client
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")

local Config   = require(RS.Modules.Config)
local RoomDefs = require(RS.Modules.RoomDefs)
local Economy  = require(RS.Modules.Economy)
local DataService = require(script.Parent.DataService)
local Reputation = require(RS.Modules.Reputation)
local GuestDefs  = require(RS.Modules.GuestDefs)
local NumberFormat = require(RS.Modules.NumberFormat)   -- ยกขึ้นมาจากกลางฟังก์ชัน (เดิม require ทุกครั้งที่มีคนล็อกอิน)

local SyncData = RS.Remotes.SyncData
local Notify   = RS.Remotes.Notify

local EconomyService = {}
local active = {}  -- [userId] = player

local function incomeOf(profile)
    return Economy.TotalIncome(profile.Plot.Slots, RoomDefs)
end

-- 💰 เส้นทางเพิ่มเงินจุดเดียวของ EconomyService — อย่าเขียน profile.Cash ตรง
-- Cash ต้องเป็นจำนวนเต็มเสมอ: floor แล้วเก็บเศษไว้ที่ profile.CashFrac ทบให้รอบถัดไป (ไม่มีเศษหาย)
-- คืน "จำนวนเต็มที่บวกเข้าไปจริง" (0 = ยังสะสมไม่ครบ 1)
function EconomyService.AddCash(profile, amount)
    if not profile then return 0 end
    amount = tonumber(amount)
    -- nil / NaN / inf / ติดลบ = ไม่ทำอะไร (กัน Cash พังจากค่าเพี้ยน)
    if not amount or amount ~= amount or amount == math.huge or amount <= 0 then return 0 end
    local total = amount + (profile.CashFrac or 0)
    local whole = math.floor(total)
    profile.CashFrac = total - whole
    if whole > 0 then profile.Cash += whole end
    return whole
end

-- sync เงิน + รายได้/วินาที ไปยัง client ทันที
function EconomyService.PushSync(player)
    local profile = DataService.Get(player)
    if not profile then return end
    SyncData:FireClient(player, {
        Cash = profile.Cash,
        IncomePerSec = incomeOf(profile),
    })
end

-- ประมาณ "รายได้ออฟไลน์/วินาที" ตาม occupancy จริง (จาก reputation) × payMult เฉลี่ย
-- แทนเรตเต็ม 100% (ห้องไม่เต็มตลอด + ลูกค้าจ่ายไม่ใช่ 1.0 เสมอ) — จูนที่ Config.Offline*
local function estimatedOfflineRate(profile)
	local slots = profile.Plot.Slots or {}
	local fullRate, roomCount, rep = 0, 0, 0
	for _, slot in pairs(slots) do
		local def = RoomDefs.Get(slot.grade)
		if def then
			fullRate += Economy.RoomIncome(def, slot.tier or 1)
			rep += Reputation.RoomRep(slot.grade or 1, slot.tier or 1)
			roomCount += 1
		end
	end
	if roomCount == 0 or fullRate <= 0 then return 0 end
	rep += Reputation.TreeRep(profile.Plot.TreeLevel or 1)
	-- guest supply (ลูกค้าที่อยู่ในห้องพร้อมกันโดยประมาณ) เทียบจำนวนห้อง = occupancy
	-- ใช้ "งบลูกค้า" ตัวเดียวกับ spawn loop จริง → ออฟไลน์สอดคล้องกับออนไลน์
	local treeLv = profile.Plot.TreeLevel or 1
	local budget = Reputation.GuestBudget(rep, roomCount, treeLv)
	-- CEO ข้อ 11[d] (6 ต.ค.): avgPay ถ่วงด้วยความถี่ spawn (1/spawnInterval) แทนเฉลี่ยเท่ากันทุกชนิด
	--   แล้วจำกัดส่วนแบ่งต่อชนิด ≤ TypeShareCap(budget)/budget (นิยามเดียวกับ shareCap ใน GuestService spawn loop) แล้ว renormalise ให้รวม = 1
	--   interval หาย/0 = weight 0 (ไม่หาร 0) · ไม่มีชนิดไหนมี weight เลย = avgPay 1 เหมือนเดิม
	local pays, weights, wSum = {}, {}, 0
	for _, gt in ipairs(GuestDefs.Types) do
		if rep >= (gt.minReputation or 0) then
			local iv = tonumber(gt.spawnInterval) or 0
			local w = (iv > 0) and (1 / iv) or 0
			pays[#pays + 1] = gt.payStandard or gt.payVip or 1
			weights[#weights + 1] = w
			wSum += w
		end
	end
	local inRoom = budget * Reputation.InRoomFraction(treeLv)
	local occupancy = math.clamp(inRoom / roomCount, 0, Config.OfflineMaxOccupancy or 0.9)
	local avgPay = 1
	if wSum > 0 then
		local capFrac = (budget > 0) and math.min(1, Reputation.TypeShareCap(budget) / budget) or 1
		local share, fixed = {}, {}
		for i, w in ipairs(weights) do share[i] = w / wSum end
		-- ชนิดที่เกินเพดานถูกตรึงไว้ที่เพดาน ส่วนที่เหลือแจกตามน้ำหนักให้ชนิดที่ยังไม่ชน วนจนไม่มีใครเกิน
		for _ = 1, #weights do
			local fixedSum, freeW = 0, 0
			for i, w in ipairs(weights) do if fixed[i] then fixedSum += capFrac else freeW += w end end
			if freeW <= 0 then break end
			local over = false
			for i, w in ipairs(weights) do
				if not fixed[i] then
					share[i] = (1 - fixedSum) * w / freeW
					if share[i] > capFrac then share[i] = capFrac; fixed[i] = true; over = true end
				end
			end
			if not over then break end
		end
		local sSum = 0
		for i = 1, #share do sSum += share[i] end
		if sSum > 0 then
			avgPay = 0
			for i = 1, #share do avgPay += (share[i] / sSum) * pays[i] end
		end
	end
	return fullRate * occupancy * avgPay
end

function EconomyService.OnPlayerReady(player, profile)
    -- 💤 รายได้ออฟไลน์ — จ่ายจริงตอนล็อกอิน ผ่าน EconomyService.AddCash จุดเดียว
    --   • ผู้เล่นใหม่ (LastLogout = 0/nil) → elapsed 0 ⇒ ได้ 0
    --   • นาฬิกาเดินย้อน (os.time() < LastLogout) → clamp เหลือ 0 ⇒ ได้ 0 (ไม่ติดลบ)
    --   • หายไปนานแค่ไหน → คิดสูงสุดแค่ Config.MaxOfflineSeconds (8 ชม.)
    local lastLogout = tonumber(profile.LastLogout) or 0
    local elapsed = (lastLogout > 0) and math.clamp(os.time() - lastLogout, 0, Config.MaxOfflineSeconds) or 0
    if elapsed > 0 then
        local earned = estimatedOfflineRate(profile) * elapsed
        local whole = EconomyService.AddCash(profile, earned)
        if whole > 0 then
            -- แจ้งผ่านแชนแนล Notify เดิม (client มี handler อยู่แล้ว) — ไม่สร้าง GUI ใหม่
            Notify:FireClient(player, string.format("Welcome back! Offline income +$%s", NumberFormat.Abbreviate(whole)))
        end
    end
    active[player.UserId] = player
    EconomyService.PushSync(player)
end

function EconomyService.OnPlayerLeaving(player)
    active[player.UserId] = nil
end

function EconomyService.Init()
    task.spawn(function()
        while true do
            task.wait(Config.IncomeSyncInterval)
            for userId, player in pairs(active) do
                local profile = DataService.Get(player)
                if profile then
                    profile.LastLogout = os.time()  -- กันเหนียวกรณี server crash
                    local inc = incomeOf(profile)
                    -- [GuestSystem] passive income disabled; guests pay directly
                    _ = inc
                    SyncData:FireClient(player, {
                        Cash = profile.Cash,
                        IncomePerSec = inc,
                    })
                end
            end
        end
    end)
end

return EconomyService
