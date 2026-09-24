# M2 — ไฟล์บนดิสก์ / ตรวจซ้ำตามเวลา / backup + restore

การ์ด `wmu9oqfzbe` · 2026-09-20 · Oribe Souta · v0.1.0 → **v0.2.0**

M1 ตอบได้แค่ว่า "entry อยู่ในไฟล์ไหม ลำดับถูกไหม matcher ตรงไหม" M2 ปิดช่องที่เหลืออีกสาม
ช่อง โดยไม่แตะกฎเดิมแม้แต่ฟิลด์เดียว (พิสูจน์ด้วย `tests/regress-m1-proof.js`)

## §1 ไฟล์ที่ hook ชี้ ต้องมีจริงบนดิสก์

hook ที่อยู่ในไฟล์ ถูกลำดับ ถูก matcher ก็ยังไม่ทำงานถ้า `.js` ที่มันสั่งรันหายไป
(ปลั๊กอินถูกถอด ไฟล์ถูกเปลี่ยนชื่อ deploy ค้างกลางทาง) — Claude Code จะ error ที่ hook นั้น
แล้วเทิร์นก็เดินต่อแบบไม่มีรั้ว ซึ่งคือรูเดียวกับที่ M1 ตั้งใจจะเห็น

* reason ใหม่คือ **`hook-file-missing`** ไม่ใช่ `file-missing` — ชื่อหลังถูกใช้ไปแล้วตั้งแต่ M1
  แปลว่า "ตัว settings.json เองไม่มี" การเอาชื่อเดิมไปใช้ซ้ำจะทำให้ของเก่าที่อ่าน reason อยู่
  ตีความผิดทันที
* ลำดับความร้ายแรง: `missing` → `hook-file-missing` → `reordered` → `mismatch` → `ok`
* path ถูกดึงจาก command โดยเลือก token ที่ **เป็น absolute path** และลงท้ายตรงกับ manifest
  เท่านั้น เพราะ `node C:\Program Files\...\perm.js` แบบไม่ใส่ quote จะแตกเป็นเศษ
  `Files\...\perm.js` ที่ "ลงท้ายตรง" พอดี แต่ไม่มีอยู่จริง → เคยทำให้ฟ้องผิดว่า hook ที่ปกติดี
  หายไป (บั๊กนี้ถูกจับตอนเขียนเทส ไม่ได้หลุดไป deploy) · แยก path ไม่ได้ = `exists:null` และ
  **ไม่ฟ้อง**
* separator ซ้ำถูกยุบก่อนรายงาน (ไฟล์จริงเก็บ `C:\\Users\\…` แบบ double-escape) เพราะ path นี้
  ไปโผล่ใน feed, state.json และ panel — ต้องเป็น path ที่คนเอาไปเปิดต่อได้

## §2 ตรวจซ้ำตามเวลา

* interval อ่านจาก `plugin.json` (`config.checkIntervalMin`, ค่าเริ่มต้น 10 นาที) และถูก override
  ได้ด้วย `data/config.json` (ไฟล์ใน data/ ไม่ถูก deploy ทับ)
* `0` หรือติดลบ = ปิด · ค่าเพี้ยน (เช่นสตริงไทย) = กลับไปใช้ค่าเริ่มต้น ไม่ใช่ปิดเงียบ
* **โพสต์ feed เฉพาะตอน ok↔fail พลิก** — tick ที่สถานะเท่าเดิมไม่โพสต์ ไม่ log ไม่ broadcast และ
  ไม่ดันประวัติ (แต่ยังอัปเดต `last` เพื่อให้ `status` ไม่ดูค้าง)
* timer แขวนไว้ที่ `globalThis` และถูก `clearInterval` ทุกครั้งที่ factory ถูกเรียกใหม่ ไม่งั้น
  ทุก `/plugins/reload` จะทิ้ง timer ค้างไว้อีกตัว (บทเรียนจาก studio-lease) · `unref()` ด้วย

## §3 backup + restore (ไม่มีกู้อัตโนมัติ)

