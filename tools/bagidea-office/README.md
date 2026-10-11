# BagIdea Office — เครื่องมือที่ใช้ขับ Roblox Studio ของเพลสนี้

โฟลเดอร์นี้คือ **ซอร์สของเครื่องมือฝั่งออฟฟิศ** (BagIdea Office) ที่ทีมใช้ขับ Roblox Studio
สำหรับเพลส "ต้นไม้เก่าเเก่ เเละ โรงเเรม" (placeId 136109169657302) — เก็บไว้ในรีโปนี้เพื่อให้
โค้ดเครื่องมือกับโค้ดเกมเดินไปด้วยกัน ไม่ใช่ของที่รันจากในรีโปโดยตรง

เก็บเฉพาะ **ซอร์ส** เท่านั้น — ไม่มี `data/`, `out/`, `backup/`, `reports/`, ไฟล์ `*.bak*`,
`*.log`, รูป png/jpg, `node_modules/` และ `package-lock.json`

---

## plugins/ — ปลั๊กอิน 10 ตัว

| id | ทำอะไร |
|---|---|
| `studio-save-guard` | เซฟเพลสขึ้น Roblox ผ่านเมนู File ▸ Save to Roblox แล้วพิสูจน์จาก log ของ Studio ว่าเซฟติดจริง + สแกนสุขภาพเพลสแบบอ่านอย่างเดียว (ชื่อซ้ำ / ชิ้นที่ไม่ anchor) |
| `studio-lease` | กุญแจจองตัว Studio ทีละเอเจนต์ กันสองเซสชันขับ Studio ตัวเดียวกันชนกัน |
| `studioshot` | ถ่ายรูปโมเดลในเพลสด้วยกล้องที่จัดเฟรมให้เอง (hero / turntable) |
| `save-preview-gate` | ถ่าย before/after รอบการแก้ แล้ว diff ให้ดูว่าพาร์ตไหนเปลี่ยนไปบ้างก่อนจะเซฟ |
| `ship-board` | กระดานรวมว่าฝั่ง git มีอะไรค้าง commit และฝั่ง Roblox มี save ค้างหลัง publish กี่ครั้ง (อ่านอย่างเดียว) |
| `run-clock` | นาฬิกาจับเวลารอบงาน ยิง checkpoint เตือนก่อนรอบจะโดนตัดที่ 30 นาที |
| `lightbox` | คลังรูปที่ถ่ายไว้ทั้งหมด ค้นหา/จับคู่ before-after ได้ |
| `hook-integrity-watchdog` | เฝ้า `.claude/settings.json` ว่า hook ที่ต้องมี (PreToolUse + PostToolUse) ยังครบและเรียงถูกลำดับ กู้คืนไฟล์ที่ผ่านการตรวจล่าสุดได้ |
| `decision-ledger` | สมุดการตัดสินใจเล่มเดียวของออฟฟิศ (v1.2.0) — สถานะ รอ CEO / อนุมัติแล้ว / ปิดถาวรห้ามเสนอซ้ำ · ทุกรายการ (`dl-0xx`) ต้องมีหลักฐานอย่างน้อย 1 ชิ้น |
| `owner-desk` | จอเดียวของเจ้าของ (v0.1.2) — คอลัมน์ "ต้องใช้มือคุณ" + แถบ 6 ขั้นต่อเลน (Saved → Played → Published → Committed → Pushed → Restarted) จากหลักฐานจริงเท่านั้น |

## playtest-harness/ — HotelSuite Playtest Harness
สคริปต์ Luau + ตัวรันฝั่ง node ที่ใช้ playtest เพลสแบบอัตโนมัติแล้วเก็บผลเป็นรอบ ๆ
(`harness/` คือฝั่งที่ไปวางในเพลส, `run.js` + `lib/` + `tools/` คือฝั่งที่รันนอก Studio)

## backup-sweep/ — Backup Sweep
เครื่องมือสแกน/จับคู่ไฟล์สำรองที่ค้างอยู่ในเครื่องแบบอ่านอย่างเดียว พร้อม spec และเทส

## daemon/ + docs/guide/ — ฝั่ง app ของ Plugin Hook Self-Register (สำเนา read-only)

เก็บโค้ดฝั่ง daemon ของงาน **Plugin Hook Self-Register** — ความสามารถที่ให้ปลั๊กอินประกาศ hook
ของตัวเองไว้ในฟิลด์ `hooks` ของ `plugin.json` แล้ว daemon เป็นคน merge ลง `.claude/settings.json`
ของ workspace ให้เอง (ตัวอย่างฟิลด์นี้ดูได้ที่ `plugins/studio-lease/plugin.json` และ
`plugins/run-clock/plugin.json`)

