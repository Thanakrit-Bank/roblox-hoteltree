local Config = {}

-- Plot / Slot
Config.PlotCount = 8	--	ค่าเดิม 6
Config.SlotsPerPlot = 6      -- จำนวนช่องห้องบนต้นไม้ (room1-room6)

-- ===== ระดับต้นไม้โรงแรม (อัปเกรดที่ลำต้น) =====
-- เพิ่มระดับใหม่ในอนาคต: เพิ่มรายการใน TreeLevels + ราคาใน TreeUpgradeCosts แล้ววางโมเดลใน ServerStorage.PlotModels
Config.TreeLevels = {
	[1] = "Hotel Tree Level 1",
	[2] = "Hotel Tree Level 2",
	[3] = "Hotel Tree Level 3",
	[4] = "Hotel Tree Level 4",
	[5] = "Hotel Tree Level 5",
}
Config.TreeUpgradeCosts = {
	[2] = 250000,      -- ราคาอัปเกรดไป Level 2 (ปรับได้)
	[3] = 25000000,    -- ราคาอัปเกรดไป Level 3 (ปรับได้)
	[4] = 500000000,   -- ราคาอัปเกรดไป Level 4 (ปรับได้)
	[5] = 10000000000, -- ราคาอัปเกรดไป Level 5 (ปรับได้)
}
-- เกณฑ์ชื่อเสียงขั้นต่ำก่อนอัปต้นได้ (ต้องมีทั้ง "เงิน+ชื่อเสียง" — ทั้งสองได้จากการวางห้อง)
-- 🔑 ทุกค่าอยู่เหนือ TreeBonus ของระดับก่อนหน้า (0/60/200/500) ⇒ ชื่อเสียงส่วนที่ขาดต้องมาจากห้องเสมอ
Config.TreeUpgradeRepReq = {
	[2] = 80,    -- ที่ L1 (bonus 0) → ต้องได้ 80 จากห้อง ≈ 3 ห้องเกรด 4
	[3] = 400,   -- ที่ L2 (bonus 60) → ต้องได้ 340 จากห้อง
	[4] = 1200,  -- ที่ L3 (bonus 200) → ต้องได้ 1000 จากห้อง
	[5] = 3000,  -- ที่ L4 (bonus 500) → ต้องได้ 2500 จากห้อง (โรงแรม L4 เกือบเต็ม)
}

-- จำนวนช่องห้องสูงสุดต่อระดับต้นไม้ (Level ใหม่ในอนาคตเพิ่มรายการที่นี่)
Config.SlotsPerTreeLevel = {
	[1] = 6,
	[2] = 15,
	[3] = 33,
	[4] = 42,
	[5] = 66,
}
Config.StartingSlots = 3     -- จำนวนช่องที่ใช้ได้ตั้งแต่เริ่ม
Config.SlotSpacing = 42
Config.PlotSpacing = 540  -- รองรับต้นไม้ระดับสูงสุด L5 (กว้าง 460) + ช่องเดินระหว่างต้น 80 studs — กันต้นไม้ซ้อนทับเมื่อทุก plot อัปเกรดเต็มที่

-- เศรษฐกิจ
Config.StartingCash = 100000000000
Config.IncomeSyncInterval = 1
Config.AutoSaveInterval = 60
Config.MaxOfflineSeconds = 8 * 60 * 60
-- ประมาณรายได้ออฟไลน์ตาม occupancy จริง (ไม่ใช่เรตเต็ม 100%) — ดู EconomyService.estimatedOfflineRate
Config.OfflineMaxOccupancy = 0.9       -- เพดาน occupancy ออฟไลน์ (ไม่เต็ม 100% เพราะช่องว่างระหว่างคน)

Config.SellRefundRate = 0.5       -- ขายห้องได้เงินคืนกี่ % ของทุน (0.5 = 50%)

