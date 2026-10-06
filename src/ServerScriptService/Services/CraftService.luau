-- คราฟต์ห้องพักจากวัตถุดิบ -> ได้ไอเทมห้อง (RoomItems) ไปวางเอง
-- itemKey = "<grade>_<modelId>" เช่น "3_ห้องพักธรรมดา-2" (modelId จาก RoomModelDefs — เกรดเดียวกันแตกหลาย key ตามแบบ)
local RS = game:GetService("ReplicatedStorage")

local Config        = require(RS.Modules.Config)
local RoomDefs      = require(RS.Modules.RoomDefs)
local RoomModelDefs = require(RS.Modules.RoomModelDefs)
local DataService   = require(script.Parent.DataService)
local ToolService   = require(script.Parent.ToolService)  -- อัปเดต hotbar เมื่อคลังเปลี่ยน (ToolService require แค่ DataService — ไม่ circular)
local RateLimit     = require(RS.Modules.RateLimit)       -- 🛡️ คูลดาวน์กลาง (เดิมมีตาราง lastAction ของตัวเอง)

-- 🏨 Blueprint Craft M5 (2026-10-03 · PLAN_FINAL_v2 §5.1/§5.4): คราฟห้องโซนจากสูตร (ของ ×10 + Core 1 + เงิน)
local RecipeDefs     = require(RS.Modules.RecipeDefs)
local CoreTierDefs   = require(RS.Modules.CoreTierDefs)
local RoomDesignDefs = require(RS.Modules.RoomDesignDefs)
local BlueprintDefs  = require(RS.Modules.BlueprintDefs)
local CraftRoll      = require(script.Parent.CraftRoll)   -- ตัวทอย pure (ไม่มีเลขโอกาสในไฟล์นี้)

local Notify        = RS.Remotes.Notify
local SyncInventory = RS.Remotes.SyncInventory
local SyncRoomItems = RS.Remotes.SyncRoomItems
local RequestRecycleRoom = RS.Remotes.RequestRecycleRoom
local RequestDiscardItem  = RS.Remotes.RequestDiscardItem
local RequestCraftRoom = RS.Remotes:FindFirstChild("RequestCraftRoom")   -- ไม่มี → สร้างตอน Init (§5.4)
local CraftResult      = RS.Remotes:FindFirstChild("CraftResult")
-- M7: อัตรา Recycle อ่าน RecipeDefs.Recycle.rate (§3.8) จุดเดียว
local MaterialDefs   -- lazy require — ชื่อวัตถุดิบในข้อความ Recycle
local ACTION_COOLDOWN = 0.3    -- วินาทีขั้นต่ำระหว่างคำขอ craft/recycle/discard ต่อผู้เล่น (กันยิงรัว)
local CRAFT_EXTRA_DIST = 8     -- เผื่อจากระยะ CraftPrompt (lag/ขอบโต๊ะ) — server เช็คระยะถึง "โต๊ะที่ prompt เกาะ" จริง
local PlotService              -- lazy require (กัน circular)
local EconomyService           -- lazy require (กัน circular) — ใช้ PushSync ส่งยอดเงินใหม่ให้ client หลังหักค่าคราฟ

-- คืน true = "เร็วเกิน ทิ้งคำขอนี้" — คงความหมายเดิมไว้ จุดเรียกทั้ง 3 จุดไม่ต้องกลับตรรกะ
-- (ตัวนับเวลาย้ายไปอยู่ Modules.RateLimit แล้ว — craft/recycle/discard ใช้ key เดียวกันเหมือนเดิม)
local function throttled(player)
    return not RateLimit.check(player, "CraftAction", ACTION_COOLDOWN)
end

-- ต้องอยู่ที่โต๊ะคราฟในแปลงของตัวเอง — วัดถึงชิ้นที่ CraftPrompt เกาะ (โต้ะในโมเดล)
--    ⚠️ อย่าวัดจาก CraftStation: มันอยู่กลาง bounding box ของแท่น ห่างโต้ะ ~32 studs (วัดจริง 2026-09-12 ทุกแปลง)
local function nearOwnCraftTable(player)
    PlotService = PlotService or require(script.Parent.PlotService)
    local plot = PlotService.GetPlot(player)
    local prompt = plot and plot:FindFirstChild("CraftPrompt", true)
    local host = prompt and prompt.Parent
    local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
    if not (host and host:IsA("BasePart") and hrp) then return false end
    return (hrp.Position - host.Position).Magnitude <= prompt.MaxActivationDistance + CRAFT_EXTRA_DIST
