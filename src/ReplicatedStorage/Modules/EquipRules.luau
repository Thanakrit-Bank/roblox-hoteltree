--!strict
-- EquipRules (TAG-6, 13 Dec 2026): pure decisions for the hand slots, shared by EquipController and Edit tests.
-- Input is one SyncEquipment slot entry: false | { ref, id, level?, usable, spare } (ITEMTAG_DESIGN_V2 §5.2).
local ItemTags = require(script.Parent.ItemTags)

export type SlotEntry = { ref: string, id: string, level: number?, usable: boolean, spare: boolean }

local EquipRules = {}

local function defOf(entry: any): any
	if type(entry) ~= "table" or type(entry.id) ~= "string" then return nil end
	return ItemTags.Get(entry.id)
end

-- Q / Y / Swap are locked while the MainHand slot holds a TwoHanded item, drawn or not (§2, item 49)
function EquipRules.TwoHandLocked(mainEntry: any): boolean
	local def = defOf(mainEntry)
	return def ~= nil and ItemTags.Has(def, ItemTags.T.TwoHanded)
end

-- a hand slot has a use action: usable there, not spare, and not a passive (worn-effect) item like Torch / Hoe / Axe
function EquipRules.CanUse(entry: any): boolean
	if type(entry) ~= "table" or entry.usable ~= true or entry.spare == true then return false end
	local def = defOf(entry)
	return def ~= nil and not ItemTags.Has(def, "passive")
end

-- Guard button: hidden when OffHand is empty or holds a spare / passive item
function EquipRules.GuardVisible(offEntry: any): boolean
	return EquipRules.CanUse(offEntry)
end

-- small label under a hand slot: "สำรอง" for a spare item, otherwise the slot name
function EquipRules.Badge(entry: any, hand: string): string
	if type(entry) == "table" and entry.spare == true then return "สำรอง" end
	return hand == "Main" and "หลัก" or "รอง"
end

-- ===== EUI-2 (15 Dec 2026): dropdown + drag rules for the merged Character + Bag window =====
-- Spec: EQUIP_UI_V2_CONTRACT_souta.md §C/§D + ADDENDUM §1.1, §1.2, §2.5, §2.6, §3.4 (addendum wins).
-- Pure functions: they read only the tables passed in. state = {
--   equip = SyncEquipment payload { slots, twoHandLock, weapons, weaponCount, weaponCap },
--   freeUnits = number (BagUnits - used), hotbar = SyncHotbar.slots { [1..5] = key | false },
--   shopItems / inventory / roomItems = owned-count maps, recycleBlocked = { [roomKey] = true } }
-- Bag refs: "w:<uid>", "shop:<id>", "material:<id>", "room:<key>". Worn cells: "slot:<SlotName>".
-- Hotbar drag sources: "hotbar:<i>". Drop targets: MainHand, OffHand, Accessory1, Accessory2,
-- HandMain, HandOff, Bag, Hotbar1..Hotbar5, Outside.

export type ActionRow = {
	id: string, label: string, remote: string?, args: { any }, enabled: boolean, reason: string?,
	red: boolean?, opensConfirm: boolean?, irreversible: boolean?, owned: number?, twoTap: boolean?,
	info: string?, subtitle: string?, header: boolean?, silent: boolean?, clientAction: string?,
}

local MSG = {
	bagFullEquip = "Bag full — make room first",
	bagFullFree = "Bag full — free a space first",
	hotbarFull = "Hotbar full (5 slots)",
	cantRecycle = "Can't recycle",
	twoHandSwap = "A two-handed weapon can't swap hands.",
	notOff = "That item can't go in the off hand.",
	notMain = "That item can't go in the main hand.",
	twoHandMainOnly = "Two-handed: main hand only",
	wrongSlot = "That item can't go in that slot.",
	notEquipSlot = "That item doesn't go in an equipment slot.",
	equipNotHotbar = "🤚 Equipment goes in an equipment slot, not the hotbar.",
	unknown = "Unknown item",
	empty = "Empty — drag an item here or pick one in the Bag",
}
EquipRules.MSG = MSG
EquipRules.HOTBAR_SIZE = 5
EquipRules.IRREVERSIBLE_SHOP = { FlyingCarpet = true } -- addendum §2.6 / Q1 = A (+ every weapon copy)

