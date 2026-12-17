-- HotbarService (SM-2a, 12 Dec 2026) — single owner of profile.Hotbar and profile.Carried (SAVEMIG_DESIGN §2.4, decision 73).
-- Hotbar[1..5] = item key ("material:<id>" | "shop:<id>" | "room:<grade>_<modelId>") or false. Carried = set(Hotbar), derived.
-- Place: key already on the bar -> swap; target holds another key -> that key goes back to the bag (leaves Carried, units unchanged).
-- Clear empties a slot (the item stays in the bag). Slot moves add 0 DataStore requests: ProfileStore saves profile.Data as usual.
-- Owned rule = ToolService.desiredTools (rooms: any modelId), injectable; equipment keys are refused (decisions 59/65).
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")

local RateLimit = require(RS.Modules.RateLimit)
local MaterialDefs = require(RS.Modules.MaterialDefs)
local RoomDefs = require(RS.Modules.RoomDefs)
local ShopDefs = require(RS.Modules.ShopDefs)
local DataService = require(script.Parent.DataService)

local HotbarService = {}
local EquipService -- lazy (EquipService will call RemoveKey)

local SLOTS = 5
local KEY_MAX = 128
local PLACE_RATE = 0.2
local REMOTE_NAMES = { "RequestHotbarPlace", "RequestHotbarClear", "RequestHotbarSync", "SyncHotbar" }

local getProfile = function(player) return DataService.Get(player) end
local remotesFolder = function() return RS:FindFirstChild("Remotes") end
local remotes = {}
local handlers = {}
local rev = setmetatable({}, { __mode = "k" }) -- [player] = last rev pushed

local changedEvent = Instance.new("BindableEvent")
HotbarService.Changed = changedEvent.Event -- (player) after Hotbar/Carried changed

local function isRealPlayer(player)
	return typeof(player) == "Instance" and player:IsA("Player")
end

local function send(name, player, payload)
	local folder = remotesFolder()
	local r = remotes[name] or (folder and folder:FindFirstChild(name))
	if r and r:IsA("RemoteEvent") and isRealPlayer(player) then r:FireClient(player, payload) end
end

local function count(t, id)
	return type(t) == "table" and (tonumber(t[id]) or 0) or 0
end

-- ToolService.desiredTools rule: material known to MaterialDefs, room "<grade>_<modelId>" with a known grade (any modelId),
-- shop item known to ShopDefs, each with count > 0. RoomModelDefs is NOT required here (DataService.hotbarOwned is stricter).
local function toolOwned(data, key)
	if type(data) ~= "table" or type(key) ~= "string" then return false end
	local kind, id = string.match(key, "^(%a+):(.+)$")
	if kind == "material" then
		return MaterialDefs.Get(id) ~= nil and count(data.Inventory, id) > 0
	elseif kind == "room" then
		local g = string.match(id, "^(%d+)_.+$")
		return g ~= nil and RoomDefs.Get(tonumber(g)) ~= nil and count(data.RoomItems, id) > 0
	elseif kind == "shop" then
		return ShopDefs.Get(id) ~= nil and count(data.ShopItems, id) > 0
	end
	return false
end
local ownedFn = toolOwned

local function validKey(key)
	if type(key) ~= "string" or #key == 0 or #key > KEY_MAX then return false end
	return string.match(key, "^material:.") ~= nil or string.match(key, "^shop:.") ~= nil or string.match(key, "^room:.") ~= nil
end

local function validSlot(slot)
	return type(slot) == "number" and slot == slot and slot == math.floor(slot) and slot >= 1 and slot <= SLOTS
end

local function isEquipmentKey(key)
	EquipService = EquipService or require(script.Parent.EquipService)
	return EquipService.IsEquipmentKey(key)
end

local function hotbarOf(profile)
	local bar = profile.Hotbar
	if type(bar) ~= "table" then bar = {}; profile.Hotbar = bar end
	for i = 1, SLOTS do
		if bar[i] == nil then bar[i] = false end
	end
	return bar
end

local function slotOf(bar, key)
	for i = 1, SLOTS do
		if bar[i] == key then return i end
	end
	return nil
end

-- Carried = set(Hotbar), rebuilt in place (same table, so other holders of the reference stay valid)
local function syncCarried(profile, bar)
	local carried = profile.Carried
	if type(carried) ~= "table" then carried = {}; profile.Carried = carried end
	local want = {}
	for i = 1, SLOTS do
		if bar[i] then want[bar[i]] = true end
	end
	for key in pairs(carried) do
		if not want[key] then carried[key] = nil end
	end
	for key in pairs(want) do carried[key] = true end
end

-- ---------- sync ----------
function HotbarService.Snapshot(profile)
	local bar = hotbarOf(profile)
	local slots = {}
	for i = 1, SLOTS do slots[i] = bar[i] end
	return slots
end

