# HotelSuite ข้อ 3: แยกห้องสุ่ม (Pull Room) กับห้องคราฟ (Craft Room) (แผนอย่างเดียว)

**ผู้เขียน:** Oribe Souta · **วันที่:** 2026-10-01 · **การ์ด:** wmupolqwgz
**คำสั่ง CEO:** "อัปเดตโมเดลห้องพักจากโฟลเดอร์ Hotel Room โดยแบ่งเป็นห้องพักสำหรับสุ่มจากโฟลเดอร์ Pull Room และห้องพักสำหรับคราฟจากโฟลเดอร์ Craft Room"
**ขอบเขตรอบนี้:** อ่านจาก `src/` ของ export `4e05e54` (= place v3604) บนดิสก์อย่างเดียว · **ไม่ได้เรียก Roblox Studio MCP เลยสักตัว** (Rin กำลัง Play อยู่) · ไม่แก้ src · ไม่ commit · ไม่แตะ `.codex/` และ `AGENTS.md`
**เลขบรรทัด** = บรรทัดในไฟล์ export (ผมใช้ `awk NR` อ่านทีละบรรทัดจริง) · ใน Studio เลขบรรทัดอาจคลาดได้เพราะมีข้อความไทย ตอนแก้จริงต้องหาตำแหน่งจากข้อความแล้ว assert ข้อความเดิมก่อนแก้ทุกครั้ง
**ข้อมูลประกอบที่ใช้:** `workspace/out/blueprint_survey_rin_20260930.md`, `blueprint_gapclose_rin_20260930.md` (รายชื่อ+ขนาด 90 ห้องใน Craft Room), `blueprint_architecture_souta_20260930.md`, `hotelroom_audit_20261001/REPORT.md`, `hotelroom_naming_20261001/rename_table.md`, `hotelroom_roundD_20261001/REPORT.md`

---

## 0. สรุปสั้น

1. **ตอนนี้เกมอ่านโมเดลห้องจากโฟลเดอร์เดียวคือ `Workspace."Hotel Room"."Standard Room"`** (`PlotService.luau:1721-1751`) ระบบจะ clone โมเดลในนั้นไปไว้ที่ `ReplicatedStorage.RoomModels` แล้วเพิ่มเข้า `RoomModelDefs.List` ส่วน `Craft Room` **ไม่มีโค้ดบรรทัดไหนอ้างถึงเลย** ⇒ ที่ Rin รายงานมาถูกต้อง Macaron และอีก 89 ห้องไม่เคยเข้าพูล
2. **การสุ่มกับการคราฟใช้พูลเดียวกัน** คือ `RoomModelDefs.RandomId()` สุ่มเท่ากันจากทั้ง List (`RoomModelDefs.luau:65-68`) ใช้ทั้งที่แท่นสุ่ม (`PlotService:463, 482`) และที่คราฟ (`CraftService:76`) ⇒ ห้องคราฟตอนนี้คือ "เลือกเกรด F–B แล้วสุ่มแบบจาก StandardRoom1-7 ชุดเดียวกับแท่นสุ่ม" ระบบไม่ได้ผูกโมเดลห้องคราฟไว้เลย
3. **ต้องแก้ 3 ไฟล์หลัก + 1 ไฟล์เสริม:** `RoomModelDefs.luau` (เพิ่ม field `pool` และ `RandomId(pool)`), `PlotService.luau` (sync สองโฟลเดอร์ + ส่ง `"roll"` ให้ 2 จุดสุ่ม), `CraftService.luau` (ส่ง `"craft"` + ย้ายการสุ่มขึ้นไปก่อนหักของ) และเสริม `GuestService.luau:1394` (DbgLoad, Studio-only) · **ไม่ต้องไต่ schema** (ห้องใหม่เป็นของที่เพิ่มเข้ามาอย่างเดียว)
4. **ความเสี่ยงใหญ่สุด:** (ก) **ชื่อโมเดลจะกลายเป็น modelId ที่อยู่ใน save ทันทีที่ผู้เล่นคนแรกได้ห้อง** ⇒ ต้อง freeze ชื่อ (รอบ rename + การ์ด wmupn4ga2u) **ก่อน** ปล่อยพูลคราฟ (ข) ถ้า `Pull Room` ไม่ใช่ชุด StandardRoom1-7 เดิม ห้องเก่าใน save ต้องยังเรนเดอร์ได้แต่ต้องไม่ถูกสุ่มอีก (ค) ห้องจาก 90 แบบทำให้ไอเทมไม่ซ้อนกัน คลัง/hotbar จะแตกเป็นหลายช่อง (ตัวเลขอยู่ใน §4.5)
5. **ยังไม่มีใครเคยเห็นโฟลเดอร์ `Pull Room` ใน Studio** (ทุกรายงานถึงเช้า 1 ต.ค. เจอแค่ `Standard Room` กับ `Craft Room`) ⇒ ขั้นแรกตอนลงมือคือเดิน Studio อ่านอย่างเดียว (§5) แผนนี้เขียนรองรับไว้ทั้งสองกรณี

---

## 1. ตอนนี้โค้ดอ่านโมเดลห้องจากไหน และพูลสุ่มของ RoomItems มาจากไหน

