# CLAUDE.md

คู่มือสำหรับ Claude Code เมื่อทำงานกับโปรเจกต์นี้ อ่านไฟล์นี้ก่อนเริ่มทุกครั้ง
อ่านคู่กับ `PROJECT_HANDOFF.md` (สถานะงาน + TODO + สรุปรอบล่าสุด)

**อัปเดตล่าสุด: 2026-10-04** (ปรับเอกสารห้อง/เกรดให้ตรงโค้ด) · เนื้อหาส่วนอื่นด้านล่างยังเป็นรอบ 08-18→08-20: **ยกเครื่องการเดินลูกค้า + เศรษฐกิจ + ชุดโมเดลห้องใหม่**

### 🏨 ห้อง/เกรด — สถานะปัจจุบัน (09-29 → 10-02 · ตรวจกับโค้ดแล้ว 2026-10-04)
- **ห้องสุ่ม (pool `pull`) = `StandardRoom1..7`** — เปลี่ยนชื่อจาก `ห้องพักธรรมดา-1..7` (CEO 29 ก.ย.) · migration profile **v2** ย้ายคีย์คลัง/ห้องที่วาง/ช่องพกให้แล้ว · ต้นฉบับในเพลส = `Workspace."Hotel Room"."Pull Room"`
- **เกรดเหลือ 8 ระดับ F→SS** — ตัด SSS (1 ต.ค.) · migration **v3** แปลงของเกรด 9 ทุกชิ้นเป็น SS (8) ไม่มีของหาย · `GuestDefs` maxGrade = 8 ทุกชนิด
- **ห้องโซน 90 ตัว (pool `craft`) = 45 แบบ × (ห้องธรรมดา + ห้อง VIP)** จาก `RoomDesignDefs` (9 โซน) · id `<Zone>_<Tree>` / `<Zone>_<Tree>_vip` ⇒ `GuestService.padIsVip` จับ VIP ได้ · `PlotService.syncRoomModels` clone จาก `Workspace."Hotel Room"."Craft Room".<zone>.Room|"VIP Room"` เข้า `RS.RoomModels` ตอน Init
- ⚠️ **ห้องโซน/VIP ยังได้จากในเกมไม่ได้** — แท่นสุ่ม + `RequestCraft` เดิม ส่ง `pool="pull"` เสมอ (CEO C3) · โมดูล Blueprint Craft (`RecipeDefs` `CoreTierDefs` `BlueprintDefs`) **ยังไม่มี service ไหน require** (M1 ทำแค่ data + sync โมเดล)
- 🔴 **migration v4 (2 ต.ค.) ล้างห้องทั้งหมดของผู้เล่น** — `RoomItems` + `Plot.Slots` + คีย์ `room:` ใน Carried/SeenItems (TreeLevel/UnlockedSlots คงเดิม) · ตั้ง `Learned={bp_zone_Sweet=true}` `Blueprints={}` `CraftStats` · เปลี่ยนชื่อ Duckdilion→Duckdelion
- **Celebrity** ตอนนี้ `fallback="direct"` `stdMinGrade=7` ⇒ เข้าห้องธรรมดาเกรด S/SS ได้ (ไม่ใช่ "VIP เท่านั้น" แล้ว) · VIP/Premium ยังเจรจา เพราะยังไม่มีห้อง VIP ในเกมจริง

### 🚶 ระบบเดินลูกค้า — เดินเข้า-ออกห้องผ่านประตูจริง (ไม่มีวาร์ปให้เห็น)
- **ขาเข้า:** เช็คอิน → `3-walkUp` **เดินตรงไปห้องเลย** (เลิกแวะกิ่งเป็นขั้นบังคับ — เหลือเป็น fallback ตอนติด) → `3c-enter` **`MoveTo` ทะลุบานประตูเข้ากลางห้อง** → `enterRoom` fade (ไม่วาร์ปแล้ว วาร์ปเฉพาะเข้าไม่ถึง >5 studs)
- **ขาออก:** `exitRoom` **ปรากฏตัวกลางห้อง** (เลิกวาร์ปไปโผล่บนกิ่ง) → **`walkOutOfRoom`** เดินทะลุประตูออกมาหน้าห้อง → ลงทางเดิม (ลิฟต์ / `walkDownReversed`)
- **ลำต้นทะลุได้:** `applyGuestPathModifiers` ตั้ง `CollisionGroup="TreeSolid"` ให้ **เฉพาะชิ้นชื่อ `ลำต้น`/`ใบไม้`** (ระบุชื่อชัดเจน) · ที่เหลือ reset เป็น `Default`
  - 🔥 **แก้บั๊กใหญ่ 08-20:** เดิมใช้เงื่อนไข `cls == "OffPath"` ซึ่งกวาด **`แท่นวาปชั้นN` (จุดจอดลิฟต์) + `ฐาน` + Part/Union** เข้าไปด้วย → ลูกค้าวาร์ปขึ้นลิฟต์แล้วยืนไม่ได้ **ตกทันที** (17/31 ครั้งกระจุกที่ Y ของแท่นวาปพอดี) · หลังแก้ **hotspot ลิฟต์ = 0** — memory `fulltest-l1-l5-2026-08-20`
  - ⚠️ บันได/กิ่ง/ราว/แท่นวาป **ต้องคงชนไว้** · `OffPath` ใช้เป็น pathfinding cost อย่างเดียว **ห้ามผูกกับ collision group อีก**
- **`AgentRadius=2.0` `AgentHeight=5`** (วัดตัวจริง: กว้าง 3.2-4.2 สูง 5.1-6.0) · **stuck-detect 4 วิ** · **หา path ไม่ได้ = retry ทุก 0.6 วิ ครบครั้งที่ 4 → จางหาย+Destroy** (ทั้งบนต้นไม้/บนพื้น)
- **WalkSpeed ลูกค้า 12→16** · **`SPAWN_EDGE` 240→180** · **`Config.GuestStayByTree`** ตัวคูณเวลาพักตามระดับต้น {1.0, 1.15, 1.35, 1.6, 1.85}
- 📈 **occupancy L5: 25.5% → 42%** (in-room fraction 28.7% → 48.1%) โดยไม่เพิ่ม NPC — ดู memory `guest-walk-system-2026`

### 💰 เศรษฐกิจ
- **งบลูกค้าต่อแปลง** แทน cap ต่อชนิด — `Reputation.GuestBudget(rep, roomCount, treeLevel)` ผูกกับจำนวนห้อง+ระดับต้น · `TypeShareCap` กันชนิดเดียวยึดงบ · โหลด 616→480 NPC/เซิร์ฟเวอร์ — memory `guest-budget-2026`
- **offline income ตาม occupancy จริง** — `estimatedOfflineRate` ใช้ `GuestBudget` ตัวเดียวกับ online (เลิกคิดเรตเต็ม 100%) — memory `offline-income-model`
- **คู่รักเกิดเป็นคู่** (`spawnPartner=true`) 2 ตัวละคร **นับเป็น 1** ในทุกระบบ — memory `couple-pair-spawn`

