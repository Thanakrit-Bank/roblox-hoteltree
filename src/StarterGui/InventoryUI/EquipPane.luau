--!strict
-- EquipPane (EUI-3, 15 Dec 2026): the Character side of the merged Character + Bag window (InventoryUI.Panel).
-- Builds the Character pane (MainHand, OffHand, Accessory1, Accessory2; armour cells hidden), the Bag pane box,
-- the "⚔️ Weapons n/cap" label for the Items tab and the red message strip, and sizes the window through UIFit.
-- Layout + the item dropdown (EUI-4a); worn cells open it through self.OnWornTap(slot, cell) (EUI-4b); drag = EUI-5.
-- Spec: EQUIP_UI_V2_CONTRACT_souta.md §A, §B, §F-3 · ADDENDUM §3.4, §4 row 8, §5 Q3 · layout = equip_ui_mock_v2.
local RS = game:GetService("ReplicatedStorage")
local Modules = RS:WaitForChild("Modules")
local UIFit = require(Modules:WaitForChild("UIFit"))
local EquipRules = require(Modules:WaitForChild("EquipRules"))
local ItemTags = require(Modules:WaitForChild("ItemTags"))

local EquipPane = {}
EquipPane.__index = EquipPane

EquipPane.SLOTS = { "MainHand", "OffHand", "Accessory1", "Accessory2" }
local CAPTION = { MainHand = "MAIN", OffHand = "OFF", Accessory1 = "ACC 1", Accessory2 = "ACC 2" }

-- Sizes (mock v2 layout.json). Compact = phone landscape, drawn at scale 1; desktop = 960×620 design scaled by UIFit.
local INSET = UIFit.GUI_INSET -- top bar, screen px
local ZONE_SIDE = 95 -- compact: keep x clear of joystick (ends 90) and jump zone (starts W-90), +5
local HUD_BOTTOM_COMPACT = 101 -- hearts top = H-96, minus a 5 px gap
local HUD_BOTTOM_DESK = 126 -- hotbar top = H-118, minus an 8 px gap
local DESK_W, DESK_H = 960, 620
local COMPACT_MAX_W = 560
local SELF_VIEW_CLEAR_X = 192 -- EUI4B-FIX3: phone Self View box (CoreGui, top-left) reaches about x 178, +12 margin (screen px)
EquipPane.SELF_VIEW_CLEAR_X = SELF_VIEW_CLEAR_X

local COL = {
	cell = Color3.fromRGB(40, 43, 53), cellStroke = Color3.fromRGB(70, 75, 90), muted = Color3.fromRGB(150, 155, 170),
	lockBg = Color3.fromRGB(90, 40, 46), lockStroke = Color3.fromRGB(220, 70, 80), red = Color3.fromRGB(220, 70, 80),
	stripRed = Color3.fromRGB(150, 36, 44), stripGrey = Color3.fromRGB(58, 62, 76), divider = Color3.fromRGB(70, 75, 90),
}

export type Layout = {
	compact: boolean, scale: number, vp: Vector2,
	x: number, y: number, w: number, h: number, -- window: screen x/y, design w/h (drawn size = w*scale × h*scale)
	pad: number, headerH: number, gap: number, gapX: number, stripH: number,
	charW: number, cell: number, cellGap: number, labelH: number, bodyY: number, bodyH: number, innerW: number, innerH: number,
	charX: number, bagX: number, divX: number,
}

function EquipPane.IsCompact(vp: Vector2): boolean
	return vp.Y < 500 or vp.X < 700
end

-- pure: the window box for a viewport (screen coordinates, top bar included)
function EquipPane.Compute(vp: Vector2): Layout
	local compact = EquipPane.IsCompact(vp)
	local L: any = { compact = compact, vp = vp }
	if compact then
		local r = UIFit.compute(Vector2.new(vp.X - 2 * ZONE_SIDE, vp.Y - HUD_BOTTOM_COMPACT + 12), COMPACT_MAX_W, 400, { mobileFull = true })
		L.scale, L.w, L.h = 1, r.width, r.height
		L.x, L.y = math.floor((vp.X - L.w) / 2), INSET + 4
		-- EUI4B-FIX3: Self View may still be drawn over the window (Studio simulator), so keep the right edge and move the left edge clear of it
		local right = L.x + L.w
		if L.x < SELF_VIEW_CLEAR_X then L.x, L.w = SELF_VIEW_CLEAR_X, right - SELF_VIEW_CLEAR_X end
		L.pad, L.headerH, L.gap, L.gapX, L.stripH, L.labelH = 6, 44, 4, 10, 22, 14
		L.charW = L.w < 520 and 116 or 128
		L.cell = L.charW == 116 and 48 or 52
		L.cellGap = 6
	else
		local r = UIFit.compute(Vector2.new(vp.X, vp.Y - HUD_BOTTOM_DESK), DESK_W, DESK_H)
		L.scale, L.w, L.h = r.scale, DESK_W, DESK_H
		local dw, dh = DESK_W * r.scale, DESK_H * r.scale
		L.x = math.floor((vp.X - dw) / 2)
		L.y = INSET + math.max(0, math.floor((vp.Y - HUD_BOTTOM_DESK - INSET - dh) / 2))
		L.pad, L.headerH, L.gap, L.gapX, L.stripH, L.labelH = 14, 44, 8, 16, 28, 20
		L.charW, L.cell, L.cellGap = 300, 80, 6
	end
	L.innerW, L.innerH = L.w - 2 * L.pad, L.h - 2 * L.pad
	-- EUI4B-FIX2: phone puts the Character column on the right, clear of the Self View box (top-left); desktop unchanged
	if compact then
		L.bagX, L.charX = 0, L.innerW - L.charW
		L.divX = L.charX - L.gapX + math.floor(L.gapX / 2)
	else
		L.charX, L.bagX = 0, L.charW + L.gapX
		L.divX = L.charW + math.floor(L.gapX / 2)
	end
	L.bodyY = L.headerH + L.gap
	L.bodyH = L.innerH - L.bodyY - L.stripH - L.gap
	return L :: Layout
