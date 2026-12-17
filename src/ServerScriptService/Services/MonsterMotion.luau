--!strict
-- MonsterMotion (MONSTER-M2d/M2e, 14 Dec 2026): server-side motion and attack for the monsters in Workspace.Monster.
-- Design: MONSTER_M1_DESIGN_souta.md §3. Parts stay Anchored; the server writes the pose with Model:PivotTo.
-- States: Idle (bob at home) -> Chase (living player inside AggroRange) -> Return (target lost, past LeashRange
-- or stuck; HP back to MaxHP on arrival).
-- M2e attack (design §4): Chase -> WindUp (stand, facing locked, lean + arm raise, plate flashes red) -> Strike
-- (server re-check, Humanoid:TakeDamage, render-only lunge) -> Cooldown (may chase) -> Chase. The model attribute
-- "State" mirrors the state and is written only on a change.
-- Sleep: a monster idle at home with no player inside WakeRange gets no pose writes, and the Heartbeat
-- connection exists only while at least one monster is awake.
-- A10 fix: a footprint blockcast stops the monster at solid parts; ground may rise at most StepLimit per step.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local PLATE_NAME = "ระยะโจมตี"
local PLAY_ZONE = "พื้นที่เล่น"
local THINK_AWAKE = 0.1       -- AI tick while any monster is awake (10 Hz)
local THINK_ASLEEP = 0.5      -- wake check while every monster sleeps
local HOME_EPS = 0.5          -- studs: "at home"
local DEFAULT_STEP_LIMIT = 0.5   -- studs of ground rise accepted in one step (Config StepLimit)
local DEFAULT_STUCK_RETURN = 5   -- seconds blocked on the way home before snapping home (Config StuckReturnSec)
local CAST_DEPTH = 0.2           -- thickness of the footprint box swept along the move direction
local PLOT_MARGIN = 10        -- studs kept clear of every plot box (CEO item 4: leash before plots)
local RAY_DOWN = 60
local FRONT_DOT = 0.3            -- wind-up starts only when the target is in front
local STRIKE_GRACE = 1           -- studs past AttackRange still hit at strike time
local STRIKE_TIME = 0.25         -- lunge out and back
local LUNGE_OUT = 0.1            -- seconds of the forward part of the lunge
local LUNGE_MAX = 2              -- studs, render offset only
local LUNGE_MIN = 0.2            -- shorter than this: no lunge
local LUNGE_CLEAR = 1            -- studs kept between the body front and the target
local POSE_IN = 0.15             -- seconds to reach the full wind-up pose
local LEAN_BACK = math.rad(12)
local ARM_RAISE = math.rad(50)
local FLASH_COLOR = Color3.fromRGB(255, 40, 40)
local FLASH_TRANSPARENCY = 0.4
local DEFAULT_SAFE_RADIUS = 270  -- CharacterService fallback when a plot has no marker
local ATTACK_KEYS = { "AttackRange", "Damage", "WindUp", "Cooldown" }

export type MotionCfg = {
	MoveSpeed: number, AggroRange: number, LeashRange: number, WakeRange: number,
	StopDistance: number, TurnRate: number, BobHeight: number, BobPeriod: number,
	MaxStepDown: number, StepLimit: number?, StuckReturnSec: number?,
	AttackRange: number, Damage: number, WindUp: number, Cooldown: number,
}
type State = "Idle" | "Chase" | "WindUp" | "Strike" | "Cooldown" | "Return"
type Mob = {
	model: Model, cfg: MotionCfg, home: CFrame, homeRot: CFrame, homeGround: number,
	frontYaw: number, hover: number, radius: number, bodyTop: number, phase: number,
	stepLimit: number, stuckReturn: number,
	pos: Vector3, groundY: number, yaw: number,
	state: State, target: BasePart?, awake: boolean, blockedFor: number,
	attack: boolean, stateAt: number, phaseEnd: number, lastStrike: number, lunge: number,
	plate: BasePart?, plateColor: Color3, arm: BasePart?, armRest: CFrame, armBase: Vector3, armPosed: boolean,
}
type PlotBox = { c: Vector3, hx: number, hz: number }

