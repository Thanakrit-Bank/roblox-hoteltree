# PROJECT HANDOFF — ต้นไม้เก่าเเก่ เเละ โรงเเรม (Hotel Tycoon)

สรุปงานที่คุยกันทั้งหมด สำหรับส่งต่อให้ Claude Code ทำงานต่อ
(อ่านคู่กับ `CLAUDE.md` ที่มีรายละเอียด path/config/quirks)

**อัปเดตล่าสุด: 2026-10-11** — ตรวจเอกสารเทียบโค้ดทั้งหมด (โค้ดล่าสุด commit `2cdf5f5` · place v3940) · เพิ่มสรุปงาน ก.ย.–ต.ค. ที่ยังไม่เคยบันทึก (§3 ตารางบนสุด) · เขียน TODO §4 ใหม่ · แก้สูตร/ตัวเลขใน §5 ให้ตรงโค้ด
> 🔑 จุดเปลี่ยนใหญ่ที่ทำให้ข้อมูลเก่าใช้ไม่ได้: **ตัด SSS (เหลือ 8 เกรด)** · **ห้องเปลี่ยนชื่อเป็น `StandardRoom1-7` + ห้องคราฟ 90 แบบ (มี VIP แล้ว)** · **ลานดรอปกลางลานเดียว** · **Blueprint Craft + Item Core** · **ลูกค้าเดินแบบไม่วาร์ป (ยกเว้นลิฟต์) + ขาลงย้อนรอยเท้า** · **Inventory v2 / กระเป๋า 10 ระดับ** · **StartingCash เกมจริง = 1,000**

**รอบก่อนหน้า: 2026-08-20** — รอบใหญ่ (08-18→08-20): **ยกเครื่องการเดินลูกค้า (เข้า-ออกห้องผ่านประตูจริง ไม่มีวาร์ป) + งบลูกค้า/offline income ตาม occupancy จริง + ชุดโมเดลห้องใหม่ 7 แบบ + ถือไอเทมเป็นโมเดลจริง**
> 📈 **occupancy L5: 25.5% → 42%** (in-room 28.7% → 48.1%) โดยไม่เพิ่ม NPC · ค้างนิ่ง 0% · **ตกจากจุดจอดลิฟต์ 0** (แก้ 08-20: แท่นวาปเคยอยู่ใน `TreeSolid`) · เหลือตกประปรายจากขอบทางเดิน

**รอบก่อนหน้า: 2026-08-15** — ระบบลูกค้า 7 ชนิด + จับคู่ห้อง/เจรจา, แก้ pile-up ลิฟต์, ป้ายลูกค้า 2 บรรทัด, แถบสถานะห้อง, UI ย้ายขวา+กด B, แก้ hotbar x0, 🌐 แปล UI เป็นอังกฤษ
> รายละเอียดระบบใหม่ทั้งหมดอยู่ใน **memory files** (`guest-types-matching-2026`, `elevator-system`, `room-status-bar-2026`, `join-sync-race-fix`, `safezone-plot-box`, `ui-language-english-2026`, `test-values-to-revert`) — HANDOFF นี้เก็บสรุป + TODO
> 🟢 **L1-L5 ทำงานครบ** (ชั้นบน=ลิฟต์, ชั้นล่าง=เดิน) · ⚠️ **มีค่าเทสค้าง** (SSS inject/DbgLoad = IsStudio-guard · dev cheat เงิน = ไม่มี guard → ลบก่อนปล่อย)

---

## 0) ⚠️ อ่านก่อน — ย้ายเครื่องทำงาน

การแก้โค้ดผ่าน MCP อยู่ใน **Studio datamodel** เท่านั้น ไม่ได้ save ลงไฟล์เอง
**ถ้าย้ายเครื่อง/ปิด Studio โดยไม่กด Ctrl+S งานทั้งหมดหาย**

สิ่งที่ต้องย้ายไปเครื่องใหม่:
1. ไฟล์ `.rbxl` (กด Ctrl+S ก่อน) หรือ publish ขึ้น Roblox แล้วเปิดจาก cloud
2. โฟลเดอร์โปรเจกต์ที่มี `CLAUDE.md` + `PROJECT_HANDOFF.md` (สองไฟล์นี้คือความจำระยะยาว)
3. ติดตั้ง Roblox Studio MCP plugin บนเครื่องใหม่

### ตรวจว่าไฟล์มาครบหรือไม่ (ทำก่อนแก้อะไรทั้งสิ้น)
รันผ่าน `execute_luau` (datamodel = Edit) แล้วต้องได้ครบทุกข้อ:

| ตรวจ | ต้องได้ |
|---|---|
| `ReplicatedStorage.Modules.Reputation` | มีฟังก์ชัน `Doublings` + `AffinityMult` + `GuestBudget` |
| `ReplicatedStorage.Modules.Config` | มี `ReputationRefScale` + `GuestPipelineLeadByTree` |
| `ReplicatedStorage.Modules.GuestDefs` | **ไม่มี** `GuestDefs.Roll` แล้ว |
| `ServerScriptService.Services.CloudService` | มีอยู่ |
| `ServerStorage.PlotModels` | 5 โมเดล (Hotel Tree Level 1-5) |
| `workspace."Hotel Room"` | มี `Pull Room` (StandardRoom1-7) + `Craft Room` (9 zone) — `RS.RoomModels` ถูกเติมตอน runtime |
| `workspace."Hotel Material"` | มี `Base Drop` / `Item Drop` / `Core Material` |
| `ReplicatedStorage.Modules` | มี `RecipeDefs`, `RoomDesignDefs`, `BlueprintDefs`, `CoreTierDefs` |
| `ServerScriptService.Services.DataService` | `SCHEMA_VERSION = 5` |
| `ServerScriptService.Services.DataService` | `script_grep "UnlockedSlots = Config.StartingSlots, TreeLevel = 1"` เจอ |

ถ้าข้อไหนไม่ตรง = เครื่องเก่าไม่ได้ save → **แจ้งผู้ใช้ทันที อย่าเพิ่งแก้อะไร**

---

## 1) เป้าหมายงานรวม

เกม Roblox tycoon สร้างโรงแรมบนต้นไม้ (8 plots, ต้นไม้ 5 ระดับ, ห้องสุ่ม + ห้องคราฟ 9 zone, ลูกค้า NPC เข้าพักจ่ายเงิน, เก็บวัตถุดิบ/ขุด Core มาคราฟ) พัฒนาผ่าน Roblox Studio MCP

- **รอบก่อน:** ตรวจ/ปรับโมเดลต้นไม้, ทางเดินลูกค้า, ระบบชื่อเสียง, ระบบเมฆ, ปรับ UI/layout
- **รอบ 2026-09 → 10:** craft drop v3 (ลานกลาง), ตัด SSS, Blueprint Craft M1-M9, Item Core, ระบบเดินลูกค้ารอบ 5-8, Inventory v2 — ดู §3 ตารางบนสุด
- **รอบ 2026-07-22:** ปรับบาลานซ์ Reputation เป็นสเกล log2, แก้ throughput ของโรงแรม (P1 pipeline), คุมจำนวน NPC (P3), ลบ dead code (P4)

---

## 2) การตัดสินใจที่ตกลงกันแล้ว (ล็อกแล้ว)

### ระบบชื่อเสียงโรงแรม (Reputation)
- **โมเดลคำนวณ: แบบ B** — คำนวณจากสถานะปัจจุบัน (ห้องที่มีตอนนี้ + เลเวลต้นไม้) **ขายห้องทิ้ง → ชื่อเสียงลด**
- **ผลต่อลูกค้า: เลือกครบทั้ง 3 ข้อ**
  1. ลูกค้ามาถี่ขึ้น (spawn เร็วขึ้นตามชื่อเสียง)
  2. ปลดล็อกลูกค้าเกรดสูงเมื่อชื่อเสียงถึงเกณฑ์ (ปัจจุบัน Business≥100, Couple≥200, VIP≥400, Premium≥1500, Celebrity≥3000)
  3. โอกาสได้ลูกค้าเกรดสูงมากขึ้น (ผ่าน repAffinity)
- **ยิ่งห้องเกรดสูง/ระดับสูง + ต้นเลเวลสูง → ชื่อเสียงยิ่งมาก** (grade² weighting)
- ⚙️ **ตัวเลขบาลานซ์ทุกตัวปรับได้อิสระ** (ล็อกแค่ "รูปแบบระบบ" ไม่ใช่ตัวเลข) — `ReputationRoomBase`,
  `ReputationTierFactor`, `ReputationTreeBonus` และ `minReputation` ใน `GuestDefs` แก้ได้ตามต้องการ
- **Decoration: เว้น hook ไว้ก่อน** (ยังไม่มีระบบตกแต่งในเกม) — จุดฉีดในอนาคต = `Reputation.ComputeFromPlot`

### ระบบเมฆ (Clouds)
- ก้อนเมฆบล็อกโปร่งใสขุ่น สุ่มกระจายอัตโนมัติ ลอยซ้าย→ขวาช้าๆ วนลูป
- ทะลุผ่านผู้เล่นได้ (CanCollide=false)
- **กลไกดูด:** สัมผัสผู้เล่น 1.5 วิ → ดูดเข้าไปลอยกลางก้อนเมฆ (ขยับเองไม่ได้) → ติด 1.5 วิ → ปล่อยตกลงพื้น (fall damage เดิมทำงาน)
- ค่าล่าสุด (2026-07-23): **สูงสุ่ม 800-1100 studs ต่อก้อน, 128 ก้อน, ก้อนใหญ่สุด ~48** — แก้ที่ `Config.CloudHeightMin/Max`
  เมฆอยู่เหนือต้น L5 (สูง 430) ⇒ เป็นฉากหลัง ผู้เล่นปกติไม่ถูกดูด (กลไกดูดยังอยู่ในโค้ด)

### Reset ตอนอัปเกรดต้นไม้
- ทุกครั้งที่อัปเกรดเลเวลต้นไม้ → ล้างลูกค้า+NPC ทั้งหมดของ plot นั้น + สร้างพนักงานต้อนรับใหม่ตำแหน่งถูกต้อง (กันลูกค้าบนต้นไม้บัค)

### Plot spacing
- ปรับ `PlotSpacing` 260 → **540** เพื่อรองรับต้น L5 (กว้าง 460) ไม่ให้ซ้อนทับ (เหลือช่องเดิน 80 studs)

### UI คิว
- **ลบป้ายคิวรายห้องทั้งหมด** เหลือแค่ UI แสดงคิวรวมทุกห้อง **ไว้ซ้ายจอ**

---

## 3) สถานะปัจจุบัน (เสร็จแล้ว ✅)

