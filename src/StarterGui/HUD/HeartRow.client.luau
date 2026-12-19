--!strict
-- TAG-7b HeartRow: 10 red + up to 10 orange hearts above the hotbar (CEO items 19/26/47)
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local Hearts = require(RS:WaitForChild("Modules"):WaitForChild("Hearts"))
local player = Players.LocalPlayer
local gui = script.Parent

local C_EMPTY, C_EMPTY_S = Color3.fromRGB(42,45,58), Color3.fromRGB(139,144,163)
local C_RED, C_OR, C_DARK = Color3.fromRGB(255,92,138), Color3.fromRGB(255,159,90), Color3.fromRGB(17,19,27)

local row = Instance.new("Frame")
row.Name = "HeartRow"; row.AnchorPoint = Vector2.new(0.5,1); row.Position = UDim2.new(0.5,0,1,-80)
row.BackgroundTransparency = 1; row.Parent = gui

local function glyph(parent: Instance, color: Color3, stroke: Color3, z: number): TextLabel
	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1; t.Font = Enum.Font.GothamBold; t.TextScaled = true; t.Text = "♥"
	t.TextColor3 = color; t.TextStrokeColor3 = stroke; t.TextStrokeTransparency = 0; t.ZIndex = z; t.Parent = parent
	return t
end

local cells = {} -- [i] = {cell, empty, redClip, red, orClip, or}
for i = 1, 10 do
	local cell = Instance.new("Frame"); cell.Name = "H"..i; cell.BackgroundTransparency = 1; cell.Parent = row
	local e = glyph(cell, C_EMPTY, C_EMPTY_S, 1); e.Name = "Empty"
	local rc = Instance.new("Frame"); rc.Name = "RedClip"; rc.BackgroundTransparency = 1; rc.ClipsDescendants = true; rc.ZIndex = 2; rc.Parent = cell
	local r = glyph(rc, C_RED, C_DARK, 2)
	local oc = Instance.new("Frame"); oc.Name = "OrangeClip"; oc.BackgroundTransparency = 1; oc.ClipsDescendants = true; oc.ZIndex = 3; oc.Parent = cell
	local o = glyph(oc, C_OR, C_DARK, 3)
	cells[i] = {cell = cell, empty = e, rc = rc, r = r, oc = oc, o = o}
end
local num = Instance.new("TextLabel"); num.Name = "Num"; num.BackgroundTransparency = 1; num.Font = Enum.Font.GothamBold
num.TextColor3 = Color3.new(1,1,1); num.TextStrokeTransparency = 0; num.TextXAlignment = Enum.TextXAlignment.Left; num.Parent = row

local icon = 22
local last: any = nil
local gap, fontSz, numW = 2, 13, 58

local function apply(L: any)
	if not L then return end
	for i = 1, 10 do
		local c = cells[i]
		c.rc.Size = UDim2.fromOffset(math.floor((L.red[i] or 0) * icon + 0.5), icon)
		c.oc.Visible = i <= #L.orange
		c.oc.Size = UDim2.fromOffset(math.floor((L.orange[i] or 0) * icon + 0.5), icon)
	end
	num.Text = tostring(math.floor(L.hp + 0.5)) .. "/" .. tostring(math.floor(L.maxHp + 0.5))
end

local function relayout()
	local cam = workspace.CurrentCamera
	if cam and cam.ViewportSize.Y < 500 then
		icon, gap, fontSz, numW = 14, 1, 11, 48
	else
		icon, gap, fontSz, numW = 22, 2, 13, 58
	end
	local numX = 10 * icon + 9 * gap + 6
	local sz = UDim2.fromOffset(icon, icon)
	row.Size = UDim2.fromOffset(numX + numW, icon)
	for i = 1, 10 do
		local c = cells[i]
		c.cell.Size = sz; c.cell.Position = UDim2.fromOffset((i - 1) * (icon + gap), 0)
		c.empty.Size = sz; c.r.Size = sz; c.o.Size = sz
		if not last then
			c.rc.Size = UDim2.fromOffset(0, icon); c.oc.Visible = false
		end
	end
	num.Position = UDim2.fromOffset(numX, 0); num.Size = UDim2.fromOffset(numW, icon); num.TextSize = fontSz
	apply(last)
end

local camConn: RBXScriptConnection? = nil
local function bindCam()
	if camConn then camConn:Disconnect() end
	local cam = workspace.CurrentCamera
	camConn = if cam then cam:GetPropertyChangedSignal("ViewportSize"):Connect(relayout) else nil
	relayout()
end
local camSwap = workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindCam)
bindCam()

local unbind = Hearts.Bind(player, function(L)
	last = L
	apply(L)
end)
script.Destroying:Connect(function()
	unbind()
	camSwap:Disconnect()
	if camConn then camConn:Disconnect() end
end)

task.spawn(function()
	for _ = 1, 5 do
		if pcall(StarterGui.SetCoreGuiEnabled, StarterGui, Enum.CoreGuiType.Health, false) then return end
		task.wait(1)
	end
end)