local REQUIRED = { "MoveSpeed", "AggroRange", "LeashRange", "WakeRange", "StopDistance",
	"TurnRate", "BobHeight", "BobPeriod", "MaxStepDown" }

local MonsterMotion = {}

local mobs: { [Model]: Mob } = {}
local plotBoxes: { PlotBox } = {}
local monsterFolder: Instance? = nil
local hbConn: RBXScriptConnection? = nil
local started = false
local safeRadius = DEFAULT_SAFE_RADIUS

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.RespectCanCollide = true

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

-- Yaw of a flat direction, matching CFrame.Angles(0, a, 0).LookVector = (-sin a, 0, -cos a).
local function yawOf(v: Vector3): number
	return math.atan2(-v.X, -v.Z)
end

local function wrapAngle(a: number): number
	return (a + math.pi) % (2 * math.pi) - math.pi
end

-- Rays ignore every monster and every player character.
local function refreshFilter()
	local list: { Instance } = {}
	if monsterFolder then table.insert(list, monsterFolder) end
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Character then table.insert(list, p.Character) end
	end
	rayParams.FilterDescendantsInstances = list
end

local function groundAt(x: number, z: number, fromY: number): number?
	local hit = workspace:Raycast(Vector3.new(x, fromY, z), Vector3.new(0, -RAY_DOWN, 0), rayParams)
	return if hit then hit.Position.Y else nil
end

local function inPlot(p: Vector3): boolean
	for _, b in ipairs(plotBoxes) do
		if math.abs(p.X - b.c.X) <= b.hx + PLOT_MARGIN and math.abs(p.Z - b.c.Z) <= b.hz + PLOT_MARGIN then
			return true
		end
	end
	return false
end

local function worldPos(mob: Mob): Vector3
	return Vector3.new(mob.pos.X, mob.groundY + mob.hover, mob.pos.Z)
end

-- Root parts of living player characters, rebuilt every think tick.
local function livingRoots(): { BasePart }
	local roots: { BasePart } = {}
	for _, p in ipairs(Players:GetPlayers()) do
		local char = p.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		if hum and hum.Health > 0 and hrp and hrp:IsA("BasePart") then
			table.insert(roots, hrp)
		end
	end
	return roots
end

local function targetValid(mob: Mob, hrp: BasePart): boolean
	local char = hrp.Parent
	if not char or not hrp:IsDescendantOf(workspace) then return false end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then return false end
	if not Players:GetPlayerFromCharacter(char) then return false end
	if flat(hrp.Position - mob.home.Position).Magnitude > mob.cfg.LeashRange then return false end
	return not inPlot(hrp.Position)
end

local function pickTarget(mob: Mob, roots: { BasePart }): BasePart?
	local from = worldPos(mob)
	local best: BasePart?, bestD = nil, mob.cfg.AggroRange
	for _, hrp in ipairs(roots) do
		local d = (hrp.Position - from).Magnitude
		if d <= bestD and targetValid(mob, hrp) then
			best, bestD = hrp, d
		end
	end
	return best
end

local function setState(mob: Mob, s: State)
	if mob.state == s then return end
	mob.state = s
	mob.stateAt = os.clock()
	mob.model:SetAttribute("State", s)
end

local function setPlate(mob: Mob, on: boolean)
	local plate = mob.plate
	if not plate then return end
	plate.Color = if on then FLASH_COLOR else mob.plateColor
	plate.Transparency = if on then FLASH_TRANSPARENCY else 1
end

-- World front of the monster (its plate side) at the current yaw.
local function frontDir(mob: Mob): Vector3
	local a = mob.yaw + mob.frontYaw
	return Vector3.new(-math.sin(a), 0, -math.cos(a))
end

