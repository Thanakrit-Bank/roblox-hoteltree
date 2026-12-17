local RunService = game:GetService("RunService")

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
-- 💰 เงินเริ่มต้นของผู้เล่นใหม่ (DataService.PROFILE_TEMPLATE.Cash อ่านค่านี้ตรงๆ จุดเดียว)
--    ⚠️ 2026-09-20 (ข้อ 1): เดิมเป็นค่าเดียว 100B แล้วหลุดเข้าเกมจริง — ผู้เล่นใหม่ซื้อได้ทุกอย่างตั้งแต่วินาทีแรก
--    (ต้นไม้ L5 = 10B · ห้อง SSS เดิม = 15M (SSS ถูกตัดออก 1 ต.ค. 2026 · สูงสุดตอนนี้ SS = 3.5M) · จอบ 400K) ⇒ เศรษฐกิจทั้งเกมไม่มีความหมาย
--    ตอนนี้แยกสองค่า: Studio = 100B ไว้เทสทุกระบบเหมือนเดิม · เกมจริง = ทุนตั้งตัวเท่านั้น
--    ที่มาของ 1,000 (วัดจากเรตรายได้จริง 2026-09-20 — pay = RoomIncome(grade,tier) × stayTime × payRate):
--      • ซื้อห้องจากแท่นสุ่มได้ถึงเกรด E (RoomDefs.price F 50 · E 250) แต่ยังไม่ถึง D (1,200) ⇒ มีเป้าหมายแรกให้ไต่
--      • ซื้อจอบ 400K / ขวาน 600K ทันทีไม่ได้ (ShopDefs) และอัปกระเป๋า Lv2 (500K) ไม่ได้
--      • 3 ห้อง E tier1 ≈ 200-280 $/นาที ⇒ ห้อง D ใบแรก ~5 นาที (ไต่ต่อเป็น C/B ทีละขั้น)
Config.StartingCash = RunService:IsStudio() and 100000000000 or 1000
Config.IncomeSyncInterval = 1
-- (ลบ AutoSaveInterval ออก 2026-09-18 — ไม่มีผู้อ่านจริงมาตั้งแต่ย้ายมาใช้ ProfileStore ซึ่งจัดการ auto-save เองทั้งหมด)
Config.MaxOfflineSeconds = 8 * 60 * 60
-- ประมาณรายได้ออฟไลน์ตาม occupancy จริง (ไม่ใช่เรตเต็ม 100%) — ดู EconomyService.estimatedOfflineRate
Config.OfflineMaxOccupancy = 0.9       -- เพดาน occupancy ออฟไลน์ (ไม่เต็ม 100% เพราะช่องว่างระหว่างคน)

Config.SellRefundRate = 0.5       -- ขายห้องได้เงินคืนกี่ % ของทุน (0.5 = 50%) — Economy.SellValue ใช้ค่านี้เป็น default จุดเดียว

-- เส้นโค้งการโตของห้อง (Economy อ่านจากที่นี่จุดเดียว — เดิมเป็นค่าคงที่ฝังในไฟล์ Economy)
Config.IncomeGrowth   = 1.15      -- รายได้ห้องโตต่อ 1 ระดับห้อง (tier)
Config.UpgradeGrowth  = 1.18      -- ค่าอัปเกรดโตต่อ 1 ระดับห้อง (tier)
Config.UpgradeCostMul = 0.6       -- ค่าอัปเกรด tier 1→2 = ราคาห้อง × ค่านี้ (ฐานของเส้นโค้งข้างบน)

