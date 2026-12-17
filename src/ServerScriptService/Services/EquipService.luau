-- EquipService (TAG-3b, 11 Dec 2026) — single owner of equipment slots (ITEMTAG_DESIGN_V2 §5, CEO items 43–68).
-- Slot value = item ref: "shop:<id>" (1 unit moved out of ShopItems) or "w:<uid>" (copy stays in Weapons).
-- Rules: Hoe/Axe/Torch home OffHand, MainHand only as spare (64) · spare keeps passive (58/64), spare sword no attack (48)
--        Hoe + Axe together = both harvest bonuses, no weapon (68) · Hammer two-handed: locks OffHand, no Q swap (43/49)
--        Rope -> Accessory slot (65) · no equipment key in Carried (59/65) · bag-full unequip refused, full-bag swap allowed.
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")

local ItemTags = require(RS.Modules.ItemTags)
local WeaponDefs = require(RS.Modules.WeaponDefs)
local RateLimit = require(RS.Modules.RateLimit)
local Config = require(RS.Modules.Config)
local BagCategories = require(RS.Modules.BagCategories) -- BAG-V3: worn items count in equipment, so equip/unequip never changes bag usage
local CollectionService = game:GetService("CollectionService")
local DataService = require(script.Parent.DataService)
local EquipLooks = require(script.Parent.EquipLooks) -- TAG-4 looks on the body
local HotbarService = require(script.Parent.HotbarService) -- SM-2b: equipped items leave their hotbar slot
local DamageService = require(script.Parent.DamageService) -- MONSTER-M2a: target search + damage (Humanoid and HP-attribute targets)

local EquipService = {}
local ToolService, ShopService -- lazy (circular)

local SLOT_SET = {}
for _, s in ipairs(ItemTags.SLOTS) do SLOT_SET[s] = true end
local HANDS = { Main = "MainHand", Off = "OffHand" }
local REF_MAX = 64
local MAX_HEALTH_BASE, MAX_HEALTH_CAP = 100, 200

local getProfile = function(player) return DataService.Get(player) end
local activeHand = setmetatable({}, { __mode = "k" }) -- [player] = "Main" | "Off" | false
local modalOpen = setmetatable({}, { __mode = "k" }) -- TAG-6-FIX5 A: [player] = true while a modal window is open
local modalOnly = setmetatable({}, { __mode = "k" }) -- EUI-S2: [player] = "Inventory" while the Inventory is the only window open
local remotes = {}

local changedEvent = Instance.new("BindableEvent")
EquipService.Changed = changedEvent.Event

local function isRealPlayer(player)
	return typeof(player) == "Instance" and player:IsA("Player")
end

local function notify(player, text, code)
	local n = RS:FindFirstChild("Remotes") and RS.Remotes:FindFirstChild("Notify")
	if n and isRealPlayer(player) then n:FireClient(player, text) end
	return false, code
end

local function equipOf(profile)
	local e = profile.Equipment
	if type(e) ~= "table" then e = {}; profile.Equipment = e end
	for _, s in ipairs(ItemTags.SLOTS) do
		if e[s] == nil then e[s] = false end
	end
	return e
end

local function validRef(ref)
	if type(ref) ~= "string" or #ref == 0 or #ref > REF_MAX then return false end
	return string.match(ref, "^shop:[^%s]+$") ~= nil or string.match(ref, "^w:%w+$") ~= nil
end

-- ref -> def (with tags), plus the shop id / uid
local function defOf(profile, ref)
	if type(ref) ~= "string" then return nil end
	local uid = string.match(ref, "^w:(%w+)$")
	if uid then
		local w = type(profile.Weapons) == "table" and profile.Weapons[uid]
		return w and WeaponDefs.Get(w.d), nil, uid
	end
	local id = string.match(ref, "^shop:(.+)$")
	return id and ItemTags.Get(ref), id, nil
end

local function slotOfRef(equip, ref)
	for _, s in ipairs(ItemTags.SLOTS) do
		if equip[s] == ref then return s end
	end
	return nil
end

