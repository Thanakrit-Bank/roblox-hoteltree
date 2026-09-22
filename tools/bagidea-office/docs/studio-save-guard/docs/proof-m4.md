# M4 — deploy + หลักฐานการเซฟจริง (การ์ด wmubd61xc9)

ผู้ทำ: Oribe Souta · session `s1790004364572` · 2026-09-21 (เวลาในเอกสารนี้เป็นเวลาเครื่อง UTC+7
ส่วนบรรทัดใน log ของ Studio เป็น UTC — 15:32:03.824Z = 22:32:03 ตามที่เห็นใน Output pane)

เซฟจริง **1 ครั้งเดียว** บนเพลส `136109169657302` ("ต้นไม้เก่าเเก่ เเละ โรงเเรม", Studio pid 1152)
ไม่ได้ publish ไม่ได้ Play ไม่ได้ SendKeys ไม่ได้ restart daemon ไม่ได้แตะ `workspace/.claude/settings.json`

---

## 0. หมายเหตุไม่บล็อกจากการตรวจรับ M2 ของ Rin

| # | โน้ต | ที่แก้ |
|---|---|---|
| 1 | บรรทัดสถานะใน `plugin/README.md` ยังเขียนว่า "ยังไม่ได้ deploy" | เขียนใหม่เป็น v0.1.0 + ชี้ว่าตัวที่รันจริงคือสำเนาที่ `app/plugins/studio-save-guard/` และแก้ต้นทางแล้วต้อง copy ทับ + `POST /plugins/reload` เสมอ |
| 2 | ยังไม่มีเทส edge case ของ regex จับ error ใน `lib/logscan.js` | เพิ่มเทส 25–29 ใน `tests/guard.test.js` (5 เคส → รวมเป็น 41) |

เทสที่เพิ่ม (ไม่ได้แก้ `logscan.js` — เทสเขียนตามพฤติกรรมจริงของ regex ที่มีอยู่):

- **25** fail/error ต้องเกาะกับ save/commit/publish/upload ถึงนับเป็น error · ทั้งสองลำดับคำ · ไม่สนตัวพิมพ์ · `savePlaceToCloud failed` (ต่อหางด้วย `\w*`) จับได้ · บรรทัดสคริปต์ในเกมที่ print `failed` ลอยๆ ไม่นับ
- **26** ระยะ 40 ตัวอักษรเป็นเส้นแบ่งจริง: ห่าง 35 → error, ห่าง 60 → ไม่ใช่
- **27** ขอบของคำ: `failover` / `unsaved` / `errorless` ไม่ใช่ error
- **28** บรรทัดที่ไม่ใช่ `[FLog::CreatorOutput]` ไม่ถูกนับเป็น error ของการเซฟ
- **29** ลำดับ else-if: บรรทัด `Saved new changes` และ `No changes…` มาก่อน error เสมอ (แม้ชื่อเพลสจะมีคำว่า "failed")

> ⚠️ **ขอบที่เจอระหว่างเขียนเทส (ยังไม่แก้โค้ด — ขอให้ Rin ชี้ขาด):** regex ต่อ *หาง* คำได้
> (`savePlaceToCloud failed` ✅) แต่ต่อ *หัว* ไม่ได้ เพราะ `\b` บังคับให้ต้องขึ้นคำใหม่ —
> `StudioSavePlaceToCloud failed` จึง **ไม่** ถูกจับ ผมเขียนเทส 25 ให้ assert ว่าไม่จับพร้อมเหตุผล
> แทนที่จะไปขยาย regex ตอน deploy เพราะพลาดแล้วมัน *fail closed*: ไม่มีบรรทัด `Saved new changes`
> → รอจนหมดเวลาแล้วตอบ `timeout` (พิสูจน์ไม่ได้) ไม่ใช่รายงานว่าผ่าน ถ้าจะขยายต้องแก้เทสนี้ด้วยความตั้งใจ

### เทสทั้งชุด

```
$ node --test tests/guard.test.js tests/plugin.test.js
tests 41
pass  41
fail  0
```

ก่อนแก้คือ 36/36 — เทส 31 ยังอ่าน log ตัวจริงบนเครื่องนี้ผ่าน

---

## 1. Deploy

แก้เพิ่มระหว่าง deploy 1 จุด ตาม **สกิล `deploy-office-plugin-update` ข้อ 5**: `daemon/plugins.js`
ตอน reload ล้าง `require.cache` ของ `index.js` ไฟล์เดียว `lib/` จะค้างเป็นโค้ดเก่าจนกว่าจะ restart
daemon — `plugin/index.js` จึงลบ entry ของ `lib/guard` `lib/logscan` `lib/tailreader` ออกเองก่อน
require (รอบนี้เป็น install แรกจึงยังไม่มีของเก่าค้าง แต่ไม่ทำตอนนี้ก็จะไปเจอตอน M5)

```
copy  projects/Studio Save Guard _plugin_/plugin/  →  app/plugins/studio-save-guard/
```

