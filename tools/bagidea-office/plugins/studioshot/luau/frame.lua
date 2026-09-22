-- StudioShot / frame.lua
-- Camera framing for a Model or BasePart: returns camera CFrame + FieldOfView per shot
-- so the target's bounding box fits the viewport with a margin, for every preset.
--
--   local Frame = require(frame)          -- or inline the chunk; it returns Frame
--   local shots = Frame.shots(workspace.Tree, "turntable", { frames = 12, aspect = vw / vh })
--   camera.CFrame, camera.FieldOfView, camera.Focus = shots[1].CFrame, shots[1].FieldOfView, shots[1].Focus
--
-- All angles are measured in the target's own bounding-box frame (so "front" is the
-- model's LookVector side). FieldOfView is vertical, like Camera.FieldOfView.
-- Frame.shots frames what is actually drawn: the corners of every visible BasePart
-- (Frame.visibleParts), not the 8 corners of the whole bounding box, which are mostly
-- empty air around a model. The camera is slid sideways so those points' leftmost and
-- rightmost (and top and bottom) projections sit equally far from the middle, and moved
-- in until they span opts.fill of the frame on the axis that fills first (Frame.fromPoints).
-- Frame.fromBounds is the box-only fit (every corner inside 1/margin), used when the
-- target has no visible parts.
--
-- Occlusion: pass opts.occlusion = true to Frame.shots (or opts.cast to fromBounds) and
-- a blocked view is swung around the target to the nearest clear yaw; every shot then
-- carries shot.Occlusion (see checkOcclusion).

local Frame = {}

-- Roblox datatypes. Outside Studio (Lune tests) inject them with Frame._setDatatypes.
local CF = CFrame
local V3 = Vector3
local RP = RaycastParams
local EnumT = Enum

function Frame._setDatatypes(cframe, vector3, raycastParams, enum)
	CF, V3 = cframe, vector3
	RP, EnumT = raycastParams or RP, enum or EnumT
end

-- yaw: degrees around the target's up axis, 0 = in front, + = toward its right
-- pitch: degrees above the horizon, 90 = straight down
-- fov: vertical FieldOfView in degrees (narrow = less perspective distortion); callers
--      that can't set the camera FOV (screen_capture) pass the real one via opts.fov
-- top is 89.5, not 90: screen_capture aims with position + look-at (world up), which
-- has no defined roll when looking exactly straight down.
Frame.PRESETS = {
	hero = { yaw = 35, pitch = 25, fov = 40 },
	front = { yaw = 0, pitch = 0, fov = 30 },
	top = { yaw = 0, pitch = 89.5, fov = 30 },
	turntable = { yaw = 0, pitch = 20, fov = 40 },
}

Frame.FRAMES_MIN = 8
Frame.FRAMES_MAX = 16
Frame.FRAMES_DEFAULT = 12
Frame.DEFAULT_ASPECT = 16 / 9
Frame.DEFAULT_MARGIN = 1.1 -- 10% padding around the box
Frame.DEFAULT_FILL = 0.75 -- visible parts span 75% of the frame on the axis that fills first
Frame.INVISIBLE = 0.95 -- parts at least this transparent (as rendered) aren't in the shot
Frame.NEAR = 0.1 -- Roblox camera near clip plane

-- Bounding box of a Model (GetBoundingBox) or a BasePart (CFrame, Size).
function Frame.getBounds(target)
	if target == nil or target.IsA == nil then
		error("frame.lua: target must be a Model or BasePart", 2)
	end
	if target:IsA("Model") then
		return target:GetBoundingBox()
	elseif target:IsA("BasePart") then
		return target.CFrame, target.Size
	end
	error("frame.lua: target must be a Model or BasePart, got " .. tostring(target.ClassName), 2)
end

