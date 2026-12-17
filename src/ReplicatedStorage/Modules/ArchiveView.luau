-- ArchiveView — หน้า Archive (Inventory v2 S6) · ใช้ร่วมกัน: ปุ่มในกระเป๋า (S7) + ปุ่มที่ Craft Table (S9)
-- client-only · สร้าง PlayerGui.ArchiveUI ครั้งเดียวต่อ client · ฟัง SyncCraftBook เอง · ไม่มี remote ใหม่
-- API: Open(from, onBack?) · Close() · Count() → learned, total · Changed (BindableEvent: :Fire(learned, total) หลังทุก Sync)
-- test hook (Studio เท่านั้น): attribute __TestOpen บน ArchiveUI = "Inventory" / "CraftTable" ⇒ Open · false ⇒ Close
-- (S7) attribute __TestViewportX (number > 0) บน ArchiveUI = ใช้แทน ViewportSize.X ใน applyLayout · ลบ/0 = กลับใช้ค่าจริง · Studio เท่านั้น
local RunService = game:GetService("RunService")
if not RunService:IsClient() then
	error("ArchiveView is client-only")
end

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Modules = script.Parent
local RemotesM = Modules:WaitForChild("Remotes", 10)
local BlueprintDefsM = Modules:WaitForChild("BlueprintDefs", 10)
if not (RemotesM and BlueprintDefsM) then
	error("[ArchiveView] ไม่พบ Modules.Remotes / Modules.BlueprintDefs")
end
local Remotes = require(RemotesM)
local BlueprintDefs = require(BlueprintDefsM)

type From = "Inventory" | "CraftTable"

local ArchiveView = {}
ArchiveView.Changed = Instance.new("BindableEvent")

local DISPLAY_ORDER = 101   -- InventoryUI = CraftUI = 100 (อ่านจาก StarterGui 11 ต.ค.) ⇒ +1
local MOBILE_W = 700        -- ViewportSize.X < 700 = มือถือ (แบบเต็มความสูง)
local SELF_VIEW_CLEAR_X = 192 -- EUI4B-FIX3: phone Self View box (CoreGui, top-left) reaches about x 178, +12 margin
local DESK_W, DESK_H = 460, 540

local COL = {
	bg = Color3.fromRGB(28, 30, 38), card = Color3.fromRGB(40, 43, 53), cardLocked = Color3.fromRGB(34, 36, 45),
	stroke = Color3.fromRGB(70, 75, 90), field = Color3.fromRGB(46, 49, 61), white = Color3.new(1, 1, 1),
	title = Color3.fromRGB(255, 225, 130), green = Color3.fromRGB(70, 170, 90), learnedSub = Color3.fromRGB(168, 245, 187),
	lockedTitle = Color3.fromRGB(138, 144, 176), lockedSub = Color3.fromRGB(108, 117, 125),
	pink = Color3.fromRGB(255, 0, 127), back = Color3.fromRGB(70, 130, 210),
	close = Color3.fromRGB(180, 60, 60), muted = Color3.fromRGB(150, 155, 170),
}
local ICON = {
	Sweet = "🍭", Bone = "🦴", Duck = "🦆", Cosmic = "🌌", Garden = "🌷",
	Beach = "🏖️", Mushroom = "🍄", Cookie = "🍪", Glass = "🔮",
}

-- state ระดับโมดูล (require ซ้ำจาก controller ไหนก็ได้ตารางเดิม)
local learned: { [string]: boolean }? = nil      -- nil = ยังไม่ได้ Sync แรก ⇒ "Loading…"
local firstLearned: { [string]: boolean }? = nil -- snapshot ตอน Sync แรก ⇒ ใช้ตัดสิน NEW (ไม่เซฟ)
local openFrom: From? = nil
local openBack: (() -> ())? = nil
local query = ""
local isMobile = false

-- ===== ScreenGui (ครั้งเดียว) =====
local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local stale = playerGui:FindFirstChild("ArchiveUI")
if stale then
	stale:Destroy()   -- ของค้างจากสภาพแวดล้อมเก่า ⇒ สร้างใหม่ให้เหลือชุดเดียว