local EQUIPMENT_KIND = { weapon1 = true, weapon2 = true, offhand = true, accessory = true, armour = true }
local HOTBAR_KIND = { consumable = true, material = true, tool = true, room = true }

local function row(id: string, label: string, remote: string?, args: { any }?, enabled: boolean?, reason: string?): ActionRow
	return { id = id, label = label, remote = remote, args = args or {}, enabled = enabled ~= false, reason = reason }
end

local function grey(r: ActionRow, why: string?): ActionRow
	if why ~= nil then
		r.enabled = false
		r.reason = why
	end
	return r
end

local function equipOf(state: any): any
	if type(state) == "table" and type(state.equip) == "table" then return state.equip end
	return {}
end

local function entryIn(state: any, slot: string): any
	local slots = equipOf(state).slots
	local e = type(slots) == "table" and slots[slot] or nil
	return type(e) == "table" and e or nil
end

local function freeUnits(state: any): number
	local f = type(state) == "table" and state.freeUnits or nil
	return type(f) == "number" and f or 0
end

local function entryName(entry: any): string
	local def = defOf(entry)
	if type(def) == "table" and type(def.name) == "string" then return def.name end
	return type(entry) == "table" and tostring(entry.id) or "?"
end

-- Bag units an item takes: shop items 1, weapon copies 0 (contract §B.1)
local function unitsOfRef(ref: any): number
	return (type(ref) == "string" and string.sub(ref, 1, 5) == "shop:") and 1 or 0
end

local function lockedNow(state: any): boolean
	return equipOf(state).twoHandLock == true or EquipRules.TwoHandLocked(entryIn(state, "MainHand"))
end

-- addendum §3.4 / CEO 76: full at or above the cap; missing numbers (old server) = not full
function EquipRules.WeaponsFull(equip: any): boolean
	if type(equip) ~= "table" then return false end
	local n, cap = equip.weaponCount, equip.weaponCap
	return type(n) == "number" and type(cap) == "number" and n >= cap
end

-- ref -> kind, def, discard cat, discard id, owned count
function EquipRules.Classify(ref: any, state: any): (string, any, string?, string?, number)
	if type(ref) ~= "string" then return "unknown", nil, nil, nil, 0 end
	local uid = string.match(ref, "^w:(w%d+)$")
	if uid then
		local list = equipOf(state).weapons
		local w = type(list) == "table" and list[uid] or nil
		local def = type(w) == "table" and ItemTags.Get(w.d) or nil
		if def == nil then return "unknown", nil, nil, nil, 0 end
		return (ItemTags.Has(def, ItemTags.T.TwoHanded) and "weapon2" or "weapon1"), def, "weapon", uid, 1
	end
	local prefix, id = string.match(ref, "^(%a+):(.+)$")
	local owned = function(map: string): number
		local m = type(state) == "table" and state[map] or nil
		local n = type(m) == "table" and m[id] or nil
		return type(n) == "number" and n or 0
	end
	if prefix == "room" then
		return "room", ItemTags.Get(id), "room", id, owned("roomItems")
	end
	local def = (prefix == "shop" or prefix == "material") and ItemTags.Get(ref) or nil
	if def == nil then return "unknown", nil, nil, nil, 0 end
	if prefix == "material" then return "material", def, "material", id, owned("inventory") end
	local kind = "tool"
	if ItemTags.IsHandItem(def) then
		kind = "offhand"
	elseif ItemTags.Has(def, ItemTags.T.Accessory) then
		kind = "accessory"
	elseif ItemTags.IsEquipment(def) then
		kind = "armour"
	elseif ItemTags.Has(def, ItemTags.T.Consumable) then
		kind = "consumable"
	end
	return kind, def, "shop", id, owned("shopItems")
end

