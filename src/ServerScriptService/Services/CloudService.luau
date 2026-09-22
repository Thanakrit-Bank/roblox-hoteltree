-- CloudService: ก้อนเมฆลอยซ้าย→ขวาช้าๆ สุ่มกระจาย + กลไกดูดผู้เล่นติดกลางเมฆ
local Players     = game:GetService("Players")
local RunService  = game:GetService("RunService")
local RS          = game:GetService("ReplicatedStorage")
local Config      = require(RS.Modules.Config)

local CloudService = {}

local clouds      = {}   -- { {model=, center=Vector3, radiusXZ=, radiusY=}, ... }
local contactTime = {}   -- [cloud] = { [player] = seconds }
local captured    = {}   -- [player] = true (กำลังถูกดูด/คูลดาวน์ ไม่ให้เมฆอื่นดูดซ้ำ)

-- สุ่มความสูงของก้อนเมฆในช่วง CloudHeightMin..Max (แต่ละก้อนไม่เท่ากัน — ดูเป็นชั้นเมฆธรรมชาติ)
local function randomCloudY()
	return math.random(Config.CloudHeightMin or 800, Config.CloudHeightMax or 1100)
end

-- สร้างโมเดลก้อนเมฆ (คลัสเตอร์ลูกกลมสีขาวโปร่งใสขุ่น)
local function makeCloudModel(scale)
	scale = scale or 1
	local model = Instance.new("Model")
	model.Name = "Cloud"

	-- ชิ้นกลาง (มองไม่เห็น ใช้เป็นจุดอ้างอิง/pivot)
	local center = Instance.new("Part")
	center.Name = "Center"; center.Shape = Enum.PartType.Ball
	center.Size = Vector3.new(2,2,2); center.Transparency = 1
	center.Anchored = true; center.CanCollide = false; center.CanQuery = false; center.CanTouch = false
	center.Parent = model
	model.PrimaryPart = center

	-- ลูกกลมพองฟู (offset จาก origin)
	local puffs = {
		{Vector3.new(0,0,0),   16}, {Vector3.new(-8,-1,2),  11}, {Vector3.new(8,-1,-2), 12},
		{Vector3.new(-4,2,-4), 10}, {Vector3.new(5,2,4),    10}, {Vector3.new(0,-2,6),   9},
		{Vector3.new(-11,0,-3), 8}, {Vector3.new(11,1,3),    8},
	}
	for _, p in ipairs(puffs) do
		local d = p[2] * scale
		local b = Instance.new("Part")
		b.Shape = Enum.PartType.Ball
		b.Size = Vector3.new(d, d * 0.72, d)
		b.Position = p[1] * scale
		b.Color = Color3.fromRGB(246, 249, 255)
		b.Material = Enum.Material.SmoothPlastic
		b.Transparency = 0.5            -- โปร่งใสขุ่นๆ
		b.CastShadow = false
		b.Anchored = true; b.CanCollide = false; b.CanQuery = false; b.CanTouch = false
		b.Parent = model
	end
	return model
end

-- ดูดผู้เล่นเข้าไปลอยติดกลางเมฆ (ขยับเองไม่ได้) แล้วปล่อยตกลงพื้น
local function capturePlayer(cloud, player)
	local char = player.Character
	local hrp  = char and char:FindFirstChild("HumanoidRootPart")
	local hum  = char and char:FindFirstChildWhichIsA("Humanoid")
	if not hrp or not hum then return end

	captured[player] = true
	hum.PlatformStand = true         -- ปิดการควบคุม/เคลื่อนที่เอง
	hrp.Anchored = true              -- ตรึงตำแหน่ง (authoritative แม้ client เป็นเจ้าของ physics)

	local t0 = os.clock()
	while os.clock() - t0 < (Config.CloudHoldTime or 1.5) do
		if hrp.Parent == nil or cloud.model.Parent == nil then break end
		hrp.CFrame = CFrame.new(cloud.center)   -- ลอยติดกลางเมฆ ตามเมฆไปเรื่อยๆ
		RunService.Heartbeat:Wait()
	end

	-- ปล่อย: ปลดตรึง ตกลงพื้น (fall damage เดิมทำงานตามปกติ)
	if hrp and hrp.Parent then hrp.Anchored = false end
	if hum and hum.Parent then hum.PlatformStand = false end

	task.delay(Config.CloudReleaseCooldown or 3, function()
		captured[player] = nil
	end)
