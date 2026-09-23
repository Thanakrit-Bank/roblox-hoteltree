-- AntVoxel V3 (approach A): Motor6D rig, tripod gait, antenna twitch.
-- Wanders like V4. Speed comes from the WalkSpeed attribute. Stride length
-- scales with speed and the gait phase advances by the distance the feet are
-- actually carried (walking plus the arc swept by turning); a stance foot is locked to its touchdown point and hip yaw plus a
-- two-bone IK (hip + knee in the leg plane) are solved back from it every
-- frame, so feet do not slide (turns included).
-- The head points along the model's +Z while the Thorax looks -Z, so a
-- heading `dir` is applied as CFrame.lookAt(p, p - dir).
local RunService = game:GetService("RunService")

local model = script.Parent
local WAIT = 10

local function waitFor(parent, name)
	local inst = parent and parent:WaitForChild(name, WAIT)
	if not inst then
		warn(("[AntGait] ไม่พบ %s.%s ภายใน %d วิ — %s จะไม่เดิน"):format(parent and parent:GetFullName() or "nil", name, WAIT, model:GetFullName()))
	end
	return inst
end

local thorax = waitFor(model, "Thorax")
local head = waitFor(model, "Head")
local plate = waitFor(workspace, "ทดสอบสร้างโมเดล")

if not (thorax and head and plate) then
	return
end

local LIFT = 0.35 -- studs a swinging foot rises
local STANCE_LIMIT = 0.7 -- max hip yaw while planted

local function attr(name, default)
	local v = model:GetAttribute(name)
	if type(v) ~= "number" then
		model:SetAttribute(name, default)
		return default
	end
	return v
end

local function flat(v)
	return Vector3.new(v.X, 0, v.Z)
end

local function wrap(a)
	return (a + math.pi) % (2 * math.pi) - math.pi
end

local function smooth(s)
	return s * s * (3 - 2 * s)
end

local start = thorax.CFrame * thorax.PivotOffset
local plateTop = (plate.CFrame * CFrame.new(0, plate.Size.Y / 2, 0)).Y
local hover = start.Y - plateTop
local halfX, halfZ = plate.Size.X / 2, plate.Size.Z / 2

local function toLocal(p)
	return plate.CFrame:PointToObjectSpace(Vector3.new(p.X, plate.Position.Y, p.Z))
end

local function clampToPlate(p, margin)
	local l = toLocal(p)
	l = Vector3.new(math.clamp(l.X, -halfX + margin, halfX - margin), 0, math.clamp(l.Z, -halfZ + margin, halfZ - margin))
	return flat(plate.CFrame:PointToWorldSpace(l))
end

local others = {}
local function refreshOthers()
	table.clear(others)
	for _, c in ipairs(workspace:GetChildren()) do
		if c ~= model and c:IsA("Model") and c.Name:match("^Ant") then
			table.insert(others, c)
		end
	end
end

local function otherPositions()
	local list = {}
	for _, c in ipairs(others) do
		if c.Parent then
			table.insert(list, flat(c:GetPivot().Position))
		end
	end
	return list
end

-- rig -----------------------------------------------------------------------

local TRIPOD_A = { ["1_L"] = true, ["2_R"] = true, ["3_L"] = true }
local UP = Vector3.new(0, 1, 0)
local legs = {}
for i = 1, 3 do
	for _, side in ipairs({ "L", "R" }) do
		local sfx = i .. "_" .. side
		local hip = waitFor(thorax, "M_Hip" .. sfx)
		local femur = waitFor(model, "Femur" .. sfx)
		local knee = femur and waitFor(femur, "M_Knee" .. sfx)
		local foot = waitFor(model, "Foot" .. sfx)
		if not (hip and femur and knee and foot) then
			return
		end
		-- rest geometry in Thorax space; the leg bends in the vertical plane
		-- through the hip and the foot
		local hipPos = hip.C0.Position
		local kneePos = thorax.CFrame:PointToObjectSpace((femur.CFrame * knee.C0).Position)
		local rel = thorax.CFrame:PointToObjectSpace(foot.Position) - hipPos
		local along = flat(rel).Unit
		local k = kneePos - hipPos
		local kr, ky = k:Dot(along), k.Y
		local fr, fy = flat(rel).Magnitude, rel.Y
		table.insert(legs, {
			hip = hip,
			knee = knee,
			hip0 = hip.C0,
			knee0 = knee.C0,
			hipPos = hipPos,
			along = along,
			axis = along:Cross(UP),
			restAng = math.atan2(along.X, along.Z),
			reach = fr,
			height = fy,
			l1 = math.sqrt(kr * kr + ky * ky),
			l2 = math.sqrt((fr - kr) ^ 2 + (fy - ky) ^ 2),
			femurAng = math.atan2(ky, kr),
			tibiaAng = math.atan2(fy - ky, fr - kr),
			offset = TRIPOD_A[sfx] and 0 or 0.5,
			theta = 0,
			r = fr,
			liftTheta = 0,
			liftR = fr,
			stance = nil,
			planted = nil,
		})
	end