-- owned and in the bag (not in any slot)
local function inBag(profile, ref)
	local _, id, uid = defOf(profile, ref)
	if id then return ((profile.ShopItems or {})[id] or 0) >= 1 end
	if uid then return type(profile.Weapons) == "table" and profile.Weapons[uid] ~= nil and slotOfRef(equipOf(profile), ref) == nil end
	return false
end

local function takeFromBag(player, profile, ref)
	local _, id = defOf(profile, ref)
	if id then
		local items = profile.ShopItems
		items[id] -= 1
		if items[id] <= 0 then items[id] = nil end
	end
	HotbarService.RemoveKey(player, ref) -- items 59/65 + SM-2b: its hotbar slot empties (SyncHotbar); off the bar it only leaves Carried
end

local function giveToBag(profile, ref)
	local _, id = defOf(profile, ref)
	if id then
		profile.ShopItems = profile.ShopItems or {}
		profile.ShopItems[id] = (profile.ShopItems[id] or 0) + 1
	end
end

local function isDead(player)
	if not isRealPlayer(player) then return false end
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	return hum ~= nil and hum.Health <= 0
end

local function twoHandLock(profile)
	return ItemTags.Has(defOf(profile, equipOf(profile).MainHand), ItemTags.T.TwoHanded)
end

local function effectOf(def)
	if type(def) ~= "table" then return nil end
	if def.effect then return def.effect end
	if type(def.stats) == "table" and (def.stats.damage or 0) > 0 then return "attack" end
	return nil
end

local function worksIn(def, slot, effect)
	if ItemTags.UsableIn(def, slot) then return true end
	return ItemTags.IsSpareIn(def, slot) and ItemTags.EffectWorksWhenSpare(effect)
end

local function groupMatch(def, group)
	if group == nil then return true end
	if type(def.groups) == "table" then
		for _, g in ipairs(def.groups) do if g == group then return true end end
		return false
	end
	return def.group == group
end

-- ---------- sync + side effects ----------
function EquipService.Snapshot(profile, player)
	local equip = equipOf(profile)
	local slots = {}
	for _, s in ipairs(ItemTags.SLOTS) do
		local ref = equip[s]
		if ref then
			local def, id, uid = defOf(profile, ref)
			local w = uid and profile.Weapons[uid]
			slots[s] = {
				ref = ref, id = id or (w and w.d) or "?", level = w and w.l or nil,
				usable = def ~= nil and ItemTags.UsableIn(def, s), spare = def ~= nil and ItemTags.IsSpareIn(def, s),
			}
		else
			slots[s] = false
		end
	end
	-- EUI-1 (B.2): weapon copies in the Bag only; worn copies are already in slots
	local worn = {}
	for _, s in ipairs(ItemTags.SLOTS) do
		local wuid = type(equip[s]) == "string" and string.match(equip[s], "^w:(%w+)$")
		if wuid then worn[wuid] = true end
	end
	local weapons = {}
	if type(profile.Weapons) == "table" then
		for uid, w in pairs(profile.Weapons) do
			if type(uid) == "string" and not worn[uid] and type(w) == "table" and type(w.d) == "string" then
				weapons[uid] = { d = w.d, l = tonumber(w.l) or 1 }
			end
		end
	end
	return {
		slots = slots,
		active = (player and activeHand[player]) or false,
		twoHandLock = twoHandLock(profile),
		maxHealth = EquipService.MaxHealthFor(profile),
		weapons = weapons,
		weaponCount = BagCategories.Usage(profile).equipment.used, -- BAG-V3: equipment pieces (weapons + shop equipment, worn included)
		weaponCap = BagCategories.CapOf("equipment"), -- BAG-V3: Config.BagCategories.Caps.equipment (nil = unlimited)
	}
end

-- attribute the old client effects read (ShopEffectsController): light first, then stamina, then the OffHand item
function EquipService.EffectItemId(profile)
	local equip = equipOf(profile)
	local best, rank = nil, 9
	for _, s in ipairs(ItemTags.SLOTS) do
		local def, id = defOf(profile, equip[s])
		local eff = effectOf(def)
		if id and eff and worksIn(def, s, eff) then
			local r = (eff == "light" and 1) or (eff == "stamina" and 2) or (s == "OffHand" and 3) or 9
			if r < rank then best, rank = id, r end
		end
	end
	return best
end

