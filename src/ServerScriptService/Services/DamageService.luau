--!strict
-- DamageService (MONSTER-M2a, 14 Dec 2026) — the one server path for player melee damage (MONSTER_M1_DESIGN §2).
-- Targets: a Model tagged Config.PunchTargetTag that has either a living Humanoid (TakeDamage)
-- or a number attribute HP > 0 (server-owned HP; MonsterService sets it up in M2b).
-- Player characters never qualify (no PvP). Callers validate range/cooldown/window lock before Hit.
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")

local Config = require(RS.Modules.Config)

local DamageService = {}

type DeathHook = (target: Model, attacker: Player, source: string) -> ()
local deathHook: DeathHook? = nil

local function hpOf(model: Instance): number?
	local hp = model:GetAttribute("HP")
	if type(hp) == "number" and hp == hp then return hp end
	return nil
end

local function isPlayerCharacter(model: Model): boolean
	return Players:GetPlayerFromCharacter(model) ~= nil
end

-- Returns the living Humanoid of a valid target, or nil.
local function livingHumanoid(model: Model): Humanoid?
	local hum = model:FindFirstChildOfClass("Humanoid")
	if hum and hum.Health > 0 then return hum end
	return nil
end

local function hpAlive(model: Model): boolean
	local hp = hpOf(model)
	return hp ~= nil and hp > 0 and model:GetAttribute("Dead") ~= true
end

-- A model the target search can stop at: has a Humanoid, or is tagged and carries an HP attribute.
local function isCandidate(model: Model): boolean
	if model:FindFirstChildOfClass("Humanoid") then return true end
	return hpOf(model) ~= nil and CollectionService:HasTag(model, Config.PunchTargetTag)
end

local function isValidTarget(model: Model): boolean
	if not CollectionService:HasTag(model, Config.PunchTargetTag) or isPlayerCharacter(model) then return false end
	if model:FindFirstChildOfClass("Humanoid") then return livingHumanoid(model) ~= nil end
	return hpAlive(model)
end

-- Nearest valid target within range, in front of hrp (same rules as the TAG-6-FIX4 punch search).
function DamageService.FindTarget(hrp: BasePart, range: number, char: Model?): (Model?, number)
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = if char then { char } else {}
	local best: Model?, bestD = nil, math.huge
	local seen: { [Model]: boolean } = {}
	for _, part in ipairs(workspace:GetPartBoundsInRadius(hrp.Position, range, params)) do
		local model = part:FindFirstAncestorWhichIsA("Model")
		while model and not isCandidate(model) do model = model:FindFirstAncestorWhichIsA("Model") end
		if model and not seen[model] then
			seen[model] = true
			local root = model.PrimaryPart or model:FindFirstChild("HumanoidRootPart") or part
			local off = (root :: BasePart).Position - hrp.Position
			local d = off.Magnitude
			if isValidTarget(model) and d <= range and (d < 1 or hrp.CFrame.LookVector:Dot(off.Unit) > 0) and d < bestD then
				best, bestD = model, d
			end
		end
	end
	return best, bestD
end

-- PLAYER-AOE (CEO, 15 Dec 2026): every valid target within range, full circle around hrp (no "in front" test).
-- Same search, exclude list, root rule and valid-target rule as FindTarget. Each model appears once; nearest first.
function DamageService.FindTargets(hrp: BasePart, range: number, char: Model?): { { model: Model, distance: number } }
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = if char then { char } else {}
	local found: { { model: Model, distance: number } } = {}
	local seen: { [Model]: boolean } = {}
	for _, part in ipairs(workspace:GetPartBoundsInRadius(hrp.Position, range, params)) do
		local model = part:FindFirstAncestorWhichIsA("Model")
		while model and not isCandidate(model) do model = model:FindFirstAncestorWhichIsA("Model") end
		if model and not seen[model] then
			seen[model] = true
			local root = model.PrimaryPart or model:FindFirstChild("HumanoidRootPart") or part
			local d = ((root :: BasePart).Position - hrp.Position).Magnitude
			if isValidTarget(model) and d <= range then
				table.insert(found, { model = model, distance = d })
			end
		end
	end
	table.sort(found, function(a, b) return a.distance < b.distance end)
	return found
end

-- Deal `amount` damage from attacker to target. Returns true when damage was dealt.
function DamageService.Hit(attacker: Player, target: Model, amount: number, source: string): boolean
	if typeof(attacker) ~= "Instance" or not attacker:IsA("Player") then return false end
	if typeof(target) ~= "Instance" or not target:IsA("Model") or not target:IsDescendantOf(workspace) then return false end
	if type(amount) ~= "number" or amount ~= amount or amount <= 0 or amount == math.huge then return false end
	if not isValidTarget(target) then return false end
	local hum = livingHumanoid(target)
	if hum then
		hum:TakeDamage(amount)
		return true
	end
	local hp = hpOf(target) :: number
	local newHp = math.max(0, hp - amount)
	target:SetAttribute("HP", newHp)
	target:SetAttribute("LastHitBy", attacker.UserId)
	if newHp <= 0 and deathHook then
		local hook = deathHook
		task.spawn(function()
			local ok, err = pcall(hook, target, attacker, tostring(source))
			if not ok then warn("[DamageService] death hook error:", err) end
		end)
	end
	return true
end

-- M2b: MonsterService registers its death handler here. One hook; nil clears it.
function DamageService.SetDeathHook(fn: DeathHook?)
	deathHook = fn
end

return DamageService
