# Hook Integrity Watchdog v0.3.0 — ตรวจ PostToolUse ด้วย

**วันที่** 2026-09-24 · **ผู้ทำ** Oribe Souta · **การ์ด** wmufp20wb6
**สถานะ** ✅ deploy แล้ว ทำงานอยู่จริง · **ข้อ 2 (timeout)** ตรวจแล้ว ไม่พบหลักฐาน → ไม่แตะ settings.json

---

## 1. ปัญหาที่แก้

v0.2.0 `readGroups()` อ่านแค่ `settings.hooks.PreToolUse` ตอน update วันที่ 24 ก.ย. เขียน
`workspace/.claude/settings.json` ใหม่แล้ว hook `PostToolUse` ของ Run Clock หลุดไป ปลั๊กอินจึง
รายงาน `hooks ok (2/2)` ตลอด — ไม่ได้ตอบผิด แต่มองไฟล์แค่ครึ่งเดียว

---

## 2. สิ่งที่แก้ ต่อไฟล์

### `index.js` (34.7 KB → 37.8 KB)

| จุด | เดิม (v0.2.0) | ใหม่ (v0.3.0) |
|---|---|---|
| `EVENTS` / `normEvent()` | — | ใหม่ `["PreToolUse","PostToolUse"]`, ค่าที่ไม่รู้จัก → default `PreToolUse` |
| `DEFAULT_MANIFEST` | version 1, 2 entries | version **2**, 3 entries — เพิ่ม `{label:"run-clock posttooluse", event:"PostToolUse", matcher:null, endsWith:"plugins\\run-clock\\hook\\posttooluse.js"}` และทุก entry มี `event` |
| `readGroups(settings)` | อ่าน `hooks.PreToolUse` ตายตัว | `readGroups(settings, event)` → `hooks[event]`, group พก `event` ติดไปด้วย |
| `readAllGroups()` / `asGroupMap()` | — | ใหม่ — อ่านทุก event เป็น `{PreToolUse:[…], PostToolUse:[…]}`; `asGroupMap` รับ array เปล่าเป็น PreToolUse ได้ (ของเดิมที่เรียก `evaluate` แบบ M1/M2 จึงไม่พัง) |
| `evaluate()` — การจับคู่ | หา group จาก list เดียว | หาเฉพาะใน `byEvent[entry.event]` |
| `evaluate()` — **ลำดับ** (`ANCHOR:order`) | ไล่ `present` ทั้งก้อน เทียบ `group.index` | **วนทีละ event** เทียบ index เฉพาะกับ entry ของ event เดียวกัน · `reordered` พกฟิลด์ `event` |
| `evaluate()` — mismatch/files | `{label,…}` | เพิ่ม `event` ใน `mismatch[]`, `files[]`, `missingFiles[]` |
| `normEntry()` | 3 ฟิลด์ | เพิ่ม `event` (ไม่ระบุ = `PreToolUse`) |
| `loadManifest()` | ไฟล์เสีย → seed ทับ | **migrate** ไฟล์ v1: ใส่ `event` ให้ entry เดิม + ต่อท้าย run-clock ถ้ายังไม่มี → เซฟเป็น v2 · ไฟล์ที่เป็น v2 แล้ว **ไม่แตะ** · entry ของผู้ใช้ไม่ถูกลบ |
| `check()` | `readGroups` เดี่ยว | `readAllGroups` · `expected[]` พก `event` · `actual[]` = ทุก group ของทุก event พร้อม `event` |
| `manifestCmd` list | label/matcher/endsWith | เพิ่ม `event` ทุก entry + `version` |
| `manifestCmd` add | — | รับ `event=<PreToolUse\|PostToolUse>` (ไม่ใส่ = PreToolUse) · **ปฏิเสธ** event ที่สะกดผิด |
| `statusCmd()` | — | เพิ่ม `manifestVersion` · `manifest[]` พก `event` |
| `_internals` | — | export `readAllGroups, EVENTS, DEFAULT_EVENT, normEvent, MANIFEST_VERSION, RUN_CLOCK_POST` |

