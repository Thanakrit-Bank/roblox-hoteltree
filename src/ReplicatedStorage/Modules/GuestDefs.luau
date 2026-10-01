-- ประเภทลูกค้าและพฤติกรรม
local GuestDefs = {}

-- minGrade/maxGrade: ช่วงเกรดห้องที่รับ · payStandard/payVip: ตัวคูณรายได้ตาม "คลาสห้อง" (ธรรมดา/VIP)
-- stayMin/stayMax: เวลาพัก(วิ) · spawnInterval: ฐานความถี่ · minReputation: ชื่อเสียงที่ปลดล็อก · repAffinity: เร่ง spawn ตามชื่อเสียง
-- class: "any"=ห้องไหนก็ได้ · "vip"=อยากได้ห้อง VIP · fallback (เฉพาะ class="vip"):
--   "direct"    = รับห้องธรรมดาเกรด≥stdMinGrade ได้เลย (ไม่เจรจา) — คู่รัก
--   "negotiate" = ไม่มีห้อง VIP → พนักงานเจรจา สุ่มครั้งเดียวกับห้องธรรมดาเกรดสูงสุด (สำเร็จ=เข้า/ไม่=เสียลูกค้า) — VIP/พรีเมียม
--   "none"      = ห้อง VIP เท่านั้น ไม่มี=เสียลูกค้า — เซเลบ
-- negotiateBonus: บวกโอกาสเจรจาสำเร็จ (พรีเมียมเจรจาง่ายกว่า)
GuestDefs.Types = {
    { id="backpacker", name="Backpacker", color=Color3.fromRGB(150,220,150), emoji="🎒",
      minGrade=1, maxGrade=3, payStandard=0.7, payVip=1.0, stayMin=12, stayMax=20,
      spawnInterval=6, walkSpeed=13, minReputation=0, repAffinity=0.9, class="any" },
    { id="normal", name="Regular", color=Color3.fromRGB(130,180,255), emoji="🧑",
      minGrade=1, maxGrade=8, payStandard=1.0, payVip=1.0, stayMin=18, stayMax=30,
      spawnInterval=8, walkSpeed=12, minReputation=0, repAffinity=1.0, class="any" },
    { id="business", name="Business", color=Color3.fromRGB(120,140,170), emoji="💼",
      minGrade=3, maxGrade=8, payStandard=1.2, payVip=1.5, stayMin=90, stayMax=150,
      spawnInterval=30, walkSpeed=12, minReputation=100, repAffinity=1.15, class="any" },
    { id="couple", name="Couple", color=Color3.fromRGB(255,150,190), emoji="💕",
      minGrade=2, maxGrade=8, payStandard=1.5, payVip=2.0, stayMin=60, stayMax=90,
      spawnInterval=22, walkSpeed=14, minReputation=200, repAffinity=1.3,
      class="vip", fallback="direct", stdMinGrade=2, spawnPartner=true },   -- 💕 เกิดเป็นคู่ (2 ตัวละคร นับเป็น 1)
    { id="vip", name="VIP", color=Color3.fromRGB(255,210,60), emoji="⭐",
      minGrade=2, maxGrade=8, payStandard=2.0, payVip=3.0, stayMin=25, stayMax=45,
      spawnInterval=18, walkSpeed=14, minReputation=400, repAffinity=1.5,
      class="vip", fallback="negotiate", negotiateBonus=0 },
    { id="premium", name="Premium", color=Color3.fromRGB(220,130,255), emoji="💎",
      minGrade=6, maxGrade=8, payStandard=3.0, payVip=4.0, stayMin=40, stayMax=70,
      spawnInterval=35, walkSpeed=16, minReputation=1500, repAffinity=1.8,
      class="vip", fallback="negotiate", negotiateBonus=0.25 },
    { id="celebrity", name="Celebrity", color=Color3.fromRGB(255,90,90), emoji="🌟",
      minGrade=7, maxGrade=8, payStandard=4.0, payVip=8.0, stayMin=40, stayMax=60,
      spawnInterval=60, walkSpeed=16, minReputation=3000, repAffinity=2.2,
      class="vip", fallback="direct", stdMinGrade=7 },
}

GuestDefs.ById = {}
for _, t in ipairs(GuestDefs.Types) do GuestDefs.ById[t.id] = t end
function GuestDefs.Get(id) return GuestDefs.ById[id] end

-- ลบ GuestDefs.Roll() ทิ้งแล้ว (dead code): เคยสุ่มชนิดลูกค้าตาม weight
-- แต่ระบบปัจจุบันเดินตัวจับเวลาแยกต่อชนิดใน GuestService จึงไม่มีใครเรียกอีกต่อไป
return GuestDefs