-- Same rule as CharacterService inOwnSafeZone (fall damage): inside the player's own plot marker box,
-- or within SafeZoneRadius of the plot Base when the plot has no marker.
local function inOwnSafeZone(plr: Player, pos: Vector3): boolean
	local plots = workspace:FindFirstChild("Plots")
	if not plots then return false end
	for _, p in ipairs(plots:GetChildren()) do
		if p:GetAttribute("OwnerId") == plr.UserId then
			local zone = workspace:FindFirstChild(PLAY_ZONE)
			local idx = string.match(p.Name, "%d+")
			local marker = if zone and idx then zone:FindFirstChild("Plot" .. idx) else nil
			if marker and marker:IsA("BasePart") then
				return math.abs(pos.X - marker.Position.X) <= marker.Size.X / 2
					and math.abs(pos.Z - marker.Position.Z) <= marker.Size.Z / 2
			end
			local base = p:FindFirstChild("Base")
			if not base or not base:IsA("BasePart") then return false end
			local dx, dz = pos.X - base.Position.X, pos.Z - base.Position.Z
			return dx * dx + dz * dz <= safeRadius * safeRadius
		end
	end
	return false
end

-- Ends a wind-up or strike at once: plate invisible, no lunge (the pose follows the state in render).
local function cancelAttack(mob: Mob)
	setPlate(mob, false)
	mob.lunge = 0
end

local function arriveHome(mob: Mob)
	mob.pos = flat(mob.home.Position)
	mob.groundY = mob.homeGround
	setState(mob, "Idle")
	mob.target = nil
	mob.blockedFor = 0
	if mob.model:GetAttribute("Dead") ~= true then
		local maxHp = mob.model:GetAttribute("MaxHP")
		if type(maxHp) == "number" then mob.model:SetAttribute("HP", maxHp) end
	end
end

-- 10 Hz decision: target choice, leash, sleep.
local function think(mob: Mob, roots: { BasePart })
	if mob.model:GetAttribute("Dead") == true then
		mob.awake = false
		return
	end
	if mob.state ~= "Idle" and mob.state ~= "Return" then
		local t = mob.target
		local leashed = flat(mob.pos - mob.home.Position).Magnitude > mob.cfg.LeashRange
		if not t or not targetValid(mob, t) or leashed then
			cancelAttack(mob)
			setState(mob, "Return")
			mob.target = nil
			mob.blockedFor = 0
		end
	elseif mob.state == "Idle" then
		local t = pickTarget(mob, roots)
		if t then
			setState(mob, "Chase")
			mob.target = t
			mob.blockedFor = 0
		end
	end
	local here = flat(mob.pos)
	local near = false
	for _, hrp in ipairs(roots) do
		if flat(hrp.Position - here).Magnitude <= mob.cfg.WakeRange then
			near = true
			break
		end
	end
	local atHome = flat(mob.home.Position - here).Magnitude <= HOME_EPS
	mob.awake = near or mob.state ~= "Idle" or not atHome
end

-- One step along dir. Blocked by: a CanCollide part in the footprint box swept over the step plus the body
-- radius (the box starts StepLimit above the current ground, so walkable ground never counts), a plot box,
-- no floor, a ground rise > StepLimit or a drop > MaxStepDown. Returns the flat hit normal for sliding.
local function tryDir(mob: Mob, dir: Vector3, dist: number): (boolean, Vector3?)
	local lo = mob.stepLimit + 0.05
	local hi = math.max(lo + 0.5, mob.bodyTop)
	local centre = Vector3.new(mob.pos.X, mob.groundY + (lo + hi) / 2, mob.pos.Z)
	local box = Vector3.new(mob.radius * 2, hi - lo, CAST_DEPTH)
	local hit = workspace:Blockcast(CFrame.lookAt(centre, centre + dir), box, dir * (dist + mob.radius), rayParams)
	if hit then return false, flat(hit.Normal) end
	local nxt = mob.pos + dir * dist
	if inPlot(nxt) then return false, nil end
	local g = groundAt(nxt.X, nxt.Z, mob.groundY + hi)
	if not g or g - mob.groundY > mob.stepLimit or mob.groundY - g > mob.cfg.MaxStepDown then
		return false, nil
	end
	mob.pos = flat(nxt)
	mob.groundY = g
	return true, nil
end

-- Straight first; on an obstacle, try only the sideways part of the move (slide along it). Still blocked:
-- stand still (the caller keeps turning toward the goal).
local function tryMove(mob: Mob, dir: Vector3, dist: number): boolean
	local ok, normal = tryDir(mob, dir, dist)
	if ok then return true end
	if normal and normal.Magnitude > 1e-3 then
		normal = normal.Unit
		local slide = flat(dir - normal * dir:Dot(normal))
		if slide.Magnitude > 0.2 then
			return (tryDir(mob, slide.Unit, dist * slide.Magnitude))
		end
	end
	return false