-- shop id shown in the left hand (visual only)
function EquipService.OffHandShopId(profile)
	local ref = equipOf(profile).OffHand
	return type(ref) == "string" and string.match(ref, "^shop:(.+)$") or nil
end

function EquipService.Push(player)
	local profile = getProfile(player); if not profile then return end
	if isRealPlayer(player) and remotes.SyncEquipment then
		remotes.SyncEquipment:FireClient(player, EquipService.Snapshot(profile, player))
	end
end

local function changed(player)
	if isRealPlayer(player) then
		ToolService = ToolService or require(script.Parent.ToolService)
		ShopService = ShopService or require(script.Parent.ShopService)
		ToolService.ApplyOffHand(player)
		EquipService.ApplyBody(player, false)
		ToolService.Refresh(player)
		ShopService.PushSync(player)
		EquipService.Push(player)
	end
	changedEvent:Fire(player)
end

-- ---------- public API ----------
function EquipService.Get(player)
	local profile = getProfile(player); if not profile then return nil end
	return table.clone(equipOf(profile))
end

function EquipService.Equip(player, ref, slot)
	local profile = getProfile(player); if not profile then return false, "no_profile" end
	if not validRef(ref) then return false, "bad_ref" end
	if slot ~= nil and not SLOT_SET[slot] then return false, "bad_slot" end
	if isDead(player) then return notify(player, "You can't change equipment while dead.", "dead") end
	local def = defOf(profile, ref)
	if not def or not inBag(profile, ref) then return notify(player, "You don't have that item in your bag.", "not_owned") end
	if not ItemTags.IsEquipment(def) then return notify(player, "That item doesn't go in an equipment slot.", "tag_mismatch") end
	local equip = equipOf(profile)
	if slot == nil then
		slot = ItemTags.HomeSlot(def)
		if slot == "Accessory1" and equip.Accessory1 and not equip.Accessory2 then slot = "Accessory2" end
	end
	if not slot or not ItemTags.MaySit(def, slot) then return notify(player, "That item can't go in that slot.", "tag_mismatch") end
	if slot == "OffHand" and twoHandLock(profile) then
		return notify(player, "Your two-handed weapon locks the off hand.", "slot_locked_twohand")
	end
	local twoHanded = slot == "MainHand" and ItemTags.Has(def, ItemTags.T.TwoHanded)
	local prev = equip[slot]
	takeFromBag(player, profile, ref)
	if prev then giveToBag(profile, prev) end -- equip-swap: one out, one in, allowed with a full bag
	equip[slot] = ref
	if twoHanded and equip.OffHand then
		giveToBag(profile, equip.OffHand)
		equip.OffHand = false
	end
	changed(player)
	return true
end

function EquipService.Unequip(player, slot)
	local profile = getProfile(player); if not profile then return false, "no_profile" end
	if not SLOT_SET[slot] then return false, "bad_slot" end
	local equip = equipOf(profile)
	local ref = equip[slot]
	if not ref then return false, "empty" end
	giveToBag(profile, ref)
	equip[slot] = false
	changed(player)
	return true
end

function EquipService.SwapHands(player)
	local profile = getProfile(player); if not profile then return false, "no_profile" end
	if isDead(player) then return notify(player, "You can't change equipment while dead.", "dead") end
	if twoHandLock(profile) then return notify(player, "A two-handed weapon can't swap hands.", "twohand_lock") end
	local equip = equipOf(profile)
	local main, off = equip.MainHand, equip.OffHand
	if not main and not off then return false, "empty" end
	if main and not ItemTags.MaySit(defOf(profile, main), "OffHand") then return notify(player, "That item can't go in the off hand.", "tag_mismatch") end
	if off and not ItemTags.MaySit(defOf(profile, off), "MainHand") then return notify(player, "That item can't go in the main hand.", "tag_mismatch") end
	equip.MainHand, equip.OffHand = off or false, main or false
	changed(player)
	return true
end

