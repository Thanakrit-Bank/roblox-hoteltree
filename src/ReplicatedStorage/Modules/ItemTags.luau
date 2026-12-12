--!strict
-- ItemTags (TAG-1, 11 Dec 2026) — shared, data only. Single place that answers
-- "what is this item, which slot may it sit in, where is it usable".
-- Design: out/combat_concept_20261210/ITEMTAG_DESIGN_V2_souta.md §1, §6 + CEO items 58–62.
-- Tags live only in definitions, never in the save.
local ItemTags = {}

ItemTags.T = {
	MainHand = "MainHand", OffHand = "OffHand", TwoHanded = "TwoHanded",
	Head = "Head", Body = "Body", Legs = "Legs", Feet = "Feet", Accessory = "Accessory",
	active = "active", passive = "passive",
	Consumable = "Consumable", Harvest = "Harvest", Block = "Block", Upgradable = "Upgradable",
	Material = "Material", Core = "Core", Blueprint = "Blueprint", Placeable = "Placeable",
}
local T = ItemTags.T

ItemTags.SLOTS = { "Head", "Body", "Legs", "Feet", "MainHand", "OffHand", "Accessory1", "Accessory2" }
ItemTags.HAND_SLOTS = { MainHand = true, OffHand = true }
ItemTags.HOTBAR = "Hotbar"

-- slot name -> tag that makes an item usable there
local SLOT_TAG: { [string]: string } = {
	Head = T.Head, Body = T.Body, Legs = T.Legs, Feet = T.Feet,
	MainHand = T.MainHand, OffHand = T.OffHand,
	Accessory1 = T.Accessory, Accessory2 = T.Accessory,
}
ItemTags.SLOT_TAG = SLOT_TAG

-- CEO Q-N1 (item 58): a spare ("สำรอง") item cannot be used, but its PASSIVE effects keep working.
-- Every def effect is either "passive" (works while sitting in a slot, even spare) or "use"
-- (only while usable). Harvest/mine follow the switch below: CEO item 64 (11 Dec 2026) made Hoe/Axe
-- OffHand passive items, so their harvest/mine bonus keeps working while spare (TAG-3a).
ItemTags.HARVEST_WORKS_WHEN_SPARE = true   -- CEO item 64

ItemTags.EFFECT_KIND = {
	light   = "passive",  -- Torch
	stamina = "passive",  -- Rope
	harvest = "use",      -- Hoe / Axe yield bonus (see switch above)
	mine    = "use",      -- Hoe on ore (CEO Q-N3)
	attack  = "use",      -- weapons
	heal    = "use",      -- consumables are used, never spare
	speed   = "use",
}

function ItemTags.EffectKind(effect: string?): string?
	if effect == nil then return nil end
	if (effect == "harvest" or effect == "mine") and ItemTags.HARVEST_WORKS_WHEN_SPARE then
		return "passive"
	end
	return ItemTags.EFFECT_KIND[effect]
end

-- true = the effect still works while the item is spare (may sit, not usable)
function ItemTags.EffectWorksWhenSpare(effect: string?): boolean
	return ItemTags.EffectKind(effect) == "passive"
end

function ItemTags.Has(def: any, tag: string): boolean
	if type(def) ~= "table" then return false end
	for _, t in ipairs(def.tags or {}) do
		if t == tag then return true end
	end
	return false
end

local ARMOUR = { T.Head, T.Body, T.Legs, T.Feet }

-- hand item = sits in MainHand/OffHand only (CEO Q-N2: never on hotbar 3–7)
function ItemTags.IsHandItem(def: any): boolean
	return ItemTags.Has(def, T.MainHand) or ItemTags.Has(def, T.OffHand)
end

-- equipment = lives in an equipment slot (hand, armour, accessory), not the hotbar
function ItemTags.IsEquipment(def: any): boolean
	if ItemTags.IsHandItem(def) or ItemTags.Has(def, T.Accessory) then return true end
	for _, t in ipairs(ARMOUR) do
		if ItemTags.Has(def, t) then return true end
	end
	return false
end