### 🏠 โมเดล/UI
- **ชุดห้องสุ่ม 7 แบบ** (08-15: `ห้องพักธรรมดา-1..7` แทน `candy_*` 12 ตัว → **เปลี่ยนชื่อเป็น `StandardRoom1..7` 09-29**) · **ประตูทุกบาน `CanCollide=false`** · ห้อง VIP มีแล้วในชุดห้องโซน (ดู §ห้อง/เกรด ด้านบน) — memory `room-model-set-2026-08`
- **ถือไอเทม = โมเดลจริง** (weld โมเดลย่อติด Handle ล่องหน + ตัดชิ้นจิ๋ว <0.12) — memory `held-tool-real-model`
- **`computeDoorAngle` ใช้ทิศที่ชิ้นประตูหันจริง** (ไม่ใช่เวกเตอร์ center→ประตู ที่เพี้ยนกับโมเดลไม่สมมาตร)
- **ลบ `FACE_OVERRIDE`** (มุมโลกไม่หมุนตาม HotelFaceAngle) → ใช้ **`FACE_ROTATE`** (delta จาก auto) เท่านั้น · L2 15/15 · L3 33/33 — memory `face-override-removed-2026-08`
- **แก้พนักงานต้อนรับซ้อน** (lock + double-check หลัง yield + Reposition ย้ายแทนสร้างใหม่) — memory `receptionist-duplicate-fix`
- **`findWs(name)`** ใน PlotService — หาโมเดลใน workspace แบบทนต่อการจัดโฟลเดอร์ (ลูกตรง → ค้นลึก)
- 🏪 **โมเดลจากโฟลเดอร์ `ตำแหน่งวางโมเดลต่างๆ` → clone ลงทุก plot อัตโนมัติ** (`cloneRef` ใน `Init` เก็บเป็น template → `placeFolderModel` ใน `createPlot`)
  - 🔄 **โมเดลแท่นสุ่มเปลี่ยนเป็น `จุดสุ่มห้อง` (2026-08-22)** — `cloneRef("จุดสุ่มห้อง") or cloneRef("แท่นสุ่มห้อง")` · **instance ที่วางลง plot ยังชื่อ `แท่นสุ่มห้อง` เหมือนเดิม** จุดอื่นในโค้ด (getOfferPads / RollPrompt / spawn / FindFirstAncestor) จึงไม่ต้องแก้ · ชิ้นข้างใน: `ปุ่มสุ่ม` `แท่นสุ่ม` `แท่นแสดงห้อง 1-4` `ปุ่มอัปเกรด` `คอร์` `ฐาน`
  - ปัจจุบัน: `จุดสุ่มห้อง`(-126,-166) · `แท่นคราฟไอเทม`(116,-166) · `เเท่นอัปเกรดต้นไม้ 1..5`(78,-78) · `Teleport`(-78,-78) · **`Shop`(-150,-82)** · **`ที่อัปเกรดกระเป๋า`(-139,-108)** · 🌾 **`จุดทดสอบดรอปวัตถุดิบ`(225,-200)** = ลานเก็บวัตถุดิบประจำแปลง (2026-08-23)
  - ⚠️ **แก้ pivot ของโมเดลในโฟลเดอร์ = ต้องวัด offset ใหม่ทุกครั้ง** (Shop เปลี่ยนจาก -145,-88 → -150,-82 หลังจัด pivot มาไว้กลางโมเดล 2026-08-21)
  - 🔑 **offset = ตำแหน่งจริงในโฟลเดอร์ เทียบ center ของ union `Plot`** — เพิ่มโมเดลใหม่ให้วัดค่านี้ ไม่ต้องเดา
  - ⚠️ **`placeFolderModel` ต้องนับ `vis` ตัวเองด้วย ไม่ใช่แค่ `GetDescendants()`** — บางตัวเป็น **BasePart/UnionOperation เดี่ยว** (`ที่อัปเกรดกระเป๋า`) ถ้าวนแต่ descendants จะได้ว่าง → ไม่ align ความสูง **และไม่ถูก anchor → ตกจมใต้แท่น** (เจอจริง 2026-08-21) · การ anchor template ตอน `cloneRef` ก็ต้องเช็ค `IsA("BasePart")` ด้วย

> 🟢 **สถานะ: L1-L5 ทำงานครบ · ค้างนิ่ง 0% · ตกจากจุดจอดลิฟต์ 0** (เหลือตกประปรายจากขอบทางเดิน/NPC ปีนทับกัน — ดู memory `fulltest-l1-l5-2026-08-20`) · ห้องชั้นบนใช้ลิฟต์ · ⚠️ **L2 ไม่มีลิฟต์** (ผู้ใช้เลือก "ปล่อยเดินอย่างเดียว")
> ⚠️ **ค่าเทสค้าง:** SS inject (เดิม SSS) + DbgLoad + **`FlyingCarpet` แจกอัตโนมัติ** (IsStudio-guard ปลอดภัยทั้งหมด) · **dev cheat เงิน `/money` ไม่มี guard!** — ดู memory `test-values-to-revert` · ลบก่อนปล่อยจริง

> ☁️ **เมฆลอยสูง 800-1100 studs (สุ่มต่อก้อน) แล้ว** — ผู้เล่นเดินพื้น/บนต้นไม้ (สูงสุด L5 = 430) ไม่ถูกดูดอีก
> ⇒ **เทสต์ gameplay ได้เลยโดยไม่ต้องปิดเมฆ** (กลไกดูดยังอยู่ในโค้ด แต่จะทำงานเฉพาะถ้าตัวละครขึ้นไปถึงระดับเมฆ)

> 🖥️ **ถ้าเพิ่งย้ายเครื่อง:** อ่าน `PROJECT_HANDOFF.md` §0 ก่อน — มีตารางตรวจว่าไฟล์จากเครื่องเก่ามาครบไหม

## ภาพรวมโปรเจกต์

เกม Roblox แนว **Tycoon**: `ต้นไม้เก่าเเก่ เเละ โรงเเรม` (ชื่อภายใน "MANAGE tree house")
- ผู้เล่นสร้างโรงแรมบน **ต้นไม้** โดยแต่ละ plot มีต้นไม้ 1 ต้น (มี 8 plots)
- อัปเกรดต้นไม้ได้ 5 ระดับ (Level 1-5) ยิ่งระดับสูงยิ่งมีช่องวางห้องมาก
- วางห้องพัก — **ห้องสุ่ม 7 โมเดล `StandardRoom1..7`** + **ห้องโซน 90 โมเดล** (45 แบบ × ธรรมดา/VIP · ได้จากคราฟ Blueprint ซึ่งยังไม่เปิด) แต่ละห้องมีเกรด (**F→SS 8 ระดับ**) และระดับ (tier 1-10)
- ลูกค้า (NPC) เดินมาเข้าพัก จ่ายเงินตามรายได้ห้อง × ตัวคูณชนิดลูกค้า
- **ภาษาในเกม: UI ที่แสดง = อังกฤษ** (แปลครบ 2026-08-15) · **คอมเมนต์โค้ด + ชื่อ instance (ที่โค้ดใช้ค้นหา เช่น `ลำต้น` `ใบไม้` `แท่นวาปชั้นN` `แท่นสุ่มห้อง`) = ไทย (ห้ามแตะ)** · 🔑 สร้างข้อความ UI ใหม่ = เขียนอังกฤษ

พัฒนาผ่าน **Roblox Studio MCP tools** ทั้งหมด (แก้โค้ด/ทดสอบใน Studio โดยตรง)

---

## ⚠️ ข้อควรระวังเรื่องเครื่องมือ MCP (สำคัญมาก อ่านก่อนทำงาน)

1. **execute_luau ค้าง/timeout (4 นาที) เมื่อ return สตริงยาว** → กู้คืนด้วย `get_studio_state` (ยังตอบอยู่) แล้วลองใหม่ ใช้ `script_read` / `script_grep` / `multi_edit` เป็นช่องทางสำรองสำหรับอ่าน/แก้โค้ด (ทำงานได้แม้ execute_luau ค้าง) แบ่ง return ให้สั้น

2. **execute_luau รันในคอนเท็กซ์ module-state แยกจากเกมที่รันจริง** — `require(Module)` คืน instance ที่ cache ไว้ แต่:
   - `DataService.Get(player)` คืน **nil** (profile ไม่ share)
   - state table ของ GuestService (activeByPlot ฯลฯ) ดู**ว่าง**
   - การอ่าน **instance/workspace** (attributes, `GetBoundingBox`, `Reputation.ComputeFromPlot` ที่อ่าน plot สด) **ทำงานได้ปกติ**
   - ⇒ เทสต์ที่พึ่ง profile/state ให้ทำผ่าน gameplay จริง หรือ workspace attributes ไม่ใช่ผ่าน require

3. **Server datamodel context: `Players.LocalPlayer` = nil** → ใช้ `Players:GetPlayers()[1]`

4. **ProximityPrompt: กดผ่าน `user_keyboard_input` ได้จริง** (พิสูจน์แล้ว 2026-07-23) — ที่ใช้ไม่ได้คือ `InputHoldBegin`/`PromptShown` เท่านั้น
   สูตร: `character_navigation` เข้าไปในระยะ `MaxActivationDistance` → `keyDown` → `wait` > `HoldDuration` → `keyUp`
   ```
   actions=[{keyDown F},{wait 1200ms},{keyUp F},{wait 1500ms}]
   ```
   ⇒ **ไม่ต้องตั้ง `PROFILE_TEMPLATE` ชั่วคราวเพื่อเทสต์อัปเกรดต้นไม้อีกแล้ว** (ยังใช้วิธีนั้นได้ถ้าต้องการข้ามไป L5 ทันที)

