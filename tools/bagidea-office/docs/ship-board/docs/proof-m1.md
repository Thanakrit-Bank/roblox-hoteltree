# 🚢 Ship Board — proof M1

**วันที่:** 2026-09-20 · **ผู้ทำ:** oribe-souta · **การ์ด:** `wmu9xi02zq`
**เวอร์ชัน:** `ship-board` v0.1.0 — โหลดอยู่ในออฟฟิศจริงแล้ว
**ยังไม่ commit ไม่ push** (ตามคำสั่ง — เป็นสิทธิ์ของนาย)

---

## 1. กระดานนี้ตอบคำถามเดียว

> "มีอะไรที่ทำเสร็จแล้ว แต่ยังไม่ได้ส่งออกจริง"

ของค้างในออฟฟิศนี้มีสองชนิด และไม่เคยมีใครเห็นพร้อมกันในหน้าจอเดียว:

| ฝั่ง | แหล่งข้อมูล | นับว่า "ค้าง" เมื่อ |
|---|---|---|
| **git** | `git` ของ repo ออฟฟิศเอง (root = `app/`) อ่านสดทุกครั้งที่ถาม | มีไฟล์ modified/untracked หรือมี commit ที่ `ahead` origin |
| **Roblox** | สมุด `data/ledger.json` ที่ agent จดเอง | มี `saved` ของ place นั้นเกิดขึ้น **หลัง** `published` ล่าสุด |

ฝั่ง Roblox ใช้ ledger เพราะออฟฟิศ**ไม่มี Open Cloud key** — ถาม Roblox ตรงๆ ว่า place
ถูก publish เมื่อไหร่ไม่ได้ ปลั๊กอินจึงไม่เดา แต่บอกตรงๆ ในทุกคำตอบว่าตัวเลขนี้เชื่อได้
เท่าที่ agent จดเข้ามา (ฟิลด์ `roblox.source`)

![panel](img/panel.png)

`C:\Users\Administrator\AppData\Local\BagIdeaOffice\app\workspace\projects\Ship Board\docs\img\panel.png`

---

## 2. ข้อผูกมัด: อ่านอย่างเดียว

ปลั๊กอินนี้**ไม่รัน** `git commit` / `git push` / `git fetch` / publish ใดๆ
ไฟล์เดียวที่มันเขียนคือ `data/ledger.json` ของตัวเอง

บังคับด้วย allowlist ใน `index.js` — `gitRun()` โยน error ก่อนถึง `execFileSync` ถ้า
subcommand ไม่อยู่ในรายการอ่าน และ subcommand ที่อนุญาตก็ยังถูกจำกัด flag อีกชั้น
(`remote` ได้เฉพาะ list/-v, `config` ได้เฉพาะ `--get`) เพื่อกันการแอบเขียนผ่าน
`remote add` / `config --unset`:

```js
const GIT_READONLY = {
  "rev-parse": () => true, "log": () => true, "status": () => true, "rev-list": () => true,
  "remote": (rest) => rest.every((a) => a === "-v" || a === "show" || a === "--verbose"),
  "config": (rest) => rest[0] === "--get",
};
```

เทส `1)` ยิง 24 subcommand ที่เขียนได้ (commit/push/fetch/pull/reset/clean/…) — ถูกปฏิเสธทุกตัว

**ผลข้างเคียงที่ยอมรับและบอกไว้:** เพราะไม่ `fetch` เอง ตัวเลข ahead/behind จึงเทียบกับ
`origin/*` เท่าที่เครื่องนี้ fetch ไว้ล่าสุด — ปลั๊กอินพูดเรื่องนี้เองในฟิลด์ `compareNote`

---

## 3. คำสั่ง

```bash
curl -s -X POST http://127.0.0.1:8787/plugin/ship-board/cmd \
  -H "content-type: application/json" -d '{"cmd":"status"}'
```

| cmd | args | ทำอะไร |
|---|---|---|
| `status` | – | สองฝั่งในคำตอบเดียว + บรรทัดสรุป 1 บรรทัด (`line`) |
| `git` | `[files=N]` | ฝั่ง git แบบละเอียด: ไฟล์ค้างทุกไฟล์ + mtime, commit ล่าสุด, remote/upstream, ahead/behind |
| `saved` | `place=<id> by=<agent> note=<text> [at=<YYYY-MM-DD HH:MM:SS>]` | จดว่าเซฟใน Studio แล้ว → ตัวนับค้าง +1 |
| `published` | `place=<id> by=<agent> note=<text> [at=…]` | จดว่า publish จริงแล้ว → ตัวนับค้างกลับเป็น 0 |
| `history` | `[place=<id>] [kind=saved\|published] [limit=N]` | สมุด ledger ใหม่สุดก่อน |

