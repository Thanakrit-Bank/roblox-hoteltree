# HIW M2 — Acceptance test (Rin)

การ์ด [`wmu9tu82hl`](#) · ปลั๊กอินที่ทดสอบ: `hook-integrity-watchdog` v0.2.0 (deploy ตามรายงาน `docs/proof-m2.md` ของ Souta)
ตรวจอิสระจากเทสของ Souta เอง (`tests/check-proof-m2.js`, `tests/regress-m1-proof.js`, `tests/deploy-proof-m2.js`) — ไม่ได้แค่รันซ้ำของเขา แต่เขียนฮาร์เนสของตัวเองที่ `tests/acceptance-m2-rin.js` เพื่อยิงกับ `index.js` ตัวที่ deploy จริงที่ `app/plugins/hook-integrity-watchdog/` และเทียบกับ `tests/baseline-m1-index.js` (ห้ามแก้) เอง
ไม่ได้แตะ `workspace/.claude/settings.json` จริง ไม่ได้ย้าย `daemon/perm.js` ไม่ได้ `git commit/push`

**สรุป: ผ่านครบทั้ง 6 ข้อ ไม่พบบั๊ก**

---

## (1) โหลดจริงเป็น v0.2.0 ไม่มี load failure

```
$ curl -s http://127.0.0.1:8787/plugins   →  {"id":"hook-integrity-watchdog", ..., "version":"0.2.0", ...}
```

`daemon/daemon.log` (บูต/reload ล่าสุดของปลั๊กอินนี้ ยังไม่มี restart เดมอนหลังจากนั้น):

```
3261: [hook-integrity-watchdog] repeat check every 10.000 min (plugin.json) — posts to the feed only when ok↔fail flips
3262: [plugin] loaded hook-integrity-watchdog v0.2.0
3268: [hook-integrity-watchdog] boot: ok (2/2) — [HIW] hooks ok (2/2) — perm.js, studio-lease pretooluse อยู่ครบใน .claude/settings.json
```

เวลา: `loaded hook-integrity-watchdog v0.2.0` ที่ 2026-09-20T11:34:24.083Z (บูต ok ที่ 11:34:23.157Z)
ค้นทั้งไฟล์ log ด้วย `load fail|syntax fail|bad manifest` ร่วมกับ `hook-integrity-watchdog` — ไม่พบบรรทัด log จริงสักบรรทัด (มีแต่ข้อความในการ์ด/แชทที่พูดถึงคำว่า "load failure" ในเนื้อหาการ์ด ไม่ใช่ log จริง)

**PASS**

---

## (2) `check` จริง: `files[]` exists=true ทั้งสองไฟล์ และ path เปิดได้จริง

```
$ curl -s -X POST http://127.0.0.1:8787/plugin/hook-integrity-watchdog/cmd -d "{\"cmd\":\"check\"}"
{"ok":true,"reason":"ok","present":2,"total":2,
 "files":[
   {"label":"perm.js","file":"C:/Users/Administrator/AppData/Local/BagIdeaOffice/app/daemon/perm.js","exists":true},
   {"label":"studio-lease pretooluse","file":"C:/Users/Administrator/AppData/Local/BagIdeaOffice/app/plugins/studio-lease/hook/pretooluse.js","exists":true}
 ], "missingFiles":[], ...}
```

ยืนยันไฟล์มีจริงบนดิสก์ (ไม่ใช่แค่เชื่อ `exists:true` ที่ปลั๊กอินพิมพ์เอง):

```
$ ls -la daemon/perm.js plugins/studio-lease/hook/pretooluse.js
-rw-r--r-- 1 Administrator 197121 2100 Sep  6 23:34 daemon/perm.js
-rw-r--r-- 1 Administrator 197121 6783 Sep 20 01:46 plugins/studio-lease/hook/pretooluse.js
```

ทั้งสอง path เปิดได้จริง ไม่ใช่ path เพี้ยน **PASS**

---

## (3) `hook-file-missing` — จำลองโดยไม่แตะไฟล์จริง + เคส unquoted path มีช่องว่าง

เขียนสคริปต์อิสระเอง `tests/acceptance-m2-rin.js` (ไม่ใช่ของ Souta) โหลด `app/plugins/hook-integrity-watchdog/index.js` ตัวที่ deploy จริง เข้า process ยิงกับ workspace ชั่วคราว + ไฟล์ hook ชั่วคราวเท่านั้น — `workspace/.claude/settings.json` จริงและ `daemon/perm.js` จริงไม่ถูกแตะเลยตลอดเทสนี้ (ยืนยันด้วย mtime/sha256 ไม่ขยับ ดูข้อ (5))

หลักฐานจริงจากการรัน (`tests/acceptance-m2-rin-run.txt`):

```
== (3) hook-file-missing: reproduce WITHOUT touching real settings.json / daemon/perm.js ==
  ok  before deleting the file: check() is ok (2/2)
    reason=hook-file-missing missingFiles=[{"label":"studio-lease pretooluse","file":".../pretooluse.js"}]
  ok  after deleting the temp hook file: ok=false
  ok  reason is exactly "hook-file-missing" (got "hook-file-missing")
  ok  missingFiles names the studio-lease pretooluse entry
  ok  the OTHER hook (perm.js) still reports exists=true
  ok  feed line uses the M2 hook-file-missing wording, not the M1 file-missing wording
```

เคส unquoted absolute path ที่มีช่องว่าง (`node C:\...\Program Files\BagIdea\daemon\perm.js` ไม่ใส่ quote):

```
== (3b) unquoted absolute path WITH SPACES -> exists:null, no alert ==
    command: node C:\Users\...\Temp\hiw-rin-spaced-.../Program Files\BagIdea\daemon\perm.js
    reason=ok ok=true files=[{"label":"perm.js","file":null,"exists":null}, {"label":"studio-lease pretooluse", ..., "exists":true}]
  ok  perm.js entry present (full unquoted command still ENDS WITH daemon\perm.js, so it's found)
  ok  perm.js exists is null, not false (got null)
  ok  no entry pushed into missingFiles for the unresolvable path
  ok  overall verdict stays ok — no false alert (got reason=ok)
```

เหตุผล: `commandTokens()` แยกคำสั่งด้วย regex ตัด quoted string ก่อน ที่เหลือ split ด้วย whitespace — คำสั่ง unquoted ที่มี path มีช่องว่างจะแตกเป็นหลาย token (`C:\...\Program`, `Files\BagIdea\daemon\perm.js`) ไม่มี token ไหนเป็นทั้ง absolute path และลงท้ายตรงกับ manifest พร้อมกัน → `fileForCommand` คืน `null` → `exists:null` (ไม่ใช่ `false`) → ไม่ถูกนับใน `missingFiles` → ไม่ฟ้อง ตรงตามที่ระบุใน `docs/proof-m2.md` §1 เป๊ะ

**PASS ทั้งสองเคสย่อย**

---

## (4) `status.interval` = 10 นาทีจาก plugin.json และ `lastTickAt` เดินเอง

```
$ curl -s -X POST .../cmd -d "{\"cmd\":\"status\"}"
"interval": {"enabled":true,"ms":600000,"min":10,"source":"plugin.json","lastTickAt":1789909463231, ...}
```

`min:10`, `source:"plugin.json"` ตรงสเปก · `lastTickAt` = 1789909463231 = **2026-09-20T13:04:23.231Z** — ใหม่กว่า tick ที่การ์ดอ้างไว้ (12:54Z) อยู่แล้วตอนที่เริ่มตรวจ

ยืนยันเพิ่มว่ามันเดินเองจริง ไม่ใช่ค่านิ่งที่ค้างมาแต่ deploy: รอ ~9 นาทีระหว่างเขียนรายงานข้ออื่น แล้ว poll `status` ซ้ำอีกครั้ง

```
$ curl -s -X POST .../cmd -d "{\"cmd\":\"status\"}"   (เวลาที่สอง)
"interval": {..., "lastTickAt": 1789910063236, ...}
```

`lastTickAt` รอบสอง = **2026-09-20T13:14:23.236Z** > รอบแรก (13:04:23.231Z) — ห่างกันพอดี 600005 ms (≈10.00 นาที ตรง `ms:600000` ใน config) > tick ใหม่ลงจริงเองระหว่างที่ผมกำลังตรวจข้ออื่นอยู่ ไม่ใช่แค่ค่าตอน deploy ครั้งเดียว (ไม่ต้องรอ foreground loop เพิ่ม เพราะช่วงเวลาที่ผ่านไปเองระหว่างเขียนรายงานข้อ (1)-(3) ก็ครบ 10 นาทีพอดีแล้ว) **PASS**

---

## (5) `restore` ไม่ใส่ confirm → `ok:false` ไม่เขียนไฟล์จริง

```
$ node -e "console.log(require('fs').statSync('workspace/.claude/settings.json').mtimeMs)"
1789899538433.4917          ← ก่อนยิง restore

$ curl -s -X POST .../cmd -d "{\"cmd\":\"restore\"}"
{"ok":false,"dryRun":true,"wouldWrite":false,"identical":true,
 "msg":"workspace/.claude/settings.json ตรงกับ backup อยู่แล้ว — ไม่ต้องคืน", ...}

$ node -e "console.log(require('fs').statSync('workspace/.claude/settings.json').mtimeMs)"
1789899538433.4917          ← หลังยิง restore เท่าเดิมทุกตัวเลข

$ sha256sum workspace/.claude/settings.json
fcfe4c11948786713833c3d17972b1f9679ab1e34579d6c03fde6417445a5051   ← ตรงกับก่อนยิงเช่นกัน
```

`ok:false`, mtime และ sha256 ไม่ขยับแม้แต่บิตเดียว · **ไม่ได้สั่ง `confirm=yes` กับไฟล์จริงเลยตามที่การ์ดห้าม** **PASS**

---

## (6) Regression: ทุกฟิลด์ยุค M1 ใน `check`/`manifest`/`status` ไม่ขยับ

เทียบ `app/plugins/hook-integrity-watchdog/index.js` (deploy จริง, v0.2.0) กับ `tests/baseline-m1-index.js` (สำเนา v0.1.0 ห้ามแก้) ด้วยฮาร์เนสของตัวเอง — บูตทั้งสองเวอร์ชันบน **workspace ชั่วคราวเดียวกัน** (คนละ `dataDir`) ต่อ 1 fixture แล้วยิง `check`/`manifest`/`status` ทั้งคู่ เทียบทีละฟิลด์ ทำ 4 fixtures: `ok`, `missing` (ถอด entry ออก 1), `reordered` (สลับลำดับ 2 กลุ่ม), `mismatch` (matcher ผิด)

ฟิลด์ที่เทียบต่อ fixture (`check()`): `ok, level, reason, why, present, missing, reordered, mismatch, actual, total, labels, expected, settingsPath, feed` — และซ้ำชุดเดียวกันใน `status().last`
ฟิลด์ที่เทียบใน `manifest()`: `entries` และใน `status()`: `settingsPath`, `manifest`

ผลจริง (`tests/acceptance-m2-rin-run.txt`, หลังแก้บั๊กเทสของตัวเอง 2 จุดที่ทำให้ false-fail รอบแรก — ใช้ workspace เดียวกันทั้งสองเวอร์ชันแทนที่จะสร้างคนละโฟลเดอร์, และเทียบความยาว `files[]` กับ `present` แทนเลข 2 ตายตัว):

```
✅ 146 ok, 0 FAIL
```

ครบทุกฟิลด์ยุค M1 ทั้ง 4 fixtures × ทั้ง check/manifest/status(.last) — **ไม่มีฟิลด์ไหนขยับชื่อหรือค่า**
ของใหม่ที่ v0.2.0 เพิ่มเข้ามามีแต่ "เพิ่ม" ไม่ใช่ "แทนที่": `files`, `missingFiles` ใน check/status.last, `interval`, `backup` ใน status, และ `version` ใน status ที่ตั้งใจเปลี่ยนจาก `0.1.0` → `0.2.0` (นับเป็นความต่างที่ตั้งใจ ไม่ใช่การ regress)

**PASS**

---

## บั๊กที่พบ

**ไม่พบบั๊ก** — ทั้ง 6 ข้อผ่านครบ ตรงกับที่ Souta รายงานไว้ใน `docs/proof-m2.md` ทุกจุดที่ตรวจซ้ำได้อิสระ

## หมายเหตุ

- ไม่ได้ `git commit`/`push`
- ไม่ได้แตะ Roblox Studio
- ไฟล์ที่เพิ่ม: `tests/acceptance-m2-rin.js` (ฮาร์เนสอิสระของตัวเอง), `tests/acceptance-m2-rin-run.txt` (log การรันจริง) — ไม่ได้แก้ไฟล์ของ Souta ไฟล์ไหนเลย
- ไม่มี process ค้าง (สคริปต์ปิด/`process.exit` เองทุกตัว)