end

local gui = Instance.new("ScreenGui")
gui.Name = "ArchiveUI"; gui.ResetOnSpawn = false; gui.DisplayOrder = DISPLAY_ORDER
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling; gui.IgnoreGuiInset = false

local function corner(p: Instance, r: number)
	local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, r); c.Parent = p
end
local function maxText(p: Instance, n: number)
	local c = Instance.new("UITextSizeConstraint"); c.MaxTextSize = n; c.Parent = p
end
local function label(parent: Instance, name: string, font: Enum.Font, color: Color3, maxSize: number): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name; l.BackgroundTransparency = 1; l.Font = font; l.TextScaled = true; l.TextColor3 = color
	l.Text = ""; l.Parent = parent
	maxText(l, maxSize)
	return l
end

local panel = Instance.new("Frame")
panel.Name = "Panel"; panel.AnchorPoint = Vector2.new(0.5, 0.5); panel.Position = UDim2.fromScale(0.5, 0.5)
panel.Size = UDim2.fromOffset(DESK_W, DESK_H); panel.BackgroundColor3 = COL.bg; panel.BorderSizePixel = 0
panel.Visible = false; panel.Parent = gui
corner(panel, 16)
do
	local st = Instance.new("UIStroke"); st.Color = COL.stroke; st.Thickness = 1.5; st.Parent = panel
	local p = Instance.new("UIPadding")
	p.PaddingTop = UDim.new(0, 14); p.PaddingBottom = UDim.new(0, 12); p.PaddingLeft = UDim.new(0, 14); p.PaddingRight = UDim.new(0, 14)
	p.Parent = panel
end
local sizeCap = Instance.new("UISizeConstraint"); sizeCap.Parent = panel
local scale = Instance.new("UIScale"); scale.Parent = panel

-- ===== หัว: ← Back · 📚 Archive · ✕ =====
local backBtn = Instance.new("TextButton")
backBtn.Name = "Back"; backBtn.Size = UDim2.fromOffset(84, 30); backBtn.BackgroundColor3 = COL.back; backBtn.BorderSizePixel = 0
backBtn.Font = Enum.Font.GothamBold; backBtn.TextScaled = true; backBtn.TextColor3 = COL.white; backBtn.Text = "← Back"
backBtn.Parent = panel
corner(backBtn, 8); maxText(backBtn, 14)

local titleLbl = label(panel, "Title", Enum.Font.GothamBold, COL.title, 20)
titleLbl.AnchorPoint = Vector2.new(0.5, 0); titleLbl.Position = UDim2.new(0.5, 0, 0, 1); titleLbl.Size = UDim2.new(1, -200, 0, 28)
titleLbl.Text = "📚 Archive"

local closeBtn = Instance.new("TextButton")
closeBtn.Name = "Close"; closeBtn.AnchorPoint = Vector2.new(1, 0); closeBtn.Position = UDim2.new(1, 0, 0, 0)
closeBtn.Size = UDim2.fromOffset(30, 30); closeBtn.BackgroundColor3 = COL.close; closeBtn.BorderSizePixel = 0
closeBtn.Font = Enum.Font.GothamBold; closeBtn.TextScaled = true; closeBtn.TextColor3 = COL.white; closeBtn.Text = "✕"
closeBtn.Parent = panel
corner(closeBtn, 8); maxText(closeBtn, 16)

-- ===== แถวค้นหา + ตัวนับ =====
local search = Instance.new("TextBox")
search.Name = "Search"; search.Position = UDim2.fromOffset(0, 40); search.BackgroundColor3 = COL.field; search.BorderSizePixel = 0
search.Font = Enum.Font.Gotham; search.TextScaled = true; search.TextColor3 = COL.white; search.PlaceholderColor3 = COL.muted
search.TextXAlignment = Enum.TextXAlignment.Left; search.ClearTextOnFocus = false; search.Text = ""; search.Parent = panel
corner(search, 8); maxText(search, 14)
do
	local p = Instance.new("UIPadding"); p.PaddingLeft = UDim.new(0, 8); p.PaddingRight = UDim.new(0, 8); p.Parent = search