function EquipService.SetActiveHand(player, hand)
	if hand ~= false and not HANDS[hand] then return false end
	local was = activeHand[player] or false
	activeHand[player] = hand
	if (was ~= false) ~= (hand ~= false) then -- TAG-6-FIX4b: draw / stow shows or clears the in-hand looks (server-built, replicated)
		local profile = getProfile(player)
		if profile and player.Character then EquipLooks.SetHands(player.Character, equipOf(profile), profile.Weapons, hand ~= false) end
		if isRealPlayer(player) then -- TAG-6-FIX5 E: the passive OffHand look (Torch/Hoe/Axe) follows draw / stow too
			ToolService = ToolService or require(script.Parent.ToolService)
			ToolService.ApplyOffHand(player)
		end
	end
	EquipService.Push(player)
	return true
end

function EquipService.IsUsable(player, slot)
	local profile = getProfile(player); if not profile or not SLOT_SET[slot] then return false end
	local def = defOf(profile, equipOf(profile)[slot])
	return def ~= nil and ItemTags.UsableIn(def, slot)
end

-- does any equipped item give this effect right now (usable, or spare with a passive effect)
function EquipService.UsableEffect(player, effect, group)
	local profile = getProfile(player); if not profile then return false end
	local equip = equipOf(profile)
	for _, s in ipairs(ItemTags.SLOTS) do
		local def = defOf(profile, equip[s])
		if def and effectOf(def) == effect and groupMatch(def, group) and worksIn(def, s, effect) then return true end
	end
	return false
end

-- harvest yield multiplier for a material group ("ground" / "tree" / "ore"); 1 = no bonus
function EquipService.HarvestMultiplier(player, group)
	local profile = getProfile(player); if not profile or not group then return 1 end
	local equip = equipOf(profile)
	local mult = 1
	for _, s in ipairs(ItemTags.SLOTS) do
		local def = defOf(profile, equip[s])
		if def and def.effect == "harvest" and groupMatch(def, group) and worksIn(def, s, "harvest") then
			mult = math.max(mult, def.value or 2)
		end
	end
	return mult
end

function EquipService.ActiveWeapon(player)
	local profile = getProfile(player); if not profile then return nil end
	local ref = equipOf(profile).MainHand
	local def, _, uid = defOf(profile, ref)
	if not def or effectOf(def) ~= "attack" or not ItemTags.UsableIn(def, "MainHand") then return nil end
	local w = uid and profile.Weapons[uid]
	return { uid = uid, id = def.id, level = w and w.l or 1 }
end

-- TAG-6-FIX4 B: empty-hand punch, the one server melee hit (weapons will reuse it with their own stats).
-- Valid only with nothing in hand: no hand selected (or the selected hand slot is empty) and no hotbar Tool held.
-- Targets (PLAYER-AOE): every living model tagged Config.PunchTargetTag (Humanoid or HP attribute) within Config.PunchRange,
-- full circle around the HumanoidRootPart; each takes the full damage once per swing (DamageService.FindTargets).
-- QA counters (player attributes): EqPunch = punches accepted, EqPunchHit = punches that dealt damage.
-- Hit every target in range once; returns how many took damage.
local function hitAll(player, hrp, char, amount, source)
	local hits = 0
	for _, t in ipairs(DamageService.FindTargets(hrp, Config.PunchRange, char)) do
		if DamageService.Hit(player, t.model, amount, source) then hits += 1 end
	end
	return hits
end

function EquipService.HandsShown(player)
	return activeHand[player] == "Main" or activeHand[player] == "Off"
end

function EquipService.IsModalOpen(player)
	return modalOpen[player] == true
end

function EquipService.Punch(player)
	local profile = getProfile(player); if not profile or isDead(player) then return false end
	if modalOpen[player] then return false end -- TAG-6-FIX5 A: no damage while a window is open
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hrp or char:FindFirstChildWhichIsA("Tool") then return false end
	local hand = activeHand[player]
	if hand and equipOf(profile)[HANDS[hand]] then return false end
	if not RateLimit.check(player, "Punch", Config.PunchCooldown) then return false end
	player:SetAttribute("EqPunch", (tonumber(player:GetAttribute("EqPunch")) or 0) + 1)
	if hitAll(player, hrp, char, Config.PunchDamage, "Punch") == 0 then return true end
	player:SetAttribute("EqPunchHit", (tonumber(player:GetAttribute("EqPunchHit")) or 0) + 1)
	return true
end

