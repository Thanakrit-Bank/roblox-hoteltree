--!strict
-- GuestMoverV2_TestDriver: 20 laps (home -> away -> home) of MoverDummy inside Workspace.MoverTestZone.
-- Studio only. Without the zone this script returns at once, so the hotel is never affected.
-- The only warp lives here: back to home after 3 consecutive Failed in one lap, counted as warps.
-- Zone attributes: Lane = "synthetic" (PointA/PointB, default) | "real" (RealLaneL1 PointC/PointD);
--                  Mode = "path" (GuestMoverV2 module, default) | "direct" (plain Humanoid:MoveTo, no module).

local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

if not RunService:IsStudio() then
	return
end
local zone = workspace:FindFirstChild("MoverTestZone")
if not zone then
	return
end

local LAPS = 20
local FAILS_PER_LAP = 3
local FIND_TIMEOUT = 10
local SETTLE_TIME = 2
local FALL_DROP = 4 -- one stair step is 1.6 and two are 3.2; the +8 Platform edge must count
local DIRECT_ARRIVE_FLAT = 3
local DIRECT_ARRIVE_DY = 3
local DIRECT_PROGRESS = 0.5
local DIRECT_STUCK_TIME = 4
local DIRECT_TIMEOUT = 60

local lane = if zone:GetAttribute("Lane") == "real" then "real" else "synthetic"
local mode = if zone:GetAttribute("Mode") == "direct" then "direct" else "path"

local function find(name: string, pattern: string?): Instance?
	local deadline = os.clock() + FIND_TIMEOUT
	repeat
		local inst = zone:FindFirstChild(name, true)
		if not inst and pattern then
			for _, d in ipairs(zone:GetDescendants()) do
				if d:IsA("BasePart") and string.match(d.Name, pattern) then
					inst = d
					break
				end
			end
		end
		if inst then
			return inst
		end
		task.wait(0.25)
	until os.clock() > deadline
	print(("[MoverV2] DRIVER_ABORT missing=%s"):format(name))
	return nil
end

local floor: Instance?, pointHome: Instance?, pointAway: Instance?
if lane == "real" then
	floor = find("RealFloorStart")
	pointHome = find("PointC")
	pointAway = find("PointD")
else
	floor = find("Floor", "^Floor")
	pointHome = find("PointA")
	pointAway = find("PointB")
end
local dummy = find("MoverDummy")
if not (floor and pointHome and pointAway and dummy) then
	return
end
assert(floor:IsA("BasePart") and pointHome:IsA("BasePart") and pointAway:IsA("BasePart") and dummy:IsA("Model"))

local humanoid = dummy:FindFirstChildOfClass("Humanoid")
local root = dummy:FindFirstChild("HumanoidRootPart")
if not (humanoid and root and root:IsA("BasePart")) then
	print("[MoverV2] DRIVER_ABORT missing=Humanoid")
	return
end

local floorY = floor.Position.Y + floor.Size.Y * 0.5
local ramp = zone:FindFirstChild("NpcRamp_Up", true)
local ramps = if ramp and ramp:IsA("BasePart") and ramp.CanCollide then "on" else "off"
local posHome = pointHome.Position
local posAway = pointAway.Position

-- The zone is built all-anchored; the dummy has to be free to walk (runtime only, nothing saved).
local unanchored = 0
for _, d in ipairs(dummy:GetDescendants()) do
	if d:IsA("BasePart") and d.Anchored then
		d.Anchored = false
		unanchored += 1
	end
end
if unanchored > 0 then
	print(("[MoverV2] NOTE dummy_unanchored parts=%d"):format(unanchored))
end

local mover: any = nil
if mode == "path" then
	local Mover = require(ServerScriptService:WaitForChild("GuestMoverV2")) :: any
	mover = Mover.new(dummy)
end

local function placeOnHome()
	if mover then
		mover:Stop()
	end
	local standY = posHome.Y + pointHome.Size.Y * 0.5 + humanoid.HipHeight + root.Size.Y * 0.5 + 0.5
	local offset = Vector3.new(posHome.X, standY, posHome.Z) - root.Position
	dummy:PivotTo(dummy:GetPivot() + offset)
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
end

if lane == "real" then
	placeOnHome()
	print("[MoverV2] NOTE placed_on=PointC")
end

task.wait(SETTLE_TIME)
print(("[MoverV2] START floorY=%.2f ramps=%s lane=%s mode=%s"):format(floorY, ramps, lane, mode))

local currentLap = 0
local falls, fails, warps = 0, 0, 0
local directStuck = 0
local lapTimes: { number } = {}
local finished = false

local function dummyAlive(): boolean
	return dummy.Parent ~= nil and root.Parent ~= nil and humanoid.Health > 0
end

-- Two FALL kinds, at most one count per Freefall episode:
-- void = HRP below floorY - 3 (pit or off the zone); drop = left Freefall at least FALL_DROP lower than it entered.
local fallStartY: number? = nil
local episodeCounted = false
local inVoid = false

local function countFall(kind: string, y: number, drop: number)
	falls += 1
	episodeCounted = true
	if y < floorY - 3 then
		inVoid = true
	end
	print(("[MoverV2] FALL lap=%d kind=%s y=%.1f drop=%.1f"):format(currentLap, kind, y, drop))
end

