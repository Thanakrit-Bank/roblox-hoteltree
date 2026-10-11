# CLAUDE.md

คู่มือสำหรับ Claude Code เมื่อทำงานกับโปรเจกต์นี้ อ่านไฟล์นี้ก่อนเริ่มทุกครั้ง
อ่านคู่กับ `PROJECT_HANDOFF.md` (สถานะงาน + TODO + สรุปรอบล่าสุด)

**อัปเดตล่าสุด: 2026-10-11** — ตรวจเทียบเอกสารกับโค้ดใน repo ทั้งหมด (โค้ดล่าสุด = commit `2cdf5f5` · place v3940) แล้วแก้ทุกจุดที่ไม่ตรง
> ช่วง 08-30 → 10-12 มีงานใหญ่หลายชุดที่เอกสารเดิมไม่ได้บันทึก — สรุปด้านล่าง · รายละเอียดราย commit ดู `git log` (body ของแต่ละ commit ละเอียดมาก)

### 🆕 สิ่งที่เปลี่ยนตั้งแต่ปลาย ส.ค. (อ่านก่อน — ข้อมูลเก่าหลายจุดใช้ไม่ได้แล้ว)
- 🏅 **ตัดเกรด SSS (2026-10-01)** → เหลือ **8 เกรด F..SS** · `RoomDefs.MaxTier = 10` · profile migration v3 ย้ายทุกอย่างที่เป็นเกรด 9 ลงเป็น 8
- 🏠 **ห้องพักเปลี่ยนชื่อ + เพิ่มห้องคราฟ 90 แบบ** — ห้องสุ่ม = `StandardRoom1..7` (`pool="pull"`, ชื่อแสดง "Standard Room N") · ห้องโซน 90 ตัว (45 แบบ × ธรรมดา/VIP, `pool="craft"`) **ได้จากการคราฟเท่านั้น** · **มีห้อง VIP แล้ว** (id ลงท้าย `_vip`)
- 🛠️ **Blueprint Craft (M1-M9, 2026-10-02→06)** — คราฟห้องด้วยวัตถุดิบ ×10 + Item Core ×1 + เงิน · ปลดสูตรด้วย blueprint ราย zone · `RoomCraftDefs` ถูกแทนด้วย `RecipeDefs`/`RoomDesignDefs`/`BlueprintDefs`/`CoreTierDefs`
- 🌾 **วัตถุดิบ v3 (2026-09-26)** — **เลิกลานดรอปต่อแปลง** → ลานกลางลานเดียว `โซนทดสอบไอเทมดรอปทั้งหมด` (มีปุ่ม HUD วาร์ปไป) · ของดรอป = ชิ้นส่วนจริงของต้น (id = ชื่อ part) · 9 zone
- ⛏️ **Item Core (OreService, 2026-10-08)** — ขุดหิน `F..SS Stone` ในโซน `โซนทดสอบดรอป Item Core` ได้ `Core_F..Core_SS` (ใช้คราฟ)
- 🚶 **ระบบเดินลูกค้ารอบ 5-8 (ต.ค.)** — **วาร์ปที่ยอมให้มีได้มีแค่ลิฟต์** · ขาลงเดินย้อนรอยเท้าที่บันทึกตอนขึ้น (`followTrail`) แทน `walkDownReversed` · กันติดแบบใหม่ (ดู §GuestService)
- 🎲 **แท่นสุ่ม = เสนอ 4 ห้องพร้อมกัน** (`DoRoll4` + ซื้อด้วย `BuyRoomPrompt`) · **`RollUI`/`RequestRoll`/`RequestBuyRoll` ถูกลบแล้ว** · มี **pity** (`Config.Pity`)
- 🌳 **อัปต้นไม้ = เหยียบแท่น `แท่นเหยียบอัปเกรด` → popup ยืนยัน** (prompt ที่ลำต้นถูกปิด `Enabled=false`)
- 🎒 **Inventory v2 (2026-10-11)** — 2 แท็บ Rooms / Items + ปุ่ม Archive · กระเป๋า **10 ระดับ** คิดความจุเป็น "ยูนิต" · hotbar ช่องไม่จำกัด (ScrollingFrame)
- 💰 **`Config.StartingCash = IsStudio and 100B or 1000`** (2026-09-20) — 100B ใช้เฉพาะ Studio · เกมจริงเริ่ม 1,000
- 🧰 **โมดูลใหม่:** `Remotes` (`Remotes.get` + timeout), `RateLimit` (throttle remote ส่วนกลาง), `UILifecycle` (ปิด panel ตอนตาย/เกิดใหม่), `ArchiveView` (หน้า Archive)

> 🟢 **สถานะ: L1-L5 ทำงานครบ** · ห้องชั้นบนใช้ลิฟต์ (L3+) · ⚠️ **L2 ไม่มีลิฟต์** (ผู้ใช้เลือก "ปล่อยเดินอย่างเดียว")
> ⚠️ **ค่าเทสค้าง (ลบก่อนปล่อยจริง):** `DevCash_TEMP` (`/money` +500B ให้**ทุกคนในเซิร์ฟเวอร์** — มี guard แล้วแต่ยังทำงานในเกมจริงสำหรับ dev/เจ้าของเกม) · seed ห้องใน `DataService` + `DbgLoad` + แจก `FlyingCarpet` + `DebugCommands` = IsStudio-guard · `Config.TeleportToPlotOnSpawn=false` (มีผลเฉพาะ Studio)

> ☁️ **เมฆลอยสูง 800-1100 studs (สุ่มต่อก้อน)** — ผู้เล่นเดินพื้น/บนต้นไม้ (สูงสุด L5 = 430) ไม่ถูกดูด ⇒ เทส gameplay ได้เลยไม่ต้องปิดเมฆ

> 🖥️ **ถ้าเพิ่งย้ายเครื่อง:** อ่าน `PROJECT_HANDOFF.md` §0 ก่อน — มีตารางตรวจว่าไฟล์จากเครื่องเก่ามาครบไหม

## ภาพรวมโปรเจกต์

เกม Roblox แนว **Tycoon**: `ต้นไม้เก่าเเก่ เเละ โรงเเรม` (ชื่อภายใน "MANAGE tree house") · placeId `136109169657302`
- ผู้เล่นสร้างโรงแรมบน **ต้นไม้** โดยแต่ละ plot มีต้นไม้ 1 ต้น (มี 8 plots)
- อัปเกรดต้นไม้ได้ 5 ระดับ (Level 1-5) ยิ่งระดับสูงยิ่งมีช่องวางห้องมาก
- ห้องพักมี 2 แหล่ง: **สุ่มจากแท่นสุ่ม** (`StandardRoom1..7`) และ **คราฟ** (ห้องโซน 90 แบบ รวม VIP) · แต่ละห้องมีเกรด (F→SS, 8 เกรด) และระดับ (tier 1-10)
- ลูกค้า (NPC) เดินมาเข้าพัก จ่ายเงินตามรายได้ห้อง × ตัวคูณชนิดลูกค้า
- เก็บวัตถุดิบที่ลานกลาง + ขุด Item Core → คราฟห้อง
- **ภาษาในเกม: UI ที่แสดง = อังกฤษ** · **คอมเมนต์โค้ด + ชื่อ instance (ที่โค้ดใช้ค้นหา เช่น `ลำต้น` `ใบไม้` `แท่นวาปชั้นN` `แท่นสุ่มห้อง`) = ไทย (ห้ามแตะ)** · 🔑 สร้างข้อความ UI ใหม่ = เขียนอังกฤษ
  - ข้อยกเว้น: โมเดลชุดใหม่ (ห้อง/วัตถุดิบ/ประตู `Door`) ตั้งชื่อเป็นอังกฤษแล้ว — โค้ดค้นทั้งชื่อใหม่และชื่อไทยเดิม (fallback)

พัฒนาผ่าน **Roblox Studio MCP tools** (แก้โค้ด/ทดสอบใน Studio โดยตรง) แล้ว export โค้ดขึ้น git (`src/`, โครงแบบ Rojo)

---

## ⚠️ ข้อควรระวังเรื่องเครื่องมือ MCP (สำคัญมาก อ่านก่อนทำงาน)

1. **execute_luau ค้าง/timeout (4 นาที) เมื่อ return สตริงยาว** → กู้คืนด้วย `get_studio_state` (ยังตอบอยู่) แล้วลองใหม่ ใช้ `script_read` / `script_grep` / `multi_edit` เป็นช่องทางสำรองสำหรับอ่าน/แก้โค้ด (ทำงานได้แม้ execute_luau ค้าง) แบ่ง return ให้สั้น