function EquipService.MaxHealthFor(profile)
	local equip = equipOf(profile)
	local hp = MAX_HEALTH_BASE
	for _, s in ipairs(ItemTags.SLOTS) do
		local def = defOf(profile, equip[s])
		if def and ItemTags.UsableIn(def, s) and type(def.stats) == "table" then hp += def.stats.health or 0 end
	end
	return math.clamp(hp, MAX_HEALTH_BASE, MAX_HEALTH_CAP)
end

-- TAG-4: rebuild the looks on the body and set MaxHealth (§3.4). HP keeps its value and is only clamped down,
-- so equipping never heals; a fresh spawn (spawned = true) starts full. Returns the new MaxHealth.
function EquipService.ApplyBodyTo(char, profile, spawned)
	if not char or not profile then return nil end
	local plr = Players:GetPlayerFromCharacter(char)
	local handsShown = plr == nil or activeHand[plr] == "Main" or activeHand[plr] == "Off" -- TAG-6-FIX4b
	EquipLooks.Build(char, equipOf(profile), profile.Weapons, handsShown)
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hum then return nil end
	local max = EquipService.MaxHealthFor(profile)
	local hp = hum.Health
	hum.MaxHealth = max
	hum.Health = spawned and max or math.min(hp, max)
	return max
end

function EquipService.ApplyBody(player, spawned)
	if not isRealPlayer(player) then return nil end
	return EquipService.ApplyBodyTo(player.Character, getProfile(player), spawned)
end

-- EUI-1b (addendum §3.2, CEO 76): every entry in profile.Weapons counts, worn copies included
function EquipService.CopyCount(profile)
	local weapons = type(profile) == "table" and profile.Weapons
	if type(weapons) ~= "table" then return 0 end
	local count = 0
	for _ in pairs(weapons) do count += 1 end
	return count
end

-- Callers that charge or consume something ask this before they take it; free = cap - count, never below 0
function EquipService.CanGrant(player, n)
	local profile = getProfile(player); if not profile then return false, 0 end
	local want = math.max(1, math.floor(tonumber(n) or 1))
	local free = BagCategories.Addable(profile, "w:new", want) -- BAG-V3: equipment category room (CEO 76 cap = Caps.equipment)
	return free >= want, free
end

function EquipService.GrantCopy(player, defId, level)
	local profile = getProfile(player); if not profile or not WeaponDefs.Get(defId) then return nil end
	if type(profile.Weapons) ~= "table" then profile.Weapons = {} end
	if BagCategories.Addable(profile, "w:new", 1) < 1 then -- BAG-V3: equipment cap guard, last before the write; NextUid untouched, no Push
		notify(player, BagCategories.RefuseText(profile, "w:new") .. ". Discard an item to get a new one.")
		return nil, "copy_cap"
	end
	local n = math.max(1, tonumber(profile.NextUid) or 1)
	local uid = "w" .. n
	profile.NextUid = n + 1
	profile.Weapons[uid] = { d = defId, l = math.max(1, math.floor(tonumber(level) or 1)) }
	if isRealPlayer(player) then EquipService.Push(player) end -- EUI-1: Bag list updates at once
	return uid
end

function EquipService.DestroyCopy(player, uid)
	local profile = getProfile(player); if not profile or type(profile.Weapons) ~= "table" then return false end
	if not profile.Weapons[uid] or slotOfRef(equipOf(profile), "w:" .. uid) then return false end
	profile.Weapons[uid] = nil
	if isRealPlayer(player) then EquipService.Push(player) end -- EUI-1: Bag list updates at once
	return true
end

-- equipment refs never sit on the hotbar (Carried): hand, armour, accessory, and every weapon copy
function EquipService.IsEquipmentKey(ref)
	if type(ref) ~= "string" then return false end
	if string.match(ref, "^w:") then return true end
	return ItemTags.IsEquipment(ItemTags.Get(ref))
end

function EquipService.IsHandItem(ref)
	if type(ref) ~= "string" then return false end
	if string.match(ref, "^w:") then return true end
	return ItemTags.IsHandItem(ItemTags.Get(ref))
end