end

local counter = label(panel, "Counter", Enum.Font.GothamBold, COL.white, 14)
counter.AnchorPoint = Vector2.new(1, 0); counter.Position = UDim2.new(1, 0, 0, 40)
counter.TextXAlignment = Enum.TextXAlignment.Right

-- ===== กริด 9 การ์ด =====
local grid = Instance.new("ScrollingFrame")
grid.Name = "Grid"; grid.Position = UDim2.fromOffset(0, 82); grid.Size = UDim2.new(1, 0, 1, -82)
grid.BackgroundTransparency = 1; grid.BorderSizePixel = 0; grid.ScrollBarThickness = 4
grid.CanvasSize = UDim2.new(); grid.AutomaticCanvasSize = Enum.AutomaticSize.Y; grid.Parent = panel
local gridLayout = Instance.new("UIGridLayout")
gridLayout.CellPadding = UDim2.fromOffset(8, 8); gridLayout.SortOrder = Enum.SortOrder.LayoutOrder; gridLayout.Parent = grid
do
	local p = Instance.new("UIPadding"); p.PaddingTop = UDim.new(0, 2); p.PaddingLeft = UDim.new(0, 2); p.PaddingRight = UDim.new(0, 6); p.Parent = grid
end

local status = label(panel, "Status", Enum.Font.GothamMedium, COL.muted, 16)
status.Position = UDim2.fromOffset(0, 96); status.Size = UDim2.new(1, 0, 0, 40); status.TextWrapped = true

type Card = { bp: any, title: string, frame: Frame, stroke: UIStroke, icon: TextLabel, name: TextLabel, sub: TextLabel, check: TextLabel, tag: TextLabel }
local cards: { Card } = {}

for i, bp in ipairs(BlueprintDefs.List) do
	local f = Instance.new("Frame")
	f.Name = "Card_" .. bp.zone; f.LayoutOrder = i; f.BackgroundColor3 = COL.card; f.BorderSizePixel = 0; f.Parent = grid
	corner(f, 12)
	local st = Instance.new("UIStroke"); st.Thickness = 2; st.Color = COL.stroke; st.Parent = f

	local icon = label(f, "Icon", Enum.Font.GothamBold, COL.white, 30)
	icon.AnchorPoint = Vector2.new(0.5, 0); icon.Position = UDim2.new(0.5, 0, 0.12, 0); icon.Size = UDim2.new(1, -16, 0.34, 0)
	local name = label(f, "Name", Enum.Font.GothamBold, COL.white, 14)
	name.AnchorPoint = Vector2.new(0.5, 0); name.Position = UDim2.new(0.5, 0, 0.5, 0); name.Size = UDim2.new(1, -10, 0.17, 0)
	name.Text = bp.zone .. " Zone"
	local sub = label(f, "Sub", Enum.Font.Gotham, COL.learnedSub, 11)
	sub.AnchorPoint = Vector2.new(0.5, 0); sub.Position = UDim2.new(0.5, 0, 0.7, 0); sub.Size = UDim2.new(1, -10, 0.13, 0)

	local check = label(f, "Check", Enum.Font.GothamBold, COL.white, 14)
	check.AnchorPoint = Vector2.new(1, 0); check.Position = UDim2.new(1, -6, 0, 6); check.Size = UDim2.fromOffset(20, 20)
	check.BackgroundTransparency = 0; check.BackgroundColor3 = COL.green; check.Text = "✓"
	corner(check, 10)

	local tag = label(f, "Tag", Enum.Font.GothamBold, COL.white, 10)
	tag.Position = UDim2.fromOffset(6, 6); tag.Size = UDim2.fromOffset(52, 16); tag.BackgroundTransparency = 0
	corner(tag, 6)

	table.insert(cards, { bp = bp, title = bp.zone .. " Zone", frame = f, stroke = st, icon = icon, name = name, sub = sub, check = check, tag = tag })