local stateConn = humanoid.StateChanged:Connect(function(_old: Enum.HumanoidStateType, new: Enum.HumanoidStateType)
	if finished or not dummyAlive() then
		return
	end
	if new == Enum.HumanoidStateType.Freefall then
		fallStartY = root.Position.Y
		episodeCounted = false
	elseif fallStartY then
		local y = root.Position.Y
		local drop = fallStartY - y
		if drop >= FALL_DROP and not episodeCounted then
			countFall("drop", y, drop)
		end
		fallStartY = nil
	end
end)

local fallConn = RunService.Heartbeat:Connect(function()
	if finished or not dummyAlive() then
		return
	end
	local y = root.Position.Y
	if not inVoid and y < floorY - 3 then
		countFall("void", y, 0)
	elseif inVoid and y > floorY - 1 then
		inVoid = false
	end
end)

-- Returns "Arrived", a Failed reason, or "Gone" when the dummy no longer exists.
local function movePath(target: Vector3): string
	local result: string? = nil
	local arrivedConn = mover.Arrived:Connect(function()
		result = "Arrived"
	end)
	local failedConn = mover.Failed:Connect(function(reason: string)
		result = reason
	end)
	mover:MoveTo(target)
	while result == nil do
		if not dummyAlive() then
			result = "Gone"
			break
		end
		task.wait(0.1)
	end
	arrivedConn:Disconnect()
	failedConn:Disconnect()
	return result :: string
end

-- Plain Humanoid:MoveTo, re-issued every MoveToFinished until the feet are within reach of the target.
local function moveDirect(target: Vector3): string
	local result: string? = nil
	local reissue = false
	local finishedConn = humanoid.MoveToFinished:Connect(function()
		reissue = true
	end)
	local startedAt = os.clock()
	local progressAt = startedAt
	local progressPos = root.Position
	humanoid:MoveTo(target)
	while result == nil do
		if not dummyAlive() then
			result = "Gone"
			break
		end
		local pos = root.Position
		local feetY = pos.Y - root.Size.Y * 0.5 - humanoid.HipHeight
		local flat = Vector3.new(target.X - pos.X, 0, target.Z - pos.Z).Magnitude
		local now = os.clock()
		if flat <= DIRECT_ARRIVE_FLAT and math.abs(target.Y - feetY) <= DIRECT_ARRIVE_DY then
			result = "Arrived"
		elseif now - startedAt > DIRECT_TIMEOUT then
			result = "Timeout"
		else
			if (pos - progressPos).Magnitude > DIRECT_PROGRESS then
				progressPos = pos
				progressAt = now
			elseif now - progressAt > DIRECT_STUCK_TIME then
				directStuck += 1
				result = "Stuck"
			end
			if result == nil and reissue then
				reissue = false
				humanoid:MoveTo(target)
			end
		end
		if result == nil then
			task.wait(0.1)
		end
	end
	finishedConn:Disconnect()
	if result ~= "Arrived" and result ~= "Gone" then
		humanoid:MoveTo(root.Position)
	end
	return result :: string
end

local function moveOnce(target: Vector3): string
	if mode == "direct" then
		return moveDirect(target)
	end
	return movePath(target)
end

local function getStats(): { [string]: number }
	if mover then
		return mover:GetStats()
	end
	return { repaths = 0, blocked = 0, noFloorStops = 0, stuckEvents = directStuck }
end

local function warpHome()
	placeOnHome()
	task.wait(1)
end

local lapsRun = 0
local gone = false
for lap = 1, LAPS do
	currentLap = lap
	lapsRun = lap
	local before = getStats()
	local startedAt = os.clock()
	local consecutive = 0
	local aborted = false

	for _, leg in ipairs({ { posAway, "D" }, { posHome, "C" } }) do
		local target = leg[1] :: Vector3
		while true do
			local result = moveOnce(target)
			if result == "Arrived" then
				consecutive = 0
				if lane == "real" then
					print(("[MoverV2] REACH lap=%d target=%s hrp_y=%.2f"):format(lap, leg[2] :: string, root.Position.Y))
				end
				break
			elseif result == "Gone" then
				gone = true
				break
			end
			fails += 1
			consecutive += 1
			print(("[MoverV2] FAIL lap=%d reason=%s"):format(lap, result))
			if consecutive >= FAILS_PER_LAP then
				aborted = true
				break
			end
		end
		if aborted or gone then
			break
		end
	end

	if gone then
		print(("[MoverV2] DRIVER_ABORT reason=dummy_gone lap=%d"):format(lap))
		break
	elseif aborted then
		print(("[MoverV2] LAP_ABORT lap=%d"):format(lap))
		warps += 1
		warpHome()
	else
		local t = os.clock() - startedAt
		local after = getStats()
		table.insert(lapTimes, t)
		print(("[MoverV2] LAP %d OK t=%.1f repaths=%d blocked=%d nofloor=%d stuck=%d"):format(
			lap,
			t,
			after.repaths - before.repaths,
			after.blocked - before.blocked,
			after.noFloorStops - before.noFloorStops,
			after.stuckEvents - before.stuckEvents
		))
	end
end

finished = true
fallConn:Disconnect()
stateConn:Disconnect()
local totals = getStats()
local sum = 0
for _, t in ipairs(lapTimes) do
	sum += t
end
local avg = if #lapTimes > 0 then sum / #lapTimes else 0
print(("[MoverV2] SUMMARY laps=%d falls=%d fails=%d warps=%d stuck=%d blocked=%d avg_t=%.1f ramps=%s lane=%s mode=%s"):format(
	lapsRun,
	falls,
	fails,
	warps,
	totals.stuckEvents,
	totals.blocked,
	avg,
	ramps,
	lane,
	mode
))
if mover then
	mover:Destroy()
end