### 1.1 เส้นทางของโมเดล (ฝั่ง server)

| ขั้น | ที่ไหน | ทำอะไร |
|---|---|---|
| 1 | `RoomModelDefs.luau:5-15` | ตาราง static มีแค่ `StandardRoom1`..`StandardRoom7` (theme "Standard") |
| 2 | `PlotService.luau:64` | `RoomModelsFolder = waitFor(RS, "RoomModels")` (โฟลเดอร์นี้มีอยู่ในเพลสอยู่แล้ว) |
| 3 | `PlotService.luau:1754` | `PlotService.Init()` เรียก `syncRoomModels()` เป็นบรรทัดแรก |
| 4 | `PlotService.luau:1721-1751` | อ่าน `workspace."Hotel Room"."Standard Room"` **ลูกชั้นเดียว** (`src:GetChildren()` + `IsA("Model")`) → clone ทับ/เพิ่มเข้า `RS.RoomModels` → `RoomModelDefs.Register(m.Name)` |
| 5 | `PlotService.luau:1745-1748` | ตัวที่มีแค่ใน RS แต่ไม่อยู่ในโฟลเดอร์ จะเก็บไว้เป็น fallback (save เก่าไม่พัง) |
| 6 | `PlotService.luau:114-123` `getModelInfo` | ทุกที่ที่สร้างภาพห้องจะหยิบ template จาก `RS.RoomModels:FindFirstChild(modelId)` · ถ้าหาไม่เจอจะใช้ `GetChildren()[1]` |

`syncRoomModels` อ่านลูกแค่ชั้นเดียว ส่วน Craft Room ซ้อนกัน 3 ชั้น (`Craft Room/<Zone>/<Room|VIP Room>/<Model>`) ⇒ ต่อให้ชี้ path ไปที่ Craft Room ด้วยโค้ดเดิม ก็จะเจอแต่ Folder และไม่ได้โมเดลสักตัว

### 1.2 เส้นทางของโมเดล (ฝั่ง client)

- `RoomModelDefs.luau:32-39` ตอน require จะ Register **ทุกลูกของ `RS.RoomModels`** (ไม่แยกว่ามาจากไหน)
- `RoomModelDefs.luau:43-54` `FindModel` ใช้ตอนเน็ตช้า: ค้น `RS.RoomModels` ก่อน แล้วค่อยค้น `Workspace."Hotel Room"."Standard Room"` (ชั้นเดียว) · ตัวนี้ใช้ทั้งใน `Get()` (`:56-63`) และใน `RoomIconBuilder.getModel` (`RoomIconBuilder.luau:52-59`)

### 1.3 พูลสุ่มของ RoomItems

`RoomItems["<grade>_<modelId>"]` เกิดได้ 3 ทาง ทุกทางเอา modelId มาจาก `RoomModelDefs.RandomId()` ตัวเดียวกัน (สุ่มเท่ากันทั้ง `List` ไม่มีน้ำหนัก):

| ทาง | บรรทัด | modelId มาจาก |
|---|---|---|
| แท่นสุ่ม 4 ห้อง (ผลจริง) | `PlotService.luau:463` `offer[i] = { grade = rollGradeWithPity(...), modelId = RoomModelDefs.RandomId() }` | `RandomId()` |
| แท่นสุ่ม (ภาพตอนหมุน) | `PlotService.luau:482` `showRoomOnPad(pad, nil, RoomModelDefs.RandomId(), false)` | `RandomId()` (แค่ภาพ ไม่ลง save) |
| ซื้อจากแท่น | `PlotService.luau:503-504` `itemKey = entry.grade.."_"..entry.modelId` | ค่าจากแถว 463 |
| คราฟ | `CraftService.luau:76-78` `local modelId = RoomModelDefs.RandomId()` | `RandomId()` (**พูลเดียวกับแท่นสุ่ม**) |
| ทดสอบใน Studio | `DataService.luau:93-97` แจก `9_StandardRoom1` ×66 · `GuestService.luau:1394` DbgLoad วนตาม `List` | static |

(`DoRoll`/`TryBuyRoll` ที่ `PlotService.luau:513-555` ถูกคอมเมนต์ทิ้งไปแล้ว ไม่ต้องแก้)

**สรุปข้อ (1):** server มีพูล = 7 แถว static + ห้องที่ Register เพิ่มจาก `Standard Room` · ตอนนี้ได้ 7 แบบ แบบละ 1/7 = 14.29% · Craft Room ไม่เคยเข้าพูล ยืนยันตามที่ Rin รายงาน

---

## 2. ห้องคราฟถูกสร้าง/ผูกโมเดลอย่างไร