2. **execute_luau รันในคอนเท็กซ์ module-state แยกจากเกมที่รันจริง** — `require(Module)` คืน instance ที่ cache ไว้ แต่:
   - `DataService.Get(player)` คืน **nil** (profile ไม่ share)
   - state table ของ GuestService (activeByPlot ฯลฯ) ดู**ว่าง**
   - การอ่าน **instance/workspace** (attributes, `GetBoundingBox`, `Reputation.ComputeFromPlot` ที่อ่าน plot สด) **ทำงานได้ปกติ**
   - ⇒ เทสต์ที่พึ่ง profile/state ให้ทำผ่าน gameplay จริง หรือ workspace attributes ไม่ใช่ผ่าน require
   - 🧪 ทางลัดใน Studio: `ServerStorage.DebugInvoke` (BindableFunction จาก `DebugCommands`) เรียกคำสั่ง debug ฝั่ง server ได้

3. **Server datamodel context: `Players.LocalPlayer` = nil** → ใช้ `Players:GetPlayers()[1]`

4. **ProximityPrompt: กดผ่าน `user_keyboard_input` ได้จริง** (พิสูจน์แล้ว 2026-07-23) — ที่ใช้ไม่ได้คือ `InputHoldBegin`/`PromptShown` เท่านั้น
   สูตร: `character_navigation` เข้าไปในระยะ `MaxActivationDistance` → `keyDown` → `wait` > `HoldDuration` → `keyUp`
   ```
   actions=[{keyDown F},{wait 1200ms},{keyUp F},{wait 1500ms}]
   ```
   ⚠️ อัปเกรดต้นไม้ไม่ได้ใช้ prompt แล้ว — ต้องเดินไป**เหยียบ** `แท่นเหยียบอัปเกรด` แล้วกดยืนยันใน popup

5. **console baseline ที่ไม่ใช่ error:** `DataStoreService: StudioAccessToApisNotAllowed` + `[ProfileStore]: Roblox API services unavailable` = ปกติของ Studio (ไม่มี API access) · `[GuestWalk]`/`[GuestTelemetry]` = log telemetry ของลูกค้า (ปกติ — พิมพ์ทุกครั้งที่ลูกค้าจบวงจร)

6. **execute_luau JSON encode fail กับ Color3/CFrame/Instance** → แปลงเป็นสตริงก่อน (`tostring`)

7. **Studio session หลุดบ่อย** → `list_roblox_studios` + `set_active_studio` เพื่อเชื่อมใหม่ (id เปลี่ยน)

8. **Screen capture:** `camera_position=[x,y,z]`, `look_at_position=[x,y,z]`, `capture_id=string`

9. 🔑 **`screen_capture` ไม่จับ ProximityPrompt** — prompt ที่ใช้งานได้ปกติก็ไม่ปรากฏในภาพ · **อย่าสรุปว่า prompt เสียจากภาพ** ⇒ ทดสอบด้วย `user_keyboard_input` กด E แล้วเช็คผลลัพธ์ (เช่น UI เปิดไหม) แทน

10. **execute_luau `task.wait()` ยาวเกิน ~60 วิ = timeout** → แบ่งเป็นหลายคอลล์ ถ้าต้องส่ง state ข้ามคอลล์ให้เก็บใส่ attribute บน instance (VM แยกกันทุกครั้ง)

11. **วัด FPS ฝั่ง client ผ่าน MCP ไม่ได้** — Studio throttle เป็น 15.0 เป๊ะตอนหน้าต่างไม่ focus (ทดสอบยืนยันแล้ว: เอาเมฆ 1,152 parts + NPC ออกหมดก็ยัง 15.0) ⇒ ใช้ `RunService.Heartbeat` ฝั่ง **server** วัดแทน, ปัญหา FPS ฝั่ง client ต้องให้ผู้ใช้ดูเอง

---

## 🔴 กฎเหล็กก่อนจบทุกงาน

- **ต้อง revert ค่าทดสอบ** ใน `DataService` PROFILE_TEMPLATE กลับเป็น:
  ```lua
  Plot = { Slots = {}, UnlockedSlots = Config.StartingSlots, TreeLevel = 1 }
  ```
  แล้ว **ยืนยันด้วย** `script_grep "UnlockedSlots = Config.StartingSlots, TreeLevel = 1"`
- **`Config.StartingCash = RunService:IsStudio() and 100000000000 or 1000`** — 100B = เงินเทสใน Studio ของเจ้าของเกม · 1,000 = ทุนตั้งตัวผู้เล่นจริง (แยกสองค่า 2026-09-20 หลัง 100B หลุดเข้าเกมจริง) · **ห้ามเปลี่ยนทั้งสองค่าเอง** (เปลี่ยนได้เฉพาะเมื่อผู้ใช้สั่งตรงๆ)
- **หยุด Play mode** ก่อนแก้ไฟล์ (แก้ไม่ได้ตอน Play — จะขึ้น "Edit datamodel is not available in Play mode")
- **เตือนผู้ใช้ให้กด Ctrl+S** ทุกครั้งหลังจบงาน (การเปลี่ยนแปลงจาก MCP ต้อง save เอง)
- 🔄 **เตือน "Update Repo" คู่กับ Ctrl+S ทุกครั้ง** (ผู้ใช้สั่ง 2026-08-23) — โค้ดที่แก้ผ่าน MCP อยู่แค่ในเพลส ต้อง export ขึ้น git ด้วย
  - repo: **https://github.com/Thanakrit-Bank/roblox-hoteltree** (private)
  - **วิธีอัปเดต (Claude ทำให้ได้เอง ~30 วินาที):** รัน `scripts/export_from_studio.py [root] [port=34873]` เป็น background → `execute_luau` ให้ Studio POST `{path, source}` ของทุกสคริปต์มาที่ `http://127.0.0.1:34873/write` → ปิดเซิร์ฟเวอร์ → `git add` **เฉพาะไฟล์ที่เนื้อหาเปลี่ยนจริง** (ไฟล์อื่นมักต่างแค่ line ending) → commit → push
  - **ไฟล์เพลส `place/HotelTree.rbxl` (Git LFS)** อัปเดตอัตโนมัติไม่ได้ — ผู้ใช้ต้อง `Ctrl+S` แล้ว `File → Save to File As...` ทับไฟล์เดิมเอง (จำเป็นเฉพาะตอนที่**แก้โมเดล/instance** ไม่ใช่แค่แก้โค้ด)
  - ⚠️ `ServerStorage._Backup_*` / `*_pre_m*` ในเพลส**ไม่ export** (ไฟล์ backup ใน `src/ServerStorage/` เป็นชุดเก่าที่ export ไว้ก่อนหน้า)
- หลังแก้โค้ดทุกครั้ง เช็ค `loadstring(script.Source) ~= nil` เพื่อยืนยัน compile ผ่าน
- **📋 ต้องแสดง "รายการที่ต้องทำในอนาคต" ท้ายทุกคำตอบที่จบงาน** — คู่กับการเตือน Ctrl+S เสมอ
  - อ่าน/อัปเดตรายการจริงที่ `PROJECT_HANDOFF.md` §4 (ที่เดียว เป็น source of truth)
  - ทุกครั้งที่เจอปัญหา/ไอเดียใหม่ระหว่างทำงาน → เพิ่มเข้ารายการ; ทำเสร็จ → ตัดออกพร้อมระบุว่าเสร็จเมื่อไร
  - ในคำตอบให้สรุปเป็นข้อสั้นๆ พร้อมระดับความสำคัญ (🔴 สำคัญ / 🟡 ควรทำ / 🟢 ต่อยอด)

---

## โครงสร้าง / Path สำคัญ

> repo จัดแบบ Rojo (`default.project.json`): `src/ReplicatedStorage/Modules`, `src/ServerScriptService`, `src/ServerStorage` (ทั้งโฟลเดอร์), `src/StarterGui`, `src/StarterPlayer/StarterPlayerScripts`, `src/StarterPack`, `src/Workspace` (สคริปต์มด 3 ตัว) · `.luau` = ModuleScript · `.server.luau` = Script · `.client.luau` = LocalScript