### 🆕 รอบ 2026-08-30 → 10-12 (สรุปจาก git log — ไม่เคยบันทึกในไฟล์นี้มาก่อน)
| งาน | วันที่ | สรุป |
|---|---|---|
| **ขึ้น git + Git LFS** | 08-30 | repo `Thanakrit-Bank/roblox-hoteltree` · `place/HotelTree.rbxl` ผ่าน LFS · `scripts/export_from_studio.py` · ท่าถือ off-hand ใส่ id แอนิเมชันจริง |
| **StartingCash แยก Studio/เกมจริง** | 09-20 | `IsStudio and 100B or 1000` — 100B เคยหลุดเข้าเกมจริง |
| **ล้าง Config ที่ไม่มีคนอ่าน** | 09-18→19 | ลบ `ReputationCap*`, `Reputation.GuestCap`, `AutoSaveInterval`, `MaterialStackCap` · ลบ `RollUI`/`RollController`/`RequestRoll`/`RequestBuyRoll` |
| **🍬 craft drop v3 — ลานกลางลานเดียว** | 09-26→28 | เลิกลานต่อแปลง (`จุดทดสอบดรอปวัตถุดิบ` + `DropPadRef`) → `โซนทดสอบไอเทมดรอปทั้งหมด` 200×200 · ของดรอป = ชิ้นส่วนจริงของต้น (id = ชื่อ part) · `MaterialDropWeights` · ต้นฉบับย้ายไป `Hotel Material/Base Drop/<zone>` · ปุ่ม HUD "Go to gathering yard" (`RequestTeleportToGatherZone`) · dl-027 ต้นทุก zone + dl-028 spacing 8 |
| **วาร์ปเข้าแปลงไปหน้าโต๊ะคราฟ** | 09-28 | `teleportCharToPlot` วางหน้า `CraftPrompt` 3.5 studs |
| **checkout จ่ายเงินตรง** | 09-29 | dl-016 `AddCash` · dl-017 `IncomePerSec` · dl-018 `DbgLoad` IsStudio guard |
| **ห้องเปลี่ยนชื่อ `StandardRoom1-7`** | 09-30→10-01 | migration v2 · ต้นฉบับย้ายไป `workspace."Hotel Room"."Pull Room"` · ประตูชื่อ `Door`/`DoorsideOrange` (ชื่อไทยยังเป็น fallback) · วางห้องจัดกลาง bbox · Tool/hotbar แสดง displayName |
| **✂️ ตัดเกรด SSS** | 10-01 | เหลือ F..SS 8 เกรด · migration v3 ย้ายเกรด 9→8 · pity `rareGrades={"SS"}` · GuestDefs maxGrade 8 (celebrity 7-8) |
| **🛠️ Blueprint Craft M1-M9** | 10-02→06 | `RecipeDefs`/`CoreTierDefs`/`BlueprintDefs`/`RoomDesignDefs` (45 แบบ → **90 ห้องโซน รวม VIP 45**) · `syncCraftRooms` · `RandomId({pool="pull"})` แท่นสุ่มให้แต่ห้องธรรมดา · `RequestCraftRoom` · recycle (M7) · ทิ้งห้อง `RequestDiscardPlacedRoom` · AuraRing ย้ายไป client `RoomGradeFxController` (M8) · Blueprint ดรอป 0.5% · migration v4 ล้างห้อง/สูตร · `CraftController` ใหม่ live ตั้งแต่ v3741 |
| **กระเป๋าไม่จำกัดช่อง + cap 9999** | 10-02→03 | `SlotCap = math.huge` · hotbar ScrollingFrame · ShopSync ส่งซ้ำหลังโดน rate-limit (x0) · migration v4 seam |
| **อวตารจริง 50% (11c)** | 10-06 | เฉพาะชนิด class ไม่ใช่ vip · attr `GuestClass`/`UsedRealAvatar` · Garden prompt range |
| **🚶 ระบบเดินลูกค้ารอบ 5-8** | 10-07→09 | นโยบาย **"วาร์ปได้แค่ลิฟต์"**: ลบวาร์ปจัดแนว/กลางห้อง/teleport-15-jumps/90 วิ · กันติด = กระโดด ≤3 → `unstuckTo` waypoint+3 · ต้องเดินถึงกลางห้องเอง (`isAtRoomCentre`) · **ขาลง = ย้อนรอยเท้า `followTrail`** (เลิก `walkDownReversed`) · edge probe A1/A2 · คู่รักเดินตามรอยเท้า (B-k2) · แยกตกจริงกับเดินลงลาด (C) · r8: A1 ข้ามกระโดดเฉพาะขาออก · telemetry ต่อตัว |
| **⛏️ Ore → Item Core** | 10-08 | `OreService` ขุด `F..SS Stone` ในโซน `โซนทดสอบดรอป Item Core` → `Core_F..Core_SS` · cooldown ต่อ tier |
| **🎒 Inventory v2** | 10-11 | แท็บ Rooms / Items + Archive · `Config.BagLevels` 10 ระดับ คิด `units` (100→1500) · `ShopService.ItemCap/FreeUnits` · migration v5 (blueprint ในกระเป๋า → Learned) · NumberFormat $500K |

> ⚠️ แถวในตารางด้านล่างเป็น**บันทึกประวัติ** — แถวที่มี "⏩ ถูกแทนแล้ว" หมายถึงพฤติกรรมนั้นเปลี่ยนไปแล้วในตารางข้างบน

### 🆕 รอบ 2026-08-18→20 (session ล่าสุด) — ดูรายละเอียดใน memory files
| งาน | วันที่ | สรุป |
|---|---|---|
| **offline income ตาม occupancy จริง** | 08-15 | `estimatedOfflineRate` = fullRate × occupancy(จาก GuestBudget) × avgPayMult · เลิกคิดเรตเต็ม 100% ที่ overpay |
| **งบลูกค้าต่อแปลง แทน cap ต่อชนิด** | 08-15 | `GuestBudget(rep, rooms, treeLv)` + `TypeShareCap` · โหลด 616→480 NPC/เซิร์ฟเวอร์ · ผูกกับจำนวนห้อง |
| **ชุดโมเดลห้องใหม่ 7 แบบ** | 08-15 | `ห้องพักธรรมดา-1..7` แทน candy 12 ตัว (backup `ServerStorage.RoomModels_OLD_candy`) · `computeDoorAngle` เปลี่ยนไปใช้ทิศที่ชิ้นประตูหันจริง |
| **ลบ FACE_OVERRIDE → FACE_ROTATE** | 08-18 | มุมโลกไม่หมุนตาม HotelFaceAngle = เพี้ยน · auto ถูกแล้ว L2 15/15 L3 33/33 (+ `FACE_ROTATE[3][6]=-90°`) |
| **แท่นอัปเกรดหายตอนเทส** | 08-18 | ผู้ใช้ย้ายโมเดลเข้าโฟลเดอร์ → เพิ่ม `findWs()` (ลูกตรง → ค้นลึก) |
| **พนักงานต้อนรับซ้อนตอนอัปเกรด** | 08-18 | race จาก `makeGuestModel` yield ก่อน parent → lock + double-check + Reposition ย้ายแทนสร้างใหม่ |
| **คู่รักเกิดเป็นคู่** | 08-18 | `spawnPartner=true` · 2 ตัวละคร นับเป็น 1 ทุกระบบ |
| **ถือไอเทม = โมเดลจริง** | 08-19 | ToolService weld โมเดลย่อติด Handle ล่องหน (ห้อง 2.5 studs) + ตัดชิ้นจิ๋ว <0.12 |
| **ลูกค้าทะลุลำต้นได้** | 08-19 | `OffPath` ทั้งคลาส → `TreeSolid` (เดิมเฉพาะใบไม้) · บันได/กิ่ง/ราวคงชน · ⚠️ **กว้างเกินไป → ทำให้ตก ดูแถวล่าง** |
| **ประตูห้องทะลุได้** | 08-19 | `CanCollide=false` ทุกบาน (3 ที่: RoomModels / workspace / บังคับตอน clone) |
| **เสียลูกค้า → เดินกลับก่อนหาย** | 08-19 | `leaveWithoutRoom` (เจรจาไม่สำเร็จ / ไม่มีห้อง VIP) เดินกลับจุดเกิดแล้วค่อย fade |
| **AgentRadius 2.0 / Height 5** | 08-19 | วัดตัวจริง 3.2-4.2 × 5.1-6.0 · reachability ไม่ลด (L3 33/33, L5 33/66) |
| **stuck 4 วิ + retry ครั้งที่ 4** ⏩ ถูกแทนแล้ว (ต.ค. ไม่ Destroy/teleport) | 08-19 | หา path ไม่ได้ → retry ทุก 0.6 วิ ครบ 4 = จางหาย+Destroy · แก้ป้ายสถานะซ้ำ |
| **WalkSpeed 16 · SPAWN_EDGE 180 · stay-scale** | 08-19 | `GuestStayByTree {1.0,1.15,1.35,1.6,1.85}` · L5 in-room 28.7%→38.1% |
| **🚪 ขาเข้า: เดินตรง+ทะลุประตู** | 08-20 | เลิกแวะกิ่งเป็นขั้นบังคับ · `3c-enter` MoveTo ทะลุบานประตู · เข้าเอง 14/14 วาร์ป 0 |
| **🚪 ขาออก: ปรากฏกลางห้อง+เดินออก** ⏩ ถูกแทนแล้ว (ต.ค. ขาลงย้อนรอยเท้า) | 08-20 | `exitRoom` เลิกวาร์ปไปกิ่ง · `walkOutOfRoom` ทะลุประตูออก · 19/19 วาร์ป 0 · L5 in-room 48.1% |
| **🧪 Full test L1-L5 (ห้องจริง)** | 08-20 | ทดสอบ 5 ระดับด้วยห้อง+ลูกค้าจริง · พบปัญหา 5 ข้อ · **แก้ครบทั้ง 5** (ดูแถวล่าง + memory `fulltest-l1-l5-2026-08-20`) |
| **error `ReleasePlot:998`** | 08-20 | `guestsByPlot[plotIdx] = {}` แทน `nil` + guard ก่อนลูปหาห้อง (coroutine ยังรันตอนผู้เล่นออก) |
| **`DbgLoad` ไม่สร้างห้องจริง** | 08-20 | เรียก `PlotService.RequestPlaceRoom` + ปลดล็อกช่องอัตโนมัติ + หมุนครบ 7 โมเดล ⇒ **ผลเทสก่อน 08-19 ทั้งหมดวัดโดยไม่มีผนัง/ประตู** |
| **`GuestInRoomByTree` วัดใหม่** | 08-20 | `{0.52, 0.26, 0.60, 0.58, 0.51}` จากห้องจริง tier 1 (ค่าเดิมวัดจาก DbgLoad grade9/tier9 = สภาพต่างกันมาก) |
| **WalkSpeed ขาลง 16→12** | 08-20 | `exitRoom` + ก่อน `walkDownReversed` (ขาเข้าคง 16) — ลดพุ่งหลุดขอบตอนเลี้ยวโค้งบันได |
| **🎲 อัปเกรดแท่นสุ่มห้อง** | 08-22 | luck multiplier (`weight × luck^(grade-1)`) · `Config.RollerLevels` 5 ระดับ (luck 1.00→1.50 · ราคา 150K→1.2B) · prompt ที่ชิ้น `ปุ่มอัปเกรด` ในโมเดล `จุดสุ่มห้อง` + popup แสดงโอกาสก่อน→หลัง · วัดจริง 4,000 ครั้ง: **เกรด A+ 4.8%→24.8%** — memory `roller-upgrade-2026-08-22` |
| **🔄 โมเดลแท่นสุ่มใหม่ `จุดสุ่มห้อง`** | 08-22 | ผู้ใช้เปลี่ยนชื่อ+โมเดล (offset -116→-126) · แก้จุดเดียวที่ `cloneRef` + คงชื่อ instance ใน plot เป็น `แท่นสุ่มห้อง` ⇒ โค้ดอีก 6 จุดไม่ต้องแตะ · ระบบสุ่ม 4 แท่น (`แท่นแสดงห้อง 1-4`) กลับมาทำงานครบ |
| **🏪 ระบบร้านค้า + กระเป๋า** | 08-21 | `ShopDefs` 6 ไอเทม (ยาเลือด/ยาความเร็ว/คบเพลิง/เชือก/จอบ/ขวาน) **effect ครบทุกตัว** · `ShopService` ซื้อ/ใช้/อัปเกรด · `ShopUI` + popup กระเป๋า · `Config.BagLevels` 5 ระดับคุม **stack cap + จำนวนช่องพก** (แทน `MaterialStackCap` คงที่) · ⚠️ โบนัสจอบ/ขวานยังไม่เทส end-to-end — memory `shop-and-bag-system-2026-08-21` |
| **🏪 Shop + ที่อัปเกรดกระเป๋า → ทุก plot** | 08-21 | `cloneRef` + `placeFolderModel` แบบเดียวกับแท่นสุ่ม/คราฟ · offset จากตำแหน่งจริงในโฟลเดอร์ (Shop -145,-88 → ภายหลัง -150,-82 · กระเป๋า -139,-108) · 8/8 plot ก้นแตะผิวแท่น ทิศตรงกับแท่นสุ่ม ไม่ทับกัน · ⚠️ แก้ `placeFolderModel` + การ anchor ให้รองรับ **BasePart/Union เดี่ยว** (กระเป๋าเป็น UnionOperation → เดิมไม่ถูก anchor ตกจมใต้แท่น) · ยังไม่ต่อระบบ/prompt |
| **🚫 แก้ "ตกจากขอบ" 2 ทาง — ถอดออกทั้งคู่** | 08-21 | (1) **fall guard** ดึงกลับตอนร่วง → A/B in-room 52.1% vs 52.6% = ไม่ต่าง (2) **ราวกันตกล่องหน** ขอบกิ่ง/สะพาน 507 ชิ้น → A/B in-room +18% **แต่ไม่ลดการตก** (17.3 vs 11.7) ผู้ใช้ประเมินว่าไม่คุ้มจึงสั่งถอด · **โค้ดออกหมดแล้ว ต้นไม้กลับเป็นสภาพเดิม** · 🔑 การตกครึ่งหนึ่งเป็นขาลงที่จ่ายเงินแล้ว = ไม่กระทบรายได้ — memory `guard-rails-2026-08-21` |
| **🪄 FlyingCarpet = ไอเทมในคลัง** | 08-22 | `ShopDefs` entry `hidden=true` + **`readyTool=true`** (clone Tool ทั้งตัวจาก ServerStorage — สร้างใหม่แล้ว weld จะทำ Script/Animation ข้างในหาย) · `loadCarpetTemplate` กวาดจาก `workspace`/**`StarterPack`**/ServerStorage ตอน `ToolService.Init` · `giveTestCarpet` (Studio-guard) เติม `profile.ShopItems.FlyingCarpet = 1` · ⚠️ **นับ 1 ช่องกระเป๋า** · 🟡 ยังบินไม่ได้ (asset permission ของ Animation ในตัวโมเดล) |
| **🎒 แก้ hotbar/ไอเทมใช้งาน 5 ข้อ** | 08-23 | (1) hotbar โชว์ **โมเดลจริง** ของไอเทมร้าน/พรม (`isShop` → `RoomIconBuilder.CreateShop`) (2) ใช้หมดแล้ว **ช่องเคลียร์** (`render` เช็ค `toolForKey`) (3) **ของอื่นไม่เด้งมาแทนช่องที่ว่าง** — `ToolService.Refresh` เขียนใหม่รอบ `carriedByUser` (เซ็ต "ควรพก") + `seenByUser` + `firstRun` seed (4) **ยาความเร็ว: เวลานับถอยหลังบนจอ (`BuffGui`) + กินซ้ำ = รีเซ็ตเวลา ไม่ซ้อน** (`SpeedBoostLeft`) (5) **ยาเลือดใช้ได้แม้เลือดเต็ม** · 🔴 กับดัก: `Tool:Activate()` จากสคริปต์ client ยิง `Activated` **2 ครั้ง** ฝั่ง server (คลิกจริง = 1) — เทสต้องใช้ `user_mouse_input` — memory `shop-and-bag-system-2026-08-21` |
| **🎒 ผู้เล่นจัดช่อง hotbar เอง** | 08-23 | ระบบเติมช่องว่างให้**เฉพาะไอเทมที่เพิ่งได้มาใหม่**เท่านั้น · ที่เหลือผู้เล่นลากจากคลังเอง (remote ใหม่ `RequestCarryItem` → `ToolService.SetCarried`) · ชุดที่พกเก็บใน **`profile.Carried`** + `profile.SeenItems` (persist ข้ามเกิดใหม่/ออกเกม) · ลากออกนอกบาร์ = **เลิกพก ไม่ใช่ทิ้ง** · ช่องเต็มแล้วลากเข้า = แจ้งเตือน ไม่แอบไล่ของเดิมออก · ⚠️ ต้องมีหน้าต่าง `pendingCarry`/`suppress` 3 วิ กันชนกับกลไกล้างช่อง/autofill — memory `shop-and-bag-system-2026-08-21` |
| **🪄 พรมบินใช้งานได้แล้ว** | 08-23 | ต้นเหตุจริง = `Humanoid.MoveDirection` เป็น 0 เสมอตอน `PlatformStand`/`WalkSpeed=0` (ไม่ใช่แอนิเมชัน) → อ่านปุ่มจาก `UserInputService:IsKeyDown` ตรง ๆ + จอย · แถมสลับ `SitR15` เป็น `rbxassetid://2506281703` (Roblox เป็นเจ้าของ) แก้ error สิทธิ์ asset · **เทส: กด W บินไป 218.6 studs** · 📱 มือถือยังไม่รองรับ — memory `flying-carpet-fixed-2026-08-23` |
| **🌾 ดรอปวัตถุดิบ = ลานประจำแปลง** ⏩ ถูกแทนแล้ว (09-26 ลานกลางลานเดียว) | 08-23 | จุดใหม่ **`จุดทดสอบดรอปวัตถุดิบ`** (Part 100×50) ในโฟลเดอร์ `ตำแหน่งวางโมเดลต่างๆ` → clone ลงทุก plot (offset +225,−200) · `MaterialService` เลิกวนโฟลเดอร์ `ดรอปของเกรด N` (ยังอยู่ใน workspace แต่ไม่ใช้) · `Config.HarvestMaxPerPlot = 8` · เทส: 8/8 แปลง เกิด 64 ชิ้น ฐานแนบผิวลานพอดี เก็บด้วย E ได้ · ✅ **โบนัสขวานเทสผ่าน end-to-end แล้ว** (x3→x9 ผ่าน off-hand) · ⚠️ โฟลเดอร์ `เทสดรอป` ยังว่าง (ผู้ใช้จะใส่โมเดลเอง) — memory `material-drop-per-plot-2026-08-23` |
| **🏷️ tag ไอเทม passive/active** | 08-23 | `ShopDefs` ทุกไอเทมมี `tags = {...}` (ใส่ได้ทั้งสองถ้ามีเอฟเฟคทั้งสองแบบ) · **ช่อง off-hand รับเฉพาะ tag `passive`** (เดิมเดาจาก `kind ~= "consumable"`) · helper `ShopDefs.HasTag/TagsOf` · แสดงเป็นชิปในหน้าร้าน + บรรทัดอธิบายใน popup ซื้อ + คลัง tab Items + ToolTip |
| **🤚 ช่อง off-hand (มือซ้าย)** | 08-23 | ไอเทม equip ใส่มือซ้ายได้ = **effect passive ทำงาน (แสง/สตามินา/โบนัสเก็บของ) แต่กดใช้ไม่ได้** · ไม่ใช่ Tool แต่เป็นโมเดล weld ติด `LeftHand` (Roblox ถือ Tool ได้ทีละชิ้น) · `profile.OffHand` + attribute `OffHandItem` + remote `RequestOffHand` · ช่อง "OFF" ซ้ายสุดของ hotbar (ลากใส่/ลากออก) · **ไม่กินช่องกระเป๋า** · ยา (consumable) ใส่ไม่ได้ · เทสถือ 2 มือพร้อมกันผ่าน — memory `shop-and-bag-system-2026-08-21` |
| **🖼️ หน้าร้านแสดงรูปสินค้าจริง** | 08-23 | แถบสีในแถวสินค้า → **กรอบไอคอน 58×58 โมเดลจริง** (`RoomIconBuilder.CreateShop`) · popup ยืนยันซื้อได้ไอคอน 62×62 (ล้าง ViewportFrame เดิมก่อนสร้างใหม่ กันซ้อน) · `buildViewport` รับ **`distMult`** ใหม่ — `CreateShop` ใช้ 2.2 เพราะค่าเดิม 1.35 เห็นแค่ ~72% ของโมเดล (ขวดยา/คบเพลิงโดนครอบหัว-ท้าย) |
| **🔥 ต้นตอ "ลูกค้าตกจากต้นไม้"** | 08-20 | **`แท่นวาปชั้นN` (จุดจอดลิฟต์) + `ฐาน` ถูกกวาดเข้า `TreeSolid`** เพราะเงื่อนไข `cls == "OffPath"` → วาร์ปขึ้นลิฟต์แล้วยืนไม่ได้ · แก้เป็น **เช็คชื่อ `ลำต้น`/`ใบไม้` ตรงๆ + `else → Default`** ⇒ TreeSolid 11→2 ชิ้น · **hotspot ลิฟต์ 0** |