-- ===== ชื่อเสียงโรงแรม (Reputation) =====
-- ชื่อเสียง = ผลรวมห้องปัจจุบัน (เกรด+ระดับห้อง) + โบนัสเลเวลต้นไม้ — ส่งผลต่อจำนวน/ระดับลูกค้าที่มาพัก
Config.ReputationRoomBase = 2        -- ชื่อเสียงต่อห้อง = base * grade^2 * tierMult (เกรดสูงยิ่งมาก)
Config.ReputationTierFactor = 0.5    -- ทุกระดับห้อง (tier) ที่เพิ่ม +50% (แก้ 07-23: จาก 0.25 — เดิม tier 1→9 = ×3 น้อยไป; 0.5 = ×5 ทำให้อัป tier มีความหมาย — grade ยังคงเด่นกว่าด้วย grade²)
Config.ReputationTreeBonus = {       -- โบนัสชื่อเสียงตามเลเวลต้นไม้ (ยิ่งสูงยิ่งเยอะ)
	[1] = 0, [2] = 60, [3] = 200, [4] = 500, [5] = 1200,
}
-- ===== ผลของชื่อเสียงต่อลูกค้า — สเกลแบบ log2 ("ทุกครั้งที่ชื่อเสียงเท่าตัว ได้โบนัสคงที่") =====
-- เหตุผลที่ไม่ใช้สเกลเชิงเส้น: ช่วงชื่อเสียงจริงกว้างมาก (ต้นเกม ~50 → ปลายเกม 30,000+)
-- ถ้าหารตรงๆ โบนัสจะตันตั้งแต่กลางเกม แล้วชื่อเสียงจะไม่มีความหมายอีกเลยตลอดครึ่งหลังของเกม
-- ปรับความชันของทั้งระบบที่ ReputationRefScale จุดเดียว (ต่ำ=ไต่ไว, สูง=ไต่ช้า)
Config.ReputationRefScale = 100      -- ชื่อเสียง 1 "ขั้น" แรก; ขั้นถัดไปที่ rep 300, 700, 1500, 3100, 6300, 12700 ...
Config.ReputationSpawnPerDouble = 0.22  -- ทุก 1 ขั้น spawn เร็วขึ้น +22%
-- หมุดอ้างอิงเวลาจูน: โรงแรมเต็มสูบ = 66 ห้อง SSS tier9 + ต้น L5 = rep 33,276 ≈ 8.4 ขั้น
Config.ReputationSpawnMax = 4.0      -- เพดานของ "ตัวคูณ" โดยตรง (ไม่ใช่เพดานโบนัส) — ปลายเกมจริง≈ 2.84 จึงเป็นตัวกันพลาดล้วน
Config.ReputationCapBase = 4         -- เพดานลูกค้าพร้อมกันต่อชนิด ตอนชื่อเสียง 0
Config.ReputationCapPerDouble = 0.85 -- ทุก 1 ขั้น เพดานต่อชนิด +0.85 (โตช้าลงแต่ยังโตอยู่ตอนโรงแรมเต็ม = cap 11)
Config.ReputationCapMax = 12         -- เพดานสูงสุดต่อชนิด (ถึงที่ rep 68,000 — เหลือที่ให้ decoration ดันต่อ) ⚠️ NPC รวม = cap × 3 ชนิด × 8 แปลง
Config.ReputationAffinityDoublings = 10 -- ชื่อเสียงต้องขึ้นกี่ขั้น repAffinity ถึงมีผลเต็ม (10 ขั้น ≈ rep 102,300 — เดิม 6 ขั้นตันตั้งแต่ rep 6,300 = 19% ของเกม)
-- ===== งบลูกค้าต่อแปลง (Guest budget) — แทน cap ต่อชนิดเดิม (2026-08-15) =====
-- 🔑 เดิม cap เป็น "ต่อชนิด" × 7 ชนิด = NPC ระเบิด (สูงสุด 616 ตัว/เซิร์ฟเวอร์) และไม่รู้จักจำนวนห้อง
--    ใหม่ = งบ "รวมทุกชนิด" ต่อแปลง + ผูกกับจำนวนห้องจริง → คุมโหลด + ห้องน้อยไม่ล้น / ห้องเยอะได้ลูกค้าเพิ่ม
Config.GuestBudgetBase = 6           -- NPC รวมต่อแปลง ที่ชื่อเสียง 0
Config.GuestBudgetPerDouble = 6      -- ทุกขั้นชื่อเสียง (log2) +5 ตัว
Config.GuestBudgetMax = 60           -- เพดานแข็งต่อแปลง (คุมโหลด: ×8 แปลง = 480 ตัว)
Config.GuestTargetOccupancy = 0.85   -- อยากให้ห้องมีคนพักกี่ % (ใช้คำนวณงบที่ห้องต้องการ)
Config.GuestTypeShareMax = 0.35      -- ชนิดเดียวยึดงบได้ไม่เกินกี่ % (กันชนิดเดียวกินหมด)
-- สัดส่วน NPC ที่ "อยู่ในห้องจริง" (ที่เหลือกำลังเดินขึ้น/ลง/รอคิว) — ต้นยิ่งสูงยิ่งเดินนาน สัดส่วนยิ่งต่ำ
-- ⏱️ ตัวคูณเวลาพักตามระดับต้นไม้ — ต้นสูง = เดินทางนานขึ้น จึงให้พักนานขึ้นตาม
--    (ไม่งั้นลูกค้าเสียเวลาไปกับการเดินมากกว่าอยู่ในห้อง · วัดจริง L5 ก่อนปรับ: เดิน 69 วิ vs พัก 21 วิ)
--    ผลพลอยได้: รายได้ต่อคนเพิ่มตาม (pay = income × stayTime × rate) ชดเชยห้องว่างที่ปลายเกม
Config.GuestStayByTree = { [1]=1.0, [2]=1.15, [3]=1.35, [4]=1.6, [5]=1.85 }
Config.GuestInRoomByTree = { [1]=0.52, [2]=0.26, [3]=0.60, [4]=0.58, [5]=0.51 }  -- 📏 Full test 2026-08-20 ด้วย "ห้องจริง tier 1" (ไม่ใช่ DbgLoad tier 9): L1 52% · L2 26% · L3 60% · L4 58% · L5 51% — L2 ต่ำสุดเพราะไม่มีลิฟต์เลย

