--!strict
-- EquipController (TAG-6, 13 Dec 2026) — hand slots input + HUD (ITEMTAG_DESIGN_V2 §2 / §5, HUD v5/v6).
-- Input: ReplicatedStorage.Inputs.PlayContext (Input Action System), one binding set for PC / gamepad / touch.
-- The server's SyncEquipment is the only truth; this script never predicts slot content.
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")

local player = Players.LocalPlayer
local Modules = RS:WaitForChild("Modules", 10)
local Inputs = RS:WaitForChild("Inputs", 10)
local ctx = Inputs and Inputs:WaitForChild("PlayContext", 10)
if not (Modules and ctx) then
	warn("[EquipController] Modules or Inputs.PlayContext missing - hand slots off")
	return
end
local Remotes = require(Modules:WaitForChild("Remotes"))
local EquipRules = require(Modules:WaitForChild("EquipRules"))
local ItemTags = require(Modules:WaitForChild("ItemTags"))
local Config: any = require(Modules:WaitForChild("Config"))

local SyncEquipment = Remotes.get("SyncEquipment")
local RequestSwapHands = Remotes.get("RequestSwapHands")
local RequestSelectHand = Remotes.get("RequestSelectHand")
local RequestUseHand = Remotes.get("RequestUseHand")
if not (SyncEquipment and RequestSwapHands and RequestSelectHand and RequestUseHand) then
	warn("[EquipController] equipment remotes missing - hand slots off")
	return
end

local playerGui = player:WaitForChild("PlayerGui")
pcall(function() playerGui.ScreenOrientation = Enum.ScreenOrientation.LandscapeSensor end) -- item 29: landscape only

local SLOT, GAP, SWAP_W = 58, 6, 56 -- Swap 56 wide so it stays >= 44 px when the bar is fitted on a phone (TAG-6-FIX2)
local GOLD, GREY = Color3.fromRGB(255, 215, 90), Color3.fromRGB(70, 75, 90)

local snap: any = nil -- last SyncEquipment payload
local active: any = false -- "Main" | "Off" | false (server echoes it back in the snapshot)

local function mainEntry() return snap and snap.slots and snap.slots.MainHand or false end
local function offEntry() return snap and snap.slots and snap.slots.OffHand or false end
local function heldTool(): Tool?
	local char = player.Character
	return char and char:FindFirstChildWhichIsA("Tool") or nil
end
-- gamepad mode only after a real gamepad input this session; a reported pad alone (the device simulator reports one)
-- is not enough. Consoles (no touch, no keyboard) start in gamepad mode (TAG-6-FIX3 B).
local padSeen = false
local function padActive(): boolean
	if not UIS.TouchEnabled and not UIS.KeyboardEnabled then return true end
	return padSeen and #UIS:GetConnectedGamepads() > 0
end
local function touchMode(): boolean
	local ok, pref = pcall(function() return (UIS :: any).PreferredInput end)
	if not ok then return false end
	return pref == Enum.PreferredInput.Touch or (pref == Enum.PreferredInput.Gamepad and UIS.TouchEnabled and not padActive())
end
local function gamepadMode(): boolean
	local ok, pref = pcall(function() return (UIS :: any).PreferredInput end)
	return ok and pref == Enum.PreferredInput.Gamepad and padActive()
end

-- ---------- UI ----------
local ui: any = {}

local function corner(p: Instance, r: number) local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, r); c.Parent = p end
local function label(parent: Instance, name: string, pos: UDim2, size: UDim2, color: Color3, maxSize: number, xa: Enum.TextXAlignment?): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name; l.Position = pos; l.Size = size; l.BackgroundTransparency = 1
	l.Font = Enum.Font.GothamBold; l.TextScaled = true; l.TextColor3 = color; l.Text = ""
	l.TextXAlignment = xa or Enum.TextXAlignment.Center; l.Parent = parent
	local c = Instance.new("UITextSizeConstraint"); c.MaxTextSize = maxSize; c.Parent = l
	return l
end