end

-- ===== นับ / วาด =====
function ArchiveView.Count(): (number, number)
	local n = 0
	if learned then
		for _, bp in ipairs(BlueprintDefs.List) do
			if learned[bp.id] then n += 1 end
		end
	end
	return n, #BlueprintDefs.List
end

local function render()
	local n, total = ArchiveView.Count()
	counter.Text = isMobile and ("🛡️ %d / %d"):format(n, total) or ("🛡️ Learned %d / %d zones"):format(n, total)
	if learned == nil then
		for _, c in ipairs(cards) do c.frame.Visible = false end
		status.Text = "Loading…"; status.Visible = true
		return
	end
	local q = string.lower((string.gsub(query, "^%s*(.-)%s*$", "%1")))
	local shown = 0
	for _, c in ipairs(cards) do
		local id = c.bp.id
		local has = learned[id] == true
		local isNew = has and not (firstLearned and firstLearned[id])
		local match = q == "" or string.find(string.lower(c.title), q, 1, true) ~= nil
		c.frame.Visible = match
		if match then shown += 1 end

		c.frame.BackgroundColor3 = has and COL.card or COL.cardLocked
		c.stroke.Color = isNew and COL.pink or COL.stroke
		c.icon.Text = has and (ICON[c.bp.zone] or "📜") or "🔒"
		c.name.TextColor3 = has and COL.white or COL.lockedTitle
		c.sub.Text = has and "Zone unlocked" or "Not learned yet"
		c.sub.TextColor3 = has and COL.learnedSub or COL.lockedSub
		c.sub.Visible = not (isMobile and has)   -- มือถือ (⑦): การ์ดที่เรียนแล้วไม่มีบรรทัดรอง
		c.check.Visible = has
		if isNew then
			c.tag.Text = "NEW"; c.tag.BackgroundColor3 = COL.pink; c.tag.Visible = true
		else
			c.tag.Visible = false
		end
	end
	if shown == 0 then
		status.Text = ('No zones match "%s".'):format(query); status.Visible = true
	else
		status.Visible = false
	end
end

-- ===== ขนาดตามจอ (desktop = กล่องคงที่ + UIScale หดเมื่อจอเตี้ย · มือถือ = เต็มความสูง) =====
local camConn: RBXScriptConnection? = nil
local function applyLayout()
	local cam = Workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
	local testX = RunService:IsStudio() and tonumber(gui:GetAttribute("__TestViewportX")) or nil
	if testX and testX > 0 then vp = Vector2.new(testX, vp.Y) end
	isMobile = vp.X < MOBILE_W
	panel.AnchorPoint = Vector2.new(0.5, 0.5); panel.Position = UDim2.fromScale(0.5, 0.5)
	if isMobile then
		-- EUI4B-FIX3: left edge clear of the phone Self View box (x < 192), right edge clear of the jump zone (vp.X - 103, same as the bag window)
		local left, right = SELF_VIEW_CLEAR_X, vp.X - 103
		panel.AnchorPoint = Vector2.new(0, 0.5); panel.Position = UDim2.new(0, left, 0.5, 0)
		panel.Size = UDim2.new(0, math.min(520, right - left), 1, -16)
		sizeCap.MaxSize = Vector2.new(520, math.huge)
		scale.Scale = 1
		gridLayout.CellSize = UDim2.new(1 / 3, -6, 0, 96)
		search.PlaceholderText = "🔍 Search blueprints…"
		search.Size = UDim2.new(1, -86, 0, 32); counter.Size = UDim2.fromOffset(78, 32)
	else
		panel.Size = UDim2.fromOffset(DESK_W, DESK_H)
		sizeCap.MaxSize = Vector2.new(math.huge, math.huge)
		scale.Scale = math.clamp((vp.Y - 40) / DESK_H, 0.6, 1)
		gridLayout.CellSize = UDim2.new(1 / 3, -8, 0, 124)
		search.PlaceholderText = "🔍 Search zone blueprints…"
		search.Size = UDim2.new(1, -184, 0, 32); counter.Size = UDim2.fromOffset(176, 32)
	end
	render()