- `CraftService.RequestCraft(player, grade)` (`CraftService.luau:46-84`) ทำตามลำดับนี้: throttle → สูตร `RoomCraftDefs.Get(g)` (มีแค่ F–B เกรด 1-5 · `RoomCraftDefs.luau:16-47`) → เช็คระยะโต๊ะ → เช็ควัตถุดิบครบ → เช็คเงิน → **หักวัตถุดิบ (`:67-70`) + หักเงิน (`:71-75`)** → **แล้วค่อยสุ่ม `modelId = RoomModelDefs.RandomId()` (`:76`)** → `RoomItems[g.."_"..modelId] += 1`
- **ไม่มีที่ไหนผูกโมเดลกับสูตร** สูตรรู้แค่เกรด ส่วนแบบห้องได้จากการสุ่มพูลเดียวกับแท่นสุ่ม
- UI คราฟ (`StarterGui/CraftUI/CraftController.client.luau`) แสดงตามเกรด รวมจำนวนทุก key ของเกรดนั้น (`:87`) และไม่ได้แสดงไอคอนโมเดล ⇒ ฝั่ง UI ไม่ต้องแก้สำหรับคำสั่งนี้
- ห้องที่คราฟแล้วใช้เส้นทางเดียวกับห้องที่ซื้อจากแท่นทุกอย่าง (คลัง → Tool ใน hotbar → `RequestPlaceRoom` → `buildRoomVisual`) ⇒ ขอแค่โมเดลไปอยู่ใน `RS.RoomModels` ระบบที่เหลือก็ใช้ได้

**สรุปข้อ (2):** ตอนนี้ไม่มี "ห้องคราฟ" ที่เป็นโมเดลแยกเลย มีแต่ "คราฟเกรด แล้วได้แบบสุ่มจาก StandardRoom1-7" และโฟลเดอร์ Craft Room เป็นแค่โชว์รูมที่ไม่มีโค้ดใช้ (Rin ยืนยันแล้ว 90/90 ห้อง ไม่มี Script/Prompt/Attribute)

---

## 3. ต้องแก้ไฟล์ไหน บรรทัดไหน

หลักการ: **ใช้ `RS.RoomModels` ที่เดียวเป็นที่เก็บโมเดลเหมือนเดิม** (ToolService, getModelInfo, ไอคอน และ client `Get()` จะได้ไม่ต้องแก้) และแยกพูลด้วย field `pool` ในแถว RoomModelDefs + Attribute `RoomPool` บนตัว clone (ให้ client รู้พูลด้วย) · field `pool` ตั้งชื่อเหมือนที่เสนอไว้ใน Blueprint (`blueprint_architecture_souta_20260930.md` §2) ⇒ ถ้าเฟส Blueprint เดินต่อก็ต่อยอดจากตรงนี้ได้ ไม่ต้องรื้อ

### 3.1 `ReplicatedStorage/Modules/RoomModelDefs.luau` (70 บรรทัด)

| บรรทัด | ตอนนี้ | แก้เป็น |
|---|---|---|
| 1-2, 6, 20-22 | คอมเมนต์อ้าง `"Standard Room"` | อ้าง `Pull Room` / `Craft Room` + อธิบาย `pool` |
| 5-15 | 7 แถว static ไม่มี `pool` | คงแถวไว้ (เก็บ displayName/roomType ให้ save เก่า) **ไม่ใส่ pool ใน static** · พูลกำหนดจากสิ่งที่ sync เจอตอนบูตเท่านั้น ⇒ ถ้า StandardRoomN ไม่อยู่ใน Pull Room จะกลายเป็น legacy คือยังเรนเดอร์ได้ แต่ไม่ถูกสุ่ม |
| 23-29 `Register(id)` | แถวที่มีอยู่แล้วคืน `false` ไม่แตะ | `Register(id, pool)` · ถ้ายังไม่มีแถว: สร้างแถวพร้อม `pool` (theme = `"Pull"`/`"Craft"`) · ถ้ามีแถวแล้ว (เช่น StandardRoom1 static) ให้ตั้ง `d.pool = pool` เพิ่มอย่างเดียว ค่าอื่นไม่แตะ · ล้างแคชพูล |
| 32-39 (client) | `Register(m.Name)` ทุกลูก RS.RoomModels | `Register(m.Name, m:GetAttribute("RoomPool"))` |
| 43-52 `findRoomModelOnClient` | fallback ไปค้น `"Standard Room"` ชั้นเดียว | fallback ค้น `Pull Room` แล้วค่อย `Craft Room` ด้วย `folder:FindFirstChild(id, true)` **โดยค้นภายในโฟลเดอร์นั้นเท่านั้น** (ห้ามค้นลึกจาก workspace เพราะ Rin เจอชื่อซ้ำ 30 ชื่อใต้ `Workspace.Model` 208 กอง, gapclose §2) · ถ้ามี `Standard Room` เหลืออยู่ก็ค้นด้วยเป็นลำดับสุดท้าย |
| 65-68 `RandomId()` | `list[math.random(1,#list)].id` | `RandomId(pool)`: สุ่มเท่ากันเฉพาะแถวที่ `d.pool == pool` · ถ้าไม่ส่ง pool ให้ถือเป็น `"roll"` · ถ้าพูลว่าง ให้ `warn` แล้วคืน `nil` (ให้ผู้เรียกจัดการ ห้ามสุ่มข้ามพูลเงียบๆ) · เพิ่ม `RoomModelDefs.PoolList(pool)` สำหรับ DbgLoad |

### 3.2 `ServerScriptService/Services/PlotService.luau` (1870 บรรทัด)

