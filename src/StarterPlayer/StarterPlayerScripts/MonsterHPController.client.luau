--!strict
-- MonsterHPController: over-head HP bar for every model tagged "Monster" (MONSTER-M2c, Rin mock 14 Dec 2026).
-- Fixed pixel size, bar only. Shown while the local player is inside the monster's aggro range OR HP < MaxHP.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local MONSTER_TAG = "Monster"
local BIG_NAME = "มอนตัวใหญ่"

type SizeSet = { bigW: number, bigH: number, smallW: number, smallH: number, stroke: number, corner: number }
local SIZE_PC: SizeSet = { bigW = 120, bigH = 14, smallW = 84, smallH = 11, stroke = 2, corner = 4 }
local SIZE_MID: SizeSet = { bigW = 84, bigH = 10, smallW = 58, smallH = 8, stroke = 1, corner = 3 }
local SIZE_SMALL: SizeSet = { bigW = 72, bigH = 10, smallW = 52, smallH = 8, stroke = 1, corner = 3 }
local VIEWPORT_Y_PC = 900
local VIEWPORT_Y_MID = 380

local HEAD_GAP_STUDS = 1.0
local MAX_DISTANCE = 60
local FALLBACK_AGGRO_BIG = 30
local FALLBACK_AGGRO_SMALL = 25

local COLOR_BACK = Color3.fromHex("3A1C22")
local COLOR_STROKE = Color3.fromHex("000000")
local COLOR_HIGH = Color3.fromHex("78DC96")
local COLOR_MID = Color3.fromHex("FFD75A")
local COLOR_LOW = Color3.fromHex("FF6B6B")
local HIGH_ABOVE = 0.5
local LOW_AT_OR_BELOW = 0.2

local TICKS = { 0.25, 0.5, 0.75 }
local TICK_TRANSPARENCY = 0.6
local CHIP_COLOR = Color3.fromHex("FFFFFF")
local CHIP_TRANSPARENCY = 0.35
local CHIP_SECONDS = 0.4

local FADE_IN_SECONDS = 0.25
local FADE_OUT_SECONDS = 0.5

type Bar = {
	model: Model,
	big: boolean,
	aggro: number,
	gui: BillboardGui,
	back: Frame,
	fill: Frame,
	chip: Frame,
	ticks: { Frame },
	stroke: UIStroke,
	corners: { UICorner },
	conns: { RBXScriptConnection },
	alpha: number,
	frac: number,
	chipStart: number,
	chipFrom: number,
	chipTo: number,
	chipT: number,
}

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui
local bars: { [Model]: Bar } = {}

local monsterCfg: { [string]: any } = {}
do
	local ok, cfg = pcall(function()
		return require(ReplicatedStorage:WaitForChild("Modules"):WaitForChild("Config") :: ModuleScript) :: any
	end)
	if ok and type(cfg) == "table" and type(cfg.Monsters) == "table" then
		monsterCfg = cfg.Monsters
	end
end

local function aggroFor(name: string, big: boolean): number
	local entry = monsterCfg[name]
	if type(entry) == "table" and type(entry.AggroRange) == "number" then
		return entry.AggroRange
	end
	return if big then FALLBACK_AGGRO_BIG else FALLBACK_AGGRO_SMALL
end

local function currentSizeSet(): SizeSet
	local camera = workspace.CurrentCamera
	local y = if camera then camera.ViewportSize.Y else VIEWPORT_Y_PC
	if y >= VIEWPORT_Y_PC then
		return SIZE_PC
	elseif y >= VIEWPORT_Y_MID then
		return SIZE_MID
	end
	return SIZE_SMALL
end

local function applySize(bar: Bar, set: SizeSet)
	local w = if bar.big then set.bigW else set.smallW
	local h = if bar.big then set.bigH else set.smallH
	bar.gui.Size = UDim2.fromOffset(w, h)
	bar.stroke.Thickness = set.stroke
	for _, c in bar.corners do
		c.CornerRadius = UDim.new(0, set.corner)
	end
