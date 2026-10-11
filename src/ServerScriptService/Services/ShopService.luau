-- ร้านค้า (Shop) + กระเป๋า (Bag)
--   · ซื้อไอเทมจากโฟลเดอร์ workspace."ไอเทมขาย" (นิยามใน ShopDefs)
--   · effect: heal / speed (กดใช้ หมดไป) · light / stamina / harvest (ถือไว้ มีผลตลอด)
--   · อัปเกรดกระเป๋า: เพิ่ม cap ต่อชนิด + จำนวนช่องพก (Config.BagLevels)
local Players = game:GetService("Players")
local RS      = game:GetService("ReplicatedStorage")

local Config       = require(RS.Modules.Config)
local ShopDefs     = require(RS.Modules.ShopDefs)
local NumberFormat = require(RS.Modules.NumberFormat)
local DataService  = require(script.Parent.DataService)
local RateLimit    = require(RS.Modules.RateLimit)   -- 🛡️ กันยิง remote รัว (ตัวกลางตัวเดียวทั้งเกม)

-- 📮 remote ทุกตัวผ่านตัวห่อกลาง — timeout+warn อยู่ใน Modules.Remotes จุดเดียว (โมดูลนี้ใช้ได้ทั้ง client/server)
-- ⏱ timeout 10 วิ อยู่ในตัวห่อ: หาไม่เจอ → warn ชื่อ remote + บรรทัดผู้เรียก แล้วคืน nil (ไม่ค้างเงียบ)
local Remotes = require(RS.Modules.Remotes)
local Notify              = Remotes.get("Notify")
local RequestBuyShopItem  = Remotes.get("RequestBuyShopItem")
local RequestBagUpgrade   = Remotes.get("RequestBagUpgrade")
local SyncShop            = Remotes.get("SyncShop")
local RequestShopSync     = Remotes.get("RequestShopSync")
if not (Notify and RequestBuyShopItem and RequestBagUpgrade and SyncShop and RequestShopSync) then
    -- ห้าม error ตรงนี้: Main require โมดูลนี้แบบไม่ห่อ pcall — พังที่นี่คือ service ที่เหลือไม่ได้บูตด้วย
    warn("[ShopService] remote ที่จำเป็นไม่ครบ — เฉพาะฟีเจอร์ที่ใช้ remote ตัวที่หายจะถูกปิด (Remotes.get บอกชื่อไว้ข้างบนแล้ว)")
end

local ShopService = {}
local EconomyService, ToolService   -- lazy require (กัน circular)

-- ข้อความเด้งหาผู้เล่น — Notify หายไปไม่ควรทำให้การซื้อ/อัปเกรดพังทั้งระบบ (แค่ไม่มีข้อความ)
local function notify(player, text)
    if Notify then Notify:FireClient(player, text) end
end