local function handSlot(parent: Instance, name: string, key: string, order: number)
	local b = Instance.new("TextButton")
	b.Name = name; b.Size = UDim2.fromOffset(SLOT, SLOT); b.BackgroundColor3 = Color3.fromRGB(30, 32, 40)
	b.AutoButtonColor = false; b.Text = ""; b.BorderSizePixel = 0; b.LayoutOrder = order; b.Parent = parent
	corner(b, 9)
	local st = Instance.new("UIStroke"); st.Color = GREY; st.Thickness = 2; st.Parent = b
	local k = label(b, "Key", UDim2.fromOffset(3, 2), UDim2.fromOffset(14, 14), Color3.fromRGB(150, 155, 170), 14, Enum.TextXAlignment.Left)
	k.Text = key
	local n = label(b, "ItemName", UDim2.new(0, 2, 0, 18), UDim2.new(1, -4, 0, 20), Color3.new(1, 1, 1), 11)
	n.Font = Enum.Font.GothamMedium
	local badge = label(b, "Badge", UDim2.new(0, 2, 1, -15), UDim2.new(1, -4, 0, 13), Color3.fromRGB(255, 215, 90), 10)
	return { button = b, stroke = st, key = k, name = n, badge = badge }
end

local function buildHandGroup(): Frame
	local g = Instance.new("Frame")
	g.Name = "HandGroup"; g.BackgroundTransparency = 1; g.LayoutOrder = -2
	g.Size = UDim2.fromOffset(SLOT * 2 + SWAP_W + GAP * 2, SLOT + 8)
	local l = Instance.new("UIListLayout"); l.FillDirection = Enum.FillDirection.Horizontal; l.Padding = UDim.new(0, GAP)
	l.SortOrder = Enum.SortOrder.LayoutOrder; l.Parent = g
	ui.main = handSlot(g, "HandMain", "1", 1)
	ui.off = handSlot(g, "HandOff", "2", 2)
	local sw = Instance.new("TextButton")
	sw.Name = "Swap"; sw.Size = UDim2.fromOffset(SWAP_W, SLOT); sw.BackgroundColor3 = Color3.fromRGB(43, 47, 61)
	sw.AutoButtonColor = false; sw.BorderSizePixel = 0; sw.LayoutOrder = 3; sw.Font = Enum.Font.GothamBold
	sw.TextScaled = true; sw.TextColor3 = Color3.new(1, 1, 1); sw.Text = "Q"; sw.Parent = g
	corner(sw, 9)
	local st = Instance.new("UIStroke"); st.Color = Color3.fromRGB(207, 211, 222); st.Thickness = 2; st.Parent = sw
	local c = Instance.new("UITextSizeConstraint"); c.MaxTextSize = 14; c.Parent = sw
	ui.swap = { button = sw, stroke = st }
	return g
end

-- touch-only round buttons: Attack (main hand) and Guard (off hand), left of the jump button (HUD v5/v6)
local touchGui = Instance.new("ScreenGui")
touchGui.Name = "EquipTouch"; touchGui.ResetOnSpawn = false; touchGui.IgnoreGuiInset = true; touchGui.DisplayOrder = 5
local function roundButton(name: string, text: string): TextButton
	local b = Instance.new("TextButton")
	b.Name = name; b.AnchorPoint = Vector2.new(1, 1); b.BackgroundColor3 = Color3.fromRGB(43, 47, 61)
	b.BackgroundTransparency = 0.15; b.AutoButtonColor = true; b.BorderSizePixel = 0; b.Font = Enum.Font.GothamBold
	b.TextScaled = true; b.TextColor3 = Color3.new(1, 1, 1); b.Text = text; b.Parent = touchGui
	corner(b, 999)
	local st = Instance.new("UIStroke"); st.Color = Color3.fromRGB(207, 211, 222); st.Thickness = 2; st.Parent = b
	local p = Instance.new("UIPadding"); p.PaddingLeft = UDim.new(0.18, 0); p.PaddingRight = UDim.new(0.18, 0); p.Parent = b
	return b
end
ui.attack = roundButton("Attack", "Attack")
ui.guard = roundButton("Guard", "Guard")
touchGui.Parent = playerGui

-- touch layout (TAG-6-FIX2 B): the hotbar bar shrinks (UIScale "TouchFit") to fit between joystick and jump,
-- Attack + Guard sit beside jump, lifted above the bar only when they would share its columns.
-- All maths is in AbsolutePosition space; Positions are converted with touchGui.AbsolutePosition (IgnoreGuiInset).
local EDGE, MIN_FIT = 6, 44 / SWAP_W
local relayout: () -> () = function() end
local watchedJump: Instance? = nil

local function hotbarBar(): GuiObject?
	local hb = playerGui:FindFirstChild("HotbarUI")
	local bar = hb and hb:FindFirstChild("Bar")
	return (bar and bar:IsA("GuiObject")) and bar or nil
end