### ReplicatedStorage/Modules
- **ข้อมูลเกม:** `Config`, `RoomDefs` (เกรด), `RoomModelDefs` (ทะเบียนโมเดลห้อง), `RoomDesignDefs` (45 แบบห้องคราฟ), `SlotUpgradeDefs`, `GuestDefs`, `GuestAppearance`, `MaterialDefs`, `CoreTierDefs`, `BlueprintDefs`, `RecipeDefs`, `ShopDefs`
- **สูตร/ตัวช่วย:** `Economy`, `Reputation`, `NumberFormat`, `RoomIconBuilder`, `Remotes` (`Remotes.get(name)` รอ+warn), `RateLimit` (throttle remote ส่วนกลาง), `UILifecycle` (ปิด panel ตอนตาย/เกิดใหม่), `ArchiveView` (หน้า Archive ฝั่ง client)
- ❌ `RoomCraftDefs` **ถูกลบแล้ว** (เหลือแค่ใน `ServerStorage/_Backup_*`)

### ServerScriptService
- `Main` (Script) — require + `.Init()` ทุก service ตามลำดับ: **Data → Economy → Plot → Character → Material → Craft → Tool → Guest → Cloud → Shop → Ore** (Ore ห่อ `pcall`) · ตอนผู้เล่นเข้า: `AssignPlot` → `OnPlayerReady` ของ Economy/Material/Craft/Tool/Guest/Shop (ห่อ `safe()` ทุกตัว)
- `ProfileStore` (ModuleScript) — ระบบเซฟ (third-party)
- `DebugCommands` (Script, **Studio-only** — `return` ทันทีถ้าไม่ใช่ Studio) — `/setcash /givemat /mats /givebp /bpdrop /snap /craft /recycle /bag /fillitems` + `ServerStorage.DebugInvoke` + `_G.DebugCommands`
- `DevCash_TEMP` (Script) — ⚠️ `/money` +500B ให้ผู้เล่น**ทุกคน** · guard = Studio หรือ `DEV_IDS` หรือ `game.CreatorId` · **ยังทำงานในเกมจริง → ลบก่อนปล่อย**
- `Services/` — `DataService`, `PlotService`, `GuestService`, `EconomyService`, `CharacterService`, `MaterialService`, `OreService`, `CraftService`, `CraftRoll`, `ToolService`, `CloudService`, `ShopService`
  - ทุก service เป็น ModuleScript ที่มี `.Init()` (บาง service มี `.OnPlayerReady`) · `CraftRoll` = ตัวสุ่มผลคราฟล้วน (ไม่มี Init)
  - 🏪 **`ShopService`** — ร้านค้า (`ShopDefs`) + กระเป๋า (`Config.BagLevels`) · **ยาถือแล้วคลิกใช้ได้** (`Tool.Activated` → `ShopService.UseItem`) · `StackCap` (= `BagLevels[].cap` = 9999) · **`SlotCap = math.huge`** (ช่องพกไม่จำกัด — ฟิลด์ `slots` ไม่ถูกใช้แล้ว) · **`ItemUnits/ItemCap/FreeUnits`** = ความจุแท็บ Items เป็นยูนิต (วัตถุดิบ+ไอเทมร้าน · ไม่นับห้อง) · `HarvestMultiplier` (จอบ/ขวาน ถือมือขวาหรือ off-hand ก็ได้) · ShopSync โดน rate-limit จะส่งซ้ำให้ 1 ครั้งหลัง 1 วิ · UI = `StarterGui.ShopUI` · effect ฝั่ง client = `StarterPlayerScripts.ShopEffectsController`
  - **`CharacterService`** — fall damage + **safe zone = box ตามแท่น `Plot1..8`** (`|pos-marker|<=Size/2`) · ในโซน = ไม่ fall damage + stamina ไม่จำกัด · fallback รัศมี `SafeZoneRadius` (270) ถ้าหา marker ไม่เจอ

### ServerStorage
- `PlotModels/Hotel Tree Level 1..5` — **template** ต้นไม้ (โคลนไปสร้าง plot)
- `Animations.OffHandHold` (ท่าถือมือซ้าย), `ItemDropModels` (เทมเพลตของดรอป — สร้างตอน Init), backup ต่างๆ (`_Backup_*`, `RoomModels_OLD_candy`)
- `RoomPlaceHandler` (LocalScript เก็บไว้เฉยๆ)

### workspace
- `Hotel Tree Level 1..5` — **โมเดลต้นฉบับที่ผู้ใช้อัปเดตเอง** (ต้อง re-sync เข้า ServerStorage เมื่อผู้ใช้แก้)
- **`พื้นที่เล่น` (Model)** — แท่น `Plot1..8` (Union 500×500) = ตำแหน่งวาง Hotel Tree · `PlotService.Init` อ่าน XZ + ผิวบน · **โรงแรมหันหน้าเข้ากลางแมพ** (centroid ของ Plot1-8) **snap 90°** ผ่าน `HotelFaceAngle` attr
- **`Hotel Room`** — ต้นฉบับห้องทั้งหมด: `"Pull Room"` (StandardRoom1..7 · fallback ชื่อเก่า `"Standard Room"`) · `"Craft Room".<zone>.Room|"VIP Room".<src>` (ห้องโซน 90 ตัว)
- **`Hotel Material`** — `"Base Drop"/<zone>` (ต้นเก็บวัตถุดิบ) · `"Item Drop"/<zone>` (ชิ้นส่วนที่ดรอป) · `"Core Material"."Stone Core"` (หิน F..SS Stone)
- **`โซนทดสอบไอเทมดรอปทั้งหมด`** (Part 200×200) — **ลานเก็บวัตถุดิบกลางลานเดียวของทั้งเกม** · **`โซนทดสอบดรอป Item Core`** — โซนหิน Item Core
- **`ตำแหน่งวางโมเดลต่างๆ`** — โมเดลต้นแบบที่ clone ลงทุก plot (ดู §PlotService)
- `Plots` — สร้างตอน **runtime** โดย `PlotService` (ไม่มีใน Edit mode) · `Clouds` — สร้างโดย CloudService

### ReplicatedStorage/RoomModels (เติมตอน runtime โดย `PlotService.syncRoomModels`)
- **ห้องสุ่ม 7 ตัว `StandardRoom1..7`** (`pool="pull"`, displayName "Standard Room N") — migration v2 แปลงชื่อเดิม `ห้องพักธรรมดา-N` ให้แล้ว
- **ห้องคราฟ 90 ตัว** สร้างจาก `RoomDesignDefs` (45 แบบ = 9 zone × 5 ต้น · ธรรมดา + VIP) · id = `<Zone>_<Tree>` / `<Zone>_<Tree>_vip` (เช่น `Sweet_CandyTree_vip`) · `pool="craft"` · `RoomModelDefs.ByDesign[designId] = {normal, vip}`
- `RoomModelDefs.RandomId(filter)` — แท่นสุ่มเรียก `{pool="pull"}` เสมอ ⇒ ห้องโซนได้จากคราฟเท่านั้น · `FindModel(id)` fallback: `RS.RoomModels` → `Hotel Room."Craft Room"...` / `"Pull Room"`
- ชิ้นในโมเดลที่โค้ดค้นหา: **ประตู** = `DOOR_CANDIDATE_NAMES = {"Door","ประตู","DoorsideOrange","ส้มหน้าประตู"}` (หาทิศประตู · `Door`/`ประตู` ถูกตั้ง `CanCollide=false` ตอน clone)
- ✅ **มีห้อง VIP แล้ว** (45 ตัว · `GuestService.padIsVip` = id มี `_vip`)

### StarterGui (ทุก controller = LocalScript · UI แสดงเป็น**อังกฤษ**)
- `HUD/HUDController` — `CashPanel`(บนกลาง), `Toast`, panel info **ฝั่งซ้าย** (`ReputationPanel`/`GuestPanel`/`QueuePanel`) + ปุ่ม **"🧭 Teleport to my plot"** (`RequestTeleportToPlot`) และ **"🌳 Go to gathering yard"** (`RequestTeleportToGatherZone` → ลานกลาง)
- `InventoryUI/InventoryController` — **Inventory v2** · ปุ่ม "🎒 Inventory" **ฝั่งขวา** + **กด B เปิด/ปิด** · **2 แท็บ: Rooms / Items** (Items = วัตถุดิบ + ไอเทมร้าน) · แบ่ง stack 99/ช่อง · แถบความจุกระเป๋า (ยูนิต) · ปุ่ม **"📚 Open Archive"** (`ArchiveView`) · drag ลง hotbar
- `HotbarUI/HotbarController` — **ช่องไม่จำกัดใน ScrollingFrame** + ช่อง `OffHand` ซ้ายสุด (อยู่นอก scroll) · **ล้างช่องที่ไม่มี Tool จริง** · ไอคอนห้อง = `displayName` · ไอคอนไอเทมร้าน/พรม = โมเดลจริง (`RoomIconBuilder.CreateShop`)
  - 🎒 **ผู้เล่นจัดช่องเอง** — `ToolService.Refresh` ยึด **`profile.Carried`** + `profile.SeenItems` · เติมช่องให้เฉพาะไอเทมที่เพิ่งได้มาใหม่ · remote **`RequestCarryItem(addKey, removeKey)`** → `ToolService.SetCarried` · ลากออกนอกบาร์ = เลิกพก (ของยังอยู่ในคลัง)
  - 🏷️ **`ShopDefs.tags` = `passive` / `active`** — เช็คด้วย `ShopDefs.HasTag(id, ShopDefs.PASSIVE)` **ห้ามกลับไปเดาจาก `kind`**
  - 🤚 **ช่อง off-hand (มือซ้าย)** รับเฉพาะ tag `passive` · โมเดล weld ติด `LeftHand` (ไม่ใช่ Tool) ⇒ effect passive ทำงาน แต่กดใช้ไม่ได้ · `profile.OffHand` + attr `OffHandItem` + remote `RequestOffHand` · ไม่กินความจุกระเป๋า
  - 🔴 **เทส Tool ที่กดใช้ ต้องคลิกด้วย `user_mouse_input`** — `Tool:Activate()` จากสคริปต์ client ทำให้ `Activated` ยิง **2 ครั้ง** ฝั่ง server
