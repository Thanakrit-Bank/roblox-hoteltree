--!strict
-- BagCategories (BAG-V3, 17 Dec 2026) — shared, data only. Server and client use this one formula (no copies).
-- Spec: out/combat_concept_20261210/BAG_V3_BUILD_BRIEF_souta.md (CEO Q1–Q11) over BAG_V3_DESIGN_DRAFT_souta.md §2.
-- Keys: "material:<id>" · "shop:<id>" · "room:<grade>_<modelId>" · "w:<uid>" (weapon copy = 1 piece).
-- Capacity counts pieces (Q1). Worn items count toward equipment (Q7). Over a cap: keep everything, refuse adds (Q5).
local Config = require(script.Parent.Config)
local ItemTags = require(script.Parent.ItemTags)

local BagCategories = {}

export type Cat = { id: string, label: string, icon: string, name: string, order: number }

BagCategories.List = {
	{ id = "materials", label = "🌿 Materials", icon = "🌿", name = "Materials", order = 1 },
	{ id = "usable", label = "🧪 Usable", icon = "🧪", name = "Usable", order = 2 },
	{ id = "equipment", label = "⚔️ Equipment", icon = "⚔️", name = "Equipment", order = 3 },
	{ id = "rooms", label = "🏨 Rooms", icon = "🏨", name = "Rooms", order = 4 },
} :: { Cat }
BagCategories.DEFAULT = "materials"

local BY_ID: { [string]: Cat } = {}
for _, c in ipairs(BagCategories.List) do BY_ID[c.id] = c end
BagCategories.ById = BY_ID

-- CEO Q9: FlyingCarpet goes in equipment (its tags say active only)
local FORCE: { [string]: string } = { ["shop:FlyingCarpet"] = "equipment" }

local function cfg(): any
	return (Config :: any).BagCategories or {}
end

function BagCategories.CapOf(cat: string): number?
	local caps = cfg().Caps
	return type(caps) == "table" and tonumber(caps[cat]) or nil
end

function BagCategories.PerTypeCap(): number
	return tonumber(cfg().PerTypeCap) or 9999
end

function BagCategories.LevelsEnabled(): boolean
	return cfg().LevelsEnabled == true
end

local warned: { [string]: boolean } = {}

-- first match wins; an item no rule knows goes to materials (warn once) so it is never hidden
function BagCategories.CategoryOf(key: any): string
	if type(key) ~= "string" then return "materials" end
	local forced = FORCE[key]
	if forced then return forced end
	if string.sub(key, 1, 2) == "w:" then return "equipment" end
	if string.sub(key, 1, 5) == "room:" then return "rooms" end
	local T = ItemTags.T
	local def = ItemTags.Get(key)
	if def then
		if ItemTags.IsEquipment(def) then return "equipment" end
		if ItemTags.Has(def, T.Placeable) then return "rooms" end
		if ItemTags.Has(def, T.Material) or ItemTags.Has(def, T.Core) then return "materials" end
		if ItemTags.Has(def, T.Consumable) or ItemTags.Has(def, T.active) then return "usable" end
	end
	if not warned[key] then
		warned[key] = true
		warn("[BagCategories] no category rule for " .. key .. ", shown under materials")
	end
	return "materials"
end

-- display cell size only (CEO Q3: 99 / 10 / 1 / 99)
function BagCategories.MaxStack(key: any): number
	local stack = cfg().Stack
	local n = type(stack) == "table" and tonumber(stack[BagCategories.CategoryOf(key)]) or nil
	return math.max(1, math.floor(n or 1))
end

local function num(v: any): number
	local n = tonumber(v)
	if not n or n ~= n then return 0 end
	return math.max(0, n)
end

-- { [cat] = cap | nil } (nil = unlimited)
function BagCategories.Caps(): { [string]: number }
	local out = {}
	for _, c in ipairs(BagCategories.List) do
		local cap = BagCategories.CapOf(c.id)
		if cap then out[c.id] = cap end
	end
	return out
end

export type Use = { used: number, cap: number?, over: boolean, full: boolean }

