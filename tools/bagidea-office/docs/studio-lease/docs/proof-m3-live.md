# Proof — M3-session ทำงานจริงหลังเดมอนรีสตาร์ท (deploy 0.1.5 → 0.1.6)

วันที่ 2026-09-21 · ผู้ทำ oribe-souta · session `s1789994328856` · turn `t4`
เดมอนรีสตาร์ทโดย CEO เวลา 2026-09-21 19:31 (แพตช์ `OFFICE_SESSION` ใน daemon/server.js จึงมีผลแล้ว)

---

## 0. ยืนยันก่อนเริ่ม: เทิร์นนี้มี OFFICE_SESSION จริง

```
OFFICE_SESSION=[s1789994328856]
OFFICE_TASK=[t4]
OFFICE_AGENT=[oribe-souta]
```

เทิร์นก่อนหน้า (ก่อนรีสตาร์ท) ตัวแปรนี้ว่าง — นี่คือข้อแตกต่างเดียวที่ทำให้พิสูจน์ M3 ของจริงได้

---

## 1. สภาพก่อน deploy (reconcile ตามข้อ 1 ของ skill)

| ไฟล์ | deployed `app/plugins/studio-lease/` | source `projects/Studio Lease/` | ผล |
|---|---|---|---|
| index.js | 25 891 B (v0.1.5) | 28 585 B (v0.1.6) | ต่างตามตั้งใจ |
| plugin.json | `"version": "0.1.5"` | `"version": "0.1.6"` | ต่างตามตั้งใจ |
| panel.html | 7 358 B | 7 358 B | `diff -q` → PANEL SAME |
| hook/ | — | — | `diff -r` → HOOK IDENTICAL |
| data/ | ไม่แตะ | ไม่แตะ | — |

ของที่ deploy อยู่ (0.1.5) ตรงกับ `index.js.bak-20260921-m3session` และ `tests/baseline-m3-index.js` แบบไบต์ต่อไบต์ (25 891 B ทั้งสามไฟล์) ⇒ baseline ที่เทสใช้ = โค้ดที่รันอยู่จริง ไม่มีอะไรต้อง reconcile

## 2. เทสก่อน deploy (ข้อ 7 ของ skill)

```
node tests/baseline-regression.js   → all 18 scenarios agree with the v0.1.5 baseline
                                      (14 identical, 4 deliberately changed)   exit 0
node "tests/event-scope-proof.js"   → all 50 assertions passed                  exit 0
node tests/hook-proof.js            → ✅ 8 passed, 0 failed                      exit 0
```

## 3. Deploy

```
cp -p plugins/studio-lease/index.js     plugins/studio-lease/index.js.bak-20260921-pre016     (25 891 B)
cp -p plugins/studio-lease/plugin.json  plugins/studio-lease/plugin.json.bak-20260921-pre016  (1 942 B)
cp  "projects/Studio Lease/index.js"    plugins/studio-lease/index.js
cp  "projects/Studio Lease/plugin.json" plugins/studio-lease/plugin.json
```
ไม่แตะ `data/` และ `hook/` (เหมือนกันทุกไบต์อยู่แล้ว) · ไม่คัดลอก `tests/` `docs/` `README.md` เข้า plugins/

อ่านไฟล์ที่ติดตั้งกลับมาตรวจ (ข้อ 10 ของ skill): `diff -q` ทั้ง index.js และ plugin.json → identical · `"version": "0.1.6"`

```
POST /plugins/reload            → {"ok":true,"loaded":7}
GET  /plugins → studio-lease    → {"id":"studio-lease","version":"0.1.6","name":"🔑 Studio Lease"}
daemon.log                      → [plugin] loaded studio-lease v0.1.6     (ไม่มี load failure)
                                → [HIW] boot check ok:true (2/2 hooks)
```

---

## 4. พิสูจน์ M3 ของจริง — lease จำ session ได้แล้ว

### 4.1 acquire (`turn=t4 session=s1789994328856 reason=m3-live-proof ttlSec=120`)

```json
{"ok":true,"renewed":false,"leaseId":"l_ce9450af82e7","agent":"oribe-souta",
 "agentName":"Oribe Souta","turn":"t4","session":"s1789994328856",
 "owner":"oribe-souta/turn t4 · session s1789994328856","scoped":true,
 "studioId":"default","reason":"m3-live-proof","ttlSec":120,
 "acquiredAt":1789994656375,"expiresAt":1789994776375,"remainingSec":120,"remainingMin":2,
 "renewals":0,"ttlSecRequested":120,"ttlSecDefault":900,"ttlSecMax":3600,
 "ttlClamped":false,"expiresInSec":120,"status":200}
```

### 4.2 status (ตัด `history` ออก เหลือรายการล่าสุด 1 บรรทัด)

```json
{"ok":true,"now":1789994657501,"count":1,
 "leases":[{"leaseId":"l_ce9450af82e7","agent":"oribe-souta","agentName":"Oribe Souta",
   "turn":"t4","session":"s1789994328856",
   "owner":"oribe-souta/turn t4 · session s1789994328856","scoped":true,
   "studioId":"default","reason":"m3-live-proof","ttlSec":120,
   "acquiredAt":1789994656375,"expiresAt":1789994776375,
   "remainingSec":119,"remainingMin":2,"renewals":0}],
 "history":[{"at":1789994656376,"kind":"acquired","leaseId":"l_ce9450af82e7",
   "agent":"oribe-souta","turn":"t4","session":"s1789994328856",
   "studioId":"default","reason":"m3-live-proof"}],
 "agent":"oribe-souta","blockedBy":null,"allowed":true,
 "message":"✅ Oribe Souta holds default","status":200}
```

**`leases[0].session = "s1789994328856"` = `$OFFICE_SESSION` ของเทิร์นนี้เป๊ะ** — เทียบกับทุกบรรทัดใน `history` ก่อนหน้านี้ที่เป็น `"session":""` ทั้งหมด (t125–t151 ซึ่งรันบนเดมอนตัวเก่า) ⇒ M3 live จริง ไม่ใช่แค่ผ่านเทสใน process

### 4.3 release ทันที

```json
{"ok":true,"released":[{"leaseId":"l_ce9450af82e7","agent":"oribe-souta","turn":"t4",
  "session":"s1789994328856","studioId":"default","reason":"m3-live-proof",
  "remainingSec":110,"renewals":0}],"count":1,"status":200}
```
`status` หลัง release → `{"count":0,"leases":[]}` — ไม่ทิ้ง lease ค้างไว้

---

## 5. สรุป

- `GET /plugins` ตอบ **0.1.6** · daemon.log โหลดสำเร็จ ไม่มี failure
- lease ที่เกิดใหม่พก `session` ติดมาด้วยแล้ว ⇒ สองรันของ agent id เดียวกันแยกออกจากกันได้จริงในระบบที่รันอยู่
- ของเก่าเก็บไว้ที่ `plugins/studio-lease/index.js.bak-20260921-pre016` + `plugin.json.bak-20260921-pre016`
- ขั้นต่อไป: M4 (0.1.7) — `status()` รับ `session=` แล้วรายงาน sibling session เป็น blocking → `docs/proof-m4.md`