- `CraftUI/CraftController` — UI คราฟห้องแบบใหม่ (M6 · `RequestCraftRoom`) · ⚠️ คอมเมนต์หัวไฟล์ยังเขียนว่า "ยัง Enabled=false" แต่ตัวนี้ใช้งานจริงแล้วตั้งแต่ v3741
- `RoomManageUI` (อัป tier / ทิ้งห้อง `RequestDiscardPlacedRoom` / ขาย), `TreeUpgradeUI` (popup ยืนยันอัปต้น — `ShowTreeUpgrade`/`ConfirmTreeUpgrade`), `ElevatorUI`, `StaminaUI`, `GuestUI` (checkout pop-up), `ShopUI` (ร้าน + popup อัปเกรดกระเป๋า), **`RollerUpgradeUI`** (popup อัปเกรดแท่นสุ่ม)
- ❌ `RollUI`/`RollController` **ถูกลบแล้ว** (2026-09-19/23) — การสุ่มทำบนแท่น 3D ในโลก
- 🎲 **อัปเกรดแท่นสุ่มห้อง** — กด E ที่ชิ้น `ปุ่มอัปเกรด` · `Config.RollerLevels` 5 ระดับคุม **luck** (`weight × luck^(grade-1)`) · `Economy.Roll(RoomDefs, luck)` · `profile.RollerLevel`

### StarterPlayer/StarterPlayerScripts
- `RoomStatusController` — แถบสถานะห้อง (BillboardGui) · ฟัง `SyncGuests`+`SyncReserved`
- **`RoomGradeFxController`** — effect บอกเกรดห้องบน SlotPad (ย้าย `AuraRing` มาทำฝั่ง client แล้ว — M8 s6)
- `ShopEffectsController` — effect คบเพลิง/เชือก/ยาความเร็ว (`BuffGui`)
- `DevCashClient` — ฝั่ง client ของ `/money` (ลบคู่กับ `DevCash_TEMP`)

### StarterPack
- `FlyingCarpet` (Tool พรมบิน) — แจกเป็นไอเทมในคลังผ่าน `ToolService.giveTestCarpet` (**Studio-only**) · `ShopDefs` entry `hidden=true` + `readyTool=true`

---

## Config หลัก (ค่าปัจจุบัน, ปรับได้ทั้งหมด — ดูฉบับเต็มที่ `src/ReplicatedStorage/Modules/Config.luau`)