-- §C.1 hotbar rows: Remove when the key is already on the hotbar, else Put into the first empty slot
local function hotbarRow(ref: string, state: any): ActionRow
	local hb = (type(state) == "table" and type(state.hotbar) == "table") and state.hotbar or {}
	local first: number? = nil
	for i = 1, EquipRules.HOTBAR_SIZE do
		if hb[i] == ref then return row("hotbar_remove", "Remove from hotbar", "RequestHotbarClear", { i }) end
		if first == nil and (hb[i] == false or hb[i] == nil) then first = i end
	end
	if first ~= nil then return row("hotbar_put", "Put on hotbar", "RequestHotbarPlace", { ref, first }) end
	return grey(row("hotbar_put", "Put on hotbar", "RequestHotbarPlace", { ref }), MSG.hotbarFull)
end

-- equip ref into slot; greyed when the units coming back to the Bag exceed the free units
local function equipRow(id: string, label: string, ref: string, slot: string?, state: any, returning: { string }): ActionRow
	local back = 0
	for _, s in ipairs(returning) do
		local e = entryIn(state, s)
		if e then back += unitsOfRef(e.ref) end
	end
	local r = row(id, label, "RequestEquip", { ref, slot })
	if back - unitsOfRef(ref) > freeUnits(state) then grey(r, MSG.bagFullEquip) end
	return r
end

-- addendum §2.5: last, red, opens the confirm window, never fires by itself
local function discardRow(cat: string, id: string, owned: number): ActionRow
	local r = row("discard", "Discard", "RequestDiscardItem", { cat, id, 1 })
	r.red = true
	r.opensConfirm = true
	r.owned = owned
	r.irreversible = cat == "weapon" or (cat == "shop" and EquipRules.IRREVERSIBLE_SHOP[id] == true)
	return r
end

-- addendum §1.1: nil = swap allowed, else the greyed reason
function EquipRules.SwapCheck(state: any): string?
	if lockedNow(state) then return MSG.twoHandSwap end
	local main, off = entryIn(state, "MainHand"), entryIn(state, "OffHand")
	if main and not ItemTags.MaySit(defOf(main), "OffHand") then return MSG.notOff end
	if off and not ItemTags.MaySit(defOf(off), "MainHand") then return MSG.notMain end
	return nil
end

local function swapRow(slot: string, state: any): ActionRow
	local off = entryIn(state, "OffHand")
	local offDef = defOf(off)
	local move = slot == "OffHand" and off ~= nil and type(off.ref) == "string" and string.sub(off.ref, 1, 2) == "w:"
		and ItemTags.Has(offDef, ItemTags.T.MainHand) and not ItemTags.Has(offDef, ItemTags.T.TwoHanded)
	local r = move and row("move_main", "Move to Main hand", "RequestSwapHands", { "window" })
		or row("swap", "Swap hands", "RequestSwapHands", { "window" })
	return grey(r, EquipRules.SwapCheck(state))
end

local function header(label: string): ActionRow
	local h = row("header", label, nil, nil, false)
	h.header = true
	return h
end

-- §C.2 + addendum §1.1: worn cell rows (no Discard on worn cells, addendum §2.5)
local function wornActions(slot: string, state: any): { ActionRow }
	local e = entryIn(state, slot)
	if not e then
		if slot == "OffHand" and lockedNow(state) then
			return { header("🔒 Locked — " .. entryName(entryIn(state, "MainHand")) .. " uses both hands") }
		end
		return { header(MSG.empty) }
	end
	local u = row("unequip", "Unequip", "RequestUnequip", { slot })
	if unitsOfRef(e.ref) > 0 and freeUnits(state) < 1 then grey(u, MSG.bagFullFree) end
	local list = { u }
	if slot == "MainHand" or slot == "OffHand" then table.insert(list, swapRow(slot, state)) end
	return list
end

