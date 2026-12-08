--!strict
-- GuestMoverV2: server-side NPC walking layer.
-- PathfindingService with AgentCanJump = false, a floor probe every ProbeEvery frames, and its own
-- re-path on Path.Blocked / no floor / stuck. The module never teleports the character:
-- when it gives up it fires Failed and the caller decides what to do.

local PathfindingService = game:GetService("PathfindingService")
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local ANKLE_OFFSET = 0.5 -- probe origin height above the feet
local MAX_FRAME_STEP = 10 -- a larger per-frame jump is an outside warp, not walking
local FILTER_REFRESH = 1 -- seconds between rebuilds of the probe exclude list
local STUCK_LIMIT = 3 -- consecutive stuck windows before Failed("Stuck")

local DEFAULTS = {
	AgentCanJump = false,
	AgentRadius = 2.5,
	AgentHeight = 5,
	WaypointSpacing = 4,
	-- copied from ServerScriptService.Services.GuestService walkTo (L579) / walkDownReversed (L671)
	Costs = { Railing = 800, Branch = 10, OffPath = 50, NoDrop = 300, StairLink = 1 },
	-- GuestService makeGuestModel (L320) and accessory loop (L372)
	CollisionGroup = "Guests",
	ProbeAhead = 2.5,
	ProbeDown = 6,
	StuckWindow = 2.0,
	StuckDist = 0.5,
	MaxRepathPerMove = 6,
	MoveTimeout = 90,
	ProbeEvery = 3, -- floor probe runs on every Nth Heartbeat per mover; reach/MoveTo stay per frame
	-- tuning keys outside the brief table
	ProbeRadius = 0.4, -- spherecast radius of the down probe; bridges gaps up to 0.8 stud
	ReachRadius = 2, -- horizontal distance that counts as reaching an intermediate waypoint
	ArriveRadius = 1.5, -- horizontal distance that counts as reaching the final waypoint
	RepathDelay = 0.25, -- wait before retrying a failed ComputeAsync
	MoveToRefresh = 5, -- re-issue Humanoid:MoveTo before its built-in 8 s timeout
}

------------------------------------------------------------------------------
-- Signal
------------------------------------------------------------------------------

local Signal = {}
Signal.__index = Signal

function Signal.new(): any
	return setmetatable({ _conns = {} :: { any } }, Signal)
end

function Signal.Connect(self: any, fn: (...any) -> ()): any
	local conn = { Connected = true, _fn = fn, _signal = self }
	function conn.Disconnect(c: any)
		if not c.Connected then
			return
		end
		c.Connected = false
		local list = c._signal._conns
		local i = table.find(list, c)
		if i then
			table.remove(list, i)
		end
	end
	table.insert(self._conns, conn)
	return conn
end

function Signal.Once(self: any, fn: (...any) -> ()): any
	local conn
	conn = self:Connect(function(...)
		conn:Disconnect()
		fn(...)
	end)
	return conn
end

function Signal.Wait(self: any): ...any
	local thread = coroutine.running()
	self:Once(function(...)
		task.spawn(thread, ...)
	end)
	return coroutine.yield()
end

function Signal.Fire(self: any, ...: any)
	for _, conn in ipairs(table.clone(self._conns)) do
		if conn.Connected then
			task.spawn(conn._fn, ...)
		end
	end
end

function Signal.DisconnectAll(self: any)
	for _, conn in ipairs(table.clone(self._conns)) do
		conn:Disconnect()
	end
end

------------------------------------------------------------------------------
-- Helpers
------------------------------------------------------------------------------

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function isFiniteVector(v: Vector3): boolean
	for _, n in ipairs({ v.X, v.Y, v.Z }) do
		if n ~= n or n == math.huge or n == -math.huge then
			return false
		end
	end
	return true
end

local function ensureCollisionGroup(name: string)
	if not PhysicsService:IsCollisionGroupRegistered(name) then
		pcall(function()
			PhysicsService:RegisterCollisionGroup(name)
		end)
	end
end