### รอบ 2026-08-13→15 — ดูรายละเอียดใน memory files
| งาน | วันที่ | สรุป |
|---|---|---|
| **แก้ pile-up L3 + เช็ค L1-L5** | 08-13 | ห้อง "ชั้น1" สูงเดินไม่ถึง (148wp) → `guestElevatorPlan` threshold -12→-50 + `walkToPadFront` cycle 4 ด้าน · L3 เต็ม13→20 · L4/L5 ลิฟต์รับครบ · L1 กองเบา · **L2 ไม่มีลิฟต์=กองเบา (ผู้ใช้ยอมรับ)** |
| **ระบบลูกค้า 3→7 ชนิด + จับคู่/เจรจา** | 08-14 | เกรด+คลาส VIP · payStandard/payVip · เจรจา (VIP/Premium) · เซเลบ VIP-only · เทส: celeb vip3/std0, premium เจรจาสำเร็จ |
| **ป้ายลูกค้า 2 บรรทัด + สถานะเดินไป/กลับ** | 08-14→15 | LblType/Lbl · Going to room[ชื่อ+เกรด+Lv] / Leaving · ซ่อนชื่อ Humanoid built-in (Guest_G11) |
| **แถบสถานะห้อง** | 08-13 | BillboardGui: Vacant/Reserved/Staying+countdown+เกรด · MaxDist 75 · SyncReserved |
| **แก้ hotbar x0 ตอน join** | 08-13 | RequestRoomSync (client ขอ sync คลังหลังต่อ handler) · pattern นำกลับใช้ได้ |
| **safezone box + UI ย้ายขวา + กด B** | 08-12→15 | safezone อิงแท่น Plot · panel info→ขวา · ปุ่มกระเป๋า→ซ้ายบน + B toggle |
| **เลข rep แสดง Abbreviate สม่ำเสมอ** | 08-14 | TreeUpgrade/prompt/notify ใช้ NumberFormat.Abbreviate (K/M/B) เหมือนเงิน |
| **🌐 แปล UI เป็นอังกฤษทั้งหมด** | 08-15 | 18 ไฟล์ (Modules/StarterGui/Services) · คอมเมนต์+ชื่อ instance ยังไทย |
| **ลิฟต์พื้น L1-L2 เอาออก** | 08-12 | `setupTeleportStand` level>=3 เท่านั้น |
| **SSS inject เทส (IsStudio)** ⏩ ถูกแทนแล้ว (seed `8_`/`1_StandardRoom1`) | 08-13 | DataService.Load เติมห้อง SSS 12 โมเดล×66 ในคลัง (เฉพาะ Studio) |