-- ===== ชื่อเสียงโรงแรม (Reputation) =====
-- ชื่อเสียง = ผลรวมห้องปัจจุบัน (เกรด+ระดับห้อง) + โบนัสเลเวลต้นไม้ — ส่งผลต่อจำนวน/ระดับลูกค้าที่มาพัก
Config.ReputationRoomBase = 2        -- ชื่อเสียงต่อห้อง = base * grade^2 * tierMult (เกรดสูงยิ่งมาก)
Config.ReputationTierFactor = 0.5    -- ทุกระดับห้อง (tier) ที่เพิ่ม +50% (แก้ 07-23: จาก 0.25 — 0.25 ให้ tier 1→10 (MaxTier) แค่ ×3.25 น้อยไป; 0.5 = ×5.5 ทำให้อัป tier มีความหมาย — grade ยังคงเด่นกว่าด้วย grade²)
Config.ReputationTreeBonus = {       -- โบนัสชื่อเสียงตามเลเวลต้นไม้ (ยิ่งสูงยิ่งเยอะ)
	[1] = 0, [2] = 60, [3] = 200, [4] = 500, [5] = 1200,
}
-- ===== ผลของชื่อเสียงต่อลูกค้า — สเกลแบบ log2 ("ทุกครั้งที่ชื่อเสียงเท่าตัว ได้โบนัสคงที่") =====
-- เหตุผลที่ไม่ใช้สเกลเชิงเส้น: ช่วงชื่อเสียงจริงกว้างมาก (ต้นเกม ~50 → ปลายเกม 30,000+)
-- ถ้าหารตรงๆ โบนัสจะตันตั้งแต่กลางเกม แล้วชื่อเสียงจะไม่มีความหมายอีกเลยตลอดครึ่งหลังของเกม
-- ปรับความชันของทั้งระบบที่ ReputationRefScale จุดเดียว (ต่ำ=ไต่ไว, สูง=ไต่ช้า)
Config.ReputationRefScale = 100      -- ชื่อเสียง 1 "ขั้น" แรก; ขั้นถัดไปที่ rep 300, 700, 1500, 3100, 6300, 12700 ...
Config.ReputationSpawnPerDouble = 0.22  -- ทุก 1 ขั้น spawn เร็วขึ้น +22%
-- หมุดอ้างอิงเวลาจูน: โรงแรมเต็มสูบ = 66 ห้อง SS (เกรด 8) tier10 + ต้น L5 = 66×2×8²×5.5 + 1,200 = rep 47,664 ≈ 8.9 ขั้น (คำนวณใหม่ 1 ต.ค. 2026 หลังตัด SSS)
Config.ReputationSpawnMax = 4.0      -- เพดานของ "ตัวคูณ" โดยตรง (ไม่ใช่เพดานโบนัส) — ปลายเกมจริง≈ 2.84 จึงเป็นตัวกันพลาดล้วน
-- (ลบ ReputationCapBase / ReputationCapPerDouble / ReputationCapMax ออก 2026-09-19 — ตายแล้ว ไม่มีสคริปต์ไหนอ่านอีก; เพดานต่อชนิดถูกแทนด้วย Guest budget ต่อแปลงข้างล่าง 2026-08-15)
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
Config.GuestMoverV2 = false          -- mover switch; shipped default OFF; Studio override = attribute UseMoverV2 on GuestService

-- การเจรจาของพนักงานต้อนรับ (ลูกค้าที่ต้องการห้อง VIP แต่ไม่มี → สุ่มครั้งเดียวกับห้องธรรมดาเกรดสูงสุดที่ว่าง)
Config.NegotiateBaseChance = 0.05   -- โอกาสพื้นฐาน
Config.NegotiatePerGrade = 0.06     -- +ต่อเกรดของห้องธรรมดา (เกรดสูง=โอกาสสูง) · เกรด1≈11% เกรด8 (SS สูงสุด)≈53%
Config.NegotiateMaxChance = 0.9     -- เพดานโอกาสสำเร็จ

-- วัตถุดิบ
Config.MaterialRespawn = 8        -- วินาทีก่อนต้นเกิดใหม่ (ตำแหน่งสุ่ม) หลังถูกกดเก็บ
-- 🍬 craft v3 (2026-09-26 · CEO): จำนวนวัตถุดิบต่อของดรอป 1 ชิ้น = สุ่ม 1-5 แบบถ่วงน้ำหนัก (แทน MaterialDropAmount = {1,5} แบบเท่ากัน)
--   index = จำนวนที่ได้ (1..5) · ค่า = น้ำหนักเป็น % (1=45% 2=30% 3=15% 4=7.5% 5=2.5% — รวม 100)
--   ✏️ CEO ปรับสมดุลได้ที่นี่ — ไม่ต้องรวมเป็น 100 ก็ได้ (RollMaterialDropAmount หารด้วยผลรวมน้ำหนักจริงเสมอ) · เพิ่มช่องที่ 6 ได้เลย
Config.MaterialDropWeights = { 45, 30, 15, 7.5, 2.5 }

