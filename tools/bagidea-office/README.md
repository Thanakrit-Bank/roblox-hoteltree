# BagIdea Office — เครื่องมือที่ใช้ขับ Roblox Studio ของเพลสนี้

โฟลเดอร์นี้คือ **ซอร์สของเครื่องมือฝั่งออฟฟิศ** (BagIdea Office) ที่ทีมใช้ขับ Roblox Studio
สำหรับเพลส "ต้นไม้เก่าเเก่ เเละ โรงเเรม" (placeId 136109169657302) — เก็บไว้ในรีโปนี้เพื่อให้
โค้ดเครื่องมือกับโค้ดเกมเดินไปด้วยกัน ไม่ใช่ของที่รันจากในรีโปโดยตรง

เก็บเฉพาะ **ซอร์ส** เท่านั้น — ไม่มี `data/`, `out/`, `backup/`, `reports/`, ไฟล์ `*.bak*`,
`*.log`, รูป png/jpg, `node_modules/` และ `package-lock.json`

---

## plugins/ — ปลั๊กอิน 7 ตัว

| id | ทำอะไร |
|---|---|
| `studio-save-guard` | เซฟเพลสขึ้น Roblox ผ่านเมนู File ▸ Save to Roblox แล้วพิสูจน์จาก log ของ Studio ว่าเซฟติดจริง + สแกนสุขภาพเพลสแบบอ่านอย่างเดียว (ชื่อซ้ำ / ชิ้นที่ไม่ anchor) |
| `studio-lease` | กุญแจจองตัว Studio ทีละเอเจนต์ กันสองเซสชันขับ Studio ตัวเดียวกันชนกัน |
| `studioshot` | ถ่ายรูปโมเดลในเพลสด้วยกล้องที่จัดเฟรมให้เอง (hero / turntable) |
| `save-preview-gate` | ถ่าย before/after รอบการแก้ แล้ว diff ให้ดูว่าพาร์ตไหนเปลี่ยนไปบ้างก่อนจะเซฟ |
| `ship-board` | กระดานรวมว่าฝั่ง git มีอะไรค้าง commit และฝั่ง Roblox มี save ค้างหลัง publish กี่ครั้ง (อ่านอย่างเดียว) |
| `run-clock` | นาฬิกาจับเวลารอบงาน ยิง checkpoint เตือนก่อนรอบจะโดนตัดที่ 30 นาที |
| `lightbox` | คลังรูปที่ถ่ายไว้ทั้งหมด ค้นหา/จับคู่ before-after ได้ |

## playtest-harness/ — HotelSuite Playtest Harness
สคริปต์ Luau + ตัวรันฝั่ง node ที่ใช้ playtest เพลสแบบอัตโนมัติแล้วเก็บผลเป็นรอบ ๆ
(`harness/` คือฝั่งที่ไปวางในเพลส, `run.js` + `lib/` + `tools/` คือฝั่งที่รันนอก Studio)

## backup-sweep/ — Backup Sweep
เครื่องมือสแกน/จับคู่ไฟล์สำรองที่ค้างอยู่ในเครื่องแบบอ่านอย่างเดียว พร้อม spec และเทส

## docs/ — เอกสาร spec / test ของแต่ละปลั๊กอิน
`docs/<plugin-id>/` เก็บ `docs/`, `spec/`, `tests/`, `README.md` ของโปรเจกต์ปลั๊กอินนั้น
หมายเหตุ: `docs/studio-build-health-panel/` คือเอกสารของงาน Build Health Panel ซึ่ง
**ต่อยอดอยู่บนปลั๊กอิน `studio-save-guard` ตัวเดียวกัน** (plugin.json id เดียวกัน) เลยแยกโฟลเดอร์เอกสารไว้

---

## วิธีติดตั้งกลับ

```bash
# 1) copy ปลั๊กอินที่ต้องการกลับเข้าที่เดิม (ทำทีละตัวหรือทั้งโฟลเดอร์ก็ได้)
cp -r tools/bagidea-office/plugins/<id>  <BagIdeaOffice>/app/plugins/<id>

# 2) สั่งให้ daemon โหลดปลั๊กอินใหม่
curl -s -X POST http://127.0.0.1:8787/plugins/reload -H "x-bagidea-ui: 1"
```

- โฟลเดอร์ `data/` ของแต่ละปลั๊กอินไม่ได้เก็บมาด้วย — ปลั๊กอินสร้างขึ้นใหม่เองตอนรันครั้งแรก
  (ค่าตั้งต้นของ `studio-save-guard` อยู่ใน `plugins/studio-save-guard/config/*.default.json`)
- `studio-lease/hook/pretooluse.js` กับ `run-clock/hook/posttooluse.js` เป็น hook ที่ต้องถูก
  wire ไว้ใน `settings.json` ของ workspace ด้วย ไม่ใช่แค่ copy ไฟล์ — ให้ daemon เป็นคน merge ให้