-- §C.1 + addendum §2.5: ordered dropdown rows for a Bag ref or a worn cell ("slot:<Slot>")
function EquipRules.ActionsFor(ref: any, state: any): { ActionRow }
	local wornSlot = type(ref) == "string" and string.match(ref, "^slot:(%w+)$") or nil
	if wornSlot then return wornActions(wornSlot, state) end
	local kind, def, cat, id, owned = EquipRules.Classify(ref, state)
	if kind == "unknown" or cat == nil or id == nil then return { header(MSG.unknown) } end
	local r: string = ref
	local main, off = entryIn(state, "MainHand"), entryIn(state, "OffHand")
	local list: { ActionRow } = {}
	if kind == "weapon1" then
		table.insert(list, equipRow("equip_main", main and ("Replace " .. entryName(main)) or "Equip", r, "MainHand", state, { "MainHand" }))
		local o = equipRow("equip_off", off and ("Replace " .. entryName(off) .. " (spare)") or "Equip to Off hand (spare — no attack)", r, "OffHand", state, { "OffHand" })
		if lockedNow(state) then
			o.enabled = false
			o.reason = "Off hand locked — " .. entryName(main) .. " uses both hands"
		end
		table.insert(list, o)
	elseif kind == "weapon2" then
		local m = equipRow("equip_main", main and ("Replace " .. entryName(main)) or "Equip", r, "MainHand", state, { "MainHand", "OffHand" })
		if off then m.info = "Two-handed: " .. entryName(off) .. " (off hand) returns to the Bag." end
		table.insert(list, m)
	elseif kind == "offhand" then
		local o = equipRow("equip_off", off and ("Replace " .. entryName(off)) or "Equip", r, "OffHand", state, { "OffHand" })
		if lockedNow(state) then
			o.enabled = false
			o.reason = "Off hand locked — " .. entryName(main) .. " uses both hands"
		end
		table.insert(list, o)
		local m = equipRow("equip_main", main and ("Replace " .. entryName(main) .. " (spare)") or "Equip to Main hand (spare)", r, "MainHand", state, { "MainHand" })
		m.subtitle = "light / harvest still works, no use"
		table.insert(list, m)
	elseif kind == "accessory" then
		local a1, a2 = entryIn(state, "Accessory1"), entryIn(state, "Accessory2")
		if a1 and a2 then
			table.insert(list, equipRow("equip", "Replace " .. entryName(a1), r, "Accessory1", state, { "Accessory1" }))
		else
			table.insert(list, equipRow("equip", "Equip", r, nil, state, {}))
		end
	elseif kind == "armour" then
		local home = ItemTags.HomeSlot(def)
		local cur = home and entryIn(state, home) or nil
		table.insert(list, equipRow("equip", cur and ("Replace " .. entryName(cur)) or "Equip", r, nil, state, home and { home } or {}))
	elseif kind == "room" then
		local p = row("place", "Place", nil, nil)
		p.clientAction = "Place"
		table.insert(list, p)
		table.insert(list, hotbarRow(r, state))
		local rc = row("recycle", "Recycle", "RequestRecycleRoom", { id })
		rc.twoTap = true
		local blocked = type(state) == "table" and type(state.recycleBlocked) == "table" and state.recycleBlocked[id] == true
		if blocked then grey(rc, MSG.cantRecycle) end
		table.insert(list, rc)
	elseif HOTBAR_KIND[kind] then
		table.insert(list, hotbarRow(r, state))
	end
	table.insert(list, discardRow(cat, id, owned))
	return list
end

-- §D + addendum §1.2: one row for a drop; enabled=false + reason = refused locally (strip text),
-- enabled=false + silent = snap back / cancel with no text. Sources: "bag" | "worn" | "hand" | "hotbar".
local HAND_TARGET: { [string]: string } = { HandMain = "MainHand", HandOff = "OffHand" }
local WORN_TARGET: { [string]: boolean } = { MainHand = true, OffHand = true, Accessory1 = true, Accessory2 = true }
local OTHER_HAND: { [string]: string } = { MainHand = "OffHand", OffHand = "MainHand" }

local function refuse(text: string?): ActionRow
	local r = row("drop", "Drop", nil, nil, false, text)
	if text == nil then r.silent = true end
	return r
end