end

-- Lunge length for this strike: up to LUNGE_MAX along the front, cut short where a footprint box (from just
-- above the ground to the body top) would meet a solid part, and kept LUNGE_CLEAR from the target.
local function lungeLength(mob: Mob): number
	local dir = frontDir(mob)
	local lo, hi = 0.05, math.max(0.55, mob.bodyTop)
	local centre = Vector3.new(mob.pos.X, mob.groundY + (lo + hi) / 2, mob.pos.Z)
	local box = Vector3.new(mob.radius * 2, hi - lo, CAST_DEPTH)
	local hit = workspace:Blockcast(CFrame.lookAt(centre, centre + dir), box, dir * (LUNGE_MAX + mob.radius), rayParams)
	local len = LUNGE_MAX
	if hit then len = math.min(len, hit.Distance - mob.radius - CAST_DEPTH) end
	local t = mob.target
	if t then len = math.min(len, flat(t.Position - mob.pos).Magnitude - mob.radius - LUNGE_CLEAR) end
	return if len >= LUNGE_MIN then len else 0
end

-- Server re-check at strike time; returns the Humanoid to hit, or nil (no damage).
local function strikeVictim(mob: Mob, now: number): Humanoid?
	local model, cfg = mob.model, mob.cfg
	local hp = model:GetAttribute("HP")
	if model:GetAttribute("Dead") == true or type(hp) ~= "number" or hp <= 0 then return nil end
	if now - mob.lastStrike < cfg.Cooldown then return nil end
	local t = mob.target
	if not t or not t:IsDescendantOf(workspace) then return nil end
	local char = t.Parent
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local plr = char and Players:GetPlayerFromCharacter(char)
	if not hum or hum.Health <= 0 or not plr then return nil end
	if inOwnSafeZone(plr, t.Position) then return nil end
	if (t.Position - worldPos(mob)).Magnitude > cfg.AttackRange + STRIKE_GRACE then return nil end
	return hum
end

local function strike(mob: Mob, now: number)
	setPlate(mob, false)
	local victim = strikeVictim(mob, now)
	mob.lastStrike = now
	mob.lunge = lungeLength(mob)
	setState(mob, "Strike")
	mob.phaseEnd = now + STRIKE_TIME
	if victim then victim:TakeDamage(mob.cfg.Damage) end
end

local function canWindUp(mob: Mob, now: number): boolean
	local t = mob.target
	if not mob.attack or not t or now - mob.lastStrike < mob.cfg.Cooldown then return false end
	if (t.Position - worldPos(mob)).Magnitude > mob.cfg.AttackRange then return false end
	local to = flat(t.Position - mob.pos)
	return to.Magnitude < 1e-3 or frontDir(mob):Dot(to.Unit) > FRONT_DOT
end

-- WindUp -> Strike -> Cooldown -> Chase on the server clock; Chase starts a wind-up when the target is in reach.
local function attackStep(mob: Mob, now: number)
	if mob.state == "WindUp" and now >= mob.phaseEnd then
		strike(mob, now)
	elseif mob.state == "Strike" and now >= mob.phaseEnd then
		mob.lunge = 0
		setState(mob, "Cooldown")
	elseif mob.state == "Cooldown" and now - mob.lastStrike >= mob.cfg.Cooldown then
		setState(mob, "Chase")
	end
	if mob.state == "Chase" and canWindUp(mob, now) then
		setState(mob, "WindUp")
		mob.phaseEnd = now + mob.cfg.WindUp
		setPlate(mob, true)
	end
end

-- Pose for the attack states: lean back and arm raise (radians), lunge (studs, render offset only).
local function attackPose(mob: Mob, now: number): (number, number, number)
	local t = now - mob.stateAt
	if mob.state == "WindUp" then
		local k = math.clamp(t / POSE_IN, 0, 1)
		return LEAN_BACK * k, ARM_RAISE * k, 0
	elseif mob.state == "Strike" then
		local out = math.clamp(t / LUNGE_OUT, 0, 1)
		local back = math.clamp((t - LUNGE_OUT) / (STRIKE_TIME - LUNGE_OUT), 0, 1)
		return LEAN_BACK * (1 - out), ARM_RAISE * (1 - out), mob.lunge * (out - back)
	end
	return 0, 0, 0
