--!strict
-- MonsterService (MONSTER-M2b, 14 Dec 2026): runtime setup, death, graveyard and respawn for the models in Workspace.Monster.
-- Motion and attack live in MonsterMotion (M2d, M2e). Design: MONSTER_M1_DESIGN_souta.md §3 and §6.
-- HP lives in attributes (HP / MaxHP / Dead). DamageService.Hit lowers HP and calls our death hook once at 0.
-- The models are never edited in Edit mode: every change below happens at run time on the live copy.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local TweenService = game:GetService("TweenService")

local Config = require(RS.Modules.Config)
local DamageService = require(script.Parent.DamageService)
local MonsterMotion = require(script.Parent.MonsterMotion)

local MONSTER_TAG = "Monster"
local PLATE_NAME = "ระยะโจมตี"
local FADE_TIME = 0.4

type MonsterCfg = { HP: number, Respawn: number, Corpse: number? }
type Entry = { name: string, cfg: MonsterCfg, template: Model, home: CFrame, live: Model? }

local MonsterService = {}

local entries: { [Model]: Entry } = {}                   -- live model -> its entry (only our monsters)
local conns: { [Model]: { RBXScriptConnection } } = {}   -- per-instance connections, dropped on destroy
local monsterFolder: Instance? = nil
local graveyard: Folder? = nil
local started = false

local function getFolder(name: string): Folder
	local found = ServerStorage:FindFirstChild(name)
	if found and found:IsA("Folder") then return found end
	local folder = Instance.new("Folder")
	folder.Name = name
	folder.Parent = ServerStorage
	return folder
end

local function cleanup(model: Model)
	local list = conns[model]
	if list then
		for _, c in ipairs(list) do c:Disconnect() end
		conns[model] = nil
	end
	MonsterMotion.Detach(model)
	entries[model] = nil
end

-- The body Union: the largest part by volume (the attack plate never counts).
local function largestPart(model: Model): BasePart?
	local best: BasePart?, bestV = nil, -1
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") and d.Name ~= PLATE_NAME then
			local v = d.Size.X * d.Size.Y * d.Size.Z
			if v > bestV then best, bestV = d, v end
		end
	end
	return best
end

-- Runtime setup on a live model: PrimaryPart, invisible no-collide plate, tags, full HP.
local function setup(model: Model, entry: Entry)
	local body = largestPart(model)
	if body then model.PrimaryPart = body end
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") and d.Name == PLATE_NAME then
			d.CanCollide = false
			d.CanQuery = false
			d.Transparency = 1
		end
	end
	model:SetAttribute("HP", entry.cfg.HP)
	model:SetAttribute("MaxHP", entry.cfg.HP)
	model:SetAttribute("Dead", false)
	CollectionService:AddTag(model, Config.PunchTargetTag)
	CollectionService:AddTag(model, MONSTER_TAG)
	entries[model] = entry
	entry.live = model
	conns[model] = {
		model.Destroying:Connect(function() cleanup(model) end),
	}
	MonsterMotion.Attach(model, entry.cfg, entry.home)
end

-- One respawn per death: only the death of the current live copy brings a new one back.
local function respawn(entry: Entry, dead: Model)
	if entry.live ~= dead then return end
	local folder = monsterFolder
	if not folder or not folder:IsDescendantOf(workspace) then
		warn(("[MonsterService] Workspace.Monster is gone, %s not respawned"):format(entry.name))
		return
	end
	dead:Destroy() -- RESPAWN-TIMES: the old body is gone before the new one appears
	local fresh = entry.template:Clone()
	fresh:PivotTo(entry.home)
	setup(fresh, entry)
	fresh.Parent = folder
end

local function onDeath(model: Model, attacker: Player, _source: string)
	local entry = entries[model]
	if not entry or entry.live ~= model or model:GetAttribute("Dead") == true then return end
	model:SetAttribute("Dead", true)
	MonsterMotion.Detach(model)
	model:SetAttribute("State", "Dead") -- MONSTER-M2f: a death mid wind-up no longer leaves State = WindUp
	if typeof(attacker) == "Instance" and attacker:IsA("Player") and attacker.Parent == Players then
		local kills = attacker:GetAttribute("MonsterKills")
		attacker:SetAttribute("MonsterKills", (if type(kills) == "number" then kills else 0) + 1)
	end
	-- RESPAWN-TIMES (15 Dec 2026): the body stays Config Corpse seconds where it died; the fade plays at the end, inside that time.
	-- Corpse = walk-through and not a hit target: no collide / touch / query (parts are anchored, so it stays put).
	-- The Dead attribute already gates DamageService and the HP bar.
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") then
			d.CanCollide = false
			d.CanTouch = false
			d.CanQuery = false
		end
	end
	local corpse = if type(entry.cfg.Corpse) == "number" then math.max(0, entry.cfg.Corpse :: number) else FADE_TIME
	local info = TweenInfo.new(math.min(FADE_TIME, corpse))
	task.delay(math.max(0, corpse - FADE_TIME), function()
		if model.Parent == nil or model.Parent == graveyard then return end
		for _, d in ipairs(model:GetDescendants()) do
			if d:IsA("BasePart") and d.Name ~= PLATE_NAME then
				TweenService:Create(d, info, { Transparency = 1 }):Play()
			end
		end
	end)
	task.delay(corpse, function()
		if model.Parent ~= nil then model.Parent = graveyard end
	end)
	task.delay(entry.cfg.Respawn, respawn, entry, model)
end

function MonsterService.Init()
	if started then return end
	started = true
	local folder = workspace:FindFirstChild("Monster")
	if not folder then
		warn("[MonsterService] Workspace.Monster not found, no monsters set up")
		return
	end
	monsterFolder = folder
	MonsterMotion.Start(folder, (Config :: any).SafeZoneRadius)
	graveyard = getFolder("MonsterGraveyard")
	local templates = getFolder("MonsterTemplates")
	local monsters = (Config :: any).Monsters
	for _, child in ipairs(folder:GetChildren()) do
		if child:IsA("Model") then
			local cfg = if type(monsters) == "table" then monsters[child.Name] else nil
			if type(cfg) ~= "table" or type(cfg.HP) ~= "number" or type(cfg.Respawn) ~= "number" then
				warn(("[MonsterService] no Config.Monsters entry for %s, left alone"):format(child:GetFullName()))
			else
				local home = child:GetPivot()
				local template = child:Clone()
				if not template then
					warn(("[MonsterService] %s is not Archivable, left alone"):format(child:GetFullName()))
				else
					template.Parent = templates
					setup(child, { name = child.Name, cfg = cfg :: MonsterCfg, template = template, home = home, live = nil })
				end
			end
		end
	end
	DamageService.SetDeathHook(onDeath)
end

return MonsterService