5. **console baseline ที่ไม่ใช่ error:** `DataStoreService: StudioAccessToApisNotAllowed` + `[ProfileStore]: Roblox API services unavailable` = ปกติของ Studio (ไม่มี API access)

6. **execute_luau JSON encode fail กับ Color3/CFrame/Instance** → แปลงเป็นสตริงก่อน (`tostring`)

7. **Studio session หลุดบ่อย** → `list_roblox_studios` + `set_active_studio` เพื่อเชื่อมใหม่ (id เปลี่ยน)

8. **Screen capture:** `camera_position=[x,y,z]`, `look_at_position=[x,y,z]`, `capture_id=string`

9. 🔑 **`screen_capture` ไม่จับ ProximityPrompt** — prompt ที่ใช้งานได้ปกติก็ไม่ปรากฏในภาพ · **อย่าสรุปว่า prompt เสียจากภาพ** ⇒ ทดสอบด้วย `user_keyboard_input` กด E แล้วเช็คผลลัพธ์ (เช่น UI เปิดไหม) แทน

10. **execute_luau `task.wait()` ยาวเกิน ~60 วิ = timeout** → แบ่งเป็นหลายคอลล์ ถ้าต้องส่ง state ข้ามคอลล์ให้เก็บใส่ attribute บน instance (VM แยกกันทุกครั้ง)

10. **วัด FPS ฝั่ง client ผ่าน MCP ไม่ได้** — Studio throttle เป็น 15.0 เป๊ะตอนหน้าต่างไม่ focus (ทดสอบยืนยันแล้ว: เอาเมฆ 1,152 parts + NPC ออกหมดก็ยัง 15.0) ⇒ ใช้ `RunService.Heartbeat` ฝั่ง **server** วัดแทน, ปัญหา FPS ฝั่ง client ต้องให้ผู้ใช้ดูเอง

---

## 🔴 กฎเหล็กก่อนจบทุกงาน

- **ต้อง revert ค่าทดสอบ** ใน `DataService` PROFILE_TEMPLATE กลับเป็น:
  ```lua
  Plot = { Slots = {}, UnlockedSlots = Config.StartingSlots, TreeLevel = 1 }
  ```
  แล้ว **ยืนยันด้วย** `script_grep "UnlockedSlots = Config.StartingSlots, TreeLevel = 1"`
- **`Config.StartingCash = 100000000000` (100B) เป็นเงินของผู้เจ้าของเกมเอง — ห้ามเปลี่ยนเอง** (ผู้ใช้ปรับเป็น 100B เมื่อ 2026-08-07; เปลี่ยนได้เฉพาะเมื่อผู้ใช้สั่งตรงๆ)
- **หยุด Play mode** ก่อนแก้ไฟล์ (แก้ไม่ได้ตอน Play — จะขึ้น "Edit datamodel is not available in Play mode")
- **เตือนผู้ใช้ให้กด Ctrl+S** ทุกครั้งหลังจบงาน (การเปลี่ยนแปลงจาก MCP ต้อง save เอง)
- 🔄 **เตือน "Update Repo" คู่กับ Ctrl+S ทุกครั้ง** (ผู้ใช้สั่ง 2026-08-23) — โค้ดที่แก้ผ่าน MCP อยู่แค่ในเพลส ต้อง export ขึ้น git ด้วย
  - repo: **https://github.com/Thanakrit-Bank/roblox-hoteltree** (private) · remote `origin` ตั้งไว้แล้วที่ `E:\Roblox-Project\roblox-hoteltree`
  - **วิธีอัปเดต (Claude ทำให้ได้เอง ~30 วินาที):** รัน `scripts/export_from_studio.py` เป็น background → `execute_luau` ให้ Studio POST ทุกสคริปต์มาที่ `http://127.0.0.1:34873/write` → ปิดเซิร์ฟเวอร์ → `git add -A && git commit && git push`
  - **ไฟล์เพลส `place/HotelTree.rbxl` (Git LFS)** อัปเดตอัตโนมัติไม่ได้ — ผู้ใช้ต้อง `Ctrl+S` แล้ว `File → Save to File As...` ทับไฟล์เดิมเอง (จำเป็นเฉพาะตอนที่**แก้โมเดล/instance** ไม่ใช่แค่แก้โค้ด)
- หลังแก้โค้ดทุกครั้ง เช็ค `loadstring(script.Source) ~= nil` เพื่อยืนยัน compile ผ่าน
- **📋 ต้องแสดง "รายการที่ต้องทำในอนาคต" ท้ายทุกคำตอบที่จบงาน** — คู่กับการเตือน Ctrl+S เสมอ
  - อ่าน/อัปเดตรายการจริงที่ `PROJECT_HANDOFF.md` §4 (ที่เดียว เป็น source of truth)
  - ทุกครั้งที่เจอปัญหา/ไอเดียใหม่ระหว่างทำงาน → เพิ่มเข้ารายการ; ทำเสร็จ → ตัดออกพร้อมระบุว่าเสร็จเมื่อไร
  - ในคำตอบให้สรุปเป็นข้อสั้นๆ พร้อมระดับความสำคัญ (🔴 สำคัญ / 🟡 ควรทำ / 🟢 ต่อยอด)

---

## โครงสร้าง / Path สำคัญ

### ReplicatedStorage/Modules
`Config`, `RoomDefs`, `RoomModelDefs`, `SlotUpgradeDefs`, `GuestDefs`, `GuestAppearance`, `Economy`, `NumberFormat`, `MaterialDefs`, `Reputation`, `RoomCraftDefs`, `RoomIconBuilder`, **`ShopDefs`**

### ServerScriptService
- `Main` (Script) — require + `.Init()` ทุก service ตามลำดับ
- `ProfileStore` (ModuleScript) — ระบบเซฟ
- `Services/` — `DataService`, `PlotService`, `GuestService`, `EconomyService`, `CharacterService`, `MaterialService`, `CraftService`, `ToolService`, `CloudService`, **`ShopService`**
  - 🏪 **`ShopService`** — ร้านค้า 6 ไอเทม (`ShopDefs`) + กระเป๋า (`Config.BagLevels`) · **ยาถือแล้วคลิกใช้ได้** (`Tool.Activated` → `ShopService.UseItem` · ยิงถึง server เองไม่ต้องมี LocalScript) · `StackCap`/`SlotCap` แทน `MaterialStackCap` คงที่เดิม · `HarvestMultiplier` (โบนัสจอบ/ขวาน เช็คจาก attribute `ShopItemId` บน Tool ที่ถืออยู่) · UI = `StarterGui.ShopUI` · effect ฝั่ง client = `StarterPlayerScripts.ShopEffectsController` — memory `shop-and-bag-system-2026-08-21`
  - ทุก service เป็น ModuleScript ที่มี `.Init()` (บาง service มี `.OnPlayerReady`)
  - **`CharacterService`** — fall damage + **safe zone = box ตามแท่น `Plot1..8` (พื้นที่เล่น 500×500)** ไม่ใช่รัศมี (แก้ 2026-08-12): `inOwnSafeZone` เช็ค `|pos-marker|<=Size/2` · ในโซน = ไม่ fall damage + stamina ไม่จำกัด (StaminaController) · fallback รัศมี `SafeZoneRadius` ถ้าหา marker ไม่เจอ — ดู memory `safezone-plot-box`

### ServerStorage/PlotModels
`Hotel Tree Level 1` .. `Hotel Tree Level 5` — **template** ต้นไม้ (โคลนไปสร้าง plot)