### รอบก่อนหน้า (2026-07)
| งาน | สถานะ | รายละเอียด |
|---|---|---|
| ตรวจโมเดล L1-5 + re-sync template | ✅ | pad ครบ, modifier ถูก, วางห้อง skew/gap 0.00 ทุกจุด |
| ระบบอัปเกรดต้นไม้ L1→L5 | ✅ | ห้อง persist ข้ามอัปเกรด, ราคา/ช่องครบถึง 66 |
| **ทางเดินลูกค้า L4** | ✅ **42/42** | ทางลาดล่องหน 39 เส้น — เดินถึงครบทุกห้อง (ยืนยันด้วยลูกค้าจริง) |
| **ทางเดินลูกค้า L5** | ⚠️ **41/66** | ครบชั้นล่าง-กลาง; เหลือ 25 ห้องบนสุด (y225+) ที่ถูกกิ่ง/ลำต้นล้อม |
| Reset ลูกค้า+NPC ตอนอัปเกรด | ✅ | `GuestService.ResetPlot` กวาดผ่าน OwnerPlotIdx attr (จับครบทุกเฟสรวมคนเดินกลับ) |
| Plot spacing 540 | ✅ | L5 ไม่ซ้อนทับ ช่องเดิน 79-80 studs |
| UI คิว (ลบรายห้อง + รวมไว้ซ้าย) | ✅ | ลบ QueueBB + SyncSlotQueue remote; QueuePanel ย้ายซ้ายจอ |
| **ระบบชื่อเสียง (Reputation)** | ✅ | model B + effect 1,2,3 ครบ; UI "⭐ ชื่อเสียง" ซ้ายจอ; ทดสอบผ่าน (rep 132 จาก 3 ห้อง, ลดเหลือ 4 หลังขาย, ปลดล็อก 3 ชนิดที่ rep สูง) |
| **ระบบเมฆ (Clouds)** | ✅ | 128 ก้อน สูง 15 ใหญ่สุด ~48; กลไกดูดทดสอบผ่าน (grab@1.5s → hold 1.5s → ปล่อยตก) |
| **Reputation สเกล log2** | ✅ 2026-07-22 | เดิมตันที่ rep 750/2100 → เปลี่ยนเป็น `Doublings = log2(1+rep/100)` ทุกสูตรอ้างอิงตัวนี้; effect 3 (`repAffinity`) โตตาม rep แล้ว (เดิมเป็นค่าคงที่) |
| **P1 pipeline จองห้องล่วงหน้า** | ✅ 2026-07-22 | reception จองห้องที่ "กำลังจะว่าง" ได้ → **utilization 40% → 71%**, throughput ~2 เท่า |
| **P3 hard cap NPC ต่อแปลง** | ✅ 2026-07-22 | `activeByPlot` ครอบทั้งวงจรชีวิต, cap นับที่เดียว → NPC จริงไม่เกิน `cap × 3 ชนิด` (วัดได้ 23.6/24) |
| **P4 ลบ dead code** | ✅ 2026-07-22 | ลบ `GuestDefs.Roll()`; มาร์ค `weight` ว่าไม่ใช้แล้ว |
| **ตรวจระบบทั้งเกมใน Play mode** | ✅ 2026-07-23 | ผ่าน 11/12 ระบบ; console สะอาดตลอด |
| **อัปเกรดต้นไม้ต้องปลดล็อกช่องครบก่อน** (feedback) | ✅ 2026-07-26 | `UpgradeTree` เพิ่มเกณฑ์: `UnlockedSlots >= SlotsPerTreeLevel[cur]` (ปลดครบทุกช่องของระดับปัจจุบัน) ก่อน cost/rep · prompt โชว์ 🔓{max} (🔓6 ที่ L1, 🔓15 ที่ L2...) · ทดสอบ F จริง: 3/6→บล็อก "ปลดล็อกช่องให้ครบก่อน (3/6)", 6/6+rep→อัป L2 สำเร็จ + พนักงานรีตำแหน่งถูก |
| **Safe zone: plot ตัวเองไม่โดน fall damage** (feedback) | ✅ 2026-07-26 | `CharacterService.inOwnSafeZone` — อยู่ใน XZ ≤ `Config.SafeZoneRadius`(270) จาก Base ของ plot **ตัวเอง** → ข้าม fall damage · ทดสอบ: ตก 300 ในโซน = 0 ดาเมจ (Health 100), ตกนอกโซน 400 = ตายปกติ · (อันตรายเดียวในเกม = fall damage; เมฆอยู่ 800+ ไม่ถึง plot) |
| **ย้ายเมฆขึ้นสูง 800-1100 (สุ่มต่อก้อน)** | ✅ 2026-07-23 | `CloudHeight` → `CloudHeightMin/Max` + helper `randomCloudY()`; ทดสอบ: y 801-1099, ยืนพื้น 20 วิ ไม่ถูกดูด, เล่นได้โดยไม่ต้องปิดเมฆ |
| **ทดสอบ unlock + วางห้อง L1-L5 ครบ** | ✅ 2026-07-23 | unlock: กันลัดคิว/หักเงินเป๊ะ/cap ตามระดับ ✓ · วางห้อง: L1-L5 วางครบทุก pad (6/15/33/42/66) ไม่มี error · อัป tier ✓ · gating F อัป L1→L5 ผ่านตามเกณฑ์ rep ✓ |
| **ตรวจพฤติกรรมลูกค้า L1-L5** | ⚠️ 2026-07-23 | 3 ชนิดปลดล็อกถูก (premium ที่ rep≥1500); เดินถึงห้อง L1/L2/L4 ดี, L3/L5 มีปัญหา (→ §4 ข้อ 1) |
| **แก้ animation spam ลูกค้า** | ✅ 2026-07-23 | `makeGuestModel` ล้าง Idle/Walk/Run/Jump/Fall/Swim/Climb/Mood Animation=0 ก่อนสร้างโมเดล → console สะอาดทั้งที่มีลูกค้าเยอะ |
| **แก้พนักงานต้อนรับจมในต้นไม้ L5** | ✅ 2026-07-23 | `receptionAnchorPos` raycast สแกน -Z หาพื้นโล่งพ้นบันได/ราก + หันหน้าหาคิว; L5 ย้าย z-80→-100 ทับต้นไม้ 0, L1 คงที่ -80 ไม่ regression |
| **ตรวจการวางโมเดล 12 แบบ + อัป tier ทุกระดับ** | ✅ 2026-07-23 | วาง 66 ห้อง L5 (ครบ 12 โมเดล) gap=0.00 ทุกโมเดล; อัป tier→t5 gap ยัง 0.00; L1 gap 0.00 — ชิดพื้นเป๊ะทุกกรณี |
| **ระบบเดินลูกค้า: ไม่เดินบนราว + กลับทางเดิม** | ✅ 2026-07-23 | (1) `PlotService.applyGuestPathModifiers` classify runtime ทุกระดับ: ราว/รั้ว=Railing, แกน=เดินได้, ลำต้น/ใบไม้=OffPath (L1/L2 เดิมไม่มี modifier เลย) · (2) `Railing` cost `math.huge`→**800** (มีขอบเขต ข้ามได้ถ้าจำเป็น) → L2 3→15/15, L3 8→30/33 · (3) `GuestService` breadcrumb เดินกลับทางเดิม · ยืนยัน: เดินบนราว L1/L4=0%, L2=3%, L3=8% |
| **แก้ตก/ทะลุลำต้น L1+L2** | ✅ 2026-07-23 | (1) `PlotService.makeEdgeStrips` generate EdgeCost strips (4/pad, NoDrop) รอบ SlotPad ตอน runtime สำหรับระดับที่ template ยังไม่มี (L1/L2) → **ตกจากต้น 0 ครั้ง** (จากเป็นระยะๆ) · (2) ลำต้น/ใบไม้ CollisionGroup=`TreeSolid` ไม่ชนกับ Guests (ผู้เล่นยังชน) → ลูกค้าเดินผ่านลื่น ไม่ติด/สะดุด, ทะลุลำต้นเชิงเวลา 88→67% · reachability L1 6/6, L2 15/15 ไม่ regression · ⏳ เหลือ **เดินบนราว 7% (ต้อง GuestRamp)** |
| **ย้ายพนักงานต้อนรับ + ลดตกหลัง checkout L2** (feedback) | ✅ 2026-07-23 | (1) พนักงานต้อนรับย้ายไป **หน้าบันไดทางขวา (+X) ห่างตีนบันได 18.2 studs** (`receptionAnchorPos`/`receptionQueuePos` x+24→+34) หันหน้าหาลูกค้า · (2) **ขาลงเปลี่ยน breadcrumb→pathfinding** + **`AutoJumpEnabled=false`** + **WalkSpeed 11 ตอนลง** → ตกลดจากบ่อย → ~1/45วิ |
| **จุดฐาน scale ตามต้น (scanClearGround) — apply L3-L5** (feedback รอบ 6) | ✅ 2026-07-26 | ยืนยันการแก้เดินทั้งหมดเป็น global (ทุกระดับได้แล้ว) · เจอ+แก้ปัญหา L5-specific: spawn/queue/หน้าบันไดเป็น offset คงที่ **ฝังในบันไดของต้น L5 ที่ใหญ่มาก** → ลูกค้าติดที่ฐาน 83% · แก้: `scanClearGround(plot,x)` raycast หาพื้นโล่งจริง (exclude Slots กัน raycast โดน EdgeCost) เลื่อนจุดฐานพ้นต้นทุกระดับ → L5 ติดฐาน 83%→63%, เข้าห้องมากขึ้น · L1 ไม่ regress (พื้น 15%, receptionist 18.2) · ⏳ L5 ฐานยังแออัดบ้าง (ต้นใหญ่) แต่ลูกค้าถึงห้อง |
| **แก้ตกขาลงจาก slot สูง (walkDownReversed)** (feedback รอบ 5) | ✅ 2026-07-23 | ต้นตอ: ขาลง pathfinding (pad→exit) + `AgentCanJump=true` เลือก **"กระโดดตกลงตรงๆ" (20 wp ลอยกลางอากาศ ถูกกว่าบันได 55 wp)** → ตกจาก L1 slot5-6 (y44) · `canJump=false` ก็ FAIL (บันไดมีช่องต้องกระโดด) · **แก้: `walkDownReversed` คำนวณ path ทิศขาขึ้น (exit→door) แล้วเดินย้อน** = ใช้บันไดเดียวกับขาขึ้น → **L1/L2 ตก=0**, flow หมุนปกติ |
| **แก้เดินยึกๆยักๆบนพื้น (reachRadius แนวราบ)** (feedback รอบ 4) | ✅ 2026-07-23 | ต้นตอ: `walkTo` วัดระยะถึง waypoint แบบ **3D** แต่ HRP ลอยเหนือ navmesh ~2-3 studs → ระยะ 3D ไม่ต่ำกว่า reachRadius (2.5-3) → ไม่ break → **stuck-detect เตะทุก waypoint (~3วิ/จุด)** = เดิน 4-6 studs หยุด 3วิ สลับ (WaypointSpacing 6 ยิ่งเห็นชัด) · **แก้: วัดแนวราบ (XZ) ไม่รวม Y** → บนพื้น **80%→0% หยุด**, บนต้น 3% หยุด, velocity ต่อเนื่อง 11 คงที่ |
| **EdgeCost strips (door-skip) ใช้ครบทุก L1-L5** (feedback รอบ 3) | ✅ 2026-07-23 | `buildTreeAndPads` ลบ EdgeCost ที่ bake ใน template (L3/L4/L5 = 4 ด้าน/pad) แล้ว gen ใหม่ 3 ด้าน/pad (เว้นประตู) เหมือนกันทุกระดับ · **GuestRamp คงเดิม** (L4=39 L5=97 ไม่ถูกลบ) · strip CanCollide=false = ไม่บล็อก navmesh (reachability ไม่กระทบ) · ยืนยัน L4 42/42, L5 guests เข้าห้องได้ 0 ตก · (fixes อื่นเป็น global อยู่แล้วทุกระดับ: fall-recovery, ขาลง pathfinding, receptionist, WaypointSpacing, stair-front) |
| **รีตำแหน่งพนักงานตอนอัปเกรด + fall-recovery + stair-front + WaypointSpacing** (feedback รอบ 2) | ✅ 2026-07-23 | (1) **`GuestService.RepositionReceptionist`** เรียกหลัง `rebuildTreeForLevel` ใน UpgradeTree → พนักงานรีตำแหน่งตามต้นใหม่ทุกครั้ง (ยืนยันฟังก์ชันทำงาน + call placement; live upgrade กด F ผ่าน MCP ไม่ทริก แต่โค้ดถูก) · (2) **descent fall-recovery:** walkTo return เมื่อ Y ต่ำกว่า waypoint >12 (ตก) → caller re-path จากจุดตก + ถ้าอยู่บนพื้นไกลจุดออกให้เดินกลับ (reset progress ไม่ teleport) → **ตก L2 = 0** · (3) **เช็คอิน: เดินไปหน้าบันได (rel +16,-87 ห่างตีน 10) ก่อนขึ้น** · (4) **WaypointSpacing 4→6** (ยาวขึ้นตามที่ขอ) — reachability 15/15 · ⚠️ trade-off: spacing ยิ่งยาว ราวยิ่งเพิ่ม (**4→7% · 6→10% · 8→15%**) ปรับได้ใน `walkTo` |
| **แก้ "หยุดก่อนเข้าห้อง/ติด/ตกหลัง checkout" L1** (feedback) | ✅ 2026-07-23 | (1) `walkToPadFront` รื้อใหม่: "เข้าใกล้ pad พอ = ถือว่าถึง" (arriveDist) เข้าห้องต่อเนื่องไม่ยืนแช่ final approach + **teleport เฉพาะ "ติดจริง" (ไม่คืบ 4 รอบติด) progress-based ไม่ใช่จับเวลา** → ยืนนิ่ง 57%→29%, ติด 3-6วิ หาย, **teleport กลางทาง = 0** (feedback 2: 12วิ ตายตัวตัดคนเดินทางยาว — แก้แล้ว) · (2) EdgeCost strip **เว้นด้านประตู** (3/pad) กันบล็อกทางเข้า · (3) breadcrumb ถี่ขึ้น 4→2 studs → ตกหลัง checkout ~นานๆครั้ง · reachability 6/6, 3/4 อยู่ในห้อง (เข้าครบวงจร) |
| **~~แท่นสุ่ม/โต๊ะคราฟต์โดนต้น L5 คลุม~~** | ✅ 2026-07-23 **ไม่เกิดจริง** | ที่ L5: ชิ้นส่วนต้นไม้ทับแท่น = 0, เดินถึงแท่น 5.4 studs (<14), path spawn→แท่น สำเร็จ, เรือนยอดอยู่สูง +311 studs |
| **ทดสอบ ResetPlot ด้วยการกด F จริง** | ✅ 2026-07-23 | กด F จริงผ่าน `user_keyboard_input` 2 รอบ (L1→L2→L3): pads 6→15→33, ลูกค้าเก่าถูกล้างครบ (4→0, 9→0), Receptionist สร้างใหม่ที่ rel(24,3,−80), ห้องทั้ง 3 persist |
| **ทดสอบกลไกดูดเมฆ** | ✅ 2026-07-23 | ยึด 1.6 วิ → คืน `Anchored`/`PlatformStand`/`WalkSpeed` ครบทุกครั้ง ไม่มีค้าง, HP ไม่ลด, cooldown 4.4 วิ ตรงสเปก |
| **แก้ ObjectText ค้างหลังขายห้อง** | ✅ 2026-07-23 | เพิ่ม `prompt.ObjectText = ""` ใน `refreshPrompt` — ทดสอบยืนยัน 2 รอบ |
| **แก้ `ReleasePlot` คืนต้นไม้ L1 + ล้าง `pendingRollModel`** | ✅ 2026-07-23 | เรียก `ResetPlot` + `rebuildTreeForLevel(...,1)` · ⚠️ เส้นทาง join→leave→join ยังไม่ได้รันจริง (ต้อง 2 ผู้เล่น) |
| **ยืดเส้นโค้ง Reputation ไม่ให้ตันปลายเกม** | ✅ 2026-07-23 | `AffinityDoublings` 6→10, `CapPerDouble` 1→0.85, `SpawnMax` เป็นเพดานตัวคูณจริง — ยืนยันค่าในเกมที่รันอยู่ |
| **ลดไฟห้อง: ตัด PointLight ตัวบอกเกรด + เพิ่มดาว ★** | ✅ 2026-07-23 | AuraRing (Neon) ยังเรืองแสง, ดาวในป้ายบอกเกรด (F=1★...SSS=9★), Emitter คงเดิม → ตัดไฟ 528 ดวง; ไฟที่เหลือคือโคมในโมเดลห้อง (งานออกแบบ) ยืนยัน AuraRing ไม่มี Light แล้ว |
| **จูน tier ให้มีความหมาย + ดันเกณฑ์ปลดล็อกลูกค้า** | ✅ 2026-07-23 | `TierFactor` 0.25→0.5 (tier 1→9 = ×5); VIP `minReputation` 60→200, Premium 250→1500; ทดสอบ effect 2 จริง: rep 216 = premium ยังล็อก ✓ |
| **ทดสอบ `ReleasePlot` join→leave→join (1 ผู้เล่น)** | ✅ 2026-07-23 | เรียก `Init()`+`AssignPlot`/`ReleasePlot` ใน VM เดียว: A(L5,66pad,ห้อง SSS)→ออก→L1 6pad ห้องหาย→B เข้าได้ L1 สะอาด ✓ |
| **อัปเกรดต้นไม้ต้องใช้เงิน + ชื่อเสียง (gating)** | ✅ 2026-07-23 | เพิ่ม `Config.TreeUpgradeRepReq {L2=80,L3=400,L4=1200,L5=3000}` + เช็คใน `UpgradeTree` + โชว์บน prompt (`$250K ⭐80`); ทดสอบกด F จริง: rep 0 บล็อก ✓, rep 82 อัปได้ ✓ |