end

local function render(mob: Mob, now: number)
	local cfg = mob.cfg
	local bob = cfg.BobHeight * math.sin((now + mob.phase) * 2 * math.pi / cfg.BobPeriod)
	local p = Vector3.new(mob.pos.X, mob.groundY + mob.hover + bob, mob.pos.Z)
	local rot = CFrame.Angles(0, mob.yaw, 0) * mob.homeRot
	local lean, raise, lunge = attackPose(mob, now)
	local front = frontDir(mob)
	local right = front:Cross(Vector3.yAxis)
	if lunge > 0 then p += front * lunge end
	if lean ~= 0 then rot = CFrame.fromAxisAngle(right, lean) * rot end
	local pivot = CFrame.new(p) * rot
	mob.model:PivotTo(pivot)
	local arm = mob.arm
	if arm and (raise ~= 0 or mob.armPosed) then
		local armCF = pivot * mob.armRest
		if raise ~= 0 then
			local base = armCF * mob.armBase
			armCF = CFrame.new(base) * CFrame.fromAxisAngle(right, raise) * CFrame.new(-base) * armCF
		end
		arm.CFrame = armCF
		mob.armPosed = raise ~= 0
	end
end

-- Per-frame motion for one awake monster.
local function step(mob: Mob, dt: number, now: number)
	local cfg = mob.cfg
	attackStep(mob, now)
	local goal: Vector3? = nil
	local stopAt = 0
	local t = mob.target
	if (mob.state == "Chase" or mob.state == "Cooldown") and t then
		goal, stopAt = t.Position, cfg.StopDistance
	elseif mob.state == "Return" then
		goal = mob.home.Position
	end
	local wantYaw = if mob.state == "Idle" then 0 else mob.yaw
	if goal then
		local to = flat(goal - mob.pos)
		local dist = to.Magnitude
		if dist > 1e-3 then
			local dir = to / dist
			wantYaw = wrapAngle(yawOf(dir) - mob.frontYaw)
			local move = math.min(cfg.MoveSpeed * dt, math.max(0, dist - stopAt))
			if move > 1e-3 then
				if tryMove(mob, dir, move) then
					mob.blockedFor = 0
				else
					mob.blockedFor += dt
				end
			end
		end
		if mob.state == "Return" then
			if flat(mob.home.Position - mob.pos).Magnitude <= HOME_EPS or mob.blockedFor >= mob.stuckReturn then
				arriveHome(mob)
			end
		end
	end
	local diff = wrapAngle(wantYaw - mob.yaw)
	local maxTurn = math.rad(cfg.TurnRate) * dt
	mob.yaw = wrapAngle(mob.yaw + math.clamp(diff, -maxTurn, maxTurn))
	render(mob, now)
end

local function onHeartbeat(dt: number)
	local now = os.clock()
	for _, mob in pairs(mobs) do
		if mob.awake and mob.model:GetAttribute("Dead") ~= true then
			step(mob, dt, now)
		end
	end
end

local function thinkLoop()
	while true do
		refreshFilter()
		local roots = livingRoots()
		local anyAwake = false
		for model, mob in pairs(mobs) do
			if model.Parent == nil then
				mobs[model] = nil
			else
				think(mob, roots)
				if mob.awake then anyAwake = true end
			end
		end
		if anyAwake and not hbConn then
			hbConn = RunService.Heartbeat:Connect(onHeartbeat)
		elseif not anyAwake and hbConn then
			hbConn:Disconnect()
			hbConn = nil
		end
		task.wait(if anyAwake then THINK_AWAKE else THINK_ASLEEP)
	end
end

-- Call once from MonsterService.Init, before the monsters are set up. safeZoneRadius = Config.SafeZoneRadius.
function MonsterMotion.Start(folder: Instance, safeZoneRadius: number?)
	if started then return end
	started = true
	monsterFolder = folder
	if type(safeZoneRadius) == "number" then safeRadius = safeZoneRadius end
	local zone = workspace:FindFirstChild(PLAY_ZONE)
	if zone then
		for _, d in ipairs(zone:GetChildren()) do
			if d:IsA("BasePart") and string.match(d.Name, "^Plot%d+$") then
				table.insert(plotBoxes, { c = d.Position, hx = d.Size.X / 2, hz = d.Size.Z / 2 })
			end
		end
	end
	if #plotBoxes == 0 then
		warn("[MonsterMotion] no plot markers found, plot guard is off")
	end
	task.spawn(thinkLoop)