-- ===== ลูกค้า: pipeline การจองห้อง (กันห้องว่างเปล่าระหว่างคนถัดไปเดินขึ้น) =====
-- เดิม: ห้องถูกจองตั้งแต่เช็คอิน แล้วบล็อกทิ้งไว้ตลอดเวลาที่คนเดินขึ้นต้นไม้ → ห้องว่างเปล่าเกือบครึ่งเวลา
-- ใหม่: คนถัดไปออกเดินล่วงหน้าได้เมื่อคนในห้องเหลือเวลาพักน้อยกว่าค่านี้ (จะขึ้นไปถึงพอดีตอนห้องว่าง)
-- ตั้งตาม "เวลาเดินขึ้นถึงห้องโดยประมาณ" ของต้นไม้แต่ละระดับ (ต้นสูง = เดินนานกว่า)
Config.GuestPipelineLeadByTree = { [1] = 12, [2] = 16, [3] = 20, [4] = 26, [5] = 34 }
Config.GuestPipelineLead = 15      -- fallback ถ้าระดับต้นไม้ไม่อยู่ในตาราง
Config.GuestPipelineWaitMax = 90   -- safety: ยืนรอหน้าห้องนานสุดกี่วิ ก่อนถือว่าคนเก่าค้างผิดปกติ → ปล่อยจอง + re-queue กลับเข้าคิว (ไม่หาย ไม่บล็อก cap ถาวร)