-- สุ่มจำนวนวัตถุดิบของดรอป 1 ชิ้น (ก่อนคูณโบนัสจอบ/ขวาน ×2 ที่ตอนเก็บ) · ไม่มีน้ำหนัก/รวม ≤ 0 → คืน 1 เสมอ (ไม่พัง)
function Config.RollMaterialDropAmount()
    local w = Config.MaterialDropWeights
    if type(w) ~= "table" or #w == 0 then return 1 end
    local total = 0
    for _, v in ipairs(w) do total += math.max(tonumber(v) or 0, 0) end
    if total <= 0 then return 1 end
    local r = math.random() * total
    for i, v in ipairs(w) do
        r -= math.max(tonumber(v) or 0, 0)
        if r <= 0 then return i end
    end
    return #w
end
Config.MaterialDropLifetime = 60      -- วินาทีที่ของดรอปอยู่บนพื้นก่อนหายเอง (ใครก็เก็บได้)
Config.HarvestAreaPerItem = 500   -- studs² ต่อ 1 harvestable/จุด (ยิ่งมากยิ่งบาง/ห่างขึ้น)
Config.HarvestMaxPerPlot  = 64    -- 🌾 เพดาน harvestable ต่อ "ลานดรอป 1 ลาน" (ไม่ใช่ต่อแปลงแล้ว — แบบ ข 2026-09-18 ทุกแปลงใช้ลานกลางร่วมกันลานเดียว)
--    ที่มา 64: ลานกลาง 200×200 = 40,000 studs² ÷ AreaPerItem 500 = 80 → ตัดที่ 64 เท่าของเดิมทั้งเกม (8 แปลง × 8) — เศรษฐกิจไม่เฟ้อ
--    ความหนาแน่นเท่าเดิมด้วย: สุ่มจริงแค่ 70% กลางแผ่น = 140×140 = 19,600 ÷ 64 ≈ 306 studs²/ชิ้น (ลานเก่า 100×50 คือ 70×35 = 2,450 ÷ 8 ≈ 306)
-- 🙌 ท่าถือของมือซ้าย (off-hand) — ใส่ asset id หลังอัปโหลด `ServerStorage.Animations.OffHandHold`
--    (right-click ที่ KeyframeSequence → Save to Roblox → เอา id มาใส่ตรงนี้) · ว่าง = ไม่เล่นท่า (แขนห้อยตามปกติ)
Config.OffHandHoldAnimId = "rbxassetid://90148861923841"   -- อัปโหลดจาก ServerStorage.Animations.OffHandHold (2026-08-23)