end

-- pure: screen rects {x, y, w, h} of every block, for the report and for Rin's Play comparison
function EquipPane.Rects(vp: Vector2): { [string]: { number } }
	local L = EquipPane.Compute(vp)
	local s = L.scale
	local ox, oy = L.x + L.pad * s, L.y + L.pad * s
	local function rect(x: number, y: number, w: number, h: number): { number }
		local function r1(v: number): number return math.floor(v * 10 + 0.5) / 10 end
		return { r1(ox + x * s), r1(oy + y * s), r1(w * s), r1(h * s) }
	end
	local out: { [string]: { number } } = {
		Window = { L.x, L.y, L.w * s, L.h * s },
		CharPane = rect(L.charX, L.bodyY, L.charW, L.bodyH),
		BagPane = rect(L.bagX, L.bodyY, L.innerW - L.charW - L.gapX, L.bodyH),
		MsgStrip = rect(0, L.innerH - L.stripH, L.innerW, L.stripH),
	}
	local gx = L.charX + math.floor((L.charW - (2 * L.cell + L.cellGap)) / 2)
	for i, slot in ipairs(EquipPane.SLOTS) do
		local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
		out["Worn_" .. slot] = rect(gx + col * (L.cell + L.cellGap), L.bodyY + L.labelH + 6 + row * (L.cell + L.cellGap), L.cell, L.cell)
	end
	return out
end

local function label(name: string, parent: Instance, maxSize: number): TextLabel
	local t = Instance.new("TextLabel")
	t.Name = name
	t.BackgroundTransparency = 1
	t.Font = Enum.Font.GothamBold
	t.TextScaled = true
	t.TextColor3 = Color3.new(1, 1, 1)
	t.Text = ""
	local c = Instance.new("UITextSizeConstraint")
	c.MaxTextSize = maxSize
	c.Parent = t
	t.Parent = parent
	return t
end