* ทุก check ที่ได้ `ok` จะเก็บไฟล์ลง `data/backup/settings.ok.json` + `backup.json` (เวลา, ขนาด,
  sha256) · ไฟล์เดิมไม่ถูกเขียนซ้ำถ้า sha เท่าเดิม แค่บันทึกว่า "ผ่านอีกครั้ง"
* check ที่ **ไม่ผ่าน** ไม่แตะ backup เด็ดขาด
* `restore` เปล่า ๆ = บอกว่าจะทำอะไร (`ok:false, dryRun:true`) ไม่เขียนอะไรเลย
* `restore confirm=yes` = เขียนทับแบบ atomic และเก็บไฟล์ที่ถูกทับไว้ที่
  `data/backup/rejected/settings.<iso>.json` เป็นหลักฐาน แล้วตรวจซ้ำให้ทันที
* **ห้ามกู้อัตโนมัติ**: ทั้ง boot check และ interval tick เจอไฟล์พังแล้วก็ยังไม่แตะไฟล์ —
  มีเทสยืนยันโดยเฉพาะ และมีเวอร์ชันที่ "กู้เอง" แพตช์กลับเข้าไปเพื่อพิสูจน์ว่าเทสจับได้

## เทส

| ไฟล์ | รัน | ผล |
| --- | --- | --- |
| `tests/check-proof.js` (M1 เดิม ไม่แก้) | `node tests/check-proof.js` | ✅ ผ่านกับโค้ด M2 |
| `tests/check-proof-m2.js` | `node tests/check-proof-m2.js` | ✅ §1/§2/§3 + 6 บั๊กที่เทสจับได้ |
| `tests/regress-m1-proof.js` | `node tests/regress-m1-proof.js` | ✅ M2 ตอบเหมือน M1 ทุกฟิลด์ |
| `tests/deploy-proof.js` (M1 เดิม) | `node tests/deploy-proof.js` | ✅ กับ v0.2.0 ที่ deploy แล้ว |
| `tests/deploy-proof-m2.js` | `node tests/deploy-proof-m2.js` | ✅ v0.2.0 live |

`tests/baseline-m1-index.js` คือสำเนา byte-for-byte ของ index.js v0.1.0 ที่เคย deploy ไว้ —
`regress-m1-proof.js` บูตทั้งสองเวอร์ชันบน workspace เดียวกันแล้วเทียบคำตอบทีละฟิลด์ **ห้ามแก้ไฟล์นี้**

บั๊กที่แพตช์กลับเข้าไปเพื่อพิสูจน์ว่าเทสมีฟัน: ไม่ตรวจไฟล์บนดิสก์ · คว้า token แรกที่ลงท้ายตรง
(ฟ้องผิด + รายงาน path ดิบ) · โพสต์ feed ทุก tick · ไม่บังคับ confirm · tick แล้วกู้เอง ·
ไม่เคลียร์ timer ตอน reload

## เคสไฟล์หาย ทำไมไม่ยิงผ่าน HTTP

จะให้ live check ได้ `hook-file-missing` ต้องมี command ในไฟล์จริงที่ชี้ไปไฟล์ที่ไม่มี — นั่นแปลว่า
ต้องแก้ `workspace/.claude/settings.json` ของออฟฟิศ หรือย้าย `daemon/perm.js` ออกจากใต้เท้าทุก
agent ในตึก ทั้งสองอย่างห้าม · `deploy-proof-m2.js` จึงโหลด **index.js ตัวที่ deploy แล้ว** เข้า
process แล้วยิงกับ workspace ชั่วคราว + ไฟล์ hook ชั่วคราว — bytes ที่ทดสอบยังเป็นของที่ติดตั้งจริง
แต่ไม่มีอะไรของจริงถูกแตะ

## rollback

คัดลอก `workspace/out/hook-integrity-watchdog-0.1.0-deployed-backup/` ทับ
`plugins/hook-integrity-watchdog/` แล้ว `POST /plugins/reload` (header `x-bagidea-ui: 1`)