-- การเจรจาของพนักงานต้อนรับ (ลูกค้าที่ต้องการห้อง VIP แต่ไม่มี → สุ่มครั้งเดียวกับห้องธรรมดาเกรดสูงสุดที่ว่าง)
Config.NegotiateBaseChance = 0.05   -- โอกาสพื้นฐาน
Config.NegotiatePerGrade = 0.06     -- +ต่อเกรดของห้องธรรมดา (เกรดสูง=โอกาสสูง) · เกรด1≈11% เกรด9≈59%
Config.NegotiateMaxChance = 0.9     -- เพดานโอกาสสำเร็จ

-- วัตถุดิบ
Config.MaterialRespawn = 8        -- วินาทีก่อน orb เกิดใหม่หลังถูกเก็บ
Config.MaterialPerCollect = 1     -- เก็บได้ครั้งละกี่หน่วย (fallback; ต่อชนิดดู MaterialDefs.perCollect)
Config.HarvestAreaPerItem = 500   -- studs² ต่อ 1 harvestable/จุด (ยิ่งมากยิ่งบาง/ห่างขึ้น)
Config.HarvestMaxPerPlot  = 8     -- 🌾 เพดาน harvestable ต่อลานดรอป 1 แปลง (ลาน 100×50 = 5,000 studs² ÷ AreaPerItem 500 = 10 → ตัดที่ค่านี้)
-- 🙌 ท่าถือของมือซ้าย (off-hand) — ใส่ asset id หลังอัปโหลด `ServerStorage.Animations.OffHandHold`
--    (right-click ที่ KeyframeSequence → Save to Roblox → เอา id มาใส่ตรงนี้) · ว่าง = ไม่เล่นท่า (แขนห้อยตามปกติ)
Config.OffHandHoldAnimId = "rbxassetid://90148861923841"   -- อัปโหลดจาก ServerStorage.Animations.OffHandHold (2026-08-23)

Config.HarvestPlotGrade   = 1     -- เกรดวัตถุดิบของลานประจำแปลง (ติดเป็น attribute Grade บน node — เผื่อแยกเกรดในอนาคต)
Config.HarvestMinSpacing = 3      -- ช่องว่างเสริมนอกเหนือรัศมีจริงของแต่ละตัว (กันทับตามขนาดจริง: ต้นไม้~15 ดอก/แครอท~4)
Config.HarvestFlatMaxAngle = 10   -- มุมเอียง pad ที่ยังถือว่า "ราบ" (< นี้ = spawn ได้ทั้ง 4, ≥ = เฉพาะดอก/แครอท)
Config.HarvestTreeShare = 0.8     -- จุดราบ: โอกาสสุ่มได้ต้นไม้รวม (0.8=80%) : ดอก/แครอท (0.2=20%)
Config.MaterialStackCap = 99      -- เพดานวัตถุดิบต่อชนิดในคลัง (เต็มแล้วเก็บไม่ได้)

-- Fall damage
Config.SafeFallDistance = 16      -- ตกไม่เกินนี้ไม่เจ็บ (studs)
Config.FallDamagePerStud = 4      -- ดาเมจต่อ stud ส่วนที่เกินระยะปลอดภัย
-- 🧪 (เทสเท่านั้น) ตั้ง false ใน Studio เพื่อให้ "Test Here" เกิดที่ตำแหน่งกล้อง ไม่วาร์ปไปแท่น plot — มีผลเฉพาะ Studio, เกมจริงวาร์ปเสมอ
Config.TeleportToPlotOnSpawn = false

Config.SafeZoneRadius = 270       -- รัศมีโซนปลอดภัย (XZ จาก Base ของ plot ตัวเอง) — อยู่ในรัศนี้ = ไม่โดน fall damage (ครอบต้น L5 กว้าง 460/รัศมี 230; < PlotSpacing/2=270 ไม่ซ้อนแปลงข้างเคียง)