-- old RequestOffHand(itemId | nil) path, kept until v8 so the live HUD works before TAG-6
function EquipService.LegacyOffHand(player, itemId)
	if itemId == nil then return EquipService.Unequip(player, "OffHand") end
	if type(itemId) ~= "string" or #itemId == 0 or #itemId > REF_MAX - 5 then return false, "bad_ref" end
	return EquipService.Equip(player, "shop:" .. itemId, "OffHand")
end

-- ---------- remotes ----------
local function remote(name)
	local folder = RS:FindFirstChild("Remotes")
	if not folder then return nil end
	local r = folder:FindFirstChild(name)
	if not r then
		r = Instance.new("RemoteEvent")
		r.Name = name
		r.Parent = folder
	end
	return r
end

local function guarded(fn)
	return function(...)
		local ok, err = pcall(fn, ...)
		if not ok then warn("[EquipService] " .. tostring(err)) end
	end
end

-- TAG-6: requests received per remote (before the rate limit), as a player attribute EqReq_<name>; QA reads it on the server
local function countRequest(plr, name)
	if isRealPlayer(plr) then
		local key = "EqReq_" .. name
		plr:SetAttribute(key, (tonumber(plr:GetAttribute(key)) or 0) + 1)
	end
end

-- TAG-6-FIX5 A: damage taken while a window is open closes it; the lock is released in the same step.
-- A drop to exactly MaxHealth is the equip clamp (ApplyBodyTo), not damage.
local function watchDamage(player, char)
	local hum = char and (char:FindFirstChildOfClass("Humanoid") or char:WaitForChild("Humanoid", 10))
	if not hum or not hum:IsA("Humanoid") then return end
	local last = hum.Health
	hum.HealthChanged:Connect(function(hp)
		local dropped = hp < last and hp < hum.MaxHealth
		last = hp
		if dropped and modalOpen[player] then
			modalOpen[player] = nil; modalOnly[player] = nil
			player:SetAttribute("ModalOpen", nil)
			if remotes.ModalForceClose then remotes.ModalForceClose:FireClient(player) end
		end
	end)
end

function EquipService.OnPlayerReady(player)
	EquipService.ApplyBody(player, true)
	EquipService.Push(player)
	task.spawn(watchDamage, player, player.Character)
	player.CharacterAdded:Connect(function(char)
		modalOpen[player] = nil -- TAG-6-FIX5 A: a new body starts unlocked
		modalOnly[player] = nil
		player:SetAttribute("ModalOpen", nil)
		task.spawn(watchDamage, player, char)
		activeHand[player] = false -- TAG-6-FIX4b: a new body spawns with the weapon put away (no hand selected)
		task.wait(0.5)
		EquipService.ApplyBody(player, true)
		ToolService = ToolService or require(script.Parent.ToolService)
		ToolService.ApplyOffHand(player) -- TAG-6-FIX5 E: respawn = stowed, so no OffHand look
		EquipService.Push(player)
	end)
end

