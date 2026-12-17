-- EquipLooks (TAG-4, 11 Dec 2026; TAG-4F size fix): builds the on-body look of equipped items, server side (ITEMTAG_DESIGN_V2 §3.3).
-- MainHand usable -> RightHand/RightGripAttachment · spare (either hand) -> UpperTorso/BodyBackAttachment (holster)
-- Head/Body/Legs/Feet/Accessory -> R15 attachments or parts. The usable OffHand shop item (Torch, Hoe, Axe) stays with
-- ToolService.ApplyOffHand (arm pose), placed through EquipLooks.MountOffHand. Every look sits on the rig's own attachment and is sized from ONE
-- whole-body scale per character (Humanoid BodyHeightScale, else model scale; clamped), never from the host part's own mesh,
-- so an item has the same length in hand and on the back on any avatar. Rebuilt from scratch on every call.
local RS = game:GetService("ReplicatedStorage")
local ItemTags = require(RS.Modules.ItemTags)
local WeaponDefs = require(RS.Modules.WeaponDefs)

local EquipLooks = {}
EquipLooks.FOLDER = "EquipLooks"

local SCALE_MIN, SCALE_MAX = 0.8, 1.3
local WEAPON_LEN = 4 -- weapon long side at scale 1, in hand and on the back
local SHOP_LEN = 1.8 -- shop item long side at scale 1, in the left hand (MountOffHand) and on the back
local OUT_GAP = 0.05 -- clearance between a look and the body surface it hangs on

