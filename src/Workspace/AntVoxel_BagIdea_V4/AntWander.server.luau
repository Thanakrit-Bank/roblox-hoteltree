-- AntVoxel V4 (approach D): moves the whole anchored model with PivotTo.
-- The head points along the model's +Z while the Thorax pivot looks -Z,
-- so a heading `dir` is applied as CFrame.lookAt(p, p - dir).
local RunService = game:GetService("RunService")

local model = script.Parent

-- ⏱ แผ่นของเจ้าของ (ชื่อคงเดิม ห้ามเปลี่ยน) — ใส่ timeout ไว้ ถ้าแผ่นหายจะได้ warn แทนการค้างเงียบ
local PLATE_NAME = "ทดสอบสร้างโมเดล"
local PLATE_WAIT = 10
local plate = workspace:WaitForChild(PLATE_NAME, PLATE_WAIT)
if not plate then
	warn(("[AntWander] ไม่พบแผ่น workspace.%s ภายใน %d วิ — %s จะไม่เดิน"):format(PLATE_NAME, PLATE_WAIT, model:GetFullName()))
	return
end

local function attr(name, default)
	local v = model:GetAttribute(name)
	if type(v) ~= "number" then
		model:SetAttribute(name, default)
		return default
	end
	return v
end

local start = model:GetPivot()
local plateTop = (plate.CFrame * CFrame.new(0, plate.Size.Y / 2, 0)).Y
local hover = start.Y - plateTop
local halfX, halfZ = plate.Size.X / 2, plate.Size.Z / 2

local function toLocal(p)
	return plate.CFrame:PointToObjectSpace(Vector3.new(p.X, plate.Position.Y, p.Z))
end

local function flat(v)
	return Vector3.new(v.X, 0, v.Z)
end

local function insidePlate(p, margin)
	local l = toLocal(p)
	return math.abs(l.X) <= halfX - margin and math.abs(l.Z) <= halfZ - margin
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

local pos = flat(start.Position)
local head = flat(-start.LookVector).Unit
local yaw = math.atan2(head.X, head.Z)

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

RunService.Heartbeat:Connect(function(dt)
	dt = math.min(dt, 0.1)
	t += dt
	sinceRefresh += dt
	if sinceRefresh > 2 then
		sinceRefresh = 0
		refreshOthers()
	end

	local speed = attr("WalkSpeed", 4)
	local margin = attr("Margin", 6)
	local avoid = attr("AvoidRadius", 8)
	local turnRate = math.rad(attr("TurnRate", 150))
	local ops = otherPositions()
	local moving = 0

	if pause > 0 then
		pause -= dt
	else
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
			pause = 0.3 + math.random() * 1.2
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
			desired += plate.CFrame:VectorToWorldSpace(push)
			desired = flat(desired)
			if desired.Magnitude > 1e-3 then
				local want = math.atan2(desired.X, desired.Z)
				local diff = (want - yaw + math.pi) % (2 * math.pi) - math.pi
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
					moving = k
				end
			end
		end
	end

	-- gentle sway: roll along the body, a small yaw wobble while walking,
	-- lifted by the roll so the feet never sink into the plate
	local roll = math.rad(1.5) * math.sin(t * 7) * (0.4 + 0.6 * moving)
	local wobble = math.rad(2.5) * math.sin(t * 3.5) * moving
	local lift = math.abs(math.sin(roll)) * 1.9 + 0.03 * math.abs(math.sin(t * 7)) * moving
	local dir = Vector3.new(math.sin(yaw + wobble), 0, math.cos(yaw + wobble))
	local p3 = Vector3.new(pos.X, plateTop + hover + lift, pos.Z)
	model:PivotTo(CFrame.lookAt(p3, p3 - dir) * CFrame.Angles(0, 0, roll))
end)