| บรรทัด | ตอนนี้ | แก้เป็น |
|---|---|---|
| 1717-1751 `syncRoomModels` | อ่าน `"Standard Room"` ลูกชั้นเดียว | เขียนใหม่ให้วนตาม sources `{ {"Pull Room","roll"}, {"Craft Room","craft"} }`:<br>• เก็บโมเดลแบบ recursive **ภายในโฟลเดอร์นั้นเท่านั้น** โดยลงไปเฉพาะใน Folder และหยุดเมื่อเจอ Model (โมเดลห้องข้างในมี Model ซ้อนอยู่ เช่น `Door` ห้ามนับเป็นห้อง) ⇒ ใช้ได้ทั้งแบบเรียบ (Pull Room) และแบบซ้อน 3 ชั้น (Craft Room)<br>• clone → `copy:SetAttribute("RoomPool", pool)` → ทับ/เพิ่มใน RS.RoomModels → `Register(name, pool)`<br>• **ชื่อซ้ำ** ภายในพูลเดียวกันหรือข้ามพูล: ใช้ตัวแรก (Pull ก่อน Craft) แล้ว `warn` ชื่อ + path เต็มทั้งคู่ (RS.RoomModels เป็นโฟลเดอร์ระดับเดียว ใช้ชื่อเป็น key จึงซ้ำไม่ได้)<br>• **ถ้าไม่มี `Pull Room`** ให้ใช้ `Standard Room` เป็นพูล roll แทน (กันพูลสุ่มว่างถ้า publish ก่อนจัดโฟลเดอร์) · ถ้ามีทั้ง `Pull Room` และ `Standard Room` ให้ sync `Standard Room` เป็น legacy (ไม่มี pool) เพื่อให้ save เก่าได้โมเดลเวอร์ชันล่าสุด<br>• ตัวที่มีแค่ใน RS คงไว้เหมือนเดิม (`:1745-1748`)<br>• print สรุป `roll N · craft M · legacy K · dup D` |
| 463 | `modelId = RoomModelDefs.RandomId()` | `RoomModelDefs.RandomId("roll")` |
| 482 | `showRoomOnPad(pad, nil, RoomModelDefs.RandomId(), false)` | `RandomId("roll")` (ถ้าได้ nil ให้ข้ามเฟรมนั้น) |
| 142 | `slot.modelId or RoomModelDefs.List[1].id` | คงไว้ (List[1] ยังเป็น StandardRoom1 static) |
| 117 | fallback `RoomModelsFolder:GetChildren()[1]` | ควรเปลี่ยนเป็น `FindFirstChild(RoomModelDefs.List[1].id) or GetChildren()[1]` เพราะพอมีห้อง ~97 ตัว ลำดับ `GetChildren()[1]` จะไม่นิ่ง save ที่ id หายจะได้ห้องสุ่มๆ (เป็นการแก้เสริม ทำหรือไม่ทำก็ได้) |
| 76, 152-153 | ชื่อประตู | **ไม่แตะ** (ดู §4.3) |

### 3.3 `ServerScriptService/Services/CraftService.luau` (159 บรรทัด)

| บรรทัด | ตอนนี้ | แก้เป็น |
|---|---|---|
| 76 | `local modelId = RoomModelDefs.RandomId()` **หลัง** หักของที่ 67-75 | ย้ายขึ้นไปไว้ **ก่อนบรรทัด 67** เป็น `local modelId = RoomModelDefs.RandomId("craft")` · ถ้าได้ nil ให้ `Notify "Craft rooms aren't available right now"` แล้ว return **โดยยังไม่หักวัตถุดิบและเงิน** (ตอนนี้ถ้าสุ่มพัง ผู้เล่นเสียของฟรี) |
| 2, 45 | คอมเมนต์ "สุ่มเหมือนแท่น" / ตัวอย่าง key ไทย | อัปเดตเป็น "สุ่มจากพูล craft (Craft Room)" |

### 3.4 `ServerScriptService/Services/GuestService.luau` (เสริม · Studio-only)

| บรรทัด | ตอนนี้ | แก้เป็น |
|---|---|---|
| 1394 | `RoomModelDefs.List[((k-1) % #List)+1].id` | ใช้ `PoolList("roll")` (หรือ roll+craft ถ้าอยากโหลดหนักแบบครบทุกห้อง) · อยู่ใน guard `IsStudio` (`:1359`) ไม่กระทบเกมจริง |
| 54-58 `padIsVip` | `find("_vip")` | **ไม่แตะ** ดู §4.6 |

### 3.5 ไฟล์ที่ไม่ต้องแก้ (ตรวจแล้ว)

- `RoomIconBuilder.luau`: ใช้ `RoomModelDefs.FindModel` อยู่แล้ว (`:55`) แก้ที่ RoomModelDefs ที่เดียวพอ เหลือแค่คอมเมนต์ `:54` ที่อ้าง "Standard Room"
- `ToolService.luau:26-36, 50-53`: อ่าน `RS.RoomModels` + `RoomModelDefs.Get` · ห้องคราฟได้ป้ายเป็น `"<ชื่อโมเดล> (<เกรด>)"` เอง (Register ตั้ง displayName = ชื่อโมเดล)
- `DataService.luau`: ไม่ต้องไต่ schema (`SCHEMA_VERSION = 2` คงเดิม) ตราบใดที่ไม่มีการเปลี่ยนชื่อโมเดลหลังเปิดพูล (§4.1)
- `RoomDefs.luau`, `RoomCraftDefs.luau`, `Economy.luau`: ไม่เกี่ยว (การสุ่มเกรดแยกจากการสุ่มแบบห้องอยู่แล้ว)
- UI client (Inventory/Hotbar/RoomManage/Craft): ใช้ `RoomModelDefs.Get` + `RoomIconBuilder` อยู่แล้ว