local function fitBar(jx: number?, joyRight: number?): (number?, number?, number?)
	local bar = hotbarBar()
	if not bar or bar.AbsoluteSize.X <= 0 then return nil end
	local sc = bar:FindFirstChild("TouchFit") :: UIScale?
	if not sc then
		sc = Instance.new("UIScale")
		sc.Name = "TouchFit"
		sc.Parent = bar
	end
	local fit = sc :: UIScale
	local old = fit.Scale
	local w0, h0 = bar.AbsoluteSize.X / old, bar.AbsoluteSize.Y / old
	local cx = bar.AbsolutePosition.X + bar.AbsoluteSize.X / 2
	local bottom = bar.AbsolutePosition.Y + bar.AbsoluteSize.Y
	local s = 1
	if jx and joyRight then
		local half = math.min(jx - EDGE - cx, cx - joyRight - EDGE)
		s = math.clamp(half * 2 / w0, MIN_FIT, 1)
	end
	if fit.Scale ~= s then fit.Scale = s end
	return cx + w0 * s / 2, bottom - h0 * s, cx - w0 * s / 2
end

local function layoutTouch()
	local cam = workspace.CurrentCamera
	if not cam then return end
	local vp = cam.ViewportSize
	local phone = vp.Y < 500
	local mz, oz = phone and 64 or 80, phone and 52 or 64
	-- jump button: real one if the TouchGui exists, otherwise the HUD v5 estimate
	local jx, jy, jh
	local tg = playerGui:FindFirstChild("TouchGui")
	local jb = tg and tg:FindFirstChild("JumpButton", true)
	if jb and jb:IsA("GuiObject") and jb.AbsoluteSize.X > 0 then
		jx, jy, jh = jb.AbsolutePosition.X, jb.AbsolutePosition.Y, jb.AbsoluteSize.Y
		if watchedJump ~= jb then -- the jump button moves after a viewport change: lay out again when it does (C2)
			watchedJump = jb
			jb:GetPropertyChangedSignal("AbsolutePosition"):Connect(function() relayout() end)
		end
	else
		local j = phone and 70 or 120
		jx, jy, jh = vp.X - (j * 1.5 - 10), vp.Y - (phone and j + 20 or j * 1.75), j
	end
	local thumb = tg and tg:FindFirstChild("ThumbstickStart", true)
	local joyRight = (thumb and thumb:IsA("GuiObject") and thumb.AbsoluteSize.X > 0)
		and thumb.AbsolutePosition.X + thumb.AbsoluteSize.X or vp.X - jx + 8
	local barR, barTop, barL = fitBar(jx, joyRight)
	local right = jx - 8
	local bottom = jy + jh
	if barR and barTop and barL and right - mz - 8 - oz < barR and right > barL then
		bottom = math.min(bottom, barTop - EDGE)
	end
	local o = touchGui.AbsolutePosition
	ui.attack.Size = UDim2.fromOffset(mz, mz)
	ui.attack.Position = UDim2.fromOffset(right - o.X, bottom - o.Y)
	ui.guard.Size = UDim2.fromOffset(oz, oz)
	ui.guard.Position = UDim2.fromOffset(right - mz - 8 - o.X, bottom - o.Y)
end

-- ---------- render (always from the last server snapshot) ----------
local function nameOf(entry: any): string
	if type(entry) ~= "table" then return "" end
	local def = ItemTags.Get(entry.id)
	local n = (def and (def.name or def.id)) or entry.id
	if entry.level then n = n .. " Lv" .. tostring(entry.level) end
	return n
end

local function drawSlot(s: any, entry: any, hand: string)
	if not s then return end
	s.name.Text = nameOf(entry)
	s.badge.Text = entry and EquipRules.Badge(entry, hand) or ""
	s.badge.TextColor3 = (type(entry) == "table" and entry.spare) and Color3.fromRGB(255, 159, 90) or GOLD
	local on = active == hand and heldTool() == nil
	s.stroke.Color = on and GOLD or GREY
	s.stroke.Thickness = on and 3 or 2
	s.key.Visible = not gamepadMode()
end