end

-- model must already stand at home with PrimaryPart set (Init: Edit position, respawn: PivotTo(home) first).
function MonsterMotion.Attach(model: Model, cfgAny: any, home: CFrame)
	for _, key in ipairs(REQUIRED) do
		if type(cfgAny[key]) ~= "number" then
			warn(("[MonsterMotion] Config.Monsters.%s.%s missing, %s stays still"):format(model.Name, key, model.Name))
			return
		end
	end
	local cfg = cfgAny :: MotionCfg
	local primary = model.PrimaryPart
	if not primary then
		warn(("[MonsterMotion] %s has no PrimaryPart, stays still"):format(model:GetFullName()))
		return
	end
	-- PrimaryPart is set now, so PivotTo moves the body CFrame, not the Edit WorldPivot: drive that pose.
	home = model:GetPivot()
	local front = Vector3.zero
	local plate = model:FindFirstChild(PLATE_NAME, true)
	if plate and plate:IsA("BasePart") then
		front = flat(plate.Position - primary.Position)
	end
	if front.Magnitude < 1e-3 then
		front = flat(home.LookVector)
	end
	refreshFilter()
	local ground = groundAt(home.Position.X, home.Position.Z, home.Position.Y + 2)
	local homeGround = if ground then ground else home.Position.Y
	local hover = home.Position.Y - homeGround
	local stepLimit = if type(cfgAny.StepLimit) == "number" then cfgAny.StepLimit else DEFAULT_STEP_LIMIT
	local stuckReturn = if type(cfgAny.StuckReturnSec) == "number" then cfgAny.StuckReturnSec else DEFAULT_STUCK_RETURN
	local attack = true
	for _, key in ipairs(ATTACK_KEYS) do
		if type(cfgAny[key]) ~= "number" then
			warn(("[MonsterMotion] Config.Monsters.%s.%s missing, %s does not attack"):format(model.Name, key, model.Name))
			attack = false
		end
	end
	local platePart = if plate and plate:IsA("BasePart") then plate else nil
	-- The arm: the largest other part (the small Union), posed about its lower end.
	local arm: BasePart? = nil
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") and d ~= primary and d ~= platePart then
			if not arm or d.Size.Magnitude > arm.Size.Magnitude then arm = d end
		end
	end
	mobs[model] = {
		model = model, cfg = cfg, home = home, homeRot = home - home.Position, homeGround = homeGround,
		frontYaw = yawOf(front.Unit), hover = hover,
		radius = math.max(primary.Size.X, primary.Size.Z) / 2, bodyTop = hover + primary.ExtentsSize.Y / 2,
		phase = math.random() * cfg.BobPeriod, stepLimit = stepLimit, stuckReturn = stuckReturn,
		pos = flat(home.Position), groundY = homeGround, yaw = 0,
		state = "Idle", target = nil, awake = false, blockedFor = 0,
		attack = attack, stateAt = 0, phaseEnd = 0, lastStrike = -math.huge, lunge = 0,
		plate = platePart, plateColor = if platePart then platePart.Color else FLASH_COLOR,
		arm = arm, armRest = if arm then home:ToObjectSpace(arm.CFrame) else CFrame.identity,
		armBase = if arm then Vector3.new(0, -arm.Size.Y / 2, 0) else Vector3.zero, armPosed = false,
	}
	model:SetAttribute("State", "Idle")
end

-- Death or removal: drop the monster; an attack in progress ends with the plate invisible and the arm at rest.
function MonsterMotion.Detach(model: Model)
	local mob = mobs[model]
	mobs[model] = nil
	if not mob then return end
	cancelAttack(mob)
	local arm = mob.arm
	if arm and mob.armPosed then
		arm.CFrame = model:GetPivot() * mob.armRest
	end
end

return MonsterMotion
