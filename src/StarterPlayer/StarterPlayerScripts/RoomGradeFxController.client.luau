-- RoomGradeFxController (M8 slice 2): finds SlotPads and follows Room/Grade; effects arrive in slices 3-5
local RS = game:GetService("ReplicatedStorage")
local RoomDefs = require(RS:WaitForChild("Modules"):WaitForChild("RoomDefs")) -- used by slices 3-5

local fx = {} -- fx[pad] = { folder, conns, tweens } rebuilt on every refresh
local watch = {} -- watch[pad] = connections that live as long as the pad
local lastG, burst = {}, {} -- per-pad grade memory for the SS burst; clear() never wipes these

local function drop(list)
	for _, c in ipairs(list) do
		if typeof(c) == "RBXScriptConnection" then c:Disconnect() elseif typeof(c) == "Instance" then c:Cancel() end
	end
end

local function clear(pad)
	local s = fx[pad]
	if s then
		drop(s.conns); drop(s.tweens)
		if s.folder then s.folder:Destroy() end
		fx[pad] = nil
	end
	local stray = pad:FindFirstChild("GradeFx")
	if stray then stray:Destroy() end
end

local TweenService = game:GetService("TweenService")

local function bbox(room)
	if room:IsA("Model") then return room:GetBoundingBox() end
	local m = room:FindFirstChildWhichIsA("Model") -- Room is a Part that carries the room model (slice 1)
	if m then return m:GetBoundingBox() end
	return room.CFrame, room.Size
end

local function part(folder, name, cf, size, color)
	local p = Instance.new("Part")
	p.Name = name; p.Anchored = true; p.CanCollide = false; p.CanQuery = false; p.CanTouch = false
	p.CastShadow = false; p.Material = Enum.Material.Neon; p.Color = color
	p.Size = size; p.CFrame = cf; p.Parent = folder
	return p
end

-- E-B effects (slice 3) + A-SS on top of them (slice 4); F stays an empty folder
local function build(pad, room, grade)
	local s, def = fx[pad], RoomDefs.Get(tonumber(grade) or 0)
	if not (s and s.folder and def) or def.grade < 2 then return end
	local cf, size = bbox(room)
	local color, t = def.color, 0.3
	local core = part(s.folder, "LightCore", cf, Vector3.new(1, 1, 1), color)
	core.Transparency = 1
	local light = Instance.new("PointLight")
	light.Color = color; light.Brightness = 0.6; light.Shadows = false
	light.Range = math.clamp(math.max(size.X, size.Z) / 2, 8, 60)
	light.Parent = core
	local tw = TweenService:Create(light, TweenInfo.new(2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Brightness = 1.4 })
	table.insert(s.tweens, tw); tw:Play()
	if def.grade >= 3 then -- neon outline round the foot of the bbox
		local hx, hz, y = size.X / 2, size.Z / 2, -size.Y / 2
		for i, e in ipairs({ { 0, hz, size.X }, { 0, -hz, size.X }, { hx, 0, size.Z }, { -hx, 0, size.Z } }) do
			local sz = i <= 2 and Vector3.new(e[3] + t, t, t) or Vector3.new(t, t, e[3] + t)
			part(s.folder, "Edge" .. i, cf * CFrame.new(e[1], y, e[2]), sz, color)
		end
	end
	if def.grade >= 4 then
		local pe = Instance.new("ParticleEmitter")
		pe.Rate = def.grade == 4 and 3 or 6
		pe.Color = ColorSequence.new(color); pe.LightEmission = 1
		pe.Lifetime = NumberRange.new(2, 3); pe.Speed = NumberRange.new(1, 2)
		pe.Size = NumberSequence.new(0.4, 0); pe.Transparency = NumberSequence.new(0.2, 1)
		pe.Parent = core
	end
	if def.grade < 6 then return end
	-- A-SS: thin neon ring round the foot + 3 beads, spun 360 deg / 6 s by one Linear NumberValue tween (0 = 360, no hitch)
	local base, r = cf * CFrame.new(0, -size.Y / 2 + 0.1, 0), math.max(size.X, size.Z) / 2 + 1
	local ring = part(s.folder, "Ring", base, Vector3.new(0.15, r * 2, r * 2), color)
	ring.Transparency = 0.5
	local beads, edges, beam = {}, {}, nil
	for i = 1, 3 do beads[i] = part(s.folder, "Bead" .. i, base, Vector3.new(0.6, 0.6, 0.6), color) end
	for i = 1, 4 do edges[i] = s.folder:FindFirstChild("Edge" .. i) end
	if def.grade >= 7 then -- S-SS: light pillar from the bottom centre up 40 studs
		local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
		a0.Position = Vector3.new(0, -size.Y / 2, 0); a1.Position = Vector3.new(0, -size.Y / 2 + 40, 0)
		a0.Parent = core; a1.Parent = core
		beam = Instance.new("Beam")
		beam.Attachment0, beam.Attachment1 = a0, a1
		beam.Color = ColorSequence.new(color); beam.LightEmission = 1; beam.FaceCamera = true
		beam.Width0, beam.Width1 = 2, 0.4; beam.Transparency = NumberSequence.new(0.2, 1)
		beam.Texture = "rbxasset://textures/particles/sparkles_main.dds"
		beam.TextureMode = Enum.TextureMode.Wrap; beam.TextureLength = 4; beam.TextureSpeed = 1.5
		beam.Parent = core
	end
	local rainbow = def.grade == 8
	local function step(v)
		local a = math.rad(v)
		ring.CFrame = base * CFrame.Angles(0, a, 0) * CFrame.Angles(0, 0, math.pi / 2)
		for i, b in ipairs(beads) do b.CFrame = base * CFrame.Angles(0, a + i * 2 * math.pi / 3, 0) * CFrame.new(r, 0, 0) end
		if rainbow then -- SS: hue runs 0->1 with the spin on ring, beads, edges and beam (same single connection)
			local c = Color3.fromHSV(v / 360 % 1, 0.8, 1)
			ring.Color = c
			for _, p in ipairs(beads) do p.Color = c end
			for _, p in ipairs(edges) do p.Color = c end
			if beam then beam.Color = ColorSequence.new(c) end
		end
	end
	local spin = Instance.new("NumberValue")
	spin.Name = "Spin"; spin.Parent = s.folder
	table.insert(s.conns, spin.Changed:Connect(step))
	step(0)
	local tw2 = TweenService:Create(spin, TweenInfo.new(6, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1), { Value = 360 })
	table.insert(s.tweens, tw2); tw2:Play()
	if rainbow and burst[pad] then -- once on the <8 -> 8 change; never on load/rejoin/same-grade rebuild
		burst[pad] = nil
		local pe = core:FindFirstChildOfClass("ParticleEmitter")
		if pe then pe:Emit(40) end
	end
