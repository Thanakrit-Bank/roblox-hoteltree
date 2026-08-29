# ต้นไม้เก่าเเก่ เเละ โรงเเรม (Hotel Tree Tycoon)

เกม Roblox แนว Tycoon — ผู้เล่นสร้างโรงแรมบนต้นไม้ อัปเกรดต้นไม้ 5 ระดับ วางห้องพัก และรับลูกค้า NPC
place: `136109169657302`

## โครงสร้าง repo

| ที่ | คืออะไร |
|---|---|
| `src/` | **โค้ดทั้งหมด** ที่ export จากเพลส (46 สคริปต์) จัดโครงแบบ Rojo |
| `default.project.json` | แผนที่ให้ [Rojo](https://rojo.space) sync `src/` กลับเข้า Roblox Studio |
| `CLAUDE.md` | คู่มือสถาปัตยกรรม/กติกาของโปรเจกต์ (อ่านก่อนแก้โค้ด) |
| `PROJECT_HANDOFF.md` | สถานะงาน + TODO + บันทึกทุกรอบการพัฒนา |

### การตั้งชื่อไฟล์ (มาตรฐาน Rojo)
- `Name.luau` → ModuleScript
- `Name.server.luau` → Script (ฝั่งเซิร์ฟเวอร์)
- `Name.client.luau` → LocalScript (ฝั่งผู้เล่น)
- `Name/init.*.luau` → สคริปต์ที่มีสคริปต์ลูกอยู่ข้างใน

## ⚠️ repo นี้เก็บ "โค้ด" ไม่ใช่ "ตัวเกมทั้งหมด"

สิ่งที่ **ไม่ได้** อยู่ใน git และยังอยู่แค่ในไฟล์เพลสบน Roblox:
- โมเดลต้นไม้ `Hotel Tree Level 1..5`
- โมเดลห้องพัก `ห้องพักธรรมดา-1..7`
- โมเดลในโฟลเดอร์ `ตำแหน่งวางโมเดลต่างๆ` (Shop / จุดสุ่มห้อง / แท่นคราฟ / ลานดรอป ฯลฯ)
- โมเดลพื้นที่เล่น, ไอเทมขาย, พรมบิน, เสียง/รูป และค่า property ของ instance ต่าง ๆ

**ถ้าจะให้ clone แล้วเล่นได้จริง** ต้องเพิ่มไฟล์เพลสด้วย:
1. ใน Studio: `File → Save to File As...` → เซฟเป็น `place/HotelTree.rbxl` ในโฟลเดอร์นี้
2. ถ้าไฟล์ใหญ่เกิน 50 MB ให้ใช้ [Git LFS](https://git-lfs.com) (`git lfs track "*.rbxl"`) — GitHub ปฏิเสธไฟล์เดี่ยวที่เกิน 100 MB

## วิธี sync โค้ดกลับเข้า Studio (Rojo)

```bash
aftman add rojo-rbx/rojo
rojo serve
```
แล้วในเมนู Studio: Plugins → Rojo → Connect

## ⚠️ ก่อนปล่อยเกมจริง
- ลบ `src/ServerScriptService/DevCash_TEMP.server.luau` + `src/StarterPlayer/StarterPlayerScripts/DevCashClient.client.luau` (คำสั่งโกงเงิน `/money` — **ไม่มี guard IsStudio**)
- ดูรายการค่าทดสอบอื่น ๆ ที่ต้อง revert ใน `PROJECT_HANDOFF.md`