-- part, attachment (nil = part centre), longest side in studs at scale 1 (nil = the item's own length), turn of the
-- long axis, push along the long axis (fraction of length), away from the body (fraction of the look's own depth),
-- flat = lay the look's thinnest side against the body
local MOUNTS = {
	Grip = { part = "RightHand", att = "RightGripAttachment", rot = CFrame.new(), along = 0.35 },
	Back1 = { part = "UpperTorso", att = "BodyBackAttachment", rot = CFrame.Angles(0, 0, math.rad(40)), out = 0.5, flat = true },
	Back2 = { part = "UpperTorso", att = "BodyBackAttachment", rot = CFrame.Angles(0, 0, math.rad(-40)), out = 0.5, flat = true },
	OffGrip = { part = "LeftHand", att = "LeftGripAttachment", rot = CFrame.new(), along = 0.35 },
	Head = { part = "Head", att = "HatAttachment", size = 1.4 },
	Body = { part = "UpperTorso", att = "BodyFrontAttachment", size = 2, out = 0.5 },
	LegsL = { part = "LeftUpperLeg", size = 1.5 }, LegsR = { part = "RightUpperLeg", size = 1.5 },
	FeetL = { part = "LeftFoot", size = 1.1 }, FeetR = { part = "RightFoot", size = 1.1 },
	Accessory = { part = "LowerTorso", att = "WaistBackAttachment", size = 1.5, out = 0.5 },
}
EquipLooks.MOUNTS = MOUNTS

-- one whole-body scale for the character: the Humanoid's BodyHeightScale value alone when it exists (Model:ScaleTo
-- already multiplies it, so GetScale() on top would count the scale twice — TAG-5), else the model's own ScaleTo
-- factor. Not read from part sizes: HumanoidRootPart is 3 studs tall on every live character in this game
local function bodyScale(char: Model): number
	local hum = char:FindFirstChildOfClass("Humanoid")
	local v = hum and hum:FindFirstChild("BodyHeightScale")
	local s = (v and v:IsA("NumberValue") and v.Value > 0) and v.Value or char:GetScale()
	return math.clamp(s, SCALE_MIN, SCALE_MAX)
end
EquipLooks.BodyScale = bodyScale

-- long side at scale 1 for this item on this mount
local function lengthFor(mount, def, id): number
	if mount.size then return mount.size end
	if def and type(def.lookSize) == "number" then return def.lookSize end
	if id and WeaponDefs.Get(id) then return WEAPON_LEN end
	return SHOP_LEN
end

local function sourceFor(def, id)
	local look = def and (def.look or def.id) or id
	for _, folderName in ipairs({ "EquipModels", "ShopModels" }) do
		local f = RS:FindFirstChild(folderName)
		local m = f and look and f:FindFirstChild(look)
		if m then return m end
	end
	local w = workspace:FindFirstChild("Weapon") -- today's weapon models (Mint Sword, Hammer) until EquipModels exists
	return w and def and (w:FindFirstChild(def.name or "") or w:FindFirstChild(def.id or ""))
end

local function placeholder(def)
	local p = Instance.new("Part")
	p.Size = Vector3.new(0.35, 2, 0.35)
	p.Color = (def and typeof(def.color) == "Color3") and def.color or Color3.fromRGB(200, 200, 200)
	p.Material = Enum.Material.SmoothPlastic
	local m = Instance.new("Model"); p.Parent = m; m.PrimaryPart = p
	return m
end

-- rotation that turns the look's longest box axis into its local Y; flat = also turn its thinnest side to local Z
-- returns rotation, long side, depth (side along local Z)
local function longToY(size: Vector3, flat: boolean?)
	local rot, long, w, d
	if size.X >= size.Y and size.X >= size.Z then
		rot, long, w, d = CFrame.Angles(0, 0, -math.pi / 2), size.X, size.Y, size.Z
	elseif size.Z >= size.Y then
		rot, long, w, d = CFrame.Angles(math.pi / 2, 0, 0), size.Z, size.X, size.Y
	else
		rot, long, w, d = CFrame.new(), size.Y, size.X, size.Z
	end
	if flat and w < d then rot, d = rot * CFrame.Angles(0, math.pi / 2, 0), w end
	return rot, long, d
end

-- clone one look and weld it onto the rig; returns the model or nil when the rig lacks the mount part
function EquipLooks.Mount(char, mountName, def, id, folder)
	local mount = MOUNTS[mountName]
	local host = mount and char:FindFirstChild(mount.part)
	if not host or not host:IsA("BasePart") then return nil end
	local att = mount.att and host:FindFirstChild(mount.att)
	local base = (att and att:IsA("Attachment")) and att.WorldCFrame or host.CFrame
	local src = sourceFor(def, id)
	local vis = src and src:Clone() or placeholder(def)
	if vis:IsA("BasePart") then
		local m = Instance.new("Model"); vis.Parent = m; m.PrimaryPart = vis; vis = m
	end
	for _, d in ipairs(vis:GetDescendants()) do
		if d:IsA("BasePart") then
			d.Anchored = false; d.CanCollide = false; d.CanQuery = false; d.CanTouch = false; d.Massless = true
		elseif d:IsA("LuaSourceContainer") or d:IsA("ProximityPrompt") or d:IsA("BillboardGui") or d:IsA("ClickDetector") then
			d:Destroy()
		end
	end
	local _, size0 = vis:GetBoundingBox()
	local maxDim = math.max(size0.X, size0.Y, size0.Z)
	if maxDim > 0.01 then vis:ScaleTo(vis:GetScale() * (lengthFor(mount, def, id) * bodyScale(char) / maxDim)) end
	local boxCF, size = vis:GetBoundingBox()
	local rot, long, depth = longToY(size, mount.flat)
	local canon = boxCF * rot
	local target = (base * (mount.rot or CFrame.new())) * CFrame.new(0, long * (mount.along or 0), 0)
	if mount.out then target = target + base.LookVector * -(depth * mount.out + OUT_GAP) end
	vis:PivotTo(target * canon:Inverse() * vis:GetPivot())
	for _, d in ipairs(vis:GetDescendants()) do
		if d:IsA("BasePart") then
			local w = Instance.new("WeldConstraint")
			w.Part0 = host; w.Part1 = d; w.Parent = d
		end
	end
	vis.Name = mountName .. "_" .. tostring(id)
	vis:SetAttribute("EquipLook", mountName)
	vis.Parent = folder
	return vis
end

-- usable OffHand shop item in the left hand (TAG-5): same source, length and body scale as its back look;
-- ToolService.ApplyOffHand keeps the arm pose and calls this with its own container
function EquipLooks.MountOffHand(char, def, id, container, name)
	local vis = EquipLooks.Mount(char, "OffGrip", def, id, container)
	if vis then vis.Name = name end
	return vis
end

-- slot -> mount names for one equipped def (spares go to the back; the usable OffHand shop item is ToolService's)
local function mountsFor(def, slot, isShop)
	if slot == "MainHand" or slot == "OffHand" then
		if ItemTags.IsSpareIn(def, slot) then return { "Back" } end
		if slot == "MainHand" then return { "Grip" } end
		return isShop and {} or { "OffGrip" }
	end
	if slot == "Legs" then return { "LegsL", "LegsR" } end
	if slot == "Feet" then return { "FeetL", "FeetR" } end
	if slot == "Accessory1" or slot == "Accessory2" then return { "Accessory" } end
	return { slot }
end

-- in-hand mounts follow the selected hand (TAG-6-FIX4b): no hand selected = no look in either hand. Server-built,
-- so every client sees the hand empty; the item stays in its slot and saved data is not touched
local HAND_MOUNTS = { Grip = true, OffGrip = true }
EquipLooks.HAND_MOUNTS = HAND_MOUNTS

-- equipped ref -> def, id, uid (uid only for weapon copies)
local function resolve(ref, weapons)
	if type(ref) ~= "string" then return nil, nil, nil end
	local uid = string.match(ref, "^w:(%w+)$")
	local id = uid and (type(weapons) == "table" and weapons[uid] and weapons[uid].d) or string.match(ref, "^shop:(.+)$")
	local def = uid and id and WeaponDefs.Get(id) or ItemTags.Get(ref)
	return def, id, uid
end

-- equip = profile.Equipment, weapons = profile.Weapons; handsShown = false leaves the in-hand mounts out
-- (nil = shown, for rigs with no selected hand); returns the number of looks built
function EquipLooks.Build(char, equip, weapons, handsShown)
	if not char then return 0 end
	local old = char:FindFirstChild(EquipLooks.FOLDER)
	if old then old:Destroy() end
	if type(equip) ~= "table" then return 0 end
	local folder = Instance.new("Folder")
	folder.Name = EquipLooks.FOLDER
	local n, backs = 0, 0
	for _, slot in ipairs(ItemTags.SLOTS) do
		local def, id, uid = resolve(equip[slot], weapons)
		if def then
			for _, m in ipairs(mountsFor(def, slot, uid == nil)) do
				if m == "Back" then backs += 1; m = (backs == 1) and "Back1" or "Back2" end
				if (handsShown ~= false or not HAND_MOUNTS[m]) and EquipLooks.Mount(char, m, def, id, folder) then n += 1 end
			end
		end
	end
	folder.Parent = char
	return n
end

-- draw / stow: clear the in-hand looks and, when shown, mount them again from the current slots; every other look
-- stays as built. Returns the number of in-hand looks now on the body
function EquipLooks.SetHands(char, equip, weapons, shown)
	local folder = char and char:FindFirstChild(EquipLooks.FOLDER)
	if not folder then return 0 end
	for _, c in ipairs(folder:GetChildren()) do
		if HAND_MOUNTS[c:GetAttribute("EquipLook")] then c:Destroy() end
	end
	if not shown or type(equip) ~= "table" then return 0 end
	local n = 0
	for _, slot in ipairs({ "MainHand", "OffHand" }) do
		local def, id, uid = resolve(equip[slot], weapons)
		if def then
			for _, m in ipairs(mountsFor(def, slot, uid == nil)) do
				if HAND_MOUNTS[m] and EquipLooks.Mount(char, m, def, id, folder) then n += 1 end
			end
		end
	end
	return n
end

-- EUI5-FIX5 (17 Dec 2026): display-only copies of the Workspace.Weapon models in RS.EquipModels, named by def.look,
-- so the client (InventoryController weaponTemplate step 1) and sourceFor find them while Workspace.Weapon is not
-- streamed in. Workspace.Weapon itself is never moved or changed. Idempotent: a copy that already exists is kept.
function EquipLooks.PublishWeaponModels(): number
	local w = workspace:FindFirstChild("Weapon")
	if not w then
		warn("[EquipLooks] Workspace.Weapon missing; RS.EquipModels not filled")
		return 0
	end
	local folder = RS:FindFirstChild("EquipModels")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "EquipModels"
		folder.Parent = RS
	end
	local lookOf = {}
	for _, d in ipairs(WeaponDefs.List) do
		lookOf[d.name] = d.look
		lookOf[d.id] = d.look
	end
	local n = 0
	for _, m in ipairs(w:GetChildren()) do
		local key = lookOf[m.Name] or m.Name
		local c = m:IsA("Model") and not folder:FindFirstChild(key) and m:Clone() or nil
		if c then
			c.Name = key
			for _, d in ipairs(c:GetDescendants()) do
				if d:IsA("LuaSourceContainer") then
					d:Destroy()
				elseif d:IsA("BasePart") then
					d.Anchored = true; d.CanCollide = false; d.CanTouch = false; d.CanQuery = false
				end
			end
			c.Parent = folder
			n += 1
		end
	end
	return n
end
EquipLooks.PublishWeaponModels()

return EquipLooks