local function asDrop(r: ActionRow): ActionRow
	local d = row("drop", r.label, r.remote, r.args, r.enabled, r.reason)
	d.info = r.info
	return d
end

local function dropFromBag(ref: any, slot: string?, hb: number?, target: string, state: any): ActionRow
	if target == "Bag" then return refuse(nil) end
	local kind, def = EquipRules.Classify(ref, state)
	if kind == "unknown" then return refuse(nil) end
	local equipment = EQUIPMENT_KIND[kind] == true
	if hb ~= nil then
		if equipment then return refuse(MSG.equipNotHotbar) end
		return row("drop", "Put on hotbar", "RequestHotbarPlace", { ref, hb })
	end
	if slot == nil then return refuse(nil) end
	if not equipment then return refuse(MSG.notEquipSlot) end
	if kind == "weapon2" and slot == "OffHand" then return refuse(MSG.twoHandMainOnly) end
	if not ItemTags.MaySit(def, slot) then return refuse(MSG.wrongSlot) end
	for _, r in ipairs(EquipRules.ActionsFor(ref, state)) do
		if r.remote == "RequestEquip" and r.args[2] == slot then return asDrop(r) end
	end
	return row("drop", "Equip", "RequestEquip", { ref, slot })
end

local function dropFromWorn(srcRef: any, srcKind: string, slot: string?, hb: number?, target: string, state: any): ActionRow
	local src = type(srcRef) == "string" and string.match(srcRef, "^slot:(%w+)$") or nil
	local e = src and entryIn(state, src) or nil
	if src == nil or e == nil then return refuse(nil) end
	if target == "Bag" or (hb ~= nil and srcKind == "hand") then
		local u = row("drop", "Unequip", "RequestUnequip", { src })
		if unitsOfRef(e.ref) > 0 and freeUnits(state) < 1 then grey(u, MSG.bagFullFree) end
		return u
	end
	if hb ~= nil then return refuse(MSG.equipNotHotbar) end
	if slot == nil or slot == src then return refuse(nil) end
	if OTHER_HAND[src] == slot then
		return grey(row("drop", "Swap hands", "RequestSwapHands", { "window" }), EquipRules.SwapCheck(state))
	end
	if string.sub(src, 1, 9) == "Accessory" and string.sub(slot, 1, 9) == "Accessory" then return refuse(nil) end
	return refuse(MSG.wrongSlot)
end

local function dropFromHotbar(srcRef: any, slot: string?, hb: number?, target: string, state: any): ActionRow
	local i = type(srcRef) == "string" and tonumber(string.match(srcRef, "^hotbar:([1-5])$")) or nil
	local bar = (type(state) == "table" and type(state.hotbar) == "table") and state.hotbar or {}
	local key = i and bar[i] or nil
	if i == nil or type(key) ~= "string" then return refuse(nil) end
	if target == "Bag" then return row("drop", "Remove from hotbar", "RequestHotbarClear", { i }) end
	if hb ~= nil then
		if hb == i then return refuse(nil) end
		return row("drop", "Move", "RequestHotbarPlace", { key, hb })
	end
	if slot ~= nil then return refuse(MSG.notEquipSlot) end
	return refuse(nil)
end

function EquipRules.DropAllowed(srcRef: any, srcKind: any, target: any, state: any): ActionRow
	if type(target) ~= "string" or type(srcKind) ~= "string" then return refuse(nil) end
	local slot: string? = HAND_TARGET[target] or (WORN_TARGET[target] and target or nil)
	local hb: number? = tonumber(string.match(target, "^Hotbar([1-5])$"))
	if slot == nil and hb == nil and target ~= "Bag" then return refuse(nil) end
	if srcKind == "bag" then return dropFromBag(srcRef, slot, hb, target, state) end
	if srcKind == "worn" or srcKind == "hand" then return dropFromWorn(srcRef, srcKind, slot, hb, target, state) end
	if srcKind == "hotbar" then return dropFromHotbar(srcRef, slot, hb, target, state) end
	return refuse(nil)
end

return EquipRules