-- ---------- กระเป๋า ----------
function ShopService.BagInfo(profile)
    local lv = math.clamp(profile and profile.BagLevel or 1, 1, #Config.BagLevels)
    return Config.BagLevels[lv], lv
end

-- เพดานต่อชนิด (ใช้ร่วมทั้งวัตถุดิบและไอเทมร้าน) — มาจาก Config.BagLevels[lv].cap ทางเดียว
-- 9999 = กันเหนียวเฉยๆ กรณี BagLevels พัง — ตรงกับ cap ทุกระดับ (2026-10-02 เดิม 99) (Config.MaterialStackCap ถูกลบทิ้งแล้ว 2026-09-18 — ไม่มีผู้อ่านอื่น)
function ShopService.StackCap(profile)
    local info = ShopService.BagInfo(profile)
    return (info and info.cap) or 9999
end

-- จำนวน "ชนิด" ที่พกติดตัวได้พร้อมกัน
-- ♾️ (2026-10-01 · CEO สั่ง "กระเป๋าเก็บของได้ไม่จำกัด") ไม่จำกัดจำนวนช่องแล้ว — Config.BagLevels[].slots ไม่ถูกใช้เป็นเพดานอีก
--    เพดานต่อชนิด (cap) ยังเหมือนเดิมทุกอย่าง (StackCap ด้านบน) · ห้ามเอาค่านี้ไป string.format "%d" (math.huge)
function ShopService.SlotCap(profile)
    return math.huge
end

-- 🎒 (2026-10-11 · Inventory v2 dl-041) ความจุแท็บ Items นับเป็นยูนิต: 1 ชิ้น = 1 ยูนิต
--    ใช้ = Σ Inventory (วัตถุดิบ + Core) + Σ ShopItems · ไม่นับ RoomItems / Blueprints / Learned
function ShopService.ItemUnits(profile): number
    local used = 0
    if not profile then return used end
    for _, n in pairs(profile.Inventory or {}) do used += math.max(0, tonumber(n) or 0) end
    for _, n in pairs(profile.ShopItems or {}) do used += math.max(0, tonumber(n) or 0) end
    return used
end

function ShopService.ItemCap(profile): number
    local info = ShopService.BagInfo(profile)
    return (info and info.units) or Config.BagLevels[1].units or 100
end

-- ถือเกินความจุอยู่แล้ว (grandfather) = 0 ไม่ติดลบ · ของเดิมไม่ถูกลบ แค่เก็บเพิ่มไม่ได้
function ShopService.FreeUnits(profile): number
    return math.max(0, ShopService.ItemCap(profile) - ShopService.ItemUnits(profile))
end

function ShopService.PushSync(player)
    local profile = DataService.Get(player); if not profile then return end
    local info, lv = ShopService.BagInfo(profile)
    local nxt = Config.BagLevels[lv + 1]
    if not SyncShop then return end
    SyncShop:FireClient(player, {
        Items    = profile.ShopItems or {},
        BagLevel = lv,
        BagCap   = info.cap,
        BagUnits = info.units,
        BagSlots = info.slots,
        NextCost = nxt and nxt.cost or nil,
        NextCap  = nxt and nxt.cap or nil,
        NextSlots= nxt and nxt.slots or nil,
        NextUnits= nxt and nxt.units or nil,
        OffHand  = profile.OffHand or false,   -- 🤚 ไอเทมในมือซ้าย (false = ว่าง — ส่ง nil ผ่าน remote ไม่ได้)
    })
end

-- ---------- ซื้อ ----------
local function buy(player, itemId)
    local def = ShopDefs.Get(itemId); if not def then return end
    local profile = DataService.Get(player); if not profile then return end
    profile.ShopItems = profile.ShopItems or {}

    local have = profile.ShopItems[itemId] or 0
    local stackMax = math.min(def.stack or 1, ShopService.StackCap(profile))
    if have >= stackMax then
        notify(player, string.format("You already have the max %s (%d)", def.name, stackMax))
        return
    end
    -- 🎒 (Inventory v2 S2) ไอเทมร้านนับเป็นยูนิตในแท็บ Items — เต็มแล้วไม่ขาย และเช็คก่อนหักเงินเสมอ
    if ShopService.FreeUnits(profile) < 1 then
        notify(player, string.format("Bag full (%d/%d) — upgrade your bag", ShopService.ItemUnits(profile), ShopService.ItemCap(profile)))
        return
    end
    if (profile.Cash or 0) < def.price then
        notify(player, "Not enough money (need $"..NumberFormat.Abbreviate(def.price)..")")
        return
    end
    -- เครื่องมือ (stack 1) ซื้อซ้ำไม่ได้ — กันเสียเงินฟรี
    profile.Cash -= def.price
    profile.ShopItems[itemId] = have + 1

    EconomyService = EconomyService or require(script.Parent.EconomyService)
    ToolService    = ToolService    or require(script.Parent.ToolService)
    EconomyService.PushSync(player)
    ShopService.PushSync(player)
    ToolService.Refresh(player)
    notify(player, string.format("Bought %s for $%s", def.name, NumberFormat.Abbreviate(def.price)))
end

-- ---------- ใช้ไอเทม (consumable) ----------
local speedUntil = {}    -- [userId] = os.clock() ที่ผลยาความเร็วหมด

local function applyConsumable(player, def)
    local char = player.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not hum then return false end
    if def.effect == "heal" then
        -- ใช้ได้เสมอ แม้เลือดเต็ม (ผู้ใช้สั่ง 2026-08-22) — เดิมบล็อกไว้ตอน HP เต็ม
        hum.Health = math.min(hum.MaxHealth, hum.Health + (def.value or 50))
        return true
    elseif def.effect == "speed" then
        -- 🔁 กินซ้ำได้ แต่ "ไม่ซ้อนทับ": ความเร็วคงที่ (ไม่บวกทบ) และเวลา **รีเซ็ตใหม่เต็ม** (ไม่สะสมต่อกัน)
        --    client อ่าน SpeedBoost (คุมความเร็ว) + SpeedBoostUntil (นับถอยหลังโชว์เวลาที่เหลือ)
        local dur = def.duration or 20
        local until_ = os.clock() + dur
        speedUntil[player.UserId] = until_
        player:SetAttribute("SpeedBoost", def.value or 8)
        player:SetAttribute("SpeedBoostLeft", dur)
        task.spawn(function()
            while player.Parent and speedUntil[player.UserId] == until_ do
                local left = until_ - os.clock()
                if left <= 0 then break end
                player:SetAttribute("SpeedBoostLeft", math.ceil(left))
                task.wait(0.25)
            end
            -- หมดเวลาเฉพาะเมื่อยังเป็นรอบล่าสุด (ถ้ากินซ้ำ until_ จะเปลี่ยน → รอบเก่าเลิกทำงานเงียบ ๆ)
            if player.Parent and speedUntil[player.UserId] == until_ then
                speedUntil[player.UserId] = nil
                player:SetAttribute("SpeedBoost", 0)
                player:SetAttribute("SpeedBoostLeft", 0)
            end
        end)
        return true
    end
    return false
end

local function use(player, itemId)
    local def = ShopDefs.Get(itemId); if not def then return end
    if def.kind ~= "consumable" then return end   -- equip = ถือแล้วมีผลเอง ไม่ต้องกดใช้
    local profile = DataService.Get(player); if not profile then return end
    local have = (profile.ShopItems or {})[itemId] or 0
    if have <= 0 then return end
    if not applyConsumable(player, def) then return end

    profile.ShopItems[itemId] = have - 1
    if profile.ShopItems[itemId] <= 0 then profile.ShopItems[itemId] = nil end
    ToolService = ToolService or require(script.Parent.ToolService)
    ShopService.PushSync(player)
    ToolService.Refresh(player)
    notify(player, "Used "..def.name)
end

-- ---------- อัปเกรดกระเป๋า ----------
local function upgradeBag(player)
    local profile = DataService.Get(player); if not profile then return end
    local _, lv = ShopService.BagInfo(profile)
    local nxt = Config.BagLevels[lv + 1]
    if not nxt then
        notify(player, "🎒 Bag is already at max level")
        return
    end
    if (profile.Cash or 0) < nxt.cost then
        notify(player, "Not enough money (need $"..NumberFormat.Abbreviate(nxt.cost)..")")
        return
    end
    profile.Cash -= nxt.cost
    profile.BagLevel = lv + 1

    EconomyService = EconomyService or require(script.Parent.EconomyService)
    ToolService    = ToolService    or require(script.Parent.ToolService)
    EconomyService.PushSync(player)
    ShopService.PushSync(player)
    ToolService.Refresh(player)
    notify(player, string.format("🎒 Bag upgraded to Lv.%d — capacity %d units", lv + 1, nxt.units))
end

-- ---------- effect ของไอเทมที่ "ถือไว้" ----------
-- โบนัสเก็บวัตถุดิบ (จอบ/ขวาน) — MaterialService เรียกตอนเก็บ
function ShopService.HarvestMultiplier(player, matId)
    local profile = DataService.Get(player); if not profile then return 1 end
    local items = profile.ShopItems or {}
    local group = ShopDefs.MaterialGroup[matId]
    local char = player.Character
    local held = char and char:FindFirstChildOfClass("Tool")
    local offId = player:GetAttribute("OffHandItem")   -- 🤚 ถือมือซ้ายก็ได้โบนัสเท่ากัน (แค่กดใช้ไม่ได้)
    local mult = 1
    for id, count in pairs(items) do
        local def = ShopDefs.Get(id)
        if def and count > 0 and def.effect == "harvest" and def.group == group then
            -- ต้อง "ถืออยู่" เท่านั้นถึงได้โบนัส — มือขวา (Tool) หรือมือซ้าย (off-hand)
            if (held and held:GetAttribute("ShopItemId") == id) or offId == id then
                mult = math.max(mult, def.value or 2)
            end
        end
    end
    return mult
end

-- ให้ ToolService เรียกได้ตอนผู้เล่นกดใช้ไอเทมจากมือ (Tool.Activated)
function ShopService.UseItem(player, itemId)
    use(player, itemId)
end

function ShopService.Init()
    -- remote หายตัวไหน ปิดเฉพาะฟีเจอร์ที่ใช้ตัวนั้น ไม่ลากทั้ง service ตกไปด้วย
    if RequestBuyShopItem then
        RequestBuyShopItem.OnServerEvent:Connect(function(player, itemId)
            if not RateLimit.check(player, "BuyShopItem", RateLimit.Action) then return end
            if type(itemId) == "string" then buy(player, itemId) end
        end)
    end
    if RequestBagUpgrade then
        RequestBagUpgrade.OnServerEvent:Connect(function(player)
            if RateLimit.check(player, "BagUpgrade", RateLimit.Action) then upgradeBag(player) end
        end)
    end
    -- client ขอ sync เอง หลังต่อ handler เสร็จ (กัน push ตอน join หลุด — pattern เดียวกับ RequestRoomSync)
    local shopSyncQueued = {}   -- [Player]=true ระหว่างรอส่งตามหลัง (ล้างตัวเองใน task.delay)
    if RequestShopSync then
        RequestShopSync.OnServerEvent:Connect(function(player)
            -- ⏱ 1 วิ: ตอบด้วยการ serialize รายการของร้านทั้งก้อน — client ขอแค่ตอนเปิดร้าน/ตอนพร้อม
            -- ⏱ โดนคูลดาวน์ = ไม่ทิ้งเงียบ แต่ส่งตามหลัง 1 ครั้งหลังหมดคูลดาวน์ (controller หลายตัวขอพร้อมกันตอน join
            --    ตัวที่ต่อ handler ช้า เช่น Hotbar จะพลาด reply ตัวแรก แล้วค้างโชว์ x0) — คิวได้ 1 ตัวต่อคน ⇒ ยังไม่เกิน 1 push/วิ
            if RateLimit.check(player, "ShopSync", RateLimit.Sync) then ShopService.PushSync(player)
            elseif not shopSyncQueued[player] then
                shopSyncQueued[player] = true
                task.delay(RateLimit.Sync, function()
                    shopSyncQueued[player] = nil
                    if player.Parent then RateLimit.stamp(player, "ShopSync"); ShopService.PushSync(player) end
                end)
            end
        end)
    end

    -- โคลนโมเดลไอเทมขายไปเก็บที่ ReplicatedStorage.ShopModels (ToolService/UI ใช้ทำภาพ)
    local src = workspace:FindFirstChild("ไอเทมขาย")
    local dst = RS:FindFirstChild("ShopModels")
    if dst then dst:Destroy() end
    dst = Instance.new("Folder"); dst.Name = "ShopModels"; dst.Parent = RS
    if src then
        for _, c in ipairs(src:GetChildren()) do
            local cl = c:Clone()
            for _, d in ipairs(cl:GetDescendants()) do
                if d:IsA("BasePart") then d.Anchored = false; d.CanCollide = false end
            end
            if cl:IsA("BasePart") then cl.Anchored = false; cl.CanCollide = false end
            cl.Parent = dst
        end
    end
    -- 🪄 FlyingCarpet: เอาเฉพาะ "ชิ้นส่วน" ไปทำไอคอน (ตัว Tool จริงเก็บที่ ServerStorage — ToolService clone ไปใช้)
    local carpetSrc = workspace:FindFirstChild("FlyingCarpet")
                   or game:GetService("StarterPack"):FindFirstChild("FlyingCarpet")
                   or game:GetService("ServerStorage"):FindFirstChild("FlyingCarpet")
    if carpetSrc and not dst:FindFirstChild("FlyingCarpet") then
        local icon = Instance.new("Model")
        icon.Name = "FlyingCarpet"
        for _, d in ipairs(carpetSrc:GetChildren()) do
            if d:IsA("BasePart") then
                local p = d:Clone()
                p.Anchored = false; p.CanCollide = false; p.Transparency = 0
                p.Parent = icon
            end
        end
        if #icon:GetChildren() > 0 then icon.Parent = dst else icon:Destroy() end
    end

    Players.PlayerRemoving:Connect(function(p) speedUntil[p.UserId] = nil end)
end

function ShopService.OnPlayerReady(player)
    ShopService.PushSync(player)
end

return ShopService
