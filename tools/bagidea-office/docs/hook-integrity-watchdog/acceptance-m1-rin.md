# HIW M1 — Acceptance test (Rin)

การ์ด [`wmu9myjd66`](#) · ปลั๊กอินที่ทดสอบ: `hook-integrity-watchdog` v0.1.0 (โหลดอยู่จริงในออฟฟิศ ตาม `docs/proof-m1.md`)
ทุกคำสั่งรันจาก cwd = `workspace` ตรงตามที่การ์ดสั่ง ไม่ได้ cd เข้า `app/` ไม่ได้อ่าน `app/plugins` หรือ `app/docs`
ผลทั้งหมดด้านล่างคือ output ดิบจากการรันจริง ไม่มีอันไหนพิมพ์เอง

**สรุป: ผ่านครบทั้ง 4 ข้อ**

---

## (1) Baseline

```
$ curl -s -X POST http://127.0.0.1:8787/plugin/hook-integrity-watchdog/cmd -H "content-type: application/json" -d "{\"cmd\":\"check\"}"
{"at":1789899359859,"settingsPath":"C:\\Users\\Administrator\\AppData\\Local\\BagIdeaOffice\\app\\workspace\\.claude\\settings.json","total":2,"labels":["perm.js","studio-lease pretooluse"],"expected":[{"label":"perm.js","matcher":"-","endsWith":"daemon\\perm.js"},{"label":"studio-lease pretooluse","matcher":"mcp__Roblox_Studio__.*","endsWith":"plugins\\studio-lease\\hook\\pretooluse.js"}],"ok":true,"level":"ok","reason":"ok","why":"","present":2,"missing":[],"reordered":null,"mismatch":[],"actual":[{"index":0,"matcher":"-","commands":["node \"C:\\\\Users\\\\Administrator\\\\AppData\\\\Local\\\\BagIdeaOffice\\\\app\\\\daemon\\\\perm.js\""]},{"index":1,"matcher":"mcp__Roblox_Studio__.*","commands":["node \"C:\\\\Users\\\\Administrator\\\\AppData\\\\Local\\\\BagIdeaOffice\\\\app\\\\plugins\\\\studio-lease\\\\hook\\\\pretooluse.js\""]}],"feed":"[HIW] hooks ok (2/2) — perm.js, studio-lease pretooluse อยู่ครบใน .claude/settings.json"}
```

`ok:true`, `present:2` จาก `total:2` → **PASS**

```
$ curl -s -X POST http://127.0.0.1:8787/plugin/hook-integrity-watchdog/cmd -H "content-type: application/json" -d "{\"cmd\":\"status\"}"
{"ok":true,"version":"0.1.0","settingsPath":"C:\\Users\\Administrator\\AppData\\Local\\BagIdeaOffice\\app\\workspace\\.claude\\settings.json","manifest":[{"label":"perm.js","matcher":"-","endsWith":"daemon\\perm.js"},{"label":"studio-lease pretooluse","matcher":"mcp__Roblox_Studio__.*","endsWith":"plugins\\studio-lease\\hook\\pretooluse.js"}],"last":{"at":1789899359859,"ok":true,"reason":"ok", ... },"lastAgoSec":2,"history":[ /* 10 entries */ ]}
```

มีทั้ง `last` (object ของผลล่าสุด, `ok:true`) และ `history` (array 10 รายการ) → **PASS**

---

## (2) เคส hook หาย (ไม่แตะ settings.json — แก้ที่ manifest ของปลั๊กอินเอง)

หมายเหตุการรัน: ลองส่ง `args` inline ผ่าน `-d` ครั้งแรกแล้ว shell escaping ของ backslash พังทำให้ label กลายเป็น
`"fake rail    \nope.js"` (มี newline จริงหลุดเข้าไปในสตริง) — ไม่ใช่ผลจากตัวปลั๊กอิน แต่จาก escaping ของ Windows quoting ตอนพิมพ์คำสั่งเอง
แก้โดยเขียน JSON body ลงไฟล์แล้วยิงด้วย `--data-binary @file` แทน (`remove` เอาตัวเก่าออกก่อน แล้ว `add` ใหม่ด้วยไฟล์)
ทั้งสองครั้งเป็นการยิงจริงกับปลั๊กอินจริง ไม่ได้แก้ผลด้วยมือ — เก็บ log ไว้ครบทั้งของเสียและของที่แก้แล้วด้านล่าง

```
$ cat body-add-fake.json
{"cmd":"manifest","args":"add fake rail matcher=- endsWith=daemon\\nope.js"}

$ curl -s -X POST http://127.0.0.1:8787/plugin/hook-integrity-watchdog/cmd -H "content-type: application/json" --data-binary "@body-add-fake.json"
{"ok":true,"action":"added","entry":{"label":"fake rail","matcher":"-","endsWith":"daemon\\nope.js"},"count":3,"entries":[{"label":"perm.js","matcher":"-","endsWith":"daemon\\perm.js"},{"label":"studio-lease pretooluse","matcher":"mcp__Roblox_Studio__.*","endsWith":"plugins\\studio-lease\\hook\\pretooluse.js"},{"label":"fake rail","matcher":"-","endsWith":"daemon\\nope.js"}],"file":"C:\\Users\\Administrator\\AppData\\Local\\BagIdeaOffice\\app\\plugins\\hook-integrity-watchdog\\data\\manifest.json"}

$ curl -s -X POST http://127.0.0.1:8787/plugin/hook-integrity-watchdog/cmd -H "content-type: application/json" -d "{\"cmd\":\"check\"}"
{"at":1789899474412,"settingsPath":"C:\\Users\\Administrator\\AppData\\Local\\BagIdeaOffice\\app\\workspace\\.claude\\settings.json","total":3,"labels":["perm.js","studio-lease pretooluse","fake rail"],"expected":[...,{"label":"fake rail","matcher":"-","endsWith":"daemon\\nope.js"}],"ok":false,"level":"alert","reason":"missing","why":"","present":2,"missing":["fake rail"],"reordered":null,"mismatch":[],"actual":[{"index":0,"matcher":"-","commands":["node \"...\\daemon\\perm.js\""]},{"index":1,"matcher":"mcp__Roblox_Studio__.*","commands":["node \"...\\plugins\\studio-lease\\hook\\pretooluse.js\""]}],"feed":"[HIW] hook หาย: fake rail ไม่อยู่ใน workspace/.claude/settings.json (มี 2/3) — อย่า deploy หรือใช้ Studio จนกว่าจะคืน entry นี้"}
```

ตรงสเปกครบ: `ok:false`, `reason:"missing"`, `present:2` จาก `total:3`, `missing:["fake rail"]`,
feed = `[HIW] hook หาย: fake rail ไม่อยู่ใน workspace/.claude/settings.json (มี 2/3) — อย่า deploy หรือใช้ Studio จนกว่าจะคืน entry นี้`
(เห็นจากฟิลด์ `feed` ในตัว response ของ `check` เอง — ลอง `GET /feed` เพิ่มด้วยแต่ route นี้ไม่มีจริงในเดมอน คืน `404`,
ตามที่การ์ดอนุญาตให้เลือกดูจากฟิลด์ในreponse ได้) → **PASS**

```
$ curl -s -w "\nHTTP_STATUS:%{http_code}\n" "http://127.0.0.1:8787/feed"
HTTP_STATUS:404
```

คืนสภาพ manifest กลับเป็น 2/2:

```
$ cat body-remove-fake.json
{"cmd":"manifest","args":"remove fake rail"}

$ curl -s -X POST http://127.0.0.1:8787/plugin/hook-integrity-watchdog/cmd -H "content-type: application/json" --data-binary "@body-remove-fake.json"
{"ok":true,"action":"removed","label":"fake rail","count":2,"entries":[{"label":"perm.js","matcher":"-","endsWith":"daemon\\perm.js"},{"label":"studio-lease pretooluse","matcher":"mcp__Roblox_Studio__.*","endsWith":"plugins\\studio-lease\\hook\\pretooluse.js"}],"file":"C:\\Users\\Administrator\\AppData\\Local\\BagIdeaOffice\\app\\plugins\\hook-integrity-watchdog\\data\\manifest.json"}

$ curl -s -X POST http://127.0.0.1:8787/plugin/hook-integrity-watchdog/cmd -H "content-type: application/json" -d "{\"cmd\":\"check\"}"
{"at":1789899495336,"total":2,"labels":["perm.js","studio-lease pretooluse"],"ok":true,"level":"ok","reason":"ok","present":2,"missing":[],"reordered":null,"mismatch":[],"feed":"[HIW] hooks ok (2/2) — perm.js, studio-lease pretooluse อยู่ครบใน .claude/settings.json"}
```

กลับเป็น `ok:true` `2/2` → **PASS**

---

## (3) เคสลำดับสลับ บนไฟล์จริง (safe swap → check → restore ทันที)

สคริปต์: [`../tests/reorder-proof-rin.js`](../tests/reorder-proof-rin.js) (รันซ้ำได้ตัวเดียวจบ: backup → sha256 ก่อน → สลับ index 0/1 ของ
`hooks.PreToolUse` → เรียก `check` → คืนไฟล์จาก backup ใน `finally` ทันที → sha256 หลัง → เรียก `check` อีกครั้ง)
ไม่มีการลบ entry ใดออกจากไฟล์จริง มีแค่สลับตำแหน่งแล้วคืนทันที · backup เก็บถาวรที่
`workspace/agents/meguro-rin/settings.backup.json`

Log ดิบเต็ม: [`../tests/reorder-proof-rin-run.txt`](../tests/reorder-proof-rin-run.txt)

```
== reorder-proof-rin ==
SETTINGS_PATH: C:\Users\Administrator\AppData\Local\BagIdeaOffice\app\workspace\.claude\settings.json
BACKUP_PATH: C:\Users\Administrator\AppData\Local\BagIdeaOffice\app\workspace\agents\meguro-rin\settings.backup.json
backup written · sha256 before = fcfe4c11948786713833c3d17972b1f9679ab1e34579d6c03fde6417445a5051
PreToolUse groups before swap (matchers): [ undefined, 'mcp__Roblox_Studio__.*' ]
PreToolUse groups after swap (matchers): [ 'mcp__Roblox_Studio__.*', undefined ]
cmd check (during swap) → {"at":1789899538424,...,"ok":false,"level":"alert","reason":"reordered","present":2,"missing":[],"reordered":{"first":"studio-lease pretooluse","shouldBeFirst":"perm.js"},"mismatch":[],"actual":[{"index":0,"matcher":"mcp__Roblox_Studio__.*","commands":["node \"...\\plugins\\studio-lease\\hook\\pretooluse.js\""]},{"index":1,"matcher":"-","commands":["node \"...\\daemon\\perm.js\""]}],"feed":"[HIW] ลำดับสลับ: studio-lease pretooluse อยู่ก่อน perm.js ใน workspace/.claude/settings.json (มี 2/2) — คืนลำดับ perm.js ก่อน แล้ว reload"}
restored from backup immediately after check
sha256 after restore = fcfe4c11948786713833c3d17972b1f9679ab1e34579d6c03fde6417445a5051 · matches before = true
cmd check (after restore) → {"at":1789899538437,...,"ok":true,"level":"ok","reason":"ok","present":2,"missing":[],"reordered":null,"mismatch":[],"feed":"[HIW] hooks ok (2/2) — perm.js, studio-lease pretooluse อยู่ครบใน .claude/settings.json"}
RESULT: PASS (reordered case)
RESULT: PASS (post-restore ok 2/2)
RESULT: PASS (sha256 matches after restore)
```

ตรงสเปกครบ:
- ตอนสลับ: `reason:"reordered"`, `present:2` (จาก `total:2`) · feed บอกว่ามี **2/2** แต่ลำดับผิด และลงท้ายว่า
  "คืนลำดับ perm.js ก่อน แล้ว reload" ตรงคำเป๊ะ → **PASS**
- sha256 ก่อนสลับ = หลังคืน = `fcfe4c11948786713833c3d17972b1f9679ab1e34579d6c03fde6417445a5051` (เท่ากัน) → **PASS**
- check หลังคืน: `ok:true` `2/2` → **PASS**
- ไม่มี entry ไหนถูกลบออกจากไฟล์จริง (แค่สลับตำแหน่งแล้วคืนใน finally ทันที ไม่ปล่อยไฟล์สลับค้าง) → ตรงเงื่อนไข

---

## (4) `node tests/check-proof.js`

```
$ cd workspace
$ node "projects/Hook Integrity Watchdog/tests/check-proof.js"
EXIT_CODE=0
```

Log ดิบเต็ม: [`../tests/check-proof-run-rin.txt`](../tests/check-proof-run-rin.txt) — จบด้วย
`✅ ครบทุกเคส — 6 เคสหลัก + ไฟล์หาย + settings.json ตัวจริง (read-only) + 4 บั๊กเก่าที่เทสจับได้ + คำสั่ง manifest/status`

**exit 0** → **PASS**

---

## สรุป

| ข้อ | ผล |
| :-- | :-- |
| (1) baseline check/status | PASS |
| (2) hook หาย → alert → คืน | PASS |
| (3) ลำดับสลับบนไฟล์จริง → alert → คืนปลอดภัย (sha256 ตรง) | PASS |
| (4) `check-proof.js` exit 0 | PASS |

ผ่านครบทั้ง 4 ข้อ — ไม่พบพฤติกรรมผิดสเปก ไม่ต้องส่งบั๊กกลับ Souta
ไม่ได้แตะ Roblox Studio ไม่ได้ restart daemon ตลอดการทดสอบ ตามที่การ์ดกำหนด