---

## 4. ความเสี่ยง

### 4.1 save เก่า / migration

| เรื่อง | ผล | ต้อง migrate ไหม |
|---|---|---|
| เพิ่มห้องคราฟใหม่ ~90 id | key ใหม่ใน `RoomItems` / `Plot.Slots[].modelId` / `Carried` / `SeenItems` | **ไม่ต้อง** (เพิ่มอย่างเดียว) |
| `Pull Room` = `Standard Room` เปลี่ยนชื่อโฟลเดอร์เฉยๆ (ข้างในยังเป็น StandardRoom1-7) | modelId เดิมทุกตัว | **ไม่ต้อง** |
| `Pull Room` เป็นชุดใหม่ ไม่มี StandardRoomN | save เก่ายังมี `g_StandardRoomN` · โค้ดใหม่จะเก็บ StandardRoomN ไว้ใน RS เป็น legacy (sync จาก `Standard Room` ถ้ายังอยู่ หรือใช้ตัวที่ค้างใน RS.RoomModels ของเพลส) | ไม่ต้อง แต่ **ห้ามลบโฟลเดอร์ `Standard Room` หรือ RS.RoomModels.StandardRoomN** จนกว่าจะเขียน migration แปลงห้องเก่า (เป็นงานแยก ต้องให้ CEO ตัดสินว่าจะแปลงเป็นอะไร) |
| **เปลี่ยนชื่อโมเดลหลังผู้เล่นได้ห้องไปแล้ว** | modelId ใน save ไม่ตรงกับโมเดล → getModelInfo ตกไปใช้ fallback (ภาพห้องผิด) และไอคอนผิด | **ต้องทำ v3** แบบเดียวกับ v2 (`DataService.luau:45-59`) |
| ชื่อมีช่องว่าง/ตัวพิมพ์ปน เช่น `Orange Cake Room␣␣VIP`, `Enmo Bubble␣␣Spor room` (เว้นวรรคสองครั้ง, gapclose แถว 9, 17) | ใช้เป็น key ได้ (pattern `^(%d+)_(.+)$` รับช่องว่าง) แต่หน้าตาไม่สวย และจะต้องแก้ชื่ออยู่ดี | ⇒ **ลำดับบังคับ:** ทำ rename table (`hotelroom_naming_20261001/rename_table.md`, 74 แถว) + การ์ด wmupn4ga2u (of/and/the + Graden→Garden) **ให้เสร็จก่อน** แล้วค่อยเปิดพูล craft · ถ้าเปิดพูลก่อน การ rename ทุกแถวหลังจากนั้นต้องมี migration |
| ProfileStore ขนาด | key เพิ่มสูงสุด 5 เกรด × 90 = 450 key ต่อคน (ใช้จริงน้อยกว่านี้มาก) | ไม่ต้อง (ห่างเพดาน 4 MB มาก) |

**ห้องที่วางอยู่แล้วตอนนี้:** มีแค่ StandardRoom1-7 (ไม่มีทางได้ห้องอื่น) ⇒ ไม่มี save ไหนมี id ของ Craft Room ⇒ ตอนนี้เป็นจังหวะที่ยังเปลี่ยนชื่อห้องคราฟได้ฟรี

### 4.2 pivot

- การวางตอนนี้ใช้ bbox เป็นหลักแล้ว (`showRoomOnPad` `:417-418` ใช้ `GetBoundingBox` · `buildRoomVisual` `:197-215` ใช้จุดต่ำสุดจริงของทุกชิ้น) และ round D (1 ต.ค.) PASS ครบ 9/9 เคสรวมห้อง Craft 2 ห้อง ⇒ pivot ที่เบี้ยว 67/97 (audit §3.1, เช่น Summer Surf and Chill 16.11, Red velvet garden 14.84) **ไม่น่าทำให้ห้องลอยหรือจม**
- ที่ยังเสี่ยงคือ **XZ ของห้องบนแท่นจริง**: `buildRoomVisual` หลังบรรทัด 215 วางตำแหน่ง XZ จาก pivot หรือจาก bbox ต้องอ่านช่วง 215-290 ใน Studio ตอนลงมือ (round D ทดสอบแค่ 2 ห้อง Craft) ⇒ ใส่ไว้ในเช็คลิสต์ §5 ข้อ 7
- `computeDoorAngle` (`:78-112`) ใช้แค่ **rotation** ของ pivot (`pivot:ToObjectSpace(doorCf)`) ⇒ ตำแหน่ง pivot เบี้ยวไม่เป็นไร แต่ถ้า **pivot หมุนไม่ตรงแกนโมเดล** ทิศประตูจะ snap ผิด ⇒ ต้องวัดทั้ง 90 ห้อง (§5 ข้อ 4)

