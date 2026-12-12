# 🌳 ต้นไม้เก่าเเก่ เเละ โรงเเรม (Hotel Tree Tycoon)

เกม **Roblox แนว Tycoon** — ผู้เล่นสร้างโรงแรมบน "ต้นไม้ยักษ์" ประจำแปลงของตัวเอง อัปเกรดต้นไม้เพื่อปลดช่องวางห้อง สุ่ม/คราฟห้องพัก แล้วรับลูกค้า NPC ที่เดินขึ้นไปเข้าพักจริง ๆ ตามบันได กิ่งไม้ และลิฟต์

> repo นี้เก็บ **ทั้งโค้ด (Luau) และไฟล์เพลส** — clone แล้วเปิดเล่นได้เลย ([ต้องมี Git LFS](#-clone-มาแล้วเปิดยังไง))
> place: `136109169657302` · ภาษาในเกม: UI ภาษาอังกฤษ · คอมเมนต์โค้ดภาษาไทย

---

## 🎮 ระบบหลักในเกม

| ระบบ | รายละเอียด |
|---|---|
| 🌳 **ต้นไม้ 5 ระดับ** | L1→L5 ปลดช่องวางห้อง 6 → 15 → 33 → 42 → **66 ช่อง** · อัปเกรดต้องใช้ทั้งเงิน ชื่อเสียง และปลดช่องครบก่อน |
| 🏠 **ห้องพัก** | `StandardRoom` 7 แบบ + ห้องธีม 45 แบบ (ทุกแบบมีรุ่น `_vip`) = 97 โมเดลใน `ReplicatedStorage.RoomModels` × เกรด F→SSS (9 ระดับ) × tier · สุ่มจากแท่นสุ่ม หรือคราฟจากวัตถุดิบ |
| 🚶 **ลูกค้า NPC** | 7 ชนิด (Backpacker → Celebrity) เดินขึ้นต้นไม้ด้วย pathfinding จริง เข้า-ออกห้องผ่านประตู ใช้ลิฟต์ขึ้นชั้นบน |
| ⭐ **ชื่อเสียง (Reputation)** | คำนวณจากห้องที่มีอยู่จริง (สเกล log2) → คุมความถี่ผู้เข้าพัก ชนิดลูกค้าที่ปลดล็อก และงบ NPC ต่อแปลง |
| 💰 **เศรษฐกิจ** | รายได้ต่อห้อง × ตัวคูณชนิดลูกค้า · รายได้ออฟไลน์คิดตาม occupancy จริง |
| 🏪 **ร้านค้า + กระเป๋า** | 6 ไอเทม (ยา/คบเพลิง/เชือก/จอบ/ขวาน) มี tag `passive`/`active` · กระเป๋า 5 ระดับคุมทั้ง stack และจำนวนช่องพก |
| 🤚 **ช่อง off-hand** | ถือไอเทม `passive` ไว้มือซ้าย — effect ทำงานต่อ แต่กดใช้ไม่ได้ |
| 🌾 **เก็บวัตถุดิบ** | ลานดรอปประจำแปลง สุ่ม harvestable ตามพื้นที่ · จอบ/ขวานให้โบนัสตามกลุ่มวัตถุดิบ |
| ☁️ **อื่น ๆ** | เมฆลอย, ลิฟต์, stamina, safe zone, พรมบิน, ระบบอัปเกรดแท่นสุ่ม (luck multiplier) |

---

## 📁 โครงสร้าง repo

```
src/                          โค้ดทั้งหมด 76 ไฟล์ .luau = สคริปต์ใช้งาน 67 + สำรอง `_Backup*` 9 (จัดโครงแบบ Rojo)
├── ReplicatedStorage/Modules/    นิยามข้อมูล + สูตรคำนวณ (Config, RoomDefs, GuestDefs, Reputation, ShopDefs, ...)
├── ServerScriptService/
│   ├── Main.server.luau          บูตทุก service ตามลำดับ
│   ├── ProfileStore.luau         ระบบเซฟ (third-party)
│   ├── GuestMoverV2.luau         ตัวเดินลูกค้ารุ่น 2 (+ GuestMoverV2_TestDriver) · DebugCommands · DevCash_TEMP (ลบก่อนปล่อย)
│   └── Services/                 PlotService, GuestService, EconomyService, ShopService, MaterialService, ...
├── StarterGui/                   UI controller ทุกหน้าจอ (Hotbar, Inventory, Shop, Roll, Craft, ...)
├── StarterPlayer/                effect ฝั่งผู้เล่น + แถบสถานะห้อง
├── ServerStorage/                พรมบิน (FlyingCarpet — ย้ายมาจาก StarterPack ตั้งแต่ place v4287), RoomPlaceHandler, โค้ดสำรอง `_Backup*` 9 ไฟล์ (ไม่ได้รัน)
└── Workspace/                    สคริปต์มดในโมเดล AntVoxel_BagIdea_V3 / V4 / V5

place/HotelTree.rbxl          ไฟล์เพลสเต็ม (โมเดล/ต้นไม้/ห้อง/GUI ทั้งหมด) — เก็บผ่าน Git LFS
default.project.json          แผนที่ให้ Rojo sync src/ กลับเข้า Studio
CLAUDE.md                     คู่มือสถาปัตยกรรม/กติกาโปรเจกต์ — อ่านก่อนแก้โค้ด
PROJECT_HANDOFF.md            สถานะงาน + TODO + บันทึกทุกรอบการพัฒนา
```

> เพลส v4288 มีสคริปต์ 77 ตัว (ไม่นับ `_Backup*` — นับโดย Publish Preflight baseline 4288) · 67 ตัวอยู่ใน `src/` · อีก 10 ตัวเป็นสคริปต์ของโมเดลตกแต่งใน Workspace (McDonald's 6, Treehouse `RemoveScript` 2, AntGaitFK ในโมเดลซ้ำ 2) ซึ่งอยู่แค่ในไฟล์เพลส ไม่ได้ export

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
| `src/` | โค้ด 76 ไฟล์เป็น text | อ่าน/รีวิว/ดู diff/ย้อนเวอร์ชันโค้ด (git ทำงานได้เต็มที่) |
| `place/HotelTree.rbxl` | ทุกอย่างรวมกัน (โมเดลต้นไม้ L1-5, ห้องพัก 7 แบบ, โฟลเดอร์ `ตำแหน่งวางโมเดลต่างๆ`, GUI, พรมบิน, ค่า property) | เปิดเล่น/แก้จริงใน Studio |

⚠️ **ไฟล์เพลสเป็น binary** — git แสดง diff ไม่ได้และ merge ไม่ได้ · ถ้าจะแก้พร้อมกันหลายคน ให้ตกลงกันว่าใครถือเพลสอยู่ แล้วอัปเดตเป็นรอบ ๆ
⚠️ **อัปเดตเพลสใหม่ทุกครั้งที่แก้โมเดล** — `Ctrl+S` ใน Studio ก่อน แล้วค่อย `File → Save to File As...` ทับไฟล์เดิม

---

## 🚧 เช็กลิสต์ก่อนปล่อยเกมจริง

- [ ] **ลบคำสั่งโกงเงิน** — `src/ServerScriptService/DevCash_TEMP.server.luau` + `src/StarterPlayer/StarterPlayerScripts/DevCashClient.client.luau` (พิมพ์ `/money` ได้เงิน · **ไม่มี guard IsStudio**)
- [ ] ลบค่าทดสอบที่ guard ด้วย `IsStudio` (แจกห้อง SSS, แจกพรมบิน, `DbgLoad`) — รายการเต็มอยู่ใน `PROJECT_HANDOFF.md`
- [x] เพิ่มห้อง VIP (ชื่อโมเดลลงท้าย `_vip`) — มีแล้ว 45 โมเดลใน `RoomModels` (`RoomModelDefs` สร้าง id `_vip`, `GuestService.padIsVip` จับจากท้ายชื่อ) · ยังไม่ได้พิสูจน์ใน Play ว่าลูกค้า Celebrity มาจริง

---

## 🛠️ พัฒนาด้วย

Roblox Studio · Luau · [Rojo](https://rojo.space) · [ProfileStore](https://github.com/MadStudioRoblox/ProfileStore) (ระบบเซฟ)