-- Transparency as drawn: Transparency combined with LocalTransparencyModifier (which
-- Studio sets on parts it hides, e.g. the local character's head).
local function isVisible(part)
	local t, ltm = part.Transparency or 0, part.LocalTransparencyModifier or 0
	return 1 - (1 - t) * (1 - ltm) < Frame.INVISIBLE
end

-- BaseParts that show up in a shot: the part itself, or a Model's descendant parts,
-- minus the invisible ones (hitboxes, HumanoidRootPart, hidden helpers).
function Frame.visibleParts(target)
	local out = {}
	if target:IsA("BasePart") then
		if isVisible(target) then
			table.insert(out, target)
		end
	elseif target.GetDescendants ~= nil then
		for _, d in ipairs(target:GetDescendants()) do
			if d:IsA("BasePart") and isVisible(d) then
				table.insert(out, d)
			end
		end
	end
	return out
end

-- The 8 world-space corners of each part's drawn box. A Ball renders as a sphere of
-- diameter min(Size), so its box is that cube, not the full Size.
function Frame.partPoints(parts)
	local out = {}
	for _, part in ipairs(parts) do
		local size = part.Size
		if part:IsA("Part") and part.Shape.Name == "Ball" then
			local d = math.min(size.X, size.Y, size.Z)
			size = V3.new(d, d, d)
		end
		local h = size / 2
		for _, sx in ipairs({ -1, 1 }) do
			for _, sy in ipairs({ -1, 1 }) do
				for _, sz in ipairs({ -1, 1 }) do
					table.insert(out, part.CFrame:PointToWorldSpace(V3.new(sx * h.X, sy * h.Y, sz * h.Z)))
				end
			end
		end
	end
	return out
end

-- Camera basis in the box's local frame for a yaw/pitch orbit.
-- back points from the target to the camera (the CFrame's +Z), up stays continuous
-- through pitch = 90, so the top view has the target's front at the bottom of the image.
local function orbitBasis(yawDeg, pitchDeg)
	local y, p = math.rad(yawDeg), math.rad(pitchDeg)
	local cy, sy, cp, sp = math.cos(y), math.sin(y), math.cos(p), math.sin(p)
	local back = V3.new(sy * cp, sp, -cy * cp)
	local up = V3.new(-sy * sp, cp, cy * sp)
	local right = up:Cross(back)
	return right, up, back
end

-- Smallest distance from the box center along `back` that keeps every corner inside
-- |ndc| <= 1/margin horizontally and vertically, and in front of the near plane.
local function fitDistance(size, right, up, back, fov, aspect, margin)
	local tanV = math.tan(math.rad(fov) / 2)
	local tanH = tanV * aspect
	local h = size / 2
	local d = 0
	for _, sx in ipairs({ -1, 1 }) do
		for _, sy in ipairs({ -1, 1 }) do
			for _, sz in ipairs({ -1, 1 }) do
				local o = V3.new(sx * h.X, sy * h.Y, sz * h.Z)
				local px, py, pz = o:Dot(right), o:Dot(up), o:Dot(back)
				d = math.max(d, math.abs(px) * margin / tanH + pz, math.abs(py) * margin / tanV + pz, pz + Frame.NEAR)
			end
		end
	end
	return d
end

-- Where a world point lands on screen: x/y in NDC (-1..1 = viewport edge), depth in studs.
function Frame.project(cameraCF, fov, aspect, point)
	local p = cameraCF:PointToObjectSpace(point)
	local depth = -p.Z
	local tanV = math.tan(math.rad(fov) / 2)
	return p.X / (depth * tanV * aspect), p.Y / (depth * tanV), depth
end

function Frame.clampFrames(n)
	n = math.floor(tonumber(n) or Frame.FRAMES_DEFAULT)
	return math.clamp(n, Frame.FRAMES_MIN, Frame.FRAMES_MAX)
end

-- Evenly spaced yaw angles (degrees) for an N-frame turntable, starting at startYaw.
function Frame.turntableAngles(n, startYaw)
	n = Frame.clampFrames(n)
	local out = table.create(n)
	for i = 0, n - 1 do
		out[i + 1] = (startYaw or 0) + i * 360 / n
	end
	return out
end

Frame.YAW_STEP = 15 -- degrees between the yaws tried when the requested one is blocked
Frame.SEE_THROUGH = 0.9 -- parts at least this transparent don't block the view
Frame.BOTTOM_BAND = 3 / 8 -- bottom sight lines aim this far below the box center (share of its height)

-- Where the line-of-sight rays aim: the box center plus its 8 corners pulled halfway
-- in (points 1-9), then a band near the bottom (points 10-14): the bottom face's center
-- and corners pulled halfway in, lifted 1/8 of the height off it. The halfway corners
-- stop 1/4 of the height up, so without the band a low blocker — the legs of another
-- model standing next to the target — hides the bottom of the frame and still reads as
-- clear (job mu15gioybqky, frames 3-5). 1/8 up keeps the ground the target stands on,
-- or sinks a little into, out of the band. Box corners themselves are often empty air
-- around the model, so aiming there would flag things that only hide the background.
function Frame.samplePoints(boundsCF, size)
	local q = size / 4
	local out = { boundsCF.Position }
	for _, sx in ipairs({ -1, 1 }) do
		for _, sy in ipairs({ -1, 1 }) do
			for _, sz in ipairs({ -1, 1 }) do
				table.insert(out, boundsCF:PointToWorldSpace(V3.new(sx * q.X, sy * q.Y, sz * q.Z)))
			end
		end
	end
	local low = -size.Y * Frame.BOTTOM_BAND
	table.insert(out, boundsCF:PointToWorldSpace(V3.new(0, low, 0)))
	for _, sx in ipairs({ -1, 1 }) do
		for _, sz in ipairs({ -1, 1 }) do
			table.insert(out, boundsCF:PointToWorldSpace(V3.new(sx * q.X, low, sz * q.Z)))
		end
	end
	return out
end

-- Share of the sample points hidden from `from` (0..1) and the distinct blockers.
-- cast(from, point) returns a label for whatever blocks that segment, or nil.
function Frame.occlusion(from, boundsCF, size, cast)
	local points = Frame.samplePoints(boundsCF, size)
	local hidden, blockers, seen = 0, {}, {}
	for _, point in ipairs(points) do
		local hit = cast(from, point)
		if hit ~= nil then
			hidden += 1
			if not seen[hit] then
				seen[hit] = true
				table.insert(blockers, hit)
			end
		end
	end
	return hidden / #points, blockers
end

-- Yaws to try, nearest the requested one first: y, y+s, y-s, y+2s, y-2s, ... y+180
-- (all but the first wrapped to 0..360).
function Frame.searchYaws(yaw, step)
	step = step or Frame.YAW_STEP
	local out = { yaw }
	for k = 1, math.floor(180 / step + 1e-9) do
		table.insert(out, (yaw + k * step) % 360)
		if k * step < 180 - 1e-9 then
			table.insert(out, (yaw - k * step) % 360)
		end
	end
	return out
end

-- Studio line-of-sight test for opts.cast. Casts both ways along the segment, since a
-- ray that starts inside a part never hits it (the camera can sit inside foliage).
-- Skips the target, water, CanQuery=false and see-through parts; returns the
-- blocker's full name.
function Frame.raycaster(target, world)
	world = world or workspace
	local ignore = { target }
	local params = RP.new()
	params.FilterType = EnumT.RaycastFilterType.Exclude
	params.IgnoreWater = true
	local function first(origin, dir)
		for _ = 1, 32 do
			params.FilterDescendantsInstances = ignore
			local r = world:Raycast(origin, dir, params)
			if r == nil then
				return nil
			end
			if r.Instance.Transparency < Frame.SEE_THROUGH then
				return r.Instance
			end
			table.insert(ignore, r.Instance)
		end
		return nil
	end
	return function(from, to)
		local hit = first(from, to - from) or first(to, from - to)
		return hit and hit:GetFullName() or nil
	end
end

local function withYaw(opts, yaw)
	local o = table.clone(opts)
	o.cast, o.yaw = nil, yaw
	return o
end

-- Line-of-sight check for opts.cast. A blocked hero/front/top shot is swung around the
-- up axis (Frame.searchYaws, step opts.yawStep) to the nearest yaw whose view is clear;
-- if none is, the least blocked one is used and Clear is false. Turntable frames keep
-- their even spacing and are only flagged. "Clear" = hidden share <= opts.maxBlocked
-- (default 0). Each shot gets
--   Occlusion = { Clear, Blocked, Blockers, RequestedYaw, RequestedBlocked,
--                 RequestedBlockers, Tried }
-- where Blocked/Blockers describe the returned yaw and Requested* the one asked for.
-- boundsCF/size is the box the sight lines aim into; build(opts) re-fits the shot at
-- another yaw the same way the requested one was fitted.
local function checkOcclusion(boundsCF, size, preset, opts, shots, build)
	local cast, maxBlocked = opts.cast, opts.maxBlocked or 0
	if preset == "turntable" then
		for _, s in ipairs(shots) do
			local blocked, blockers = Frame.occlusion(s.Position, boundsCF, size, cast)
			s.Occlusion = {
				Clear = blocked <= maxBlocked,
				Blocked = blocked,
				Blockers = blockers,
				RequestedYaw = s.Yaw,
				RequestedBlocked = blocked,
				RequestedBlockers = blockers,
				Tried = 1,
			}
		end
		return shots
	end

	local requested = shots[1]
	local reqBlocked, reqBlockers = Frame.occlusion(requested.Position, boundsCF, size, cast)
	local best, bestBlocked, bestBlockers, tried = requested, reqBlocked, reqBlockers, 1
	if reqBlocked > maxBlocked then
		local yaws = Frame.searchYaws(requested.Yaw, opts.yawStep)
		for i = 2, #yaws do
			local s = build(withYaw(opts, yaws[i]))[1]
			local blocked, blockers = Frame.occlusion(s.Position, boundsCF, size, cast)
			tried += 1
			if blocked < bestBlocked then
				best, bestBlocked, bestBlockers = s, blocked, blockers
			end
			if blocked <= maxBlocked then
				break
			end
		end
	end
	best.Occlusion = {
		Clear = bestBlocked <= maxBlocked,
		Blocked = bestBlocked,
		Blockers = bestBlockers,
		RequestedYaw = requested.Yaw,
		RequestedBlocked = reqBlocked,
		RequestedBlockers = reqBlockers,
		Tried = tried,
	}
	return { best }
end

-- Shots for a bounding box. opts: aspect, margin, fov, frames (turntable), yaw, pitch,
-- and for occlusion: cast (see Frame.occlusion), maxBlocked, yawStep.
-- Returns an array of { CFrame, FieldOfView, Focus, Position, LookAt, Distance, Yaw, Pitch }.
-- Position/LookAt are for screen_capture(camera_position, look_at_position); for an
-- upright target they give the same view as CFrame.
-- Turntable frames share one distance (the largest any angle needs) so the model
-- keeps a constant size while it spins.
function Frame.fromBounds(boundsCF, size, preset, opts)
	opts = opts or {}
	local p = Frame.PRESETS[preset]
	if not p then
		error("frame.lua: unknown preset " .. tostring(preset), 2)
	end
	local fov = opts.fov or p.fov
	local aspect = opts.aspect or Frame.DEFAULT_ASPECT
	local margin = opts.margin or Frame.DEFAULT_MARGIN
	local pitch = opts.pitch or p.pitch
	local yaws = preset == "turntable" and Frame.turntableAngles(opts.frames, opts.yaw or p.yaw) or { opts.yaw or p.yaw }

	local bases, dist = {}, 0
	for i, yaw in ipairs(yaws) do
		local right, up, back = orbitBasis(yaw, pitch)
		bases[i] = { right, up, back }
		dist = math.max(dist, fitDistance(size, right, up, back, fov, aspect, margin))
	end

	local shots = table.create(#yaws)
	for i, yaw in ipairs(yaws) do
		local right, up, back = bases[i][1], bases[i][2], bases[i][3]
		local camera = boundsCF * CF.fromMatrix(back * dist, right, up, back)
		shots[i] = {
			CFrame = camera,
			FieldOfView = fov,
			Focus = boundsCF,
			Position = camera.Position,
			LookAt = boundsCF.Position,
			Distance = dist,
			Yaw = yaw,
			Pitch = pitch,
		}
	end
	if opts.cast then
		return checkOcclusion(boundsCF, size, preset, opts, shots, function(o)
			return Frame.fromBounds(boundsCF, size, preset, o)
		end)
	end
	return shots
end

-- Sideways camera offset c along one screen axis that puts the points' two extreme
-- projections equally far from the middle, for a camera at depth cz: the most positive
-- (u - c) / (cz - z) equals the most negative one. That difference only falls as c
-- grows and changes sign between min(u) and max(u), so bisect there.
local function centerOffset(us, zs, cz)
	local lo, hi = math.huge, -math.huge
	for _, u in ipairs(us) do
		lo, hi = math.min(lo, u), math.max(hi, u)
	end
	for _ = 1, 40 do
		local c = (lo + hi) / 2
		local pos, neg = -math.huge, -math.huge
		for j, u in ipairs(us) do
			local k = (u - c) / (cz - zs[j])
			pos, neg = math.max(pos, k), math.max(neg, -k)
		end
		if pos > neg then
			lo = c
		else
			hi = c
		end
	end
	return (lo + hi) / 2
end

-- Shots for a cloud of world points (Frame.partPoints of the visible parts), with yaw
-- and pitch measured in frameCF. opts as fromBounds, but opts.fill (default
-- Frame.DEFAULT_FILL) replaces margin: each shot is centered on the points' projected
-- extents, and on the axis that fills first they reach ±fill (0.75 = 75% of the frame
-- width or height). Turntable frames share the camera depth, so the model keeps a
-- constant size and the widest frame is the one that reaches fill.
-- LookAt/Focus sit on the view axis at the depth of the points' box center; Distance is
-- the camera's distance to LookAt.
function Frame.fromPoints(frameCF, points, preset, opts)
	opts = opts or {}
	local p = Frame.PRESETS[preset]
	if not p then
		error("frame.lua: unknown preset " .. tostring(preset), 2)
	end
	if #points == 0 then
		error("frame.lua: fromPoints needs at least one point", 2)
	end
	local fov = opts.fov or p.fov
	local aspect = opts.aspect or Frame.DEFAULT_ASPECT
	local fill = opts.fill or Frame.DEFAULT_FILL
	local pitch = opts.pitch or p.pitch
	local yaws = preset == "turntable" and Frame.turntableAngles(opts.frames, opts.yaw or p.yaw) or { opts.yaw or p.yaw }
	local tanV = math.tan(math.rad(fov) / 2)
	local tanH = tanV * aspect

	local lp = table.create(#points)
	local lo, hi = V3.new(math.huge, math.huge, math.huge), V3.new(-math.huge, -math.huge, -math.huge)
	for i, w in ipairs(points) do
		local q = frameCF:PointToObjectSpace(w)
		lp[i] = q
		lo, hi = lo:Min(q), hi:Max(q)
	end
	local center = (lo + hi) / 2

	-- Per yaw: points in camera axes, and the depth at which the extremes span exactly ±fill
	-- (x + a*z <= cx + a*cz and -x + a*z <= -cx + a*cz, a = fill * tan, tight on both sides).
	local views, cz = {}, -math.huge
	for i, yaw in ipairs(yaws) do
		local right, up, back = orbitBasis(yaw, pitch)
		local xs, ys, zs = table.create(#lp), table.create(#lp), table.create(#lp)
		local ax, bx, ay, by, zmax = -math.huge, -math.huge, -math.huge, -math.huge, -math.huge
		local fx, fy = fill * tanH, fill * tanV
		for j, q in ipairs(lp) do
			local x, y, z = q:Dot(right), q:Dot(up), q:Dot(back)
			xs[j], ys[j], zs[j] = x, y, z
			ax, bx = math.max(ax, x + fx * z), math.max(bx, -x + fx * z)
			ay, by = math.max(ay, y + fy * z), math.max(by, -y + fy * z)
			zmax = math.max(zmax, z)
		end
		views[i] = { right, up, back, xs, ys, zs }
		cz = math.max(cz, (ax + bx) / (2 * fx), (ay + by) / (2 * fy), zmax + Frame.NEAR)
	end

	local shots = table.create(#yaws)
	for i, yaw in ipairs(yaws) do
		local right, up, back, xs, ys, zs = table.unpack(views[i])
		local cx, cy = centerOffset(xs, zs, cz), centerOffset(ys, zs, cz)
		local camLocal = right * cx + up * cy + back * cz
		local dist = cz - center:Dot(back)
		local lookAt = frameCF:PointToWorldSpace(camLocal - back * dist)
		local camera = frameCF * CF.fromMatrix(camLocal, right, up, back)
		shots[i] = {
			CFrame = camera,
			FieldOfView = fov,
			Focus = frameCF + (lookAt - frameCF.Position),
			Position = camera.Position,
			LookAt = lookAt,
			Distance = dist,
			Yaw = yaw,
			Pitch = pitch,
		}
	end
	if opts.cast then
		return checkOcclusion(frameCF * CF.new(center), hi - lo, preset, opts, shots, function(o)
			return Frame.fromPoints(frameCF, points, preset, o)
		end)
	end
	return shots
end

-- Frames the target's visible parts (Frame.fromPoints in its bounding-box frame); a
-- target with none (empty, or every part invisible) falls back to its bounding box.
-- opts.occlusion = true checks line of sight with Frame.raycaster against opts.world
-- (default workspace).
function Frame.shots(target, preset, opts)
	local boundsCF, size = Frame.getBounds(target)
	if opts and opts.occlusion and not opts.cast then
		opts = table.clone(opts)
		opts.cast = Frame.raycaster(target, opts.world)
	end
	local parts = Frame.visibleParts(target)
	if #parts == 0 then
		return Frame.fromBounds(boundsCF, size, preset, opts)
	end
	return Frame.fromPoints(boundsCF, Frame.partPoints(parts), preset, opts)
end

return Frame