local function render()
	local locked = EquipRules.TwoHandLocked(mainEntry())
	drawSlot(ui.main, mainEntry(), "Main")
	drawSlot(ui.off, offEntry(), "Off")
	if ui.swap then
		local b = ui.swap.button
		b.Text = touchMode() and "Swap" or (gamepadMode() and "Y" or "Q")
		b.BackgroundTransparency = locked and 0.5 or 0
		b.TextTransparency = locked and 0.5 or 0
		ui.swap.stroke.Transparency = locked and 0.5 or 0
	end
	local touch = touchMode()
	ui.attack.Visible = touch
	ui.guard.Visible = touch and EquipRules.GuardVisible(offEntry())
	touchGui.Enabled = touch
	if touch then
		layoutTouch()
	else
		fitBar(nil, nil) -- PC / gamepad: bar back to full size
	end
end
relayout = function() task.defer(render) end

-- ---------- hand group lives inside the hotbar bar (HotbarUI may be rebuilt on respawn) ----------
local touchBindings: { [string]: InputBinding } = {}
local function touchBinding(actionName: string, button: GuiButton?)
	local action = ctx:FindFirstChild(actionName)
	if not (action and button) then return end
	local b = touchBindings[actionName]
	if not b or b.Parent == nil then
		b = Instance.new("InputBinding")
		b.Name = "TouchBinding"
		b.Parent = action
		touchBindings[actionName] = b
	end
	local ok, err = pcall(function() (b :: any).UIButton = button end)
	if not ok then warn("[EquipController] UIButton binding failed for " .. actionName .. ": " .. tostring(err)) end
end

local function attach(hotbarGui: Instance)
	local bar = hotbarGui:WaitForChild("Bar", 10)
	if not bar or bar:FindFirstChild("HandGroup") then return end
	buildHandGroup().Parent = bar
	bar:GetPropertyChangedSignal("Size"):Connect(relayout) -- slot count changed: refit the bar
	touchBinding("SelectMain", ui.main.button)
	touchBinding("SelectOff", ui.off.button)
	touchBinding("SwapHands", ui.swap.button)
	render()
end
touchBinding("UseMain", ui.attack)
touchBinding("UseOff", ui.guard)

local existing = playerGui:FindFirstChild("HotbarUI")
if existing then task.spawn(attach, existing) end
playerGui.ChildAdded:Connect(function(c) if c.Name == "HotbarUI" then task.spawn(attach, c) end end)

-- ---------- actions ----------
local function selectHand(hand: any)
	if hand ~= false and active == hand and heldTool() == nil then -- TAG-6-FIX4 A: the selected hand again = stow (empty hand)
		active = false
		RequestSelectHand:FireServer(false)
		render()
		return
	end
	if hand == "Main" then
		local char = player.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hum and heldTool() then hum:UnequipTools() end -- 1 draws the main hand back, the hotbar Tool goes away
	end
	active = hand
	RequestSelectHand:FireServer(hand)
	render()
end

-- mouse clicks that land on an interactive GUI are UI clicks, not attacks (TAG-6-FIX).
-- The real click comes from UIS.InputBegan: gameProcessed is true on GuiButtons, and InputObject.Position
-- is already in GetGuiObjectsAtPosition space, so IgnoreGuiInset ScreenGuis need no inset maths.
local UI_CLICK_WINDOW = 0.25
local lastUiClick: { [Enum.UserInputType]: number } = {}

local function buttonAt(x: number, y: number): boolean
	for _, g in playerGui:GetGuiObjectsAtPosition(x, y) do
		if g:IsA("GuiButton") and g.Visible then return true end
	end
	return false
end

-- a click that drops TextBox focus (chat) is not an attack (TAG-6-FIX2 A). Enter = message sent, not a drop.
local FOCUS_DROP_WINDOW = 0.2
local lastEnter, lastFocusDrop = -math.huge, -math.huge
UIS.TextBoxFocusReleased:Connect(function()
	if os.clock() - lastEnter > 0.1 then lastFocusDrop = os.clock() end
end)

UIS.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	local t = input.UserInputType
	if input.KeyCode == Enum.KeyCode.Return or input.KeyCode == Enum.KeyCode.KeypadEnter then lastEnter = os.clock() end
	if t ~= Enum.UserInputType.MouseButton1 and t ~= Enum.UserInputType.MouseButton2 then return end
	if gameProcessed or UIS:GetFocusedTextBox() or buttonAt(input.Position.X, input.Position.Y) then
		lastUiClick[t] = os.clock()
	else
		lastUiClick[t] = nil
	end
end)