-- profileLike = { Inventory, ShopItems, RoomItems, Weapons, Equipment } (a save, a profile, or the client's synced copies)
-- weapons: 1 per entry in Weapons (worn included) · worn shop items: 1 per "shop:" ref in Equipment (they left ShopItems)
function BagCategories.Usage(p: any): { [string]: Use }
	local used: { [string]: number } = {}
	for _, c in ipairs(BagCategories.List) do used[c.id] = 0 end
	local function add(cat: string, n: number) used[cat] = (used[cat] or 0) + n end
	if type(p) == "table" then
		for id, n in pairs(type(p.Inventory) == "table" and p.Inventory or {}) do add(BagCategories.CategoryOf("material:" .. tostring(id)), num(n)) end
		for id, n in pairs(type(p.ShopItems) == "table" and p.ShopItems or {}) do add(BagCategories.CategoryOf("shop:" .. tostring(id)), num(n)) end
		for _, n in pairs(type(p.RoomItems) == "table" and p.RoomItems or {}) do add("rooms", num(n)) end
		for _ in pairs(type(p.Weapons) == "table" and p.Weapons or {}) do add("equipment", 1) end
		for _, ref in pairs(type(p.Equipment) == "table" and p.Equipment or {}) do
			if type(ref) == "string" and string.sub(ref, 1, 5) == "shop:" then add(BagCategories.CategoryOf(ref), 1) end
		end
	end
	local out: { [string]: Use } = {}
	for cat, n in pairs(used) do
		local cap = BagCategories.CapOf(cat)
		out[cat] = { used = n, cap = cap, over = cap ~= nil and n > cap, full = cap ~= nil and n >= cap }
	end
	return out
end

-- pieces of one type the player holds (worn shop copies included, so equip/unequip never changes it)
function BagCategories.Have(p: any, key: string): number
	if type(p) ~= "table" or type(key) ~= "string" then return 0 end
	local kind, id = string.match(key, "^(%a+):(.+)$")
	if kind == "material" then
		return num(type(p.Inventory) == "table" and p.Inventory[id] or 0)
	elseif kind == "room" then
		return num(type(p.RoomItems) == "table" and p.RoomItems[id] or 0)
	elseif kind == "w" then
		return (type(p.Weapons) == "table" and p.Weapons[id] ~= nil) and 1 or 0
	elseif kind == "shop" then
		local n = num(type(p.ShopItems) == "table" and p.ShopItems[id] or 0)
		for _, ref in pairs(type(p.Equipment) == "table" and p.Equipment or {}) do
			if ref == key then n += 1 end
		end
		return n
	end
	return 0
end

-- how many of n pieces of `key` may be added now = min(n, category room, per-type room); 0 = refuse.
-- A new weapon copy uses key "w:new" (category only; every copy is its own type).
function BagCategories.Addable(p: any, key: string, n: number): number
	n = math.floor(tonumber(n) or 0)
	if n < 1 then return 0 end
	local cat = BagCategories.CategoryOf(key)
	local room = math.huge
	local cap = BagCategories.CapOf(cat)
	if cap then room = math.max(0, cap - BagCategories.Usage(p)[cat].used) end
	local perType = math.huge
	if string.sub(key, 1, 2) ~= "w:" then perType = math.max(0, BagCategories.PerTypeCap() - BagCategories.Have(p, key)) end
	return math.max(0, math.floor(math.min(n, room, perType)))
end

-- all-or-nothing for several keys at once (recycle): true, or false + the first key that does not fit
function BagCategories.AddableMany(p: any, adds: { [string]: number }): (boolean, string?)
	local keys = {}
	for key in pairs(adds) do table.insert(keys, key) end
	table.sort(keys)
	local need: { [string]: number } = {}
	local usage = BagCategories.Usage(p)
	for _, key in ipairs(keys) do
		local n = math.floor(tonumber(adds[key]) or 0)
		if n > 0 then
			if string.sub(key, 1, 2) ~= "w:" and BagCategories.Have(p, key) + n > BagCategories.PerTypeCap() then return false, key end
			local cat = BagCategories.CategoryOf(key)
			need[cat] = (need[cat] or 0) + n
			local cap = BagCategories.CapOf(cat)
			if cap and usage[cat].used + need[cat] > cap then return false, key end
		end
	end
	return true, nil
end

local function thousands(n: number): string
	local s = tostring(math.floor(n))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

-- refusal toast for a key that Addable refused: names the category when it is full, else the per-type cap
function BagCategories.RefuseText(p: any, key: string, itemName: string?): string
	local cat = BagCategories.CategoryOf(key)
	local u = BagCategories.Usage(p)[cat]
	if u.cap and u.used >= u.cap then
		return string.format("%s full (%d/%d)", BY_ID[cat].name, u.used, u.cap)
	end
	return string.format("Bag cannot hold more %s (max %s of one item)", itemName or "of this item", thousands(BagCategories.PerTypeCap()))
end

-- SyncShop.Bags payload (brief scope 3)
function BagCategories.Payload(p: any): any
	local usage = BagCategories.Usage(p)
	local stack = cfg().Stack or {}
	local cats = {}
	for _, c in ipairs(BagCategories.List) do
		local u = usage[c.id]
		table.insert(cats, { id = c.id, label = c.label, order = c.order, used = u.used, cap = u.cap, over = u.over,
			maxStack = math.max(1, math.floor(tonumber(stack[c.id]) or 1)) })
	end
	return { cats = cats, perType = BagCategories.PerTypeCap(), levels = BagCategories.LevelsEnabled() }
end

return BagCategories