### workspace
- `Hotel Tree Level 1..5` — **โมเดลต้นฉบับที่ผู้ใช้อัปเดตเอง** (ต้อง re-sync เข้า ServerStorage เมื่อผู้ใช้แก้)
- **`พื้นที่เล่น` (Model)** — โซนผู้เล่น + แท่น `Plot1..8` (Union 500×500, solid) = ตำแหน่งวาง Hotel Tree · `PlotService.Init` อ่านตำแหน่ง XZ + ผิวบนของแท่นมาวางต้น (ไม่ใช่แถว PlotSpacing เดิม) · **โรงแรมหันหน้า (แท่นสุ่ม+โต๊ะคราฟ) เข้าหากลางแมพ** (centroid ของ Plot1-8) **snap 90°** (4 ทิศหลัก แบบห้องพัก) ผ่าน `HotelFaceAngle` attr (rebuild/upgrade ใช้ซ้ำ) · SpawnLocation อยู่กลางโซน (2026-08-02)
- `Plots` — สร้างตอน **runtime** โดย `PlotService` (ไม่มีใน Edit mode)
- `Clouds` — folder เมฆ (สร้างโดย CloudService ตอน Init)

### ReplicatedStorage/RoomModels
**97 โมเดล = ห้องสุ่ม 7 + ห้องโซน 90** · id ใน `RoomModelDefs` = ชื่อ instance ใน `RS.RoomModels` เป๊ะ · `PlotService.syncRoomModels` (บรรทัดแรกของ Init) clone จากเพลสทับเข้าโฟลเดอร์นี้ทุกครั้ง
- **pool `pull` — `StandardRoom1..7`** (แท่นสุ่ม + `RequestCraft` เดิม) · ต้นฉบับ = `Workspace."Hotel Room"."Pull Room"` (fallback ชื่อเก่า `"Standard Room"`) · ห้องใหม่ที่ไม่มีแถวในตาราง → `RoomModelDefs.Register` ให้ entry อัตโนมัติ
- **pool `craft` — ห้องโซน 90 ตัว** สร้างจาก `RoomDesignDefs` (45 แบบ · 9 โซน: Sweet/Bone/Duck/Cosmic/Garden/Beach/Mushroom/Cookie/Glass) · id `<Zone>_<Tree>` + `<Zone>_<Tree>_vip` · ต้นฉบับ = `Workspace."Hotel Room"."Craft Room".<zone>.Room` / `."VIP Room"` (ฟิลด์ `src`)
- `RoomModelDefs.RandomId({ pool = "pull" })` = สุ่มเฉพาะ pool · ทุกจุดสุ่มตอนนี้ส่ง `pull` (CEO C3: ห้องโซนได้จากคราฟเท่านั้น)
- ชิ้นในโมเดล (โค้ดใช้ค้นหา): **`ประตู`** (หาทิศประตู + ทะลุได้) · `ห้อง` `กำแพง` `หน้าต่าง` `ระเบียง` `ไฟ` `ต้นไม้ใหญ่/เล็ก` `พุ่มไม้` `ดอกไม้` ฯลฯ
- **ห้อง VIP** = id ลงท้าย `_vip` (`padIsVip`) — มีโมเดลครบ 45 ตัวแล้ว แต่ ⚠️ **ผู้เล่นยังได้มาไม่ได้จนกว่าคราฟ Blueprint จะต่อเข้า service** ⇒ ในเกมจริง VIP/Premium ยังต้องเจรจา
- ชุดเก่า candy 12 ตัว backup ที่ `ServerStorage.RoomModels_OLD_candy` (ไม่ได้ใช้แล้ว)

### StarterGui (ทุก controller = LocalScript · UI แสดงเป็น**อังกฤษ**แล้ว)
- `HUD/HUDController` — `CashPanel`(บนกลาง), `Toast`, + panel info **ฝั่งซ้าย**: `ReputationPanel`/`GuestPanel`/`QueuePanel` (anchor 0,0.5 · สลับมาจากขวา 2026-08-21)
- `InventoryUI/InventoryController` — ปุ่มเปิด "🎒 Inventory" **ฝั่งขวา** (anchor 1,0.5 · สลับมาจากซ้าย 2026-08-21) + **กด B เปิด/ปิด (คลังอย่างเดียว — ไม่เปิดหน้าอัปเกรดกระเป๋า)** · tab **Materials / Rooms / Items** (Items = ไอเทมจากร้าน · ไอคอนโมเดลจริงผ่าน `RoomIconBuilder.CreateShop`) · drag ลง hotbar
- `HotbarUI/HotbarController` — 8 ช่องคงที่ แต่ **ซ่อนช่องที่ยังไม่ปลดตามระดับกระเป๋า** (`max(BagSlots+1, ช่องที่มีของ)`) · **ล้างช่องที่ไม่มี Tool จริง** (ใช้ของหมด = ช่องว่าง) · ไอคอนไอเทมร้าน/พรม = โมเดลจริง (`RoomIconBuilder.CreateShop`)
  - 🎒 **ผู้เล่นจัดช่องเอง** — `ToolService.Refresh` ยึด **`profile.Carried`** (ชุดที่พก · persist) + `profile.SeenItems` · **เติมช่องว่างให้เฉพาะไอเทมที่เพิ่งได้มาใหม่**เท่านั้น ที่เหลือลากจากคลังเอง ผ่าน remote **`RequestCarryItem(addKey, removeKey)`** → `ToolService.SetCarried` · ลากออกนอกบาร์ = เลิกพก (ของยังอยู่ในคลัง) · ช่องเต็ม = แจ้งเตือน ไม่ไล่ของเดิมออกเอง
  - 🏷️ **`ShopDefs.tags` = `passive` / `active`** (ใส่ได้ทั้งสอง) — `passive` = ถือไว้ก็มีผล ⇒ **ใส่ off-hand ได้** · `active` = ต้องกดใช้ ⇒ ต้องอยู่มือขวา · เช็คด้วย `ShopDefs.HasTag(id, ShopDefs.PASSIVE)` **ห้ามกลับไปเดาจาก `kind`**
  - 🤚 **ช่อง off-hand (มือซ้าย)** = ช่อง `OffHand` ซ้ายสุดของบาร์ · รับเฉพาะไอเทม tag `passive` · **ไม่ใช่ Tool** แต่เป็นโมเดล weld ติด `LeftHand` ⇒ **effect passive ทำงาน แต่กดใช้ไม่ได้** · `profile.OffHand` + attr `OffHandItem` + remote `RequestOffHand` · ไม่กินช่องกระเป๋า
  - 🔴 **เทส Tool ที่กดใช้ ต้องคลิกด้วย `user_mouse_input`** — `Tool:Activate()` จากสคริปต์ client ทำให้ `Activated` ยิง **2 ครั้ง** ฝั่ง server (ของหายทีละ 2 ชิ้น = บั๊กผี)
- `RollUI`, `RoomManageUI`, `CraftUI`, `TreeUpgradeUI`, `ElevatorUI`, `StaminaUI`, `HotbarUI`, `GuestUI`(checkout pop-up), **`RollerUpgradeUI`**(popup อัปเกรดแท่นสุ่ม) — controllers ครบ
- 🎲 **อัปเกรดแท่นสุ่มห้อง** — กด E ที่ชิ้น `ปุ่มอัปเกรด` ในโมเดล `จุดสุ่มห้อง` · `Config.RollerLevels` 5 ระดับคุม **luck** (`weight × luck^(grade-1)`) · `Economy.Roll(RoomDefs, luck)` · `profile.RollerLevel` · เกรด A+ 4.8%→24.8% ที่ Lv5 — memory `roller-upgrade-2026-08-22`
- **`StarterPlayer.StarterPlayerScripts.RoomStatusController`** — แถบสถานะห้อง (BillboardGui เหนือห้องเจ้าของ) · ฟัง `SyncGuests`+`SyncReserved`
- 🔑 **สร้าง UI/ข้อความใหม่ = เขียนอังกฤษ** · remote ใหม่รอบนี้: `RequestRoomSync` (client ขอ sync คลังตอน join กัน x0), `SyncReserved` (ห้องถูกจอง)

---

## Config หลัก (ค่าปัจจุบัน, ปรับได้ทั้งหมด)