### 4.3 ชื่อ "ประตู" / Door ที่ PlotService ใช้อยู่

- `DOOR_CANDIDATE_NAMES = { "Door", "ประตู", "DoorsideOrange", "ส้มหน้าประตู" }` (`PlotService:76` = `RoomIconBuilder:12` ต้องตรงกัน) · ระบบจะเลือก **descendant ตัวแรกที่ชื่อตรง** (`:85-87`)
- รายงาน pass 2a เจอ instance ชื่อ `Door` 46 ตัว ส่วนใหญ่อยู่ใต้ Craft Room ⇒ **ห้องที่มี `Door` มากกว่า 1 ตัว** (เช่น ประตูหน้า + ประตูห้องน้ำ) จะได้ตัวไหนก็ได้ขึ้นกับลำดับ `GetDescendants` ห้องก็จะหันผิดทาง
- **ห้องที่ไม่มีประตูเลย** → `doorAngle = nil` → ไม่หมุน (`:167`) → แขกเดินเข้าทาง FaceAngle ซึ่งอาจเป็นผนัง (GuestService `:675-735` เดินเส้นตรงทะลุ "ประตู")
- ประตูทะลุได้ (`:152-153`) ดูทั้ง `Door` และ `ประตู` รวมถึง ancestor ⇒ ห้องใหม่ที่ประตูเป็น Model ชื่อ Door ก็ได้ CanCollide=false อยู่แล้ว
- **แผนนี้ไม่เปลี่ยนรายชื่อประตูและไม่ rename อะไรในห้อง** แค่ต้องวัดในเช็คลิสต์ §5 ข้อ 4 ว่าห้องไหนไม่มีประตูหรือมีหลายบาน แล้วรายงานเป็นรายห้อง (การแก้โมเดลรายห้องเป็นงานแยก)

### 4.4 ไอคอน

- client มีห้องเพิ่มใน RS.RoomModels ⇒ `RoomIconBuilder.Create` เจอโมเดลจริง ไม่ตกไปใช้ fallback `GetChildren()[1]` (`:58`)
- กล้องหันตามประตู (`computeFrontDir` `:13-48`) ⇒ ห้องไม่มีประตู/หลายประตูได้มุม 3/4 ทั่วไป หรือหันผิด (แค่หน้าตา ไม่พัง)
- ห้อง VIP ที่สูงมาก (Y สูงสุด 45.30 Cherry sheep room, 42.96 Cotton Candy Room VIP) ใช้ระยะกล้อง `maxExtent × 1.35` ได้ภาพครอบประมาณ 72% เหมือนห้องอื่น (`:63`) ⇒ อาจโดนตัดหัว-ท้าย ต้องดูด้วยตา
- **ภาระ client:** RS.RoomModels จะ replicate ห้อง +90 ตัวไปให้ทุก client (ต้นฉบับใน Workspace ก็ replicate อยู่แล้ว ⇒ มีซ้ำสองชุด) · ห้องหนักๆ: aToma room 727 ชิ้น, Mallow Choco cookie camp 524, Bamboo Camp 475, Red velvet garden 375, Bamboo room 324 (gapclose §1) ⇒ ต้องนับ BasePart รวมในเช็คลิสต์ §5 ข้อ 6 ถ้าเกินประมาณ 15k ชิ้น ควรคุยเรื่องย้ายต้นฉบับไป ServerStorage (เป็นเรื่องแยก **ไม่ทำในรอบนี้** เพราะ CEO ใช้โฟลเดอร์ใน Workspace เป็นที่ทำงาน)
- ขนาดบนแท่น: `MAX_FOOTPRINT = 32` (`:159`) ⇒ ห้องที่เกินจะถูกย่อ (Orange Cake Room VIP 46.77 → ×0.684, Strawberry bubble room 46.60, Cherry sheep room 45.70, Cotton Candy Room VIP 44.51) · ห้องที่สูงมากแม้ย่อแล้ว (Cherry sheep 45.30×0.70 ≈ 31.7) **อาจทะลุกิ่งชั้นบน** ⇒ ต้องดูด้วยตาใน §5 ข้อ 8

### 4.5 สัดส่วนการสุ่ม (quantify-shared-pool)

ตัวเลขใช้ N_pull = จำนวนจริงใน Pull Room (ยังไม่รู้จนกว่าจะเดิน Studio) · N_craft = 90 (Rin นับ 30 ก.ย. 9 โซน × 10)

| ตัวชี้วัด | ตอนนี้ (พูลรวม 7) | หลังแยก: roll | หลังแยก: craft (90) |
|---|---|---|---|
| โอกาสได้แบบที่ระบุ ต่อ 1 ครั้ง | 1/7 = 14.29% | 1/N_pull (ถ้า N_pull = 7 → เท่าเดิม) | 1/90 = 1.11% |
| โอกาสได้โซนที่ระบุ ต่อ 1 คราฟ | — | — | 10/90 = 11.1% (สุ่มเท่ากัน 9 โซน) |
| Room : VIP (ตามโฟลเดอร์) | — | — | 45 : 45 = 50% : 50% (ชื่อ VIP ไม่มีผลต่อเกรด/รายได้ ดู §4.6) |
| จำนวนครั้งเฉลี่ยกว่าจะได้ครบทุกแบบ (N·H_N) | 7 × 2.593 ≈ **18** | N_pull·H(N_pull) | 90 × 5.083 ≈ **457 คราฟ** |
| คราฟ 20 ครั้ง ได้แบบไม่ซ้ำกันเฉลี่ย N(1-(1-1/N)^20) | 7 × (1-0.0458) ≈ **6.7 key** | — | 90 × (1-0.7998) ≈ **18.0 key** |

