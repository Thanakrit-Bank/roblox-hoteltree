# 🔑 Studio Lease — proof M3-session (v0.1.6)

> ผู้เขียน: Oribe Souta · 2026-09-21 · การ์ด `wmuaacbgv1b` (ต่อที่ `wmuabqbam1e`)
> ขอบเขต: `OFFICE_SESSION` จากเดมอน + การ scope การปลด lease ด้วย session
> **ไม่ได้** รีสตาร์ทเดมอน ไม่ได้ reload ปลั๊กอิน ไม่ได้ commit ไม่ได้แตะ Studio

---

## 1. ไฟล์ที่แก้ทุกไฟล์ พร้อมเลขบรรทัด

### 1.1 `daemon/server.js` — 3 จุด (แก้แล้ว, สำรองไว้ที่ `daemon/server.js.bak-20260921-m3session`)

ทั้งสามจุดคือทุกที่ที่ออฟฟิศ spawn โพรเซสลูกพร้อม `OFFICE_AGENT` — เติม `OFFICE_SESSION: (entry && entry.key) || ""` ต่อท้าย env block เดิม ไม่แตะคีย์อื่น

| # | บรรทัด (ไฟล์ปัจจุบัน) | จุด spawn | ค่า session |
|---|---|---|---|
| 1 | `daemon/server.js:2384` | `spawnAgent(agent, …)` — การรันงานปกติของเอเจนต์ | `entry.key` เดียวกับที่ `task.started/completed` ส่งเป็น `session` (บรรทัด 2283) |
| 2 | `daemon/server.js:3416` | `spawnAgent(parentId, …)` — ghost / sub-agent | `entry.key` เดียวกับ broadcast บรรทัด 3318/3324 (ghost ไม่มี turn id แยก TASK=SESSION) |
| 3 | `daemon/server.js:4617` | env ของ claude call ในห้องประชุม / break-room | `entry.key` ของ session ประชุม (ชุดเดียวกับ `meeting.*` บรรทัด 4581) |

ขนาดไฟล์: bak 462,923 B → ปัจจุบัน 463,663 B (`grep -c OFFICE_SESSION` = 0 → 3)

เทสคู่กัน: `daemon/tests/office-session-env.test.js` (67 บรรทัด, ไฟล์ใหม่) — **3/3 ผ่าน**
1. `every env block that sets OFFICE_AGENT also sets OFFICE_SESSION` (บรรทัด 37)
2. `OFFICE_SESSION carries entry.key — the same value task.started/completed broadcast as \`session\`` (บรรทัด 46)
3. `a run with no session still gets a defined, empty OFFICE_SESSION (old behaviour kept)` (บรรทัด 56)

### 1.2 `projects/Studio Lease/index.js` — v0.1.5 → v0.1.6 (529 → 568 บรรทัด)

สำรอง: `index.js.bak-20260921-m3session` (25,891 B, sha256 `9b0b7d2b…c5a29`)
ปัจจุบัน: 28,585 B, sha256 `e99462cd…060f30`

diff 3 hunk:

| hunk | บรรทัด (ไฟล์ใหม่) | สิ่งที่เปลี่ยน |
|---|---|---|
| `@@ -93,23 +93,54 @@` | 93–146 | เอกสารกฎ M3-session (98–120) + `scopeOf()` รับ `session`/`sessionId` (121) · `hasScope()` นับ session ด้วย (123) · `releasedByEvent()` — session เป็น **เงื่อนไขจำเป็น** ไม่ใช่ทางเข้าที่สอง (127–135) · `sameRun()` เทียบ session ก่อน turn (142) · `scopeLabel()` พิมพ์ทั้ง turn และ session (147) · `pub()` ส่ง `session` ออก API (77, 155) |
| `@@ -231,8 +262,13 @@` | 262–288 | `acquire`: ตอบ `holderSession` ใน 409 (254) · lease ที่ยังไม่มี scope รับทั้ง turn+session (266) · รันเดิมที่กลับมาใน turn ใหม่ = เจ้าของเดิม ไม่ใช่พี่น้องคนละ session (267) · เก็บ `session: want.session` ลง lease (288) |
| `@@ -331,6 +367,9 @@` | 367–372 | `renew`: lease ไม่มี scope รับ turn+session (369) · renew จากรันเดิมใน turn ใหม่ ย้าย turn scope ตาม ไม่เปลี่ยนมือข้ามรัน (370–372) |

API ที่รับ `session` เพิ่ม: `acquire` / `renew` (หัวไฟล์บรรทัด 13, 16) · `status` ส่ง `session` ของทุก lease กลับ (77)