end

-- how far the outermost foot is carried per radian of body yaw; turning
-- advances the gait by this arc so a planted foot is lifted before it would
-- twist past STANCE_LIMIT and drag
local turnRadius = 0
for _, leg in ipairs(legs) do
	turnRadius = math.max(turnRadius, flat(leg.hipPos + leg.along * leg.reach).Magnitude)
end

-- two-bone IK in the leg plane: hip and knee bend (radians, relative to the
-- rest pose) that put the foot at horizontal distance r and height y from the hip
local function solve(leg, r, y)
	local d = math.clamp(math.sqrt(r * r + y * y), math.abs(leg.l1 - leg.l2) + 1e-3, leg.l1 + leg.l2 - 1e-3)
	local c = math.clamp((leg.l1 ^ 2 + d * d - leg.l2 ^ 2) / (2 * leg.l1 * d), -1, 1)
	local femur = math.atan2(y, r) + math.acos(c) -- knee-up solution
	local kr, ky = leg.l1 * math.cos(femur), leg.l1 * math.sin(femur)
	local tibia = math.atan2(y - ky, r - kr)
	local a = femur - leg.femurAng
	return a, (tibia - leg.tibiaAng) - a
end

local function footLocal(leg, theta, r)
	return leg.hipPos + CFrame.Angles(0, theta, 0) * (leg.along * r) + Vector3.new(0, leg.height, 0)
end

local antennae = {}
for i, side in ipairs({ "L", "R" }) do
	local scape = waitFor(head, "M_Scape_" .. side)
	local antennaScape = waitFor(model, "AntennaScape_" .. side)
	local funicle = antennaScape and waitFor(antennaScape, "M_Funicle_" .. side)
	if not (scape and funicle) then
		return
	end
	table.insert(antennae, {
		scape = scape,
		funicle = funicle,
		scape0 = scape.C0,
		funicle0 = funicle.C0,
		seed = i * 1.7,
		twitch = 0,
		kick = 0,
		nextTwitch = 0.5 + math.random() * 1.5,
	})
end

-- wander --------------------------------------------------------------------

local pos = flat(start.Position)
local headDir = flat(-start.LookVector).Unit
local yaw = math.atan2(headDir.X, headDir.Z)

local function pickTarget()
	local margin = attr("Margin", 6)
	local avoid = attr("AvoidRadius", 8)
	local ops = otherPositions()
	for _ = 1, 40 do
		local l = Vector3.new((math.random() * 2 - 1) * (halfX - margin), 0, (math.random() * 2 - 1) * (halfZ - margin))
		local w = flat(plate.CFrame:PointToWorldSpace(l))
		local ok = (w - pos).Magnitude > 8
		for _, op in ipairs(ops) do
			if (w - op).Magnitude < avoid * 1.5 then
				ok = false
				break
			end
		end
		if ok then
			return w
		end
	end
	return clampToPlate(pos, margin)
end

refreshOthers()
local target = pickTarget()
local pause, t, sinceRefresh, blockedFor = 0, 0, 0, 0
local phase, idleTarget, activity = 0, nil, 0
local stride = 0.3 + 0.15 * attr("WalkSpeed", 4)