Config.HarvestPlotGrade   = 1     -- เกรดวัตถุดิบของลานประจำแปลง (ติดเป็น attribute Grade บน node — เผื่อแยกเกรดในอนาคต)
Config.HarvestMinSpacing = 8      -- ช่องว่างเสริมนอกเหนือรัศมีจริงของแต่ละตัว (กันทับตามขนาดจริง: ต้นไม้~15 ดอก/แครอท~4)
--    🔼 (2026-09-28 · CEO dl-028 ข.2) 3 → 8 studs = "ระยะห่างต่อต้น +5 studs" · ใช้ที่ MaterialService.trySpawnAt (gap ใน myR + otherR + gap)
--       ค่านี้เป็นตัวเดียวที่คุมระยะห่าง — ตำแหน่งต้นสุ่มด้วย raycast บนลานกลาง ไม่ได้อ้างตำแหน่งชิ้น static ในเพลส
Config.HarvestFlatMaxAngle = 10   -- มุมเอียง pad ที่ยังถือว่า "ราบ" (< นี้ = spawn ได้ทั้ง 4, ≥ = เฉพาะดอก/แครอท)
-- 🚫 (2026-09-28 · CEO dl-027) เลิกใช้แล้ว — ไม่มีโค้ดที่ไหนอ่านค่านี้อีกแล้ว (MaterialService.pickHarvest เปลี่ยนไปสุ่ม "ทุกโซนอัตราเท่ากัน" 1/9 ต่อโซน)
--    เก็บค่าไว้อ้างอิงสูตรเก่า ไม่ลบทิ้ง (ถ้าคืนสู่สูตร 2 ถัง ต้องคืน pickHarvest ด้วย)
Config.HarvestTreeShare = 0.6     -- (เลิกใช้) จุดราบ: โอกาสสุ่มได้ต้นไม้รวม (ต้น 3 ชนิด 0.6 : มาการอง/สายไหม 0.4 ⇒ ~20% เท่ากันทุกชนิด · เดิม 0.8 ตอนมีต้นแค่ 2)
-- (ลบ MaterialStackCap ออก 2026-09-18 — เพดานต่อชนิดย้ายไปอยู่ Config.BagLevels[].cap ผ่าน ShopService.StackCap ทั้งหมดแล้ว)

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

-- 🎯 Pity ของแท่นสุ่มห้อง — กันซวยยาว: สุ่มไม่โดนเกรดหายากติดกันหลายรอบ → โอกาสค่อยๆ ขยับขึ้น
-- threshold    = เริ่มสะสมโบนัสเมื่อ "สุ่มไม่โดน" ครบกี่ครั้งติดกัน
-- rareGrades   = ชื่อเกรดที่นับว่า "หายาก" (ต้องตรงกับ RoomDefs.Grades[].name — ปัจจุบันเกรดสูงสุดเกรดเดียวคือ SS หลังตัด SSS 1 ต.ค. 2026)
-- bonusPerRoll = weight ของเกรดหายากถูกคูณด้วย 1 + (count - threshold + 1) * bonusPerRoll
-- การันตี: ครบ threshold*2 (80) ครั้งที่ยังไม่โดน → รอบนั้นได้เกรดหายากแน่นอน แล้วตัวนับรีเซ็ตเป็น 0
-- ตัวนับเก็บที่ profile.RollsSinceRare (DataService.PROFILE_TEMPLATE) — ติดตัวข้ามเซสชัน · ตั้ง Config.Pity = nil = ปิดระบบกลับเป็นสุ่มล้วนๆ แบบเดิม
Config.Pity = { threshold = 40, rareGrades = {"SS"}, bonusPerRoll = 0.05 }

-- 🎒 กระเป๋า (Bag) — อัปเกรดที่โมเดล "ที่อัปเกรดกระเป๋า" ในแปลงตัวเอง
-- cap   = เพดานต่อชนิด (ครอบทั้งวัตถุดิบและไอเทมร้าน) — เพดานเดียวของทั้งเกม อ่านผ่าน ShopService.StackCap
-- slots = จำนวน "ชนิด" ที่พกติดตัวได้พร้อมกัน (ToolService สร้าง Tool ไม่เกินนี้)
-- ⚙️ จูนได้อิสระ · ราคาไล่ตามเส้นโค้งอัปเกรดต้นไม้ (250K / 25M / 500M / 10B)
-- 📦 (2026-10-02 · CEO สั่ง "1.ค ขยายเพดานให้เยอะๆไว้") cap ทุกระดับ = 9999 (เดิม 10/20/40/80/160) · ห้ามใช้ math.huge (string.format "%d") · ราคาอัปเกรดไม่แตะ
-- 📦 (2026-10-11 · Inventory v2 dl-041/dl-033) units = ความจุรวมของแท็บ Items (1 ชิ้น = 1 ยูนิต) อ่านผ่าน ShopService.ItemCap · cap ต่อชนิดคง 9999 · Lv6–10 = 10B/25B/60B/150B/400B
Config.BagLevels = {
    { cap = 9999, slots = 3, units = 100,  cost = 0 },
    { cap = 9999, slots = 4, units = 150,  cost = 500000 },
    { cap = 9999, slots = 4, units = 200,  cost = 10000000 },
    { cap = 9999, slots = 5, units = 300,  cost = 200000000 },
    { cap = 9999, slots = 5, units = 400,  cost = 4000000000 },
    { cap = 9999, slots = 5, units = 550,  cost = 10000000000 },
    { cap = 9999, slots = 5, units = 700,  cost = 25000000000 },
    { cap = 9999, slots = 5, units = 900,  cost = 60000000000 },
    { cap = 9999, slots = 5, units = 1200, cost = 150000000000 },
    { cap = 9999, slots = 5, units = 1500, cost = 400000000000 },
}