### 1.3 เทสของโปรเจกต์

| ไฟล์ | บรรทัด | ผล |
|---|---|---|
| `tests/event-scope-proof.js` | 435 | **50/50 ผ่าน** — log: `tests/event-scope-proof-run-m3session.txt` |
| `tests/baseline-regression.js` | 163 | ผ่าน — บูต `tests/baseline-m3-index.js` (สำเนา byte-for-byte ของ 0.1.5) คู่กับ 0.1.6 บน workspace เดียวกัน แล้วเทียบทีละฟิลด์ |
| `tests/baseline-m3-index.js` | (สำเนา v0.1.5) | sha256 ตรงกับ `index.js.bak-20260921-m3session` |

### 1.4 ไฟล์ที่ **ไม่** แก้ — และเหตุผล (ข้อ 1 ของ CEO)

#### `daemon/wire-hooks-runtime.js` → ไม่ต้องแก้

ไฟล์นี้ (92 บรรทัด) ทำงานเดียว: เขียน `workspace/.claude/settings.json` ให้ PreToolUse entry ของ `perm.js` ชี้ path สัมบูรณ์ของอินสตอลนี้ (`buildPermHookEntry` บรรทัด 28, `mergeWorkspaceSettings` บรรทัด 54, `wireWorkspaceSettings` บรรทัด 74) และ **merge** โดยไม่ลบ entry ของปลั๊กอินอื่น (บรรทัด 63–64)
มันไม่รู้จัก agent ไม่รู้จัก turn ไม่รู้จัก task ไม่สร้างโพรเซส ไม่ตั้ง env สักตัว — `grep -n "OFFICE_AGENT\|OFFICE_TASK\|OFFICE_SESSION\|env" daemon/wire-hooks-runtime.js` คืนค่าว่าง
⇒ เรื่อง session ไม่มีอะไรให้แก้ที่นี่ มันคือตัวต่อสายเส้นทางไฟล์ ไม่ใช่ตัวส่งตัวตนของรัน

#### `hook/pretooluse.js` → **ไม่แก้ในไมล์สโตนนี้** (ตัดสินใจแล้ว)

ข้อเท็จจริงก่อน:
* hook อ่าน `process.env.OFFICE_AGENT` (บรรทัด 113) แล้วยิง `GET /plugin/studio-lease/status?agent=<agent>` (บรรทัด 121) — ไม่มีคำว่า session ทั้งไฟล์
* ฝั่ง route `status()` คิด `allowed` จาก **agent id ล้วน** — `index.js:405` `body.allowed = blocking.length === 0` โดย `blocking = leases.filter(l => l.agent !== agent)` (บรรทัด 403)
* ไฟล์ในโปรเจกต์กับที่ deploy อยู่ `plugins/studio-lease/hook/pretooluse.js` **เหมือนกันทุกไบต์** (diff ว่าง)

เหตุผลที่ไม่แก้:

1. **ขอบเขตของ M3-session คือ "ใครมีสิทธิ์ปลด lease" ไม่ใช่ "ใครมีสิทธิ์ขยับ Studio"** — ปัญหาจริงที่การ์ดนี้เกิดมาแก้คือ lease ถูก `event:task.completed` ของ **รันพี่น้องคนละ session** ปลดทิ้งกลางคัน (ดู `index.js:82–96`) การแก้จึงอยู่ที่ `releasedByEvent()`/`sameRun()` ครบแล้ว hook ไม่ได้อยู่บนเส้นทางนั้นเลย
2. **ถ้าส่ง `session=` ไปเฉย ๆ ผลลัพธ์ไม่เปลี่ยนแม้แต่ไบต์เดียว** — `status()` ไม่อ่านพารามิเตอร์ `session` การจะให้มีผลต้องแก้สูตร `allowed` ให้ "พี่น้อง session เดียวกัน = ผ่าน, คนละ session = ถูกบล็อก" ซึ่งคือ **เปลี่ยนสัญญาของ route ที่ deploy ใช้งานอยู่แล้ว (0.1.5)** ไม่ใช่การเติม env
3. **ถ้าเปลี่ยนสูตรนั้นตอนนี้ ความเสี่ยงเป็น deny ผิดตัว ไม่ใช่ allow ผิดตัว** — `OFFICE_SESSION` มีค่าจริงเฉพาะโพรเซสที่เดมอน (ฉบับแพตช์) spawn เท่านั้น รันที่ CEO เปิดเอง / เทอร์มินัลของเจ้าของ / โพรเซสที่เกิดก่อนรีสตาร์ท จะได้ค่าว่าง ถ้าตีความ "ว่าง = คนละ session" Studio ของเจ้าของจะโดนบล็อกเอง ซึ่งขัดหลัก fail-open ที่ CEO สั่งไว้เอง (hook บรรทัด 13–18) — ต้องเขียนกฎ "ว่าง = ไม่ออกความเห็น" ซึ่งก็คือพฤติกรรมวันนี้เป๊ะ ๆ
4. **ลำดับงาน** — แพตช์ `server.js` ยังไม่มีผล (ดูข้อ 3 ของเอกสารนี้) ฉะนั้นวันนี้ยังไม่มีโพรเซสไหนในเครื่องที่มี `OFFICE_SESSION` ไม่ว่าง แก้ hook ตอนนี้ = เขียนโค้ดที่ทดสอบจริงไม่ได้จนกว่าจะรีสตาร์ท