end

local CraftService = {}

-- ──────────── RequestCraftRoom(player, reqId, designId, coreTier) — §5.1 ────────────
-- เช็คครบก่อนหัก · ทอยก่อนเขียน · ไม่มี yield ทั้ง handler · code ไม่ OK ⇒ โปรไฟล์ไม่เปลี่ยน (รวม Cash)
local craftRng = Random.new()
local busy, lastReq = {}, {}   -- [player] — ล้างตอน PlayerRemoving (Init)
local CORE_ID = {}             -- [tier] = "Core_F"… จาก CoreTierDefs.Tiers (ไม่เขียนมือ)
for _, t in ipairs(CoreTierDefs.Tiers) do CORE_ID[t.tier] = t.id end

-- R4: โมเดลห้องต้องมีใน RS.RoomModels (หลัง syncRoomModels) ไม่งั้นวางไม่ได้
local function modelReady(modelId)
    local rm = RS:FindFirstChild("RoomModels")
    return rm ~= nil and rm:FindFirstChild(modelId) ~= nil
end

local function sendResult(player, res)
    if CraftResult then CraftResult:FireClient(player, res) end
end

-- คืน code, extra — ทุกทางออกที่ไม่ใช่ "OK" เกิดก่อนบล็อกเขียน (ข้อ 11) เสมอ
local function craftRoom(player, reqId, designId, coreTier)
    if throttled(player) then return "THROTTLED" end                                         -- 1
    if type(reqId) ~= "number" or reqId ~= reqId or reqId == lastReq[player] then          -- 2
        return "DUPLICATE"
    end
    local design = type(designId) == "string" and RoomDesignDefs.ById[designId] or nil     -- 3
    if not design or type(coreTier) ~= "number" or coreTier ~= math.floor(coreTier)
        or coreTier < 1 or coreTier > CoreTierDefs.MaxGrade then
        return "BAD_ARGS"
    end
    local profile = DataService.Get(player); if not profile then return "NOT_READY" end    -- 4
    if not nearOwnCraftTable(player) then return "TOO_FAR" end                            -- 5
    local zoneKey = BlueprintDefs.ZoneKey[design.zone]                                     -- 6
    if not (zoneKey and profile.Learned and profile.Learned["bp_zone_" .. zoneKey] == true) then
        return "NOT_LEARNED"
    end
    local recipe = RecipeDefs.Get(designId)                                                 -- 7 (R1/R2/R7 + R9 + R4)
    local models = RoomModelDefs.ByDesign[designId]
    local coreId = CORE_ID[coreTier]
    local cash = RecipeDefs.CashFor(designId, coreTier)
    if not (recipe and RecipeDefs.IsEnabled(designId) and CoreTierDefs.CraftEnabled
        and models and models.normal and models.vip and modelReady(models.normal) and modelReady(models.vip)
        and coreId and type(cash) == "number" and cash > 0) then
        return "DISABLED"
    end
    local missing = {}                                                                      -- 8
    for matId, qty in pairs(recipe.pieces) do
        local have = profile.Inventory[matId] or 0
        if have < qty then missing[matId] = qty - have end
    end
    if next(missing) then return "MISSING_ITEMS", { missing = missing } end
    if (profile.Inventory[coreId] or 0) < recipe.core then return "NO_CORE" end             -- 9
    if (profile.Cash or 0) < cash then return "NOT_ENOUGH_CASH", { need = cash } end       -- 9b

    local grade = CraftRoll.grade(craftRng, coreTier)                                       -- 10 ทอยก่อนหักของ
    if not grade then return "DISABLED" end
    local vip = CraftRoll.vip(craftRng)
    local itemKey = grade .. "_" .. (vip and models.vip or models.normal)

    profile.Cash -= cash                                                                    -- 11 บล็อกเดียว ไม่มี yield
    for matId, qty in pairs(recipe.pieces) do
        local left = profile.Inventory[matId] - qty
        profile.Inventory[matId] = left > 0 and left or nil
    end
    local coreLeft = profile.Inventory[coreId] - recipe.core
    profile.Inventory[coreId] = coreLeft > 0 and coreLeft or nil
    profile.RoomItems[itemKey] = (profile.RoomItems[itemKey] or 0) + 1
    profile.CraftStats = profile.CraftStats or { Rooms = 0, Vip = 0, Recycled = 0 }
    profile.CraftStats.Rooms = (profile.CraftStats.Rooms or 0) + 1
    if vip then profile.CraftStats.Vip = (profile.CraftStats.Vip or 0) + 1 end
    lastReq[player] = reqId                                                                 -- 12
    return "OK", { itemKey = itemKey, grade = grade, vip = vip, paid = cash, profile = profile, design = designId }
