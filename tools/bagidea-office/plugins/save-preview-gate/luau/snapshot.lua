-- Save Preview Gate -- read-only part snapshot.
--
-- Walks the target once and returns JSON. It READS ONLY: no property is assigned,
-- no instance is created, moved or destroyed, and nothing here saves or publishes
-- the place. That is the whole point of this plugin -- Ctrl+S stays the owner's hand.
--
-- Header vars (TARGET_PATH, PART_LIMIT) are prepended by lib/job.js.
-- Returns HttpService:JSONEncode({ target, path, placeId, place, truncated, count, parts })
-- where each part = { path, name, class, group, cframe[12], size[3], color[3], material }.

local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")

-- Guard #1: never run while the place is playing. A running place is a moving
-- target (physics, scripts) so the snapshot would be noise, and execute_luau in
-- Play mode is what hung an earlier job. Fail loudly instead.
if RunService:IsRunning() then
	error("SavePreviewGate: Studio is in Play mode -- a preview snapshot is Edit-mode only. Stop the play session and run it again.", 0)
end

local function where(inst)
	local ok, cf = pcall(function()
		if inst:IsA("Model") then
			return (inst:GetBoundingBox())
		elseif inst:IsA("BasePart") then
			return inst.CFrame
		end
		return nil
	end)
	if not (ok and cf) then
		return ""
	end
	local p = cf.Position
	return string.format(" at (%.1f, %.1f, %.1f)", p.X, p.Y, p.Z)
end

-- Segments are child names. "Name[n]" picks the n-th child of the parent (GetChildren
-- order, 1-based) and checks it is called Name. A name several siblings share is an
-- error that lists each one as Name[n] with its position -- never a silent first match,
-- because picking the wrong twin would silently diff two different models.
local function resolvePath(path)
	local node, walked = game, nil
	for seg in string.gmatch(path, "[^%.]+") do
		local child
		if node == game and seg == "game" then
			child = game
		elseif node == game and string.lower(seg) == "workspace" then
			child = workspace
		else
			local kids = node:GetChildren()
			local same = {}
			for i, c in ipairs(kids) do
				if c.Name == seg then
					table.insert(same, i)
				end
			end
			local name, index = string.match(seg, "^(.-)%[(%d+)%]$")
			if #same == 1 then
				child = kids[same[1]]
			elseif #same > 1 then
				local list = {}
				for _, i in ipairs(same) do
					table.insert(list, (walked and walked .. "." or "") .. seg .. "[" .. i .. "]" .. where(kids[i]))
				end
				error("SavePreviewGate: " .. #same .. " instances named " .. seg .. " in " .. (walked or "game")
					.. ", pick one by its order: " .. table.concat(list, "; "), 0)
			elseif name then
				child = kids[tonumber(index)]
				if child and child.Name ~= name then
					error("SavePreviewGate: child " .. index .. " of " .. (walked or "game") .. " is " .. child.Name .. ", not " .. name, 0)
				end
			end
		end
		if not child then
			error("SavePreviewGate: not found: " .. seg .. " (in " .. path .. ")", 0)
		end
		node = child
		walked = (walked and walked .. "." or "") .. seg
	end
	return node
end

local target = resolvePath(TARGET_PATH)
local targetPath = target:GetFullName()

-- Round a float to 4 decimals. Studs below 1e-4 are not a change anyone can see,
-- and trimming here keeps a 2000-part snapshot from blowing up the JSON payload.
local function r4(v)
	return math.floor(v * 10000 + 0.5) / 10000
end

-- The top-level model a part belongs to: the first path segment below the target.
-- "Workspace.Hotel" + "Workspace.Hotel.Bedroom.Bed" -> "Bedroom". A part hanging
-- directly off the target groups under its own name.
local function groupOf(full, name)
	local rest = string.sub(full, #targetPath + 2) -- the path below the target
	if rest == "" then
		return name -- the target itself, when it is a BasePart
	end
	local head = string.match(rest, "^([^%.]+)%.") -- has a dot => something below it
	return head or name -- no dot => a direct child of the target: it is its own group
end

local function record(p)
	local c = { p.CFrame:GetComponents() }
	for i, v in ipairs(c) do
		c[i] = r4(v)
	end
	local col = p.Color
	local full = p:GetFullName()
	return {
		path = full,
		name = p.Name,
		class = p.ClassName,
		group = groupOf(full, p.Name),
		cframe = c,
		size = { r4(p.Size.X), r4(p.Size.Y), r4(p.Size.Z) },
		color = { math.floor(col.R * 255 + 0.5), math.floor(col.G * 255 + 0.5), math.floor(col.B * 255 + 0.5) },
		material = p.Material.Name,
	}
end

local parts, count = {}, 0
local function take(inst)
	if not inst:IsA("BasePart") then
		return
	end
	count += 1
	if count <= PART_LIMIT then
		table.insert(parts, record(inst))
	end
end

take(target)
for _, d in ipairs(target:GetDescendants()) do
	take(d)
end

-- Stable order, so two snapshots of an untouched model are byte-identical.
table.sort(parts, function(a, b)
	return a.path < b.path
end)

return HttpService:JSONEncode({
	target = TARGET_PATH,
	path = targetPath,
	class = target.ClassName,
	placeId = game.PlaceId,
	place = (not (game.Name == "" or game.Name == "Game" or string.match(game.Name, "^Place%d+$"))) and game.Name or nil,
	count = count,
	truncated = count > PART_LIMIT,
	parts = parts,
})