**DataService template = `TreeLevel = 1` (ตรวจใน repo 2026-10-11)**

---

## 4) 📋 รายการที่ต้องทำในอนาคต (TODO — source of truth)

> **กฎ:** ต้องสรุปรายการนี้ท้ายทุกงาน คู่กับการเตือน Ctrl+S (ดู `CLAUDE.md` §กฎเหล็ก)
> เจอปัญหา/ไอเดียใหม่ระหว่างทำงาน → เพิ่มที่นี่; ทำเสร็จ → ย้ายไป §3 พร้อมวันที่

### 🔥 รายการปัจจุบัน (ตรวจใหม่ 2026-10-11) — อ่านก่อน
- 🔴 **ลบ dev cheat เงินก่อนปล่อยจริง** — `ServerScriptService.DevCash_TEMP` + `StarterPlayerScripts.DevCashClient` + `Remotes.DevCashGrant` + `TextChatService.DevMoneyCommand` · `/money` = **+500B ให้ผู้เล่นทุกคนในเซิร์ฟเวอร์** · มี guard แล้ว (Studio / `DEV_IDS` / `CreatorId`) แต่**ยังใช้ได้ในเกมจริง** · ของที่ IsStudio-guard (ลบได้ทีหลัง): seed ห้องใน `DataService.Load`, `DbgLoad`, `giveTestCarpet`, `DebugCommands` · และตั้ง `Config.TeleportToPlotOnSpawn = true` คืน
- 🔴 **อัปเดต `place/HotelTree.rbxl` ใน repo** — ไฟล์ล่าสุด 2026-09-23 ตามหลังเพลสจริง (v3940) หลายรอบ ทั้งที่มีการแก้ instance เยอะ (Hotel Room, Hotel Material, โซน Item Core ฯลฯ) — ผู้ใช้ต้อง `File → Save to File As...`
- 🟡 **ยืนยันว่าห้องคราฟ 90 ตัวมีโมเดลครบในเพลส** — `syncCraftRooms` จะ warn `R4` ตัวที่หาไม่เจอ · ห้อง VIP 45 ตัวมาจากชุดนี้ (ถ้าขาด VIP/Premium ต้องเจรจา, Celebrity ใช้ห้องธรรมดาเกรด ≥S)
- 🟡 **log telemetry ลูกค้าพิมพ์ 2-3 บรรทัด/คน** (`[GuestWalk]`/`[GuestTelemetry]`) — เซิร์ฟเวอร์จริงลูกค้าหลายร้อยตัว console จะท่วม → ปิด/ย่อ ก่อนปล่อย
- 🟡 **L2 occupancy ต่ำสุด (26%)** — ไม่มีลิฟต์เลย (`GuestInRoomByTree` = .52/.26/.60/.58/.51) · ทางแก้ = ลิฟต์ L2 (~Y100) หรือดัน `GuestStayByTree[2]` · ⚠️ ค่าวัดก่อนระบบเดินรอบ 5-8 (ต.ค.) — ควรวัดใหม่
- 🟡 **ลูกค้ายังตกประปราย (ยอมรับไว้ก่อน)** — ลองแก้แล้วถอดออก 2 ทาง (fall guard / ราวกันตก — ดู §3 08-21) · ระบบเดินรอบ 5-8 เพิ่ม edge probe + ย้อนรอยเท้าแล้ว · **อย่าเสนอ fall guard / ราวกั้น ซ้ำโดยไม่มีข้อมูลใหม่**
- 🟢 **ล้าง dead code** — `walkDownReversed`, `waitMoveTo`, `insidePos`, `queueStandPos`, `queueByPlot` (GuestService) · `FACE_OVERRIDE` (ตารางว่าง) · branch `fallback="none"` · `Config.HarvestTreeShare` · ตัวแปร `resetCount`/`lastRealProg`
- 🟢 **คอมเมนต์ในโค้ดที่ไม่ตรงแล้ว** — `CraftController` หัวไฟล์ "ยัง Enabled=false" · `GuestAppearance` บอก celebrity `stdMinGrade=8` (จริง 7) · `RoomIconBuilder` อ้าง fallback "Standard Room" · `Config` `GuestBudgetPerDouble` คอมเมนต์ "+5" (ค่าจริง 6) · `placeUpgradeStand` คอมเมนต์ (89,-76) (จริง 78,-78) · MaterialService "15 ชนิด" (ตอนนี้ 9 zone)
- 🟢 **L5 Y184 GuestRamp** — pinch เฉพาะจุด (ลิฟต์ช่วยชั้นบนแล้ว ไม่ critical)
- 🟢 **จาก Design Review**: ระบบพนักงาน (staff), Rebirth/Prestige, Daily reward+Quest, Guest satisfaction/rating, Leaderboard+social visiting, Monetization (gamepass)
- 🟢 **ถ้าเปลี่ยนใจ:** ใส่ลิฟต์ L2 (~Y100) — ตอนนี้ตกลง "ปล่อยเดินอย่างเดียว"
- ⚠️ **เมฆดูด = ระบบตั้งใจ** (เผื่อต้นไม้ยักษ์ให้ปีนเก็บวัตถุดิบ เมฆ=อุปสรรค) — **ห้ามแนะนำให้เอาออก**
- ⚠️ **วัดผลระบบลูกค้าต้องเก็บหลายจุดเวลา** — in-room แกว่งแรงมาก · **ห้ามสรุป regression จากการวัดครั้งเดียว**
- 🔑 **วิธีวัด "ลูกค้าตก" ที่ถูกต้อง = `Humanoid.StateChanged` → `Freefall` แล้วยืนยัน `dy>15` หลัง 1.2 วิ** · **ห้ามนับทุก sample ที่ `dy>15`** (ตัวเลขก่อน 08-20 นับเกินจริง)
- ✅ ~~ห้อง VIP ไม่มี / Celebrity ไม่ spawn~~ — มีห้อง VIP 45 ตัวจากชุดคราฟ (10-02) + Celebrity เปลี่ยนเป็น `fallback="direct"` เข้าห้องธรรมดาเกรด ≥7 ได้
- ✅ ~~ทดสอบโบนัสจอบ/ขวาน end-to-end~~ — ผ่านแล้ว 08-23 (x3→x9 ผ่าน off-hand)
- ✅ ~~`ShopDefs.MaterialGroup` ผูกกับ `test1-4`~~ — อ่านจาก `MaterialDefs.group` แล้ว
- ⏩ ~~ขาออกกินเวลา ~29 วิ~~ — ระบบขาออกถูกเขียนใหม่ (ย้อนรอยเท้า) ต้องวัดใหม่ถ้าจะกลับมาดู

> ✅ **L4/L5 ชั้นบน "เข้าไม่ถึง" (ปัญหาเดิมด้านล่าง) = แก้ด้วยลิฟต์ NPC แล้ว** (Phase 2 + threshold -50) · ปีน navmesh ไม่ได้ ก็ใช้ลิฟต์แทน — ส่วนต้นไม้ด้านล่างเก็บไว้เป็น reference

### 📚 ประวัติส่วนต้นไม้/โรงแรม (reference — สถานะปัจจุบันดู §3 ตารางบนสุด) [เดิมอัปเดต 2026-08-01]

> ⚠️ **หัวข้อนี้เป็นบันทึกเก่า** — ปัจจุบัน (2026-08-20) **L1-L5 ทำงานครบแล้ว** ชั้นบนใช้ลิฟต์ · ค้างนิ่ง 0% · ตก 0 · `FACE_OVERRIDE` ถูกลบ (ใช้ `FACE_ROTATE`) · WalkSpeed 16 · ขาลงเริ่มจากหน้าประตู (ไม่ spawn บนกิ่งแล้ว)

**สถานะ ณ ตอนนั้น:**
- 🟢 **L1-L3 เสร็จสมบูรณ์** — เข้าถึง 100%, เดินลื่น (3-tier priority), ตก=0
- 🟡 **L4-L5 รออัปเดตโมเดล** — ต่อมาแก้ด้วยลิฟต์ NPC แทน (ไม่ต้อง GuestRamp)
- ✅ **GuestRamp L2/L3 = ไม่ต้องทำ** (3-tier priority พอ)

   | ต้นไม้ | pads | เดินถึง | สรุป |
   |---|---|---|---|
   | L1 | 6 | **6/6** ✅ | เสร็จ |
   | L2 | 15 | **15/15** ✅ | เสร็จ (pad3 facing แก้แล้ว) |
   | L3 | 33 | **33/33** ✅ | เสร็จ (pad6 facing แก้แล้ว) |
   | L4 | 42 | **33/42** 🟡 | 🔬 **โมเดลใหม่ 2026-08-07** (re-sync แล้ว) — เดิม 9/42 → **33/42** (ผู้ใช้แก้ชั้น 1-3 เข้าถึงครบ) · เหลือ**ชั้นบนสุด pad 34-42 (9 ห้อง)** ยังเข้าไม่ถึงจากพื้น (pad33→34 path สั้นได้ แต่ ground→34 ไม่ได้ = อาจ path ยาวเกินลิมิต หรือขาดทางขึ้นชั้นบน) |
   | L5 | 66 | **32/66** 🟡 | 🔬 **โมเดลใหม่ 2026-08-07** (re-sync แล้ว) — เดิม 8/66 → **32/66** (ผู้ใช้แก้ชั้น 1-2) · เหลือ**ชั้น 3-4 pad 34-66 + pad30 (34 ห้อง)** ยังเข้าไม่ถึง |

> 🔑 **ต้นตอ L4/L5 (ยืนยัน pad-to-pad 2026-08-07):** navmesh **เดินลงได้ แต่ปีนขึ้นไม่ได้** — pad ชั้นบน→pad ชั้นล่าง = path Success, แต่ pad ล่าง→บน = NoPath (ทางขึ้นระหว่างชั้นชัน >45°) · เหมือน L3 slot23 เป๊ะ · **ไม่ใช่ regression จากการหมุน/ยกฐาน** (relative geometry เท่าเดิม) · น่าจะเพราะ**โมเดลใหม่ที่ผู้ใช้อัปเดต ไม่มี GuestRamp ที่เคยวางให้ L4/L5** · แก้ = GuestRamp ที่ทางขึ้นแต่ละชั้น (chokepoint) หรือปรับสตริงส์ทางขึ้นในโมเดลให้ลาด <45°

> 🔬 **บันทึกการเทส 2026-08-07:** L3 = **33/33** ยืนยัน (probe เชื่อถือได้ + **การหมุน hotel (HotelFaceAngle) ไม่กระทบ reachability**) · วิธี probe: start = หน้าบันได `base + rotate((16,0,-87), HotelFaceAngle)` → path 4 ด้าน/pad · **ทางแก้ L4/L5 ชั้นบน = ปรับโมเดลให้ทางขึ้นลาด <45° (navmesh เชื่อมเอง) หรือ GuestRamp มือ/pad** (งานใหญ่)

**🔔 REMIND — อ่านลิสต์นี้ก่อนกลับมาทำส่วนต้นไม้/โรงแรมต่อ (ข้อเสนอแนะค้าง 2026-08-01):**
- ✅ **ลบบล็อก RESET แล้ว** (2026-08-02) — `_resetPlot_20260801c` ถูกลบออกจาก `DataService.Load` · โปรไฟล์ผู้เล่นเซฟโปรเกรสปกติ
- ✅ **แก้ Animation spam แล้ว** (2026-08-02) — ต้นตอ = `CreateHumanoidModelFromDescription` แถม `Animate` LocalScript มา (client รันแล้ว spam โหลด animation ของ bundle/emote ที่เกมไม่มีสิทธิ์ เช่น `1239927101`) · แก้ใน `makeGuestModel` = ลบ Animate script ทิ้งหลังสร้างโมเดล (NPC ใช้ server-side Animator อยู่แล้ว)
- ✅ **pipeline safety timeout แล้ว** (2026-08-07) — `spawnGuest.body()` ใส่ **retry loop**: รอห้องหน้าห้องเกิน `Config.GuestPipelineWaitMax`=90วิ (คนเก่าค้างผิดปกติ) → ปล่อยจอง + **re-queue กลับเข้าคิวเช็คอิน** (ลูกค้าไม่หายไป, ไม่บล็อก cap ถาวร) · const `PIPELINE_WAIT_MAX` ใน GuestService · เทส: path ปกติ (assign→เดินขึ้น→เข้าห้อง→checkout→คิวหมุน) ทำงานครบ, pathfinding ไป pad = Success แม้ hotel หมุน (faceAngle)
- 🟡 **ทิศประตูถาวร (pathfinding-facing):** ตอนนี้ใช้ `FACE_OVERRIDE` ราย pad มือ — ทางแก้ถาวร = probe path 4 ด้าน/pad จากพื้น → ด้านที่ path ถึง (สั้นสุด) = ทิศประตู (convention: FaceAngle = ทิศประตู `dir(sin a,-cos a)`) · **🕐 รอหลังแก้ reachability ก่อน** (2026-08-07 — pad ที่เข้าไม่ถึง probe ทิศไม่ได้; ทำ facing ก่อนช่วยแค่ pad ที่ถึงแล้ว) · ⚠️ navmesh พร้อม ~10s หลัง build → ต้องทำ **deferred** (ไม่ใช่ sync ใน buildTreeAndPads) + re-gen EdgeStrips ตามทิศใหม่
- 🟡 **reposition แท่นสุ่ม/โต๊ะคราฟตอนอัปต้น** — วางอิง footprint L1 ไม่ขยับ → L4/L5 อาจทับต้น (hook แบบ `RepositionReceptionist`)
- 🟢 **ตอน L4-L5 โมเดลมา:** re-sync template → EdgeStrips มาเอง (auto) → GuestRamp มือเฉพาะชั้นบนถ้า navmesh ปีนไม่ถึง → เทส reachability + เติม `FACE_OVERRIDE` ราย pad ถ้าเพี้ยน