**ข้อความ feed ไม่เปลี่ยนคำเลย** (สำนวนที่ Kaede Rin ตรวจไว้) — ที่เปลี่ยนคือตัวเลข `(3/3)`
และ label ที่ครบขึ้น

**ตัดสินใจเองระหว่างทาง 2 เรื่อง** (นอกสเปก แต่ตามมาจากสเปกตรงๆ):

1. **migrate เฉพาะไฟล์ที่ version < 2** — ตอนแรกเขียนให้เติม run-clock ทุกครั้งที่โหลดถ้าไม่เจอ
   เทสจับได้ว่าแบบนั้นทำให้ `manifest remove run-clock posttooluse` เป็นคำสั่งที่ทำอะไรไม่ได้เลย
   (โหลดรอบหน้าเติมกลับ) พอไฟล์เป็น v2 แล้วถือว่ารายการเป็นของเจ้าของ
2. **`manifest add event=<สะกดผิด>` ต้องถูกปฏิเสธ** ไม่ใช่ตกไปเป็น PreToolUse เงียบๆ —
   ไม่งั้น `event=PostToolse` จะสร้าง entry ที่เฝ้าผิดครึ่ง แล้วรายงาน ok ทั้งที่ hook จริงหาย

### `panel.html`
- ตาราง manifest: เพิ่มคอลัมน์ `event` (4 → 5 คอลัมน์) · หัวข้อเป็น "ตามลำดับ ในแต่ละ event"
- ตาราง actual: เพิ่มคอลัมน์ `event` เป็นคอลัมน์แรก (3 → 4) · ข้อความว่าง
  "ไม่มี PreToolUse เลย" → **"อ่านไม่ได้ หรือไม่มีทั้ง PreToolUse และ PostToolUse เลย"**
- ตารางไฟล์: เพิ่มคอลัมน์ `event`
- helper `ev()` fallback เป็น `PreToolUse` เผื่อ `state.json` ที่ v0.2.0 เขียนไว้ยังไม่มี event
- หมายเหตุใต้ตาราง manifest บอกว่าลำดับตรวจแยกกันต่อ event

### `plugin.json`
- `version` 0.2.0 → **0.3.0**
- `description` พูดถึง PostToolUse / Run Clock และ "reordered within its own event"
- `check.desc` — "PreToolUse AND PostToolUse", "a dropped PostToolUse hook counts"
- `manifest.args` — เพิ่ม `[event=<PreToolUse|PostToolUse>]` · `manifest.desc` อธิบาย default และ
  ว่าลำดับเทียบเฉพาะ event เดียวกัน

### ไฟล์เทส
- **ใหม่** `tests/check-proof-m3.js` (42 เคส) + `tests/check-proof-m3-run-m3.txt`
- **ใหม่** `tests/baseline-m2-index.js` — สำเนา byte-for-byte ของ v0.2.0 ที่ deploy อยู่ (ใช้ใน §5)
- `tests/check-proof.js`, `tests/check-proof-m2.js`, `tests/regress-m1-proof.js` — เติม seed
  manifest v2 ที่มีเฉพาะ 2 rail ของ PreToolUse ใน `boot()` (เคสเหล่านี้เขียนไว้สำหรับ 2 rail
  ไม่ใช่ 3) และ `regress-m1-proof.js` ตัด `event` / `manifestVersion` ออกก่อนเทียบลึกกับ M1
  — **ไม่แก้ assertion ของเคสไหนเลย**
- **ไม่แตะ** `tests/baseline-m1-index.js`

### สำรองของเดิม
`backup-v0.2.0/` ในโฟลเดอร์โปรเจกต์ — `index.js`, `panel.html`, `plugin.json`,
`data-manifest.v1.json` (สำเนา `data/manifest.json` ก่อน migrate)