```lua
-- Plots / Tree
Config.PlotCount = 8
Config.StartingSlots = 3
Config.PlotSpacing = 540               -- รองรับ L5 (กว้าง 460) + ช่องเดิน 80
Config.StartingCash = RunService:IsStudio() and 100000000000 or 1000  -- Studio 100B / เกมจริง 1,000 (ห้ามแก้เอง)
Config.SellRefundRate = 0.5
Config.IncomeGrowth = 1.15 ; Config.UpgradeGrowth = 1.18 ; Config.UpgradeCostMul = 0.6   -- เส้นโค้ง tier (Economy อ่าน)
Config.TreeUpgradeCosts = { [2]=250000, [3]=25000000, [4]=500000000, [5]=10000000000 }
Config.TreeUpgradeRepReq = { [2]=80, [3]=400, [4]=1200, [5]=3000 }
Config.SlotsPerTreeLevel = { [1]=6, [2]=15, [3]=33, [4]=42, [5]=66 }

-- Reputation (model B: คำนวณจากสถานะปัจจุบัน) — ทุกค่า "ปรับได้อิสระ"
Config.ReputationRoomBase = 2          -- rep/ห้อง = base * grade^2 * tierMult
Config.ReputationTierFactor = 0.5      -- แต่ละ tier +50% (tier 1→10 = ×5.5)
Config.ReputationTreeBonus = { [1]=0, [2]=60, [3]=200, [4]=500, [5]=1200 }
Config.ReputationRefScale = 100        -- rep 1 "ขั้น"; ขั้นถัดไป 300, 700, 1500, 3100, 6300...
Config.ReputationSpawnPerDouble = 0.22 -- ทุกขั้น spawn เร็วขึ้น +22%
Config.ReputationSpawnMax = 4.0
Config.ReputationAffinityDoublings = 10
-- (ReputationCapBase/CapPerDouble/CapMax ถูกลบแล้ว 2026-09-19 — แทนด้วย GuestBudget*)
-- 🔑 หมุดจูน: โรงแรมเต็มสูบ (66 ห้อง SS tier10 + ต้น L5) = 66×2×8²×5.5 + 1,200 = rep 47,664 ≈ 8.9 ขั้น

-- งบลูกค้าต่อแปลง — ดู Reputation.GuestBudget
Config.GuestBudgetBase = 6 ; Config.GuestBudgetPerDouble = 6 ; Config.GuestBudgetMax = 60   -- ×8 แปลง = 480
Config.GuestTargetOccupancy = 0.85
Config.GuestTypeShareMax = 0.35
Config.GuestInRoomByTree = { [1]=0.52, [2]=0.26, [3]=0.60, [4]=0.58, [5]=0.51 }  -- วัดจริง 2026-08-20 (ห้องจริง tier 1)
Config.GuestStayByTree = { [1]=1.0, [2]=1.15, [3]=1.35, [4]=1.6, [5]=1.85 }

-- Offline income
Config.MaxOfflineSeconds = 8 * 60 * 60
Config.OfflineMaxOccupancy = 0.9

-- Guest pipeline
Config.GuestPipelineLeadByTree = { [1]=12, [2]=16, [3]=20, [4]=26, [5]=34 }
Config.GuestPipelineLead = 15
Config.GuestPipelineWaitMax = 90       -- ยังใช้อยู่ (PIPELINE_WAIT_MAX): รอหน้าห้องเกิน → ปล่อยจอง + กลับเข้าคิว

-- เจรจา (ลูกค้า class vip ที่ fallback=negotiate)
Config.NegotiateBaseChance = 0.05 ; Config.NegotiatePerGrade = 0.06 ; Config.NegotiateMaxChance = 0.9  -- เกรด1≈11% เกรด8≈53%

-- วัตถุดิบ
Config.MaterialRespawn = 8
Config.MaterialDropWeights = { 45, 30, 15, 7.5, 2.5 }   -- จำนวนต่อของดรอป 1-5 แบบถ่วงน้ำหนัก (Config.RollMaterialDropAmount)
Config.MaterialDropLifetime = 60
Config.HarvestAreaPerItem = 500 ; Config.HarvestMaxPerPlot = 64   -- 64 = เพดานของ "ลานกลาง" (ไม่ใช่ต่อแปลงแล้ว)
Config.HarvestMinSpacing = 8
Config.OffHandHoldAnimId = "rbxassetid://90148861923841"

-- แท่นสุ่ม
Config.RollerLevels = { {luck=1.00,cost=0}, {1.12,150K}, {1.24,3M}, {1.36,60M}, {1.50,1.2B} }
Config.Pity = { threshold = 40, rareGrades = {"SS"}, bonusPerRoll = 0.05 }   -- การันตีที่ 80 ครั้ง · ตัวนับ profile.RollsSinceRare

-- กระเป๋า (10 ระดับ · Inventory v2)
Config.BagLevels = { {cap=9999, slots=3, units=100, cost=0}, ... {cap=9999, slots=5, units=1500, cost=400B} }
--   units = ความจุรวมแท็บ Items (100/150/200/300/400/550/700/900/1200/1500) · cap ต่อชนิด 9999 · slots ไม่ถูกใช้แล้ว

-- Fall / Safe zone / Sprint
Config.SafeFallDistance = 16 ; Config.FallDamagePerStud = 4 ; Config.SafeZoneRadius = 270
Config.TeleportToPlotOnSpawn = false   -- 🧪 ตอนนี้ false (มีผลเฉพาะ Studio)
Config.WalkSpeed = 18 ; Config.SprintSpeed = 30 ; Config.MaxStamina = 100

-- Clouds
Config.CloudCount = 128
Config.CloudHeightMin = 800 ; Config.CloudHeightMax = 1100
Config.CloudSpeed = 6
Config.CloudAreaMinX = -2600 ; Config.CloudAreaMaxX = 600
Config.CloudAreaMinZ = -6800 ; Config.CloudAreaMaxZ = -3400
Config.CloudGrabTime = 1.5 ; Config.CloudHoldTime = 1.5
Config.CloudRadiusXZ = 30 ; Config.CloudRadiusY = 15 ; Config.CloudReleaseCooldown = 3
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
- `PROFILE_TEMPLATE.Plot = { Slots = {}, UnlockedSlots, TreeLevel }` · `Slots[slotId] = { grade, tier, modelId }`
- ฟิลด์อื่น: `Cash`, `CashFrac`, `RoomItems`, `Inventory`, `ShopItems`, `BagLevel`, `RollerLevel`, `RollsSinceRare`, `Carried`, `SeenItems`, `OffHand=false`, `Learned` (เริ่ม `{bp_zone_Sweet=true}`), `Blueprints`, `CraftStats={Rooms,Vip,Recycled}`, `Version`
- **`SCHEMA_VERSION = 5`** — migration: v2 ชื่อห้อง `ห้องพักธรรมดา-N`→`StandardRoomN` · v3 ตัด SSS (เกรด 9→8 รวมจำนวน) · v4 ล้างห้อง/blueprint ทั้งหมด (คง UnlockedSlots/TreeLevel) + Duckdilion→Duckdelion · v5 blueprint ในกระเป๋า → `Learned` + แจ้งเตือนครั้งเดียว
- **Blueprint API:** `HasLearned`, `BlueprintCount`, `LearnBlueprint`, `LearnNotice`, `CraftBook` (`AddBlueprint/UseBlueprint/DiscardBlueprint` เหลือเป็น shim)
- 🧪 **Studio-only seed** ตอน Load: `8_StandardRoom1` ≥66 · เกรด 1-7 อย่างละ ≥1 · `1_StandardRoom1` 150 · test seam `DataService._QA` (+ `_QA.LoadFromStore` Studio-only)
- `DataService.Get(player)` → profile (⚠️ คืน nil ใน execute_luau context)

### PlotService — ต้นไม้ + ช่องห้อง + แท่นต่างๆ
- `buildTreeAndPads` / `rebuildTreeForLevel` / `UpgradeTree` / `AssignPlot` / `ReleasePlot`
- โคลน template → align bottom → แปลง room1..maxSlots เป็น `SlotPad` (attr: `SlotId`, `Grade`, `Tier`, `ModelId`, `Locked`, `FaceAngle`)
- **วางห้อง:** จัดกลาง bbox ของโมเดลบน pad (XZ) + มุมต่ำสุดแตะ pad · footprint สูงสุด 32 · ขยาย +0.8%/tier
- **ทิศประตู:** `computeDoorAngle` ใช้ LookVector ของชิ้นประตู (ถ้าขัดกับตำแหน่งประตูบนผนังเกิน 90° → เชื่อตำแหน่ง) snap 90° · ปรับราย pad ด้วย **`FACE_ROTATE[level][slot]`** (delta จาก auto · ทั้งหมด `-math.pi/2`: L3 s6 · L4 s6,19,25,30,42 · L5 s6,9,19,25,30,42) · `FACE_OVERRIDE` เหลือเป็นตารางว่าง (dead code) **ห้ามกลับไปใช้**
- **`UpgradeTree` เช็ค 3 เกณฑ์:** (1) ปลดช่องครบระดับปัจจุบัน (2) เงิน (3) ชื่อเสียง — หักเงินแล้ว rebuild พังจะคืนเงิน · เรียก `GuestService.ResetPlot` ก่อน rebuild + `RepositionReceptionist` หลัง rebuild
  - **ทางเข้า UI:** เหยียบ `แท่นเหยียบอัปเกรด` ใน `UpgradeStand` (โมเดล `เเท่นอัปเกรดต้นไม้ N` ตามระดับ) → `ShowTreeUpgrade` popup → `ConfirmTreeUpgrade` · `TreeUpgradePrompt` ที่ลำต้นยังสร้างแต่ `Enabled=false`
- **`ReleasePlot`** → `ResetPlot` + `rebuildTreeForLevel(plot, {}, 1)` (คืนต้นเป็น L1)
- **แท่นสุ่ม (`DoRoll4`):** สุ่ม 4 ห้องจาก pool `pull` ขึ้นแท่น `แท่นแสดงห้อง 1-4` · ซื้อด้วย `BuyRoomPrompt` (hold 0.5 วิ) → เข้า `RoomItems` · `rollBusy` lock ระหว่างอนิเมชัน ~3.7 วิ · pity (`Config.Pity`) นับต่อการ์ด
- **ขาย/ทิ้ง:** ห้องสุ่ม (pull) **ขายไม่ได้** (`NOT_SELLABLE`) · `RequestDiscardPlacedRoom` (M7) ทิ้งห้องที่วางแล้วได้ทุกชนิด (ได้เงิน 0)
- **`syncRoomModels`/`syncCraftRooms`** (ต้น `Init`) — clone ห้องจาก `workspace."Hotel Room"` เข้า `RS.RoomModels` (ดู §RoomModels)
- 🏪 **โมเดลจากโฟลเดอร์ `ตำแหน่งวางโมเดลต่างๆ` → clone ลงทุก plot** (`cloneRef` ใน `Init` เก็บเป็น template → `placeFolderModel` ใน `createPlot`) · `findWs(name)` หาโมเดลแบบทนต่อการจัดโฟลเดอร์ (ลูกตรง → ค้นลึก)
  - `จุดสุ่มห้อง`(-126,-166) — `cloneRef("จุดสุ่มห้อง") or cloneRef("แท่นสุ่มห้อง")` · **instance ใน plot ยังชื่อ `แท่นสุ่มห้อง`** · ชิ้นข้างใน: `ปุ่มสุ่ม` `แท่นสุ่ม` `แท่นแสดงห้อง 1-4` `ปุ่มอัปเกรด` `คอร์` `ฐาน`
  - `แท่นคราฟไอเทม`(116,-166) · `เเท่นอัปเกรดต้นไม้ 1..5`(78,-78 · หมุนตาม yaw ของตัวที่ 5) · `Teleport`(-78,-78) · `Shop`(-150,-82) · `ที่อัปเกรดกระเป๋า`(-139,-108)
  - ❌ `จุดทดสอบดรอปวัตถุดิบ` (ลานต่อแปลง) + `DropPadRef` **เลิกใช้แล้ว** (2026-09-26) — ลานกลาง `โซนทดสอบไอเทมดรอปทั้งหมด` ถูก anchor ตอน Init แทน
  - ⚠️ **แก้ pivot ของโมเดลในโฟลเดอร์ = ต้องวัด offset ใหม่** · 🔑 offset = ตำแหน่งจริงในโฟลเดอร์ เทียบ center ของ union `Plot`
  - ⚠️ **`placeFolderModel` ต้องนับ `vis` ตัวเองด้วย ไม่ใช่แค่ `GetDescendants()`** — บางตัวเป็น BasePart/Union เดี่ยว (`ที่อัปเกรดกระเป๋า`) · การ anchor template ตอน `cloneRef` ต้องเช็ค `IsA("BasePart")` ด้วย
- **วาร์ปผู้เล่น:** `teleportCharToPlot` (ชื่อเก่า `teleportToPedestal`) วางผู้เล่น 3.5 studs หน้าโต๊ะคราฟ (`CraftPrompt`) หันเข้าโต๊ะ → fallback กึ่งกลางแท่นสุ่ม/โต๊ะคราฟ → Pedestal · `RequestTeleportToPlot` (debounce 2 วิ) · `RequestTeleportToGatherZone` (หาจุดยืนบนลานกลางที่ไม่มี ResourceNodes ใน 6 studs)
- **ลิฟต์ (`setupTeleportStand`)** สร้างเฉพาะ level ≥ 3 · ลูกค้าไม่ชนกันเอง (collision group `Guests`)
- **`applyGuestPathModifiers(tree)`** (เรียกใน `buildTreeAndPads` ทุกครั้ง) — classify ชิ้นต้นไม้:
  ราว/รั้ว (ขึ้นต้นชื่อ)→`Railing`800 · ลำต้น/ใบไม้/ชิ้นประดับ→`OffPath`50 · **บันได/ทางเดิน/สะพาน→cost1** · **กิ่ง/แกน/เเกน→`Branch`10** (ข้าม room#/SlotPad/EdgeCost/GuestRamp/Base) · idempotent
  - **`CollisionGroup="TreeSolid"` เฉพาะชิ้นชื่อ `ลำต้น`/`ใบไม้`** (ลูกค้าทะลุ ผู้เล่นยังชน) · ที่เหลือ reset เป็น `Default`
  - 🔥 **ห้ามผูก TreeSolid กับ `cls == "OffPath"`** — เคยกวาด `แท่นวาปชั้นN` (จุดจอดลิฟต์) + `ฐาน` เข้าไป → ลูกค้าตกทันทีหลังขึ้นลิฟต์ (แก้ 2026-08-20) · บันได/กิ่ง/ราว/แท่นวาป **ต้องคงชน**
- 🚫 **ทางแก้ "ลูกค้าตกจากขอบ" ที่ลองแล้วและถอดออกทั้งคู่ (2026-08-21) — อย่าเสนอซ้ำโดยไม่มีข้อมูลใหม่:** fall guard (A/B ไม่ต่าง) · ราวกันตกล่องหน GuardRails (ไม่ลดการตก, 507 parts/ต้น) · การตกครึ่งหนึ่งเป็นขาลงหลังจ่ายเงินแล้ว ⇒ ไม่กระทบรายได้
- **`makeEdgeStrips(pad, parent)`** — EdgeCost strips (CanCollide=false, CanQuery=true, Transparency=1, `NoDrop`) **3 ด้าน/pad เว้นด้านประตู** (4 ด้านเฉพาะเมื่อ pad ไม่มี FaceAngle) · ลบ EdgeCost ที่ bake ใน template ก่อน · **ไม่แตะ GuestRamp** · parent เข้า `Slots` folder

### GuestService — ลูกค้า NPC + reputation spawn
- state: `guestsByPlot`, `activeByPlot`, `receptionQueue`, `reservedByPlot`, `guestModels[gid]` (`queueByPlot` ต่อห้องเหลือแต่ชื่อ ไม่ถูกเติมแล้ว)
- guest models ชื่อ `Guest_G<n>`, attr `OwnerPlotIdx` + `GuestType` + `GuestClass` + `UsedRealAvatar` + attr `Phase` (`1-stair`, `2-elev`, `3-walkUp`, `3c-enter`, `4-wait`, `5-in`, `6-out`, `7-exit`) + ตัวนับ telemetry (`TeleportCount`, `UnstuckCount`, `LiftCount`, `ExitRepathCount` …)
- **อวตาร (CEO 11c):** ชนิดที่ class ไม่ใช่ `vip` → ใช้อวตารผู้เล่นจริง 50% (ที่เหลือใช้ `PALETTES`) · class `vip` ใช้ `PALETTES` เสมอ · ล้างฟิลด์ animation + ลบ `Animate` script แล้วเล่น idle/walk เอง
- **master spawn loop** (per-plot, ตาม reputation) — จองโควตางบก่อน yield สร้างอวตาร · ชนิดที่ถึงคิวเรียงตามเวลารอ · งบเต็มไม่รีเซ็ตตัวจับเวลาของชนิดนั้น
- **`walkTo`:** `AgentRadius=2.0` `AgentHeight=5` `AgentCanJump=true` `WaypointSpacing=6` `Costs={Railing=800, Branch=10, OffPath=50, NoDrop=300}` · ⚠️ `Railing` **ห้ามเป็น `math.huge`** (L2 เหลือ 3/15, L3 8/33)
  - 🔑 **reachRadius วัดแนวราบ (XZ)** (3 · waypoint สุดท้าย 2.5) — **ห้ามเปลี่ยนกลับเป็น 3D** (เดินยึกๆยักๆ)
  - **กันติด:** ไม่คืบ **4 วิ** → กระโดดไปทาง waypoint ปัจจุบัน สูงสุด `JUMP_TRIES=3` ครั้ง (ห่าง ≥2 วิ) → ยังติด = **`unstuckTo`** ย้าย HRP ไป waypoint ปัจจุบัน +3 · **edge probe (A1):** ยิง ray 4 ทิศรอบตัว ถ้าอยู่ริมขอบในขาออก (`6-out`/`7-exit`) ข้ามการกระโดดไป unstuck เลย (ขาขึ้นยังกระโดด แต่นับ `EdgeJumpSkippedUp`)
  - **หา path ไม่ได้:** retry ทุก 0.6 วิ · ครั้งที่ 4-5 กระโดดไปทางเป้า+รอ 2 วิ · ครั้งที่ 6 คืน `false` ให้ caller วนใหม่ (**ไม่ fade/Destroy แล้ว**)
  - ❌ teleport ตอนกระโดดครบ 15 ครั้ง / 90 วิ **ถูกลบแล้ว** — 🔑 **นโยบาย (รอบ 5, ต.ค.): วาร์ปที่ยอมได้มีแค่ลิฟต์**
- **WalkSpeed 16** ขาขึ้น · **12** ขาออก/ขาลง · คู่รัก (partner) 18 · **`AutoJumpEnabled=false`** · ฟิลด์ `walkSpeed` ใน GuestDefs **ไม่ถูกอ่าน**
- **จุดฐาน:** `groundAtLocal(plot, lx, lz)` (raycast จาก local offset หมุนตาม `HotelFaceAngle`) + `stairFootLocal(plot)` (หาตีนบันไดจริงต่อต้น · fallback (16,-93)) · พนักงาน = ตีนบันได + `RECEP_SIDE=29`/`RECEP_AHEAD=7` · หน้าบันได = ตีนบันได + `STAIRFRONT_AHEAD=20` · จุดเกิด/ทางออก = local (`SPAWN_ALIGN=16`, `-SPAWN_EDGE=-180`) · ❌ `scanClearGround` ไม่มีแล้ว
- 🚪 **ขาเข้า:** เช็คอิน → `walkToPadFront` (`3-walkUp` เดินไปหน้าห้อง · ชั้นสูงใช้ลิฟต์ ตาม `guestElevatorPlan` threshold -50) → `3c-enter` **`walkStraight` เข้ากลางห้อง** (ถ้าไม่ได้อยู่ฝั่งประตูจะ `walkTo` ไปฝั่งประตูก่อน · ไม่มีวาร์ปจัดแนว) → ต้องผ่าน `isAtRoomCentre` ถึงจะเช็คอิน (ไม่จำกัดรอบ · ทุก 3 รอบที่ไม่ถึง respawn ที่ประตู/จุด trail ใกล้ pad — `CentreRespawnCount`) → `enterRoom` fade อย่างเดียว (**ไม่วาร์ป**)
- 🚪 **ขาออก:** `exitRoom` คง XZ เดิม แค่ snap Y กับผิว pad → **`walkOutOfRoom`** (`walkStraight` ทะลุประตูออก) → **`walkExit` → `followTrail`** = เดินย้อน**รอยเท้า (breadcrumb)** ที่บันทึกตอนขึ้น (`startTrail`: ทุก 3 studs, cap 400, ตัด loop, แยก segment หลังขึ้นลิฟต์ · A2: crumb ใกล้ขอบเลื่อนเข้าพื้นแข็ง 2 studs/ทิ้ง) · ตก/หลุด trail → re-path ด้วย `walkTo` · ล้ม 3 รอบ → respawn ที่ crumb ใกล้สุด · จบเมื่อถึงทางออกภายใน `EXIT_REACH=14` · ❌ `walkDownReversed` ยังมีในไฟล์แต่**ไม่มีใครเรียก**
  - `followTrail` แยก "ตกจริง" (ΔY ≤ -10 ใน 0.2 วิ หรือลอย ≥0.2 วิ) ออกจากการเดินลงทางลาด
  - `leaveWithoutRoom` (เจรจาไม่สำเร็จ ฯลฯ) ใช้ `walkExit` เดินกลับเหมือนกัน
- 💕 **คู่รัก (`spawnPartner=true`)** — partner เดินตามรอยเท้าตัวหลัก (B-k2) · หยุดรอที่ประตู (`PartnerHold`) ระหว่างตัวหลักอยู่ในห้อง · ขึ้นลิฟต์พร้อมกัน · **ไม่นับใน `activeByPlot`** (2 ตัวละคร = ลูกค้า 1 คน)
- **pipeline จองห้อง (P1)** — reception เลือก `directFree` (ว่างจริง) ก่อนเสมอ แล้วค่อย `directSoon` (คนในห้องเหลือ `checkoutAt-now <= pipelineLead(plot)`) · ⚠️ ถึงแล้วคนเก่ายังไม่ออก **รอจน `guestsByPlot[slot]` ว่างก่อนเขียน entry** (ห้ามเขียนทับ) · รอเกิน `PIPELINE_WAIT_MAX` (= `Config.GuestPipelineWaitMax` 90 วิ) → ปล่อยจอง + กลับเข้าคิว
- **cap นับที่ `activeByPlot` ที่เดียว (P3)** — ครอบทั้งวงจรชีวิต อย่าเรียก `cleanupActive()` ตอนเข้าห้อง และอย่าบวก `guestsByPlot` ซ้ำ
- **checkout:** `EconomyService.AddCash` + ส่ง `IncomePerSec` (dl-016/017)
- `ResetPlot(plot)` — กวาดลูกค้าทุกคนของ plot ผ่าน `OwnerPlotIdx` + recreate receptionist · `RepositionReceptionist(plot)` ย้ายตัวเดิม (lock + double-check กันซ้อน)
- `DbgLoad` (remote สร้างเฉพาะ Studio · dl-018) — วางห้อง `8_<modelId>` ผ่าน `PlotService.RequestPlaceRoom` จริง
- sync reputation ไป client ผ่าน `SyncData:FireClient(player, {Reputation=rep})`

### EconomyService
- passive income tick **ปิดแล้ว** — เงินเข้าตอน checkout (`AddCash`) · `AddCash` เก็บเศษใน `profile.CashFrac` + ปฏิเสธ NaN/inf/ติดลบ
- **offline income** = `fullRate × occupancy × avgPay` · `occupancy = clamp(GuestBudget × InRoomFraction / rooms, 0, OfflineMaxOccupancy)` · `avgPay` ถ่วงด้วย 1/spawnInterval (cap ต่อชนิดตาม TypeShareCap, ใช้ `payStandard`) · เพดาน 8 ชม. · แจ้ง "Welcome back" ตอนเข้าเกม

### Reputation — model B
- `RoomRep(grade, tier)` = base × grade² × (1+(tier-1)×tierFactor) · `TreeRep(treeLevel)`
- `ComputeFromPlot(plot)` = Σ RoomRep + TreeRep — **อ่าน plot สด + cache weak-key** · `Invalidate(plot)` เรียกที่ วาง/อัป tier/ขาย/rebuild
- `Doublings(rep)` = log2(1 + rep/RefScale) · `SpawnMult`, `AffinityMult`
- **`GuestBudget(rep, roomCount, treeLevel)`** = `min(repCeil, need)` · `need = roomCount × GuestTargetOccupancy / InRoomFraction(lv)` · `TypeShareCap(budget)` · `InRoomFraction(lv)` · `RoomCountFromPlot(plot)` (cache ร่วม)
- ❌ `GuestCap` **ถูกลบแล้ว** (2026-09-18)
- **จุดฉีด decoration ในอนาคต = `ComputeFromPlot` จุดเดียว**

### GuestDefs — 7 ชนิดลูกค้า
`payStandard`/`payVip` (จ่ายตามคลาสห้อง) · `class`="any"/"vip" · `fallback` (class vip): `direct` (รับห้องธรรมดาเกรด ≥ `stdMinGrade`) / `negotiate` (สุ่มเข้าห้องธรรมดา)

| ชนิด | เกรด | class/fallback | pay(std/vip) | stay | minRep | affinity | interval |
|---|---|---|---|---|---|---|---|
| Backpacker | 1-3 | any | 0.7/1.0 | 12-20 | 0 | 0.9 | 6 |
| Regular (`normal`) | 1-8 | any | 1.0/1.0 | 18-30 | 0 | 1.0 | 8 |
| Business | 3-8 | any | 1.2/1.5 | 90-150 | 100 | 1.15 | 30 |
| Couple | 2-8 | vip/direct(std≥2) · `spawnPartner` | 1.5/2.0 | 60-90 | 200 | 1.3 | 22 |
| VIP | 2-8 | vip/negotiate | 2.0/3.0 | 25-45 | 400 | 1.5 | 18 |
| Premium | 6-8 | vip/negotiate (+0.25) | 3.0/4.0 | 40-70 | 1500 | 1.8 | 35 |
| Celebrity | 7-8 | vip/**direct(std≥7)** | 4.0/8.0 | 40-60 | 3000 | 2.2 | 60 |

- ⚠️ ฟิลด์ `weight` และ `walkSpeed` **ไม่ใช้** · ความถี่จริง = `spawnInterval`+`repAffinity`+`minReputation` · เพดานจำนวน = `GuestBudget` รวมต่อแปลง
- ไม่มีชนิดไหนใช้ `fallback="none"` แล้ว (branch ใน GuestService เป็น dead code)
- ⏱️ เวลาพักจริง = `stayMin..stayMax × Config.GuestStayByTree[treeLevel]`
- **เจรจา**: โอกาส = 0.05 + 0.06×เกรด + `negotiateBonus` (cap 0.9) กับห้องธรรมดาเกรดสูงสุดที่ว่าง · สำเร็จ→เรตธรรมดา · ไม่สำเร็จ→เสียลูกค้า
- ป้ายบนหัว 2 บรรทัด (`GuestBB`: `LblType`=ชนิด, `Lbl`=สถานะ)

### RoomDefs.Grades — 8 เกรด (SSS ถูกตัด 2026-10-01) · `MaxTier = 10`
| เกรด | F | E | D | C | B | A | S | SS |
|---|---|---|---|---|---|---|---|---|
| income | 1 | 4 | 15 | 55 | 220 | 900 | 3,600 | 14,000 |
| price | 50 | 250 | 1.2K | 6K | 30K | 150K | 750K | 3.5M |
| weight | 40 | 25 | 15 | 9 | 5.5 | 3 | 1.7 | 0.7 |

### วัตถุดิบ — MaterialService + MaterialDefs (craft drop v3)
- **ลานกลางลานเดียว** `โซนทดสอบไอเทมดรอปทั้งหมด` (Part 200×200) · ใครก็เก็บได้ · เพดาน `HarvestMaxPerPlot`=64 ต่อลาน · แต่ละ zone ได้ส่วนแบ่งเท่ากัน (1/9)
- ต้นฉบับ: `Hotel Material."Base Drop"/<zone>` (ต้น) + `."Item Drop"/<zone>` (ชิ้นส่วน) — zone ใหม่ไม่ต้องแก้โค้ด · fallback โฟลเดอร์เก่า `Drop material`
- `MaterialDefs.Trees` = 45 ต้นใน **9 zone** (Sweet, Bone, Duck, Cosmic, Garden, Beach, Mushroom, Cookie, Glass) · `MaterialDefs.List` = วัตถุดิบ (id = ชื่อ part เช่น `CandyStick`, `MacaronPink`) + `Core_F..Core_SS` (`group="core"`) · `TreePieces` = ชิ้นที่ต้นแต่ละต้นดรอปได้
- กด E ที่ต้น → ต้นหาย + ดรอปชิ้นส่วนสุ่ม 1 ชิ้น (จำนวน 1-5 ตาม `MaterialDropWeights`) → เก็บ · ต้น respawn ตำแหน่งใหม่ · `MaxActivationDistance = รัศมีต้น + 4.5`
- **Blueprint ดรอป 0.5%** (`BlueprintDefs.DropChance`) → ได้แล้ว**เรียนรู้ zone นั้นทันที**
- `LEGACY_IDS` แปลง id เก่า (test1-5, macaron/cottoncandy/candy/mint/orangecake) เป็นชิ้นหลักของต้น
- จอบ/ขวานให้โบนัสตาม `ShopDefs.MaterialGroup` (อ่านจาก `MaterialDefs.group` — ไม่ผูกกับ id ทดสอบแล้ว)

### Item Core — OreService + CoreTierDefs
- หิน `F Stone`..`SS Stone` (tier 1-8) จาก `Hotel Material."Core Material"."Stone Core"` → clone ลงโซน `โซนทดสอบดรอป Item Core` · prompt "Mine" (hold 0.3 วิ)
- ขุดได้ `Core_<grade>` 1 ชิ้น · cooldown ต่อผู้เล่นต่อ tier `{30,60,120,300,600,1200,2400,5400}` วิ · เช็คความจุกระเป๋า (`ShopService.FreeUnits`)

### คราฟห้อง — CraftService + RecipeDefs + RoomDesignDefs + BlueprintDefs + CraftRoll (Blueprint Craft M1-M9)
- **`RoomDesignDefs`** — 45 แบบ (1 แบบต่อต้น) → 90 ห้อง (ธรรมดา + VIP)
- **`RecipeDefs`** — วัตถุดิบของต้นนั้น ×10 + `Core_<tier>` ×1 + `CraftCash[tier]` · `VipChance` 3% · recycle คืนวัตถุดิบ floor(30%) (ไม่คืน Core/เงิน)
- **`BlueprintDefs`** — blueprint ราย zone `bp_zone_<Slug>` 9 ตัว (Sweet ได้ตั้งแต่เริ่ม) · คราฟได้เฉพาะ zone ที่ `Learned`
- **`CraftRoll`** — เกรดจาก `CoreTierDefs.GradeOdds` (ตาม tier ของ Core) + VIP จาก `RecipeDefs.VipChance`
- remotes: `RequestCraftRoom(reqId, designId, coreTier)` → `CraftResult` · `RequestRecycleRoom` · `RequestDiscardItem` · `SyncCraftBook` (push) + `RequestCraftBookSync` (client ขอ, guard 1 วิ) · `RequestUseBlueprint` (no-op แค่ sync)

### ร้านค้า / ไอเทม — ShopDefs + ToolService
| id | tag | kind | หมายเหตุ |
|---|---|---|---|
| ยาเลือด | active | consumable | ใช้ได้แม้เลือดเต็ม |
| ยาความเร็ว | active | consumable | กินซ้ำ = รีเซ็ตเวลา (`SpeedBoostLeft`) |
| คบเพลิง | passive | equip | |
| เชือก | passive | equip | |
| จอบ | passive | equip | group ground · 400K |
| ขวาน | passive | equip | group tree · 600K |
| FlyingCarpet | active | tool | `hidden` + `readyTool` (clone Tool ทั้งตัว) |
- **ToolService:** Tool ห้องชื่อ `"<displayName> (<grade>)"` (เช่น "Standard Room 1 (B)") · อื่นๆ `"<name> (xN)"` · โค้ดอ่าน attribute `Cat`/`Id` ไม่อ่านชื่อ Tool · ถือไอเทม = โมเดลจริง weld ติด Handle ล่องหน

### CloudService — เมฆลอย
- คลัสเตอร์ลูกกลม 8 puff (Ball, transparency 0.5, CanCollide=false) · ความสูงสุ่มต่อก้อน `randomCloudY()` (800-1100) ทั้งตอนสร้างและวนกลับ
- Heartbeat loop (แบ่งงานเป็นช่วง 0.1 วิ): เลื่อน +X ตาม `CloudSpeed`, พ้นขอบขวาวนกลับ + สุ่ม Z/ความสูงใหม่
- กลไกดูด: สัมผัส `CloudGrabTime` → `capturePlayer` (Anchored HRP + PlatformStand) ปล่อยหลัง `CloudHoldTime` — เมฆสูง 800+ ผู้เล่นปกติเข้าไม่ถึง (ตั้งใจ = ฉากหลัง) · ⚠️ **เมฆดูดเป็นระบบตั้งใจ ห้ามแนะนำให้เอาออก**
- **cloud.center (Vector3 ภายใน) เป็น authoritative** — PivotTo จากภายนอกจะโดน override ทุกเฟรม

---

## แนวทางการทดสอบ (pattern ที่ใช้ได้)

- **reachability probe** = `PathfindingService:CreatePath({AgentRadius=2.0, AgentHeight=5, AgentCanJump=true, WaypointSpacing=6, Costs={Railing=800, Branch=10, OffPath=50, NoDrop=300}})` ลอง door-front 4 ด้าน → ให้ตรง `walkTo` จริง (ใช้ `Railing=800` ไม่ใช่ math.huge)
- **วัด "เดินบนราวไหม"** = วน guest ทุกคน raycast ลงจากเท้า -8 → เช็คชื่อชิ้นที่ยืน; นับ % ที่ขึ้นต้น ราว/รั้ว
- 🔑 **วัด "ลูกค้าตก"** = `Humanoid.StateChanged` → `Freefall` แล้วยืนยัน `dy>15` หลัง 1.2 วิ · **ห้ามนับทุก sample ที่ `dy>15`** (นับเกินจริง) · หรือใช้ telemetry attributes บนลูกค้า/บน GuestService module
- ⚠️ **วัดผลระบบลูกค้าต้องเก็บหลายจุดเวลา + warm-up ≥2 นาที** — in-room แกว่งแรงมาก ห้ามสรุปจากการวัดครั้งเดียว
- ทดสอบระดับสูง: ตั้ง `PROFILE_TEMPLATE` `TreeLevel=N, UnlockedSlots=66` ชั่วคราว → play → วางห้อง → probe → **revert เสมอ**
- 🧪 **`Config.TeleportToPlotOnSpawn = false`** (ค่าปัจจุบัน) → Play ใน Studio ไม่วาร์ปไปแปลง · มีผลเฉพาะ Studio
- **วางห้องผ่าน client:** ใช้ห้องที่ seed ไว้ในคลัง (Studio) → `RequestPlaceRoom("slot"..n, grade.."_"..modelId)` เช่น `"8_StandardRoom1"` · หรือ `DbgLoad` · หรือคำสั่ง `/craft` ใน `DebugCommands`
- **สุ่มห้อง:** กด E ที่ `ปุ่มสุ่ม` (`DoRoll4`) → hold `BuyRoomPrompt` บนแท่นแสดงห้อง
- Reputation/spawn: อ่าน `Reputation.ComputeFromPlot(plot)` ได้ตรงๆ (อ่าน plot สด — แต่มี cache: เปลี่ยน attr เองต้อง `Reputation.Invalidate(plot)`)
- 🧰 BagIdea Office: `tools/bagidea-office/playtest-harness` = harness playtest อัตโนมัติ (ดู README ในโฟลเดอร์)

---

## re-sync template (เมื่อผู้ใช้อัปเดตโมเดลต้นไม้ใน workspace)

โคลนโมเดลจาก `workspace["Hotel Tree Level N"]` → `ServerStorage.PlotModels` (การโคลนลบ helper parts เดิม):

- ✅ **PathfindingModifier ไม่ต้องใส่มือ** — `applyGuestPathModifiers` classify ให้ทุกครั้งที่โคลนต้นตอน runtime (ดู §PlotService)
- ✅ **EdgeCost strips ไม่ต้องใส่มือ** — `makeEdgeStrips` gen ใหม่ 3 ด้าน/pad ทุกระดับตอน runtime (และลบตัวที่ bake มาใน template ทิ้ง)
- **GuestRamp** (ทางลาดล่องหน, Part invisible เดินได้, ชื่อ `GuestRamp` เป๊ะ) — **ต้องใส่มือ** ถ้า navmesh ปีนไม่ได้ · L1-L3 ไม่ต้องใช้แล้ว · L4-L5 ชั้นบนใช้ลิฟต์แทน
- ⚠️ เฉพาะชิ้นชื่อ `ลำต้น`/`ใบไม้` ได้ `CollisionGroup="TreeSolid"` (ลูกค้าทะลุ) · **บันได/กิ่ง/ราว/แท่นวาป ต้องคงชน** ไม่งั้นลูกค้าตก

**หมายเหตุ:** navmesh ของ Roblox ปีนพื้นผิวชัน >~45° ไม่ได้ ("บันใดลิง" ชัน 88-89° = ปีนไม่ได้, "บันได" ลาด 0-1° = เดินได้)

---

## หลักการทั่วไป

- ใช้ทางลาดล่องหนแทนการแก้โมเดล เมื่อ navmesh เดินไม่ถึง
- ตัวเลขบาลานซ์ทั้งหมดอยู่ใน `Config` (จูนง่าย)
- คอมเมนต์โค้ดเป็นภาษาไทยตามสไตล์เดิมของโปรเจกต์
- remote ใหม่: ใช้ `Remotes.get` ฝั่ง client + `RateLimit` ฝั่ง server แทนการเขียน cooldown เองในแต่ละไฟล์