**📎 บทเรียน/reference (เก็บไว้ — จากรอบ 2026-07):**

   - ✅ **ตก/ทะลุลำต้น (feedback 2026-07-23) แก้แล้วสำหรับ L1/L2:** EdgeCost strips (gen runtime ผ่าน `makeEdgeStrips`, 4/pad) → ตก 0 · ลำต้น/ใบไม้ CollisionGroup `TreeSolid` ไม่ชนลูกค้า → เดินลื่น ไม่ติด (ภาพยังเห็นลำตัวซ้อนลำต้นบ้าง = geometry บันไดวนชิด แต่ไม่กระทบการเดินแล้ว)
   - 🔑 **บทเรียนใหญ่:** "L3=8/33" เดิมส่วนใหญ่เป็น artifact ของ `Railing=math.huge` (บล็อกแข็ง) ไม่ใช่แค่ขาด ramp
     พอเปลี่ยนเป็น cost 800 (มีขอบเขต) L3 พุ่ง 8→30/33, L2 3→15/15 ทันที **โดยไม่แตะโมเดลเลย**
   - **GuestRamp — 🅿️ ผู้ใช้ตัดสินใจ "ปล่อยไว้" (2026-07-26)** เพราะห้องเข้าถึงครบอยู่แล้ว การแตะราว 7-10% เป็น cosmetic · **วินิจฉัยไว้เผื่อกลับมาทำ:**
     - L2: ห้องบนทั้ง 6 (4,5,6,13,14,15) กระโดดข้ามราว**จุดเดียวกัน** = rel(1,38,-31) — บล็อกราว 1 อันคั่นกลางบันได 2 ท่อนระดับเดียวกัน (y31) · ห้องอื่น 0 ราว
     - ✅ **ยืนยันทางแก้:** ทำบล็อกราวจุดนั้น CanCollide=false → ข้ามราว 12→0, reachable ยัง 6/6 (บันไดตันข้างล่าง ไม่ตก) แต่**ราวจุดนั้นทะลุได้ทั้งลูกค้า/ผู้เล่น** (ราวตกแต่ง)
     - ❌ GuestRamp แผ่นล่องหนวางแบบ MCP (มองไม่เห็น geometry) **ไม่ converge** — เป็น "hump" ขึ้น-ลงเหนือราว ต้องวางทางลาดเอียงพอดี = **ต้องทำใน Studio ด้วยตา** หรือใช้วิธี CanCollide=false (auto-detect ได้)
     - L3: **โมเดลอัปเดต 2026-07-26 → แก้ครบ reachability 33/33** ✅ (เดิม 30/33 · อัปโมเดล→32/33 · +GuestRamp slot23→33/33)
     - `slot23` เข้าไม่ถึงเพราะ pad ถูกยกสูง 163.4 (เพื่อน slot22=155, slot24=154) — navmesh ปีนขึ้น step 8-10 ไม่ได้ (เดินลงได้: slot23→slot22 Success, ขึ้นไม่ได้: slot22→slot23 NoPath)
     - **ทางเข้าจริง = ผ่าน "กิ่ง8"** (branch เดินได้ slope 11°, ground→กิ่ง8 Success) ขาดแค่ step สุดท้าย กิ่ง8(157.9)→slot23(163.4)
     - **แก้ด้วย GuestRamp** (Part invisible CanCollide=true, slope 13°, ยาว 16.4) คร่อมกิ่ง8→slot23 · วางในโมเดล master `workspace["Hotel Tree Level 3"]` + re-sync เข้า template · ชื่อ **"GuestRamp" เป๊ะ** → `classifyGuestPath` ข้าม = เดินได้ (ไม่ใส่ modifier)
     - 🔑 บทเรียน: วาง ramp ต้อง **raycast หาผิวจริง** (worldHalf/AABB ของกิ่งเอียงหนาให้ผิวผิด — top AABB 165.5 แต่ผิวเดินจริง 158-160) · clone transform template→runtime **ไม่ใช่ translation ล้วน** (pad หมุน 90°, กิ่งอยู่คนละด้าน) → สร้าง ramp จาก geometry สดในพิกัด workspace ไม่ใช่ copy พิกัด runtime
   - L5 (26 ห้องชั้นบน y166+) — ยังไม่ได้วินิจฉัยละเอียด (วิธีเดียวกัน: หา branch/surface ที่ใกล้ที่สุดแล้ว GuestRamp)
   - **EdgeCost strips ทำเป็น runtime แล้ว** (`makeEdgeStrips` ใน `buildTreeAndPads`, gen เฉพาะระดับที่ template ไม่มี baked = L1/L2) — L3-L5 ยังใช้ baked เดิม
   - ℹ️ **"เดินๆ หยุดๆ" ตอนแรก = รอคิว/รอห้องว่างที่ฐาน** (by-design); แต่ "หยุดก่อนเข้าห้อง" ตัวจริง = `walkToPadFront` ติดตอน final approach → **แก้แล้ว** (arriveDist + งบเวลา + teleport) 57%→29%
   - ✅ **ตกหลัง checkout แก้แล้ว** (feedback รอบ 5): ขาลงเป็น `walkDownReversed` (ย้อน path ขาขึ้น = ใช้บันไดเดียวกัน กัน AgentCanJump เลือกกระโดดตกตรง) + AutoJump off + WalkSpeed 11 → **L1/L2 real fall = 0** · ยืนนิ่ง 29% ที่เหลือ = จังหวะก่อน fade เข้าห้อง (ปกติ)
   - ❌ **EdgeCost strips ตามขอบบันได/กิ่ง = ลองแล้วไม่เวิร์ก (2026-07-26)** อย่าทำซ้ำ! ต้นไม้นี้เป็น**บล็อกแบนแยกกันมีช่องว่าง ลูกค้าก้าว/กระโดดข้ามบล็อก** → strip ที่ขอบบล็อก = ขวางจุดก้าวข้าม → **ตก 0→6, หยุด 3%→21%** (drop-detection ก็ไม่ช่วย เพราะบล็อกห่างกัน มองทุกขอบเป็น "ที่ตก") · revert แล้ว เหลือ EdgeCost เฉพาะรอบ pad · **แก้ตก/ราวที่เหลือ = GuestRamp เท่านั้น** (ให้มีทางเดินตรง ไม่ต้องอ้อม)
   - ✅ **ขาลง = pathfinding** (ไม่ใช่ breadcrumb แล้ว): navmesh พาลงบันไดเดิมโดยธรรมชาติ = เส้นเดียวกับขาขึ้น แต่ปลอดภัยกว่า (retrace ตรงจุดถูกถอดออก)
   - **จูน `GuestPipelineLeadByTree`** `{12,16,20,26,34}` วิ — จูนจาก L1; เมื่อ reachability ดีขึ้นแล้ว (teleport น้อยลง) ค่าจริงจะแม่นขึ้น เล่นจริงแล้วปรับ
   - ✅ **พนักงานต้อนรับ = หมุนตาม `HotelFaceAngle` แล้ว** (2026-08-07) — `receptionAnchorPos` ใช้ local offset `RECEP_RIGHT=45` (ขวา +X) / `RECEP_FRONT=-100` (หน้า -Z) หมุนตาม faceAngle + raycast หาพื้น → อยู่ตีนบันไดจริงทุกทิศ (เทส L5: อยู่ตีนบันได มีคิวต่อ) · **พลิกฝั่งได้ที่ `RECEP_RIGHT` (→ -45)**
   - ✅ **จุดเกิดลูกค้า = หมุนตาม faceAngle แล้ว** (2026-08-07) — `guestSpawnPos` local `SPAWN_ALIGN=16` (ตรงหน้าบันได) / `SPAWN_EDGE=240` (สุดขอบ plot 500→ขอบ 250) หมุนตาม HotelFaceAngle → ลูกค้าเกิดหน้าบันได สุดขอบ plot แล้วเดินเข้า (เทส L5: เกิด 241 จาก base ✅) · พนักงานหันทิศเดียวกับ plot แล้วด้วย
   - ✅ **จุดฐานลูกค้าหมุน+scale ครบทุกจุด** (2026-08-07) — refactor เป็น helper `groundAtLocal(plot, lx, lz)` (raycast หาพื้นจาก local offset หมุนตาม faceAngle) + `stairFootLocal(plot)` (หา "ตีนบันได" จริงต่อ tree, cache weak keyed by Tree → scale ตามระดับ):
     - **reception** = ตีนบันได + (ขวา 29, หน้า 7) · **stair-front** = ตีนบันได + หน้า 20 studs · **ทั้งคู่ scale ตามระดับ** (เทส L2 ตีนบันได (-6,-74) vs L5 (16,-93) ปรับตามจริง ✅)
     - **spawn** = คงที่ขอบ plot (local 16,-240) ❗ไม่ scale (ตามที่ผู้ใช้สั่ง) · **exit หลัง checkout = จุด spawn เดียวกัน** (`guestSpawnPos`) = ทางเข้า-ออกจุดเดียว
     - **queue** = ต่อ "ด้านหน้า" พนักงาน (ทิศ `frontDir` = HotelFaceAngle) เว้น 4/คน (เทส dot 0.98 หน้าพนักงาน ✅)
     - **ทิศพนักงาน** = HotelFaceAngle · เทส flow L5+L2 ถึงห้องครบ
   - ✅ **ลบ dead code:** `scanClearGround`, `getEntrancePos`, `cachedEntrancePos` (ไม่ใช้แล้ว)
   - ✅ **breadcrumb เดินกลับทางเดิม** ทำแล้ว (บันทึก trail ตอนขึ้น → ย้อนตอน checkout) — ขาลงอยู่บนผิวถูกเหมือนขาขึ้น (0 ราวใน L1/L4)

### ✅ เสร็จแล้ว (robustness/perf รอบ 2026-07-26)
2. **cache `Reputation.ComputeFromPlot`** — ✅ **ทำแล้ว 2026-07-26**
   - `Reputation` module ใส่ `repCache` (weak-key table keyed by plot) + `Reputation.Invalidate(plot)`
   - `ComputeFromPlot` คืน cache ถ้ามี · recompute เฉพาะหลัง `Invalidate`
   - `Invalidate` ถูกเรียกที่: `RequestPlaceRoom` (วาง), `RequestUpgrade` (อัป tier), `RequestSell` (ขาย), `rebuildTreeForLevel` (อัปต้น/assign/release) — ครอบทุกจุดที่ rep เปลี่ยน
   - ทดสอบยืนยัน (Play): compute→cache→เปลี่ยน TreeLevel ไม่ invalidate = คืนค่าเดิม · หลัง Invalidate = recompute ถูก (TreeRep L5=1200)
   - **decoration ในอนาคต:** จุดฉีดยังเป็น `ComputeFromPlot` จุดเดียว — เพิ่มแค่ `Reputation.Invalidate(plot)` ที่จุดวาง/ถอด decoration