-- §1.1 may sit (server accepts the move). slot "Hotbar" = hotbar slots 3–7.
function ItemTags.MaySit(def: any, slot: string): boolean
	if type(def) ~= "table" then return false end
	if slot == ItemTags.HOTBAR then
		return not ItemTags.IsEquipment(def)
	end
	if slot == "MainHand" then
		return ItemTags.IsHandItem(def)
	elseif slot == "OffHand" then
		return ItemTags.IsHandItem(def) and not ItemTags.Has(def, T.TwoHanded)
	end
	local tag = SLOT_TAG[slot]
	return tag ~= nil and ItemTags.Has(def, tag)
end

-- usable = may sit there AND carries the tag that names the slot
function ItemTags.UsableIn(def: any, slot: string): boolean
	if not ItemTags.MaySit(def, slot) then return false end
	if slot == ItemTags.HOTBAR then return true end
	local tag = SLOT_TAG[slot]
	return tag ~= nil and ItemTags.Has(def, tag)
end

-- may sit but not usable = "สำรอง"
function ItemTags.IsSpareIn(def: any, slot: string): boolean
	return ItemTags.MaySit(def, slot) and not ItemTags.UsableIn(def, slot)
end

-- where equip-from-bag puts it (nil = bag/hotbar item)
function ItemTags.HomeSlot(def: any): string?
	if ItemTags.Has(def, T.MainHand) then return "MainHand" end
	if ItemTags.Has(def, T.OffHand) then return "OffHand" end
	if ItemTags.Has(def, T.Accessory) then return "Accessory1" end
	for _, t in ipairs(ARMOUR) do
		if ItemTags.Has(def, t) then return t end
	end
	return nil
end

-- ---------- lookup over every item source (lazy require: ShopDefs requires this module) ----------
local Modules = script.Parent
local cache: { [string]: any } = {}
local lib: { [string]: any } = {}
local function mod(name: string): any
	local m = lib[name]
	if m == nil then
		local inst = Modules:FindFirstChild(name)
		m = inst and require(inst :: any) or false
		lib[name] = m
	end
	return m or nil
end

local function synth(id: string, source: string, tags: { string }, extra: any?): any
	local d: any = { id = id, source = source, tags = tags }
	if extra then for k, v in pairs(extra) do d[k] = v end end
	return d
end

local PREFIXES = { "shop:", "material:", "weapon:", "room:", "bp:" }

-- id or ref ("shop:<id>", "material:<id>") -> def with .tags, or nil.
-- "w:<uid>" refs need the profile (EquipService) and return nil here.
function ItemTags.Get(idOrRef: string): any
	if type(idOrRef) ~= "string" or idOrRef == "" then return nil end
	local hit = cache[idOrRef]
	if hit ~= nil then return hit end
	local id = idOrRef
	for _, p in ipairs(PREFIXES) do
		if string.sub(id, 1, #p) == p then id = string.sub(id, #p + 1) break end
	end
	local def: any = nil
	local Shop = mod("ShopDefs")
	local Weapon = mod("WeaponDefs")
	local Core = mod("CoreTierDefs")
	local Mat = mod("MaterialDefs")
	local Bp = mod("BlueprintDefs")
	if Shop and Shop.Get(id) then
		def = Shop.Get(id)
	elseif Weapon and Weapon.Get(id) then
		def = Weapon.Get(id)
	elseif Core and Core.ById and Core.ById[id] then
		def = synth(id, "CoreTierDefs", { T.Core })
	elseif Mat and Mat.Get(id) then
		local m = Mat.Get(id)
		def = synth(id, "MaterialDefs", { (m.group == "core") and T.Core or T.Material }, { group = m.group })
	elseif Bp and Bp.ById and Bp.ById[id] then
		def = synth(id, "BlueprintDefs", { T.Blueprint })
	else
		local g, modelId = string.match(id, "^(%d+)_(.+)$")
		local Room = g and mod("RoomDefs")
		local RoomModel = g and mod("RoomModelDefs")
		if Room and RoomModel and Room.Get(tonumber(g)) and RoomModel.ById and RoomModel.ById[modelId] then
			def = synth(id, "RoomDefs", { T.Placeable, T.active }, { grade = tonumber(g), modelId = modelId })
		end
	end
	if def then cache[idOrRef] = def end -- misses are not cached (rooms can Register later)
	return def
end

return ItemTags