-- Sprint / Stamina
Config.WalkSpeed = 18
Config.SprintSpeed = 30
-- TAG-6-FIX4 punch (empty hand): below Mint Sword 10 dmg / 0.5 s. Server checks all three (EquipService.Punch).
Config.PunchDamage = 5          -- HP per hit
Config.PunchCooldown = 0.6      -- seconds between punches
Config.PunchRange = 6           -- studs from HumanoidRootPart, target must be in front
Config.PunchTargetTag = "Damageable" -- only Humanoid models with this CollectionService tag take punch damage (no PvP, no guests)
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

-- MONSTER-M2a (14 Dec 2026): monster stats per model name under Workspace.Monster (MONSTER_M1_DESIGN §7, CEO approved).
-- HP/Damage in HP points · ranges in studs · times in seconds · Drop = none in M2 (Q2).
Config.Monsters = {
	["มอนตัวใหญ่"] = { HP = 150, Damage = 15, AttackRange = 7, WindUp = 0.7, Cooldown = 2.0, MoveSpeed = 10, AggroRange = 30, LeashRange = 50, Respawn = 20, Corpse = 20, WakeRange = 80, StopDistance = 5, TurnRate = 360, BobHeight = 0.15, BobPeriod = 1.2, StepLimit = 0.5, StuckReturnSec = 5, MaxStepDown = 10 },
	["มอนตัวเล็ก"] = { HP = 60, Damage = 8, AttackRange = 6, WindUp = 0.4, Cooldown = 1.4, MoveSpeed = 14, AggroRange = 25, LeashRange = 40, Respawn = 20, Corpse = 20, WakeRange = 80, StopDistance = 4, TurnRate = 360, BobHeight = 0.15, BobPeriod = 1.2, StepLimit = 0.5, StuckReturnSec = 5, MaxStepDown = 10 },
}
-- RESPAWN-TIMES (CEO 15 Dec 2026): Respawn = seconds from death to the new monster at home; Corpse = seconds the dead body stays (fade inside it).
-- A dead player waits this many seconds before the character comes back (sets Players.RespawnTime at server start).
Config.PlayerRespawnSec = 60

-- EUI-1b (CEO decision 76, 15 Dec 2026): most weapon copies one player may hold; worn copies count. An old save over the cap keeps every copy, only new grants are refused.
Config.WEAPON_COPY_CAP = 50

-- BAG-V3 (CEO 17 Dec 2026, BAG_V3_BUILD_BRIEF_souta.md): 4 bag categories, capacity counted in pieces.
-- Caps: nil = unlimited (OPEN-1 default for materials/usable; rooms unlimited, CEO Q8). equipment = flat 50 incl. worn (decision 76, Q6/Q7).
-- Stack = display cell size only (Q3). PerTypeCap = most pieces of one type, enforced on every add path.
-- LevelsEnabled = false: bag levels are off (Q4); profile.BagLevel stays in the save untouched. Read through ReplicatedStorage.Modules.BagCategories.
Config.BagCategories = {
	Caps = { materials = nil, usable = nil, equipment = 50, rooms = nil },
	Stack = { materials = 99, usable = 10, equipment = 1, rooms = 99 },
	PerTypeCap = 9999,
	LevelsEnabled = false,
}

return Config