**สิ่งที่ค้างไว้เป็นข้อเสนอ M4 (ยังไม่ทำ):** ให้ `status()` รับ `session=` แล้วนับ lease ของ agent เดียวกันแต่คนละ session เป็น `blocking` (และ hook ส่ง `OFFICE_SESSION` ไปด้วย) — ทำให้ "สองรันของ oribe-souta" แย่ง Studio กันไม่ได้จริง ๆ ไม่ใช่แค่ปลด lease กันไม่ได้ เงื่อนไขที่ต้องมาพร้อมกัน: ว่าง = ไม่ออกความเห็น, และต้อง deploy หลังเดมอนรีสตาร์ทแล้วเท่านั้น รอคำสั่ง CEO

---

## 2. 10 เทสที่ล้มใน suite เต็ม — ล้มอยู่ก่อนแพตช์แล้ว

วิธีพิสูจน์: ก๊อปปี้ `daemon/` ทั้งชุดไปที่ `%TEMP%\m3pre\app\daemon` แล้ว **เขียนทับ `server.js` ด้วย `server.js.bak-20260921-m3session`** (`grep -c OFFICE_SESSION` = **0** ยืนยันว่าเป็นตัวก่อนแพตช์) จากนั้นรันเฉพาะไฟล์เทสเหล่านั้นในสำเนานั้น — **ไม่แก้เทสสักบรรทัด ไม่แตะ `daemon/` ตัวจริง**

node v24.19.0 · log เต็ม: `tests/prepatch-failures-run-m3session.txt` (253 บรรทัด)

| # | เทส | ไฟล์ | ผลกับ server.js ก่อนแพตช์ | สาเหตุจริง |
|---|---|---|---|---|
| 1 | a meeting tags transcript lines with phases and stays live while running | meetings.test.js | ✖ 15.8 s | `timed out waiting for 2 messages` |
| 2 | POST /discuss/message injects a CEO line (phase:user); 404 when not live | meetings.test.js | ✖ | `owner message to a live meeting is accepted` |
| 3 | live controls: pause holds, resume continues, end exits cleanly | meetings.test.js | ✖ | strictEqual |
| 4 | on end the meeting writes summary minutes + a validated .actions.json | meetings.test.js | ✖ 15.8 s | timeout |
| 5 | POST /discuss/message on a finished meeting returns 404 | meetings.test.js | ✖ 15.8 s | timeout |
| 6 | End pressed mid-turn drops the lagging reply | meetings.test.js | ✖ 16.6 s | `minutes must be written even after a quick End` |
| 7 | daemon exits cleanly on SIGTERM | shutdown.test.js | ✖ | `expected clean exit 0, got null` |
| 8 | (ทั้งไฟล์) `daemon\tests\workflows.test.js` | workflows.test.js | ✖ (subtest 15/15 ผ่าน) | `Assertion failed: !_wcsnicmp(filename, dir, dirlen), file src\win\fs-event.c, line 72` |
| 9 | repoRoot: finds the top of the repo from a subdirectory | worktree.test.js | ✖ | `C:\Users\Administrator\…` vs `C:\Users\ADMINI~1\…` |
| 10 | committed settings.json carries NO absolute path (placeholder only) | perm-hook.test.js | ✖ | settings.json มี path เต็มของเครื่องนี้ |

### สาเหตุจัดกลุ่ม — ทุกข้อคือ "เครื่อง Windows เครื่องนี้" ไม่ใช่แพตช์