end

function CloudService.Init()
	local folder = workspace:FindFirstChild("Clouds")
	if folder then folder:Destroy() end
	folder = Instance.new("Folder"); folder.Name = "Clouds"; folder.Parent = workspace

	for i = 1, (Config.CloudCount or 14) do
		local model = makeCloudModel(2.4 + math.random() * 0.6)  -- สุ่มขนาดเล็กน้อย
		local center = Vector3.new(
			math.random(Config.CloudAreaMinX, Config.CloudAreaMaxX),
			randomCloudY(),
			math.random(Config.CloudAreaMinZ, Config.CloudAreaMaxZ)
		)
		model:PivotTo(CFrame.new(center))
		model.Parent = folder
		local cloud = { model = model, center = center, radiusXZ = Config.CloudRadiusXZ, radiusY = Config.CloudRadiusY }
		contactTime[cloud] = {}
		table.insert(clouds, cloud)
	end

	local grabTime = Config.CloudGrabTime or 1.5

	-- ⚡ โหลด: เดิมขยับ+ตรวจทุก Heartbeat ⇒ 128 ก้อน × 9 Part = 1,152 CFrame ต่อเฟรม (~60 ครั้ง/วิ)
	--    แก้: สะสม dt แล้วทำทุก STEP วิ — งานลดเหลือ ~1/6 ของเดิม
	--    ภาพเท่าเดิม: ระยะต่อก้าว = CloudSpeed(6) × 0.1 = 0.6 studs ต่อก้าว
	--    เทียบกับก้อนเมฆกว้าง ~70 studs ที่ลอยสูง 800-1100 studs ⇒ ตาไม่เห็นการกระตุก
	--    การตรวจจับผู้เล่นใช้ step (dt ที่สะสมไว้) ⇒ CloudGrabTime 1.5 วิ นับเท่าเดิม
	local STEP = 0.1
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc < STEP then return end
		local step = acc
		acc = 0
		local playerList = Players:GetPlayers()
		for _, cloud in ipairs(clouds) do
			-- เลื่อนซ้าย→ขวา วนกลับเมื่อพ้นขอบขวา
			local c = cloud.center
			local nx = c.X + (Config.CloudSpeed or 6) * step
			if nx > (Config.CloudAreaMaxX + 60) then
				-- วนกลับขอบซ้าย + สุ่ม Z และความสูงใหม่ (กระจายชั้นความสูงต่อเนื่อง)
				cloud.center = Vector3.new(
					Config.CloudAreaMinX - 60,
					randomCloudY(),
					math.random(Config.CloudAreaMinZ, Config.CloudAreaMaxZ)
				)
			else
				cloud.center = Vector3.new(nx, c.Y, c.Z)
			end
			cloud.model:PivotTo(CFrame.new(cloud.center))

			-- ตรวจจับผู้เล่นในก้อนเมฆ
			local ct = contactTime[cloud]
			for _, player in ipairs(playerList) do
				if not captured[player] then
					local char = player.Character
					local hrp = char and char:FindFirstChild("HumanoidRootPart")
					if hrp then
						local d = hrp.Position - cloud.center
						local horiz = Vector3.new(d.X, 0, d.Z).Magnitude
						if horiz < cloud.radiusXZ and math.abs(d.Y) < cloud.radiusY then
							ct[player] = (ct[player] or 0) + step
							if ct[player] >= grabTime then
								ct[player] = 0
								task.spawn(capturePlayer, cloud, player)
							end
						else
							ct[player] = 0
						end
					end
				end
			end
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		for _, cloud in ipairs(clouds) do contactTime[cloud][player] = nil end
		captured[player] = nil
	end)
end

return CloudService