| ไฟล์ | ทำอะไร |
|---|---|
| `daemon/plugin-hooks.js` | ตัว merge: อ่านฟิลด์ `hooks` ของปลั๊กอิน แล้วเขียน entry ลง `settings.json` แบบ idempotent (แทนที่ในตำแหน่งเดิมถ้า path เปลี่ยน, append ถ้ายังไม่มี, ไม่เขียนเลยถ้าตรงอยู่แล้ว, ไฟล์ hook ไม่มีบนดิสก์ = ไม่เขียน entry) |
| `daemon/plugins.js` | ตัวโหลดปลั๊กอินของ daemon — เป็นคนเรียก merge ข้างบนตอน `load()` |
| `daemon/tests/plugin-hooks.test.js` | เทสของตัว merge |
| `daemon/tests/perm-hook.test.js` | เทสว่า hook ฝั่ง permission ยังอยู่ลำดับหน้าสุดหลัง merge |
| `docs/guide/plugins.md` | คู่มือเขียนปลั๊กอินของออฟฟิศฉบับเต็ม — งานนี้เพิ่มหัวข้อฟิลด์ `hooks` เข้าไป (ตาราง `event` / `command` / `matcher` / `timeout` + เหตุผลว่าทำไมห้ามไปแก้ `settings.json` เอง) |

> ⚠️ **เป็นสำเนาอ่านอย่างเดียว (read-only mirror)** — ต้นฉบับอยู่ที่ repo `bagidea-office`
> (`app/daemon/` กับ `app/docs/guide/`) แก้ไฟล์ในโฟลเดอร์นี้ **ไม่มีผลกับระบบ** ถ้าจะแก้จริงต้องไปแก้ที่ repo นั้น
> แล้วค่อยมิเรอร์กลับมาที่นี่ ต่างจาก `plugins/` ตรงที่ปลั๊กอิน copy กลับเข้าที่เดิมได้
> (ดูหัวข้อ "วิธีติดตั้งกลับ") แต่ `daemon/` กับ `docs/guide/` **ห้าม copy กลับทับของจริง**

มิเรอร์เข้ามาที่ commit `f91c21b` — "tools: mirror the daemon side of plugin hook self-register"
ซึ่งตรงกับสถานะฝั่ง app ที่ commit `9990c71` + `507e458`
ไฟล์ที่ 5 ของ `9990c71` คือ `docs/guide/plugins.md` มิเรอร์ตามมาทีหลัง — ตอนนี้ครบทั้ง 5 ไฟล์ของ commit นั้น

### ตรวจว่ายังตรงต้นฉบับอยู่ไหม

เทียบ blob id ของ git ทีละไฟล์ — ได้ค่าเท่ากันทั้งสองฝั่ง = สำเนายังไม่ drift

```bash
cd tools/bagidea-office
for f in daemon/plugin-hooks.js daemon/plugins.js \
         daemon/tests/perm-hook.test.js daemon/tests/plugin-hooks.test.js \
         docs/guide/plugins.md; do
  echo "$f"
  echo "  mirror=$(git hash-object "$f")"
  echo "  app   =$(git -C "<BagIdeaOffice>/app" hash-object "$f")"
done
```

blob id ที่ทั้งสองฝั่งต้องได้ตรงกัน (4 ไฟล์แรกมิเรอร์ที่ `f91c21b`, `docs/guide/plugins.md` ตามมาทีหลัง):

| ไฟล์ | blob id |
|---|---|
| `daemon/plugin-hooks.js` | `e8b843dda1b8a9012dadae925e3778d5d12bf6cf` |
| `daemon/plugins.js` | `10c6d4c16396eb0909a1918cce4c046cb052155e` |
| `daemon/tests/perm-hook.test.js` | `c0977859003ccc7d59d58cb15953f0ef571d60c1` |
| `daemon/tests/plugin-hooks.test.js` | `b372ff44b537ed0eb86eb075b9d275457d0b6827` |
| `docs/guide/plugins.md` | `6f84e9f7edca77fa44e15c51581b48db3d0f147a` |

ค่าต่างเมื่อไหร่แปลว่า `app/daemon/` เดินหน้าไปแล้วแต่ยังไม่ได้มิเรอร์ตาม — ให้มิเรอร์จากฝั่ง app มาทับ
ที่นี่ ไม่ใช่ทางกลับกัน

## docs/ — เอกสาร spec / test ของแต่ละปลั๊กอิน
`docs/<plugin-id>/` เก็บ `docs/`, `spec/`, `tests/`, `README.md` ของโปรเจกต์ปลั๊กอินนั้น
หมายเหตุ: `docs/studio-build-health-panel/` คือเอกสารของงาน Build Health Panel ซึ่ง
**ต่อยอดอยู่บนปลั๊กอิน `studio-save-guard` ตัวเดียวกัน** (plugin.json id เดียวกัน) เลยแยกโฟลเดอร์เอกสารไว้
ส่วน `docs/guide/` ไม่ใช่เอกสารของปลั๊กอินตัวใดตัวหนึ่ง แต่เป็นสำเนา **read-only** ของ `app/docs/guide/`
ใน repo `bagidea-office` (ดูหัวข้อ `daemon/ + docs/guide/` ข้างบน)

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