end

local function refresh(pad)
	clear(pad)
	local g = tonumber(pad:GetAttribute("Grade"))
	if g then -- arm the SS burst only on a real <8 -> 8 change (lastG is nil after load/rejoin)
		if g == 8 and lastG[pad] and lastG[pad] < 8 then burst[pad] = true elseif g < 8 then burst[pad] = nil end
		lastG[pad] = g
	end
	local room = pad.Parent and pad:FindFirstChild("Room")
	if not room then return end
	local s = { conns = {}, tweens = {} }
	fx[pad] = s
	s.folder = Instance.new("Folder")
	s.folder.Name = "GradeFx"
	s.folder.Parent = pad
	build(pad, room, pad:GetAttribute("Grade"))
end

local function unwatch(pad)
	clear(pad)
	lastG[pad], burst[pad] = nil, nil
	if watch[pad] then drop(watch[pad]); watch[pad] = nil end
end

local function watchPad(pad)
	if watch[pad] or not (pad:IsA("BasePart") or pad:IsA("Model")) then return end
	if pad.Name:sub(1, 7) ~= "SlotPad" or pad:GetAttribute("SlotId") == nil then return end
	local function onRoom(c) if c.Name == "Room" then refresh(pad) end end
	local w = { pad.ChildAdded:Connect(onRoom), pad.ChildRemoved:Connect(onRoom),
		pad.AncestryChanged:Connect(function() if not pad:IsDescendantOf(workspace) then unwatch(pad) end end),
		pad.Destroying:Connect(function() unwatch(pad) end) }
	for _, a in ipairs({ "Grade", "Tier", "ModelId" }) do
		table.insert(w, pad:GetAttributeChangedSignal(a):Connect(function() refresh(pad) end))
	end
	watch[pad] = w
	refresh(pad)
end

for _, d in ipairs(workspace:GetDescendants()) do watchPad(d) end
workspace.DescendantAdded:Connect(watchPad)
-- LOD (slice 5): one 1 s loop; ParticleEmitter/Beam in GradeFx go off beyond 250 studs from the camera, back on inside.
-- Flips only when a pad's state changes (s.far); refresh makes a new s, so freshly built effects are re-checked next tick.
-- The SS burst is untouched: Emit fires even while Enabled=false.
local LOD_DIST = 250
task.spawn(function()
	while true do
		task.wait(1)
		local cam = workspace.CurrentCamera
		if cam then
			local eye = cam.CFrame.Position
			for pad, s in pairs(fx) do
				local core = s.folder and s.folder.Parent and s.folder:FindFirstChild("LightCore")
				if core and pad.Parent then
					local far = (core.Position - eye).Magnitude > LOD_DIST
					if far ~= s.far then
						s.far = far
						for _, d in ipairs(s.folder:GetDescendants()) do
							if d:IsA("ParticleEmitter") or d:IsA("Beam") then d.Enabled = not far end
						end
					end
				end
			end
		end
	end
end)