> `note` ภาษาไทยห้ามส่ง inline บน Windows (codepage ทำให้กลายเป็น `?`) — เขียน body เป็นไฟล์ UTF-8
> แล้ว `curl --data-binary @body.json` ตัวอย่างจริงอยู่ที่ `docs/evidence/body-saved.json`

พาเนลมีฟอร์ม place/by/note + ปุ่ม `＋ saved` / `🚀 published` ซึ่งยิงผ่าน `/cmd` เส้นเดียวกับ agent

---

## 4. หลักฐานจากออฟฟิศที่รันอยู่จริง

### 4.1 deploy + reload

```
$ cp plugin/{index.js,panel.html,plugin.json} → app/plugins/ship-board/   (seed/ ตามไปด้วย, data/ ไม่แตะ)
$ node --check app/plugins/ship-board/index.js
DEPLOYED SYNTAX OK

$ curl -s -X POST http://127.0.0.1:8787/plugins/reload -H "x-bagidea-ui: 1"
{"ok":true,"loaded":7}   HTTP 200
```

### 4.2 `GET /plugins` — เวอร์ชันตรง

```json
{ "id": "ship-board", "name": "🚢 Ship Board", "version": "0.1.0", "panel": true,
  "cmds": ["status", "git", "saved", "published", "history"] }
```

### 4.3 daemon.log — ไม่มี load failure

```
[ship-board] สร้าง ledger ใหม่จาก seed: 1 รายการ
[plugin] loaded ship-board v0.1.0
[ship-board] boot: [Ship] ยังไม่ได้ส่งออกจริง — git main: 16 ไฟล์ค้าง (M 8 / ?? 8) เก่าสุด 13 วัน 20 ชม. · Roblox place 136109169657302 เซฟแล้วยังไม่ publish 1 ครั้ง ค้างมา 1 ชม. 22 นาที
```

บรรทัด `[plugin] ` ทั้งไฟล์ (67 บรรทัด) เป็น `loaded …` ทุกบรรทัด — **ไม่มี `load fail` / `syntax fail` เลย**
(ข้อความ "load fail" ที่ grep เจอ 20 ครั้งอยู่ในเนื้อ feed/notify ของงานอื่น ไม่ใช่บรรทัดของ plugin loader)

### 4.4 feed ตอน boot — หนึ่งบรรทัด และพูดเฉพาะตอนมีของค้าง

```
[oep] → {"type":"chat.message","agent":"main","text":"[Ship] ยังไม่ได้ส่งออกจริง — git main: 16 ไฟล์ค้าง (M 8 / ?? 8) เก่าสุด 13 วัน 20 ชม. · Roblox place 136109169657302 เซฟแล้วยังไม่ publish 1 ครั้ง ค้างมา 1 ชม. 22 นาที"}
```

เงื่อนไขเดียวกับ HIW: คิดตอน factory ถูกเรียก (ทุก boot + ทุก `/plugins/reload`) แล้วประกาศใน tick
ถัดไป · ถ้าไม่มีของค้างทั้งสองฝั่ง จะ `broadcast` อย่างเดียว **ไม่ขึ้น feed** (เทส `6)`)

### 4.5 `status` — ทั้งสองฝั่งค้างจริง

```
line: [Ship] ยังไม่ได้ส่งออกจริง — git main: 16 ไฟล์ค้าง (M 8 / ?? 8) เก่าสุด 13 วัน 20 ชม.
      · Roblox place 136109169657302 เซฟแล้วยังไม่ publish 1 ครั้ง ค้างมา 1 ชม. 25 นาที
pending: true | version 0.1.0

--- GIT ---
repo      C:\Users\Administrator\AppData\Local\BagIdeaOffice\app
branch    main -> origin/main | ahead 0 behind 5
head      cdfc23c release: v1.6.1 — 🧾 a run that dies says so | 2026-09-12 05:32:31 (bagidea)
dirty     {"modified":8,"untracked":8,"total":16}
oldest    daemon/mcp_oribe-souta.json.bak-20260907-012202 · 2026-09-07 01:22:03 (13 วัน 20 ชม.)
remote    origin https://github.com/bagidea/bagidea-office.git
compare   เทียบกับ origin ที่ fetch ไว้ล่าสุด — ปลั๊กอินไม่ fetch เอง
```

ไฟล์ค้างครบ 16 รายการจาก `cmd=git files=500` (เรียงเก่า→ใหม่) — **`daemon/*.js` modified เห็นชัด**:

```
?? daemon/mcp_oribe-souta.json.bak-20260907-012202 | 2026-09-07 01:22:03
 M daemon/tests/proxy.test.js                      | 2026-09-10 00:12:15
 M daemon/proxy.js                                 | 2026-09-10 00:17:22
?? .codex/                                  (dir)  | 2026-09-16 00:14:07
 M .claude/settings.json                           | 2026-09-17 21:55:28
?? package-lock.json                               | 2026-09-18 20:25:32
 M package.json                                    | 2026-09-18 20:25:32
?? node_modules/                            (dir)  | 2026-09-18 20:25:32
?? daemon/server.js.bak-20260919-i18n              | 2026-09-19 23:01:27
?? daemon/tests/i18n-governor.test.js              | 2026-09-19 23:17:10
 M daemon/server.js                                | 2026-09-19 23:17:44
?? daemon/wire-hooks-runtime.js.bak-20260920       | 2026-09-20 03:07:03
 M daemon/wire-hooks-runtime.js                    | 2026-09-20 03:07:44
 M daemon/tests/wire-hooks.test.js                 | 2026-09-20 03:08:39
?? daemon/daemon.log.pre-restart-20260920          | 2026-09-20 03:14:25
 M workspace/.claude/settings.json                 | 2026-09-20 17:18:58
```

```
--- ROBLOX ---  (pending 1 รายการ)
place 136109169657302 · pending 1 · saves 1 · publishes 0
  lastSave     2026-09-20 20:33:20 · oribe-souta · "celebrity option B + GuestAppearance chunk 4"
  lastPublish  null  ← ยังไม่เคย publish
  pendingSince 2026-09-20 20:33:20
source: ledger (ไม่มี Open Cloud key — ตัวเลขนี้เชื่อได้เท่าที่ agent จดเข้ามา)
```

JSON เต็มของทั้งสามคำสั่ง: `docs/evidence/status.json`, `docs/evidence/git.json`, `docs/evidence/state.json`

### 4.6 `saved` / `published` / `history` ยิงสดผ่าน HTTP

```
saved     → จดแล้ว: place 999000111222 เซฟโดย oribe-souta — ตอนนี้ค้าง 1 ครั้งที่ยังไม่ publish
            note ไทยรอด UTF-8: "เดโมสด: เซฟรอบทดสอบ (จะลบทิ้งหลังพิสูจน์)"
            pendingSaves ทั้งออฟฟิศ: 2
published → จดแล้ว: place 999000111222 publish โดย oribe-souta — ตัวนับค้างกลับเป็น 0
            pendingSaves ทั้งออฟฟิศ: 1   ← place อื่นไม่ขยับ
history   → 2026-09-20 21:58:22 published 999000111222 oribe-souta | เดโมสด: publish รอบทดสอบ
            2026-09-20 21:58:21 saved     999000111222 oribe-souta | เดโมสด: เซฟรอบทดสอบ …
            2026-09-20 20:33:20 saved     136109169657302 oribe-souta | celebrity option B + GuestAppearance chunk 4
```

**place `999000111222` เป็นของปลอมสำหรับเดโมสดเท่านั้น** — ก่อนยิงผมสำรอง
`data/ledger.json` ไว้ (`docs/evidence/ledger.before.json`) แล้ว**คืนค่ากลับหลังพิสูจน์เสร็จ**
สมุดจริงตอนนี้จึงมีรายการเดียวคือ seed ของจริง และ `status` หลังคืนค่ายืนยัน:

```
roblox pending places 1 · pendingSaves 1 · entries 1      (docs/evidence/status-final.json)
```

### 4.7 seed ที่ลงจริง

`plugin/seed/ledger.seed.json` ติดมากับปลั๊กอิน · `index.js` จะสร้าง `data/ledger.json`
จาก seed **เฉพาะตอนที่ยังไม่มีไฟล์** — การ copy ทับปลั๊กอินภายหลังไม่แตะ `data/` จึงไม่มีทาง
ทับสมุดที่ใช้งานจริง (daemon.log บรรทัด `สร้าง ledger ใหม่จาก seed: 1 รายการ` คือการ seed ครั้งเดียวนั้น)

```json
{ "kind": "saved", "place": "136109169657302", "by": "oribe-souta",
  "note": "celebrity option B + GuestAppearance chunk 4",
  "at": 1789911200000, "atText": "2026-09-20 20:33:20", "source": "seed" }
```

---

## 5. เทส — รันซ้ำได้ตลอด

```bash
cd "workspace/projects/Ship Board"
node tests/ship-board-proof.js          # เทสกับไฟล์ที่ deploy แล้ว (app/plugins/ship-board)
node tests/ship-board-proof.js --src    # เทสกับต้นฉบับในโปรเจกต์ (plugin/)
```

ผลล่าสุด (`docs/evidence/test-deployed.txt`, exit 0):

