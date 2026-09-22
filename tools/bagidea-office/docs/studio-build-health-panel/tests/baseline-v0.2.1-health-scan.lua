-- 🩺 Studio Build Health Panel -- read-only health walk.
--
-- Walks the scope ONCE and returns JSON. It READS ONLY: no property is assigned,
-- no instance is created, moved or destroyed, and nothing here saves, publishes or
-- plays the place. lib/scanjob.js refuses to send this chunk if that ever changes.
--
-- Header vars (SCOPE, FINDING_LIMIT) are prepended by lib/scanjob.js.
-- Returns HttpService:JSONEncode({
--   placeId, place, scope, walked, baseParts, truncated,
--   parts = { { path, name, class, parent, index, anchored?, humanoidModel?, humanoidRoot?, playerOwned? } }
-- })
--
-- Only SUSPECTS are sent back, never all 32k instances: members of a name group that
-- collides under one parent (spec §1) plus every BasePart with Anchored == false
-- (spec §2). The excluding is done in Node from data/anchor-exclude.json, so the
-- rules stay config, not hardcoded -- this chunk only reports facts.

local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

-- Guard: a running place is a moving target (physics + scripts create and destroy
-- instances), so a health scan taken during Play is noise. Fail loudly; the plugin
-- turns this into reason "studio-in-play" (spec §0.4).
if RunService:IsRunning() then
	error("HealthScan: Studio is in Play mode -- a health scan is Edit-mode only. Press Stop and scan again.", 0)
end

-- Characters and Backpacks of players who are in the place right now (spec §2 row d).
local liveRoots = {}
for _, plr in ipairs(Players:GetPlayers()) do
	local ok, ch = pcall(function() return plr.Character end)
	if ok and ch then liveRoots[ch] = true end
	local ok2, bp = pcall(function() return plr:FindFirstChildOfClass("Backpack") end)
	if ok2 and bp then liveRoots[bp] = true end
end

local roots = {}
for _, name in ipairs(SCOPE) do
	local ok, svc = pcall(function() return game:GetService(name) end)
	if not (ok and svc) then
		ok, svc = pcall(function() return game:FindFirstChild(name) end)
	end
	if ok and svc then table.insert(roots, { inst = svc, path = name }) end
end

local parts = {}
local seen = {}
local walked = 0
local baseParts = 0
local truncated = false

local function emit(inst, rec)
	if seen[inst] then
		-- already sent (a part can be both a name twin and unanchored) -- merge the flags
		local old = seen[inst]
		for k, v in pairs(rec) do
			if old[k] == nil then old[k] = v end
		end
		return
	end
	if #parts >= FINDING_LIMIT then
		truncated = true
		return
	end
	seen[inst] = rec
	table.insert(parts, rec)
end

-- Iterative walk: 32k instances deep-recursed would blow the Luau stack on a bad tree.
local stack = {}
for _, r in ipairs(roots) do
	table.insert(stack, { inst = r.inst, path = r.path, humanoidModel = false, playerOwned = liveRoots[r.inst] == true })
end

while #stack > 0 do
	local node = table.remove(stack)
	walked = walked + 1

	local children = node.inst:GetChildren()

	-- §1: name twins are decided among DIRECT siblings, so they are settled right here,
	-- one parent at a time -- no global name table, no second pass over the tree.
	local byName = {}
	for i, child in ipairs(children) do
		local n = child.Name
		if byName[n] == nil then byName[n] = {} end
		table.insert(byName[n], i)
	end

	for i, child in ipairs(children) do
		local childPath = node.path .. "." .. child.Name
		local isModelWithHumanoid = false
		local okM, hum = pcall(function()
			return child:IsA("Model") and child:FindFirstChildOfClass("Humanoid") or nil
		end)
		if okM and hum then isModelWithHumanoid = true end

		local ownedByPlayer = node.playerOwned or liveRoots[child] == true
		if not ownedByPlayer then
			local okT = pcall(function() return child:IsA("Tool") end)
			if okT and child:IsA("Tool") and node.playerOwned then ownedByPlayer = true end
		end

		local inHumanoid = node.humanoidModel or isModelWithHumanoid

		local isPart = false
		local okP = pcall(function() isPart = child:IsA("BasePart") end)
		if okP and isPart then baseParts = baseParts + 1 end

		local rec = nil
		local twins = byName[child.Name]

		if okP and isPart and child.Anchored == false then
			rec = {
				path = childPath, name = child.Name, class = child.ClassName,
				parent = node.path, index = i, anchored = false,
			}
		elseif twins and #twins > 1 then
			rec = {
				path = childPath, name = child.Name, class = child.ClassName,
				parent = node.path, index = i,
			}
		end

		if rec then
			if inHumanoid then rec.humanoidModel = true end
			if child.Name == "HumanoidRootPart" then rec.humanoidRoot = true end
			if ownedByPlayer then rec.playerOwned = true end
			emit(child, rec)
		end

		table.insert(stack, {
			inst = child, path = childPath,
			humanoidModel = inHumanoid,
			playerOwned = ownedByPlayer,
		})
	end
end

local placeName = ""
pcall(function() placeName = game.Name end)

return HttpService:JSONEncode({
	placeId = tostring(game.PlaceId),
	place = placeName,
	scope = SCOPE,
	walked = walked,
	baseParts = baseParts,
	truncated = truncated,
	parts = parts,
})
