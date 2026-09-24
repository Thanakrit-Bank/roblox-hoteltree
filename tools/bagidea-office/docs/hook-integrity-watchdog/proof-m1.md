# HIW M1 — ปลั๊กอิน hook-integrity-watchdog: หลักฐานว่าทำงานจริง

ปิดการ์ด [`wmu9mygs54`](#) · ผลรันทั้งหมดในเอกสารนี้มาจากการรันจริง ไม่ได้พิมพ์เอง
รันซ้ำได้ตลอด: `node tests/check-proof.js` และ `node tests/deploy-proof.js`

* **เมื่อ:** 2026-09-20 17:00–17:10 น. (เวลาไทย)
* **ของที่ deploy:** `app/plugins/hook-integrity-watchdog/` **v0.1.0** — `plugin.json`, `index.js`, `panel.html` เท่านั้น
* **ต้นทาง:** `workspace/projects/Hook Integrity Watchdog/` (ไฟล์ทั้งสามตรงกันแบบ byte-for-byte)
* **daemon:** ไม่ restart — ใช้ `POST /plugins/reload -H "x-bagidea-ui: 1"` อย่างเดียวตามการ์ด
* **ไฟล์ที่ห้ามแตะ:** `daemon/wire-hooks-runtime.js` ไม่ถูกแตะ · `workspace/.claude/settings.json` ไม่ถูกแตะ (เทียบเนื้อหา + mtime ก่อน/หลัง ทั้งในเทสและตอน deploy — mtime ยัง `2026-09-19T18:46:20.494Z`)
* **Roblox Studio:** ไม่ได้เปิด ไม่ได้ยุ่ง ปลั๊กอินนี้อ่านไฟล์อย่างเดียว
* **รันยืนยันซ้ำหลัง deploy** (oribe-souta, 2026-09-20 17:09): `check-proof.js` **exit 0** · `deploy-proof.js` **exit 0**
  · hash เทียบ `index.js` / `plugin.json` / `panel.html` ต้นทาง ↔ ที่ deploy = **IDENTICAL ทั้งสามไฟล์**
  · `app/plugins/hook-integrity-watchdog/tests` = **ไม่มี** (ถูกต้องตาม §5)
  · mtime `workspace/.claude/settings.json` = `2026-09-20 01:46:20` (UTC `2026-09-19T18:46:20.494Z`) **ไม่ขยับ**
  · log ดิบใน `tests/*-run.txt` คือผลของรอบนี้

---

## 1. ปลั๊กอินนี้คืออะไร

`daemon/wire-hooks-runtime.js` เขียน `workspace/.claude/settings.json` ทับตอนบูต ในไฟล์นั้นมีราวกันตก 2 เส้น —
`daemon/perm.js` (ประตูสิทธิ์) และ hook ของ Studio Lease (กันสองเทิร์นขับ Studio เดียวกัน) ถ้า merge นั้นหลุด
ราวหายไปเส้นหนึ่ง **ออฟฟิศยังทำงานต่อได้เหมือนเดิม โดยไม่มีอะไรบอกใครเลย** — เอเจนต์คนถัดไปก็แค่ทำงานต่อโดยไม่มีตัวกั้น

M1 คือตาข่ายใต้แพตช์นั้น: **ตรวจและตะโกน ไม่แก้ไฟล์เอง** ทุกครั้งที่ plugin factory ถูกเรียก (= ทุก daemon boot และทุก `/plugins/reload`)
ปลั๊กอินจะอ่าน settings.json เทียบกับ manifest แล้วโพสต์ feed หนึ่งบรรทัด + `plugin.event` + บรรทัดใน daemon log

---

## 2. ทำตามสเปกในการ์ดครบทุกข้อ

| สเปก M1 | ทำที่ไหน | หลักฐาน |
| :--- | :--- | :--- |
| 1. manifest ที่ `data/manifest.json` สร้างเองถ้าไม่มี · 2 entry เริ่มต้น · เทียบแบบ "command ลงท้ายด้วย path" | `index.js` `DEFAULT_MANIFEST`, `loadManifest()`, `commandMatches()` | `cmd manifest → perm.js[-], studio-lease pretooluse[mcp__Roblox_Studio__.*]` (§3, §4) |
| 1.เพิ่ม entry อยู่แต่ matcher ไม่ตรง = mismatch | `evaluate()` บล็อก `ANCHOR:matcher` | เคส 4 (§3) + ผล `check` มีคีย์ `mismatch` |
| 2. ตรวจตอน factory ถูกเรียก + broadcast alert + feed หนึ่งบรรทัด + log · **ห้ามแก้ settings.json** | ท้าย `index.js` (`bootResult` + `record()`) | reload จริงแล้วได้ feed 1 บรรทัด (§4) · ทุกเคสมี assert ว่า settings.json ไม่ถูกแตะ |
| 3. คำสั่ง `check` / `manifest` / `manifest add` / `manifest remove` / `status` ผ่าน `/plugin/.../cmd` | `onCommand()` | §3 ท้ายตาราง + §4 |
| 4. เทส node ล้วน 6 เคส + เคสที่แพตช์บั๊กกลับเข้าไปแล้วจับได้ | `tests/check-proof.js` | §3 |
| 5. proof ว่าโหลดจริง (`GET /plugins` + feed line) + รายงานนี้ | `tests/deploy-proof.js` | §4 |

**ข้อความ feed ใช้ตามที่รีวิวผ่านแล้วในการ์ดเป๊ะทุกตัวอักษร** — เทสเทียบแบบ string เท่ากันเป๊ะ ไม่ใช่ `includes`

| สถานะ | บรรทัดที่ออกจริง |
| :--- | :--- |
| ครบ | `[HIW] hooks ok (2/2) — perm.js, studio-lease pretooluse อยู่ครบใน .claude/settings.json` |
| หาย | `[HIW] hook หาย: studio-lease pretooluse ไม่อยู่ใน workspace/.claude/settings.json (มี 1/2) — อย่า deploy หรือใช้ Studio จนกว่าจะคืน entry นี้` |
| สลับ | `[HIW] ลำดับสลับ: studio-lease pretooluse อยู่ก่อน perm.js ใน workspace/.claude/settings.json (มี 2/2) — คืนลำดับ perm.js ก่อน แล้ว reload` |
| matcher | `[HIW] matcher ไม่ตรง: studio-lease pretooluse ใน workspace/.claude/settings.json คาด mcp__Roblox_Studio__.* แต่พบ mcp__Roblox_Studio__execute_luau — คืนค่าจาก backup แล้ว reload` |
| พัง | `[HIW] settings.json เสียหาย: อ่าน workspace/.claude/settings.json ไม่ได้ (JSON Unterminated string in JSON at position 120 …) — หยุด deploy แล้วคืนไฟล์จาก backup ก่อน` |
| ไม่มีไฟล์ | `[HIW] settings.json เสียหาย: อ่าน workspace/.claude/settings.json ไม่ได้ (ไม่พบไฟล์) — หยุด deploy แล้วคืนไฟล์จาก backup ก่อน` |

ลำดับความร้ายแรงเวลาเสียหลายอย่างพร้อมกัน: อ่านไฟล์ไม่ได้ → หาย → สลับลำดับ → matcher ไม่ตรง
(feed ได้บรรทัดเดียวเสมอ ส่วน `check` คืนครบทุกปัญหาใน JSON)

---

## 3. เทสตรรกะ — `node tests/check-proof.js` (exit 0)

รันปลั๊กอินแบบ in-process ใส่ workspace + dataDir ชั่วคราว ไม่แตะ daemon ไม่แตะบอร์ด ไม่แตะ Studio
ดิบเต็มๆ: [`../tests/check-proof-run.txt`](../tests/check-proof-run.txt)

```
── M1: the six ways settings.json can go wrong ──
  ok   1 ครบ — ทั้งสอง hook อยู่ ถูกลำดับ ถูก matcher → reason ok
  ok   2 entry หาย — ไฟล์ยังครบ แต่กลุ่ม studio-lease ถูกลบ → reason missing
  ok   3 ลำดับสลับ — studio-lease มาก่อน perm.js → reason reordered
  ok   4 matcher ไม่ตรง — lease hook ถูกหรี่เหลือ tool เดียว → reason mismatch
  ok   5 full-rewrite เหลือแค่ perm — ไฟล์ถูกเขียนใหม่ทั้งใบตอนบูต → reason missing
  ok   6 JSON พัง — ไฟล์ถูกตัดกลางคัน → reason parse-error
```

ทุกเคสยังตรวจเพิ่มอีก 3 อย่าง: feed ออก **1 บรรทัดเท่านั้น** · `plugin.event` ระดับ `info`/`alert` ถูกตัว ·
และ **settings.json ของเคสนั้นไม่ถูกเขียนทับ** (M1 ห้ามแก้ไฟล์)

นอกจาก 6 เคส ยังมี: ไฟล์หายไปเลย · ยิงกับ `workspace/.claude/settings.json` **ตัวจริง** แบบอ่านอย่างเดียว ·
คำสั่ง `manifest add/remove` + `status` + คำสั่งที่ไม่รู้จัก

```
── ยิงกับ workspace/.claude/settings.json ตัวจริง (read-only) ──
       file:     "node \"C:\\\\Users\\\\Administrator\\\\AppData\\\\Local\\\\BagIdeaOffice\\\\app\\\\daemon\\\\perm.js\""
       file:     "node \"C:\\\\Users\\\\Administrator\\\\AppData\\\\Local\\\\BagIdeaOffice\\\\app\\\\plugins\\\\studio-lease\\\\hook\\\\pretooluse.js\""
       manifest: "daemon\\perm.js" → match
       manifest: "plugins\\studio-lease\\hook\\pretooluse.js" → match
  ok   ของจริง → ok (2/2) · [HIW] hooks ok (2/2) — perm.js, studio-lease pretooluse อยู่ครบใน .claude/settings.json
  ok   ไฟล์จริงไม่ถูกแตะ (mtime 2026-09-19T18:46:20.494Z)
```

### เทสมีเขี้ยวจริงไหม — แพตช์บั๊กเก่ากลับเข้าไป 4 ตัว

แบบเดียวกับ `event-scope-proof` ของ Studio Lease: อ่าน `index.js` มาแก้ในหน่วยความจำให้กลับไปเป็นโค้ดที่มีบั๊ก
(ผ่านหมุด `// ANCHOR:<ชื่อ>-begin/-end`) แล้วรันเคสเดิมซ้ำ ถ้าผลไม่เปลี่ยน = เทสตาบอด ให้ถือว่าเทสพัง

```
  ok   บั๊ก "ไม่ตรวจลำดับ" → เคส 3 กลายเป็น ok (ของจริง reordered) — เทสจับได้
  ok   บั๊ก "ไม่ตรวจ matcher" → เคส 4 กลายเป็น ok (ของจริง mismatch) — เทสจับได้
  ok   บั๊ก "เทียบ command แบบเท่ากันเป๊ะ" → เคส 1 กลายเป็น missing (ของจริง ok) — เทสจับได้
  ok   บั๊ก "ไม่ collapse separator ซ้ำ (บั๊กที่เกือบ deploy)" → เคส 1 กลายเป็น missing (ของจริง ok) — เทสจับได้
```

---

## 4. โหลดจริงในออฟฟิศ — `node tests/deploy-proof.js` (exit 0)

`ctx.feed` เป็น broadcast ไม่ใช่ record (daemon แปลงเป็น `chat.message` frame แล้วจบ ตาม
`projects/Studio Lease/docs/proof-m1-feed.md`) เลย **ต้องเปิด WebSocket ค้างไว้ก่อน reload** แล้วทิ้ง frame ที่ `replay:true`
หรือเก่ากว่ารอบนี้ ไม่งั้นรันรอบสองจะ "พิสูจน์" บรรทัดของรอบแรก
ดิบเต็มๆ: [`../tests/deploy-proof-run.txt`](../tests/deploy-proof-run.txt)

```
ws open — listening BEFORE the reload

$ POST /plugins/reload
  → {"ok":true,"loaded":6}
  ok   GET /plugins → hook-integrity-watchdog "🪝 Hook Integrity Watchdog" v0.1.0
  ok   feed lines จาก reload นี้: 1
       [HIW] hooks ok (2/2) — perm.js, studio-lease pretooluse อยู่ครบใน .claude/settings.json
  ok   cmd check → ok (2/2)
       expected: [{"label":"perm.js","matcher":"-","endsWith":"daemon\\perm.js"},
                  {"label":"studio-lease pretooluse","matcher":"mcp__Roblox_Studio__.*","endsWith":"plugins\\studio-lease\\hook\\pretooluse.js"}]
       actual:   [{"index":0,"matcher":"-","commands":["node \"C:\\\\…\\\\daemon\\\\perm.js\""]},
                  {"index":1,"matcher":"mcp__Roblox_Studio__.*","commands":["node \"C:\\\\…\\\\studio-lease\\\\hook\\\\pretooluse.js\""]}]
  ok   cmd status → last ok (command) · history 10
  ok   cmd manifest → perm.js[-], studio-lease pretooluse[mcp__Roblox_Studio__.*]
  ok   GET /plugin/hook-integrity-watchdog/state → panel sees ok
  ok   settings.json ตัวจริงไม่ถูกแตะ (mtime 2026-09-19T18:46:20.494Z)
```

`loaded: 6` = จาก 5 ปลั๊กอินเดิม + ตัวนี้ ไม่มีบรรทัด load fail / syntax fail

**เรื่อง backup:** ขั้น "backup โฟลเดอร์ที่ติดตั้งอยู่ไป `workspace/out/`" ของสกิล `deploy-office-plugin-update` **ข้ามเพราะเป็น first install จริงๆ**
(`app/plugins/hook-integrity-watchdog/` ไม่เคยมีมาก่อน — ไม่มีอะไรให้ backup) ไม่ใช่เพราะลืม
**roll back** ทำได้ด้วยการลบโฟลเดอร์ `app/plugins/hook-integrity-watchdog/` แล้ว `POST /plugins/reload` ปลั๊กอินนี้ไม่ได้แก้อะไรนอกโฟลเดอร์ตัวเอง

---

## 5. บั๊กที่เกือบ deploy — และคนที่จับได้

รอบนี้มีอีก session (`hook-integrity-watchdog-39`) ถูกสั่งการ์ดใบเดียวกันพร้อมกัน เขียนไฟล์ชุดเดียวกันชนกัน
ตกลงกันได้ว่าผมถือโค้ด+เทส เขาเป็นฝ่ายตรวจ (บันทึกฝั่งเขา: [`verify-m1-souta39.md`](verify-m1-souta39.md))
ก่อนถอย เขาส่งบั๊กจริงมาหนึ่งตัว ซึ่งเป็นบั๊กที่ **ถ้าหลุดไปจะทำให้ปลั๊กอินตะโกน alert ผิดทุก boot**:

```js
// ผิด — แค่สลับ \ เป็น /
.replace(/\\/g, "/")
// ถูก — ต้องยุบ separator ซ้ำด้วย
.replace(/\\/g, "/").replace(/\/+/g, "/")
```

เพราะ settings.json ของออฟฟิศเก็บ command แบบ **escape สองชั้น** — ในไฟล์เป็น `daemon\\\\perm.js` ⇒ `JSON.parse` คืน
`daemon\\perm.js` (backslash คู่จริงๆ) ⇒ ถ้าไม่ยุบ separator จะได้ `daemon//perm.js` ⇒ ไม่ match อะไรเลย ⇒ `missing 0/2`
ทั้งที่ hook ครบ

ที่ควรจดไว้: **เคส 1 ของเทสจับบั๊กนี้ได้เองตั้งแต่ก่อน deploy** เพราะ fixture เขียน escape แบบไฟล์จริง
(`'node "C:\\\\…\\\\daemon\\\\perm.js"'`) ไม่ใช่แบบที่เรา *คิดว่า* ไฟล์หน้าตาเป็น — การรันเทสครั้งแรกขึ้น FAIL 14 ข้อ
แล้วจึงแก้ ตอนนี้บั๊กตัวนี้กลายเป็น teeth case ถาวร (หมุด `ANCHOR:norm`) ถ้าใครแก้กลับ เทสแดงทันที
(สกิล `verify-config-parser-against-real-file` — อย่าตัดสินโค้ดที่ parse config จาก fixture ที่ตัวเองเขียน
และให้พิมพ์ string คู่จริงออกมา ไม่ใช่แค่ผ่าน/ไม่ผ่าน — เทสทำตามนี้แล้วทั้งสองข้อ)

เรื่องอื่นที่เขาเตือนแล้วรับมาใช้: **ห้าม copy `tests/` ไป `app/plugins/`** เพราะเทสไต่หา workspace
ถ้าอยู่ใต้ `app/plugins/<id>/tests/` จะไปเจอ `app/.claude/settings.json` (มีอยู่จริง แต่ `PreToolUse` ว่าง) แล้ว fail เงียบๆ
ตอนนี้เทสทั้งสองไฟล์เลิกนับ `".."` คงที่ เปลี่ยนเป็นไต่ขึ้นไปหาโฟลเดอร์ที่มีทั้ง `.claude/settings.json` และ `agents/`

---

## 6. ที่ยังไม่ทำ (เลื่อนไป M2 ตามการ์ด)

* ตรวจว่าไฟล์ที่ `command` ชี้ **มีอยู่จริงบนดิสก์** ไหม (การ์ดสั่งเลื่อนชัดเจน)
* ตรวจซ้ำตามเวลา (ตอนนี้ตรวจตอน boot/reload + ตอนสั่ง `check` เท่านั้น)
* กู้ไฟล์จาก backup อัตโนมัติ — M1 ตั้งใจให้ "ไม่เขียน" เป็นคุณสมบัติ ไม่ใช่ข้อจำกัด

ข้อควรรู้สำหรับคนทำ M2: `check` ที่สั่งเอง **จะโพสต์ feed เฉพาะตอนไม่ผ่าน** (กันเอเจนต์ที่ poll ถี่ๆ ถล่ม feed ด้วยคำว่า ok)
ส่วนตอน boot โพสต์เสมอ ทั้งผ่านและไม่ผ่าน เพราะบรรทัดนั้นคือหลักฐานว่าตาข่ายยังทำงานอยู่