-- 🎲 อัปเกรดแท่นสุ่มห้อง — กด "ปุ่มอัปเกรด" ที่จุดสุ่มห้องในแปลงตัวเอง
-- luck = ตัวคูณโชค: weight ของเกรด g ถูกคูณด้วย luck^(g-1) ⇒ ยิ่งเกรดสูงยิ่งได้อานิสงส์มาก
-- ⚙️ จูนได้อิสระ · ราคาไล่ใกล้เคียงเส้นโค้งอัปเกรดต้นไม้
Config.RollerLevels = {
    { luck = 1.00, cost = 0 },
    { luck = 1.12, cost = 150000 },
    { luck = 1.24, cost = 3000000 },
    { luck = 1.36, cost = 60000000 },
    { luck = 1.50, cost = 1200000000 },
}

-- 🎒 กระเป๋า (Bag) — อัปเกรดที่โมเดล "ที่อัปเกรดกระเป๋า" ในแปลงตัวเอง
-- cap   = เพดานต่อชนิด (แทน MaterialStackCap เดิม — ครอบทั้งวัตถุดิบและไอเทมร้าน)
-- slots = จำนวน "ชนิด" ที่พกติดตัวได้พร้อมกัน (ToolService สร้าง Tool ไม่เกินนี้)
-- ⚙️ จูนได้อิสระ · ราคาไล่ตามเส้นโค้งอัปเกรดต้นไม้ (250K / 25M / 500M / 10B)
Config.BagLevels = {
    { cap = 10,  slots = 3, cost = 0 },
    { cap = 20,  slots = 4, cost = 500000 },
    { cap = 40,  slots = 4, cost = 10000000 },
    { cap = 80,  slots = 5, cost = 200000000 },
    { cap = 160, slots = 5, cost = 4000000000 },
}

-- Sprint / Stamina
Config.WalkSpeed = 18
Config.SprintSpeed = 30
Config.MaxStamina = 100
Config.StaminaDrain = 50        -- ต่อวินาที (ตอนวิ่งและเคลื่อนที่) 24 ต่าเดิม
Config.StaminaRegen = 20         -- ต่อวินาที 16 ค่าเดิม
Config.StaminaRegenDelay = 1    -- หยุดวิ่งกี่วินาทีถึงเริ่มฟื้น 0.6 ค่าเดิม
Config.StaminaMinToSprint = 20    -- หลังหมดเกลี้ยง  12 ค่าเดิม

-- ===== เมฆลอย (Clouds) =====
Config.CloudCount = 128           -- จำนวนก้อนเมฆ
Config.CloudHeightMin = 800       -- ความสูงต่ำสุดที่เมฆลอย (studs) — แต่ละก้อนสุ่มความสูงในช่วง Min..Max (ขึ้นเหนือต้น L5 ที่สูง 430)
Config.CloudHeightMax = 1100      -- ความสูงสูงสุดที่เมฆลอย (studs)
Config.CloudSpeed = 6             -- ความเร็วลอยซ้าย→ขวา (studs/วิ)
Config.CloudAreaMinX = -2600     -- ขอบเขตโซนเมฆ (ครอบพื้นที่เล่นใหม่ ปรับ 2026-08-02)
Config.CloudAreaMaxX = 600
Config.CloudAreaMinZ = -6800
Config.CloudAreaMaxZ = -3400
Config.CloudGrabTime = 1.5        -- สัมผัสผู้เล่นกี่วินาทีก่อนถูกดูดติด
Config.CloudHoldTime = 1.5        -- ถูกดูดติดกี่วินาทีก่อนปล่อย
Config.CloudRadiusXZ = 30         -- รัศมีตรวจจับแนวราบ (ขยายตามก้อนเมฆที่ใหญ่ขึ้น)
Config.CloudRadiusY = 15          -- รัศมีตรวจจับแนวดิ่ง
Config.CloudReleaseCooldown = 3   -- กันโดนดูดซ้ำทันทีหลังปล่อย (วิ)

return Config