-- refused (EUI5-FIX2) = refusal code when this push undoes a refused move; the client then shows its "did not go through" toast
function HotbarService.Push(player, refused: string?)
	local profile = getProfile(player); if not profile then return end
	local n = (rev[player] or 0) + 1
	rev[player] = n
	send("SyncHotbar", player, { slots = HotbarService.Snapshot(profile), rev = n, refused = refused })
end

local function changed(player, profile, bar)
	syncCarried(profile, bar)
	HotbarService.Push(player)
	changedEvent:Fire(player)
end

-- ---------- public API ----------
function HotbarService.Owned(data, key)
	return ownedFn(data, key) == true
end

-- DataService.reconcileHotbar with this service's owned rule (ToolService's), so the bar never narrows what a player may carry
function HotbarService.Reconcile(profile)
	if type(profile) ~= "table" then return nil end
	return DataService._QA.ReconcileHotbar(profile, HotbarService.Owned)
end

function HotbarService.Get(player)
	local profile = getProfile(player); if not profile then return nil end
	return HotbarService.Snapshot(profile)
end

function HotbarService.Place(player, key, slot)
	local profile = getProfile(player); if not profile then return false, "no_profile" end
	if not validKey(key) then return false, "bad_key" end
	if not validSlot(slot) then return false, "bad_slot" end
	if isEquipmentKey(key) then
		send("Notify", player, "🤚 Equipment goes in an equipment slot, not the hotbar.")
		HotbarService.Push(player, "equipment") -- undo the client's optimistic move
		return false, "equipment"
	end
	if not HotbarService.Owned(profile, key) then
		HotbarService.Push(player, "not_owned")
		return false, "not_owned"
	end
	local bar = hotbarOf(profile)
	local from = slotOf(bar, key)
	if from == slot then
		HotbarService.Push(player) -- EUI5-FIX6: nothing moves; the push puts the server's slots back on a client whose instant move guessed wrong
		return true, "same"
	end
	if from then
		bar[from], bar[slot] = bar[slot], key -- swap (the other slot may be empty)
	else
		bar[slot] = key -- a key already there leaves the bar and Carried; its units stay in the bag
	end
	changed(player, profile, bar)
	return true
end

function HotbarService.Clear(player, slot)
	local profile = getProfile(player); if not profile then return false, "no_profile" end
	if not validSlot(slot) then return false, "bad_slot" end
	local bar = hotbarOf(profile)
	if bar[slot] == false then
		HotbarService.Push(player, "empty")
		return false, "empty"
	end
	bar[slot] = false
	changed(player, profile, bar)
	return true
end

-- server-side: the key is no longer carriable (sold/used up/equipped). Its slot empties; nothing slides in (decision 67).
function HotbarService.RemoveKey(player, key)
	local profile = getProfile(player); if not profile or type(key) ~= "string" then return false end
	local bar = hotbarOf(profile)
	local i = slotOf(bar, key)
	if not i then
		if type(profile.Carried) == "table" then profile.Carried[key] = nil end
		return false
	end
	bar[i] = false
	changed(player, profile, bar)
	return true
end

-- ---------- remotes ----------
local function remote(name)
	local folder = remotesFolder()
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
		if not ok then warn("[HotbarService] " .. tostring(err)) end
	end
end

function HotbarService.OnPlayerReady(player)
	HotbarService.Push(player)
	if isRealPlayer(player) then
		player.CharacterAdded:Connect(function()
			task.wait(0.5)
			HotbarService.Push(player)
		end)
	end
end

function HotbarService.Init()
	for _, n in ipairs(REMOTE_NAMES) do
		remotes[n] = remote(n)
	end
	handlers.RequestHotbarPlace = guarded(function(plr, key, slot)
		if not RateLimit.check(plr, "Hotbar", PLACE_RATE) then return end
		if not validKey(key) or not validSlot(slot) then return end
		HotbarService.Place(plr, key, slot)
	end)
	handlers.RequestHotbarClear = guarded(function(plr, slot)
		if not RateLimit.check(plr, "Hotbar", PLACE_RATE) then return end
		if not validSlot(slot) then return end
		HotbarService.Clear(plr, slot)
	end)
	handlers.RequestHotbarSync = guarded(function(plr)
		if not RateLimit.check(plr, "HotbarSync", RateLimit.Sync) then return end
		HotbarService.Push(plr)
	end)
	for _, n in ipairs({ "RequestHotbarPlace", "RequestHotbarClear", "RequestHotbarSync" }) do
		if remotes[n] then remotes[n].OnServerEvent:Connect(handlers[n]) end
	end
	Players.PlayerRemoving:Connect(function(plr) rev[plr] = nil end)
end

-- Studio-only test seams (Edit harness, no live player)
if game:GetService("RunService"):IsStudio() then
	HotbarService._QA = {
		SetProfileSource = function(fn) getProfile = fn end,
		SetOwned = function(fn) ownedFn = fn or toolOwned end,
		SetRemotesFolder = function(fn) remotesFolder = fn end,
		SetSender = function(fn) send = fn end,
		Handlers = handlers,
		ToolOwned = toolOwned,
		ValidKey = validKey,
		ValidSlot = validSlot,
	}
end

return HotbarService
