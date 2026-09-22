# Run Clock M4 — proof (ติดตั้งจริง)

Souta · 2026-09-22 · การ์ด `wmubpo00ap` · เริ่ม 16:06 น. เขียนเอกสารนี้ 16:13 น.
ทำในรันเดียวกับส่วน A (commit wire-hooks) — ไม่ restart daemon, ไม่เปิด Studio

## 0. §1.4 แก้เป็น fixed-offset ก่อน (เงื่อนไขที่ M3 ของ Rin ตั้งไว้)

`out/rc_m3_rin.md` §3 ตัดสินว่าสเปกคิดผิดวิธี (สัดส่วนของ cap ไม่ใช่ระยะห่างจากจุดตัด)
แก้ครบตามนั้น:

| ไฟล์ | เดิม | ใหม่ |
|---|---|---|
| `docs/spec.md` §1.4 | "scaled proportionally (50% / 73.3% / 83.3% / 93.3% ของ capMs)" | "fixed minutes remaining before the cut — `capMs - {15, 8, 5, 2} min`" + บันทึกว่า cap ที่เล็กกว่า offset ทำให้ checkpoint นั้นไม่ยิงเลย (ไม่ใช่ยิงที่นาที 0) |
| `docs/spec.md` §2 | "checkpoint whose ratio corresponds to `capMs - 5min`" | "five minutes before the cut — `capMs - 5min`" |
| `docs/test-plan.md` B5 | "thresholds scale to 5/7.33/8.33/9.33 — T-5 ที่ 8.33 นาที" | "thresholds = cap − {15,8,5,2} = −5/2/5/8 นาที — T-5 (id "25") ยิงที่ elapsed **5 นาที**พอดี และ "15" ไม่ยิงเลยที่ cap นี้" |
| `plugin/lib/clock.js` | `CHECKPOINTS[].ratio` = 15/30, 22/30, 25/30, 28/30 · `dueCheckpoints`: `elapsedMs >= c.ratio * capMs` | `CHECKPOINTS[].offsetMin` = 15, 8, 5, 2 · `dueCheckpoints`: `thresholdMs = capMs - c.offsetMin*60000` แล้ว `thresholdMs > 0 && elapsedMs >= thresholdMs` |
| `tests/b-checkpoints.test.js` B5 | assert 8.33 นาที + caveat "1.67 นาทีก่อนตัด" | assert 2/5/8 นาที, `landingId()==="25"`, และ assert แยกว่า "15" ไม่ due ที่ elapsed 0 และไม่ due เลยจนนาที 9.9 |
| `plugin/panel.html` (เพิ่มเอง) | ขีด tick วางที่ `ratio * 100%` | วางที่ `(capMs - offsetMin*60000)/capMs` และซ่อน tick ที่ threshold ติดลบ · title โชว์นาทีจริงของ cap นั้น |

panel.html ไม่ได้อยู่ใน 3 จุดที่การ์ดสั่ง แต่มันถือ `ratio` ชุดเดียวกันอยู่ ถ้าไม่แก้ ขีดบน
แถบจะไปวางผิดที่ทันทีที่ cap ถูก override — แก้ให้สอดคล้องกัน 1 จุด ไม่กระทบเทส E3

ตารางค่าที่ได้จริง (รันจาก `plugin/lib/clock.js` หลังแก้):

```
cap 30 min -> 15@15  22@22  25@25  28@28      ← เหมือนเดิมเป๊ะ
cap 10 min -> 15@-5  22@2   25@5   28@8       ← T-5 = เหลือ 5 นาทีจริง
cap 20 min -> 15@5   22@12  25@15  28@18
cap30 sweep: 15:["15"] 22:["15","22"] 25:["15","22","25"] 28:["15","22","25","28"]
```

เทสทั้งชุด (node v24.19.0):

```
$ node --test "tests/*.test.js"
ℹ tests 46   ℹ pass 46   ℹ fail 0   ℹ duration_ms 3248.7226
```

46/46 ครบเท่าเดิม ไม่มีเทสไหนถูกลบหรือถูกปิด

## 1. copy ปลั๊กอิน + reload

copy เฉพาะ 7 ไฟล์ที่ `docs/install.md` §1 ระบุ (ไม่มี `tests/`, ไม่มี `docs/`):