2b. **pcall ใน Main** — ✅ helper `safe(label, fn, ...)` ห่อ `AssignPlot`+ทุก `OnPlayerReady` (join) และ `OnPlayerLeaving`+`ReleasePlot` (leave); `DataService.Release` ไม่ห่อ (ต้องรัน+ให้ error ชัด) — service ตัวเดียวพังไม่ตัดตัวถัดไป
2c. **ToolService event-driven** — ✅ ลูป poll 0.5s → **5s (ตาข่ายนิรภัย)** + เรียก `ToolService.Refresh(player)` เมื่อคลังเปลี่ยนจริง: `CraftService` (craft/recycle/discard), `MaterialService` (collect), `PlotService` (TryBuyRoll/RequestPlaceRoom/RequestUnlockSlot) · Craft/Material/Plot require ToolService (ToolService require แค่ DataService — ไม่ circular)
2d. **โมเดลแท่นสุ่ม/โต๊ะคราฟ** — ✅ **ใช้โมเดลจริงแล้ว (2026-07-26)** เดิมเป็น Part placeholder (นีออน/ไม้)
   - ผู้ใช้สร้างโมเดล `แท่นสุ่มห้อง` + `โต้ะคราฟของ` ใน workspace → `PlotService.Init` ย้ายเข้า `ServerStorage` เป็น template → `placeInteractable()` clone ต่อ plot ใน `createPlot`
   - **คง Part `Pedestal`/`CraftStation` เป็น anchor ล่องหน** (Transparency=1 CanCollide=false) ถือ prompt/billboard → **handler `onTriggered` (เช็ค `part.Name=="Pedestal"` + `part.Parent==plot`) + `teleportToPedestal` ไม่ต้องแก้เลย**
   - anchor อยู่ที่ **ผิวหน้า -Z ของโมเดล** (spawn teleport `ped.Position-8Z` ไม่ฝังในโมเดล) · โมเดลใหญ่ → เยื้อง **แท่นสุ่มซ้าย (dX-65) โต๊ะคราฟขวา (dX+65)** กันชนกัน/ชนต้น · วางบนพื้น y=0 คงการหมุนเดิม · ทดสอบ: template ย้ายแล้ว, clone ครบ, reachability 6/6 (ไม่บล็อกลูกค้า), player ไม่ฝังโมเดล
   - 🟡 **ค้าง:** โมเดลวางอิง footprint L1 ตอน createPlot ไม่ reposition ตอนอัปต้น → **L4/L5 (footprint ใหญ่) โมเดลจะทับต้น** (ปัญหาเดิมของ placeholder แต่เด่นขึ้นเพราะโมเดลใหญ่) — แก้ = hook reposition ใน `UpgradeTree` แบบเดียวกับ `RepositionReceptionist`
   - 🔧 **re-sync:** ถ้าผู้ใช้แก้โมเดลใน workspace ใหม่ → โค้ดย้ายเข้า ServerStorage ตอน Init เอง (edit-mode workspace เก็บ master ไว้ เพราะ Play/server ทำงานบน copy)

### 🟢 ต่อยอด / ฟีเจอร์ใหม่
3. **ระบบ Decoration (ตกแต่งโรงแรม)** — hook เว้นไว้แล้ว
   - จุดฉีด = `Reputation.ComputeFromPlot` จุดเดียว
   - ต้องออกแบบ: วางของตกแต่งยังไง / เก็บใน profile ยังไง / contribute rep เท่าไร

3b. **🎲 อนิเมชันสุ่มห้องแบบ 3D บนแท่นสุ่ม** — ⏩ **ทำแล้วในรูปแบบอื่น:** แท่น `จุดสุ่มห้อง` สุ่ม 4 ห้องโชว์บน `แท่นแสดงห้อง 1-4` (`DoRoll4`, อนิเมชัน ~3.7 วิ) · `RollUI`/`RollController` ถูกลบแล้ว — ข้อความข้างล่างเป็นบันทึกเก่า
   - ตอนนี้: อนิเมชัน gacha อยู่ใน **UI ViewportFrame** (`RollController.playRollAnim` — หมุนสุ่มสี/ชื่อ→เผยผล+pop+glow ตามความหายาก) ✅ ทำแล้ว
   - เป้า: ย้ายการ "หมุน+เผยผล" ไป **โมเดลห้อง 3D จริงลอยบนแท่น** (clone จาก `RoomModels` หมุน/สลับ→ค้างที่ผลจริง + Highlight/พาร์ทิเคิล/เสียง)
   - ทำ **ฝั่ง client (local)** — สุ่มส่วนตัว ไม่ replicate · ไม่ต้องแตะ server (ใช้ `RollResult` เดิม เผยตอนจบ) · UI ปุ่มซื้อ/สุ่มใหม่เก็บไว้ได้
   - **ต้องมีตอนโมเดลใหม่มา:** part/attachment ชื่อ `DisplaySpot` บนแท่น (บอกตำแหน่งโมเดลลอย) — ถ้าไม่มี คำนวณจากยอดแท่นอัตโนมัติ
   - เก็บ UI ViewportFrame ปัจจุบันเป็น fallback
   - 🔴 **โมเดล "แท่นสุ่มห้อง" หายไปจาก place แล้ว** (2026-08-02, ทั้ง Edit) → ตอนนี้ใช้ fallback นีออนทรงกระบอก · **เพิ่มโมเดลแท่นสุ่มใหม่ชื่อ `แท่นสุ่มห้อง` ไว้ที่ workspace (child ตรงของ workspace)** แล้ว `PlotService.Init` จะหยิบไปวาง+หมุนหันเข้ากลางอัตโนมัติ (โต๊ะคราฟ `โต้ะคราฟของ` ยังอยู่ ทำงานปกติ)

### ⚙️ จูนบาลานซ์ (ปรับได้อิสระ เล่นจริงแล้วค่อยปรับ)
4. **ค่าเมฆ** — `Cloud*` (ความสูง `CloudHeightMin/Max` = 800-1100, `CloudCount` 128, `CloudSpeed`, `CloudArea*`, สี/ขนาดในโค้ด)
5. **ตัวเลข gating อัปเกรดต้นไม้** — `TreeUpgradeRepReq {L2=80,L3=400,L4=1200,L5=3000}` + `TreeUpgradeCosts`
   - ค่าปัจจุบันบังคับให้ต้องมีห้องจริงก่อนอัป (ทุกเกณฑ์ > TreeBonus ระดับก่อนหน้า) — ถ้าเล่นจริงแล้วรู้สึกตึง/หลวมไปปรับได้
   - 💰 **ข้อสังเกต:** ปลดล็อกช่อง L5 (slot 43-66) ต้นทุนรวม >1,000B แต่ `StartingCash` 100B (ปรับ 2026-08-07) ⇒ ผู้เล่นปกติต้องเก็บเงินจากลูกค้าอีกมหาศาล (ตั้งใจ?) — เจอตอนทดสอบต้องใช้ template แทน
6. **`TreeBonus`** — `{0,60,200,500,1200}` ถ้าอยากให้ "สร้างห้อง" เด่นกว่า "อัปต้นไม้" ยิ่งขึ้น ลองลดลง (แต่ระวังกระทบเกณฑ์ gating ข้อ 5)

---

## 5) รายละเอียด MCP / Config ที่เกี่ยวข้อง

> ดูฉบับเต็มใน `CLAUDE.md` — สรุปย่อจุดสำคัญที่ต้องรู้เวลาทำงานต่อ

### MCP quirks ที่ต้องระวัง
- `execute_luau` ค้างเมื่อ return ยาว → กู้ด้วย `get_studio_state`, ใช้ `script_read/grep/multi_edit` สำรอง
- `execute_luau` แยก module-state จากเกมจริง → `DataService.Get` คืน nil, state ว่าง; อ่าน workspace/attributes ได้
  - ⇒ เทสต์ระบบห้อง/ลูกค้าให้ **ตั้ง attribute `Grade`/`Tier` บน SlotPad ตรงๆ** — ได้ผลจริงทั้ง Reputation และ GuestService
- Server context: `Players.LocalPlayer` = nil → ใช้ `Players:GetPlayers()[1]`
- **ProximityPrompt กดผ่าน `user_keyboard_input` ได้จริง** (ยืนยัน 2026-07-23 — ดู §8) ไม่ต้องพึ่ง PROFILE_TEMPLATE แล้ว
- console `StudioAccessToApisNotAllowed` / `ProfileStore unavailable` = ปกติ ไม่ใช่ error
- **`task.wait()` ยาวเกิน ~60 วิ ใน execute_luau = timeout** → แบ่งหลายคอลล์;
  ส่ง state ข้ามคอลล์ด้วย attribute บน instance (VM แยกกันทุกครั้ง)
- **วัด FPS ฝั่ง client ผ่าน MCP ไม่ได้** — Studio throttle 15.0 เป๊ะตอนหน้าต่างไม่ focus
  (ยืนยันแล้ว: เอาเมฆ 1,152 parts + NPC ออกหมดก็ยัง 15.0) → ใช้ `RunService.Heartbeat` ฝั่ง server แทน

### กฎก่อนจบงาน
- revert `PROFILE_TEMPLATE` → `TreeLevel=1, UnlockedSlots=Config.StartingSlots` + ยืนยันด้วย `script_grep`
- หยุด Play ก่อนแก้ไฟล์
- เตือน Ctrl+S
- `Config.StartingCash = IsStudio and 100B or 1000` ห้ามแก้เอง (แยกค่า 2026-09-20)

### ไฟล์ที่แก้/เพิ่ม — รอบล่าสุด 2026-07-22 (ต้อง save)
- `Config` — เพิ่ม `ReputationRefScale`, `ReputationSpawnPerDouble`, `ReputationCapBase`,
  `ReputationCapPerDouble`, `ReputationAffinityDoublings`, `GuestPipelineLeadByTree`,
  `GuestPipelineLead`, `GuestPipelineWaitMax` · **ลบ** `ReputationSpawnScale`, `ReputationCapPerRep`
- `Reputation` — เพิ่ม `Doublings()` + `AffinityMult()`, เขียน `SpawnMult`/`GuestCap` ใหม่เป็น log2
- `GuestService` — require `Config` เพิ่ม, ฟังก์ชัน `pipelineLead(plot)`, free/soon pool ใน reception,
  wait loop หน้าห้อง, เอา `cleanupActive()` หลัง `enterRoom` ออก, cap นับที่ `activeByPlot` ที่เดียว
- `GuestDefs` — ลบ `GuestDefs.Roll()`, มาร์ค `weight` ว่าไม่ใช้แล้ว

### ไฟล์ที่แก้/เพิ่ม — รอบก่อนหน้า (ต้อง save เช่นกัน ถ้ายังไม่เคย)
- **ใหม่:** `Reputation` (module), `CloudService` (service)
- **แก้:** `Config` (PlotSpacing 540, Reputation*, Cloud*), `GuestDefs` (minReputation/repAffinity), `GuestService` (spawn loop ใหม่ + ResetPlot + sync rep + tag OwnerPlotIdx/GuestType), `PlotService` (เรียก ResetPlot + require GuestService + ลบ QueueBB), `HUDController` (rep label), `Main` (require+Init CloudService), `DataService` (revert)
- **UI:** `HUD.ReputationPanel` (ใหม่), `HUD.QueuePanel` (ย้ายซ้าย), ลบ `Remotes.SyncSlotQueue`
- **Template:** `ServerStorage.PlotModels.Hotel Tree Level 4/5` (+GuestRamp ทางลาดล่องหน)

### สูตร Reputation (อ้างอิงเร็ว)
```
RoomRep(grade, tier) = 2 * grade^2 * (1 + (tier-1)*0.5)   -- TierFactor 0.5 (แก้ 07-23)
TreeRep = {L1:0, L2:60, L3:200, L4:500, L5:1200}
Reputation = Σ RoomRep(ห้องที่มี) + TreeRep(เลเวลต้น)

-- สเกลผลของ rep = log2 (rebalance 2026-07-22, ยืดเส้นโค้ง 2026-07-23)
Doublings(rep)     = log2(1 + rep/100)
SpawnMult(rep)     = min(1 + Doublings * 0.22, 4.0)          -- เพดานคุมตัวคูณตรงๆ (แก้ 07-23)
GuestBudget(rep, rooms, lv) = min(repCeil, rooms * 0.85 / InRoomFraction(lv))  -- repCeil = min(6 + floor(Doublings*6), 60) · แทน GuestCap (ลบแล้ว 09-18)
AffinityMult(rep,a)= 1 + (a-1) * clamp(Doublings/10, 0, 1)   -- 10 ขั้น (แก้ 07-23)
effectiveInterval  = baseInterval / (SpawnMult(rep) * AffinityMult(rep, repAffinity))
guest ปลดล็อกเมื่อ rep >= minReputation
```
ตัวอย่างที่ทดสอบ: 3 ห้อง (เกรด 8,1,1) = rep 132; ต้น L5 ว่าง = rep 1200;
2 ห้อง (เกรด 2,4) + ต้น L2 = rep 100 เป๊ะ (ยืนยัน 2026-07-23)

**หมุดอ้างอิงเวลาจูน (หลังตัด SSS 2026-10-01): โรงแรมเต็มสูบ = 66 ห้อง SS (เกรด 8) tier10 + ต้น L5**
`RoomRep(8,10)=2×64×5.5=704 × 66 + 1200 = rep 47,664 ≈ 8.9 ขั้น` (เดิม SSS tier9 = 54,660)

ตารางเส้นโค้ง (วัด 2026-07-23 — ⚠️ คอลัมน์ cap/ชนิด และ NPC/แปลง เป็นระบบเก่าก่อน GuestBudget):

| rep | ขั้น | spawnMult | cap/ชนิด | affinity (premium 1.8) | NPC/แปลง |
|---|---|---|---|---|---|
| 0 | 0.00 | 1.00 | 4 | 1.00 | 12 |
| 300 | 2.00 | 1.44 | 5 | 1.16 | 15 |
| 1,500 | 4.00 | 1.88 | 7 | 1.32 | 21 |
| 6,300 | 6.00 | 2.32 | 9 | 1.48 | 27 |
| 25,500 | 8.00 | 2.76 | 10 | 1.64 | 30 |
| **54,660** ← เต็มสูบ | 9.10 | 2.90 | 11 | 1.73 | 33 |
| 102,300 | 10.00 | 3.20 | 12 | 1.80 | 36 |