```
170dc700…cf543  backup-v0.2.0/index.js      (= ตัวที่ deploy อยู่เดิมเป๊ะ)
f44350f0…4c01e  backup-v0.2.0/panel.html
29f6c882…ba934  backup-v0.2.0/plugin.json
dc87378e…02136  backup-v0.2.0/data-manifest.v1.json
```

---

## 3. ผล proof — 320 assertion, 0 FAIL

```
check-proof.js        exit=0  ok=45   FAIL=0   (M1)
check-proof-m2.js     exit=0  ok=42   FAIL=0   (M2)
check-proof-m3.js     exit=0  ok=42   FAIL=0   (M3 ใหม่)
regress-m1-proof.js   exit=0  ok=45   FAIL=0   (M1 ↔ ปัจจุบัน)
acceptance-m2-rin.js  exit=0  ok=146  FAIL=0   (acceptance ของ Rin)
TOTAL ok=320 FAIL=0
```

เทียบกับ baseline ที่บันทึกไว้ 20 ก.ย. (`*-run-m2.txt`): 45 / 42 / – / 45 / 146, 0 FAIL ทั้งหมด
→ จำนวน ok เท่าเดิมทุกไฟล์ ไม่มีเคสไหนหายไป

### เคสที่สเปกสั่งให้เพิ่ม (`check-proof-m3.js`)

| เคส | ผล |
|---|---|
| PostToolUse ว่าง → `ok:false` `missing:["run-clock posttooluse"]` | ✅ `missing (2/3)` |
| ไม่มีคีย์ PostToolUse เลย (ไม่ใช่แค่ `[]`) | ✅ ผลเดียวกัน |
| PostToolUse ครบ แต่ PreToolUse สลับ → `reordered` เหมือนเดิม | ✅ `reordered` `{event:"PreToolUse", first:"studio-lease pretooluse", shouldBeFirst:"perm.js"}` (3/3) คำใน feed เดิมทุกตัวอักษร |
| PreToolUse index (1,2) สูงกว่า PostToolUse index (0) → **ห้าม** ถือว่า reordered | ✅ `ok (3/3)` `reordered:null` |
| manifest v1 เดิม → migrate ได้ 3 entries | ✅ `perm.js=PreToolUse · studio-lease pretooluse=PreToolUse · run-clock posttooluse=PostToolUse`, ไฟล์บนดิสก์เป็น version 2 |

เคสที่เพิ่มเองนอกเหนือจากนั้น: ครบ 3/3 + feed ระบุ label ครบ 3 · ไฟล์ `posttooluse.js` หาย →
`hook-file-missing` พร้อม `event` · PostToolUse สลับกันเอง 2 รายการ → จับได้ · entry ผู้ใช้ไม่หาย
ตอน migrate · migrate ไม่รันซ้ำ · v1 ที่มี posttooluse อยู่แล้วไม่ได้ entry ซ้ำ · v2 ที่ไม่มี
run-clock ไม่ถูกเติมกลับ · `manifest add` event ผิดถูกปฏิเสธ · `status`/`actual` พก event ครบ ·
settings.json ตัวจริงอ่านแล้วได้ 3/3 และ **mtime ไม่ขยับ**

### เทสยังมี "ฟัน"

patch โค้ดลำดับกลับเป็นแบบ M2 (เทียบ index ข้าม event) แล้วยิงเคส `Pre 1,2 · Post 0`:
ได้ `reordered {first:"run-clock posttooluse", shouldBeFirst:"studio-lease pretooluse"}` →
**เทสจับได้** บั๊ก 6 ตัวของ M2 ยังถูกจับครบเหมือนเดิม

### §5 regression — v0.3.0 ตอบเท่า v0.2.0

ป้อน settings.json ชุดเดียวกัน + manifest 2 rail เดิม ให้ทั้ง `baseline-m2-index.js` และตัวใหม่
เทียบ `{ok, reason, present, total, missing, feed, reordered, mismatch}`:

```
ครบสองอัน            → ok (2/2)          เท่ากัน
entry หาย            → missing (1/2)     เท่ากัน
สลับลำดับ            → reordered (2/2)   เท่ากัน
matcher ผิด          → mismatch (2/2)    เท่ากัน
matcher เกินมาที่ perm → mismatch (2/2)   เท่ากัน
ไม่มี PreToolUse      → missing (0/2)     เท่ากัน
JSON พัง             → parse-error (0/2) เท่ากัน
restore เปล่าๆ ยังไม่เขียน (dryRun=true) · restore confirm=yes คืนไฟล์ได้
```

---

## 4. Deploy + พิสูจน์ของจริง

copy เฉพาะ `index.js`, `plugin.json`, `panel.html` เข้า `app/plugins/hook-integrity-watchdog/`
(**ไม่แตะ `data/`**) แล้ว:

```
POST /plugins/reload  →  {"ok":true,"loaded":10}
```

### `GET /plugins`
```json
{
  "id": "hook-integrity-watchdog",
  "version": "0.3.0",
  "error": null,
  "commands": ["check", "manifest", "status", "restore"]
}
```

### `daemon.log` — ไม่มี load failure
```
[hook-integrity-watchdog] manifest migrated v1 → v2 (3 entries, added "run-clock posttooluse")
[hook-integrity-watchdog] repeat check every 10.000 min (plugin.json) — posts to the feed only when ok↔fail flips
[plugin] loaded hook-integrity-watchdog v0.3.0
[hook-integrity-watchdog] boot: ok (3/3) — [HIW] hooks ok (3/3) — perm.js, studio-lease pretooluse, run-clock posttooluse อยู่ครบใน .claude/settings.json
```
(บรรทัด error เดียวในช่วงนั้นคือ `[i18n] HTTP 429` ของ Gemini — คนละเรื่อง)

### `cmd manifest` — 3 entries พร้อม event
```json
{"ok":true,"count":3,"version":2,"entries":[
  {"label":"perm.js","event":"PreToolUse","matcher":"-","endsWith":"daemon\\perm.js"},
  {"label":"studio-lease pretooluse","event":"PreToolUse","matcher":"mcp__Roblox_Studio__.*","endsWith":"plugins\\studio-lease\\hook\\pretooluse.js"},
  {"label":"run-clock posttooluse","event":"PostToolUse","matcher":"-","endsWith":"plugins\\run-clock\\hook\\posttooluse.js"}],
 "file":"C:\\Users\\Administrator\\AppData\\Local\\BagIdeaOffice\\app\\plugins\\hook-integrity-watchdog\\data\\manifest.json"}
```

`data/manifest.json` หลัง migrate (ปลั๊กอินเขียนเอง ผมไม่ได้แก้ด้วยมือ) — version 2, 3 entries,
ทุก entry มี `event`

### `cmd check` — `ok:true` present 3 total 3
```json
{"total":3,"labels":["perm.js","studio-lease pretooluse","run-clock posttooluse"],
 "expected":[{"label":"perm.js","event":"PreToolUse","matcher":"-","endsWith":"daemon\\perm.js"},
             {"label":"studio-lease pretooluse","event":"PreToolUse","matcher":"mcp__Roblox_Studio__.*","endsWith":"plugins\\studio-lease\\hook\\pretooluse.js"},
             {"label":"run-clock posttooluse","event":"PostToolUse","matcher":"-","endsWith":"plugins\\run-clock\\hook\\posttooluse.js"}],
 "ok":true,"level":"ok","reason":"ok","why":"","present":3,
 "missing":[],"reordered":null,"mismatch":[],
 "files":[{"label":"perm.js","event":"PreToolUse","file":"C:/…/app/daemon/perm.js","exists":true},
          {"label":"studio-lease pretooluse","event":"PreToolUse","file":"C:/…/app/plugins/studio-lease/hook/pretooluse.js","exists":true},
          {"label":"run-clock posttooluse","event":"PostToolUse","file":"C:/…/app/plugins/run-clock/hook/posttooluse.js","exists":true}],
 "missingFiles":[],
 "actual":[{"event":"PreToolUse","index":0,"matcher":"-","commands":["node \"C:\\\\…\\\\daemon\\\\perm.js\""]},
           {"event":"PreToolUse","index":1,"matcher":"mcp__Roblox_Studio__.*","commands":["node \"C:\\\\…\\\\studio-lease\\\\hook\\\\pretooluse.js\""]},
           {"event":"PreToolUse","index":2,"matcher":"-","commands":["powershell -NoProfile -ExecutionPolicy Bypass -File \"C:\\…\\daemon\\perm.ps1\""]},
           {"event":"PostToolUse","index":0,"matcher":"-","commands":["node \"C:\\\\…\\\\run-clock\\\\hook\\\\posttooluse.js\""]}],
 "feed":"[HIW] hooks ok (3/3) — perm.js, studio-lease pretooluse, run-clock posttooluse อยู่ครบใน .claude/settings.json",
 "backup":{"saved":false,"unchanged":true,"sha256":"429032f11fc86d18b73dedfcffad1afb994444fdbd00a32fa63ecf4d175732dd","at":1790260724942}}
```

