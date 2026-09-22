# Proof — M4 (v0.1.7): สองรันของ agent id เดียวกัน แย่ง Studio กันไม่ได้อีกแล้ว

2026-09-21 · oribe-souta · session `s1789994328856` · turn `t4`
ต่อจาก `docs/proof-m3-session.md` §1.4 (ข้อเสนอ M4) และ `docs/proof-m3-live.md` (deploy 0.1.6)
ทำตาม skill `plugin-milestone-extend-` ทั้ง 10 ข้อ

---

## 0. สรุปหนึ่งย่อหน้า

M3-session ปิดช่อง "รันพี่น้องมา **ปลด** lease ของเรา" แต่ยังไม่ปิดช่อง "รันพี่น้องมา **ขยับ Studio** ทับเรา" เพราะ `status()` ตัดสิน `allowed` จาก agent id ล้วน (0.1.6 บรรทัด 405) hook จึงปล่อยผ่านทุกโพรเซสที่ `OFFICE_AGENT` ตรงกับผู้ถือ lease — รวมถึงอีกเซสชันของ oribe-souta เอง
**0.1.7 เพิ่มเงื่อนไขเดียว:** lease จะบล็อกผู้เรียกเมื่อ **ทั้งสองฝั่งบอก session มา และคนละค่ากัน** เท่านั้น · ฝั่งใดฝั่งหนึ่งว่าง = ไม่ออกความเห็น = คำตอบเหมือน 0.1.6 ทุกไบต์

---

## 1. กฎ (ตารางความจริง)

| lease.session | caller session | 0.1.6 | 0.1.7 | เหตุผล |
|---|---|---|---|---|
| `sA` | `sA` | allowed | allowed | รันเดียวกัน |
| `sA` | `sB` | allowed ⚠ | **denied** | คนละรัน — ช่องที่ M4 ปิด |
| `sA` | ว่าง | allowed | allowed | ไม่รู้ว่าใคร ⇒ ไม่ออกความเห็น |
| ว่าง | `sB` | allowed | allowed | lease เก่า/ผู้เรียกไม่ได้บอก ⇒ ไม่ออกความเห็น |
| ว่าง | ว่าง | allowed | allowed | พฤติกรรมเดิม |
| ไม่มี lease | อะไรก็ได้ | allowed | allowed | advisory |
| agent อื่นถือ | อะไรก็ได้ | denied | denied | สัญญา M2 ไม่ขยับ |

ทำไมต้อง "ว่าง = ไม่ออกความเห็น" (ไม่ใช่ "ว่าง = คนละรัน"): `OFFICE_SESSION` มีค่าเฉพาะโพรเซสที่เดมอน (ฉบับแพตช์ M3) spawn — เทอร์มินัลของเจ้าของ, รันที่ CEO เปิดเอง, โพรเซสที่เกิดก่อนรีสตาร์ท 2026-09-21 19:31 ทั้งหมดส่งค่าว่าง ถ้าตีความว่า "คนละรัน" ปลั๊กอินที่เป็นแค่ที่ปรึกษาจะไปบล็อก Studio ของเจ้าของเอง ซึ่งขัดกับ fail-open ที่ CEO สั่งไว้ (`hook/pretooluse.js` บรรทัด 14–19)

---

## 2. โค้ดที่แก้ — เลขบรรทัด (หลังแก้)

### `index.js` (598 บรรทัด, sha256 `d6876f3d…98a67d`) — 4 จุด

