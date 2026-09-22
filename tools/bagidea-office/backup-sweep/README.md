# Backup Sweep

**อะไร** ปลั๊กอิน BagIdea Office ที่สแกนทั้งออฟฟิศหาไฟล์สำรองแบบ ad-hoc (`.bak*` / `.old*` / `.orig` / `.backup*` / `*-YYYYMMDD` copies) จัดกลุ่มตามโปรเจกต์/ปลั๊กอิน พร้อมอายุ ขนาด และ diff เทียบกับไฟล์จริงที่มันสำรองไว้ แสดงเป็นบอร์ดเดียว

**ทำไม** ทุกครั้งที่ Souta/Rin ทำงานเสี่ยง (patch daemon, deploy plugin) จะ copy `.bak-YYYYMMDD` ไว้เอง ไฟล์พวกนี้ไม่มีใครตามเก็บ นอนปนกับของจริง และโผล่ใน `git status` ตอนเจ้าของจะ commit/ship
ตอนเริ่มโปรเจกต์ (22 ก.ย. 2026) มี 12 ไฟล์ใน workspace และอีก 4 ไฟล์ใน `daemon/` ที่ git มองเป็น untracked

**หลักการ (ล็อกตั้งแต่วันแรก)**
- read-only เป็นค่าเริ่มต้น เหมือน Ship Board: `scan` / `status` / `list` / `diff` ไม่แตะไฟล์ใดๆ
- `archive` (ย้ายเข้า `workspace/_trash/backup-sweep/<date>/`) และ `purge` (ลบจริง) ต้องสั่งเองพร้อม `confirm=yes` เท่านั้น ไม่มีอะไรทำงานอัตโนมัติ
- ห้ามแตะ core ของโปรแกรม (daemon/godot/shell/cli) ทุกอย่างเป็นปลั๊กอินตาม `docs/guide/plugins.md`
- ไม่เดินเข้า `node_modules`, `.git`, `_trash` เอง

**ผู้ใช้** ทุก agent ที่ backup มือเอง (Souta, Rin) และเจ้าของตอนก่อน commit/ship

**เกณฑ์สำเร็จ 1 ข้อ** เปิดบอร์ดแล้วเห็นไฟล์สำรองกำพร้าทุกไฟล์ในออฟฟิศพร้อมคำตอบว่า "ต่างจากของจริงไหม กี่บรรทัด" โดยที่ปลั๊กอินไม่เคยลบหรือย้ายอะไรเองแม้แต่ไฟล์เดียว

## Milestones
- [ ] M1 · สเปก (Rin): กติกาจับคู่ backup ↔ ไฟล์จริง, รูปแบบผลลัพธ์, คำสั่ง + args, สิ่งที่ห้ามทำ, test matrix — `spec/backup-sweep-spec.md`
- [ ] M2 · scan + diff read-only (Souta): `plugin.json` + `index.js` + tests รันกับ workspace จริงแล้วได้ตัวเลขตรงกับ `Get-ChildItem`
- [ ] M3 · panel.html บอร์ดเดียว (Souta) + `archive`/`purge` แบบ confirm-only มี backup ก่อนย้ายทุกครั้ง
- [ ] M4 · deploy ลง `app/plugins/backup-sweep` ตาม `deploy-office-plugin-upd` + สแกนสดรอบแรกให้ CEO

## โครงโฟลเดอร์
```
spec/      สเปก + test matrix (Rin)
plugin/    ตัวปลั๊กอิน: plugin.json, index.js, panel.html, tests/ (Souta)
out/       รายงานและหลักฐานต่อ milestone
```

## วิธีรัน (จะเติมเมื่อ M2 เสร็จ)
```
curl -s -X POST http://127.0.0.1:8787/plugin/backup-sweep/cmd -H "content-type: application/json" -d "{\"cmd\":\"scan\"}"
```

## บันทึกการตัดสินใจ
- 2026-09-22 CEO อนุมัติ ข้อเสนอโดย meguro-rin + oribe-souta · Rin นำสเปก Souta นำโค้ด ตามแบบ Save Guard