function EquipService.Init()
	for _, n in ipairs({ "RequestEquip", "RequestUnequip", "RequestSwapHands", "RequestSelectHand", "RequestUseHand", "SyncEquipment", "SetModalOpen", "ModalForceClose", "RequestEquipSync" }) do
		remotes[n] = remote(n)
	end
	if remotes.RequestEquipSync then -- EUI5-FIX2: the client asks once its SyncEquipment listeners are connected (same pattern as RequestHotbarSync)
		remotes.RequestEquipSync.OnServerEvent:Connect(guarded(function(plr)
			if not RateLimit.check(plr, "EquipSync", RateLimit.Sync) then return end
			EquipService.Push(plr)
		end))
	end
	if remotes.RequestEquip then
		remotes.RequestEquip.OnServerEvent:Connect(guarded(function(plr, ref, slot)
			if not RateLimit.check(plr, "Equip", 0.2) then return end
			if not validRef(ref) or (slot ~= nil and not SLOT_SET[slot]) then return end
			EquipService.Equip(plr, ref, slot)
		end))
	end
	if remotes.RequestUnequip then
		remotes.RequestUnequip.OnServerEvent:Connect(guarded(function(plr, slot)
			if not RateLimit.check(plr, "Unequip", 0.2) then return end
			if not SLOT_SET[slot] then return end
			EquipService.Unequip(plr, slot)
		end))
	end
	if remotes.RequestSwapHands then
		remotes.RequestSwapHands.OnServerEvent:Connect(guarded(function(plr, source)
			countRequest(plr, "SwapHands")
			if modalOpen[plr] and not (source == "window" and modalOnly[plr] == "Inventory") then return end -- TAG-6-FIX7 + EUI-S2: only the Inventory window, open alone, may swap
			if not RateLimit.check(plr, "SwapHands", 0.2) then return end
			EquipService.SwapHands(plr)
		end))
	end
	if remotes.RequestSelectHand then
		remotes.RequestSelectHand.OnServerEvent:Connect(guarded(function(plr, hand)
			countRequest(plr, "SelectHand")
			if modalOpen[plr] then return end -- TAG-6-FIX7: no draw/switch while a window is open
			if not RateLimit.check(plr, "SelectHand", 0.1) then return end
			if hand ~= false and not HANDS[hand] then return end
			EquipService.SetActiveHand(plr, hand)
		end))
	end
	if remotes.RequestUseHand then
		remotes.RequestUseHand.OnServerEvent:Connect(guarded(function(plr, hand, aim)
			countRequest(plr, "UseHand")
			if modalOpen[plr] then return end -- TAG-6-FIX5 A: refused while a window is open
			if hand == "Punch" then EquipService.Punch(plr); return end -- TAG-6-FIX4 B, own cooldown inside
			if not RateLimit.check(plr, "UseHand", 0.2) then return end
			if not HANDS[hand] then return end
			if aim ~= nil then
				local hrp = plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
				if typeof(aim) ~= "Vector3" or aim.Magnitude ~= aim.Magnitude or not hrp or (aim - hrp.Position).Magnitude > 512 then return end
			end
			-- MONSTER-M2f: a weapon in the drawn hand hits through DamageService. The client sends only the hand:
			-- damage, cooldown and range come from the server (def stats; range = Config.PunchRange, no def has a range); PLAYER-AOE: every target in range
			if activeHand[plr] ~= hand or isDead(plr) or not EquipService.IsUsable(plr, HANDS[hand]) then return end
			local profile = getProfile(plr); if not profile then return end
			local def = defOf(profile, equipOf(profile)[HANDS[hand]])
			local stats = def and def.stats
			local damage = type(stats) == "table" and tonumber(stats.damage) or 0
			if damage <= 0 or damage ~= damage then return end -- Hoe / Axe (CEO Q-N5): no hit
			local char = plr.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			if not hrp or char:FindFirstChildWhichIsA("Tool") then return end
			local cooldown = tonumber(stats.cooldown) or Config.PunchCooldown
			if not RateLimit.check(plr, "Weapon_" .. tostring(def.id), cooldown) then return end
			plr:SetAttribute("EqWeapon", (tonumber(plr:GetAttribute("EqWeapon")) or 0) + 1)
			if hitAll(plr, hrp, char, damage, tostring(def.id)) == 0 then return end
			plr:SetAttribute("EqWeaponHit", (tonumber(plr:GetAttribute("EqWeaponHit")) or 0) + 1)
		end))
	end
	if remotes.SetModalOpen then
		remotes.SetModalOpen.OnServerEvent:Connect(guarded(function(plr, open, only)
			countRequest(plr, "SetModalOpen")
			if type(open) ~= "boolean" then return end
			if open and isDead(plr) then return end
			modalOpen[plr] = open or nil
			modalOnly[plr] = (open == true and type(only) == "string" and #only <= 16 and only == "Inventory") and "Inventory" or nil -- EUI-S2
			plr:SetAttribute("ModalOpen", open or nil) -- TAG-6-FIX7: server-owned copy that other services read
		end))
	end
	Players.PlayerRemoving:Connect(function(plr) activeHand[plr] = nil; modalOpen[plr] = nil; modalOnly[plr] = nil end)
end

-- Studio-only test seam: point Get at a fake profile table (Edit harness, no live player)
if game:GetService("RunService"):IsStudio() then
	EquipService._QA = {
		SetProfileSource = function(fn) getProfile = fn end,
		ValidRef = validRef,
	}
end

return EquipService