```
✅ ผ่าน 37 · ตก 0
```

ครอบคลุม 7 หมวด:

1. **git allowlist** — อนุญาตเฉพาะคำสั่งอ่าน · ปฏิเสธ 24 subcommand ที่เขียนได้ · ปฏิเสธ `remote add` / `config --unset` · สแกนโค้ดว่าไม่มี `exec(` / `spawnSync` / `git commit`
2. **parseArgs** — `note` เป็นข้อความอิสระ (ไทย เว้นวรรค มี `=` ข้างใน) · `at=` ที่มีช่องว่าง · `place` ต้องเป็นตัวเลข
3. **การคำนวณของค้าง** — ไม่เคย publish / publish แล้วศูนย์ / save หลัง publish นับใหม่ / ใส่ย้อนลำดับ / หลาย place แยกตัวนับ / สมุดว่าง
4. **feed บรรทัดเดียว** — สะอาด · ค้างฝั่ง git · ค้างฝั่ง Roblox · ค้างทั้งคู่ (ยืนยันว่าเป็น 1 บรรทัดจริง)
5. **ปลั๊กอินจริงบนดิสก์** — seed, `status`, `git` (เทียบกับ `git status --porcelain` ที่เทสรันเอง), mtime/oldest, ahead/behind (เทียบกับ `git rev-list` ที่เทสรันเอง), saved/published/history, args ผิดไม่เขียนสมุด, ไม่มีไฟล์ `.tmp` ค้าง
6. **boot** — มีของค้าง → feed 1 บรรทัดขึ้นต้น `[Ship]` + broadcast · สมุดว่าง → ไม่พูดเรื่อง Roblox
7. **deploy** — sha256 ของ `index.js` / `panel.html` / `plugin.json` / `seed/` ในโปรเจกต์ = ที่ deploy แล้ว และสมุดจริงในออฟฟิศไม่มีรายการจากเทสหลุดเข้าไป

เทสทั้งหมดใช้ `dataDir` ชั่วคราวใน `os.tmpdir()` จึงไม่เคยแตะ `data/ledger.json` ของออฟฟิศ
ส่วนฝั่ง git มันอ่าน repo จริงแบบ read-only (`status` / `log` / `rev-parse`) ซึ่งไม่เปลี่ยนอะไรใน repo

### บั๊กที่เทสจับได้ระหว่างทาง (แก้แล้ว)

`at=2026-09-19 08:00:00` เคยเพี้ยนเป็น `2026-09-19 07:00:00` — สองสาเหตุซ้อนกัน:
ตัว args ถูก split ด้วยช่องว่าง ทำให้เหลือแค่ `at=2026-09-19` (ส่วนเวลาหายเงียบๆ) แล้ว
`Date.parse("2026-09-19")` ตีความเป็น **UTC** ทำให้เวลาไทยถอยไป 7 ชั่วโมง
แก้โดยเย็บ `at=<วัน> <เวลา>` กลับเป็นโทเคนเดียวก่อนตัด และให้ `parseWhen` อ่านวันเปล่าเป็น
เที่ยงคืน**เวลาเครื่องนี้** — มีเทสคุมทั้งสองจุดแล้ว

---

## 6. ขอบเขตที่ยังไม่ทำ (พูดไว้ตรงๆ)

- **ไม่มี Open Cloud** → ฝั่ง Roblox เชื่อได้เท่าที่ agent จดเข้ามา ถ้าใครเซฟแล้วไม่จด กระดานไม่รู้
  (ถ้านายให้ read-only key เมื่อไหร่ M2 ค่อยเทียบ `versionNumber` ของจริงกับสมุด)
- **ไม่ fetch** → ahead/behind เก่าตามรอบ fetch ล่าสุดของเครื่อง
- **ยังไม่มีตัวลบ/แก้รายการใน ledger** — จดผิดต้องแก้ไฟล์ `data/ledger.json` เอง (ตั้งใจ: รายการใน
  สมุดเป็นบันทึกประวัติ ไม่ควรลบง่าย)
- **ไม่มีการเตือนซ้ำตามเวลา** อย่าง HIW — M1 พูดตอน boot เท่านั้น

---

## 7. ไฟล์

```
workspace/projects/Ship Board/
  plugin/plugin.json · index.js · panel.html · seed/ledger.seed.json   ← ต้นฉบับ
  tests/ship-board-proof.js                                            ← 37 เทส รันซ้ำได้
  docs/proof-m1.md · docs/img/panel.png · docs/evidence/*.json|txt

app/plugins/ship-board/                                                ← ที่ออฟฟิศรันจริง
  plugin.json · index.js · panel.html · seed/ · data/ledger.json (seeded 1 รายการ)
```
