-- 🩺 Studio Build Health Panel -- read-only health walk, resumable (v0.2.2).
--
-- Walks the scope and returns JSON. It READS ONLY: no property is assigned,
-- no instance is created, moved or destroyed, and nothing here saves, publishes or
-- plays the place. lib/scanjob.js refuses to send this chunk if that ever changes.
--
-- Header vars (SCOPE, FINDING_LIMIT, BATCH_LIMIT, BATCH_BYTES, WALK_BUDGET, STATE)
-- are prepended by lib/scanjob.js.
--
-- ONE PASS = ONE execute_luau. A pass stops when its own budget is full and reports
-- where it stopped; the next pass resumes from there. 0.2.1 had to do the whole tree
-- in a single call, so the only way to fit the answer through MCP (~100 KB) was to
-- cut the findings off at 4,000 -- that is the truncated:true of scan_20260922_094541.
--
-- Resume works WITHOUT keeping state in Studio: the walk order is fully determined by
-- the tree (LIFO stack, children pushed in a fixed order), so "the node whose ordinal
-- is STATE.cursor" is the same node on every pass. A pass replays the nodes before the
-- cursor in SKIP MODE -- it still needs GetChildren to rebuild the frontier and it
-- still has to carry the two inherited flags down, but it reads no other property and
-- emits nothing. Everything after the cursor is inspected for real.
--
-- Returns HttpService:JSONEncode({
--   v = 2, placeId, place, scope, pass, done, truncated, truncatedReason,
--   state = { cursor, emitted, walked, baseParts, pass },  -- feed back as STATE next pass
--   parents = { "Workspace", "Workspace.Cookie Zone", ... },
--   parts = { { n = name, c = className, x = index into parents, f = flags } }
-- })
-- flags: 1 = Anchored==false, 2 = inside a Humanoid model, 4 = named HumanoidRootPart,
--        8 = owned by a player who is in the place right now
--
-- Only SUSPECTS are sent back, never all 38k instances: members of a name group that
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

local CURSOR = STATE.cursor or 0
local EMITTED = STATE.emitted or 0
local BASE_PARTS = STATE.baseParts or 0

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
local parents = {}
local parentIndex = {}
local bytes = 0
local truncated = false
local truncatedReason = nil

local function parentSlot(path)
	local i = parentIndex[path]
	if i then return i end
	table.insert(parents, path)
	i = #parents
	parentIndex[path] = i
	bytes = bytes + #path + 4
	return i
end

-- Returns false when the whole scan has hit FINDING_LIMIT (a real truncation),
-- true when the row went in. A full BATCH is a different thing and is checked by
-- the caller -- that one only closes this pass, it is not a truncation.
local function emit(parentPath, name, className, flags)
	if EMITTED + #parts >= FINDING_LIMIT then
		truncated = true
		truncatedReason = "finding-limit"
		return false
	end
	local slot = parentSlot(parentPath)
	table.insert(parts, { n = name, c = className, x = slot, f = flags })
	bytes = bytes + #name + #className + 28
	return true
end

-- Iterative walk: 38k instances deep-recursed would blow the Luau stack on a bad tree.
local stack = {}
for i = #roots, 1, -1 do
	local r = roots[i]
	table.insert(stack, { inst = r.inst, path = r.path, humanoidModel = false, playerOwned = liveRoots[r.inst] == true })
end

local ordinal = 0            -- nodes popped so far in the WHOLE scan (= the cursor)
local inspected = 0          -- nodes this pass actually inspected
local batchFull = false

while #stack > 0 do
	local node = table.remove(stack)
	ordinal = ordinal + 1
	local skipping = ordinal <= CURSOR

	if not skipping then
		if inspected >= WALK_BUDGET or batchFull then
			-- Put it back untouched: the next pass starts exactly here.
			table.insert(stack, node)
			ordinal = ordinal - 1
			break
		end
		inspected = inspected + 1
	end

	local children = node.inst:GetChildren()

	-- §1: name twins are decided among DIRECT siblings, so they are settled right here,
	-- one parent at a time -- no global name table, no second pass over the tree.
	local byName = nil
	if not skipping then
		byName = {}
		for _, child in ipairs(children) do
			local n = child.Name
			byName[n] = (byName[n] or 0) + 1
		end
	end

	for i = #children, 1, -1 do
		local child = children[i]
		local childPath = node.path .. "." .. child.Name

		-- Both inherited flags must stay correct while skipping, so they are computed in
		-- every mode. They are monotone: once a node is inside a Humanoid model or owned
		-- by a live player, so is everything below it -- so the test is skipped once set.
		local inHumanoid = node.humanoidModel
		if not inHumanoid then
			local okM, isHum = pcall(function()
				return child:IsA("Model") and child:FindFirstChildOfClass("Humanoid") ~= nil
			end)
			inHumanoid = okM and isHum == true
		end
		local ownedByPlayer = node.playerOwned or liveRoots[child] == true

		if not skipping then
			local isPart = false
			local okP = pcall(function() isPart = child:IsA("BasePart") end)
			if okP and isPart then BASE_PARTS = BASE_PARTS + 1 end

			local unanchored = false
			if okP and isPart then
				local okA, anchored = pcall(function() return child.Anchored end)
				if okA and anchored == false then unanchored = true end
			end
			local twin = (byName[child.Name] or 0) > 1

			if unanchored or twin then
				local flags = 0
				if unanchored then flags = flags + 1 end
				if inHumanoid then flags = flags + 2 end
				if child.Name == "HumanoidRootPart" then flags = flags + 4 end
				if ownedByPlayer then flags = flags + 8 end
				if not emit(node.path, child.Name, child.ClassName, flags) then
					batchFull = true
				elseif #parts >= BATCH_LIMIT or bytes >= BATCH_BYTES then
					batchFull = true
				end
			end
		end

		table.insert(stack, {
			inst = child, path = childPath,
			humanoidModel = inHumanoid,
			playerOwned = ownedByPlayer,
		})
	end

	if truncated then break end
end

local placeName = ""
pcall(function() placeName = game.Name end)

local thisPass = (STATE.pass or 0) + 1
local done = (#stack == 0) or truncated

return HttpService:JSONEncode({
	v = 2,
	placeId = tostring(game.PlaceId),
	place = placeName,
	scope = SCOPE,
	pass = thisPass,
	done = done,
	truncated = truncated,
	truncatedReason = truncatedReason,
	state = {
		cursor = ordinal,
		emitted = EMITTED + #parts,
		walked = ordinal,
		baseParts = BASE_PARTS,
		pass = thisPass,
	},
	parents = parents,
	parts = parts,
})
