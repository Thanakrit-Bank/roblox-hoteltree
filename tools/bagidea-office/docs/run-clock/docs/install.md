# Run Clock — install (สำหรับ M4 เท่านั้น)

M2 **ไม่ติดตั้ง**อะไรทั้งนั้น ไฟล์ทุกไฟล์ยังอยู่ในโฟลเดอร์โปรเจกต์
(`workspace/projects/_ Run Clock/plugin/`) เอกสารนี้คือใบสั่งของ M4 — ทำหลัง
M3 (Rin) ผ่านแล้วเท่านั้น

## 1. copy ปลั๊กอิน

copy **เฉพาะไฟล์ที่ชิป** ไปที่ `app/plugins/run-clock/`:

```
plugin/plugin.json        → plugins/run-clock/plugin.json
plugin/index.js           → plugins/run-clock/index.js
plugin/panel.html         → plugins/run-clock/panel.html
plugin/lib/clock.js       → plugins/run-clock/lib/clock.js
plugin/lib/store.js       → plugins/run-clock/lib/store.js
plugin/lib/checklist.js   → plugins/run-clock/lib/checklist.js
plugin/hook/posttooluse.js→ plugins/run-clock/hook/posttooluse.js
```

`tests/` กับ `docs/` **ไม่ต้อง copy** (มันอยู่นอก `plugin/` อยู่แล้ว — โครงนี้ตั้งใจ
ให้สกิล deploy copy ทั้งโฟลเดอร์ได้โดยไม่ติดเทสไปด้วย) · `data/` ปลั๊กอินสร้างเอง

แล้วโหลดใหม่ (ไม่ต้อง restart daemon):

```bash
curl -s -X POST http://127.0.0.1:8787/plugins/reload -H "x-bagidea-ui: 1"
curl -s -X POST http://127.0.0.1:8787/plugin/run-clock/cmd -H "content-type: application/json" -d '{"cmd":"status"}'
```

## 2. เพิ่ม PostToolUse ลง settings.json แบบ MERGE

ไฟล์: `workspace/.claude/settings.json` — **backup ก่อนเสมอ**

```bash
cp workspace/.claude/settings.json workspace/.claude/settings.json.bak-$(date +%Y%m%d-%H%M%S)
```

กฎเหล็ก (spec.md §5): บล็อก `PreToolUse` ที่มีอยู่ 2 รายการ
(`daemon/perm.js` ไม่มี matcher, และ `plugins/studio-lease/hook/pretooluse.js`
matcher `mcp__Roblox_Studio__.*`) **ห้ามแก้ ห้ามสลับลำดับ ห้ามเติม matcher**
Hook Integrity Watchdog จำ fingerprint ของสองอันนี้ไว้แล้ว

สิ่งที่เพิ่มคือคีย์ใหม่ `PostToolUse` ข้างใต้ `PreToolUse` ใน `hooks`
(วันนี้ยังไม่มีคีย์นี้เลย) — **ไม่มี `matcher`** เพราะนาฬิกาไม่สนว่าเครื่องมือไหนถูกเรียก:

```json
"PostToolUse": [
  {
    "hooks": [
      {
        "type": "command",
        "command": "node \"C:\\\\Users\\\\Administrator\\\\AppData\\\\Local\\\\BagIdeaOffice\\\\app\\\\plugins\\\\run-clock\\\\hook\\\\posttooluse.js\"",
        "timeout": 5
      }
    ]
  }
]
```

`"timeout": 5` ตรงกับ spec §3 — ตัวฮุกเองมี hard timer 3 วินาที (`HARD_TIMEOUT_MS`)
และต่อ 1 คำขอ 1.2 วินาที (`REQ_TIMEOUT_MS`) เพราะ PostToolUse วิ่งทุกครั้งที่เรียก tool
หมดเวลา = ออกเงียบ exit 0 ไม่มี stdout ไม่บันทึกว่า checkpoint ยิงแล้ว

ผลลัพธ์ที่ควรได้ (โครงเต็ม):

```json
{
  "hooks": {
    "PreToolUse": [ …2 รายการเดิม ไม่แตะ… ],
    "PostToolUse": [ …รายการข้างบน… ]
  }
}
```

hook ใน settings.json มีผลตั้งแต่ turn ถัดไป — **ไม่ต้อง restart daemon**

## 3. พิสูจน์ว่าไม่ได้ไปทำของเดิมพัง

```bash
curl -s -X POST http://127.0.0.1:8787/plugin/hook-integrity-watchdog/cmd \
  -H "content-type: application/json" -d '{"cmd":"check"}'
```

ต้องได้ `ok:true` (missing/reordered/mismatch ว่างหมด) ถ้าไม่ใช่ → เอา backup กลับ
แล้วค่อยหาสาเหตุ อย่าปล่อยไว้ (test-plan.md F2/F3)

และเทียบ `PreToolUse` กับ backup ว่า byte-identical:

```bash
node -e "const a=require('./workspace/.claude/settings.json.bak-XXXX').hooks.PreToolUse,b=require('./workspace/.claude/settings.json').hooks.PreToolUse;console.log(JSON.stringify(a)===JSON.stringify(b)?'PreToolUse identical ✓':'CHANGED ✗')"
```

## 4. live proof (test-plan.md §G)

รอ run จริงของใครก็ได้ที่ยาวเกิน 15 นาที แล้วเก็บ:

1. `data/runs.json` มี entry ของ task นั้นหลัง `task.started`
2. บรรทัด `⏱ Run Clock: ผ่านไป 15 นาที …` ใน transcript ของรอบนั้น
3. `{"cmd":"status"}` ระหว่างรอบ โชว์ elapsed ตรงช่วง
4. watchdog `check` ยังตอบ `ok:true` ทั้งที่ฮุกใหม่ติดอยู่
5. พอ task จบ: `runs.json` ไม่มี entry แล้ว แต่ `{"cmd":"history"}` ยังจำ checkpoint ได้

ไม่ต้องดันให้ run ไหนยาวถึง 25/28 นาทีเพื่อทดสอบ — นั่นคือการเผาเวลาที่ปลั๊กอินนี้
เกิดมาเพื่อรักษา (test-plan.md §G)

## ถอนออก

ลบคีย์ `PostToolUse` ออกจาก `settings.json` (หรือเอา backup กลับ) + ลบโฟลเดอร์
`plugins/run-clock/` + `POST /plugins/reload` · ไม่มีอะไรค้างในระบบอื่น — ปลั๊กอินนี้
เขียนแค่ `data/` ของตัวเอง