local function prepPart(part: BasePart, group: string)
	part.CollisionGroup = group
	if not part.Anchored and part:IsDescendantOf(workspace) then
		pcall(function()
			part:SetNetworkOwner(nil)
		end)
	end
end

local function buildPathParams(cfg: { [string]: any }): { [string]: any }
	return {
		AgentRadius = cfg.AgentRadius,
		AgentHeight = cfg.AgentHeight,
		AgentCanJump = false,
		AgentCanClimb = false,
		WaypointSpacing = cfg.WaypointSpacing,
		Costs = cfg.Costs,
	}
end

------------------------------------------------------------------------------
-- Mover
------------------------------------------------------------------------------

local Mover = {}
Mover.__index = Mover

function Mover.new(character: Model, config: { [string]: any }?): any
	assert(typeof(character) == "Instance" and character:IsA("Model"), "GuestMoverV2.new: character must be a Model")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	assert(humanoid, "GuestMoverV2.new: character has no Humanoid")
	assert(root and root:IsA("BasePart"), "GuestMoverV2.new: character has no HumanoidRootPart")

	local cfg: { [string]: any } = table.clone(DEFAULTS)
	cfg.Costs = table.clone(DEFAULTS.Costs)
	if config then
		for key, value in pairs(config) do
			if DEFAULTS[key] == nil then
				warn("[MoverV2] unknown config key " .. tostring(key))
			elseif key == "Costs" and type(value) == "table" then
				cfg.Costs = table.clone(value)
			else
				cfg[key] = value
			end
		end
	end
	if cfg.AgentCanJump ~= false then
		warn("[MoverV2] AgentCanJump is always false; config value ignored")
		cfg.AgentCanJump = false
	end
	if type(cfg.ProbeEvery) ~= "number" or cfg.ProbeEvery < 1 then
		warn("[MoverV2] ProbeEvery must be a number >= 1; using default")
		cfg.ProbeEvery = DEFAULTS.ProbeEvery
	end
	cfg.ProbeEvery = math.floor(cfg.ProbeEvery)

	local self = setmetatable({}, Mover) :: any
	self.Config = cfg
	self.Arrived = Signal.new()
	self.Failed = Signal.new()
	self.Blocked = Signal.new()

	self._character = character
	self._humanoid = humanoid
	self._root = root
	self._run = nil
	self._destroyed = false
	self._conns = {}
	self._stats = { repaths = 0, blocked = 0, noFloorStops = 0, stuckEvents = 0, failed = 0, distanceWalked = 0 }

	ensureCollisionGroup(cfg.CollisionGroup)
	for _, d in ipairs(character:GetDescendants()) do
		if d:IsA("BasePart") then
			prepPart(d, cfg.CollisionGroup)
		end
	end
	table.insert(self._conns, character.DescendantAdded:Connect(function(d)
		if d:IsA("BasePart") then
			prepPart(d, cfg.CollisionGroup)
		end
	end))

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	params.CollisionGroup = cfg.CollisionGroup
	self._params = params
	self._filterAt = -math.huge

	self._path = PathfindingService:CreatePath(buildPathParams(cfg))
	self._pathBornAt = os.clock()
	table.insert(self._conns, self._path.Blocked:Connect(function(index: number)
		self:_onBlocked(index)
	end))

	return self
end

function Mover.MoveTo(self: any, target: Vector3)
	assert(not self._destroyed, "GuestMoverV2:MoveTo on a destroyed mover")
	assert(typeof(target) == "Vector3" and isFiniteVector(target), "GuestMoverV2:MoveTo: target must be a finite Vector3")
	local run = {
		target = target,
		startedAt = os.clock(),
		waypoints = {} :: { PathWaypoint },
		wpIndex = 1,
		issuedIndex = 0,
		lastIssue = 0,
		computeCount = 0,
		repaths = 0,
		computing = false,
		repathReason = nil :: string?,
		stuckStreak = 0,
		noFloorAt = nil :: Vector3?,
		probeFrame = 0,
	}
	self._run = run
	task.spawn(function()
		self:_loop(run)
	end)