```lua
-- Plots / Tree
Config.PlotCount = 8
Config.SlotsPerPlot = 6
Config.StartingSlots = 3
Config.SlotSpacing = 42
Config.PlotSpacing = 540               -- รองรับ L5 (กว้าง 460) + ช่องเดิน 80
Config.StartingCash = 100000000000     -- 100B (ห้ามแก้เอง — ปรับเฉพาะเมื่อผู้ใช้สั่ง)
Config.SellRefundRate = 0.5
Config.TreeUpgradeCosts = { [2]=250000, [3]=25000000, [4]=500000000, [5]=10000000000 }
Config.TreeUpgradeRepReq = { [2]=80, [3]=400, [4]=1200, [5]=3000 }  -- ต้องมีชื่อเสียงถึงเกณฑ์ด้วย (ได้จากการวางห้อง) — เช็คใน UpgradeTree
Config.SlotsPerTreeLevel = { [1]=6, [2]=15, [3]=33, [4]=42, [5]=66 }

-- Reputation (ชื่อเสียงโรงแรม — model B: คำนวณจากสถานะปัจจุบัน)
-- ⚙️ ทุกค่าด้านล่างนี้ "ปรับได้อิสระ" (เกมยังอยู่ช่วงพัฒนา) — รวมถึง RoomBase/TierFactor/TreeBonus
--    และ minReputation ใน GuestDefs ด้วย; ไม่ใช่ค่าที่ล็อกไว้
Config.ReputationRoomBase = 2          -- rep/ห้อง = base * grade^2 * tierMult
Config.ReputationTierFactor = 0.5      -- แต่ละ tier +50% (tier 1→10 (MaxTier) = ×5.5)
Config.ReputationTreeBonus = { [1]=0, [2]=60, [3]=200, [4]=500, [5]=1200 }
-- ผลของ rep = สเกล log2 ("ทุกครั้งที่ rep เท่าตัว ได้โบนัสคงที่") — ไม่ตันกลางเกม
Config.ReputationRefScale = 100        -- rep 1 "ขั้น"; ขั้นถัดไป 300, 700, 1500, 3100, 6300...
Config.ReputationSpawnPerDouble = 0.22 -- ทุกขั้น spawn เร็วขึ้น +22%
Config.ReputationSpawnMax = 4.0        -- เพดานของ "ตัวคูณ" ตรงๆ (ปลายเกมจริง ≈2.84 จึงเป็นตัวกันพลาด)
-- (ReputationCapBase/CapPerDouble/CapMax ลบออกจาก Config แล้ว 2026-09-19 — แทนด้วย GuestBudget* ด้านล่าง)
Config.ReputationAffinityDoublings = 10 -- กี่ขั้น repAffinity ถึงมีผลเต็ม (≈ rep 102,300)
-- 🔑 หมุดจูน: โรงแรมเต็มสูบ (66 ห้อง SS (เกรด 8) tier10 + ต้น L5) = 66×2×8²×5.5 + 1,200 = rep 47,664 ≈ 8.9 ขั้น (คำนวณใหม่ 1 ต.ค. หลังตัด SSS)

-- 🆕 งบลูกค้าต่อแปลง (2026-08-15) — แทน cap ต่อชนิด · ดู Reputation.GuestBudget
Config.GuestBudgetBase = 6             -- NPC รวมต่อแปลง ที่ rep 0
Config.GuestBudgetPerDouble = 6        -- ทุกขั้นชื่อเสียง +6 ตัว
Config.GuestBudgetMax = 60             -- เพดานแข็งต่อแปลง (คุมโหลด: ×8 แปลง = 480)
Config.GuestTargetOccupancy = 0.85     -- อยากให้ห้องมีคนพักกี่ % (ใช้คำนวณงบที่ห้องต้องการ)
Config.GuestTypeShareMax = 0.35        -- ชนิดเดียวยึดงบได้ไม่เกินกี่ %
-- 📏 สัดส่วน NPC ที่อยู่ในห้องจริง (ที่เหลือเดิน/รอคิว) — **วัดจริง 2026-08-20** หลังยกเครื่องการเดิน
Config.GuestInRoomByTree = { [1]=0.48, [2]=0.44, [3]=0.40, [4]=0.44, [5]=0.48 }
-- ⏱️ ตัวคูณเวลาพักตามระดับต้น — ต้นสูงเดินนาน จึงพักนานขึ้นชดเชย (ผลพลอยได้: รายได้/คนเพิ่ม)
Config.GuestStayByTree = { [1]=1.0, [2]=1.15, [3]=1.35, [4]=1.6, [5]=1.85 }

-- Offline income (คิดตาม occupancy จริง ไม่ใช่เรตเต็ม — ดู EconomyService.estimatedOfflineRate)
Config.MaxOfflineSeconds = 8 * 60 * 60
Config.OfflineMaxOccupancy = 0.9       -- เพดาน occupancy ตอนคำนวณออฟไลน์

-- Guest pipeline (กันห้องว่างเปล่าระหว่างคนถัดไปเดินขึ้น)
Config.GuestPipelineLeadByTree = { [1]=12, [2]=16, [3]=20, [4]=26, [5]=34 }  -- เวลาเดินขึ้นถึงห้องโดยประมาณ (วิ)
Config.GuestPipelineLead = 15          -- fallback ถ้าระดับต้นไม้ไม่อยู่ในตาราง
Config.GuestPipelineWaitMax = 90       -- safety: ยืนรอหน้าห้องนานสุด → ปล่อยจอง + re-queue (const PIPELINE_WAIT_MAX ใน GuestService)

-- การเจรจาของพนักงานต้อนรับ (VIP/Premium ไม่ได้ห้อง VIP → สุ่มเข้าห้องธรรมดาเกรดสูงสุด)
Config.NegotiateBaseChance = 0.05      -- โอกาสพื้นฐาน
Config.NegotiatePerGrade = 0.06        -- +ต่อเกรดห้องธรรมดา (เกรด1≈11% เกรด8 (SS สูงสุด)≈53%)
Config.NegotiateMaxChance = 0.9        -- เพดานโอกาสสำเร็จ

-- Clouds (เมฆลอย)
Config.CloudCount = 128
Config.CloudHeightMin = 800            -- ความสูงลอยต่ำสุด (studs) — แต่ละก้อนสุ่มในช่วง Min..Max
Config.CloudHeightMax = 1100           -- ความสูงลอยสูงสุด (studs)
Config.CloudSpeed = 6                  -- studs/วิ (ซ้าย→ขวา)
Config.CloudAreaMinX = -2200 ; Config.CloudAreaMaxX = 2100
Config.CloudAreaMinZ = -300  ; Config.CloudAreaMaxZ = 700
Config.CloudGrabTime = 1.5             -- สัมผัสกี่วิก่อนถูกดูด
Config.CloudHoldTime = 1.5             -- ถูกดูดติดกี่วิก่อนปล่อย
Config.CloudRadiusXZ = 30 ; Config.CloudRadiusY = 15
Config.CloudReleaseCooldown = 3
```

---

## ขนาดต้นไม้ (วัดแล้ว, กว้างX × ยาวZ × สูงY)

| Level | W (X) | L (Z) | H (Y) | footprint สูงสุด |
|---|---|---|---|---|
| L1 | 206 | 154 | 123 | 206 |
| L2 | 288 | 252 | 213 | 288 |
| L3 | 320 | 235 | 237 | 320 |
| L4 | 390 | 366 | 367 | 390 |
| L5 | 460 | 410 | 429 | **460** |

---

## ระบบสำคัญ + จุดเชื่อมต่อ

### DataService — profile/save
- `PROFILE_TEMPLATE.Plot = { Slots = {}, UnlockedSlots, TreeLevel }`
- `Slots[slotId] = { grade, tier }`
- `DataService.Get(player)` → profile (⚠️ คืน nil ใน execute_luau context)