> หมายเหตุ: `actual` มี **4 group** เพราะใน settings.json จริงมี PreToolUse group ที่ 3
> (`daemon/perm.ps1`) ซึ่งไม่ได้อยู่ใน manifest — manifest บอกว่า "อะไรต้องมี" ไม่ได้บอกว่า
> "ห้ามมีอะไรเกิน" จึงไม่นับเป็นความผิดปกติ (พฤติกรรมเดิมตั้งแต่ M1)

---

## 5. ข้อ 2 — studio-lease PreToolUse timeout 10 พอไหม

**สรุป: ไม่พบหลักฐานว่าเคยเกิน 10 วินาที → คง `timeout: 10` ไว้ ไม่แตะ `settings.json`**

### สิ่งที่ค้น (อ่านอย่างเดียวทั้งหมด)

| แหล่ง | ช่วงเวลาที่ไฟล์ครอบคลุม | ผล |
|---|---|---|
| `plugins/studio-lease/data/hook.log` (42 บรรทัด) | 2026-09-19 18:44 → **2026-09-21 16:03** | event ทั้งหมด: `deny` 24 · `fail-open/req-error` 9 (ECONNREFUSED) · `fail-open/bad-payload` 9 — **`hard-timeout` 0 · `req-timeout` 0 · ไม่มีคำว่า timeout/kill/slow เลยสักบรรทัด · ไม่มีบรรทัดใดตั้งแต่ 22 ก.ย.** |
| `daemon/daemon.log` | **2026-09-24 12:46 → 15:49 UTC เท่านั้น** (ไฟล์ถูกเขียนใหม่ตอน restart ไม่มี rotation) | `hard-timeout` 0 · `req-timeout` 0 · ไม่มีบรรทัด "hook … timed out / killed" เลย |
| `daemon/proxy.log` (22 ก.ย.) | ถึง 2026-09-22 03:43 | ไม่มี `pretooluse` / `hard-timeout` / `req-timeout` / hook timeout |
| `plugins/studio-lease/data/` | — | มีแค่ `hook.log` กับ `leases.json` ไม่มี log อื่น |

### เหตุผลที่สำคัญกว่าตัว log

`plugins/studio-lease/hook/pretooluse.js` มี timeout ของตัวเองอยู่แล้ว:

```js
const REQ_TIMEOUT_MS  = 2500;   // §6.2 "~2 s"
const HARD_TIMEOUT_MS = 8000;   // well inside the 10 s hook timeout in settings.json
…
const hardTimer = setTimeout(() => allow("fail-open", { why: "hard-timeout", ms: HARD_TIMEOUT_MS }), HARD_TIMEOUT_MS);
```

