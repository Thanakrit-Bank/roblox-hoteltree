# Run Clock M2 — proof

Build: Souta (card `wmubplnchl`) · 2026-09-22 · ยังไม่ติดตั้ง ยังไม่ commit
อ่าน `spec.md` / `test-plan.md` / `milestones.md` ของ Rin จบก่อนลงมือ ทุกข้อในนี้
อ้างกลับไปที่สเปกได้

## สิ่งที่ส่ง

```
plugin/plugin.json          v0.1.0 · id run-clock · commands: status, history
plugin/index.js             onEvent + onCommand + routes (wiring อย่างเดียว)
plugin/lib/clock.js         เลขล้วน: ratio 15/22/25/28, capMs, view, dueCheckpoints, message
plugin/lib/store.js         data/runs.json (live) + data/history.json (append-only)
plugin/lib/checklist.js     Landing Checklist ที่ T-5 — ประกอบจากคำตอบ 2 ปลั๊กอิน
plugin/hook/posttooluse.js  ฮุก PostToolUse: env → remaining → (T-5: ถามของจริง) → fired → พูด
plugin/panel.html           นาฬิกาถอยหลัง + tick ของ checkpoint ที่ยิงแล้ว (read-only)
tests/*.test.js + helpers   เทส offline 46 ตัว (อยู่นอก plugin/ จะได้ไม่ถูก copy ตอน deploy)
docs/install.md             ใบสั่ง M4: copy ไฟล์ไหน + JSON ของ PostToolUse ที่ต้อง MERGE
out/panel-m2.png            ภาพ panel ที่ render จริง
out/test-run-m2.txt         ผลเทสดิบทั้งไฟล์
```

แยก logic ออกจาก `index.js` เป็น `lib/` ที่รับ dependency แบบฉีดเข้าไป (dir, clock)
ตามสกิล `plugin-tests-outside-dep` — เทสทั้งชุดเลยวิ่งได้โดยไม่ต้องมี daemon ไม่ต้องเปิด
Studio และไม่ต้องรอ 15 นาทีจริง (อายุของ run ตั้งด้วยการเขียน `startedAt` ย้อนหลัง
ซึ่งก็คือหน้าตาของ run อายุ 15 นาทีบนดิสก์จริงๆ)

## ผลเทส — 46/46 ผ่าน 2.56 วินาที

```
$ node --test "tests/*.test.js"
ℹ tests 46   ℹ pass 46   ℹ fail 0   ℹ duration_ms 2561.7996
```

ดิบทั้งไฟล์: `out/test-run-m2.txt` (node v24.19.0, Windows 11)

| test-plan | ครอบด้วย | ผล |
|---|---|---|
| A1–A5 time source | `a-time-source.test.js` | ✔ 5/5 — start เขียน entry, completed/failed ลบ, task ที่ไม่รู้จักตอบ `running:false` ไม่มี `startedAt`, re-run ล้าง `firedCheckpoints` |
| B1–B6 checkpoint | `b-checkpoints.test.js` (เลข) + `c-hook.test.js` (ฮุกจริง) | ✔ 8+4 — 15 ยิงครั้งเดียว, 22 ยิงแยก, กระโดด 5→26 นาทีบันทึก 15+22+25 ครบในครั้งเดียวไม่ซ้ำ, เกิน 28 เงียบ, cap 10 นาที thresholds เลื่อนเป็น 5/7.33/8.33/9.33 |
| C1–C4 เงียบ/fail-open | `c-hook.test.js` | ✔ 4+2 — daemon ไม่ฟัง (68 ms), daemon รับแล้วไม่ตอบเลย (1285 ms < budget), ไม่มี `OFFICE_TASK` (73 ms), run ที่ปลั๊กอินไม่เคยเห็น — ทุกเคส exit 0 stdout ว่าง |
| D1–D6 Landing Checklist | `d-checklist.test.js` | ✔ 7+4 — ถือ lease เพิ่มบรรทัดคืน lease, มีของค้างด้วยเพิ่มบรรทัด Save Guard, ปลั๊กอินใดตอบไม่ได้ได้บรรทัด "…ไม่ตอบ" เสมอ ไม่เคยกลายเป็น "ไม่มีอะไรค้าง", พังทั้งคู่ checklist ก็ยังไม่ว่าง |
| E1–E3 คำสั่ง/panel | `a-time-source.test.js` + `out/panel-m2.png` | ✔ 3 — `status` คืน 2 run พร้อม elapsed/remaining, `history` ยังจำ checkpoint ของ task ที่จบไปแล้ว, panel มี empty state |
| F1, F4 ของต้องห้าม | `f-forbidden.test.js` | ✔ 7 — ไม่มีไฟล์ไหนแตะ `daemon/`/`godot/`/`settings.json`, ไม่มี commit/push/reload/restart ทั้งในปลั๊กอินและในเทส, ฮุก `process.exit(0)` ทุกทาง ไม่มี `permissionDecision`, `plugin/` ไม่มีไฟล์เทสติดไปเลย |
| F2, F3 settings/watchdog | — | ⏳ ทำไม่ได้ใน M2 เพราะยังไม่ได้ติดตั้งอะไรเลย ใบสั่งอยู่ใน `docs/install.md` §2–3 แล้ว (backup → merge → `hook-integrity-watchdog check` ต้อง `ok:true` → diff `PreToolUse` กับ backup) |
| G live proof | — | ⏳ M3/M4 ตามสเปก (ไม่ต้องดัน run ให้ยาวเปล่าๆ) |

ทำซ้ำ:

```bash
cd "workspace/projects/_ Run Clock"
node --test "tests/*.test.js"
node tests/panel-shot.js out/panel-m2.png    # เปิด server ชั่วคราว ถ่ายภาพ แล้วปิดเอง
```

## panel

`out/panel-m2.png` — ถ่ายจาก panel.html จริงที่ render บน Edge headless ไม่มีหน้าต่าง
เด้งใส่เจ้าของเครื่อง และ server ชั่วคราวปิดเองก่อนสคริปต์จบ (ไม่มี process ค้าง)
ในภาพ: run อายุ 26 นาที (แถบแดง เหลือ ~4 นาที tick เขียวที่ 15/22/25) กับ run อายุ 4 นาที
ที่ยังไม่มี checkpoint · panel ไม่นับเวลาเอง มันถาม `status` ทุก 5 วินาที เพราะนาฬิกา
ที่เดินต่อเองหลังรอบโดนตัดคือคำโกหกแบบเดียวกับที่ปลั๊กอินนี้เกิดมาเพื่อหยุด

## เรื่องที่ตัดสินใจเอง (Rin ตรวจตรงนี้ได้เลย)

1. **`/fired` เป็นคนตัดสินว่าซ้ำหรือไม่ซ้ำ ไม่ใช่ฮุก** — ฮุกส่ง checkpoint ที่ข้ามแล้วไป
   route, route เขียน `firedCheckpoints` แล้วตอบกลับว่า *claimed อะไรบ้าง* ฮุกพูดเฉพาะ
   ที่ claim ได้ · ทำแบบนี้ tool call 2 อันในวินาทีเดียวกันพูดซ้ำไม่ได้เลย (spec §1.5
   บอกให้ "append ทันที" — นี่คือที่ที่เดียวที่ append เกิดขึ้น)
2. **ลำดับที่ T-5: ถาม ship-board/studio-lease ก่อน แล้วค่อย claim** — ถ้า checklist
   ล้มกลางทาง checkpoint จะยังไม่ถูกบันทึกว่ายิงแล้ว tool call ถัดไปได้ลองใหม่
   (spec §3 "ไม่บันทึก checkpoint ที่พังว่ายิงแล้ว")
3. **ฮุก drain stdin แต่ไม่รออ่านจนจบ** — payload ของ PostToolUse มี `tool_response`
   ซึ่งใหญ่ได้มาก ถ้าไม่ระบาย pipe จะตันแล้วฮุกจะค้าง มีเทสยิง payload 400 KB ไว้แล้ว
4. **timeout: hard 3 วิ / ต่อคำขอ 1.2 วิ** (spec §3 ว่า "~3s") — ที่ T-5 ยิง 2 คำขอพร้อมกัน
   worst case ~1.2 วิ + claim ยังอยู่ใต้ 3 วิ และใต้ `"timeout": 5` ใน settings.json
5. **`RUN_CLOCK_PORT` / `RUN_CLOCK_HOST` / `RUN_CLOCK_DATA_DIR`** — env override แบบ
   เดียวกับ `STUDIO_LEASE_PORT` ของฮุก lease มีไว้ให้เทส offline ชี้ไปที่ server ปลอม
   และชี้ไปที่พอร์ตตายเพื่อพิสูจน์ว่ายัง exit 0 · production ไม่ต้องตั้ง

## ข้อที่ขัดกับสเปกเล็กน้อย — ขอให้ Rin ชี้ขาด

`spec.md §1.4` บอกว่าเลื่อน threshold ตามสัดส่วน (50% / 73.3% / 83.3% / 93.3% ของ
`capMs`) แล้วบอกว่า "การเลื่อนตามสัดส่วนทำให้ T-5 ยังจริงตามชื่อไม่ว่า cap เป็นเท่าไร"
— อันหลังไม่จริงทางเลข: ที่ cap 10 นาที 83.3% = 8.33 นาที ซึ่งห่างจากการตัด 1.67 นาที
ไม่ใช่ 5 นาที (ถ้าอยากได้ T-5 จริงต้องใช้ `capMs - 5min` ซึ่งที่ cap 10 นาทีจะกลายเป็น
5 นาที = ทับกับ checkpoint แรกพอดี)

**ที่ชิปคือสัดส่วน** เพราะ `test-plan.md B5` ระบุตัวเลข 8.33 นาทีไว้ตรงๆ และ cap
ปกติคือ 30 นาทีซึ่ง 83.3% = T-5 เป๊ะ · เทส B5 assert ทั้งสองอย่างไว้แล้ว (ทั้ง 8.33
และ caveat ว่าห่างจากการตัด 1.67 นาที) ถ้า Rin อยากได้อย่างอื่นแก้ที่ `lib/clock.js`
บรรทัดเดียว (`CHECKPOINTS[].ratio`) เทสจะฟ้องเองทันที

## ที่ยังไม่ได้พิสูจน์

- ยังไม่มีอะไรถูกติดตั้ง: `app/plugins/` ไม่ถูกแตะ, `workspace/.claude/settings.json`
  ไม่ถูกแตะ (อ่านอย่างเดียวเพื่อเขียน `install.md`), ไม่มี commit, ไม่ restart daemon,
  ไม่เปิด Studio — ครบตาม `spec.md §5` และข้อห้ามในการ์ด
- `firedCheckpoints` ที่เกิดจาก `task.started` จริงของ daemon ยังไม่เคยเห็น เพราะปลั๊กอิน
  ยังไม่โหลดในเครื่องจริง (เทสเรียก `onEvent` ตรงๆ ด้วย payload รูปเดียวกับที่
  `daemon/server.js:2283` broadcast: `{agent, task, session, title}`)
- F2/F3/G ต้องรอ M4 ตามตาราง `milestones.md`
