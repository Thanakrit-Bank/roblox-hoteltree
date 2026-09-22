# HotelSuite Playtest Harness (M1)

ชุดทดสอบอัตโนมัติของเกม **HotelSuite_BagIdea** (place `136109169657302` · universe `10469471668`)
สั่งครั้งเดียว ได้รายงาน pass/fail ทั้งชุด แทนการนั่งนับด้วยมือทุกรอบ

## รันคำสั่งเดียว

```bash
cd "workspace/projects/HotelSuite Playtest Harness"
node run.js
```

เท่านี้ — ตัวรันจะ: จอง Studio Lease (`reason=<cardId>` · เจอ 409 = รอแล้วลองใหม่ ไม่แย่ง) →
กด Play → inject harness ลง Play session → รอผล → **หยุด Play กลับ Edit** → คืน lease →
เขียน `reports/<timestamp>.md` แล้ว exit `0` (ผ่านหมด) หรือ `1` (มีข้อตก)

ต้องเปิดเพลสไว้ใน Roblox Studio ก่อน (MCP server เปิดใน Assistant settings) และ daemon ออฟฟิศต้องรันอยู่ที่ `127.0.0.1:8787`

| ตัวเลือก | ค่า default | ความหมาย |
|---|---|---|
| `--low <วิ>` | 100 | ความยาวเฟส LOW (โรงแรมไม่มีห้องเกรด ≥ 8) |
| `--high <วิ>` | 240 | ความยาวเฟส HIGH (มีห้องเกรด 9 · เฟสหลักที่วัดข้อ ก/ค/ฉ) |
| `--card <id>` | `wmu9xhzs6p` | ผูก lease กับการ์ดใบนี้ (ปิดการ์ด = lease ถูกคืนอัตโนมัติ) |
| `--label <ชื่อ>` | – | ต่อท้ายชื่อไฟล์รายงาน |
| `--no-lease` | – | ข้ามการจอง lease (ดีบักเท่านั้น) |
| `--keep-play` | – | ไม่หยุด Play ตอนจบ (ดีบักเท่านั้น) |
| `--attach` | – | เกาะ Play session ที่รันอยู่แล้ว: ไม่กด Play ไม่ inject ซ้ำ แค่รอผล → เก็บ console → หยุด Play → คืน lease → เขียนรายงาน |

`--attach` มีไว้สำหรับกรณีที่ตัวรันถูกฆ่ากลางทาง (เช่นเทิร์นของเอเจนต์จบก่อน) แต่ Script ที่ inject ไว้
ยังเดินอยู่ใน Play session — งานที่รันไปแล้วจะได้ไม่เสียเปล่า หน้าต่าง low/high ในรายงานอ่านจาก
`env` ของรอบนั้นจริง ไม่ใช่ค่า default ของ flag

ตรวจไวยากรณ์ Luau โดยไม่แตะเพลส (compile อย่างเดียว ไม่รัน): `node tools/syntax-check.js`

## สิ่งที่ตรวจ

| # | check | เนื้อหา |
|---|---|---|
| A | `all-7-guest-types-spawn` | แขกครบทั้ง 7 ชนิดใน `GuestDefs.Types` เกิดจริงภายใน `--high` วินาที |
| B | `celebrity-needs-standard-grade-8` | บังคับให้โรงแรมมีแต่ห้องเกรด ≤ 7 → celebrity ต้องไม่เกิดเลย (และต้องมีแขกชนิดอื่นเกิดเป็นตัวคุม) |
| C | `celebrity-paid-at-standard-rate-4` | ยอดเงินตอน celebrity เช็คเอาท์อยู่ในช่วงเรต `payStandard = 4.0` ไม่ใช่ `payVip = 8.0` |
| D | `shirt-color-pools-are-distinct` | `GuestAppearance.CreateDescription` คืนสีเสื้อคนละพูลสำหรับ backpacker/business/couple/celebrity (เทียบกับ normal ด้วย) |
| E | `no-console-errors-during-run` | ไม่มี error ใน console ระหว่างเฟส low/high (warning แยกรายงาน ไม่นับตก) |
| F | `guest-count-within-budget` | จำนวนแขก active ต่อแปลง ≤ `Reputation.GuestBudget(rep, rooms, treeLevel)` ทุกครั้งที่วัด |

## ผลที่รู้แล้ว: A / C / F แกว่งตามจังหวะ ไม่ใช่บั๊กของ harness

วัดจริง 2 รอบ (20 ก.ย. 2026): low100/high240 ได้ A✅ C✅ F❌(11/งบ10) · low60/high180 ได้ A❌ C❌ F✅
อ่านซอร์สแล้วเจอกลไกที่อธิบายทั้งสองอย่าง (เลขบรรทัดจาก `script_read`):

* **A/C แกว่ง** — `GuestService` บรรทัด 1447-1459: ตัวจับเวลาต่อชนิดยิงแล้ว **รีเซ็ตรอบถัดไปที่บรรทัด 1452
  ก่อน** จะเช็คงบที่บรรทัด 1455 (`if totalActive < budget and ... < shareCap`) ⇒ ถ้าตอน timer ของ celebrity
  ยิงแล้วโรงแรมเต็มงบ โอกาสนั้นถูกทิ้งและต้องรอใหม่อีก 1 รอบเต็ม
  `GuestDefs` บรรทัด 14/35: backpacker `spawnInterval=6` vs celebrity `=60` ⇒ ที่งบเต็ม (วัดได้ 10/10 ทั้งสองเฟส)
  แขกถี่กินสล็อตว่างเกือบทุกครั้ง แขกหายากแทบไม่ได้เกิด — ยิ่งหน้าต่างสั้นยิ่งตก