**ผลที่ตามมา:**
- คนที่คราฟ 20 ห้องเกรด F จะได้ประมาณ **18 ช่องคลัง/Tool แยกกัน** แทนที่จะเป็นประมาณ 7 ช่อง (`ToolService.desiredTools` สร้าง 1 Tool ต่อ 1 itemKey · `:26-36`) ⇒ hotbar และกระเป๋าจะเต็มเร็ว (เคยมีบทเรียนแล้วตอน 22 ส.ค. ที่ `DataService.luau:92` ลดของแจกเหลือ 1 แบบ เพราะ "7 ชนิดกินช่องกระเป๋า")
- การสุ่มเกรด (`Economy.Roll`, weight ใน `RoomDefs`) **ไม่เปลี่ยน** ⇒ รายได้/ราคาไม่เปลี่ยน เปลี่ยนแค่หน้าตาห้อง
- ไม่มีปัญหาโควตาร่วม (pool เดียวที่แต่ละระบบใช้ไม่มีเพดานร่วมกัน · แท่นสุ่มกับโต๊ะคราฟแยกพูลกันหมดแล้ว ไม่แย่งกัน)
- **ข้อเสนอที่ทำได้ภายหลัง (ไม่ใช่ส่วนหนึ่งของคำสั่งนี้):** สุ่มแบบสองขั้น (เลือกโซนก่อน → แล้วเลือกห้อง) หรือให้น้ำหนัก Room:VIP เช่น 80:20 ⇒ แผนนี้ทำแบบเท่ากันไว้ก่อนตามคำสั่ง แล้วใส่ช่อง `weight` ในแถวไว้ให้ปรับได้ทีหลังโดยไม่ต้องแก้โครง

### 4.6 VIP

- `GuestService.padIsVip` (`:54-58`) ถือว่าห้องเป็น VIP เมื่อ ModelId มี `"_vip"` (ตัวเล็ก + ขีดล่าง) · ห้อง VIP ใน Craft Room ใช้ชื่อแบบ `"... VIP"` (เว้นวรรค ตัวใหญ่) ⇒ **ระบบแขกจะไม่นับเป็น VIP** พฤติกรรมเหมือนห้องธรรมดาทุกอย่าง
- แผนนี้ **ไม่แตะ** `padIsVip` (คำสั่งนี้คือเรื่องแหล่งโมเดล ไม่ใช่กติกาแขก) · บันทึกไว้เป็นข้อเท็จจริงเพื่อไม่ให้ใครคิดว่าห้องชื่อ VIP จะรับแขก VIP ได้

### 4.7 ชื่อซ้ำ

- ใน Workspace มีชื่อซ้ำกับ Craft Room 30 ชื่อ (Cookie/Graden/Glass ครบ 10/10 ใต้ `Workspace.Model` · gapclose §2) ⇒ **sync และ fallback ฝั่ง client ต้องค้นภายในโฟลเดอร์ Pull Room/Craft Room เท่านั้น** ห้าม `workspace:FindFirstChild(name, true)` (ตาราง §3.1, §3.2 เขียนกำกับไว้แล้ว)
- ชื่อซ้ำข้ามพูล (เช่น มี `Macaron Room` ทั้งใน Pull และ Craft) → RS.RoomModels เก็บได้ตัวเดียว ⇒ ต้องเป็น 0 (วัดใน §5 ข้อ 3)

---

## 5. ต้องเดินดูอะไรใน Studio ตอนลงมือ

**สัญญาณเริ่ม:** ต้องเป็นข้อความจาก CEO ว่า Rin ออกจาก Play แล้วเท่านั้น (ห้ามถือว่า `get_studio_state` = Edit เป็นไฟเขียว) → acquire studio-lease (`session=$OFFICE_SESSION`, reason=การ์ด) → ถ้าห้องเยอะจนผลใหญ่เกิน ~100 KB ให้ Luau POST ผลออกมาเองแทนการ return

**อ่านอย่างเดียว (execute_luau, Edit mode):**

