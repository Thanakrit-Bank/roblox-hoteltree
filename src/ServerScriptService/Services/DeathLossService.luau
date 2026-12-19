--!strict
-- DeathLossService (DL-1/DL-2/DL-3, 19 Dec 2026) — what a player loses when they die.
-- CEO decisions 10 + 74–77 (out/combat_concept_20261210/CEO_DECISIONS_ROUND23_DEATHLOSS_20261219.md):
--   Cash never lost · bag + worn items (shop items, weapons, armour, accessories) lost forever, no loot bag
--   hotel side kept: every item whose tags say Material / Core / Blueprint / Placeable (rooms, materials, Cores)
--   Learned / Plot / Cash are never read or written · keys with no def are lost like the rest of the bag, never error
--   hotbar holds no units: after the loss it is reconciled, so only keys that still own units stay on it.
-- Plan(profile, rules) is pure (reads only). Apply(player, profile, plan) removes exactly plan.lost, once per plan.
-- OnDied(player) is called from PlayerRespawnService at Humanoid.Died (never at respawn: leaving while dead
-- must not skip the loss), then pushes inventory/shop/equipment/hotbar and sends one toast.
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")

local ItemTags = require(RS.Modules.ItemTags)
local WeaponDefs = require(RS.Modules.WeaponDefs)

local LOSE_FLYING_CARPET = false -- Q-D still open (CEO): false = the FlyingCarpet gift is kept. true = lost like the rest.

local DeathLossService = {}

DeathLossService.DEFAULT_RULES = table.freeze({
	LOSE_FLYING_CARPET = LOSE_FLYING_CARPET,
	KEEP_TAGS = table.freeze({ ItemTags.T.Material, ItemTags.T.Core, ItemTags.T.Blueprint, ItemTags.T.Placeable }), -- decision 77
	LOSE_UNKNOWN = true, -- no def = lost like the rest of the bag
})

local CARPET_ID = "FlyingCarpet"
local TOAST_NAMES = 5

-- count stores: [key] = count, and the ItemTags ref prefix used to look each key up
local COUNT_STORES = {
	{ store = "ShopItems", prefix = "shop:" },
	{ store = "Inventory", prefix = "material:" },
	{ store = "RoomItems", prefix = "" },
	{ store = "Blueprints", prefix = "bp:" },
}

local function keeps(def: any, rules: any): boolean
	if def == nil then return not rules.LOSE_UNKNOWN end
	if def.id == CARPET_ID then return not rules.LOSE_FLYING_CARPET end
	for _, tag in ipairs(rules.KEEP_TAGS) do
		if ItemTags.Has(def, tag) then return true end
	end
	return false
end

local function nameOf(def: any, key: string): string
	return if type(def) == "table" and type(def.name) == "string" then def.name else key
end