ไม่มีของเก่าให้ backup (โฟลเดอร์ปลายทางยังไม่เคยมี) · ไม่ได้เอา `tests/` กับ `out/` ไปด้วย
(ทั้งคู่อยู่นอก `plugin/` อยู่แล้ว) · 11 ไฟล์: `plugin.json` `index.js` `panel.html` `README.md`
`.gitignore` `lib/{guard,logscan,tailreader}.js` `scripts/{uia_save,uia_output_grep,uia_capture}.ps1`
· `diff -r` ต้นทาง↔ปลายทาง = เหมือนกันทุกไบต์

| ด่าน | ผล |
|---|---|
| `POST /plugins/reload` (`x-bagidea-ui: 1`) | `{"ok":true,"loaded":8}` |
| `GET /plugins` | `id=studio-save-guard` · `version 0.1.0` · commands: save / status / history / capture |
| `daemon.log` (อ่านเฉพาะไบต์ที่งอกจาก offset 1141724) | `[plugin] loaded studio-save-guard v0.1.0` — โหลดครบทั้ง 8 ตัว ไม่มีบรรทัด error |
| Hook Integrity Watchdog `check` | `{"ok":true,"reason":"ok","present":2,"total":2,"missing":[],"mismatch":[]}` — ยัง 2/2 |

ไม่ได้ restart daemon · ไม่ได้แตะ `workspace/.claude/settings.json`

**วิธี roll back:** ลบโฟลเดอร์ `app/plugins/studio-save-guard/` แล้ว `POST /plugins/reload`
(เป็น install แรก ไม่มีเวอร์ชันเก่าให้ย้อน — `data/` ที่เกิดใหม่มีแค่ history + ภาพ capture)

---

## 2. เทสสด

### 2.1 lease

```
acquire agent=oribe-souta session=s1790004364572 reason=wmubd61xc9 ttlSec=1800
→ leaseId l_762c7bee02ff  scoped:true  acquiredAt 2026-09-21 22:31:22
```

### 2.2 dry run — ต้องไม่กด

```
save … dryRun=1
→ {"ok":true,"dryRun":true,"wouldInvoke":"Save to Roblox",
   "target":{"name":"Save to Roblox","className":"QAction","enabled":true},
   "msg":"dry-run ผ่าน: เจอ MenuItem \"Save to Roblox\" และอ่าน log ได้ — ไม่ได้กด"}
```

ตอบผลครบทุกขั้น: ด่าน lease ผ่าน → เดินเมนูเจอ MenuItem ชื่อตรงเป๊ะและ `enabled:true` →
ระบุไฟล์ log ที่จะใช้พิสูจน์ (`…20260921T123208Z_Studio_40EFF_last.log`, ageSec 3) → **ไม่ Invoke**
(`kind:"dry-run"`, ไม่จดลง ship-board)

### 2.3 save จริง — ครั้งเดียว

ก่อนกด: ไฟล์ log 1,941,745 ไบต์ · `Saved new changes` 2 บรรทัด · `publishType=` 2 บรรทัด

```
save agent=oribe-souta session=s1790004364572 place=136109169657302 timeoutSec=120 note=M4-live-proof
→ {"ok":true,"saved":1,"placeName":"ต้นไม้เก่าเเก่ เเละ โรงเเรม","cloudMs":11040,
   "corroborated":true,"placeNameMismatch":false,"warnings":[],"attempts":1,"durationMs":12597,
   "seen":{"publish2":1,"publishOther":0,"saving":1,"cloud":1,"saved":1,"noChanges":0,"errors":0},
   "shipBoard":{"ok":true,"pending":7}}
```

**บรรทัดที่งอกใหม่จริงใน log ของ Studio** (อ่านจากไบต์ที่ 1941745 เป็นต้นไป — งอก 10,510 ไบต์):

```
2026-09-21T15:31:52.782Z,10783.782227,51dc,6,Info [FLog::StudioKeyEvents] publish request routing through state machine (publishType=2)
2026-09-21T15:31:52.965Z,10783.965820,4684,6,Info [FLog::CreatorOutput] Saving to Roblox...
2026-09-21T15:32:03.821Z,10794.821289,51dc,6,Info [DFLog::StudioPerformanceMeasurementsSummary] StudioPerformanceMeasurements summary for StudioSavePlaceToCloud: 11040ms
2026-09-21T15:32:03.824Z,10794.824219,51dc,6,Info [FLog::CreatorOutput] Saved new changes in "ต้นไม้เก่าเเก่ เเละ โรงเเรม" to Roblox.
```

นับแบบอิสระจากปลั๊กอิน: `Saved new changes` ที่งอกใหม่ = **1 บรรทัดพอดี** ·
ทั้งไฟล์จาก 2→3 · `publishType=` จาก 2→3 และเป็น `publishType=2` (Save to Roblox) ทั้งหมด —
ไม่มี publishType อื่นเลย แปลว่าไม่มีการ publish เกิดขึ้น