* **F ทะลุงบ 1 ตัว** — งบถูก "จอง" ที่บรรทัด 1456 ภายใน tick เดียวเท่านั้น แต่การลงทะเบียนจริงเข้า `activeByPlot`
  อยู่ที่บรรทัด 980 ซึ่งเกิด *หลัง* `makeGuestModel` (บรรทัด 936) ที่ yield ตอน
  `Players:CreateHumanoidModelFromDescription` (บรรทัด 301) ทั้งที่โมเดลถูก parent เข้า workspace ไปแล้ว
  (บรรทัด 381) ⇒ tick ถัดไปนับ `totalActive` ได้ไม่ครบ จึงสปอนเกินได้

ตั้งแต่ M1.1 harness บันทึก `plot:GetAttribute("LastGuestCount")` (ตัวนับของเกมเอง) ทุกครั้งที่ทะลุงบ
โน้ตของข้อ F จึงบอกได้ว่า "กี่ครั้งที่ตัวนับของเกมเองยังไม่เกินงบ" = หลักฐานตรงของกลไกข้างบน

⚠️ ทั้งสองข้อเป็นเรื่องของ **โค้ดเกม** ไม่ใช่ harness — ยังไม่ได้แก้ รอ CEO ตัดสินใจ

## ทำงานยังไง

```
run.js ──stdio MCP──> StudioMCP.exe ──> Roblox Studio (Play session)
   │
   ├─ inject  harness/PlaytestHarness.lua  → Script ใน ServerScriptService (ฝั่ง server)
   ├─ inject  harness/ClientRecorder.lua   → LocalScript ใน PlayerGui (ดัก GuestPaid ส่งกลับ server)
   └─ poll    ServerScriptService.PlaytestHarnessResult (StringValue, JSON) จนกว่า status = done
```

* ต้อง inject เป็น Script จริงในเกม ไม่ใช่รันโค้ดตรงๆ เพราะ loop ที่ `task.spawn` จาก execute_luau
  จะตายทันทีที่คำสั่งนั้นจบ และ `require` จาก sandbox ได้โมดูลคนละสำเนา (เช่น `DataService.Get` = nil)
* `ClientRecorder` จำเป็นเพราะ `GuestPaid` เป็น RemoteEvent ที่ server ยิงไปหา client ฝั่งเดียว
  ฝั่ง server จึงอ่านยอดเงินที่จ่ายเองไม่ได้

### เฟสการทดสอบ

1. **LOW** — วางห้องเกรด `2,3,7,7,7,7` (ไม่มี ≥ 8 เลย) แล้ววัดว่า celebrity เกิดไหม
   เพื่อ *แยกตัวแปร* harness ตั้ง `GuestDefs.celebrity.minReputation = 0` ชั่วคราว (แก้ในหน่วยความจำของ
   Play session เท่านั้น) — ปิด gate ชื่อเสียงทิ้ง ให้เหลือ gate เกรดห้องเป็นตัวตัดสินอย่างเดียว
   แล้ว **คืนค่าเดิมทันทีที่จบเฟส**
2. **HIGH** — วางห้องเกรด `2,3,9,9,9,9` อัป tier ถึง `RoomDefs.MaxTier` ผ่านทางของเกมเอง
   (`PlotService.RequestPlaceRoom` / `RequestUpgrade`) จนชื่อเสียง > 3000 ซึ่งเป็นเกณฑ์จริงของ celebrity
   แล้ววัดข้อ A / C / E / F

## ขอบเขตที่ไม่แตะ

* ไม่แก้ค่าถาวรใน `ReplicatedStorage` / `ServerStorage` — แก้เฉพาะสถานะใน DataModel ของ Play ที่หายไปเมื่อกด Stop
* ไม่แตะ `Config.StartingCash`, `RequestRecycleRoom`, `Workspace.ทดสอบ bagidea`, `Workspace.ทดสอบสร้างโมเดล`
* ก่อนจบ harness คืนโปรไฟล์ผู้เล่น (Cash / Plot.Slots / RoomItems / UnlockedSlots / Stats.Built) ตาม snapshot
  ที่ถ่ายไว้ตอนเริ่ม แล้วลบสคริปต์/GUI ชั่วคราวทิ้ง
* จบด้วย Studio กลับ **Edit mode** — ไม่ Save ไม่ Publish

## โครงไฟล์

```
run.js                      ตัวรัน (lease → Play → inject → report → Edit → release)
lib/mcp.js                  MCP stdio client เล็กๆ คุย StudioMCP.exe
harness/PlaytestHarness.lua ตัวทดสอบฝั่ง server (ตัวจริงของชุดทดสอบ)
harness/ClientRecorder.lua  ตัวดัก GuestPaid ฝั่ง client
tools/syntax-check.js       compile-check Luau โดยไม่รัน
reports/<timestamp>.md      รายงาน pass/fail + .console.txt ของรอบนั้น
```