end

function Mover.Stop(self: any)
	self._run = nil
	self:_halt()
end

function Mover.Destroy(self: any)
	if self._destroyed then
		return
	end
	self:Stop()
	self._destroyed = true
	for _, conn in ipairs(self._conns) do
		conn:Disconnect()
	end
	table.clear(self._conns)
	self.Arrived:DisconnectAll()
	self.Failed:DisconnectAll()
	self.Blocked:DisconnectAll()
	self._path:Destroy()
end

function Mover.GetStats(self: any): { [string]: number }
	return table.clone(self._stats)
end

------------------------------------------------------------------------------
-- Internals
------------------------------------------------------------------------------

function Mover._alive(self: any, run: any): boolean
	if self._destroyed or self._run ~= run then
		return false
	end
	if self._character.Parent == nil or self._root.Parent == nil or self._humanoid.Health <= 0 then
		self._run = nil
		return false
	end
	return true
end

function Mover._halt(self: any)
	if self._humanoid.Parent and self._root.Parent then
		self._humanoid:MoveTo(self._root.Position)
		self._humanoid:Move(Vector3.zero)
	end
end

function Mover._fail(self: any, run: any, reason: string)
	if self._run ~= run then
		return
	end
	self._run = nil
	self._stats.failed += 1
	self:_halt()
	self.Failed:Fire(reason)
end

function Mover._onBlocked(self: any, index: number)
	local run = self._run
	if not run or run.computing or run.repathReason then
		return
	end
	if index >= run.wpIndex then
		self._stats.blocked += 1
		run.repathReason = "blocked"
		self.Blocked:Fire(index)
	end
end