RunService.Heartbeat:Connect(function(dt)
	dt = math.min(dt, 0.1)
	t += dt
	sinceRefresh += dt
	if sinceRefresh > 2 then
		sinceRefresh = 0
		refreshOthers()
	end

	local speed = math.max(attr("WalkSpeed", 4), 0)
	local margin = attr("Margin", 6)
	local avoid = attr("AvoidRadius", 8)
	local turnRate = math.rad(attr("TurnRate", 150))
	local ops = otherPositions()
	local prevPos = pos
	local prevYaw = yaw

	if pause > 0 then
		pause -= dt
	elseif speed > 0 then
		local toTarget = target - pos
		local targetTaken = false
		for _, op in ipairs(ops) do
			if (target - op).Magnitude < avoid then
				targetTaken = true
			end
		end
		if toTarget.Magnitude < 1.5 or targetTaken or blockedFor > 2 then
			target = pickTarget()
			blockedFor = 0
			pause = 0.3 + math.random() * 1.0
		else
			local desired = toTarget.Unit
			for _, op in ipairs(ops) do
				local away = pos - op
				local dist = away.Magnitude
				if dist < avoid and dist > 1e-3 then
					-- push away and slide round the other ant on the side the
					-- target lies, so two ants never stall nose to nose
					local w = math.clamp((avoid - dist) / math.max(avoid - 6.5, 0.5), 0, 1.5)
					local awayU = away.Unit
					local side = Vector3.new(-awayU.Z, 0, awayU.X)
					if side:Dot(toTarget) < 0 then
						side = -side
					end
					desired += awayU * w * 1.5 + side * w * 1.2
				end
			end
			local l = toLocal(pos)
			local push = Vector3.new(
				l.X > halfX - margin and -1 or (l.X < -halfX + margin and 1 or 0),
				0,
				l.Z > halfZ - margin and -1 or (l.Z < -halfZ + margin and 1 or 0)
			)
			desired = flat(desired + plate.CFrame:VectorToWorldSpace(push))
			if desired.Magnitude > 1e-3 then
				local want = math.atan2(desired.X, desired.Z)
				local diff = wrap(want - yaw)
				local maxTurn = turnRate * dt
				yaw += math.clamp(diff, -maxTurn, maxTurn)
				local k = math.clamp(1 - math.abs(diff) / math.pi, 0.25, 1)
				local nextPos = pos + Vector3.new(math.sin(yaw), 0, math.cos(yaw)) * speed * k * dt
				local blocked = false
				for _, op in ipairs(ops) do
					if (nextPos - op).Magnitude < 6.5 and (nextPos - op).Magnitude < (pos - op).Magnitude then
						blocked = true
					end
				end
				if blocked then
					blockedFor += dt
				else
					blockedFor = 0
					pos = clampToPlate(nextPos, margin * 0.5)
				end
			end
		end
	end

	-- gait phase: tied to distance walked and turned; when idle, finish the step
	-- in the air
	local travelled = (pos - prevPos).Magnitude + math.abs(wrap(yaw - prevYaw)) * turnRadius
	stride += (math.clamp(0.3 + 0.15 * speed, 0.45, 1.3) - stride) * math.min(1, dt * 2)
	if travelled > 1e-4 then
		phase += travelled / (2 * stride)
		idleTarget = nil
		activity = math.min(1, activity + dt * 4)
	else
		idleTarget = idleTarget or math.ceil(phase * 2 - 1e-6) / 2
		phase = math.min(idleTarget, phase + dt * 1.5)
		activity = math.max(0, activity - dt * 2)
	end

	local roll = math.rad(1) * math.sin(2 * math.pi * phase) * activity
	local p3 = Vector3.new(pos.X, plateTop + hover + math.abs(math.sin(roll)) * 1.9, pos.Z)
	local dir = Vector3.new(math.sin(yaw), 0, math.cos(yaw))
	local body = CFrame.lookAt(p3, p3 - dir) * CFrame.Angles(0, 0, roll)
	thorax.CFrame = body * thorax.PivotOffset:Inverse()

	for _, leg in ipairs(legs) do
		local psi = (phase + leg.offset) % 1
		local y = leg.height
		if psi < 0.5 then
			if leg.stance ~= true then
				leg.planted = body:PointToWorldSpace(footLocal(leg, leg.theta, leg.r))
				leg.stance = true
			end
			local d = flat(body:PointToObjectSpace(leg.planted) - leg.hipPos)
			leg.theta = math.clamp(wrap(math.atan2(d.X, d.Z) - leg.restAng), -STANCE_LIMIT, STANCE_LIMIT)
			leg.r = d.Magnitude
		else
			if leg.stance ~= false then
				leg.liftTheta, leg.liftR = leg.theta, leg.r
				leg.stance = false
			end
			local s = (psi - 0.5) / 0.5
			local e = smooth(s)
			local front = leg.along * leg.reach + Vector3.new(0, 0, stride / 2)
			leg.theta = leg.liftTheta + (wrap(math.atan2(front.X, front.Z) - leg.restAng) - leg.liftTheta) * e
			leg.r = leg.liftR + (front.Magnitude - leg.liftR) * e
			y += LIFT * math.sin(math.pi * s)
		end
		local a, b = solve(leg, leg.r, y)
		leg.hip.C0 = leg.hip0 * CFrame.Angles(0, leg.theta, 0) * CFrame.fromAxisAngle(leg.axis, a)
		leg.knee.C0 = leg.knee0 * CFrame.fromAxisAngle(leg.axis, b)
	end

	for _, a in ipairs(antennae) do
		if t > a.nextTwitch then
			a.kick = (math.random() < 0.5 and -1 or 1) * (0.25 + math.random() * 0.2)
			a.nextTwitch = t + 0.6 + math.random() * 1.8
		end
		a.twitch += (a.kick - a.twitch) * math.min(1, dt * 25)
		a.kick *= math.exp(-dt * 5)
		local sway = 0.15 * math.sin(t * 1.7 + a.seed)
		local bob = 0.12 * math.sin(t * 2.3 + a.seed) + 0.05 * math.sin(2 * math.pi * phase)
		a.scape.C0 = a.scape0 * CFrame.Angles(bob, sway + a.twitch, 0)
		a.funicle.C0 = a.funicle0 * CFrame.Angles(0.2 * math.sin(t * 4.1 + a.seed) + 0.6 * a.twitch, 0, 0.1 * math.sin(t * 3.3 + a.seed))
	end
end)