| บรรทัด | สิ่งที่เพิ่ม/แก้ |
|---|---|
| 74–81 | `siblingDenyLine()` — ข้อความ deny เวอร์ชัน "อีกรันหนึ่งของคุณเอง" (`denyLine` เดิมจะอ่านว่า "Oribe Souta กำลังถือ" ให้ Oribe Souta อ่าน = เหมือนบล็อกตัวเอง) |
| 153–168 | บล็อกคอมเมนต์เหตุผล M4 + `const siblingRun = (lease, session) => !!session && !!lease.session && lease.session !== session;` (บรรทัด 167–168) |
| 410 | `status()` อ่าน `session` จาก input (รับทั้ง `session` และ `sessionId`) — ว่าง = "ตอบไม่ได้" |
| 425–440 | `const sibling` (428) → `mine`/`blocking` คิด sibling เข้าไปด้วย (429–430), เพิ่ม `body.session` (432), เลือกข้อความ deny ให้ตรงกรณี (439) |

`acquire` / `release` / `renew` / `onEvent` / `scopeMatches` / `sameRun` **ไม่แตะเลย** — M4 อยู่ในเส้นทาง "ใครขยับ Studio ได้" ไม่ใช่ "ใครปลด lease ได้"

### `hook/pretooluse.js` (176 บรรทัด, sha256 `8af54b0a…4fbcd`) — 4 hunk

| บรรทัด | สิ่งที่แก้ |
|---|---|
| 10 | คอมเมนต์สัญญา: เพิ่ม `process.env.OFFICE_SESSION` (อาจว่าง) |
| 115–120 | อ่าน `const session = process.env.OFFICE_SESSION \|\| "";` แล้วส่งต่อให้ `ask()` |
| 123, 127–128 | `ask(agent, short, session)` ยิง `GET /plugin/studio-lease/status?agent=…&session=…` |
| 159–160 | log ของ deny พก `session` + `holderSession` ไปด้วย (ไว้สืบย้อน) |

**fail-open ไม่ถูกแตะ:** `diff` บล็อกคอมเมนต์ CEO เดิม (เก่า 13–18) กับของใหม่ (14–19) = **ว่าง** (เลื่อนลง 1 บรรทัดเพราะเพิ่มบรรทัด 10 เท่านั้น) · ฟังก์ชัน `allow()` / `deny()` / ทุก path ของ fail-open (hard-timeout, stdin-error, bad-payload, http-*, bad-json, not-ok, req-error, req-timeout, uncaught) ไม่มีบรรทัดไหนเปลี่ยน — ดู `diff` เต็ม 4 hunk ข้างบน

### `plugin.json` → `0.1.7` + อัปเดตคำอธิบายคำสั่ง `status` ให้บอกเรื่อง `session=`

### ไฟล์ที่ **ไม่** แก้
`workspace/.claude/settings.json` (path เดิมทุกไบต์ ⇒ ไม่ต้องเดินสายใหม่) · `daemon/` ทุกไฟล์ · `plugins/studio-lease/data/` · `panel.html`

---

## 3. เทส

### ของใหม่: `tests/m4-session-gate.js` (290 บรรทัด) — **20/20 ผ่าน**

สองชั้น ไม่มี stub ของสิ่งที่กำลังทดสอบ:
* **ROUTE** — บูต `tests/baseline-m4-index.js` (สำเนา byte-for-byte ของ index.js ที่ **deploy เป็น 0.1.6**, sha256 `e99462cd…060f30` ตรงกับ `plugins/studio-lease/index.js.bak-20260921-pre017`) คู่กับ index.js ปัจจุบัน บน dataDir ชั่วคราวคนละอัน แล้วถามคำถามเดียวกัน
* **HOOK** — spawn `hook/pretooluse.js` ตัวจริงด้วย `OFFICE_AGENT`/`OFFICE_SESSION` จริง ยิงใส่ปลั๊กอินบนพอร์ตชั่วคราว ⇒ "hook ส่ง session จริงไหม" พิสูจน์ด้วย deny ที่ได้กลับมา ไม่ใช่ด้วยการอ่านไฟล์

