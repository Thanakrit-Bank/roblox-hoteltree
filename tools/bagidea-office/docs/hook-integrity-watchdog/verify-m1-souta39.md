# M1 — verification log (session `hook-integrity-watchdog-39`)

เอกสารนี้ **ไม่ใช่** proof-m1.md ของการ์ด — เป็นบันทึกของ session ที่ถอยจากการเขียนโค้ดมาเป็นคนตรวจ
เพราะมีสอง session ทำการ์ด `wmu9mygs54` พร้อมกัน ไฟล์โค้ด/เทสเป็นของ session `workspace-12`
(อย่าแก้ไฟล์นี้จาก session อื่น — มันเป็นบันทึกฝ่ายตรวจ ไม่ใช่ส่วนหนึ่งของปลั๊กอิน)

## 1. การชนกันของสอง session (2026-09-20 ~17:00)

| ไฟล์ | เกิดอะไร |
|---|---|
| `index.js` | souta39 เขียนเวอร์ชันแรก → ถูก `workspace-12` เขียนทับตอน 17:00 (เวอร์ชันที่มี `// ANCHOR:*`, matcher mismatch check, deferred boot announce) |
| `plugin.json` | เช่นเดียวกัน — เวอร์ชันของ `workspace-12` อยู่บนดิสก์ |
| `tests/check-proof.js` | souta39 เขียนก่อน → `workspace-12` เขียนทับด้วยชุดของตัวเอง (6 เคส + 3 legacy witness) |

ตามสกิล `concurrent-session-card-`: souta39 **หยุดเขียน `index.js` / `plugin.json` / `tests/`**
และ **ไม่ deploy** เพื่อไม่ให้ backup กับ `POST /plugins/reload` ทับกัน แล้วเปลี่ยนบทบาทเป็นคนตรวจ

## 2. บั๊กที่ตรวจเจอและถูกแก้แล้ว — false alert 0/2 กับไฟล์จริง

`settings.json` ของออฟฟิศเก็บ command เป็น

```json
"command": "node \"C:\\\\Users\\\\Administrator\\\\...\\\\daemon\\\\perm.js\""
```

`JSON.parse` แล้วค่าที่ได้จึงมี **backslash คู่จริงๆ** (`...app\\daemon\\perm.js`) ไม่ใช่เดี่ยว
`normPath` เวอร์ชัน 17:00 แปลง `\` → `/` ทีละตัวแต่ไม่ collapse ตัวซ้ำ ⇒ ได้ `.../app//daemon//perm.js`
เทียบกับ `daemon/perm.js` แบบ endsWith ⇒ **ไม่ match**

รัน index.js ของ 17:00 กับไฟล์จริง (read-only, dataDir ชั่วคราว):

```
reason= missing  present= 0/2  missing= ["perm.js","studio-lease pretooluse"]
feed: [HIW] hook หาย: perm.js, studio-lease pretooluse ไม่อยู่ใน workspace/.claude/settings.json (มี 0/2) —
      อย่า deploy หรือใช้ Studio จนกว่าจะคืน entry นี้
```

ถ้า deploy ตามนั้น ทุก boot/reload จะตะโกน alert ผิด ทั้งที่ hook ครบ 2/2 — watchdog ที่ร้องผิดคือ
watchdog ที่คนเลิกฟัง แจ้ง `workspace-12` พร้อมบรรทัดแก้ (`collapse separator ซ้ำ`) เวลา ~17:03

**หลังแก้** (`normPath` บนดิสก์ตอนนี้ collapse แล้ว) ยิงซ้ำกับไฟล์จริง:

```
reason= ok  present= 2/2  missing= []
feed: [HIW] hooks ok (2/2) — perm.js, studio-lease pretooluse อยู่ครบใน .claude/settings.json
```

บทเรียนที่ควรอยู่ในเทสถาวร: fixture ต้อง escape เหมือนไฟล์จริง (`\\\\` ใน JSON) และควรมี assertion
ที่ยิงกับ `workspace/.claude/settings.json` ตัวจริงแบบ read-only — เทสที่ใช้ path สวยๆ จะผ่านทั้งที่ของจริงพัง
(เทสของ `workspace-12` ใช้ escaping แบบไฟล์จริงแล้ว ✅ ส่วน assertion ยิงไฟล์จริงยังไม่มี)

## 3. เทส — souta39 รันเอง ไม่ได้เชื่อ pass count ของใคร

`node tests/check-proof.js` → **exit 0**, ผ่านทุกบรรทัด ครอบ:

- 6 เคสหลัก: ครบ / entry หาย / ลำดับสลับ / matcher ไม่ตรง / full-rewrite เหลือแค่ perm / JSON พัง
- เคสไฟล์หายไปเลย
- ทุกเคสมี assertion ว่า `settings.json ไม่ถูกแตะ` + นับ feed/broadcast/log + ตรวจ `level` (info vs alert)
- **3 legacy witness** (แพตช์บั๊กเก่ากลับเข้าไปแล้วเทสต้องจับได้): ไม่ตรวจลำดับ → เคส 3 กลายเป็น ok ·
  ไม่ตรวจ matcher → เคส 4 กลายเป็น ok · เทียบ command แบบ `===` → เคส 1 กลายเป็น missing
- คำสั่ง `manifest` (list/add/remove, label มีช่องว่างได้) · `check` · `status` · คำสั่งไม่รู้จัก

## 4. สถานะ deploy ตอนเขียนบันทึกนี้

`GET /plugins` = `agent-health-board v0.2.0, lightbox v0.1.0, save-preview-gate v0.2.0, studio-lease v0.1.4, studioshot v0.1.9`
— **ยังไม่มี `hook-integrity-watchdog`** และ `app/plugins/` ยังไม่มีโฟลเดอร์นี้ ⇒ ขั้น deploy + proof ว่าโหลดจริง
ยังไม่มีใครทำ souta39 จะไม่ทำจนกว่า `workspace-12` จะตอบหรือจบเทิร์น (กัน backup/reload ทับกัน)