local function corner(p: Instance, r: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = p
end

local function defOf(entry: any): any
	if type(entry) ~= "table" or type(entry.id) ~= "string" then return nil end
	return ItemTags.Get(entry.id)
end

local function nameOf(entry: any): string
	local def = defOf(entry)
	if type(def) == "table" and type(def.name) == "string" then return def.name end
	return type(entry) == "table" and tostring(entry.id) or ""
end

local function iconOf(entry: any): string
	local def = defOf(entry)
	if type(def) == "table" then
		for _, k in ipairs({ "icon", "emoji", "Icon" }) do
			local v = def[k]
			if type(v) == "string" and v ~= "" and not string.find(v, "rbxasset", 1, true) then return v end
		end
	end
	local n = nameOf(entry)
	local first = utf8.offset(n, 2)
	return first and string.sub(n, 1, first - 1) or n
end

local REFUSAL_PATTERNS = { "full", "Full", "can't", "Can't", "cannot", "first", "don't have", "only have", "locked", "Locked", "locks", "not ", "Not " }
EquipPane.REFUSAL_PATTERNS = REFUSAL_PATTERNS
local function isRefusal(text: string, kind: any): boolean
	if kind == "error" or kind == "warn" or kind == "bad" then return true end
	for _, v in pairs(EquipRules.MSG or {}) do
		if v == text then return true end
	end
	for _, p in ipairs(REFUSAL_PATTERNS) do
		if string.find(text, p, 1, true) then return true end
	end
	return false
end
EquipPane.IsRefusal = isRefusal

-- ===== EUI-4a (16 Dec 2026): Bag grid size + item dropdown (contract §C.1, §E rule 6) =====
EquipPane.PHONE_CELL = 44 -- phone Bag grid cell (mock v2 layout.json); desktop keeps the 100×118 cards

function EquipPane.GridCell(L: Layout?): (number?, number?)
	if L and L.compact then return EquipPane.PHONE_CELL, 4 end
	return nil, nil
end

function EquipPane.RowHeight(L: Layout?, touch: boolean): number
	return (touch or (L ~= nil and L.compact)) and 44 or 32
end

function EquipPane:CloseDropdown()
	local dd = self.Dropdown
	self.Dropdown = nil
	if dd then dd:Destroy() end
end

-- pure: dropdown box in panel space (design px) next to a cell; flips left/up to stay inside the panel
function EquipPane.PlaceDropdown(cellX: number, cellY: number, cellW: number, cellH: number, ddW: number, ddH: number, panelW: number, panelH: number): (number, number)
	local x = cellX + cellW + 4
	if x + ddW > panelW then x = cellX - ddW - 4 end
	x = math.clamp(x, 0, math.max(0, panelW - ddW))
	local y = math.clamp(cellY, 0, math.max(0, panelH - ddH))
	return x, y
end

-- rows = EquipRules.ActionsFor(ref, state); onPick(row, button) is called for enabled rows only (one remote per tap)
-- title (optional) = non-interactive first row with the item name; it is not a Row_* button and never fires a remote
function EquipPane:OpenDropdown(cell: GuiObject, ref: string, rows: { any }, touch: boolean, onPick: (any, TextButton) -> (), title: string?)
	self:CloseDropdown()
	local panel: Frame = self.Panel
	local L = self.L
	local s = (L and L.scale or 1)
	local rowH = EquipPane.RowHeight(L, touch)
	local ddW = (L and L.compact) and 200 or 240
	local inlineReason = L ~= nil and L.compact == true -- phone: red reason sits inside the 44 px row so the dropdown fits the short window
	local reasonH = inlineReason and 0 or 14
	local gap = 2 -- space between rows; the row itself keeps the full rowH (44 px touch target)
	local ddH = 0
	for _, r in ipairs(rows) do ddH += rowH + gap + (((r.enabled == false or r.header == true) and r.reason) and reasonH or 0) end
	local hasTitle = type(title) == "string" and title ~= ""
	if hasTitle then ddH += rowH + gap end
	local pad = panel:FindFirstChildOfClass("UIPadding")
	local pl, pt = pad and pad.PaddingLeft.Offset or 0, pad and pad.PaddingTop.Offset or 0
	local pr, pb = pad and pad.PaddingRight.Offset or 0, pad and pad.PaddingBottom.Offset or 0
	local pa, ca = panel.AbsolutePosition, cell.AbsolutePosition
	local cx, cy = (ca.X - pa.X) / s - pl, (ca.Y - pa.Y) / s - pt -- children are placed inside the UIPadding box
	local boxW, boxH = panel.AbsoluteSize.X / s - pl - pr, panel.AbsoluteSize.Y / s - pt - pb
	local fullH = ddH + 6
	local viewH = math.max(rowH + 8, math.min(fullH, boxH)) -- too tall for the window: scroll, never shrink rows
	local x, y = EquipPane.PlaceDropdown(cx, cy, cell.AbsoluteSize.X / s, cell.AbsoluteSize.Y / s, ddW, viewH, boxW, boxH)
	local dd = Instance.new("ScrollingFrame")
	dd.Name = "Dropdown"
	dd.BackgroundColor3 = Color3.fromRGB(28, 30, 38)
	dd.BorderSizePixel = 0
	dd.ZIndex = 20
	dd.Position = UDim2.fromOffset(x, y)
	dd.Size = UDim2.fromOffset(ddW, viewH)
	dd.CanvasSize = UDim2.fromOffset(0, fullH)
	dd.ScrollingDirection = Enum.ScrollingDirection.Y
	dd.ScrollBarThickness = fullH > viewH and 4 or 0
	dd.ScrollBarImageColor3 = COL.muted
	dd.ElasticBehavior = Enum.ElasticBehavior.Never
	dd:SetAttribute("Ref", ref)
	corner(dd, 8)
	local st = Instance.new("UIStroke")
	st.Color = COL.cellStroke
	st.Parent = dd
	local ly = 4
	if hasTitle then
		dd:SetAttribute("Title", title)
		local tl = label("Title", dd, 14)
		tl.ZIndex = 21
		tl.Active = false
		tl.Font = Enum.Font.GothamBold
		tl.TextXAlignment = Enum.TextXAlignment.Left
		tl.TextTruncate = Enum.TextTruncate.AtEnd
		tl.TextColor3 = COL.muted
		tl.Position = UDim2.fromOffset(14, ly)
		tl.Size = UDim2.fromOffset(ddW - 28, rowH)
		tl.Text = title :: string
		local sep = Instance.new("Frame")
		sep.Name = "TitleDivider"
		sep.BackgroundColor3 = COL.cellStroke
		sep.BorderSizePixel = 0
		sep.ZIndex = 21
		sep.Position = UDim2.fromOffset(8, ly + rowH)
		sep.Size = UDim2.fromOffset(ddW - 16, 1)
		sep.Parent = dd
		ly += rowH + gap
	end
	for i, r in ipairs(rows) do
		local enabled = r.enabled ~= false and r.header ~= true
		local h = rowH + ((not enabled and r.reason) and reasonH or 0)
		local inline = inlineReason and not enabled and r.reason ~= nil
		local b = Instance.new("TextButton")
		b.Name = "Row_" .. tostring(r.id or i)
		b.LayoutOrder = i
		b.AutoButtonColor = enabled
		b.BackgroundColor3 = r.red and Color3.fromRGB(120, 40, 46) or COL.cell
		b.BackgroundTransparency = enabled and 0 or 0.5
		b.BorderSizePixel = 0
		b.ZIndex = 21
		b.Position = UDim2.fromOffset(4, ly)
		b.Size = UDim2.fromOffset(ddW - 8, h)
		b.Text = ""
		b:SetAttribute("Label", r.label)
		b:SetAttribute("Enabled", enabled)
		b:SetAttribute("Remote", r.remote or r.clientAction)
		b:SetAttribute("Reason", r.reason)
		corner(b, 6)
		local t = label("Label", b, 14)
		t.ZIndex = 22
		t.Font = Enum.Font.GothamMedium
		t.TextXAlignment = Enum.TextXAlignment.Left
		t.Position = UDim2.fromOffset(10, inline and 2 or 0)
		t.Size = UDim2.new(1, -20, 0, inline and rowH - 20 or rowH)
		t.Text = tostring(r.label or "")
		t.TextWrapped = r.header == true -- EUI-4b: long empty / locked header text wraps instead of shrinking
		t.TextColor3 = enabled and Color3.new(1, 1, 1) or COL.muted
		if not enabled and r.reason then
			local why = label("Reason", b, 11)
			why.ZIndex = 22
			why.TextXAlignment = Enum.TextXAlignment.Left
			why.TextColor3 = COL.red
			why.Position = UDim2.fromOffset(10, inline and rowH - 20 or rowH - 6)
			why.Size = UDim2.new(1, -20, 0, inline and 16 or 14)
			why.TextTruncate = Enum.TextTruncate.AtEnd
			why.Text = tostring(r.reason)
		end
		if enabled then b.MouseButton1Click:Connect(function() onPick(r, b) end) end
		b.Parent = dd
		ly += h + gap
	end
	dd.Parent = panel
	self.Dropdown = dd
	return dd
end

function EquipPane.new(panel: Frame)
	local self: any = setmetatable({}, EquipPane)
	self.Panel = panel
	self.Equip = nil
	self._conns = {} :: { RBXScriptConnection }

	local charPane = Instance.new("Frame")
	charPane.Name = "CharPane"
	charPane.BackgroundTransparency = 1
	charPane.Parent = panel
	self.CharPane = charPane

	local title = label("Title", charPane, 14)
	title.Text = "CHARACTER"
	title.TextColor3 = COL.muted
	title.TextXAlignment = Enum.TextXAlignment.Left
	self.CharTitle = title

	self.Cells = {}
	self.Parts = {}
	for _, slot in ipairs(EquipPane.SLOTS) do
		local cell = Instance.new("Frame")
		cell.Name = "Worn_" .. slot
		cell.BackgroundColor3 = COL.cell
		cell.BorderSizePixel = 0
		cell:SetAttribute("Slot", slot)
		corner(cell, 8)
		local st = Instance.new("UIStroke")
		st.Name = "Stroke"
		st.Color = COL.cellStroke
		st.Thickness = 1.5
		st.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		st.Parent = cell
		local icon = label("Icon", cell, 30)
		icon.Position = UDim2.fromScale(0.15, 0.06)
		icon.Size = UDim2.fromScale(0.7, 0.5)
		local nm = label("ItemName", cell, 12)
		nm.Font = Enum.Font.GothamMedium
		nm.Position = UDim2.fromScale(0.04, 0.56)
		nm.Size = UDim2.fromScale(0.92, 0.2)
		local cap = label("Caption", cell, 11)
		cap.TextColor3 = COL.muted
		cap.Position = UDim2.fromScale(0.04, 0.78)
		cap.Size = UDim2.fromScale(0.92, 0.18)
		cap.Text = CAPTION[slot]
		if slot == "OffHand" then
			local lock = label("Lock", cell, 30)
			lock.Text = "🔒"
			lock.Position = UDim2.fromScale(0.15, 0.06)
			lock.Size = UDim2.fromScale(0.7, 0.5)
			lock.Visible = false
		end
		local tap = Instance.new("TextButton") -- EUI-4b: tap / click on a worn cell opens the worn-slot dropdown
		tap.Name = "Tap"
		tap.BackgroundTransparency = 1
		tap.Text = ""
		tap.Size = UDim2.fromScale(1, 1)
		tap.ZIndex = 5
		tap.Parent = cell
		table.insert(self._conns, tap.MouseButton1Click:Connect(function()
			if self.OnWornTap then self.OnWornTap(slot, cell) end
		end))
		cell.Parent = charPane
		self.Cells[slot] = cell
		self.Parts[slot] = { icon = icon, name = nm, cap = cap, stroke = st, lock = cell:FindFirstChild("Lock") :: TextLabel? }
	end

	local note = label("LockNote", charPane, 13)
	note.Font = Enum.Font.GothamMedium
	note.TextColor3 = COL.red
	note.TextWrapped = true
	note.Visible = false
	self.LockNote = note

	local divider = Instance.new("Frame")
	divider.Name = "PaneDivider"
	divider.BackgroundColor3 = COL.divider
	divider.BorderSizePixel = 0
	divider.Parent = panel
	self.Divider = divider

	local bagPane = Instance.new("Frame")
	bagPane.Name = "BagPane"
	bagPane.BackgroundTransparency = 1
	bagPane.Parent = panel
	self.BagPane = bagPane

	local wh = label("WeaponsHeader", bagPane, 13)
	wh.TextXAlignment = Enum.TextXAlignment.Left
	wh.TextColor3 = COL.muted
	self.WeaponsHeader = wh

	local strip = Instance.new("Frame")
	strip.Name = "MsgStrip"
	strip.BackgroundColor3 = COL.stripRed
	strip.BackgroundTransparency = 1
	strip.BorderSizePixel = 0
	corner(strip, 6)
	local stripText = label("Text", strip, 14)
	stripText.Font = Enum.Font.GothamMedium
	stripText.Position = UDim2.fromOffset(8, 0)
	stripText.Size = UDim2.new(1, -16, 1, 0)
	strip.Parent = panel
	self.Strip = strip
	self.StripText = stripText

	table.insert(self._conns, panel:GetPropertyChangedSignal("Visible"):Connect(function()
		if panel.Visible then self:ShowMessage(nil) end
	end))

	self:SetEquip(nil)
	return self
end

-- size the window (UIFit) and every block inside it; returns the layout the controller uses for the Bag rows
function EquipPane:Apply(vp: Vector2): Layout
	local L = EquipPane.Compute(vp)
	self.L = L
	local panel: Frame = self.Panel
	local sc = panel:FindFirstChildOfClass("UIScale")
	if sc then sc.Scale = L.scale end
	panel.AnchorPoint = Vector2.new(0, 0)
	panel.Size = UDim2.fromOffset(L.w, L.h)
	panel.Position = UDim2.fromOffset(L.x, L.y - INSET) -- InventoryUI keeps IgnoreGuiInset = false
	local p = panel:FindFirstChildOfClass("UIPadding")
	if p then
		p.PaddingTop, p.PaddingBottom = UDim.new(0, L.pad), UDim.new(0, L.pad)
		p.PaddingLeft, p.PaddingRight = UDim.new(0, L.pad), UDim.new(0, L.pad)
	end
	self.CharPane.Position = UDim2.fromOffset(L.charX, L.bodyY)
	self.CharPane.Size = UDim2.fromOffset(L.charW, L.bodyH)
	self.Divider.Position = UDim2.fromOffset(L.divX, L.bodyY)
	self.Divider.Size = UDim2.fromOffset(1, L.bodyH)
	self.BagPane.Position = UDim2.fromOffset(L.bagX, L.bodyY)
	self.BagPane.Size = UDim2.fromOffset(L.innerW - L.charW - L.gapX, L.bodyH)
	self.Strip.Position = UDim2.fromOffset(0, L.innerH - L.stripH)
	self.Strip.Size = UDim2.fromOffset(L.innerW, L.stripH)
	self.CharTitle.Position = UDim2.fromOffset(2, 0)
	self.CharTitle.Size = UDim2.fromOffset(L.charW - 4, L.labelH)
	local gx = math.floor((L.charW - (2 * L.cell + L.cellGap)) / 2)
	for i, slot in ipairs(EquipPane.SLOTS) do
		local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
		local cell = self.Cells[slot]
		cell.Position = UDim2.fromOffset(gx + col * (L.cell + L.cellGap), L.labelH + 6 + row * (L.cell + L.cellGap))
		cell.Size = UDim2.fromOffset(L.cell, L.cell)
	end
	local noteY = L.labelH + 6 + 2 * L.cell + L.cellGap + 8
	self.LockNote.Position = UDim2.fromOffset(gx, noteY)
	self.LockNote.Size = UDim2.fromOffset(2 * L.cell + L.cellGap, 36)
	self:SetEquip(self.Equip)
	return L
end

-- draw the four worn cells and the Weapons label from one SyncEquipment payload (nil = not synced yet)
function EquipPane:SetEquip(payload: any)
	self.Equip = type(payload) == "table" and payload or nil
	local eq = self.Equip or {}
	local slots = type(eq.slots) == "table" and eq.slots or {}
	local main = type(slots.MainHand) == "table" and slots.MainHand or nil
	local locked = eq.twoHandLock == true or EquipRules.TwoHandLocked(main)
	for _, slot in ipairs(EquipPane.SLOTS) do
		local cell = self.Cells[slot]
		local pt = self.Parts[slot]
		local e = type(slots[slot]) == "table" and slots[slot] or nil
		local lockedHere = slot == "OffHand" and locked and e == nil
		pt.icon.Text = e and iconOf(e) or ""
		pt.icon.Visible = not lockedHere
		pt.name.Text = e and nameOf(e) or ""
		pt.cap.Text = lockedHere and "LOCKED" or ((e and e.spare == true) and (CAPTION[slot] .. " · spare") or CAPTION[slot])
		pt.cap.TextColor3 = lockedHere and COL.red or COL.muted
		cell.BackgroundColor3 = lockedHere and COL.lockBg or COL.cell
		pt.stroke.Color = lockedHere and COL.lockStroke or COL.cellStroke
		if pt.lock then pt.lock.Visible = lockedHere end
		cell:SetAttribute("Ref", e and e.ref or nil)
		cell:SetAttribute("ItemId", e and e.id or nil)
		cell:SetAttribute("Spare", e and e.spare == true or nil)
		cell:SetAttribute("Locked", lockedHere)
	end
	local showNote = locked and self.L ~= nil and not self.L.compact
	self.LockNote.Visible = showNote
	self.LockNote.Text = showNote and ("🔒 " .. nameOf(main) .. " uses both hands") or ""
	local n = type(eq.weaponCount) == "number" and eq.weaponCount or 0
	local cap = type(eq.weaponCap) == "number" and eq.weaponCap or nil
	local full = EquipRules.WeaponsFull(eq)
	local wh: TextLabel = self.WeaponsHeader
	wh.Text = ("⚔️ Weapons %d/%s"):format(n, cap and tostring(cap) or "–") .. (full and " · Full — discard a weapon to get a new one" or "")
	wh.TextColor3 = full and COL.red or COL.muted
	wh:SetAttribute("Count", n)
	wh:SetAttribute("Cap", cap)
	wh:SetAttribute("Full", full)
end

-- red strip at the bottom of the window: refusal texts red, other Notify texts grey (contract G-3 = A); nil clears
function EquipPane:ShowMessage(text: string?, kind: any?)
	local strip: Frame = self.Strip
	if text == nil or text == "" then
		self.StripText.Text = ""
		strip.BackgroundTransparency = 1
		strip:SetAttribute("Kind", nil)
		return
	end
	local red = isRefusal(text, kind)
	self.StripText.Text = text
	strip.BackgroundColor3 = red and COL.stripRed or COL.stripGrey
	strip.BackgroundTransparency = 0
	strip:SetAttribute("Kind", red and "refusal" or "info")
end

-- client only: listen to SyncEquipment and Notify (Notify text is copied into the strip while the window is open)
function EquipPane:Wire(Remotes: any)
	task.spawn(function()
		local sync = Remotes.get("SyncEquipment")
		if sync then
			table.insert(self._conns, sync.OnClientEvent:Connect(function(payload)
				if type(payload) == "table" then self:SetEquip(payload) end
			end))
			-- EUI5-FIX2: the join push can reach another SyncEquipment listener first; ask once now that this one is connected
			local req = Remotes.get("RequestEquipSync")
			if req then req:FireServer() end
		else
			warn("[EquipPane] SyncEquipment missing — worn cells stay empty")
		end
	end)
	task.spawn(function()
		local notify = Remotes.get("Notify")
		if notify then
			table.insert(self._conns, notify.OnClientEvent:Connect(function(msg, kind)
				if self.Panel.Visible then self:ShowMessage(tostring(msg), kind) end
			end))
		end
	end)
end

function EquipPane:Destroy()
	for _, c in ipairs(self._conns) do c:Disconnect() end
	table.clear(self._conns)
end

-- ===== EUI-4c (16 Dec 2026): Discard confirm window (addendum §2.6, check list C-D) =====
-- One persistent frame "DiscardConfirm" + dim "DiscardBackdrop" in InvDetailLayer. ModalLock watches the frame as "DiscardConfirm".
-- Only the Discard button sends; Cancel / backdrop / Esc / gamepad B close with nothing sent; Enter never confirms.
EquipPane.CONFIRM_W, EquipPane.CONFIRM_H = 300, 190 -- design px (phone draws at scale 1)
EquipPane.IRREVERSIBLE_TEXT = "You can't get this back."

-- pure: confirm box in screen px {x, y, w, h, scale} for a viewport; phone keeps Abs x >= SELF_VIEW_CLEAR_X and clear of joystick / jump / hearts
function EquipPane.ConfirmRect(vp: Vector2): { number }
	local L = EquipPane.Compute(vp)
	local s = L.compact and 1 or math.max(1, L.scale) -- never below design size: buttons stay >= 44 px
	local w, h = EquipPane.CONFIRM_W * s, EquipPane.CONFIRM_H * s
	local bottom = vp.Y - (L.compact and HUD_BOTTOM_COMPACT or HUD_BOTTOM_DESK)
	local x = math.floor((vp.X - w) / 2)
	if L.compact then x = math.clamp(x, SELF_VIEW_CLEAR_X, math.max(SELF_VIEW_CLEAR_X, vp.X - ZONE_SIDE - w)) end
	local y = INSET + math.max(0, math.floor((bottom - INSET - h) / 2))
	return { x, y, w, h, s }
end

local function cbtn(name: string, parent: Instance, text: string, color: Color3): TextButton
	local b = Instance.new("TextButton")
	b.Name = name
	b.BackgroundColor3 = color
	b.BorderSizePixel = 0
	b.AutoButtonColor = true
	b.Font = Enum.Font.GothamBold
	b.TextScaled = true
	b.TextColor3 = Color3.new(1, 1, 1)
	b.Text = text
	b.ZIndex = 13
	corner(b, 8)
	local c = Instance.new("UITextSizeConstraint")
	c.MaxTextSize = 16
	c.Parent = b
	b.Parent = parent
	return b
end

-- build once; layer = InvDetailLayer. Returns the confirm frame (the controller hands it to ModalLock.watch)
function EquipPane:InitConfirm(layer: Instance): Frame
	if self.Confirm then return self.Confirm end
	local back = Instance.new("TextButton")
	back.Name = "DiscardBackdrop"
	back.Position = UDim2.fromOffset(0, -INSET)
	back.Size = UDim2.new(1, 0, 1, INSET)
	back.BackgroundColor3 = Color3.new(0, 0, 0)
	back.BackgroundTransparency = 0.45
	back.AutoButtonColor = false
	back.Text = ""
	back.Selectable = false
	back.ZIndex = 10
	back.Visible = false
	back.Parent = layer
	local f = Instance.new("Frame")
	f.Name = "DiscardConfirm"
	f.BackgroundColor3 = Color3.fromRGB(34, 37, 47)
	f.BorderSizePixel = 0
	f.Active = true
	f.ZIndex = 11
	f.Visible = false
	f.Size = UDim2.fromOffset(EquipPane.CONFIRM_W, EquipPane.CONFIRM_H)
	corner(f, 12)
	local st = Instance.new("UIStroke")
	st.Color = COL.red
	st.Thickness = 1.5
	st.Parent = f
	local sc = Instance.new("UIScale")
	sc.Parent = f
	local icon = Instance.new("Frame")
	icon.Name = "Icon"
	icon.Position = UDim2.fromOffset(10, 10)
	icon.Size = UDim2.fromOffset(44, 44)
	icon.BorderSizePixel = 0
	icon.ZIndex = 12
	corner(icon, 8)
	icon.Parent = f
	local nm = label("ItemName", f, 17)
	nm.ZIndex = 12
	nm.TextXAlignment = Enum.TextXAlignment.Left
	nm.TextTruncate = Enum.TextTruncate.AtEnd
	nm.Position, nm.Size = UDim2.fromOffset(62, 10), UDim2.fromOffset(228, 22)
	local have = label("CountLabel", f, 14)
	have.ZIndex = 12
	have.Font = Enum.Font.GothamMedium
	have.TextColor3 = COL.muted
	have.TextXAlignment = Enum.TextXAlignment.Left
	have.Position, have.Size = UDim2.fromOffset(62, 34), UDim2.fromOffset(228, 18)
	local warnL = label("RedLine", f, 14)
	warnL.ZIndex = 12
	warnL.TextColor3 = COL.red
	warnL.TextXAlignment = Enum.TextXAlignment.Left
	warnL.Position, warnL.Size = UDim2.fromOffset(10, 60), UDim2.fromOffset(280, 18)
	warnL.Text = EquipPane.IRREVERSIBLE_TEXT
	local stepper = Instance.new("Frame")
	stepper.Name = "Stepper"
	stepper.BackgroundTransparency = 1
	stepper.Position, stepper.Size = UDim2.fromOffset(10, 84), UDim2.fromOffset(280, 44)
	stepper.ZIndex = 12
	stepper.Parent = f
	local minus = cbtn("Minus", stepper, "−", COL.cell)
	minus.Position, minus.Size = UDim2.fromOffset(0, 0), UDim2.fromOffset(44, 44)
	local value = label("Value", stepper, 18)
	value.ZIndex = 13
	value.Position, value.Size = UDim2.fromOffset(48, 0), UDim2.fromOffset(76, 44)
	local plus = cbtn("Plus", stepper, "+", COL.cell)
	plus.Position, plus.Size = UDim2.fromOffset(128, 0), UDim2.fromOffset(44, 44)
	local max = cbtn("Max", stepper, "Max", COL.cell)
	max.Position, max.Size = UDim2.fromOffset(180, 0), UDim2.fromOffset(72, 44)
	local cancel = cbtn("Cancel", f, "Cancel", Color3.fromRGB(80, 84, 96))
	cancel.Position, cancel.Size = UDim2.fromOffset(10, 136), UDim2.fromOffset(134, 44)
	local send = cbtn("Discard", f, "Discard", Color3.fromRGB(180, 50, 58))
	send.Position, send.Size = UDim2.fromOffset(156, 136), UDim2.fromOffset(134, 44)
	f.Parent = layer
	self.Confirm, self.ConfirmBack = f, back
	self.CParts = { icon = icon, name = nm, have = have, red = warnL, stepper = stepper, minus = minus, plus = plus, max = max, value = value, cancel = cancel, send = send, scale = sc }
	self.CState = nil

	local function setN(n: number)
		local cs = self.CState
		if not cs then return end
		cs.n = math.clamp(math.floor(n), 1, math.max(1, cs.owned))
		value.Text = tostring(cs.n)
		f:SetAttribute("N", cs.n)
	end
	self._setConfirmN = setN
	table.insert(self._conns, minus.MouseButton1Click:Connect(function() if self.CState then setN(self.CState.n - 1) end end))
	table.insert(self._conns, plus.MouseButton1Click:Connect(function() if self.CState then setN(self.CState.n + 1) end end))
	table.insert(self._conns, max.MouseButton1Click:Connect(function() if self.CState then setN(self.CState.owned) end end))
	table.insert(self._conns, cancel.MouseButton1Click:Connect(function() self:CloseConfirm() end))
	table.insert(self._conns, back.MouseButton1Click:Connect(function() self:CloseConfirm() end))
	table.insert(self._conns, send.MouseButton1Click:Connect(function()
		local cs = self.CState
		if not cs or cs.sent then return end
		cs.sent = true -- buttons dead after the first click: one remote per window
		send.Active, send.AutoButtonColor = false, false
		local n = cs.weapon and 1 or cs.n
		local fire = cs.onSend
		self:CloseConfirm()
		if fire then fire(cs.cat, cs.id, n) end
	end))
	table.insert(self._conns, f:GetPropertyChangedSignal("Visible"):Connect(function()
		back.Visible = f.Visible
		if not f.Visible and self.CState then self:CloseConfirm() end
	end))
	return f
end

-- spec = { cat, id, ref, name, owned, irreversible, weapon, color, focus }; onSend(cat, id, n) is called once on Discard
function EquipPane:OpenConfirm(spec: any, vp: Vector2, onSend: (string, string, number) -> ()): boolean
	local f: Frame? = self.Confirm
	if not f or type(spec) ~= "table" or type(spec.cat) ~= "string" or type(spec.id) ~= "string" then return false end
	local owned = math.floor(tonumber(spec.owned) or 0)
	if owned < 1 then return false end
	self:CloseDropdown()
	local p = self.CParts
	local weapon = spec.weapon == true
	self.CState = { cat = spec.cat, id = spec.id, ref = spec.ref, owned = owned, n = 1, weapon = weapon, onSend = onSend, sent = false, focus = spec.focus }
	p.icon.BackgroundColor3 = typeof(spec.color) == "Color3" and spec.color or COL.cell
	p.name.Text = tostring(spec.name or spec.id)
	p.have.Text = "You have " .. tostring(owned)
	p.red.Visible = spec.irreversible == true
	p.stepper.Visible = not weapon and owned > 1
	p.send.Active, p.send.AutoButtonColor = true, true
	self._setConfirmN(1)
	local r = EquipPane.ConfirmRect(vp)
	p.scale.Scale = r[5]
	f.Position = UDim2.fromOffset(r[1], r[2] - INSET)
	f:SetAttribute("Ref", spec.ref)
	f:SetAttribute("Cat", spec.cat)
	f:SetAttribute("ItemId", spec.id)
	f:SetAttribute("Owned", owned)
	f:SetAttribute("Irreversible", spec.irreversible == true)
	f:SetAttribute("Stepper", p.stepper.Visible)
	f.Visible = true
	if self.ConfirmBack then self.ConfirmBack.Visible = true end
	pcall(function() game:GetService("GuiService").SelectedObject = p.cancel end)
	return true
end

function EquipPane:CloseConfirm()
	local cs = self.CState
	self.CState = nil
	local f: Frame? = self.Confirm
	if f and f.Visible then f.Visible = false end
	if self.ConfirmBack then self.ConfirmBack.Visible = false end
	if cs and f then
		local GS = game:GetService("GuiService")
		pcall(function()
			local sel = GS.SelectedObject
			if sel and sel:IsDescendantOf(f) then
				GS.SelectedObject = (typeof(cs.focus) == "Instance" and cs.focus.Parent ~= nil) and cs.focus or nil
			end
		end)
	end
end

function EquipPane:ConfirmOpen(): boolean
	return self.CState ~= nil
end

-- a sync changed the owned count of the open item: 0 closes, below n clamps n
function EquipPane:UpdateConfirmOwned(ref: string, owned: number)
	local cs = self.CState
	if not cs or cs.ref ~= ref then return end
	owned = math.floor(tonumber(owned) or 0)
	if owned < 1 then
		self:CloseConfirm()
		return
	end
	cs.owned = owned
	self.CParts.have.Text = "You have " .. tostring(owned)
	self.CParts.stepper.Visible = not cs.weapon and owned > 1
	if self.Confirm then
		self.Confirm:SetAttribute("Owned", owned)
		self.Confirm:SetAttribute("Stepper", self.CParts.stepper.Visible)
	end
	self._setConfirmN(math.min(cs.n, owned))
end

return EquipPane