local function sortedKeys(t: any): { any }
	local keys = {}
	for k in pairs(t) do keys[#keys + 1] = k end
	table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
	return keys
end

-- Pure: returns { lost = { entry }, keep = { entry } }. Entry = { store, key, count, name, ref?, d? }.
-- count = units the entry holds (an equipment slot holding a weapon copy has count 0: the copy is counted under Weapons).
function DeathLossService.Plan(profile: any, rules: any?): any
	local r: any = rules or DeathLossService.DEFAULT_RULES
	local plan = { lost = {}, keep = {} }
	if type(profile) ~= "table" then return plan end
	local function put(isKept: boolean, entry: any)
		table.insert(if isKept then plan.keep else plan.lost, entry)
	end
	for _, s in ipairs(COUNT_STORES) do
		local t = profile[s.store]
		if type(t) == "table" then
			for _, key in ipairs(sortedKeys(t)) do
				local n = tonumber(t[key]) or 0
				if type(key) == "string" and n > 0 then
					local def = ItemTags.Get(s.prefix .. key)
					put(keeps(def, r), { store = s.store, key = key, count = n, name = nameOf(def, key) })
				end -- count 0 / non-number / non-string key = no units: left as it is
			end
		end
	end
	local weaponKept = {}
	if type(profile.Weapons) == "table" then
		for _, uid in ipairs(sortedKeys(profile.Weapons)) do
			local w = profile.Weapons[uid]
			local d = type(w) == "table" and w.d or nil
			local def = type(d) == "string" and WeaponDefs.Get(d) or nil
			local k = keeps(def, r)
			weaponKept[uid] = k
			put(k, { store = "Weapons", key = uid, count = 1, d = d, name = nameOf(def, tostring(d or uid)) })
		end
	end
	if type(profile.Equipment) == "table" then
		for _, slot in ipairs(sortedKeys(profile.Equipment)) do
			local ref = profile.Equipment[slot]
			if ref ~= false and ref ~= nil then
				local uid = type(ref) == "string" and string.match(ref, "^w:(%w+)$") or nil
				if uid then
					local k = weaponKept[uid]
					put(k == true, { store = "Equipment", key = slot, ref = ref, count = 0, name = ref })
				else
					local def = type(ref) == "string" and string.match(ref, "^shop:.") and ItemTags.Get(ref) or nil
					local id = type(ref) == "string" and string.match(ref, "^shop:(.+)$") or tostring(ref)
					put(keeps(def, r), { store = "Equipment", key = slot, ref = ref, count = 1, name = nameOf(def, id) })
				end
			end
		end
	end
	return plan
end

-- Removes plan.lost from the profile. Returns the entries actually removed (with the units taken).
-- Once per plan: a second Apply of the same plan removes nothing. Each entry also only removes what is still there,
-- and a weapon copy only if it is still the same def; an equipment slot only if it still holds the same ref.
function DeathLossService.Apply(_player: Player?, profile: any, plan: any): { any }
	local removed = {}
	if type(profile) ~= "table" or type(plan) ~= "table" or plan.applied then return removed end
	plan.applied = true
	for _, e in ipairs(plan.lost) do
		local t = profile[e.store]
		if type(t) == "table" then
			if e.store == "Weapons" then
				local w = t[e.key]
				if w ~= nil and (type(w) ~= "table" or w.d == e.d) then
					t[e.key] = nil
					table.insert(removed, { store = e.store, key = e.key, count = 1, name = e.name })
				end
			elseif e.store == "Equipment" then
				if t[e.key] == e.ref then
					t[e.key] = false
					table.insert(removed, { store = e.store, key = e.key, count = e.count, name = e.name })
				end
			else
				local have = tonumber(t[e.key]) or 0
				local take = math.min(have, e.count)
				if take > 0 then
					local left = have - take
					t[e.key] = if left > 0 then left else nil
					table.insert(removed, { store = e.store, key = e.key, count = take, name = e.name })
				end
			end
		end
	end
	return removed
end

-- Toast text from Apply's result, or nil when no unit was lost. Two lines (HUD toast style): count, then up to 5 names.
function DeathLossService.ToastText(removed: { any }): string?
	local total, order, units = 0, {}, {}
	for _, e in ipairs(removed) do
		local n = tonumber(e.count) or 0
		if n > 0 then
			total += n
			local nm = tostring(e.name)
			if units[nm] == nil then order[#order + 1] = nm; units[nm] = 0 end
			units[nm] += n
		end
	end
	if total <= 0 then return nil end
	local shown = {}
	for i = 1, math.min(TOAST_NAMES, #order) do
		local nm = order[i]
		shown[i] = if units[nm] > 1 then nm .. " x" .. units[nm] else nm
	end
	local line2 = table.concat(shown, ", ")
	if #order > TOAST_NAMES then line2 ..= " +" .. (#order - TOAST_NAMES) end
	return "💀 คุณเสียของ " .. total .. " ชิ้น\n" .. line2
end

-- ---------- DL-2 / DL-3: the hook ----------
local getProfile = function(player: Player): any
	return require(script.Parent.DataService).Get(player)
end
local send = function(player: Player, name: string, ...: any)
	local folder = RS:FindFirstChild("Remotes")
	local r = folder and folder:FindFirstChild(name)
	if r and r:IsA("RemoteEvent") and player.Parent == Players then r:FireClient(player, ...) end
end

local function storesHit(removed: { any }): { [string]: boolean }
	local hit = {}
	for _, e in ipairs(removed) do hit[e.store] = true end
	return hit
end

-- Called once per body at Humanoid.Died. Returns the removed entries (empty = nothing lost, no toast).
function DeathLossService.OnDied(player: Player): { any }
	local profile = getProfile(player)
	if not profile then return {} end
	local removed = DeathLossService.Apply(player, profile, DeathLossService.Plan(profile, DeathLossService.DEFAULT_RULES))
	if #removed == 0 then return removed end
	local hit = storesHit(removed)
	local Services = script.Parent
	local HotbarService = require(Services.HotbarService) :: any
	local ToolService = require(Services.ToolService) :: any
	local EquipService = require(Services.EquipService) :: any
	HotbarService.Reconcile(profile) -- keys that lost their units leave the bar (rooms/materials still owned stay)
	if player.Parent == Players then
		ToolService.Refresh(player)
		ToolService.ApplyOffHand(player)
		EquipService.ApplyBody(player, false)
		HotbarService.Push(player)
		EquipService.Push(player)
		require(Services.ShopService).PushSync(player)
		if hit.Inventory then send(player, "SyncInventory", profile.Inventory) end
		if hit.RoomItems then send(player, "SyncRoomItems", profile.RoomItems) end
		local text = DeathLossService.ToastText(removed)
		if text then send(player, "Notify", text) end
	end
	return removed
end

-- Studio-only test seams (Edit harness, no live player)
if game:GetService("RunService"):IsStudio() then
	(DeathLossService :: any)._QA = {
		SetProfileSource = function(fn) getProfile = fn end,
		SetSender = function(fn) send = fn end,
		Keeps = keeps,
	}
end

return DeathLossService