-- Computes (or re-computes) the path for run. Returns false when the run is over:
-- cancelled, character gone, or a Failed signal already fired.
function Mover._compute(self: any, run: any): boolean
	local cfg = self.Config
	while true do
		if os.clock() - run.startedAt > cfg.MoveTimeout then
			self:_fail(run, "Timeout")
			return false
		end
		if run.computeCount > 0 then
			run.repaths += 1
			self._stats.repaths += 1
			if run.repaths > cfg.MaxRepathPerMove then
				self:_fail(run, "NoPath")
				return false
			end
		end
		run.computeCount += 1
		run.computing = true
		local from = self._root.Position
		local ok, err = pcall(function()
			self._path:ComputeAsync(from, run.target)
		end)
		run.computing = false
		if not self:_alive(run) then
			return false
		end
		if ok and self._path.Status == Enum.PathStatus.Success then
			local waypoints = self._path:GetWaypoints()
			if #waypoints > 0 then
				run.waypoints = waypoints
				run.wpIndex = math.min(2, #waypoints)
				run.issuedIndex = 0
				run.repathReason = nil
				return true
			end
		end
		if not (ok and self._path.Status == Enum.PathStatus.Success) then
			local fresh = PathfindingService:CreatePath(buildPathParams(cfg))
			local ok2, err2 = pcall(function()
				fresh:ComputeAsync(from, run.target)
			end)
			pcall(function()
				fresh:Destroy()
			end)
		end
		task.wait(cfg.RepathDelay)
		if not self:_alive(run) then
			return false
		end
	end
end

function Mover._refreshFilter(self: any)
	local now = os.clock()
	if now - self._filterAt < FILTER_REFRESH then
		return
	end
	self._filterAt = now
	local list: { Instance } = { self._character }
	for _, player in ipairs(Players:GetPlayers()) do
		if player.Character then
			table.insert(list, player.Character)
		end
	end
	self._params.FilterDescendantsInstances = list
end

-- Horizontal point ProbeAhead studs ahead along the remaining planned path.
function Mover._probeTarget(self: any, run: any, pos: Vector3): Vector3
	local remaining = self.Config.ProbeAhead
	local from = flat(pos)
	local waypoints = run.waypoints
	for i = run.wpIndex, #waypoints do
		local to = flat(waypoints[i].Position)
		local seg = to - from
		local len = seg.Magnitude
		if len >= remaining then
			return from + seg.Unit * remaining
		end
		remaining -= len
		from = to
	end
	return from
end

-- Forward ray from ankle height, then a downward spherecast ProbeDown long.
-- A forward hit (step riser, wall) counts as floor; the stuck check handles walls.
function Mover._floorAhead(self: any, run: any, pos: Vector3): boolean
	local cfg = self.Config
	self:_refreshFilter()
	local ankleY = pos.Y - self._root.Size.Y * 0.5 - self._humanoid.HipHeight + ANKLE_OFFSET
	local origin = Vector3.new(pos.X, ankleY, pos.Z)
	local ahead = self:_probeTarget(run, pos)
	local forward = Vector3.new(ahead.X, ankleY, ahead.Z) - origin
	if forward.Magnitude > 0.05 then
		if workspace:Raycast(origin, forward, self._params) then
			return true
		end
	else
		forward = Vector3.zero
	end
	local down = workspace:Spherecast(origin + forward, cfg.ProbeRadius, Vector3.new(0, -cfg.ProbeDown, 0), self._params)
	return down ~= nil
end

function Mover._loop(self: any, run: any)
	local cfg = self.Config
	if not self:_compute(run) then
		return
	end
	local lastPos: Vector3 = self._root.Position
	local windowStart = os.clock()
	local windowPos = lastPos

	while self:_alive(run) do
		local now = os.clock()
		local pos: Vector3 = self._root.Position
		local step = (pos - lastPos).Magnitude
		if step < MAX_FRAME_STEP then
			self._stats.distanceWalked += step
		end
		lastPos = pos

		if now - run.startedAt > cfg.MoveTimeout then
			self:_fail(run, "Timeout")
			return
		end

		if run.noFloorAt and flat(pos - run.noFloorAt).Magnitude > cfg.ProbeAhead * 2 then
			run.noFloorAt = nil
		end

		local trigger: string? = run.repathReason
		if not trigger then
			local waypoints = run.waypoints
			local wp = waypoints[run.wpIndex]
			local isLast = run.wpIndex == #waypoints
			local reach = if isLast then cfg.ArriveRadius else cfg.ReachRadius
			if flat(wp.Position - pos).Magnitude <= reach then
				if isLast and math.abs(pos.Y - wp.Position.Y) <= cfg.AgentHeight + 1 then
					-- no halt: the Humanoid finishes its last MoveTo onto the final waypoint
					self._run = nil
					self.Arrived:Fire(run.target)
					return
				elseif not isLast then
					run.wpIndex += 1
					wp = waypoints[run.wpIndex]
				end
			end
			if run.issuedIndex ~= run.wpIndex or now - run.lastIssue > cfg.MoveToRefresh then
				self._humanoid:MoveTo(wp.Position)
				run.issuedIndex = run.wpIndex
				run.lastIssue = now
			end
			if run.probeFrame % cfg.ProbeEvery == 0 and not self:_floorAhead(run, pos) then
				trigger = "nofloor"
			end
			run.probeFrame += 1
		end

		if not trigger and now - windowStart >= cfg.StuckWindow then
			if (pos - windowPos).Magnitude < cfg.StuckDist then
				trigger = "stuck"
			else
				run.stuckStreak = 0
			end
			windowStart = now
			windowPos = pos
		end

		if trigger then
			self:_halt()
			if trigger == "nofloor" then
				self._stats.noFloorStops += 1
				if run.noFloorAt then
					self:_fail(run, "NoFloor")
					return
				end
				run.noFloorAt = pos
			elseif trigger == "stuck" then
				self._stats.stuckEvents += 1
				run.stuckStreak += 1
				if run.stuckStreak >= STUCK_LIMIT then
					self:_fail(run, "Stuck")
					return
				end
			end
			if not self:_compute(run) then
				return
			end
			lastPos = self._root.Position
			windowStart = os.clock()
			windowPos = lastPos
		end

		RunService.Heartbeat:Wait()
	end
end

return Mover