ไฟล์ log:
`C:\Users\Administrator\AppData\Local\Roblox\logs\0.739.0.7390687_20260921T123208Z_Studio_40EFF_last.log`

### 2.4 ภาพ Output pane

`C:\Users\Administrator\AppData\Local\BagIdeaOffice\app\plugins\studio-save-guard\data\capture_1790004759735.png`
(สำเนา: `workspace\agents\oribe-souta\proof-m4\ssg-m4-output-pane.png` · 1936x1096 · ถ่ายด้วย
`scripts/uia_capture.ps1` ผ่านคำสั่ง `capture` ของปลั๊กอินเอง)

สองบรรทัดล่างสุดของ Output pane ในภาพ:

```
22:31:52.561  Saving to Roblox...                                    -  Studio
22:32:03.419  Saved new changes in "ต้นไม้เก่าเเก่ เเละ โรงเเรม" to Roblox.  -  Studio
```

ตรงกับบรรทัดใน log (15:32:03Z = 22:32:03 UTC+7) และเห็นของรอบก่อนหน้า (20:29, 20:50) อยู่เหนือขึ้นไป
คนละรอบชัดเจน

> `uia_output_grep.ps1` คืน `hits=0` บนหน้าต่างนี้ (descendants=236) — Output pane ของ Studio
> ไม่ได้เปิดข้อความผ่าน UIA ตรงๆ สคริปต์นี้จึงเป็นตัวช่วยตอน timeout ได้ไม่เสมอไป
> หลักฐานที่นับคือ log + ภาพ ตาม spec §1.4 อยู่แล้ว

### 2.5 ship-board จดเอง

```
{"id":"sb_1790004723769_cy5wg","kind":"saved","place":"136109169657302",
 "by":"oribe-souta","note":"M4-live-proof","atText":"2026-09-21 22:32:03","source":"cmd"}
```

รายการใหม่สุดของ ledger (total 7) เวลาตรงกับบรรทัด `Saved new changes` วินาทีเดียวกัน —
ปลั๊กอินจดเอง ผมไม่ได้เรียก `ship-board saved` ด้วยมือ

### 2.6 เคสลบ: ไม่ใช่คนถือ lease

ขอ save ด้วย `session=s-other-test` ขณะที่ `s1790004364572` ยังถืออยู่:

```
→ 409 {"ok":false,"reason":"held-by-other","holder":"oribe-souta",
   "holderSession":"s1790004364572","remainingSec":1675,
   "message":"Access denied: another run of Oribe Souta (session s1790004364572) is currently
              holding Studio default for wmubd61xc9. It will be available in 28 minutes."}
   run: {"attempts":0,"durationMs":4,"logFile":null,"outcome":"failed"}
```

พิสูจน์ว่าไม่ได้แตะ Studio: `attempts:0` · จบใน 4 ms · หลังการปฏิเสธไม่มีบรรทัด
`publishType=` / `Saving to Roblox` / `Saved new changes` งอกใหม่เลย (0 บรรทัด, ทั้งไฟล์ยัง 3/3)
· ship-board ยังเป็น `sb_1790004723769_cy5wg` รายการเดิม total 7 ไม่เพิ่ม

ข้อความจับ sibling session ถูกต้อง: บอกว่าเป็น "another run of Oribe Souta" พร้อม session id
และ reason ของ lease — ตรงกับสัญญา Studio Lease v0.1.7

### 2.7 คืน lease

`release agent=oribe-souta session=s1790004364572` — ผลอยู่ในตารางสรุปด้านล่าง

---

## 3. สรุปด่านของการ์ด

| ด่าน | ผล |
|---|---|
| README status line เป็นปัจจุบัน | ✅ |
| เทส edge case ของ regex จับ error | ✅ 5 เคส (25–29) |
| `node --test tests/guard.test.js tests/plugin.test.js` | ✅ 41/41 |
| copy เฉพาะ `plugin/` → `app/plugins/studio-save-guard/` | ✅ 11 ไฟล์ ไม่มี tests/ out/ |
| `POST /plugins/reload` | ✅ loaded 8 |
| `GET /plugins` เห็น id + version 0.1.0 | ✅ |
| daemon.log โหลดสะอาด | ✅ ไม่มี error |
| Hook Integrity Watchdog `ok:true` | ✅ 2/2 |
| dryRun=1 ไม่ Invoke + ตอบครบทุกขั้น | ✅ |
| save จริง 1 ครั้ง + `Saved new changes` งอกใหม่ 1 บรรทัดพอดี | ✅ |
| ภาพ Output pane | ✅ |
| ship-board มีรายการ saved ใหม่ที่ปลั๊กอินจดเอง | ✅ |
| not-holder → 409 พร้อมชื่อ holder และไม่ Invoke | ✅ |
| release lease | ✅ |
| ไม่ SendKeys / ไม่ Publish / ไม่ Play / ไม่ commit / ไม่ restart daemon | ✅ |