end

function CraftService.RequestCraftRoom(player, reqId, designId, coreTier)
    if busy[player] then                                                                    -- 0
        sendResult(player, { reqId = reqId, ok = false, code = "BUSY" })
        return "BUSY"
    end
    busy[player] = true
    local okCall, code, extra = pcall(craftRoom, player, reqId, designId, coreTier)
    busy[player] = nil   -- ปลดทุกทางออก (รวม error)
    if not okCall then
        warn("[Craft] RequestCraftRoom error: " .. tostring(code))
        code, extra = "DISABLED", nil
    end
    extra = extra or {}
    if code ~= "OK" then
        sendResult(player, { reqId = reqId, ok = false, code = code, need = extra.need, missing = extra.missing })
        return code
    end
    local profile = extra.profile                                                           -- 13
    EconomyService = EconomyService or require(script.Parent.EconomyService)
    EconomyService.PushSync(player)
    SyncInventory:FireClient(player, profile.Inventory)
    SyncRoomItems:FireClient(player, profile.RoomItems)
    ToolService.Refresh(player)
    sendResult(player, { reqId = reqId, ok = true, code = "OK", itemKey = extra.itemKey, grade = extra.grade, vip = extra.vip, paid = extra.paid })
    print(("[Craft] %s %s core%d→%d vip=%s paid=%d %s"):format(                           -- 14
        tostring(player.UserId), extra.design, coreTier, extra.grade, tostring(extra.vip), extra.paid, extra.itemKey))
    return code
end

-- ──────────── RequestRecycleRoom(player, itemKey) — §3.8 (M7) ────────────
-- ห้องในคลัง (RoomItems) → วัตถุดิบสุ่ม k = floor(rate × N) ชิ้นจากสูตรของแบบนั้น · ไม่คืน Core/เงิน [CEO C8]
-- ไม่มีสูตร / StandardRoom (pool "pull") → NOT_RECYCLABLE ห้องไม่หาย [CEO W4] · ทอยก่อนเขียน · ไม่มี yield
local recycleRng = Random.new()
local busyRecycle = {}   -- [player] — ล้างตอน PlayerRemoving (Init)

local function recycleRoom(player, itemKey)
    if throttled(player) then return "THROTTLED" end
    if typeof(itemKey) ~= "string" then return "BAD_ARGS" end
    local profile = DataService.Get(player); if not profile then return "NOT_READY" end
    if (profile.RoomItems[itemKey] or 0) <= 0 then return "BAD_ARGS" end   -- ไม่มีห้องนี้ในคลัง
    local modelId = itemKey:match("^%d+_(.+)$")
    local rmDef = modelId and RoomModelDefs.Get(modelId)                    -- VIP ชี้ design เดียวกับแบบปกติ
    local recipe = rmDef and rmDef.pool ~= "pull" and rmDef.design and RecipeDefs.Get(rmDef.design) or nil
    if not (recipe and recipe.total and recipe.total > 0) then return "NOT_RECYCLABLE" end
    local cap = require(script.Parent.ShopService).StackCap(profile)

    local back, k = CraftRoll.recycle(recycleRng, recipe)                   -- ทอยก่อนเขียน

    local left = profile.RoomItems[itemKey] - 1                              -- บล็อกเดียว ไม่มี yield: เอาห้องออกก่อน
    profile.RoomItems[itemKey] = left > 0 and left or nil
    local got, lost = {}, 0
    for matId, n in pairs(back) do                                           -- แล้วจ่ายของ (clamp cap เดิม · เกิน = หาย)
        local cur = profile.Inventory[matId] or 0
        local new = math.min(cur + n, math.max(cap, cur))
        lost += cur + n - new
        if new > cur then got[matId] = new - cur end
        profile.Inventory[matId] = new > 0 and new or nil
    end
    if type(profile.CraftStats) == "table" and profile.CraftStats.Recycled ~= nil then
        profile.CraftStats.Recycled += 1
    end
    return "OK", { profile = profile, refund = got, k = k, lost = lost, name = rmDef.displayName or modelId }