local function overButton(mouseButton: Enum.UserInputType): boolean
	if UIS:GetFocusedTextBox() then return true end -- typing in chat or a text field is never an attack
	if os.clock() - lastFocusDrop <= FOCUS_DROP_WINDOW then return true end -- this click released the chat focus
	if touchMode() or gamepadMode() then return false end
	local t = lastUiClick[mouseButton]
	if t and os.clock() - t <= UI_CLICK_WINDOW then return true end
	local p = UIS:GetMouseLocation()
	return buttonAt(p.X, p.Y - GuiService:GetGuiInset().Y)
end

-- InputAction.Pressed and UIS.InputBegan have no guaranteed order: wait one frame so the click record exists
local function guardedUse(mouseButton: Enum.UserInputType, fn: () -> ())
	task.spawn(function()
		task.wait()
		if overButton(mouseButton) then return end
		fn()
	end)
end

-- TAG-6-FIX4 B: empty hand = punch; the server checks cooldown, range and target (EquipService.Punch)
local lastPunch = -math.huge
local function punch()
	local cd = (tonumber(Config.PunchCooldown) or 0.6) + 0.05 -- a hair above the server cooldown so jitter is not refused
	if os.clock() - lastPunch < cd then return end
	lastPunch = os.clock()
	RequestUseHand:FireServer("Punch")
end

local function use(hand: string)
	if heldTool() then return end -- a hotbar Tool is selected: it handles its own click
	local entry = hand == "Main" and mainEntry() or offEntry()
	if not EquipRules.CanUse(entry) then return end -- empty / spare / passive: nothing, no remote (§2)
	RequestUseHand:FireServer(hand)
end

local function action(name: string): InputAction?
	local a = ctx:FindFirstChild(name)
	return (a and a:IsA("InputAction")) and a or nil
end

local a1, a2, aUM, aUO, aSw = action("SelectMain"), action("SelectOff"), action("UseMain"), action("UseOff"), action("SwapHands")
if a1 then a1.Pressed:Connect(function() selectHand("Main") end) end
if a2 then a2.Pressed:Connect(function() selectHand("Off") end) end
if aUM then aUM.Pressed:Connect(function()
	guardedUse(Enum.UserInputType.MouseButton1, function()
		if heldTool() then return end -- a hotbar Tool is selected: it handles its own click
		local entry = (active == "Main" and mainEntry()) or (active == "Off" and offEntry()) or false
		if active == false or entry == false then punch() return end -- nothing in hand (TAG-6-FIX4 B)
		use(active)
	end)
end) end
if aUO then aUO.Pressed:Connect(function()
	guardedUse(Enum.UserInputType.MouseButton2, function() use("Off") end)
end) end
if aSw then aSw.Pressed:Connect(function()
	if EquipRules.TwoHandLocked(mainEntry()) then return end -- item 49: no remote while a TwoHanded item is in MainHand
	RequestSwapHands:FireServer()
end) end

-- a hotbar Tool taken in hand = the drawn hand item is put away (§2)
local function hookChar(char: Model)
	char.ChildAdded:Connect(function(c)
		if c:IsA("Tool") and active ~= false then
			active = false
			RequestSelectHand:FireServer(false)
		end
		render()
	end)
	char.ChildRemoved:Connect(function(c) if c:IsA("Tool") then render() end end)
end
if player.Character then hookChar(player.Character) end
player.CharacterAdded:Connect(hookChar)

SyncEquipment.OnClientEvent:Connect(function(payload)
	if type(payload) ~= "table" or type(payload.slots) ~= "table" then return end
	snap = payload
	if payload.active == "Main" or payload.active == "Off" or payload.active == false then active = payload.active end
	render()
end)

pcall(function() UIS:GetPropertyChangedSignal("PreferredInput"):Connect(render) end)
UIS.GamepadConnected:Connect(relayout)
UIS.GamepadDisconnected:Connect(relayout)
local function padInput(t: Enum.UserInputType)
	if padSeen or not string.find(t.Name, "^Gamepad") then return end
	padSeen = true
	relayout()
end
UIS.InputBegan:Connect(function(input: InputObject) padInput(input.UserInputType) end)
UIS.InputChanged:Connect(function(input: InputObject) padInput(input.UserInputType) end)
UIS.LastInputTypeChanged:Connect(padInput)
-- C2: follow the current camera (it can be replaced) and lay out again after every viewport change
local camConn: RBXScriptConnection? = nil
local function hookCamera()
	if camConn then camConn:Disconnect() end
	local cam = workspace.CurrentCamera
	camConn = cam and cam:GetPropertyChangedSignal("ViewportSize"):Connect(relayout) or nil
	relayout()
end
workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(hookCamera)
hookCamera()
render()