| ชั้น | กรณี | ผล |
|---|---|---|
| ROUTE | same session | เหมือน 0.1.6 (allowed, holds 1) |
| ROUTE | **CHANGED** other session | 0.1.6 `allowed:true` → 0.1.7 `allowed:false`, `holds:0`, blockedBy = sibling |
| ROUTE | caller session ว่าง | เหมือน 0.1.6 |
| ROUTE | lease session ว่าง | เหมือน 0.1.6 |
| ROUTE | ว่างทั้งคู่ | เหมือน 0.1.6 |
| ROUTE | ไม่มี lease | เหมือน 0.1.6 |
| ROUTE | agent อื่นถือ (ส่ง session / ไม่ส่ง) | เหมือน 0.1.6 ทั้งสองแบบ |
| ROUTE | **CHANGED** sibling ไม่ถูกนับใน `holds[]` | `["s1","s2"]` → `["s2"]` |
| ROUTE | `status` ที่ไม่ส่ง `agent=` (panel) | ไม่มีคำตัดสินทั้งสองเวอร์ชัน |
| HOOK | ไม่มี lease | allow (exit 0, stdout ว่าง) |
| HOOK | sibling ถืออยู่ | **deny** + ข้อความบอกว่าเป็นอีกรัน |
| HOOK | session เดียวกับผู้ถือ | allow |
| HOOK | `OFFICE_SESSION=""` | allow |
| HOOK | ไม่มี `OFFICE_SESSION` เลย | allow |
| HOOK | agent อื่น | deny ด้วยถ้อยคำเดิมของ M2 |

ข้อความที่ hook คืนจริงในเคส sibling:

```
Access denied: another run of Oribe Souta (session s-other-1789900000000) is currently
holding Studio harness for sibling run. It will be available in 2 minutes.
(120s left · lease l_3e71911c737c · tool execute_luau)
```

### เทสเดิมทั้งชุด (ต้องไม่พัง)

| เทส | ผล |
|---|---|
| `tests/baseline-regression.js` (baseline = v0.1.5) | **18/18** — all 18 scenarios agree (14 identical, 4 deliberately changed) |
| `tests/event-scope-proof.js` | **50/50** |
| `tests/hook-proof.js` (hook ในโปรเจกต์ ก่อน deploy) | **8/8** |
| `tests/hook-proof.js` (hook ที่ deploy แล้ว) | **8/8** |
| `tests/m4-session-gate.js` (hook ที่ deploy แล้ว) | **20/20** |

log รวมหลัง deploy: `tests/m4-run-postdeploy.txt` (102 บรรทัด) · log ก่อน deploy: `tests/m4-session-gate-run.txt`

---

## 4. Deploy 0.1.7

```
สำรอง (byte-for-byte, mtime เดิม):
  plugins/studio-lease/index.js.bak-20260921-pre017            28 585 B  (= v0.1.6)
  plugins/studio-lease/plugin.json.bak-20260921-pre017          2 114 B
  plugins/studio-lease/hook/pretooluse.js.bak-20260921-pre017   6 783 B
คัดลอก index.js + plugin.json + hook/pretooluse.js จากโปรเจกต์ → plugins/studio-lease/
ไม่แตะ data/ · ไม่คัดลอก tests/ docs/ README.md
POST /plugins/reload → {"ok":true,"loaded":7}
```

อ่านไฟล์ที่ติดตั้งกลับมาตรวจ (ข้อ 10 ของ skill) — sha256 ตรงกับต้นทางทั้งสามไฟล์:

```
d6876f3d8fc660ff826a6ad020bdcfdab1fe7718ad6b4bf8789a30aaca98a67d  index.js
8af54b0af0a0037ce66c5a6239c989a6b24f545989dc61817f8cfccce3a4fbcd  hook/pretooluse.js
f6567dbadc86dc678da10882ffb131e403d9eef5d74b0399395b2a56eff8d7ad  plugin.json
```

```
GET /plugins → {"id":"studio-lease","version":"0.1.7","name":"🔑 Studio Lease"}
daemon.log   → [plugin] loaded studio-lease v0.1.7     (ไม่มี load failure)
```