end

function CraftService.RequestRecycleRoom(player, itemKey)
    if busyRecycle[player] then
        sendResult(player, { reqId = nil, ok = false, code = "BUSY" })
        return "BUSY"
    end
    busyRecycle[player] = true
    local okCall, code, extra = pcall(recycleRoom, player, itemKey)
    busyRecycle[player] = nil   -- ปลดทุกทางออก (รวม error)
    if not okCall then
        warn("[Recycle] RequestRecycleRoom error: " .. tostring(code))
        code, extra = "NOT_RECYCLABLE", nil
    end
    if code ~= "OK" then
        sendResult(player, { reqId = nil, ok = false, code = code })
        if code == "NOT_RECYCLABLE" then
            Notify:FireClient(player, "This room can't be recycled (roll-only rooms can only be discarded)")
        elseif code == "BAD_ARGS" and typeof(itemKey) == "string" then
            Notify:FireClient(player, "You don't have this room item")   -- ข้อความเดียวกับ PlotService.RequestPlaceRoom
        end
        return code
    end
    local profile = extra.profile
    SyncInventory:FireClient(player, profile.Inventory)
    SyncRoomItems:FireClient(player, profile.RoomItems)
    ToolService.Refresh(player)
    sendResult(player, { reqId = nil, ok = true, code = "OK", refund = extra.refund })
    MaterialDefs = MaterialDefs or require(RS.Modules.MaterialDefs)
    local parts = {}
    for matId, n in pairs(extra.refund) do
        local m = MaterialDefs.ById and MaterialDefs.ById[matId]
        table.insert(parts, n .. " " .. (m and m.name or matId))
    end
    table.sort(parts)
    Notify:FireClient(player, string.format("Recycled %s — %d%% materials returned", extra.name, math.floor(RecipeDefs.Recycle.rate * 100 + 0.5))
        .. (#parts > 0 and (": " .. table.concat(parts, ", ")) or "")
        .. (extra.lost > 0 and string.format(" (%d lost: bag full)", extra.lost) or ""))
    print(("[Recycle] %s %s k=%d lost=%d"):format(tostring(player.UserId), itemKey, extra.k, extra.lost))
    return code
end

function CraftService.RequestDiscardItem(player, cat, id, amount)
    if throttled(player) then return end
    if typeof(id) ~= "string" then return end
    local profile = DataService.Get(player); if not profile then return end
    local n = math.max(1, math.floor(tonumber(amount) or 1))
    if cat == "material" then
        local have = profile.Inventory[id] or 0
        if have <= 0 then return end
        profile.Inventory[id] = (have - n > 0) and (have - n) or nil
        SyncInventory:FireClient(player, profile.Inventory)
        ToolService.Refresh(player)
        Notify:FireClient(player, "Discarded material")
    elseif cat == "room" then
        local itemKey = tostring(id)
        local have = profile.RoomItems[itemKey] or 0
        if have <= 0 then return end
        profile.RoomItems[itemKey] = (have - n > 0) and (have - n) or nil
        SyncRoomItems:FireClient(player, profile.RoomItems)
        ToolService.Refresh(player)
        Notify:FireClient(player, "Discarded room item")
    elseif cat == "blueprint" then   -- M4 หั่น 4: ทิ้งใบ · ตรวจ/หักใน DataService.DiscardBlueprint · ไม่มีใบ/bpId มั่ว = ไม่ทำอะไร
        local ok = DataService.DiscardBlueprint(profile, id, n)
        if not ok then return end
        local r = RS.Remotes:FindFirstChild("SyncCraftBook")
        if r then r:FireClient(player, DataService.CraftBook(profile)) end
        Notify:FireClient(player, "Discarded blueprint")
    end
end

-- ──────────── RequestUseBlueprint(player, bpId) — §5.2 / B.4.1 (M4) ────────────
-- เช็ค/หักทั้งหมดอยู่ใน DataService.UseBlueprint (ไม่ yield) · ที่นี่: rate limit + ชนิด arg + ส่งผล + Sync เฉพาะตอนสำเร็จ
local function syncCraftBook(player, data)
    local r = RS.Remotes:FindFirstChild("SyncCraftBook")
    if r and data then r:FireClient(player, DataService.CraftBook(data)) end
end

function CraftService.RequestUseBlueprint(player, bpId)
    local code = nil
    if throttled(player) then code = "THROTTLED"                                            -- 1
    elseif typeof(bpId) ~= "string" then code = "BAD_ARGS"                                  -- 2 (ById เช็คต่อใน DataService)
    end
    local data = not code and DataService.Get(player) or nil
    if not code and not data then code = "NOT_READY" end
    if not code then
        local ok, c = DataService.UseBlueprint(data, bpId)                                  -- 2-5
        code = ok and "OK" or (c or "BAD_ARGS")
    end
    if code ~= "OK" then
        sendResult(player, { reqId = nil, ok = false, code = code }); return code
    end
    syncCraftBook(player, data)                                                             -- 6
    ToolService.Refresh(player)
    sendResult(player, { reqId = nil, ok = true, code = "OK" })
    Notify:FireClient(player, "Blueprint learned! New room designs unlocked")
    print(("[BPUse] %s %s"):format(tostring(player.UserId), bpId))
    return code
end

function CraftService.OnPlayerReady(player, profile)
    syncCraftBook(player, DataService.Get(player))   -- §5.4 SyncCraftBook ตอนโหลดโปรไฟล์เสร็จ (M4)
end

function CraftService.Init()
    local stray = workspace:FindFirstChild("CraftStation")
    if stray then stray:Destroy() end
    RequestRecycleRoom.OnServerEvent:Connect(function(p, itemKey) CraftService.RequestRecycleRoom(p, itemKey) end)
    RequestDiscardItem.OnServerEvent:Connect(function(p, cat, id, amt) CraftService.RequestDiscardItem(p, cat, id, amt) end)
    -- 🏨 M5: remote ใหม่ server สร้างเองถ้าไม่มี (§5.4)
    for _, name in ipairs({ "RequestCraftRoom", "CraftResult", "RequestUseBlueprint", "SyncCraftBook", "RequestCraftBookSync" }) do   -- M4: +2 ตัวท้าย · e2e: +pull
        if not RS.Remotes:FindFirstChild(name) then
            local r = Instance.new("RemoteEvent"); r.Name = name; r.Parent = RS.Remotes
        end
    end
    RequestCraftRoom = RS.Remotes.RequestCraftRoom
    CraftResult = RS.Remotes.CraftResult
    RequestCraftRoom.OnServerEvent:Connect(function(p, reqId, designId, coreTier) CraftService.RequestCraftRoom(p, reqId, designId, coreTier) end)
    RS.Remotes.RequestUseBlueprint.OnServerEvent:Connect(function(p, bpId) CraftService.RequestUseBlueprint(p, bpId) end)   -- M4 §5.2
    local lastPull = {}   -- e2e: pull guard (แยกจาก throttled ของ RequestCraftRoom) — ล้างตอน PlayerRemoving ข้างล่าง
    RS.Remotes.RequestCraftBookSync.OnServerEvent:Connect(function(p)   -- pull: client ขอ CraftBook เอง (push ตอนโหลดอาจมาก่อนตัวฟัง)
        local now = os.clock()
        if lastPull[p] and now - lastPull[p] < 1 then return end
        lastPull[p] = now
        syncCraftBook(p, DataService.Get(p))
    end)
    game:GetService("Players").PlayerRemoving:Connect(function(p) busy[p] = nil; lastReq[p] = nil; busyRecycle[p] = nil; lastPull[p] = nil end)
    -- ไม่ต้องล้างตารางเองแล้ว — Modules.RateLimit ล้าง entry ตอน PlayerRemoving ให้ทั้งเกมที่เดียว
end

return CraftService
