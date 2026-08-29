# 🌳 ต้นไม้เก่าเเก่ เเละ โรงเเรม (Hotel Tree Tycoon)

เกม **Roblox แนว Tycoon** — ผู้เล่นสร้างโรงแรมบน "ต้นไม้ยักษ์" ประจำแปลงของตัวเอง อัปเกรดต้นไม้เพื่อปลดช่องวางห้อง สุ่ม/คราฟห้องพัก แล้วรับลูกค้า NPC ที่เดินขึ้นไปเข้าพักจริง ๆ ตามบันได กิ่งไม้ และลิฟต์

> repo นี้เก็บ **โค้ดเกม (Luau)** ที่ export จากไฟล์เพลส — ดูหัวข้อ [ขอบเขตของ repo](#-ขอบเขตของ-repo-สำคัญ)
> place: `136109169657302` · ภาษาในเกม: UI ภาษาอังกฤษ · คอมเมนต์โค้ดภาษาไทย

---

## 🎮 ระบบหลักในเกม

| ระบบ | รายละเอียด |
|---|---|
| 🌳 **ต้นไม้ 5 ระดับ** | L1→L5 ปลดช่องวางห้อง 6 → 15 → 33 → 42 → **66 ช่อง** · อัปเกรดต้องใช้ทั้งเงิน ชื่อเสียง และปลดช่องครบก่อน |
| 🏠 **ห้องพัก** | 7 โมเดล × เกรด F→SSS (9 ระดับ) × tier · สุ่มจากแท่นสุ่ม หรือคราฟจากวัตถุดิบ |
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
src/                          โค้ดทั้งหมด 46 สคริปต์ (จัดโครงแบบ Rojo)
├── ReplicatedStorage/Modules/    นิยามข้อมูล + สูตรคำนวณ (Config, RoomDefs, GuestDefs, Reputation, ShopDefs, ...)
├── ServerScriptService/
│   ├── Main.server.luau          บูตทุก service ตามลำดับ
│   ├── ProfileStore.luau         ระบบเซฟ (third-party)
│   └── Services/                 PlotService, GuestService, EconomyService, ShopService, MaterialService, ...
├── StarterGui/                   UI controller ทุกหน้าจอ (Hotbar, Inventory, Shop, Roll, Craft, ...)
├── StarterPlayer/                effect ฝั่งผู้เล่น + แถบสถานะห้อง
├── StarterPack/                  พรมบิน
└── ServerStorage/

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

## ⚠️ ขอบเขตของ repo (สำคัญ)

repo นี้มี **เฉพาะโค้ด** — สิ่งเหล่านี้ยังอยู่แค่ในไฟล์เพลสบน Roblox:

- โมเดลต้นไม้ `Hotel Tree Level 1..5`
- โมเดลห้องพัก `ห้องพักธรรมดา-1..7`
- โมเดลในโฟลเดอร์ `ตำแหน่งวางโมเดลต่างๆ` (Shop, จุดสุ่มห้อง, แท่นคราฟไอเทม, ที่อัปเกรดกระเป๋า, ลานดรอปวัตถุดิบ)
- โมเดลพื้นที่เล่น, ไอเทมขาย, พรมบิน, GUI instance และค่า property ต่าง ๆ

**ถ้าต้องการให้ clone แล้วเปิดเล่นได้ทันที** ให้เพิ่มไฟล์เพลสเข้ามาด้วย:

1. ใน Studio: `File → Save to File As...` → เซฟเป็น `place/HotelTree.rbxl`
2. ถ้าไฟล์ใหญ่เกิน 50 MB ให้ใช้ [Git LFS](https://git-lfs.com): `git lfs track "*.rbxl"`
   (GitHub ปฏิเสธไฟล์เดี่ยวที่เกิน 100 MB)

---

## 🚧 เช็กลิสต์ก่อนปล่อยเกมจริง

- [ ] **ลบคำสั่งโกงเงิน** — `src/ServerScriptService/DevCash_TEMP.server.luau` + `src/StarterPlayer/StarterPlayerScripts/DevCashClient.client.luau` (พิมพ์ `/money` ได้เงิน · **ไม่มี guard IsStudio**)
- [ ] ลบค่าทดสอบที่ guard ด้วย `IsStudio` (แจกห้อง SSS, แจกพรมบิน, `DbgLoad`) — รายการเต็มอยู่ใน `PROJECT_HANDOFF.md`
- [ ] เพิ่มห้อง VIP (ชื่อโมเดลลงท้าย `_vip`) ไม่งั้นลูกค้า Celebrity จะไม่มาเลย

---

## 🛠️ พัฒนาด้วย

Roblox Studio · Luau · [Rojo](https://rojo.space) · [ProfileStore](https://github.com/MadStudioRoblox/ProfileStore) (ระบบเซฟ)
