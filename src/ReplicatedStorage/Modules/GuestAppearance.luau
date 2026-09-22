-- GuestAppearance: สร้าง HumanoidDescription ตามธีมลูกค้าแต่ละประเภท (สีล้วน ไม่พึ่ง asset ภายนอกที่ไม่แน่นอน)
local GuestAppearance = {}

local PALETTES = {
    normal = {
        skin  = { Color3.fromRGB(255,224,189), Color3.fromRGB(240,200,160), Color3.fromRGB(200,150,120) },
        shirt = { Color3.fromRGB(130,180,255), Color3.fromRGB(100,160,240), Color3.fromRGB(150,200,255) },
        pants = { Color3.fromRGB(60,70,90), Color3.fromRGB(80,90,110) },
        baseHeight = 0.90, heightVar = 0.10,
    },
    vip = {
        skin  = { Color3.fromRGB(255,224,189), Color3.fromRGB(240,200,160) },
        shirt = { Color3.fromRGB(255,215,60), Color3.fromRGB(230,190,40), Color3.fromRGB(255,230,120) },
        pants = { Color3.fromRGB(40,40,45), Color3.fromRGB(60,55,50) },
        baseHeight = 0.98, heightVar = 0.06,
    },
    premium = {
        skin  = { Color3.fromRGB(255,224,189), Color3.fromRGB(240,200,160) },
        shirt = { Color3.fromRGB(200,120,255), Color3.fromRGB(180,100,240), Color3.fromRGB(220,150,255) },
        pants = { Color3.fromRGB(30,20,40), Color3.fromRGB(50,35,60) },
        baseHeight = 1.02, heightVar = 0.05,
    },
    -- ===== เติม 4 ชนิดที่เหลือ (chunk 4 · 2026-09-20) =====
    -- ก่อนหน้านี้ backpacker/business/couple/celebrity ไม่มีคีย์ จึงตกไปใช้ชุด normal ทั้งหมด
    -- (`PALETTES[typeId] or PALETTES.normal` ด้านล่าง) ⇒ ลูกค้า 4 ใน 7 ชนิดหน้าตาเหมือนกันเป๊ะ
    -- สีเสื้อยึดจากสีที่ GuestDefs ประกาศไว้แล้วต่อชนิด เพื่อให้ป้ายชื่อเหนือหัวกับตัวลูกค้าสีเดียวกัน
    backpacker = {   -- GuestDefs:12 color=(150,220,150) เขียวอ่อน · นักเดินทางประหยัด ตัวเล็กกว่าเฉลี่ย
        skin  = { Color3.fromRGB(255,224,189), Color3.fromRGB(240,200,160), Color3.fromRGB(200,150,120) },
        shirt = { Color3.fromRGB(150,220,150), Color3.fromRGB(120,200,130), Color3.fromRGB(175,235,175) },
        pants = { Color3.fromRGB(120,90,60), Color3.fromRGB(95,70,45) },   -- กางเกงน้ำตาลลุยทาง
        baseHeight = 0.88, heightVar = 0.10,
    },
    business = {     -- GuestDefs:18 color=(120,140,170) เทาน้ำเงิน · สูททำงาน ทรงสูงเรียบ
        skin  = { Color3.fromRGB(255,224,189), Color3.fromRGB(240,200,160), Color3.fromRGB(200,150,120) },
        shirt = { Color3.fromRGB(120,140,170), Color3.fromRGB(100,120,150), Color3.fromRGB(145,160,190) },
        pants = { Color3.fromRGB(35,40,55), Color3.fromRGB(50,55,70) },
        baseHeight = 0.96, heightVar = 0.06,
    },
    couple = {       -- GuestDefs:21 color=(255,150,190) ชมพู · เกิดเป็นคู่ (spawnPartner) ให้สีชุดเดียวกันทั้งสองตัว
        skin  = { Color3.fromRGB(255,224,189), Color3.fromRGB(240,200,160), Color3.fromRGB(200,150,120) },
        shirt = { Color3.fromRGB(255,150,190), Color3.fromRGB(240,125,170), Color3.fromRGB(255,180,210) },
        pants = { Color3.fromRGB(235,235,240), Color3.fromRGB(200,200,215) },   -- ชุดอ่อนทั้งตัว
        baseHeight = 0.93, heightVar = 0.07,
    },
    celebrity = {    -- GuestDefs:33 color=(255,90,90) แดง · เปลี่ยนแค่สี/ส่วนสูง พฤติกรรม class="vip"/fallback="direct", stdMinGrade=8 (GuestDefs:36) คงเดิมทุกตัวอักษร
        skin  = { Color3.fromRGB(255,224,189), Color3.fromRGB(240,200,160) },
        shirt = { Color3.fromRGB(255,90,90), Color3.fromRGB(230,60,60), Color3.fromRGB(255,120,120) },
        pants = { Color3.fromRGB(25,25,30), Color3.fromRGB(45,40,45) },
        baseHeight = 1.00, heightVar = 0.05,
    },
}