* **#1–6 (meetings ×6)** — `bootIsolated()` ปลอม `claude` เป็นสคริปต์ไม่มีนามสกุลแล้วต่อ PATH ด้วย `:` (`meetings.test.js:88–90`) ซึ่งเป็นตัวคั่นของ POSIX บน Windows ต้องเป็น `;` และไฟล์ไม่มี `.cmd` จึงรันไม่ได้ ⇒ เทิร์นไม่เคยได้ข้อความกลับ ⇒ หมดเวลาทุกใบ
* **#7 (SIGTERM)** — Windows ไม่มี SIGTERM จริง โพรเซสถูกฆ่าโดยไม่มี exit code ⇒ `code === null`
* **#8 (workflows)** — libuv fs-event assert ใน native layer แล้วโพรเซสตาย subtest ทั้ง 15 ผ่านหมด ก่อนตาย (ตระกูลเดียวกับ #9: path สั้น 8.3 ของ temp dir)
* **#9 (repoRoot)** — `%TEMP%` ของบัญชีนี้คือ `C:\Users\ADMINI~1\…` (ชื่อ 8.3) แต่ git คืน path ยาว
* **#10 (settings.json)** — เดมอน (`wire-hooks-runtime.js`) เขียน path สัมบูรณ์ลง `workspace/.claude/settings.json` ทุกครั้งที่บูต ซึ่ง **เป็นพฤติกรรมที่ตั้งใจ** เทสนี้เฝ้าไฟล์ "ฉบับ commit" จึงล้มบนเครื่อง dev ที่เดมอนเคยบูตเสมอ (รันข้อนี้โดยก๊อป `workspace/.claude/settings.json` ตัวจริงเข้าไปในสำเนา เพื่อให้เห็นข้อความจริง ไม่ใช่ ENOENT)

### หลักฐานเชิงโครงสร้างเพิ่มอีกชั้น

`worktree.test.js`, `wire-hooks.test.js`, `perm-hook.test.js` **ไม่ require `server.js` เลย** (require `../worktree`, `../wire-hooks-runtime`, spawn `../perm.js`) — แพตช์ 3 บรรทัดใน `server.js` จึงแตะไม่ถึงตามนิยาม
และ `wire-hooks.test.js` **ผ่านครบ 9/9** ในรันก่อนแพตช์ (ไม่ได้อยู่ใน 10 ใบที่ล้ม — ใบ "settings.json absolute path" ที่ล้มจริงคือของ `perm-hook.test.js`)

---

## 3. คำตอบตรง ๆ: แพตช์ `server.js` ยังไม่มีผลกับโปรเซสที่รันอยู่

**ยังไม่มีผล — ยืนยัน 3 ทาง:**

1. **เวลา** — เดมอนที่รันอยู่คือ pid **26612**, `StartTime = 2026-09-20 14:43:15`
   ไฟล์ `daemon/server.js` ถูกแก้ **2026-09-21 04:05** ⇒ โพรเซสนี้เกิดก่อนแพตช์ ~13 ชั่วโมง 22 นาที Node อ่าน `server.js` ครั้งเดียวตอนบูต การแก้ไฟล์บนดิสก์ไม่ย้อนเข้าโพรเซสที่โหลดไปแล้ว
2. **env ของรันนี้** — เทิร์นนี้ (t163) ถูก spawn โดยเดมอนตัวเก่า: `OFFICE_AGENT=oribe-souta`, `OFFICE_TASK=t163`, **`OFFICE_SESSION=` (ว่าง/ไม่ถูกตั้ง)** ทั้งที่ไฟล์บนดิสก์ตั้งค่าไว้แล้ว 3 จุด
3. **ข้อมูลใน registry** — `GET /plugin/studio-lease/status` ตอนนี้ `count: 0` และ history ทุกใบยังเป็น `"session": ""` (เช่น `l_fdc205b86fb0` turn `t151`) ⇒ ยังไม่มี lease ใบไหนในเครื่องที่ได้ session จริง

**ผลที่ตามมา:** โค้ด `index.js` v0.1.6 ฝั่งปลั๊กอิน แม้ reload ก็ยังทำงานในโหมด "ไม่มี session" ทุกใบ (เท่ากับพฤติกรรม 0.1.5 เป๊ะ ๆ ซึ่ง `tests/baseline-regression.js` พิสูจน์ไว้แล้ว) การ์ดนี้จึงเป็นการ "วางท่อไว้ก่อน" ที่ปลอดภัย: ไม่มีอะไรเปลี่ยนจนกว่าจะรีสตาร์ท

### จังหวะรีสตาร์ทที่ปลอดภัย (ยังไม่ทำ — รอคำสั่ง)

ต้องครบทั้งสองข้อ **พร้อมกัน**:

1. `curl -s http://127.0.0.1:8787/plugin/studio-lease/status` ⇒ **`count === 0`** (ไม่มีใครถือ Studio อยู่ — รีสตาร์ทกลางคันจะทำให้เจ้าของ lease ที่กำลังขับ Studio เสียคิวและ hook ตอบ fail-open ชั่วคราว)
2. **ไม่มี task ของเอเจนต์คนไหนกำลังรัน** — เช็คจาก `curl -s "http://127.0.0.1:8787/tasks?open=1"` ว่าไม่มีใบสถานะ `doing` ที่มีรันจริงอยู่ / ไม่มีโพรเซสลูกของเดมอนค้าง เพราะการปิดเดมอนคือฆ่าโพรเซสลูกทุกตัว = ตัดงานของคนอื่นกลางคัน

ลำดับที่แนะนำเมื่อ CEO สั่ง: เช็ค (1)+(2) → รีสตาร์ทเดมอน → ยืนยันว่ารันใหม่มี `OFFICE_SESSION` ไม่ว่าง (เช่นให้เอเจนต์สักคนยิง `acquire` แล้วดู `session` ใน `status`) → ค่อย deploy ปลั๊กอิน 0.1.6 (ข้อ 4)

> ⚠️ รีสตาร์ทตอน `count > 0` = lease ของคนอื่นยังอยู่ใน `data/` (ไม่หาย) แต่โพรเซสที่ถือมันตาย ⇒ lease ค้างจนหมด TTL และมีคนถูกบล็อกฟรี ๆ

---

## 4. สถานะ deploy — ปลั๊กอินตัวจริงยัง 0.1.5

| ที่อยู่ | เวอร์ชัน | index.js | sha256 (index.js) |
|---|---|---|---|
| `plugins/studio-lease/` (ตัวที่เดมอนโหลด) | **0.1.5** | 25,891 B · 2026-09-20 23:00 | `9b0b7d2b230c475e3aac49000063fe13729055206fea46a583bdf1ef8ffc5a29` |
| `workspace/projects/Studio Lease/` (ตัวพัฒนา) | **0.1.6** | 28,585 B · 2026-09-21 04:07 | `e99462cd5e3113be7177ead06dff66da4cf832311882b8d55ae4a6b7a0060f30` |

* `cmp plugins/studio-lease/index.js index.js.bak-20260921-m3session` ⇒ **เหมือนกันทุกไบต์** ⇒ ตัวที่ deploy อยู่ = ตัวก่อนแพตช์ M3-session จริง ไม่มีอะไรรั่วไปแล้ว
* `hook/pretooluse.js` ของสองที่ **เหมือนกันทุกไบต์** (ไม่ได้แก้ตามข้อ 1.4) ⇒ ตอน deploy ไม่ต้องแตะ hook และ `workspace/.claude/settings.json` ไม่ต้องเปลี่ยน
* ยัง **ไม่ได้** คัดลอกไฟล์ไป `plugins/` ยัง **ไม่ได้** เรียก `POST /plugins/reload` ตามกฎของการ์ดนี้
* **การ deploy รอคำสั่ง CEO** และควรทำ *หลัง* รีสตาร์ทเดมอน (ก่อนหน้านั้น 0.1.6 จะเห็น `OFFICE_SESSION` ว่างทุกใบ = ไม่ได้ประโยชน์อะไร แต่ก็ไม่เสียหาย เพราะ baseline-regression พิสูจน์ว่าพฤติกรรมเท่าเดิม)

ขั้นตอน deploy เมื่อได้คำสั่ง (3 คำสั่ง): คัดลอก `index.js` + `plugin.json` (+ `panel.html` ถ้าเปลี่ยน) ไป `plugins/studio-lease/` → `curl -s -X POST http://127.0.0.1:8787/plugins/reload -H "x-bagidea-ui: 1"` → ยืนยัน `plugin.json` ฝั่ง deploy เป็น 0.1.6 และ `status` ยังตอบปกติ

---

## 5. สรุปผลเทสทั้งหมดของไมล์สโตนนี้

| ชุด | ผล |
|---|---|
| `daemon/tests/office-session-env.test.js` | **3/3 ผ่าน** |
| `tests/event-scope-proof.js` (M3-session) | **50/50 ผ่าน** — `tests/event-scope-proof-run-m3session.txt` |
| `tests/baseline-regression.js` (0.1.5 vs 0.1.6 บน workspace เดียวกัน) | **ผ่าน** — ไม่มีฟิลด์ไหนเปลี่ยนเมื่อไม่มี session |
| 10 ใบที่ล้มใน suite เต็ม | **ล้มอยู่ก่อนแพตช์แล้วทั้ง 10 ใบ** — `tests/prepatch-failures-run-m3session.txt` |