**Hook Integrity Watchdog** (`{"cmd":"check"}` ส่งจากไฟล์):

```json
{"ok":true,"reason":"ok","total":2,"present":2,"missing":[],"missingFiles":[],
 "reordered":null,"mismatch":[],
 "labels":["perm.js","studio-lease pretooluse"],
 "files":[{"label":"perm.js","exists":true},
          {"label":"studio-lease pretooluse",
           "file":"…/plugins/studio-lease/hook/pretooluse.js","exists":true}]}
```

`settings.json` ไม่ต้องแก้ เพราะ path ของ hook เท่าเดิม (เปลี่ยนแค่เนื้อในไฟล์)

---

## 5. พิสูจน์บนเดมอนจริง (ไม่ใช่ harness)

จำลอง "อีกรันของ oribe-souta" ด้วย lease บน studio ปลอม `m4-live-proof` ttl 60 s แล้วถามด้วย `OFFICE_SESSION` จริงของเทิร์นนี้ · ปล่อยคืนทันทีในคำสั่งชุดเดียวกัน (หน้าต่างรวม ~3 วินาที)

```
1) acquire  session=s-sibling-live-proof
   {"ok":true,"leaseId":"l_e0600b2d7c69","session":"s-sibling-live-proof",
    "owner":"oribe-souta/turn t-sib · session s-sibling-live-proof",
    "studioId":"m4-live-proof","ttlSec":60}

2) GET /status?agent=oribe-souta&session=s1789994328856      ← session จริงของผม
   {"agent":"oribe-souta","session":"s1789994328856","allowed":false,"holds":0,
    "blockedBy":{"session":"s-sibling-live-proof","studioId":"m4-live-proof"},
    "message":"Access denied: another run of Oribe Souta (session s-sibling-live-proof)
               is currently holding Studio m4-live-proof for m4-live-proof.
               It will be available in 59 seconds."}

3) GET /status?agent=oribe-souta                              ← ไม่ส่ง session
   {"session":"","allowed":true,"holds":1,"message":"✅ Oribe Souta holds m4-live-proof"}

4) release  → {"ok":true,"count":1,"released":["l_e0600b2d7c69@m4-live-proof"]}
5) status   → {"count":0,"leases":[]}
```

บรรทัดที่ 2 กับ 3 คือหัวใจของ M4: **คำขอเดียวกัน ต่างกันแค่มี `session=` หรือไม่มี** — มี = ถูกบล็อก, ไม่มี = พฤติกรรมเดิมเป๊ะ

---

## 6. ผลที่ตามมา (สิ่งที่เอเจนต์ต้องรู้)

* เวลาจับ Studio ให้ `acquire … session=$OFFICE_SESSION` เสมอ (plugin.json ข้อ `acquire` เขียนไว้แล้ว) — ถ้า lease ไม่มี session ทั้ง M3 (กันปลด) และ M4 (กันแย่ง) จะไม่ทำงานให้
* hook ส่ง `session` ให้เองอัตโนมัติ ไม่ต้องทำอะไรเพิ่ม
* รันที่ไม่มี `OFFICE_SESSION` (เจ้าของเปิด Studio เอง / เทอร์มินัลของ CEO) ยังทำงานได้เหมือนเดิมทุกอย่าง — ไม่มีทางถูก deny ด้วยกฎนี้
* ย้อนกลับ: คัดลอก `*.bak-20260921-pre017` ทับ 3 ไฟล์ แล้ว `POST /plugins/reload` (settings.json ไม่ต้องแตะ)

## 7. ยังไม่ได้ทำ (รอ CEO)

* **ไม่ commit / ไม่ push** ตามคำสั่ง — ไฟล์ทั้งหมดยังค้างใน working tree
* ไม่รีสตาร์ทเดมอน (ไม่จำเป็น — `/plugins/reload` พอ) · ไม่แตะ HotelSuite / Roblox Studio
