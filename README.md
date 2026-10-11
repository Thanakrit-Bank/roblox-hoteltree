# 🌳 ต้นไม้เก่าเเก่ เเละ โรงเเรม (Hotel Tree Tycoon)

เกม **Roblox แนว Tycoon** — ผู้เล่นสร้างโรงแรมบน "ต้นไม้ยักษ์" ประจำแปลงของตัวเอง อัปเกรดต้นไม้เพื่อปลดช่องวางห้อง สุ่มห้องจากแท่นสุ่ม หรือเก็บวัตถุดิบ+ขุด Item Core มาคราฟห้องโซน แล้วรับลูกค้า NPC ที่เดินขึ้นไปเข้าพักจริง ๆ ตามบันได กิ่งไม้ และลิฟต์

> repo นี้เก็บ **ทั้งโค้ด (Luau) และไฟล์เพลส** — clone แล้วเปิดเล่นได้เลย ([ต้องมี Git LFS](#-clone-มาแล้วเปิดยังไง))
> place: `136109169657302` · ภาษาในเกม: UI ภาษาอังกฤษ · คอมเมนต์โค้ดภาษาไทย

---

## 🎮 ระบบหลักในเกม

| ระบบ | รายละเอียด |
|---|---|
| 🌳 **ต้นไม้ 5 ระดับ** | L1→L5 ปลดช่องวางห้อง 6 → 15 → 33 → 42 → **66 ช่อง** · อัปเกรดต้องใช้ทั้งเงิน ชื่อเสียง และปลดช่องครบก่อน (เหยียบแท่นอัปเกรด → popup ยืนยัน) |
| 🏠 **ห้องพัก** | เกรด F→SS (8 ระดับ) × tier 1-10 · **ห้องสุ่ม** `StandardRoom1-7` จากแท่นสุ่ม (เสนอ 4 ห้อง/รอบ + pity) · **ห้องคราฟ** 90 แบบ (9 zone × 5 ต้น × ธรรมดา/VIP) |
| 🚶 **ลูกค้า NPC** | 7 ชนิด (Backpacker → Celebrity) เดินขึ้นต้นไม้ด้วย pathfinding จริง เข้า-ออกห้องผ่านประตู ใช้ลิฟต์ขึ้นชั้นบน (L3+) · ขาลงเดินย้อนรอยเท้าที่บันทึกตอนขึ้น · ลูกค้า VIP เข้าห้อง VIP |
| ⭐ **ชื่อเสียง (Reputation)** | คำนวณจากห้องที่มีอยู่จริง (สเกล log2) → คุมความถี่ผู้เข้าพัก ชนิดลูกค้าที่ปลดล็อก และงบ NPC ต่อแปลง |
| 💰 **เศรษฐกิจ** | ลูกค้าจ่ายตอน checkout (รายได้ห้อง × เวลาพัก × ตัวคูณชนิดลูกค้า) · รายได้ออฟไลน์คิดตาม occupancy จริง · เงินเริ่มต้น 1,000 (Studio 100B) |
| 🏪 **ร้านค้า + กระเป๋า** | 6 ไอเทมขาย (ยาเลือด/ยาความเร็ว/คบเพลิง/เชือก/จอบ/ขวาน) + พรมบิน (ซ่อน) มี tag `passive`/`active` · กระเป๋า 10 ระดับ คิดความจุแท็บ Items เป็นยูนิต (100 → 1,500) · hotbar ช่องไม่จำกัด |
| 🤚 **ช่อง off-hand** | ถือไอเทม `passive` ไว้มือซ้าย — effect ทำงานต่อ แต่กดใช้ไม่ได้ |
| 🌾 **เก็บวัตถุดิบ** | ลานเก็บกลางลานเดียวของทั้งเกม (ปุ่ม HUD วาร์ปไป) · ต้น 45 ชนิดใน 9 zone ดรอปชิ้นส่วนจริงของต้น · จอบ/ขวานให้โบนัสตามกลุ่มวัตถุดิบ |
| ⛏️ **Item Core** | ขุดหิน F→SS Stone ได้ Core ตามเกรด (มี cooldown ต่อ tier) — ใช้คราฟห้อง |
| 🛠️ **คราฟห้อง** | วัตถุดิบของต้น ×10 + Core ×1 + เงิน → ห้องโซน (เกรดตาม Core · VIP 3%) · ปลดสูตรราย zone ด้วย Blueprint (ดรอป 0.5%) · รีไซเคิลคืนวัตถุดิบ 30% |
| ☁️ **อื่น ๆ** | เมฆลอย, ลิฟต์, stamina, safe zone, พรมบิน, ระบบอัปเกรดแท่นสุ่ม (luck multiplier) |

---

## 📁 โครงสร้าง repo

```
src/                          สคริปต์ทั้งหมด 68 ไฟล์ (จัดโครงแบบ Rojo · 55 ไฟล์ไม่นับ ServerStorage/Workspace)
├── ReplicatedStorage/Modules/    นิยามข้อมูล + สูตรคำนวณ (Config, RoomDefs, RoomModelDefs, GuestDefs, Reputation, ShopDefs, RecipeDefs, ...)
├── ServerScriptService/
│   ├── Main.server.luau          บูตทุก service ตามลำดับ
│   ├── ProfileStore.luau         ระบบเซฟ (third-party)
│   ├── DebugCommands / DevCash_TEMP   คำสั่งเทส (Studio-only) / โกงเงิน /money (⚠️ ลบก่อนปล่อย)
│   └── Services/                 PlotService, GuestService, EconomyService, ShopService, MaterialService, OreService, CraftService, ...
├── StarterGui/                   UI controller ทุกหน้าจอ (HUD, Hotbar, Inventory, Shop, Craft, RoomManage, TreeUpgrade, ...)
├── StarterPlayer/                effect ฝั่งผู้เล่น + แถบสถานะห้อง + effect เกรดห้อง
├── StarterPack/                  พรมบิน
├── ServerStorage/                สคริปต์สำรอง (_Backup_*) ที่อยู่ในเพลส
└── Workspace/                    สคริปต์ในโมเดลมด (AntVoxel)

scripts/export_from_studio.py  เซิร์ฟเวอร์รับสคริปต์จาก Studio มาเขียนลง src/ (ใช้ตอน Update Repo)
tools/bagidea-office/         ซอร์สเครื่องมือออฟฟิศที่ใช้ขับ Studio (ปลั๊กอิน, playtest harness)

place/HotelTree.rbxl          ไฟล์เพลสเต็ม (โมเดล/ต้นไม้/ห้อง/GUI ทั้งหมด) — เก็บผ่าน Git LFS
default.project.json          แผนที่ให้ Rojo sync src/ กลับเข้า Studio
CLAUDE.md                     คู่มือสถาปัตยกรรม/กติกาโปรเจกต์ — อ่านก่อนแก้โค้ด
PROJECT_HANDOFF.md            สถานะงาน + TODO + บันทึกทุกรอบการพัฒนา
```

### การตั้งชื่อไฟล์ (มาตรฐาน Rojo)
| ชื่อไฟล์ | กลายเป็น |
|---|---|
| `Name.luau` | `ModuleScript` |
| `Name.server.luau` | `Script` (เซิร์ฟเวอร์) |
| `Name.client.luau` | `LocalScript` (ผู้เล่น) |
| `Name/init.*.luau` | สคริปต์ที่มีสคริปต์ลูกอยู่ข้างใน |

---

## 🔧 วิธีเอาโค้ดกลับเข้า Studio (Rojo)

```bash
aftman add rojo-rbx/rojo     # ครั้งแรกครั้งเดียว
rojo serve
```

จากนั้นใน Studio: **Plugins → Rojo → Connect** แล้วโค้ดใน `src/` จะ sync เข้าเพลสอัตโนมัติ

---

## 📥 clone มาแล้วเปิดยังไง

ไฟล์เพลสเก็บผ่าน **[Git LFS](https://git-lfs.com)** — ถ้าไม่ได้ติดตั้งไว้จะได้ไฟล์ pointer ขนาด 133 bytes แทนเพลสจริง

```bash
git lfs install          # ครั้งแรกครั้งเดียวต่อเครื่อง
git clone https://github.com/Thanakrit-Bank/roblox-hoteltree.git
```

แล้วเปิด `place/HotelTree.rbxl` ด้วย Roblox Studio ได้เลย

### ทำไมต้องมีทั้ง `src/` และไฟล์เพลส
| | เก็บอะไร | ใช้ตอนไหน |
|---|---|---|
| `src/` | โค้ด 68 ไฟล์เป็น text | อ่าน/รีวิว/ดู diff/ย้อนเวอร์ชันโค้ด (git ทำงานได้เต็มที่) |
| `place/HotelTree.rbxl` | ทุกอย่างรวมกัน (โมเดลต้นไม้ L1-5, ห้องพัก `Hotel Room`, วัตถุดิบ `Hotel Material`, โฟลเดอร์ `ตำแหน่งวางโมเดลต่างๆ`, GUI, พรมบิน, ค่า property) — ⚠️ ไฟล์ใน repo อัปเดตล่าสุด 2026-09-23 อาจตามหลังเพลสบน Roblox | เปิดเล่น/แก้จริงใน Studio |

⚠️ **ไฟล์เพลสเป็น binary** — git แสดง diff ไม่ได้และ merge ไม่ได้ · ถ้าจะแก้พร้อมกันหลายคน ให้ตกลงกันว่าใครถือเพลสอยู่ แล้วอัปเดตเป็นรอบ ๆ
⚠️ **อัปเดตเพลสใหม่ทุกครั้งที่แก้โมเดล** — `Ctrl+S` ใน Studio ก่อน แล้วค่อย `File → Save to File As...` ทับไฟล์เดิม

---

## 🚧 เช็กลิสต์ก่อนปล่อยเกมจริง

- [ ] **ลบคำสั่งโกงเงิน** — `src/ServerScriptService/DevCash_TEMP.server.luau` + `src/StarterPlayer/StarterPlayerScripts/DevCashClient.client.luau` (`/money` = +500B ให้**ทุกคนในเซิร์ฟเวอร์** · guard แค่ Studio / dev id / เจ้าของเกม ⇒ ยังใช้ได้ในเกมจริง)
- [ ] ลบค่าทดสอบที่ guard ด้วย `IsStudio` (seed ห้องในคลัง, แจกพรมบิน, `DbgLoad`, `DebugCommands`) และตั้ง `Config.TeleportToPlotOnSpawn` กลับเป็น `true` — รายการเต็มอยู่ใน `PROJECT_HANDOFF.md` §4
- [ ] ปิด log telemetry ลูกค้า (`[GuestWalk]`/`[GuestTelemetry]`) หรือย่อให้เบาลง ก่อนเปิดเซิร์ฟเวอร์จริงที่มีลูกค้าเยอะ

---

## 🛠️ พัฒนาด้วย

Roblox Studio · Luau · [Rojo](https://rojo.space) · [ProfileStore](https://github.com/MadStudioRoblox/ProfileStore) (ระบบเซฟ)