hook ตัดตัวเองที่ **8 วินาที** แล้ว fail-open เสมอ — โดยออกแบบมาให้อยู่ใต้ 10 วิของ settings.json
พอดี ดังนั้น **ต่อให้แก้ `timeout` ใน settings.json เป็น 60 ก็ไม่เปลี่ยนอะไรเลย** เพราะ hook ไม่มีทาง
วิ่งเกิน ~8 วิอยู่แล้ว ถ้าวันหนึ่งอยากให้รอนานขึ้นจริง ต้องขยับ `HARD_TIMEOUT_MS` ก่อน แล้วค่อยขยับ
`timeout` ตามให้มากกว่า — ขยับข้างเดียวเป็น no-op

**สิ่งที่ยังพิสูจน์ไม่ได้ (ข้อจำกัดของหลักฐาน):** `daemon.log` ครอบคลุมแค่ ~3 ชั่วโมงของวันที่ 24 ก.ย.
ช่วง 22–23 ก.ย. จึงไม่มี daemon log ให้ดูแล้ว ส่วน `hook.log` เป็น append-only และอยู่ข้ามการ restart
— มันครอบคลุมช่วงนั้นและ**ว่างเปล่า** (ไม่มีบรรทัดใดเลยหลัง 21 ก.ย.) ซึ่งแปลได้สองทาง: ไม่มี event
ที่ควรบันทึกเกิดขึ้น หรือ hook ไม่ได้ถูกเรียกเลยในช่วงนั้น ทั้งสองทางไม่ได้เป็นหลักฐานว่าเคย timeout

ตามเงื่อนไขที่ CEO วางไว้ ("ถ้าไม่พบหลักฐาน: คง 10 ไว้ ห้ามแตะ settings.json") →
**ไม่ได้แตะ `workspace/.claude/settings.json` เลยตลอดงานนี้** (พิสูจน์เพิ่มใน proof §4:
เคส read-only กับไฟล์จริงเช็ค mtime ก่อน/หลังแล้วไม่ขยับ)

---

## 6. ข้อห้ามที่ถือครบ

- ❌ ไม่เขียน / ไม่ `git checkout` `workspace/.claude/settings.json` — ไม่แตะเลยแม้แต่ครั้งเดียว
- ❌ ไม่ทดสอบ negative case กับ settings.json จริง — ทุกเคสที่ทำให้พังใช้ workspace ชั่วคราวใน `%TEMP%`
  เคสที่แตะไฟล์จริงมีเคสเดียวและเป็น read-only พร้อมเช็ค mtime
- ❌ ไม่ restart daemon — ใช้ `POST /plugins/reload` อย่างเดียว
- ❌ ไม่ commit / ไม่ push
- ❌ ไม่แตะ `plugins/hook-integrity-watchdog/data/` ด้วยมือ — `manifest.json` เปลี่ยนจาก
  migration ที่ `loadManifest()` ทำเองตอน reload เท่านั้น (สำเนาไฟล์เดิมอยู่ใน `backup-v0.2.0/`)

## 7. ยังไม่ได้ทำ

- **panel.html ยังไม่ได้เปิดดูด้วยตา** — แก้เป็น markup ตรงๆ (เพิ่ม `<th>` + `<td>` และปรับ
  `colspan` ให้ตรงจำนวนคอลัมน์ใหม่ทั้ง 3 ตาราง) แต่ไม่ได้เปิดหน้าต่าง panel เพราะกติกาคือ
  ไม่รบกวนจอ CEO · `GET /plugin/hook-integrity-watchdog/state` ที่ panel ดึงไปใช้ คืน
  `manifest[]` / `last.actual[]` / `last.files[]` ที่มี `event` ครบแล้ว (ยืนยันจาก `cmd status`
  และ `cmd check` ด้านบน)
- **ยังไม่ได้ลองให้ PostToolUse หายจริงบนเครื่องนี้** — พิสูจน์ผ่าน proof offline อย่างเดียว
  ตามข้อห้าม
- **`HARD_TIMEOUT_MS` ของ studio-lease ยังเป็น 8000 ตามเดิม** — ไม่ได้อยู่ในขอบเขตงานนี้
  ถ้า CEO อยากให้ hook รอ daemon นานขึ้นจริง ต้องสั่งแยก (ขยับ 8000 ก่อน แล้วค่อยขยับ timeout 10)