```
plugins/run-clock/plugin.json          1385 bytes
plugins/run-clock/index.js             5507 bytes
plugins/run-clock/panel.html           7463 bytes
plugins/run-clock/lib/clock.js         3663 bytes
plugins/run-clock/lib/store.js         4768 bytes
plugins/run-clock/lib/checklist.js     3164 bytes
plugins/run-clock/hook/posttooluse.js  7048 bytes
```

```
$ curl -s -X POST http://127.0.0.1:8787/plugins/reload -H "x-bagidea-ui: 1"
{"ok":true,"loaded":9}
```

`GET /plugins` → `{"id":"run-clock","name":"⏱ Run Clock","version":"0.1.0","panel":true,
"commands":["status","history"],"core":false}` (9 ปลั๊กอิน จากเดิม 8)

`daemon.log` บรรทัดโหลด — ไม่มี load failure:

```
[plugin] loaded run-clock v0.1.0
```

และ command ตอบจริงทันที:

```
$ curl -s -X POST .../plugin/run-clock/cmd -d '{"cmd":"status"}'
{"ok":true,"version":"0.1.0","capMs":1800000,"capMin":30,"count":0,"runs":[],"line":"⏱ ไม่มีรอบไหนกำลังวิ่ง"}
```

## 2. settings.json — MERGE (ไม่ใช่เขียนทับ)

backup: `workspace/.claude/settings.json.bak-20260922-runclock` (สำเนาก่อนแก้ ยังอยู่)

diff ก่อน/หลัง — **เพิ่มอย่างเดียว 11 บรรทัด ไม่มีบรรทัดไหนถูกลบหรือย้าย**:

```diff
$ diff settings.json.bak-20260922-runclock settings.json
22a23,33
>     ],
>     "PostToolUse": [
>       {
>         "hooks": [
>           {
>             "type": "command",
>             "command": "node \"C:\\\\Users\\\\Administrator\\\\AppData\\\\Local\\\\BagIdeaOffice\\\\app\\\\plugins\\\\run-clock\\\\hook\\\\posttooluse.js\"",
>             "timeout": 5
>           }
>         ]
>       }
```

(บรรทัด `22a23` ที่เห็นเป็น `]` คือ `]` ปิด `PreToolUse` ที่ย้ายมาบรรทัดใหม่เพราะมีคีย์ต่อท้าย
— ตัวรายการ `PreToolUse` เองไม่ถูกแตะ)

`PreToolUse` 2 รายการเดิมเหมือนเดิมทุกไบต์ ตรวจด้วยการเทียบ JSON กับ backup:

```
PreToolUse unchanged: true
```

ลำดับคงเดิม: index 0 = `daemon\perm.js` ไม่มี matcher (timeout 60), index 1 =
`plugins\studio-lease\hook\pretooluse.js` matcher `mcp__Roblox_Studio__.*` (timeout 10)
รายการใหม่ไม่มี `matcher` และ `timeout: 5` ตาม `docs/install.md` §2

## 3. Hook Integrity Watchdog — ทันทีหลังแก้

```
$ curl -s -X POST .../plugin/hook-integrity-watchdog/cmd -d '{"cmd":"check"}'
{"ok":true,"reason":"ok","present":2,"missing":[],"missingFiles":[],
 "reordered":null,"mismatch":[],
 "feed":"[HIW] hooks ok (2/2) — perm.js, studio-lease pretooluse อยู่ครบใน .claude/settings.json"}
```

`ok:true` → ไม่ต้องคืน backup (backup เก็บไว้ตามเดิมเผื่อถอน)

## 4. live proof — **ค้าง 1 ข้อ** (ตามธรรมชาติของฮุก ไม่ใช่ความล้มเหลว)

สิ่งที่พิสูจน์ได้แล้ววันนี้ — ฝั่ง event ของปลั๊กอินทำงานจริงบน daemon ตัวจริง
(เห็นทั้ง start และ end ของ run คนอื่นภายในไม่กี่นาทีหลัง reload):

```
[run-clock] start t12 agent=meguro-rin session=s1790068280416
{"plugin":"run-clock","action":"end","task":"t12","why":"task.completed","ts":1790068358919}
[run-clock] start t15 agent=main session=s1790068381117
[run-clock] start t16 agent=main session=s1790068383603
```

`{"cmd":"status"}` ระหว่างที่ t15 วิ่งอยู่ ตอบตัวเลขจริง ไม่ใช่ค่าปั้น:

```json
{"count":1,"runs":[{"task":"t15","agent":"main","session":"s1790068381117",
 "startedAt":1790068381138,"elapsedMs":1367,"capMs":1800000,"elapsedMin":0,
 "remainingMin":30,"checkpointsFired":[],"due":[],"landingCheckpoint":"25",
 "message":"⏱ Run Clock: ผ่านไป 0 นาที เหลือ ~30 นาทีก่อน daemon ตัดที่ 30"}]}
```

**สิ่งที่ยังค้าง:** บรรทัด `⏱ Run Clock: ผ่านไป 15 นาที …` ใน transcript ของ run จริง

- รันของผมเอง (`OFFICE_TASK=t8`, เริ่ม 16:06) เริ่ม **ก่อน** ปลั๊กอินถูกโหลด → ปลั๊กอิน
  ไม่เคยได้ยิน `task.started` ของมัน: `GET /plugin/run-clock/remaining?task=t8` ตอบ
  `{"ok":true,"running":false,"task":"t8"}` ตามที่ควรเป็น (ไม่เดา `startedAt` ปลอม — เทส A4)
  จึงเป็นไปไม่ได้ที่รันนี้จะยิง checkpoint แม้จะยาวถึงนาที 15
- `GET /sessions/log` ค้นคำว่า "Run Clock" ได้ **0 ครั้ง** ณ 16:13 — ตรงกัน ไม่มีบรรทัดปลอม
- ฮุกใน `settings.json` มีผลตั้งแต่ turn ถัดไปของแต่ละ session อยู่แล้ว (install.md §2)

**ปิดข้อนี้ได้เมื่อไร:** run ไหนก็ได้ที่ **เริ่มหลัง 16:12 น. วันนี้** แล้วยาวเกิน 15 นาที —
ให้เช็ค `GET /sessions/log` ว่ามี `⏱ Run Clock: ผ่านไป 15 นาที` ครั้งเดียวไม่ซ้ำ และ
`GET /plugin/run-clock/remaining?task=<task>` ตอบ `running:true` พร้อม elapsed ตรงช่วง
ไม่ได้ดันรันไหนให้ยาวเพื่อทดสอบ (test-plan §G ห้ามไว้เอง — เผาเวลาที่ปลั๊กอินนี้เกิดมาเพื่อรักษา)

## 5. ส่วน A ในรันเดียวกัน — commit wire-hooks

```
commit 55f533d2834687774de8638cdca625023284d6b7   (main, ยังไม่ push)
fix(daemon): wire-hooks merges settings.json instead of overwriting it,
so plugin hooks survive a restart (Hook Integrity Watchdog M2)

 daemon/tests/wire-hooks.test.js | 121 +++++++++++++++++++++++++++-
 daemon/wire-hooks-runtime.js    |  59 ++++++++++++++--
 2 files changed, 173 insertions(+), 7 deletions(-)
```

`node --test daemon/tests/wire-hooks.test.js` → 9 ผ่าน 0 ล้ม ก่อน commit ·
`daemon/server.js` มี 8 hunk แต่ไม่มี hunk ไหนแตะ `wireWorkspaceSettings`/merge เลย
(ทั้งหมดเป็น i18n governor + `OFFICE_SESSION`) → **ไม่ stage server.js** ตามใบสั่ง ·
ไฟล์ที่ห้ามรวมยังค้างใน working tree ครบตามเดิม (proxy.js, package.json, settings.json
ทั้ง 2 ไฟล์, i18n-governor.test.js, office-session-env.test.js, proxy.test.js, .bak, .codex/,
node_modules/, package-lock.json, daemon.log.*) · ไม่ push ไม่ rebase ไม่ stash

commit นี้เกี่ยวโดยตรงกับ M4: ก่อนแก้ wire-hooks `settings.json` ของ workspace จะถูก
เขียนทับตอน daemon รันใหม่ ซึ่งจะกวาด `PostToolUse` ที่เพิ่งเติมทิ้งไปทั้งก้อน

## สรุป

ติดตั้งแล้วจริง 3 อย่าง: ปลั๊กอินอยู่ใน `app/plugins/run-clock/` และ daemon โหลดสำเร็จ ·
`PostToolUse` ถูก merge ลง `settings.json` โดย `PreToolUse` ไม่ขยับ · watchdog ตอบ `ok:true`
หลังแก้ · §1.4 เป็น fixed-offset แล้วทั้งสเปก/test-plan/โค้ด โดย cap 30 นาทียังได้
15/22/25/28 เท่าเดิม · เหลือข้อเดียวคือ transcript line ของ checkpoint จริง ซึ่งต้องรอ
run ที่เริ่มหลังติดตั้งและยาวพอ