1. **โครง `Workspace."Hotel Room"`**: ลูกทุกตัว (ชื่อตรงตัวอักษร + ClassName) ⇒ ตอบให้ได้ว่า `Pull Room` มีจริงไหม / `Standard Room` ยังอยู่ไหม / `Craft Room` ยังชื่อเดิมไหม
2. **รายชื่อโมเดลในสองโฟลเดอร์** (เดินแบบเดียวกับ sync ใหม่ คือลงเฉพาะ Folder และหยุดที่ Model): path เต็ม, ชื่อ (แสดงช่องว่างด้วย `␣` เพื่อจับช่องว่างซ้อน/หัวท้าย), จำนวน BasePart, `GetExtentsSize`, Archivable, จำนวน Script/Prompt ⇒ เทียบกับตาราง 90 ห้องของ Rin (30 ก.ย.) ว่ามีเพิ่ม/หาย/เปลี่ยนชื่อไหม (หลัง pass 2 วันนี้ `Red Rest Garden`, `Neo Mo Garden` เปลี่ยนชื่อไปแล้ว)
3. **ชื่อซ้ำ:** ภายใน Pull, ภายใน Craft, ข้าม Pull↔Craft และเทียบกับลูกปัจจุบันของ `RS.RoomModels` (ตัวไหนจะกลายเป็น legacy)
4. **ประตูรายห้อง:** รันอัลกอริทึมเดียวกับ `computeDoorAngle` (คัดลอกตรงจาก `PlotService:78-112` แบบอ่านอย่างเดียว) ⇒ ต่อห้อง: ชื่อ candidate ที่เจอ, จำนวน descendant ที่ชื่อ `Door`, doorAngle, byFacing ขัดกับ byPos ไหม, rotation ของ pivot ตรงกับ bbox ไหม ⇒ แจกเป็นรายชื่อห้องที่ "ไม่มีประตู" / "หลายบาน" / "pivot หมุนเอียง"
5. **สคริปต์จริงในเพลส** (`script_read`): `RoomModelDefs`, `PlotService` (ช่วง syncRoomModels, 114-123, 215-290, 463, 482), `CraftService:46-84`, `GuestService:1394` ⇒ assert ว่าตรงกับ export 4e05e54 (เพลส v3604 อาจมี save ใหม่กว่า export ถ้ามีคนแก้หลัง 19:38)
6. **นับ BasePart รวม** ที่จะเพิ่มเข้า RS.RoomModels (§4.4)
7. **ช่วงวาง XZ ของ `buildRoomVisual` (215-290)** ใช้ pivot หรือ bbox (§4.2)
8. **ห้องที่สูงสุด 5 ห้อง** (Cherry sheep, Strawberry bubble, Cotton Candy Room VIP, Enmo Bubble Spor, Orange Cake Room VIP) เทียบกับระยะกิ่งชั้นบนของ Hotel Tree แต่ละ level

**ลงมือแก้ (หลังแสดงตาราง §5.1-5.8 ให้ CEO ดูแล้ว):**

9. สำรอง Source ของ 4 สคริปต์ลงดิสก์ → waypoint → แก้ทีละไฟล์ (`RoomModelDefs` → `PlotService.syncRoomModels` + 463/482 → `CraftService` → `GuestService:1394`) โดย assert ข้อความเดิมก่อนแก้ทุกครั้ง (Script Edit Guard บังคับอยู่แล้ว)
10. **ทดสอบใน Play:** log `[RoomSync] roll N · craft M · legacy K · dup 0` · กดสุ่ม 10 รอบ (40 ห้อง) ต้องได้ id จาก Pull เท่านั้น · คราฟเกรด F 10 ครั้ง ต้องได้ id จาก Craft เท่านั้น และของต้องไม่ถูกหักถ้าพูลว่าง (ทดสอบโดยใส่ชื่อพูลผิดชั่วคราวใน execute_luau) · วางห้อง Craft ที่ไม่มีประตู/หลายบาน/สูงสุด อย่างละ 1 บนแท่น 4 ทิศ · ไอคอนใน Inventory/Hotbar · rejoin (ReleasePlot+AssignPlot แบบ round D) กับ save ที่มี StandardRoomN · แขกเดินเข้าห้อง Craft 1 ห้องผ่านประตู · console ไม่มี error/warn ใหม่จาก PlotService/RoomIconBuilder/CraftService
11. เซฟผ่าน studio-save-guard → export → commit (ต้องได้คำสั่งจาก CEO ก่อน publish/push)

---

## 6. จุดที่ต้องให้ CEO ตัดสิน (ผมเลือกค่าเริ่มต้นไว้แล้ว ถ้า CEO ไม่ทักผมจะใช้ค่าเริ่มต้น)

| # | คำถาม | ค่าเริ่มต้นที่ผมจะใช้ |
|---|---|---|
| 1 | ถ้า Pull Room ไม่มี StandardRoom1-7 ห้องเก่าให้ออกจากพูลสุ่มไหม | ออกจากพูล แต่ยังเรนเดอร์ save เก่าได้ (legacy) · ไม่ลบอะไร |
| 2 | พูลคราฟรวมห้อง VIP ทั้ง 45 ห้องไหม | รวมทั้ง 90 ห้อง สุ่มเท่ากัน |
| 3 | จะ rename ให้เสร็จก่อนเปิดพูลคราฟไหม (§4.1) | **ต้องเสร็จก่อน** ⇒ ลำดับคือ การ์ด wmupn4ga2u + rename table → แล้วค่อยทำข้อ 3 นี้ |
| 4 | คลังแตกเป็นหลายช่อง (§4.5, เฉลี่ย 18 key ต่อ 20 คราฟ) โอเคไหม | ทำตามคำสั่งก่อน แล้วรายงานตัวเลขจริงหลังเทส |