end

local function fillColor(frac: number): Color3
	if frac > HIGH_ABOVE then
		return COLOR_HIGH
	elseif frac > LOW_AT_OR_BELOW then
		return COLOR_MID
	end
	return COLOR_LOW
end

local function readFrac(model: Model): number
	local hp = model:GetAttribute("HP")
	local maxHp = model:GetAttribute("MaxHP")
	if type(hp) ~= "number" or type(maxHp) ~= "number" or maxHp <= 0 then
		return 1
	end
	return math.clamp(hp / maxHp, 0, 1)
end

local function placeAbove(bar: Bar)
	local primary = bar.model.PrimaryPart
	bar.gui.Adornee = primary
	if not primary then
		return
	end
	local cf, size = bar.model:GetBoundingBox()
	local top = cf.Position.Y + size.Y / 2
	bar.gui.StudsOffsetWorldSpace = Vector3.new(0, top - primary.Position.Y + HEAD_GAP_STUDS, 0)
end

local function applyAlpha(bar: Bar)
	local a = bar.alpha
	local hidden = 1 - a
	bar.gui.Enabled = a > 0
	bar.back.BackgroundTransparency = hidden
	bar.fill.BackgroundTransparency = hidden
	bar.stroke.Transparency = hidden
	bar.chip.BackgroundTransparency = 1 - a * (1 - CHIP_TRANSPARENCY)
	for _, t in bar.ticks do
		t.BackgroundTransparency = 1 - a * (1 - TICK_TRANSPARENCY)
	end
end

local function applyFill(bar: Bar)
	bar.fill.Size = UDim2.fromScale(bar.frac, 1)
	bar.fill.BackgroundColor3 = fillColor(bar.frac)
	bar.fill.Visible = bar.frac > 0
	local width = bar.chipFrom - bar.chipTo
	bar.chip.Visible = width > 0
	bar.chip.Position = UDim2.fromScale(bar.chipTo, 0)
	bar.chip.Size = UDim2.fromScale(math.max(width, 0), 1)
end

local function onHpChanged(bar: Bar)
	local newFrac = readFrac(bar.model)
	if newFrac < bar.frac then
		bar.chipStart = math.max(bar.chipFrom, bar.frac)
		bar.chipFrom = bar.chipStart
		bar.chipT = 0
	else
		bar.chipStart = newFrac
		bar.chipFrom = newFrac
	end
	bar.chipTo = newFrac
	bar.frac = newFrac
	applyFill(bar)
end

local function newFrame(name: string, parent: Instance, color: Color3, z: number): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.BorderSizePixel = 0
	f.BackgroundColor3 = color
	f.ZIndex = z
	f.Parent = parent
	return f
end

local function removeBar(model: Model)
	local bar = bars[model]
	if not bar then
		return
	end
	bars[model] = nil
	for _, c in bar.conns do
		c:Disconnect()
	end
	bar.gui:Destroy()
end