⇒ ทั้ง 3 effect **ยังโตอยู่ตอนโรงแรมเต็ม** (เดิม affinity ตันที่ 19% ของเกม, cap ตันที่ 77%)

### กลไก pipeline จองห้อง (P1) — อ้างอิงเร็ว
```
reception หาห้องให้หัวคิว → แยก 2 pool
  free = ห้องว่างจริง (ไม่มีคนใน guestsByPlot + ไม่ถูก reserved)
  soon = ห้องที่คนในห้องเหลือ (checkoutAt - now) <= pipelineLead(plot)
เลือกจาก free ก่อนเสมอ ถ้าไม่มีค่อยใช้ soon
→ จอง reservedByPlot ทันที แล้วเดินขึ้นไปหน้าห้อง
→ ถ้าถึงแล้วคนเก่ายังไม่ออก: ยืนรอป้าย "🚪 รอห้องว่าง" จนกว่า guestsByPlot[slot] จะว่าง
   (ห้ามเขียน guestsByPlot ทับ — checkout ของคนเก่าจะลบ entry ของคนใหม่)
→ timeout GuestPipelineWaitMax (90s) = คืนการจอง + กลับเข้าคิวเช็คอิน กันห้องล็อกค้าง
```
ผลวัดจริง (6 ห้อง SSS t9, rep 2,916, สุ่ม 8 ครั้ง × 5 วิ หลัง warm-up ~2 นาที):
utilization **40% → 71%** (4.25/6 ห้อง), throughput ~2 → **~4.2 checkout/นาที**,
NPC ต่อแปลง 23.6/24 (คุมโดย cap), ห้องซ้อน 0, คนยืนรอเสียเปล่า 0.0

⚠️ **หมายเหตุการวัด:** ต้อง warm-up อย่างน้อย ~2 นาทีก่อนเก็บตัวเลข
(วัดตอน 40 วิแรกได้ 19% เพราะระบบยังไม่เข้าสู่สภาวะคงตัว — เกือบสรุปผิดมาแล้ว)

---

## 6) checklist เริ่มงานครั้งถัดไป

- [ ] `list_roblox_studios` + `set_active_studio` (id เปลี่ยนทุกเครื่อง/ทุก session)
- [ ] **ถ้าเป็นเครื่องใหม่: รันตารางตรวจใน §0 ให้ครบก่อน**
- [ ] `get_studio_state` เช็ค MCP + reconnect ถ้าจำเป็น
- [ ] ยืนยัน DataService = `TreeLevel=1` (เผื่อรอบก่อนลืม revert)
- [ ] ถ้าผู้ใช้อัปเดตโมเดลต้นไม้ → re-sync template + ใส่ modifier/EdgeCost/GuestRamp ใหม่
- [ ] ทำงานทีละส่วน, เช็ค compile ทุกครั้ง, revert ค่าทดสอบ, เตือน Ctrl+S
- [ ] **จบงานทุกครั้ง: สรุป §4 (TODO) ให้ผู้ใช้ พร้อมอัปเดตไฟล์นี้ให้ตรงกับความจริง**

---

## 7) ☁️ เมฆ — ยกขึ้นสูง 800-1100 แล้ว (✅ 2026-07-23)

- เปลี่ยน `Config.CloudHeight` (เดี่ยว) → `CloudHeightMin = 800` / `CloudHeightMax = 1100`
- `CloudService` มี helper `randomCloudY()` = `math.random(Min, Max)` ใช้ทั้งตอนสร้างและตอนวนกลับขอบซ้าย
  ⇒ **แต่ละก้อนสุ่มความสูงต่างกัน** (ดูเป็นชั้นเมฆธรรมชาติ ไม่แบนเรียบ) และสุ่มใหม่ทุกครั้งที่วนกลับ
- ทดสอบจริง: เมฆ 128 ก้อนกระจาย y 801-1099 (เฉลี่ย 952); ผู้เล่นยืนพื้น 20 วิ **ไม่ถูกดูดเลย** FallEvents ไม่ขยับ
- กลไกดูดยังอยู่ในโค้ดครบ แต่เมฆสูง 800+ (ต้น L5 สูงสุด 430) ⇒ ผู้เล่นปกติเข้าไม่ถึงระดับเมฆ กลไกจึงแทบไม่ทำงาน = เมฆเป็นฉากหลัง (ตามต้องการ)
- 🔑 กติกาเลข (ถ้าจะปรับความสูงในอนาคต): จะไม่ดูดคนที่ระดับ Y ใดๆ ต้อง `CloudHeightMin − CloudRadiusY > Y_ผู้เล่น`

### บั๊กย่อยที่ยังค้าง (ไม่กระทบตอนนี้เพราะเมฆสูงแล้ว — แก้ถ้าจะเอาเมฆลงมาดูดจริง)
- ตอนเมฆวนกลับขอบซ้าย `cloud.center` กระโดด x ทันที ถ้ามีผู้เล่นถูกดูดอยู่ตอนนั้นจะถูกลากข้ามแผนที่ — ควรปล่อยผู้เล่นก่อนวน

---

## 8) MCP quirk เพิ่มเติม (พบ 2026-07-23)

- **ตอน Play mode viewport โฟกัส Client** ⇒ `script_read` / `search_game_tree` มองไม่เห็น `ServerScriptService`
  (คืนค่าว่าง เหมือนไม่มีสคริปต์) → **ต้องหยุด Play ก่อนอ่าน/แก้สคริปต์ฝั่ง server**
- **ยิง remote แทนผู้เล่นได้จริง** ด้วย `execute_luau datamodel_type="Client"` + `Remote:FireServer(...)`
  และดักผลด้วย `OnClientEvent` ในคอลล์เดียวกัน — เป็นวิธีเทสต์ gameplay ที่เชื่อถือได้ที่สุด (ดีกว่า ProximityPrompt simulation)
- **`character_navigation` ใช้ได้จริงและแม่น** — สั่งเดินไป `instance_path` แล้ววัดระยะยืนยันได้
- 🔥 **`user_keyboard_input` กด ProximityPrompt ได้จริง** (ยืนยัน 2026-07-23 — แก้ความเชื่อเดิมใน `CLAUDE.md` ข้อ 4
  ที่ว่า prompt simulation ไม่เสถียร: นั่นคือ `InputHoldBegin`/`PromptShown` ที่ใช้ไม่ได้ ส่วน keyboard จริงใช้ได้)
  สูตรที่ใช้ได้: `character_navigation` เข้าไปในระยะ `MaxActivationDistance` → `keyDown` → `wait` > `HoldDuration` → `keyUp`
  ```
  actions=[{keyDown F}, {wait 1200ms}, {keyUp F}, {wait 1500ms}]
  ```
  ⇒ **ไม่ต้องตั้ง `PROFILE_TEMPLATE` ชั่วคราวเพื่อเทสต์อัปเกรดต้นไม้อีกแล้ว**
- **ปิดฤทธิ์เมฆชั่วคราว** (ไม่จำเป็นแล้วเพราะเมฆสูง 800+ แต่เก็บไว้เผื่อ): `for _,c in ipairs(workspace.Clouds:GetChildren()) do c.Parent=nil end`
  → `capturePlayer` เช็ค `cloud.model.Parent == nil` แล้ว break ทันที (runtime อย่างเดียว หยุด Play ก็คืนสภาพ)
- `Lighting.Technology` อ่านผ่าน `execute_luau` ไม่ได้ (lacking capability RobloxScript)
- **เรียก `PlotService.AssignPlot` จาก VM แยกไม่ได้** — `plotsFolder` เป็น upvalue ที่ตั้งใน `Init()` เท่านั้น
  (จะเรียก `Init()` ก็ไม่ได้ เพราะมันทำลาย+สร้าง `workspace.Plots` ใหม่ทั้งหมด ทับของเกมที่รันอยู่)
  ⇒ เส้นทาง join→leave→join ทดสอบผ่าน MCP ไม่ได้ ต้องใช้ Studio Test tab "Start Server + 2 Players"

---

## 9) 🎨 ทางเลือกแทน "ไฟ" ในการบอกระดับห้อง (ตอบคำถามผู้ใช้ 2026-07-23)

> ⏩ **อัปเดต 2026-10:** PointLight ถูกตัดไปแล้ว (07-23) และ `AuraRing` ย้ายไปสร้างฝั่ง client ใน `StarterPlayerScripts.RoomGradeFxController` (M8 s6) — ข้อความข้างล่างเป็นบันทึกการวิเคราะห์เดิม

ตอนนั้นตัวบอกเกรดคือ `AuraRing` ใน `PlotService.buildRoomVisual`:
วงแหวน Neon สี `def.color` + **PointLight** (`Brightness = 0.5 + rank×0.35`, `Range = 8 + rank×1.6`) + tween pulse
+ ParticleEmitter ถ้า rank ≥ 5 — ตัว PointLight คือส่วนที่แพงที่สุดและมีมากที่สุด

> 🔑 **จุดสำคัญ: `AuraRing` เป็น `Material = Neon` อยู่แล้ว — Neon เรืองแสงในตัวเองโดยไม่ต้องมี Light**
> ⇒ **ลบ PointLight ออกอย่างเดียว วงแหวนยังสว่าง/ยังเห็นสีเกรดครบ** ตัดไฟไปได้ทันที 528 ดวง (ครึ่งหนึ่งของทั้งหมด)
> ที่เหลืออีก ~528 เป็นโคมไฟที่ฝังอยู่ในโมเดลห้องเอง (0-2 ดวง/แบบ) = งานออกแบบของผู้ใช้ ไม่ใช่ตัวบอกเกรด

ทางเลือกเรียงตามความคุ้ม (ต้นทุน 0 = ไม่เพิ่ม part/ไฟเลย):

| วิธี | ต้นทุน | อ่านออกง่าย | หมายเหตุ |
|---|---|---|---|
| **สีวงแหวน Neon (คงเดิม แค่ตัด PointLight)** | 0 | ★★★★ | ทำน้อยสุด ได้ผลมากสุด |
| **ย้อมสี SlotPad เอง ตาม `def.color`** | 0 | ★★★★ | มี `OrigColor` เก็บไว้แล้ว คืนค่าได้ตอนขาย · เห็นจากไกลกว่าวงแหวน |
| **จำนวนวงแหวน (1/2/3 ชั้น ตามช่วงเกรด)** | +1-2 part | ★★★★★ | นับได้ด้วยตา ไม่ต้องจำสี — สื่อ "ระดับ" ตรงที่สุด |
| **ดาว ★ ในป้าย BillboardGui ที่มีอยู่แล้ว** | 0 | ★★★★★ | ป้ายมีอยู่แล้ว (`[เกรด] Lv.N +income/s`) แค่เติมแถวดาว |
| **วัสดุหลังคา/ตัวห้อง (Plastic→Foil→Neon→Glass)** | 0 | ★★★ | ไม่ต้องเพิ่มอะไร แต่ต้องแก้ตอน clone โมเดล |
| **SurfaceGui วาดลายบนพื้น pad** | 0 part | ★★★ | ถูกกว่า part 3D จริง แต่ GUI เยอะก็มีต้นทุน |
| **ParticleEmitter** | ปานกลาง | ★★★★ | ถูกกว่าไฟมาก · เก็บไว้เฉพาะเกรดสูงตามเดิม |
| **`Highlight` (ขอบเรือง)** | สูง | ★★★★ | Roblox แนะนำไม่เกิน ~31 ตัวทั้งฉาก — **ใช้กับ 66 ห้องไม่ได้** |

### แผนที่แนะนำ (ลดไฟ ~95% โดยความชัดเจนไม่ลด)
1. **ทุกเกรด:** สี SlotPad + วงแหวน Neon สีเกรด + ดาวในป้าย (ต้นทุนเพิ่ม 0)
2. **เกรดกลาง (5-6 = B/A):** เพิ่มวงแหวนชั้นที่ 2 + ParticleEmitter เบาๆ
3. **เกรดสูง (7-9 = S/SS/SSS):** เพิ่มวงแหวนชั้นที่ 3 + **PointLight จริง** ← เหลือไม่กี่ดวงต่อต้น

⇒ ต้นเต็ม 66 ห้อง: จาก **132 ดวง** เหลือ **~10-20 ดวง** (เฉพาะห้องระดับเทพ) และยังได้ผลพลอยได้ว่า
"ห้องเรืองแสงจริง = ห้องเทพ" กลายเป็นสัญญาณที่มีความหมายขึ้นกว่าเดิมที่ทุกห้องเรืองหมด
- ระวังตอนเทียบ before/after ของตาราง inventory: `SyncRoomItems` ยิงเฉพาะตอนมีการเปลี่ยนแปลง
  ถ้า snapshot เป็น `nil` จะสรุปผิดว่า "ซื้อได้ไม่ตรงกับที่สุ่ม" (เคยหลงมาแล้ว — จริงๆ ตรง 100%)