local function pick(list) return list[math.random(1, #list)] end

function GuestAppearance.CreateDescription(typeId)
    local pal = PALETTES[typeId] or PALETTES.normal
    local hd = Instance.new("HumanoidDescription")

    local skin  = pick(pal.skin)
    local shirt = pick(pal.shirt)
    local pants = pick(pal.pants)

    hd.HeadColor     = skin
    hd.LeftArmColor  = skin
    hd.RightArmColor = skin
    hd.TorsoColor    = shirt
    hd.LeftLegColor  = pants
    hd.RightLegColor = pants

    hd.HeightScale    = pal.baseHeight + math.random() * pal.heightVar
    hd.WidthScale     = 0.95 + math.random() * 0.08
    hd.HeadScale      = 0.96 + math.random() * 0.06
    hd.BodyTypeScale  = math.random() * 0.25

    return hd
end

-- ===== Accessory แบบ procedural (สร้างจาก Part ล้วน ไม่พึ่ง asset id ภายนอก) =====
local function makeHat(color, accentColor, height)
    local acc = Instance.new("Accessory")
    acc.Name = "GuestHat"
    acc.AccessoryType = Enum.AccessoryType.Hat

    local handle = Instance.new("Part")
    handle.Name = "Handle"
    handle.Size = Vector3.new(1.1, height, 1.1)
    handle.Color = color
    handle.Material = Enum.Material.SmoothPlastic
    handle.CanCollide = false
    handle.Massless = true
    handle.TopSurface = Enum.SurfaceType.Smooth
    handle.BottomSurface = Enum.SurfaceType.Smooth

    local att = Instance.new("Attachment")
    att.Name = "HatAttachment"
    att.Position = Vector3.new(0, -height/2, 0)
    att.Parent = handle

    if accentColor then
        local gem = Instance.new("Part")
        gem.Name = "Accent"
        gem.Shape = Enum.PartType.Ball
        gem.Size = Vector3.new(0.5, 0.5, 0.5)
        gem.Color = accentColor
        gem.Material = Enum.Material.Neon
        gem.CanCollide = false
        gem.Massless = true
        gem.CFrame = handle.CFrame * CFrame.new(0, height/2 + 0.15, 0)
        gem.Parent = acc
        local weld = Instance.new("WeldConstraint")
        weld.Part0 = handle; weld.Part1 = gem; weld.Parent = gem
    end

    handle.Parent = acc
    return acc
end

local function makeNeckwear(color, isBow)
    local acc = Instance.new("Accessory")
    acc.Name = "GuestNeckwear"
    acc.AccessoryType = Enum.AccessoryType.Neck

    local handle = Instance.new("Part")
    handle.Name = "Handle"
    handle.Size = isBow and Vector3.new(0.9, 0.35, 0.3) or Vector3.new(0.35, 1.1, 0.15)
    handle.Color = color
    handle.Material = Enum.Material.SmoothPlastic
    handle.CanCollide = false
    handle.Massless = true

    local att = Instance.new("Attachment")
    att.Name = "NeckAttachment"
    att.Position = Vector3.new(0, isBow and 0 or -0.4, 0.1)
    att.Parent = handle

    handle.Parent = acc
    return acc
end

local ACCESSORY_BUILDERS = {
    normal = function()
        return { makeHat(Color3.fromRGB(90,140,220), nil, 0.55) }
    end,
    vip = function()
        return {
            makeHat(Color3.fromRGB(230,190,40), nil, 1.0),
            makeNeckwear(Color3.fromRGB(230,190,40), true),
        }
    end,
    premium = function()
        return {
            makeHat(Color3.fromRGB(150,60,220), Color3.fromRGB(255,215,60), 1.1),
            makeNeckwear(Color3.fromRGB(255,215,60), true),
        }
    end,
    -- ===== เติม 4 ชนิดที่เหลือ (chunk 4 · 2026-09-20) — ใช้ตัวสร้างเดิม makeHat/makeNeckwear ไม่เพิ่มตัวใหม่ =====
    backpacker = function()
        return { makeHat(Color3.fromRGB(110,175,110), nil, 0.5) }   -- หมวกเดินป่าเตี้ย สีเดียวกับเสื้อ
    end,
    business = function()
        return { makeNeckwear(Color3.fromRGB(45,60,105), false) }   -- เนคไท (isBow=false) ไม่ใส่หมวก
    end,
    couple = function()
        return { makeNeckwear(Color3.fromRGB(255,150,190), true) }  -- โบว์ชมพู เข้าชุดกับเสื้อ
    end,
    celebrity = function()
        return {
            makeHat(Color3.fromRGB(200,60,60), Color3.fromRGB(255,215,60), 1.2),   -- หมวกทรงสูง + Accent นีออนทอง
            makeNeckwear(Color3.fromRGB(255,215,60), true),
        }
    end,
}

function GuestAppearance.CreateAccessories(typeId)
    local builder = ACCESSORY_BUILDERS[typeId] or ACCESSORY_BUILDERS.normal
    local ok, result = pcall(builder)
    if ok then return result end
    return {}
end

return GuestAppearance