end
local function bindCamera()
	if camConn then camConn:Disconnect(); camConn = nil end
	local cam = Workspace.CurrentCamera
	if cam then camConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(applyLayout) end
	applyLayout()
end
Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindCamera)

-- ===== API =====
function ArchiveView.Open(from: From, onBack: (() -> ())?)
	if from ~= "Inventory" and from ~= "CraftTable" then
		warn(("[ArchiveView] Open: from ไม่ถูกต้อง (%s)"):format(tostring(from)))
		return
	end
	openFrom = from
	openBack = (type(onBack) == "function") and onBack or nil
	panel.Visible = true
	render()
end

function ArchiveView.Close()
	panel.Visible = false
	openFrom, openBack = nil, nil
	search:ReleaseFocus()
end

function ArchiveView.IsOpen(): boolean
	return panel.Visible
end

backBtn.MouseButton1Click:Connect(function()
	local cb = openBack
	ArchiveView.Close()
	if cb then task.spawn(cb) end
end)
closeBtn.MouseButton1Click:Connect(ArchiveView.Close)
search:GetPropertyChangedSignal("Text"):Connect(function()
	query = search.Text
	render()
end)

-- ตาย/เกิดใหม่ = ปิดเอง (แพทเทิร์นเดียวกับ CraftController)
do
	local m = Modules:FindFirstChild("UILifecycle")
	if m then
		local ok, mod = pcall(require, m)
		if ok and type(mod) == "table" and type(mod.bindClose) == "function" then mod.bindClose(ArchiveView.Close) end
	end
end
-- TAG-6-FIX6 W: Archive is a modal window too (same lock as Inventory); the bag / craft panel hides while Archive is open
do
	local m = Modules:FindFirstChild("ModalLock")
	if m then
		local ok, ModalLock = pcall(require, m)
		if ok and type(ModalLock) == "table" and type(ModalLock.watch) == "function" then ModalLock.watch("Archive", panel, ArchiveView.Close) end
	end
end

if RunService:IsStudio() then
	gui:GetAttributeChangedSignal("__TestOpen"):Connect(function()
		local v = gui:GetAttribute("__TestOpen")
		if v == "Inventory" or v == "CraftTable" then
			ArchiveView.Open(v)
		elseif v == false then
			ArchiveView.Close()
		end
	end)
	gui:GetAttributeChangedSignal("__TestViewportX"):Connect(applyLayout)
end

-- ===== ข้อมูล: SyncCraftBook { learned = {[bp_zone_<Zone>] = true}, blueprints = {...} } =====
local function onCraftBook(t: any)
	if type(t) ~= "table" then return end
	local src = (type(t.learned) == "table") and t.learned or {}
	local nextLearned: { [string]: boolean } = {}
	for _, bp in ipairs(BlueprintDefs.List) do
		if src[bp.id] == true then nextLearned[bp.id] = true end
	end
	if firstLearned == nil then
		firstLearned = table.clone(nextLearned)
	end
	learned = nextLearned
	render()
	ArchiveView.Changed:Fire(ArchiveView.Count())
end

gui.Parent = playerGui
bindCamera()

-- remote ดึงใน task.spawn ⇒ require ไม่บล็อก controller ที่เรียก
task.spawn(function()
	local sync = Remotes.get("SyncCraftBook", 15)
	if not sync then
		warn("[ArchiveView] ไม่มี SyncCraftBook — หน้า Archive จะค้าง \"Loading…\"")
		return
	end
	sync.OnClientEvent:Connect(onCraftBook)
	local pull = Remotes.get("RequestCraftBookSync", 15)
	if pull then pull:FireServer() end   -- ขอ 1 ครั้งหลังผูกตัวฟังแล้ว กัน push ตอนโหลดหลุด
end)

return ArchiveView
