-- รายได้ passive + รายได้ออฟไลน์ + sync ตัวเลขไป client
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")

local Config   = require(RS.Modules.Config)
local RoomDefs = require(RS.Modules.RoomDefs)
local Economy  = require(RS.Modules.Economy)
local DataService = require(script.Parent.DataService)
local Reputation = require(RS.Modules.Reputation)
local GuestDefs  = require(RS.Modules.GuestDefs)

local SyncData = RS.Remotes.SyncData
local Notify   = RS.Remotes.Notify

local EconomyService = {}
local active = {}  -- [userId] = player

local function incomeOf(profile)
    return Economy.TotalIncome(profile.Plot.Slots, RoomDefs)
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
	local paySum, payN = 0, 0
	for _, gt in ipairs(GuestDefs.Types) do
		if rep >= (gt.minReputation or 0) then
			paySum += (gt.payStandard or gt.payVip or 1); payN += 1
		end
	end
	local inRoom = budget * Reputation.InRoomFraction(treeLv)
	local occupancy = math.clamp(inRoom / roomCount, 0, Config.OfflineMaxOccupancy or 0.9)
	local avgPay = (payN > 0) and (paySum / payN) or 1
	return fullRate * occupancy * avgPay
end

function EconomyService.OnPlayerReady(player, profile)
    -- รายได้ออฟไลน์: คำนวณจาก timestamp (มีเพดานกันโกง/บั๊ก)
    local lastLogout = profile.LastLogout or 0
    local elapsed = (lastLogout > 0) and math.clamp(os.time() - lastLogout, 0, Config.MaxOfflineSeconds) or 0
    if elapsed > 0 then
        local earned = estimatedOfflineRate(profile) * elapsed
        if earned > 0 then
            profile.Cash += earned
            local NumberFormat = require(RS.Modules.NumberFormat)
            Notify:FireClient(player, string.format("Welcome back! Offline income +$%s", NumberFormat.Abbreviate(earned)))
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