local function addBar(inst: Instance)
	if not inst:IsA("Model") then
		return
	end
	local model = inst :: Model
	if bars[model] then
		return
	end
	local big = model.Name == BIG_NAME

	local gui = Instance.new("BillboardGui")
	gui.Name = "MonsterHP"
	gui.ResetOnSpawn = false
	gui.AlwaysOnTop = false
	gui.LightInfluence = 0
	gui.MaxDistance = MAX_DISTANCE
	gui.SizeOffset = Vector2.new(0, 0.5)
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Enabled = false

	local back = newFrame("Back", gui, COLOR_BACK, 1)
	back.Size = UDim2.fromScale(1, 1)
	local backCorner = Instance.new("UICorner")
	backCorner.Parent = back
	local stroke = Instance.new("UIStroke")
	stroke.Color = COLOR_STROKE
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = back

	local fill = newFrame("Fill", back, COLOR_HIGH, 2)
	local fillCorner = Instance.new("UICorner")
	fillCorner.Parent = fill

	local chip = newFrame("Chip", back, CHIP_COLOR, 3)
	chip.Visible = false

	local ticks = {}
	for _, x in TICKS do
		local t = newFrame("Tick", back, COLOR_STROKE, 4)
		t.AnchorPoint = Vector2.new(0.5, 0)
		t.Position = UDim2.fromScale(x, 0)
		t.Size = UDim2.new(0, 1, 1, 0)
		table.insert(ticks, t)
	end

	local frac = readFrac(model)
	local bar: Bar = {
		model = model,
		big = big,
		aggro = aggroFor(model.Name, big),
		gui = gui,
		back = back,
		fill = fill,
		chip = chip,
		ticks = ticks,
		stroke = stroke,
		corners = { backCorner, fillCorner },
		conns = {},
		alpha = 0,
		frac = frac,
		chipStart = frac,
		chipFrom = frac,
		chipTo = frac,
		chipT = CHIP_SECONDS,
	}
	bars[model] = bar

	applySize(bar, currentSizeSet())
	applyFill(bar)
	applyAlpha(bar)
	placeAbove(bar)
	gui.Parent = playerGui

	table.insert(bar.conns, model:GetAttributeChangedSignal("HP"):Connect(function()
		onHpChanged(bar)
	end))
	table.insert(bar.conns, model:GetAttributeChangedSignal("MaxHP"):Connect(function()
		onHpChanged(bar)
	end))
	table.insert(bar.conns, model:GetPropertyChangedSignal("PrimaryPart"):Connect(function()
		placeAbove(bar)
	end))
	table.insert(bar.conns, model.Destroying:Connect(function()
		removeBar(model)
	end))
end

local function wantsShow(bar: Bar, rootPos: Vector3?): boolean
	local model = bar.model
	if model:GetAttribute("Dead") == true then
		return false
	end
	if bar.frac < 1 then
		return true
	end
	local primary = model.PrimaryPart
	if rootPos and primary then
		return (primary.Position - rootPos).Magnitude <= bar.aggro
	end
	return false
end

local function step(dt: number)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local rootPos = if root and root:IsA("BasePart") then root.Position else nil
	for _, bar in bars do
		local show = wantsShow(bar, rootPos)
		local before = bar.alpha
		if show then
			if before == 0 then
				placeAbove(bar)
			end
			bar.alpha = math.min(1, before + dt / FADE_IN_SECONDS)
		else
			bar.alpha = math.max(0, before - dt / FADE_OUT_SECONDS)
		end
		if bar.alpha ~= before then
			applyAlpha(bar)
		end
		if bar.chipFrom > bar.chipTo then
			bar.chipT += dt
			local k = math.clamp(bar.chipT / CHIP_SECONDS, 0, 1)
			bar.chipFrom = bar.chipStart + (bar.chipTo - bar.chipStart) * k
			applyFill(bar)
		end
	end
end

local viewportConn: RBXScriptConnection? = nil
local function resizeAll()
	local set = currentSizeSet()
	for _, bar in bars do
		applySize(bar, set)
	end
end
local function watchCamera()
	if viewportConn then
		viewportConn:Disconnect()
		viewportConn = nil
	end
	local camera = workspace.CurrentCamera
	if camera then
		viewportConn = camera:GetPropertyChangedSignal("ViewportSize"):Connect(resizeAll)
	end
	resizeAll()
end

workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(watchCamera)
watchCamera()

CollectionService:GetInstanceAddedSignal(MONSTER_TAG):Connect(addBar)
CollectionService:GetInstanceRemovedSignal(MONSTER_TAG):Connect(function(inst: Instance)
	if inst:IsA("Model") then
		removeBar(inst :: Model)
	end
end)
for _, inst in CollectionService:GetTagged(MONSTER_TAG) do
	addBar(inst)
end

RunService.Heartbeat:Connect(step)