### PlotService — ต้นไม้ + ช่องห้อง
- `buildTreeAndPads` / `rebuildTreeForLevel` / `UpgradeTree` / `AssignPlot`
- โคลน template → align bottom y=0 → แปลง room1..maxSlots เป็น `SlotPad` (attr: `SlotId`, `Grade`, `Tier`, `Locked`, `FaceAngle`)
- `Grade` attr ตั้งตอนวางห้อง / เป็น nil ตอนขาย/reset
- door-angle snap เป็น 90° (`computeDoorAngle`) แก้ห้องเอียง
- **`UpgradeTree` เรียก `GuestService.ResetPlot(plot)` ก่อน `rebuildTreeForLevel`** (ล้างลูกค้าเก่ากันบัค)
- **`UpgradeTree` เช็ค 3 เกณฑ์: (1) ปลดล็อกช่องครบทุกช่องของระดับปัจจุบัน (`UnlockedSlots >= SlotsPerTreeLevel[cur]`) (2) เงิน (`TreeUpgradeCosts`) (3) ชื่อเสียง (`TreeUpgradeRepReq` ผ่าน `Reputation.ComputeFromPlot`)** — ชื่อเสียงได้จากการวางห้อง ⇒ บังคับสร้าง+ปลดครบก่อนอัปต้น; prompt โชว์ครบ (`$250K ⭐80 🔓6`, 🔓=จำนวนช่องที่ต้องปลด)
- **`ReleasePlot` (ผู้เล่นออก) เรียก `ResetPlot` + `rebuildTreeForLevel(plot, {ว่าง}, 1)`** — คืนต้นเป็น L1 กันคนถัดไปได้ต้น L5 ฟรี
- **`applyGuestPathModifiers(tree)` (เรียกใน `buildTreeAndPads` ทุกครั้งที่โคลนต้น) — classify พื้นผิวเดินลูกค้าตอน runtime ทุกระดับ:**
  ราวบันได/ราวกั้น/รั้ว→`Railing`800 · ลำต้น/ใบไม้→`OffPath`50 · **บันได/ทางเดิน/สะพาน→cost1 (ไม่มี modifier)** · **กิ่ง/แกน→`Branch`10** (ข้าม room#/SlotPad/EdgeCost/GuestRamp) — เช็คราว/รั้วก่อนบันไดเสมอ (ราวบันไดต้องเป็น Railing)
  ⇒ **ครอบทุกระดับรวม L1/L2 ที่ template เดิมไม่มี modifier** · idempotent (ลบ modifier เดิมก่อนใส่ใหม่) · แทนที่การ bake ใน template
  - **ลำต้น/ใบไม้ ตั้ง `CollisionGroup="TreeSolid"`** (ไม่ชนกับกลุ่ม `Guests` — ผู้เล่นยังชนปกติ) กันลูกค้าจม/ติด/สะดุดตอนเดินบันไดที่วนชิดลำต้น · setup group ที่หัวไฟล์ (pcall register `Guests`+`TreeSolid` + `CollisionGroupSetCollidable(false)`)
    - 🔑 **เช็คด้วย `part.Name:find("ลำต้น") / ("ใบไม้")` เท่านั้น — ห้ามใช้ `cls == "OffPath"`** (กวาดแท่นวาปลิฟต์/ฐานเข้าไปด้วย = ลูกค้าตก) · `else` → `CollisionGroup = "Default"` เพื่อ reset ค่าค้าง (idempotent + กันชิ้นใหม่หลุดเข้ากลุ่มทะลุ)
- 🚫 **ทางแก้ "ลูกค้าตกจากขอบ" ที่ลองแล้วและ<u>ถอดออกทั้งคู่</u> (2026-08-21) — อย่าเสนอซ้ำโดยไม่มีข้อมูลใหม่:**
  - **fall guard** (จำจุดยืน → ดึงกลับตอนร่วง) — A/B: in-room 52.1% vs 52.6% = ไม่ต่าง ⇒ ไม่ได้ผล
  - **ราวกันตกล่องหน (GuardRails)** บนขอบกิ่ง/สะพาน — A/B: in-room +18% **แต่ไม่ลดการตกเลย** (17.3 vs 11.7) · ผู้ใช้ประเมินว่าไม่คุ้ม (507 parts/ต้น) จึงสั่งถอด
  - 🔑 **เหตุผลเชิงระบบ: การตกครึ่งหนึ่งเป็น `5-in` = ขาลงหลังจ่ายเงินแล้ว ⇒ ไม่กระทบรายได้** · อีกครึ่งขาขึ้นซึ่ง re-path เดิมพาขึ้นใหม่ได้ ⇒ การตกที่เหลือเป็นปัญหาเชิงภาพ ไม่ใช่เชิงตัวเลข
  - รายละเอียดทั้งหมด + วิธี A/B ที่เชื่อถือได้ + 3 กับดักที่ทำ navmesh พัง — memory `guard-rails-2026-08-21`
- **`makeEdgeStrips(pad, parent)` — generate EdgeCost strips กันตกขอบ (CanCollide=false CanQuery=true Transparency=1, PathfindingModifier Label=NoDrop) ตอน runtime**
  เรียกใน `buildTreeAndPads` **ทุกระดับ L1-L5** — ลบ EdgeCost ที่ bake มาใน template ก่อน (L3/L4/L5 มี 4 ด้าน/pad) แล้ว gen ใหม่ 3 ด้าน/pad (เว้นประตู) ให้เหมือนกันหมด (**ไม่แตะ GuestRamp** — คนละชื่อ) · strip เป็น CanCollide=false = NoDrop cost ไม่บล็อก navmesh (reachability ไม่กระทบ) · strip parent เข้า `Slots` folder (ล้างตอน rebuild อัตโนมัติ)
  - ⚠️ **เว้น strip ด้านประตู** (คำนวณจาก FaceAngle → local axis ของ pad) เหลือ **3 strip/pad** — ถ้าใส่ครบ 4 ด้าน NoDrop ด้านประตูจะบล็อกทางเข้า ทำลูกค้าติด/ยืนแช่ตอน final approach

### GuestService — ลูกค้า NPC + reputation spawn
- state: `guestsByPlot`, `queueByPlot`, `activeByPlot`, `receptionQueue`, `reservedByPlot`, `guestModels[gid]`
- guest models ชื่อ `Guest_G<n>`, attr `OwnerPlotIdx` + `GuestType`
- **อวตารลูกค้า:** ดึงจาก user จริง (`GetHumanoidDescriptionFromUserId`) — **ล้างฟิลด์ animation ทิ้งก่อนสร้างโมเดล** (กัน spam error จาก animation pack ที่เกมไม่มีสิทธิ์) แล้วเล่น idle/walk เองที่ 507766388/507777826
- **master spawn loop** (per-plot, ตาม reputation) — effect 1 (เร็วขึ้น), 2 (ปลดล็อกเกรดตาม minReputation), 3 (repAffinity ทำเกรดสูงมาถี่)
- **การเดิน (`walkTo`) ใช้ `Costs = {Railing=800, Branch=10, OffPath=50, NoDrop=300}`** (3-tier priority) — บันได/ทางเดิน/สะพาน=cost1 (ชอบสุด) · กิ่ง/แกน=`Branch`10 (รอง) · ราว/รั้ว=`Railing`800 (จำเป็นเท่านั้น ⚠️ **ห้ามเป็น `math.huge`** = บล็อกแข็ง ทำ L2 เหลือ 3/15, L3 8/33) · ลำต้น/ใบไม้=`OffPath`50 · classify โดย `PlotService.classifyGuestPath`
- **`AgentRadius=2.0` `AgentHeight=5`** (2026-08-19) — วัดตัวลูกค้าจริง: กว้าง **3.2-4.2** สูง **5.1-6.0** studs (อวตารผู้เล่นจริง ขนาดต่างกัน) ⇒ ค่าเก่า 1.5/3 เล็ก/เตี้ยกว่าตัวจริง → navmesh พา path ลอดช่องที่ตัวไม่ผ่าน · **reachability ไม่ลดเลย** (L3 33/33, L5 33/66 เท่าเดิม)
- **กันติด (ทั้ง 2 ทิศ):** ไม่คืบเข้าจุดหมาย **4 วิ** → กระโดดหน้า 1 ครั้ง + สั่งเดิน path เดิมต่อ (ไม่คำนวณใหม่) · teleport เมื่อ **กระโดดครบ 15 ครั้ง** หรือ **`lastRealProg` เกิน 90 วิ**
- **หา path ไม่ได้ → retry ทุก 0.6 วิ · ครบครั้งที่ 4 = จางหาย + `model:Destroy()`** (ทั้งบนต้นไม้และบนพื้น) — caller ทุกจุดเช็ค `model.Parent == nil` อยู่แล้ว จึงคืนห้องจอง/ล้าง state/คืนงบให้เอง
- **เดินกลับลง = `walkDownReversed`** (คำนวณ path **ขาขึ้น** exit→doorPos แล้วเดิน **ย้อน**) — กัน AgentCanJump เลือก "กระโดดตกตรง" · **`AutoJumpEnabled=false`** + **WalkSpeed 16**
- **`WaypointSpacing=6`** ใน walkTo — waypoint ห่างขึ้น เดินลื่น (trade-off เดินบนราว ตอนนี้แก้ด้วย 3-tier priority แล้ว)
- 🔑 **`walkTo` วัด reachRadius ถึง waypoint แบบ "แนวราบ (XZ)" ไม่รวม Y** — HRP ลอยเหนือ navmesh ~2-3 studs ถ้าวัด 3D ระยะจะไม่ต่ำกว่า reachRadius → ไม่ break → stuck-detect เตะทุก waypoint = **เดินยึกๆยักๆ** (แก้แล้ว: พื้น 80%→0% หยุด) · **ห้ามเปลี่ยนกลับเป็น 3D**
- **เช็คอิน:** เดินไปหน้าบันได (rel +16,-87 ห่างตีนบันได 10) ก่อน แล้วค่อย `walkToPadFront` ขึ้น
- **`RepositionReceptionist(plot)`** เรียกหลัง `rebuildTreeForLevel` ใน `UpgradeTree` → พนักงานรีตำแหน่ง (raycast) ตามต้นระดับใหม่ทุกครั้งที่อัปเกรด
- 🚪 **เข้า-ออกห้องผ่านประตูจริง (2026-08-20) — ไม่มีวาร์ปให้ผู้เล่นเห็น:**
  - **`walkToPadFront`** = `3-walkUp` เดินตรงไปหน้าห้อง (8 รอบ cycle 4 ด้าน · ทุกรอบที่ 5 แวะ `branchPosForPad` เป็น fallback) → `3c-enter` **`MoveTo` ทะลุบานประตูเข้ากลางแท่น** (เส้นตรง ไม่ใช้ pathfinding · จัดแนวฝั่งประตูก่อนด้วย `onFrontSide` กรวย ±72°)
  - **`enterRoom`** fade อย่างเดียว — **วาร์ปเฉพาะเข้าไม่ถึงจริง (`dxz > 5`)**
  - **`exitRoom`** ปรากฏตัว **กลางแท่น** (เลิก raycast ไปโผล่บนกิ่ง) → **`walkOutOfRoom`** `MoveTo(doorPos)` เดินทะลุประตูออกมา → จบที่หน้าประตู = จุดเริ่มเดียวกับ `walkDownReversed`/ลิฟต์ ⇒ **ลงทางเดียวกับที่ขึ้นมา**
  - ✅ เทส: เดินเข้า 14/14 · ปรากฏกลางแท่น 19/19 · เดินออก 19/19 · **วาร์ป 0 ทุกกรณี**
- **ทิศประตูราย pad:** ❌ **`FACE_OVERRIDE` ถูกลบแล้ว** (มุมโลกไม่หมุนตาม `HotelFaceAngle` = เพี้ยน) → ใช้ **`FACE_ROTATE[level][slot]` (delta จาก auto)** เท่านั้น · ปัจจุบัน L3 s6 = `-math.pi/2`, L4/L5 หลาย slot · auto ถูกแล้ว L2 15/15 · L3 33/33
- `ResetPlot(plot)` — กวาดลูกค้าทุกคนของ plot ผ่าน `OwnerPlotIdx` attribute + recreate receptionist
- **จุดฐาน (spawn/queue/พนักงาน/หน้าบันได) ใช้ `scanClearGround(plot, x)`** — raycast สแกน -Z หา "พื้นโล่งจริง" (โดน Baseplate ไม่ใช่ต้น/EdgeCost/SlotPad) → **เลื่อนออกพ้นฐานต้นใหญ่อัตโนมัติทุกระดับ** (L5 ต้นใหญ่ ไม่ให้ spawn/รอในเนื้อบันได) · ⚠️ filter ต้อง exclude `Slots` folder ด้วย (ไม่งั้น raycast โดน EdgeCost strip → คืน z ผิด) · พนักงาน = scanClearGround(bp.X+34) หน้าบันไดขวา ~18 studs, spawn/หน้าบันได = scanClearGround(bp.X+16)
- sync reputation ไป client ผ่าน `SyncData:FireClient(player, {Reputation=rep})` เมื่อค่าเปลี่ยน
- **pipeline จองห้อง (P1)** — reception เลือกจาก 2 pool: `free` (ว่างจริง, มาก่อนเสมอ) และ `soon`
  (คนในห้องเหลือ `checkoutAt - now <= pipelineLead(plot)`) → คนถัดไปเดินขึ้นไปรอ ถึงพอดีตอนคนเก่าออก
  ⚠️ ถ้ามาถึงแล้วคนเก่ายังไม่ออก **รอจน `guestsByPlot[slot]` ว่างก่อนเขียน entry** ห้ามเขียนทับ
  (checkout ของคนเก่าจะลบ entry ของคนใหม่) — **รอจนห้องว่างจริง ไม่มี timeout/ไม่คืนจอง** (ตามผู้เล่นสั่ง; `GuestPipelineWaitMax` เลิกใช้แล้ว) · กันค้างด้วย teleport-15/90วิ ตอนขาลงคนเก่า
- **cap นับที่ `activeByPlot` ที่เดียว (P3)** — ครอบทั้งวงจรชีวิต (spawn→ทำลาย รวมคนเดินกลับ)
  อย่าเรียก `cleanupActive()` ตอนเข้าห้อง และอย่าบวก `guestsByPlot` ซ้ำ ไม่งั้นนับผิด

### Reputation (module ใหม่) — model B
- `RoomRep(grade, tier)` = base × grade² × (1+(tier-1)×tierFactor)
- `TreeRep(treeLevel)` = ตาราง bonus
- `ComputeFromPlot(plot)` = Σ RoomRep (pad ที่มี Grade attr) + TreeRep — **อ่าน plot สด (model B: ขายห้อง→rep ลด)**
- `Doublings(rep)` = log2(1 + rep/RefScale) — หัวใจของสเกล log ทุกสูตรอ้างอิงตัวนี้
- `SpawnMult(rep)`, `AffinityMult(rep, affinity)` (effect 3 โตตาม rep ไม่ใช่ค่าคงที่)
- 🆕 **`GuestBudget(rep, roomCount, treeLevel)` = งบ NPC "รวมทุกชนิด" ต่อแปลง** = `min(repCeil, need)` · `need = roomCount × GuestTargetOccupancy / InRoomFraction(lv)` — **แทน `GuestCap` (cap ต่อชนิด) ที่เลิกใช้แล้ว**
- 🆕 **`TypeShareCap(budget)`** = โควตาต่อชนิด (กันชนิดเดียวยึดงบ) · **`InRoomFraction(treeLevel)`** · **`RoomCountFromPlot(plot)`** (cache ร่วมกับ rep)
- **จุดฉีด decoration ในอนาคต = ที่ `ComputeFromPlot` จุดเดียว**

### GuestDefs — 7 ชนิดลูกค้า (ยกเครื่อง 2026-08-14) — ดู memory `guest-types-matching-2026`
`payMult` เดี่ยว **เลิกใช้** → `payStandard`/`payVip` (จ่ายตามคลาสห้อง) · `class`="any"/"vip" · `fallback` (class vip): `direct`(รับธรรมดา≥stdMinGrade)/`negotiate`(สุ่มเข้าธรรมดา)/`none`(VIP เท่านั้น)

| ชนิด (name EN) | เกรด | class/fallback | pay(std/vip) | stay | rep |
|---|---|---|---|---|---|
| Backpacker | 1-3 | any | 0.7/1.0 | 12-20 | 0 |
| Regular | 1-8 | any | 1.0/1.0 | 18-30 | 0 |
| Business | 3-8 | any | 1.2/1.5 | 90-150 | 100 |
| Couple | 2-8 | vip/direct(std≥2) | 1.5/2.0 | 60-90 | 200 |
| VIP | 2-8 | vip/negotiate | 2.0/3.0 | 25-45 | 400 |
| Premium | 6-8 | vip/negotiate+bonus 0.25 | 3.0/4.0 | 40-70 | 1500 |
| Celebrity | 7-8 | vip/direct(std≥7) | 4.0/8.0 | 40-60 | 3000 |

> ตารางนี้ตรงกับ `GuestDefs.luau` ณ 2026-10-04 (เกรดสูงสุด = 8 หลังตัด SSS · Celebrity เปลี่ยนจาก `none` เป็น `direct`)

⚠️ ฟิลด์ `weight` **ไม่ใช้** · ความถี่จริง = `spawnInterval`+`repAffinity`+`minReputation` · เพดานจำนวน = **`GuestBudget` รวมทุกชนิดต่อแปลง** (ไม่ใช่ cap ต่อชนิดแล้ว)
- ⏱️ **เวลาพักจริง = `stayMin..stayMax × Config.GuestStayByTree[treeLevel]`** (ต้นสูงพักนานขึ้นชดเชยเวลาเดิน)
- 💕 **`spawnPartner=true`** (ตอนนี้มีแค่ Couple) = เกิดเป็นคู่ 2 ตัวละคร แต่**นับเป็นลูกค้า 1 คน** ทุกระบบ
- **เจรจา** (`Config.NegotiateBaseChance=0.05` + `NegotiatePerGrade=0.06` + `negotiateBonus`, cap 0.9): สุ่มครั้งเดียวกับห้องธรรมดาเกรดสูงสุดว่าง · สำเร็จ→เข้า(เรตธรรมดา) · ไม่สำเร็จ→เสียลูกค้า
- ป้ายบนหัว = 2 บรรทัด (`GuestBB`: `LblType`=ชนิด, `Lbl`=สถานะ · `setGuestLabel` แก้แค่บรรทัด2) · `roomLabel(pad)` = ชื่อห้อง+เกรด+Lv (ต้อง require `RoomModelDefs`)

### RoomDefs.Grades — array เกรด 1-8 (ตัด SSS 2026-10-01)
F(1) E(2) D(3) C(4) B(5) A(6) S(7) SS(8) · income 1→14,000 · price 50→3,500,000 · weight 40→0.7 · `RoomDefs.MaxTier = 10`
- คีย์คลังห้อง = `"<grade>_<modelId>"` เช่น `8_StandardRoom3` · profile เก่าที่มีเกรด 9 ถูก migration v3 แปลงเป็น 8 แล้ว

### CloudService (module ใหม่) — เมฆลอย
- โคลนก้อนเมฆ (คลัสเตอร์ลูกกลม 8 puff ทรง Ball, transparency 0.5, CanCollide=false)
- **ความสูงสุ่มต่อก้อนในช่วง `CloudHeightMin..CloudHeightMax` (800-1100)** ผ่าน helper `randomCloudY()` — ใช้ทั้งตอนสร้างและตอนวนกลับขอบซ้าย
- Heartbeat loop: เลื่อน +X ตาม `CloudSpeed`, พ้นขอบขวาวนกลับ + สุ่ม Z + สุ่มความสูงใหม่
- กลไกดูด: สัมผัส `CloudGrabTime` → `capturePlayer` (Anchored HRP + PlatformStand, ตาม cloud.center, ปล่อยหลัง `CloudHoldTime` → ตก) — **ตอนนี้เมฆสูง 800+ ผู้เล่นปกติเข้าไม่ถึง กลไกจึงแทบไม่ทำงาน (ตั้งใจ = เมฆเป็นฉากหลัง)**
- **cloud.center (Vector3 ภายใน) เป็น authoritative** — PivotTo จากภายนอกจะโดน override ทุกเฟรม

---

## แนวทางการทดสอบ (pattern ที่ใช้ได้)

- **reachability probe** = `reachAnySide(pad)` — `PathfindingService:CreatePath({AgentRadius=2.0, AgentHeight=3, AgentCanJump=true, WaypointSpacing=6, Costs={Railing=800, Branch=10, OffPath=50, NoDrop=300}})` ลอง door-front 4 ด้าน → ให้ตรง `walkTo` จริง (⚠️ **AgentRadius=2.0** แก้ 08-12 · 1.5 เดิมแคบกว่าตัวจริง navmesh พา path ลอดช่องแคบที่ตัวไม่ผ่าน = ติดลำต้น · ใช้ `Railing=800` ไม่ใช่ math.huge)
- **วัด "เดินบนราวไหม"** = วน guest ทุกคน raycast ลงจากเท้า -8 → เช็คชื่อชิ้นที่ยืน; นับ % ที่ขึ้นต้น ราว/รั้ว (เป้า ~0%; L2=3% L3=8% เพราะยังไม่มี GuestRamp)
- ทดสอบระดับสูง: ตั้ง `PROFILE_TEMPLATE` `TreeLevel=N, UnlockedSlots=66` ชั่วคราว → play → วางห้อง → probe → **revert เสมอ**
- 🧪 **`Config.TeleportToPlotOnSpawn = false`** → "Test Here"/Play ใน Studio ไม่วาร์ปไปแท่น plot (เกิดที่จุดที่ Test Here / SpawnLocation) สำหรับเทสจุดอื่น · **มีผลเฉพาะ Studio** (`RunService:IsStudio()` ใน `teleportToPedestal`) — เกมจริงวาร์ปเสมอ แม้ลืมตั้งกลับก็ไม่กระทบผู้เล่นจริง
- วางห้องผ่าน client: `RequestRoll` → `RequestBuyRoll` → `RequestPlaceRoom("slot"..n, grade.."_"..modelId)`
- Reputation/spawn: อ่าน `Reputation.ComputeFromPlot(plot)` ได้ตรงๆ (อ่าน plot สด)

---

## re-sync template (เมื่อผู้ใช้อัปเดตโมเดล workspace)

โคลนโมเดลจาก `workspace["Hotel Tree Level N"]` → `ServerStorage.PlotModels` **แล้วใส่ EdgeCost strips + GuestRamp ใหม่ทุกครั้ง** (การโคลนลบ helper parts เดิม):

- ✅ **PathfindingModifier ไม่ต้องใส่มือแล้ว** — `PlotService.applyGuestPathModifiers` ทำ classify ให้อัตโนมัติทุกครั้งที่โคลนต้นตอน runtime (ดู §PlotService)
  - กฎ classify: ราว/รั้ว→Railing · ลำต้น/ใบไม้/Part→OffPath · บันได/บันใด/ทางเดิน/กิ่ง/สะพาน/**แกน→เดินได้** (แกนย้ายจาก OffPath เดิมมาเป็นเดินได้ตามดีไซน์ใหม่)
- **EdgeCost strips** ×4 รอบ pad (CanCollide=false, CanQuery=true, Transparency=1, Label=NoDrop) กันตกขอบ — **ยังต้องใส่มือตอน re-sync**
- **GuestRamp** (ทางลาดล่องหน) = Part invisible เดินได้ (ไม่มี modifier) เชื่อมช่องที่ navmesh ปีนไม่ได้ — **ยังต้องใส่มือ** · ✅ **L1-L3 ไม่ต้องใช้แล้ว** (เข้าถึง 100%) · 🟡 **L4-L5 ชั้นบนใช้ลิฟต์แทน** (ไม่ต้อง ramp)
- ⚠️ **ลำต้น/ใบไม้/ชิ้นประดับ (คลาส `OffPath`) ถูกตั้ง `CollisionGroup="TreeSolid"` ตอน runtime** = ลูกค้าเดินทะลุได้ (ผู้เล่นยังชนปกติ) · **บันได/กิ่ง/ราว ต้องคงชนไว้** ไม่งั้นลูกค้าตก

**หมายเหตุ:** navmesh ของ Roblox ปีนพื้นผิวชัน >~45° ไม่ได้ ("บันใดลิง" ชัน 88-89° = ปีนไม่ได้, "บันได" ลาด 0-1° = เดินได้)

---

## หลักการทั่วไป

- ใช้ทางลาดล่องหนแทนการแก้โมเดล เมื่อ navmesh เดินไม่ถึง
- ตัวเลขบาลานซ์ทั้งหมดอยู่ใน `Config` (จูนง่าย)
- คอมเมนต์โค้ดเป็นภาษาไทยตามสไตล์เดิมของโปรเจกต์