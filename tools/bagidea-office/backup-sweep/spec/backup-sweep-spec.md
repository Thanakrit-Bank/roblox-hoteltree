# Backup Sweep — สเปก M1

ผู้เขียน: meguro-rin · การ์ด wmuckxv48f · 2026-09-22
อ้างอิง: [README.md](../README.md), [docs/guide/plugins.md](../../../../docs/guide/plugins.md), [plugins/ship-board](../../../../plugins/ship-board) (แบบ read-only), [plugins/ship-board/index.js](../../../../plugins/ship-board/index.js) (แบบ allowlist + args style)

ทุกกติกาในไฟล์นี้ทวนกับการสแกนจริงของออฟฟิศวันนี้ (22 ก.ย. 2026) — ไฟล์ตัวอย่างที่อ้างถึงมีอยู่จริงบนดิสก์ ณ เวลาที่เขียนสเปก ใช้เป็น fixture ของ test matrix ได้ตรงๆ

---

## 1. ขอบเขต

สแกน `app/workspace`, `app/daemon`, `app/plugins` (สัมพัทธ์กับรากของ office = `app/`) หาไฟล์ (และไดเรกทอรี — ดู §3.6) ที่ตรงแพทเทิร์นสำรอง ad-hoc แล้วจัดกลุ่มแสดงผล **อ่านอย่างเดียวเป็นค่าเริ่มต้น** เหมือน Ship Board:

- `scan` / `status` / `list` / `diff` — ไม่แตะไฟล์ใดๆ ไม่เขียนอะไรนอก `ctx.dataDir` ของตัวปลั๊กอินเอง
- `archive` / `purge` — เขียน/ย้าย/ลบไฟล์จริง ต้อง `confirm=yes` เสมอ ไม่มีอะไรทำงานอัตโนมัติ (ไม่มี cron ในตัวปลั๊กอิน ไม่มี auto-archive ตอน boot)
- **ห้ามแตะ core**: `daemon/` ทั้งโฟลเดอร์เป็นแค่ "พื้นที่ที่สแกนอ่านได้" เท่านั้น — `archive`/`purge` จะปฏิเสธ path ที่ชี้เข้า `daemon/*.js`, `daemon/*.json` ที่ไม่ใช่ตัวไฟล์สำรองเอง (ดู §5.5 กันเผื่อ)

### โฟลเดอร์ที่ห้ามเดิน
`node_modules`, `.git`, `_trash` — ข้ามทั้งโฟลเดอร์ (ไม่ recurse เข้าไปเลย) ไม่ว่าจะซ้อนอยู่ระดับไหนก็ตาม (เช่น `workspace/projects/X/node_modules` ก็ข้าม)

ไม่ follow symlink (ถ้าเจอ symlink ให้ข้าม ไม่ resolve ไม่ recurse) — ป้องกัน loop และป้องกันเดินออกนอกขอบเขตที่ตั้งใจ

---

## 2. แพทเทิร์นไฟล์สำรอง

ใช้ marker 5 ตัว: **`bak`**, **`old`**, **`orig`**, **`backup`**, **`pre`** — บวกแพทเทิร์นวันที่ **`-YYYYMMDD`** แยกกัน (ดู §2.2)

### 2.1 แพทเทิร์น marker (`.bak*` `.old*` `.orig` `.backup*` และ `.pre-*`)

**อัลกอริทึม**: แยกชื่อไฟล์ (basename) ด้วย `.` เป็น component list แล้วหา component ที่ **ตรงเป๊ะกับ marker** หรือ **ขึ้นต้นด้วย `<marker>-`** — สแกนจาก **ขวาไปซ้าย** เจอ component แรก (ที่อยู่ขวาสุด) ที่ตรงก็หยุด ถือเป็น "marker component" นั้น

```
components = basename.split(".")
สำหรับ i จากท้ายมาหน้า จนถึง i >= 1 เท่านั้น (ห้ามตรวจ i = 0):
  ถ้า components[i] === marker  หรือ  components[i].startsWith(marker + "-")
    → เป็น backup file, marker component = components[i]
```

เหตุผลที่หยุดที่ `i >= 1`: `components[0]` คือ **ชื่อไฟล์ต้นฉบับเอง** ไม่ใช่ marker ที่ใครแปะเพิ่ม — ถ้าไล่ถึง `i = 0` ไฟล์ที่ตั้งชื่อ**ขึ้นต้น**ด้วยคำที่ตรง marker เช่น `backup-sweep-spec.md`, `old-notes.txt`, `pre-flight.md`, `bak-2026.log` จะถูกนับเป็นไฟล์สำรองกำพร้าผิดๆ (พบจริงระหว่างทำ M2 — สเปกฉบับตัวเองขึ้นบอร์ดเป็นกำพร้า ดู REG-01/TC-19 ใน §7)

**ตัวอย่างจริงจากออฟฟิศ** (ยืนยันด้วย `find` วันนี้):

| ไฟล์จริง | components | marker component | สรุป |
|---|---|---|---|
| `daemon/server.js.bak-20260919-i18n` | `[server, js, bak-20260919-i18n]` | `bak-20260919-i18n` (ขึ้นต้น `bak-`) | marker=`bak` |
| `daemon/wire-hooks-runtime.js.bak-20260920` | `[wire-hooks-runtime, js, bak-20260920]` | `bak-20260920` | marker=`bak` |
| `plugins/studio-lease/plugin.json.bak-20260921-pre016` | `[plugin, json, bak-20260921-pre016]` | `bak-20260921-pre016` | marker=`bak` (ไม่ใช่ `pre` — สแกนขวาสุดเจอ `bak-…` component เดียว ไม่มี component แยกชื่อ `pre`) |
| `workspace/agents/meguro-rin/settings.backup.json` | `[settings, backup, json]` | `backup` (ตรงเป๊ะ) | marker=`backup`, **infix** — component ไม่ได้อยู่ท้ายสุด |
| `workspace/agents/oribe-souta/i18n-patch/p1.old.txt` | `[p1, old, txt]` | `old` (ตรงเป๊ะ) | marker=`old`, infix |
| `daemon/mcp_oribe-souta.json.bak-20260907-012202` | `[mcp_oribe-souta, json, bak-20260907-012202]` | `bak-20260907-012202` | marker=`bak` |
| `daemon/daemon.log.pre-restart-20260920` | `[daemon, log, pre-restart-20260920]` | `pre-restart-20260920` (ขึ้นต้น `pre-`) | marker=`pre` |
| `plugins/.bak` (**ไดเรกทอรี**) | `["", bak]` | `bak` | marker=`bak`, component แรกว่างเปล่า — ดู §3.5 |

**สรุปกติกา**: marker เป็น **component เดียวในชื่อ** ไม่ว่าจะอยู่ตำแหน่งไหน (ท้ายสุด = "ต่อท้ายชื่อเดิมทั้งก้อนรวมนามสกุล" แบบ `.bak`, หรือ infix = "แทรกก่อนนามสกุลจริง" แบบ `.old.txt`) — ไม่ต้องแยก regex คนละแบบต่อ marker ใช้อัลกอริทึมเดียวกันหมด

`.orig` ไม่มีรูปแบบ `-<free text>` ต่อท้าย (ตรงเป๊ะเท่านั้น ไม่มี `orig-xxx`) — ตามที่การ์ดระบุเป็นแพทเทิร์นเดี่ยว ไม่ใช่ wildcard

### 2.2 แพทเทิร์นวันที่ท้ายชื่อ (`*-YYYYMMDD`)

รูปแบบคนละแบบกับ §2.1 — วันที่แทรกด้วย **ขีดกลาง (`-`)** ระหว่าง basename เดิมกับนามสกุล ไม่ใช่ dot-component:

```
regex: ^(.+)-(\d{8})\.([A-Za-z0-9]+)$
strip → original candidate = "$1.$3"
```

**ตัวอย่างจริง**: `daemon/daemon.log.pre-restart-20260920` เข้า §2.1 ไปแล้ว (marker `pre`) — **ไม่ประเมินซ้ำ** ด้วย §2.2 (กันนับสองครั้ง ดู §2.3)

ตัวอย่างที่เข้า §2.2 **อย่างเดียว** (ไม่มี marker คั่น): `workspace/out/antvoxel-v5-fix-20260919.md` → original candidate = `antvoxel-v5-fix.md`

> ⚠️ **จุดเสี่ยง false positive ที่พบจริงระหว่างเขียนสเปกนี้**: แพทเทิร์น `*-YYYYMMDD` แบบเปล่าๆ (ไม่มี marker คั่น) จับไฟล์รายงาน/เอกสารที่ตั้งชื่อมีวันที่ต่อท้ายด้วย ซึ่ง**ไม่ใช่สำเนาสำรองของไฟล์อื่น** เช่น `out/antvoxel-v5-fix-20260919.md`, `out/verify-6-7-20260921.md`, `projects/StudioShot/docs/qa-turntable-20260919.md`, `projects/HotelSuite Playtest Harness/backup/GuestService.before-m3guestfix-20260920.txt` — ทุกไฟล์นี้จะ**ตรงแพทเทิร์น**และหา original ไม่เจอ (ตัด `-20260919` แล้วไม่มีไฟล์ `antvoxel-v5-fix.md` อยู่จริง) → **กลายเป็น "กำพร้า" ตามนิยาม §3** แม้จะไม่ใช่ backup กำพร้าจริงๆ — เป็นแค่รายงานที่ตั้งชื่อมีวันที่
>
> **มติ**: ตามสเปกที่การ์ดสั่ง (อ่านอย่างเดียว, ไม่กรองอะไรทิ้ง, archive/purge ต้อง confirm ทีละไฟล์อยู่แล้ว) การจับกว้างแบบนี้**ไม่อันตราย**เพราะไม่มีอะไรถูกลบ/ย้ายเองอัตโนมัติ — แต่จะทำให้บอร์ด `list`/`status` มี noise สูง (นับไฟล์รายงานที่ตั้งชื่อมีวันที่เป็น "กำพร้า" ปนไปด้วย) **บันทึกไว้เป็น known-limitation ของ M1/M2** ไม่ใช่บั๊ก — ถ้า CEO อยากลดสัญญาณรบกวน ให้พิจารณาใน M3: จำกัด `*-YYYYMMDD` เปล่าไว้เฉพาะโฟลเดอร์ที่ไม่ใช่ `out/`, `docs/` (เดาว่าเป็นรายงาน) หรือเพิ่ม flag `list orphanOnly=strict` ที่กรอง `*-YYYYMMDD`-only-match ออกจากค่าเริ่มต้น ยังไม่ทำใน M1/M2 ตามที่การ์ดสั่งให้จับแพทเทิร์นตรงๆ ก่อน (TC-09 ผูกเคสนี้ไว้ในตารางเทส)

### 2.3 กันนับซ้ำ

ไฟล์หนึ่งไฟล์นับเป็น **backup entry เดียว** แม้จะตรงได้หลายแพทเทิร์น — ลำดับความสำคัญ: **§2.1 (marker) มาก่อน §2.2 (วันที่เปล่า)** เสมอ ประเมิน §2.2 เฉพาะไฟล์ที่ **ไม่ตรง §2.1 เลย**

### 2.4 ตารางสรุป pattern → regex อ้างอิง (JS)

| ชื่อแพทเทิร์น | ตรวจแบบ | regex ช่วยตรวจ component |
|---|---|---|
| `.bak*` | marker=`bak`, §2.1 | `/^bak(-.*)?$/` ต่อ component |
| `.old*` | marker=`old`, §2.1 | `/^old(-.*)?$/` |
| `.orig` | marker=`orig`, §2.1, **ห้าม** มี `-...` ต่อ | `/^orig$/` เท่านั้น (ไม่รับ `orig-xxx`) |
| `.backup*` | marker=`backup`, §2.1 | `/^backup(-.*)?$/` |
| `.pre-*` | marker=`pre`, §2.1, **ต้องมี** `-...` ต่อ (ไม่รับ `.pre` เปล่า) | `/^pre-.+$/` |
| `*-YYYYMMDD` | §2.2, เฉพาะไฟล์ที่ไม่ตรง §2.1 | `/^(.+)-(\d{8})\.([A-Za-z0-9]+)$/` |

---

## 3. กติกาจับคู่ backup ↔ ไฟล์จริง

1. ตัด marker component (§2.1) หรือส่วนวันที่ (§2.2) ออกจากชื่อ → ได้ **original candidate path** อยู่ **โฟลเดอร์เดียวกัน** เท่านั้น (ไม่ค้นข้ามโฟลเดอร์)
2. เช็คว่า original candidate **มีอยู่จริงบนดิสก์** (`fs.existsSync`) และ **ไม่ใช่ตัวมันเอง** และ **ไม่ตรงแพทเทิร์นสำรองอีกที** (original ต้องเป็นไฟล์ "ของจริง" ไม่ใช่ backup ซ้อน backup)
3. เจอ → จับคู่ (`original` = path นั้น) — **many-to-one อนุญาต**: ไฟล์จริงหนึ่งไฟล์มี backup ได้หลายไฟล์พร้อมกัน (ตัวอย่างจริง: `plugins/studio-lease/index.js` มีคู่กับ `.bak-20260921-m3session`, `.bak-20260921-pre016`, `.bak-20260921-pre017` พร้อมกันสามไฟล์ — ทั้งสามคือ backup entry แยกกัน ทุกอันชี้ original เดียวกัน)
4. ไม่เจอ → **กำพร้า** (`original: null`, `diff: "ต้นฉบับหาย"`)
5. original candidate เป็น **string ว่าง** (ตัด marker แล้วไม่เหลืออะไร เช่น `plugins/.bak` → ตัด `bak` เหลือ component ว่างล้วนๆ) → ถือเป็นกำพร้าเสมอ ไม่ต้องเช็ค existsSync (path ว่างไม่มีทางมีอยู่จริง)

### 3.5 ไดเรกทอรีที่ตรงแพทเทิร์น

ชื่อไดเรกทอรีก็ตรวจด้วยกติกาเดียวกับไฟล์ (basename เทียบ §2) — พบจริง 2 เคส: `plugins/.bak` (ว่างเปล่า, marker=`bak`, กำพร้าตาม §3.4) และ `workspace/out/studio-lease-0.1.3-deployed-backup.bak-20260920-m21` (marker=`bak`, original candidate = `studio-lease-0.1.3-deployed-backup` — ไม่มีไฟล์/โฟลเดอร์นี้อยู่จริง → กำพร้า)

สำหรับ entry ที่เป็นไดเรกทอรี:
- `size` = ผลรวมขนาดไฟล์ข้างในทั้งหมด (recurse ปกติ ยกเว้นโฟลเดอร์ต้องห้ามใน §1)
- `diff` = **คงที่ `"N/A (ไดเรกทอรี)"`** — M1/M2 ไม่ทำ diff ระดับโฟลเดอร์ (เทียบไฟล์ต่อไฟล์ในโฟลเดอร์เป็นงานคนละขนาด เก็บไว้ M3+ ถ้า CEO ต้องการ)
- ไฟล์ข้างในไดเรกทอรีสำรองนี้ **ไม่ถูกสแกนซ้ำเป็น entry แยก** แม้ชื่อไฟล์ข้างในจะตรงแพทเทิร์นเอง (กันนับซ้ำ — ไดเรกทอรีทั้งก้อนคือ backup entry เดียว)

### 3.6 ห้าม self-reference

original candidate ที่ดันตรงกับตัว backup file เอง (ไฟล์ชื่อประหลาดที่ strip แล้ววนกลับมาเดิม) → ถือเป็นกำพร้า ไม่จับคู่กับตัวเอง

---

## 4. ผลลัพธ์ต่อไฟล์ (record shape)

```json
{
  "path": "daemon/server.js.bak-20260919-i18n",
  "kind": "file",
  "group": "daemon",
  "marker": "bak",
  "sizeBytes": 88213,
  "mtime": "2026-09-19T10:22:00.000Z",
  "ageSec": 246180,
  "original": "daemon/server.js",
  "diff": { "status": "changed", "sameLines": 1900, "diffLines": 42 }
}
```

| field | ความหมาย |
|---|---|
| `path` | สัมพัทธ์กับราก office (`app/`) ใช้ `/` เสมอแม้บน Windows |
| `kind` | `"file"` หรือ `"dir"` (§3.5) |
| `group` | กติกาแบ่งกลุ่ม — ดู §4.1 |
| `marker` | marker ที่จับได้ (`bak`/`old`/`orig`/`backup`/`pre`) หรือ `"date"` ถ้าเข้าทาง §2.2 |
| `sizeBytes`, `mtime`, `ageSec` | จาก `fs.statSync` ตรงๆ (`ageSec` = ตอนสแกน − mtime) |
| `original` | path ของไฟล์จริงที่จับคู่ได้ หรือ `null` ถ้ากำพร้า |
| `diff` | ดู §4.2 |

### 4.1 กติกาแบ่งกลุ่ม (`group`)

อิงจาก path segment แรกหลัง `app/`:

| path ขึ้นต้นด้วย | group |
|---|---|
| `workspace/projects/<ชื่อ>/...` | `โปรเจกต์: <ชื่อ>` |
| `plugins/<id>/...` | `ปลั๊กอิน: <id>` |
| `daemon/...` | `daemon` |
| อื่นๆ ทั้งหมด (`workspace/agents/**`, `workspace/out/**`, `workspace/.claude/**`, ไฟล์หลุดที่ราก `workspace/`) | `อื่นๆ: <path segment ที่ 2>` เช่น `อื่นๆ: agents/meguro-rin` |

### 4.2 กติกา diff

- `original === null` → `{ "status": "orphan" }` (แสดงเป็น "ต้นฉบับหาย" บนบอร์ด)
- `kind === "dir"` → `{ "status": "dir" }` (แสดง "N/A (ไดเรกทอรี)")
- ไฟล์คู่กันไบต์ต่อไบต์เหมือนกัน (เช็คด้วย hash หรือเทียบขนาด+เนื้อหาตรงๆ ก่อน แล้วค่อย diff บรรทัดถ้าขนาดต่าง) → `{ "status": "identical" }`
- ต่างกัน → นับด้วย line diff แบบง่าย (LCS/Myers บรรทัดต่อบรรทัด พอสำหรับข้อความ — ไม่ต้องละเอียดเท่า `git diff`) → `{ "status": "changed", "sameLines": N, "diffLines": M }`
- ไฟล์ binary (ตรวจง่ายๆ ด้วย null byte ใน 8KB แรก) → ข้าม line diff, ตอบ `{ "status": "binary-changed" }` หรือ `{ "status": "identical" }` ถ้า byte เท่ากันทั้งไฟล์

---

## 5. คำสั่ง (`POST /plugin/backup-sweep/cmd {cmd, args}`)

รูปแบบ args เป็น `key=value` คั่นด้วยช่องว่าง เหมือน Ship Board (`ship-board saved place=<id> by=<agent> ...`)

| คำสั่ง | args | ทำอะไร |
|---|---|---|
| `scan` | *(none)* | เดินทั้ง 3 ราก, จับแพทเทิร์นครบ, คืนสรุปนับจำนวน (`{total, orphan, paired, byGroup:{...}}`) — ไม่บังคับต้องมี cache แต่ถ้า walk ช้ากว่า ~2 วิ ให้แคชผลลง `ctx.dataDir/last-scan.json` พร้อม timestamp (ทางเลือกของ Souta ใน M2 ถ้าจำเป็นจริง ไม่ใช่ข้อบังคับของสเปกนี้) |
| `status` | *(none)* | บอร์ดย่อแบบ Ship Board `status`: จำนวนรวม, จำนวนกำพร้า, กลุ่มที่มีของค้างเยอะสุด 3 อันดับ |
| `list` | `[group=<text>]` `[project=<name>]` `[ext=<นามสกุล>]` `[orphan=yes\|no]` `[marker=bak\|old\|orig\|backup\|pre\|date]` `[limit=N]` (ค่าเริ่มต้น 200) | รายการ record เต็ม (§4) กรองตามที่ระบุ ไม่ระบุ = ทั้งหมด |
| `diff` | `path=<relative path>` | รายละเอียด diff ของไฟล์เดียว (บรรทัดที่ต่างจริง ถ้าเป็นข้อความและไม่ใหญ่เกิน — จำกัดไว้ที่ 2000 บรรทัดแรกของแต่ละไฟล์ กันค้างกับไฟล์ยักษ์) — ไม่พบ path หรือ path ไม่ตรงแพทเทิร์นสำรอง → `{ok:false, msg:"not a tracked backup file: <path>"}` |
| `archive` | `path=<relative path>` `confirm=yes` | ย้ายไฟล์/โฟลเดอร์นั้นไป `workspace/_trash/backup-sweep/<YYYY-MM-DD>/<path เดิมคงโครงสร้างโฟลเดอร์ย่อย>` (สร้างโฟลเดอร์ปลายทางถ้ายังไม่มี) — ไม่มี `confirm=yes` → ตอบ `{ok:false, msg:"confirm=yes required"}` **ไม่ทำอะไรเลย** |
| `purge` | `path=<relative path>` `confirm=yes` | ลบไฟล์/โฟลเดอร์นั้นถาวร (`fs.rmSync`) — เงื่อนไข `confirm=yes` เหมือนกัน |

### 5.1 `archive` — รายละเอียด

- ปลายทาง: `workspace/_trash/backup-sweep/<date>/<path>` โดย `<path>` คือ path สัมพัทธ์เดิม (แทน `/` ด้วย path separator ของ OS ตอนสร้างจริง แต่ผลลัพธ์ log/feed ใช้ `/`) — **คงโครงสร้างโฟลเดอร์ย่อยไว้** ไม่ flatten ชื่อไฟล์ กันชนกันเวลามีไฟล์ชื่อซ้ำจากคนละโฟลเดอร์
- ชนกันเอง (archive path เดิมมีไฟล์ชื่อเดียวกันอยู่แล้วในวันเดียวกัน — เช่นสั่ง archive path เดิมสองครั้งในวันเดียว) → เติม `-2`, `-3`, ... ต่อท้ายก่อนนามสกุล ไม่ทับไฟล์เดิมในถังขยะเด็ดขาด
- ใช้ `fs.renameSync` (ย้ายจริง ไม่ copy) — ถ้าข้าม drive/volume แล้ว `EXDEV` ให้ fallback เป็น copy+unlink
- สำเร็จ → `ctx.broadcast({type:"plugin.event", plugin:"backup-sweep", kind:"archived", path, dest})` + `ctx.feed(...)` หนึ่งบรรทัด + บันทึกลง `ctx.dataDir/actions-log.json` (ใครสั่ง, เมื่อไหร่, path, dest) เผื่อย้อนดูว่าใครสั่ง archive อะไรไปบ้าง

### 5.2 `purge` — รายละเอียด

- ลบถาวร **ไม่ auto-archive ก่อน** (เป็นคำสั่งอิสระจาก `archive` — ถ้าอยากมีสำรองไว้ก่อนลบ ต้อง `archive` เองก่อนแล้วค่อย `purge` จากถังขยะทีหลัง คนละ call)
- เงื่อนไข path เดียวกับ archive (ต้องเป็นไฟล์/โฟลเดอร์ที่ยังตรงแพทเทิร์นสำรองอยู่จริงตอนนี้ — กันสั่ง purge มั่วชี้ไปไฟล์อื่นที่ไม่ใช่ backup)
- สำเร็จ → broadcast + feed + log เหมือน archive (kind:"purged")

### 5.3 ปฏิเสธคำสั่งทันที (ไม่แตะดิสก์เลย) เมื่อ

- `path` ไม่อยู่ใต้ 3 รากที่อนุญาต (`workspace/`, `daemon/`, `plugins/`) — กัน path traversal (`../../` ก็ปฏิเสธ, resolve เป็น absolute แล้วเช็คว่ายัง prefix ด้วยรากที่อนุญาตจริง)
- `path` ตกในโฟลเดอร์ต้องห้าม (`node_modules`, `.git`, `_trash`)
- `path` **ไม่ตรงแพทเทิร์นสำรอง** (§2) — เป็นไฟล์จริงธรรมดา ไม่ใช่ backup → ห้าม archive/purge เด็ดขาด (กันมือลื่นลบไฟล์จริง)
- ไม่มี `confirm=yes` (ต้องเป็น string `"yes"` เป๊ะ — `confirm=true`/`confirm=1` ไม่นับ)

---

## 6. ห้ามทำ / non-goals ของ M1–M2

- ห้ามแตะ core: ไม่มี route ไหนแก้ `daemon/*.js`, `daemon/*.json` (ที่ไม่ใช่ตัวไฟล์ backup เอง), godot, shell, cli
- ไม่ลบ/ย้ายไฟล์ใดๆ ใน `scan`/`status`/`list`/`diff` แม้แต่ไฟล์เดียว
- ไม่มี auto-archive/auto-purge ตอน boot หรือ schedule ใดๆ ใน M1/M2 (ต่างจาก Ship Board ที่โพสต์ feed ตอน boot ได้ — Backup Sweep ยังไม่ต้องมี boot hook จนกว่า CEO ขอ)
- ไม่ follow symlink, ไม่ recurse เข้า `node_modules`/`.git`/`_trash`
- M2 (Souta) ยังไม่ทำ `archive`/`purge` — ตามการ์ด M2 ทำแค่ `scan status list diff` ก่อน ของ M1 นี้เขียนสเปกไว้ให้ครบทั้ง 6 คำสั่งเผื่อ M3 ทำต่อ

---

## 7. Test matrix (ยึดไฟล์จริงในออฟฟิศเป็น fixture)

| # | เคส | Input | ผลที่คาดหวัง |
|---|---|---|---|
| TC-01 | trailing marker จับคู่ได้ | `daemon/wire-hooks-runtime.js.bak-20260920` | marker=`bak`, original=`daemon/wire-hooks-runtime.js` (มีอยู่จริง), diff.status = `identical`/`changed` ตามเนื้อจริง — **ต้องไม่ใช่ orphan** |
| TC-02 | infix marker `.old` จับคู่ได้ | `workspace/agents/oribe-souta/i18n-patch/p1.old.txt` | marker=`old`, original candidate = `.../p1.txt` — ยืนยันว่ามีจริงไหมตอนรัน แล้ว assert ตามผลจริง (ไม่ hardcode ผลถ้าไฟล์ original อาจไม่มี) |
| TC-03 | infix marker `.backup` จับคู่ได้ | `workspace/agents/meguro-rin/settings.backup.json` | marker=`backup`, original candidate = `workspace/agents/meguro-rin/settings.json` |
| TC-04 | marker `pre` (ต้องมี `-` ต่อ) | `daemon/daemon.log.pre-restart-20260920` | marker=`pre`, original=`daemon/daemon.log` |
| TC-05 | many-to-one: ไฟล์จริงหนึ่งไฟล์มีหลาย backup | `plugins/studio-lease/index.js` + 3 ไฟล์ `.bak-20260921-{m3session,pre016,pre017}` | `list` คืน 3 record แยกกัน ทุก record `original` ชี้ path เดียวกัน (`plugins/studio-lease/index.js`) |
| TC-06 | กำพร้าจริง (marker เจอ แต่ original ไม่มี) | สร้างไฟล์ทดสอบ `spec/fixtures/ghost.bak` (ไม่มี `spec/fixtures/ghost` อยู่) | `diff.status = "orphan"`, `original = null` |
| TC-07 | directory ว่างเปล่าตรงแพทเทิร์น | `plugins/.bak` | `kind="dir"`, marker=`bak`, original candidate = string ว่าง → orphan ทันทีตาม §3.4 โดยไม่ต้อง existsSync |
| TC-08 | directory ตรงแพทเทิร์นมี size รวม + diff N/A | `workspace/out/studio-lease-0.1.3-deployed-backup.bak-20260920-m21` | `kind="dir"`, `diff.status="dir"`, `sizeBytes` = ผลรวมไฟล์ข้างใน > 0, ไฟล์ข้างในไม่โผล่เป็น record แยก |
| TC-09 | false-positive ที่ตั้งใจปล่อยผ่าน (documented) | `workspace/out/antvoxel-v5-fix-20260919.md` | ตรง §2.2 (`date` marker), original candidate `antvoxel-v5-fix.md` ไม่มีจริง → ขึ้นเป็น `orphan` (ยืนยันว่าเป็นพฤติกรรมที่ตั้งใจตามหมายเหตุ §2.2 ไม่ใช่บั๊ก — เทสนี้ไว้กันไม่ให้ Souta "แก้" พฤติกรรมนี้เองโดยไม่ถาม) |
| TC-10 | ไม่นับซ้ำสองแพทเทิร์น | `daemon/daemon.log.pre-restart-20260920` | ต้องไม่ถูกนับอีกรอบด้วย §2.2 (ไม่ใช่ 2 record สำหรับไฟล์เดียว — นับครั้งเดียว marker=`pre`) |
| TC-11 | `.orig` ไม่รับ suffix ต่อท้าย | ไฟล์สมมติ `foo.txt.orig-2026` (ไม่มีจริงในออฟฟิศ, สร้างใน fixture) | **ไม่ตรง** แพทเทิร์น `.orig` (เพราะ orig ห้ามมี `-xxx` ต่อ) — แต่ยังตรวจ §2.2 ถ้ารูปแบบเข้า `*-YYYYMMDD` ไหม (กรณีนี้ไม่เข้าเพราะ `2026` ไม่ใช่ 8 หลัก) → ไม่จับเป็น backup เลย |
| TC-12 | โฟลเดอร์ต้องห้ามถูกข้าม | สร้าง `spec/fixtures/node_modules/pkg/index.js.bak` (fixture) | `scan`/`list` ไม่เห็น record นี้เลย |
| TC-13 | group แบ่งถูกต้องครบ 4 ประเภท | `daemon/server.js.bak-20260919-i18n`, `plugins/studio-lease/index.js.bak-...`, `workspace/projects/Studio Lease/index.js.bak-20260921-m3session`, `workspace/agents/meguro-rin/settings.backup.json` | group ตามลำดับ: `daemon`, `ปลั๊กอิน: studio-lease`, `โปรเจกต์: Studio Lease`, `อื่นๆ: agents/meguro-rin` |
| TC-14 | `archive` ไม่มี `confirm=yes` → ไม่ทำอะไร | `archive path=daemon/wire-hooks-runtime.js.bak-20260920` (ไม่ใส่ confirm) | ตอบ `ok:false`, ไฟล์ยังอยู่ที่เดิมเป๊ะ (mtime/size ไม่เปลี่ยน), ไม่มี entry ใหม่ใน `_trash/` |
| TC-15 | `archive confirm=yes` ย้ายจริงและกันชนกัน | archive fixture 2 ครั้งในวันเดียวกัน (path ปลายทางชนกัน) | ครั้งแรกย้ายสำเร็จไป `_trash/backup-sweep/<date>/<path>`, ครั้งที่สอง (ไฟล์ fixture ใหม่ชื่อเดิม) ได้ปลายทาง `..-2.<ext>` ไม่ทับไฟล์แรก |
| TC-16 | `purge`/`archive` ปฏิเสธไฟล์ที่ไม่ใช่ backup | `archive path=daemon/server.js confirm=yes` (ไฟล์จริง ไม่ใช่ backup) | `ok:false`, msg บอกชัดว่าไม่ใช่ backup file, **ไฟล์ `server.js` ต้องไม่ถูกแตะเด็ดขาด** |
| TC-17 | path traversal ถูกกันไว้ | `diff path=../../../etc/passwd` หรือ `path=daemon/../../secrets.txt` | `ok:false` ทันที ไม่ resolve ออกนอก 3 รากที่อนุญาต |
| TC-18 | `diff` บนไฟล์เหมือนกันเป๊ะ | copy ไฟล์จริงไปตั้งชื่อ `.bak` โดยไม่แก้อะไร (fixture) | `diff.status = "identical"` |
| TC-19 (REG-01) | component[0] ต้องไม่ถูกตรวจเป็น marker | `spec/backup-sweep-spec.md`, `old-notes.txt`, `pre-flight.md`, `bak-2026.log` (ชื่อไฟล์ขึ้นต้นด้วย marker แต่ไม่มี `.` คั่นก่อนคำนั้น) | ไล่ scan ต้องหยุดที่ `i >= 1` — ทั้ง 4 ไฟล์นี้**ไม่ถูกนับเป็น backup/กำพร้า**เลย (regression กันบั๊กที่ทำให้ proof test นับได้ 12 แทน 11 ตอน M2) |

**Fixture ที่ต้องเตรียมก่อนรันเทส** (ไม่ใช้ไฟล์จริงในออฟฟิศเป็นตัวเขียนทับ — ใช้โฟลเดอร์ `spec/fixtures/` ในโปรเจกต์นี้เองสำหรับเคสที่ต้อง archive/purge หรือไฟล์ที่ยังไม่มีจริง เช่น TC-06, TC-11, TC-12, TC-14, TC-15, TC-16 บางส่วน, TC-18) ส่วนเคสที่อ้างไฟล์จริงของออฟฟิศ (TC-01,02,03,04,05,07,08,09,10,13) เป็น **read-only assertions เท่านั้น** ห้ามเทสไหนไป archive/purge ไฟล์จริงของออฟฟิศโดยเด็ดขาด — ทุกเทสที่ทำลายไฟล์ (archive/purge) ต้องชี้เข้า `spec/fixtures/` ที่สร้างขึ้นเพื่อเทสเท่านั้น

---

## 8. หมายเหตุถึง Souta (M2)

- อ่าน §2.1 ให้ครบก่อนเขียน regex — อัลกอริทึม component-split ตัดปัญหาที่ regex เดี่ยวๆ ทำไม่ได้ (ดูตัวอย่าง `settings.backup.json` ที่ marker อยู่ตรงกลาง ไม่ใช่ท้ายสุด)
- baseline README บอก "12 ใน workspace + 4 ใน daemon" — วันนี้ตอนเขียนสเปกนับได้จริง **14 ใน workspace + 4 ใน daemon** (เพิ่มมา 2 ไฟล์ระหว่าง 20-22 ก.ย. เช่น `settings.backup.json` ที่ mtime 20 ก.ย.) ตัวเลขขยับได้ตามธรรมชาติ ไม่ใช่ baseline ตายตัว — M2 proof ควรเทียบกับ `Get-ChildItem` ณ เวลารันจริง ไม่ใช่เลข 12/4 ตายตัวจาก README
- §2.2 (จุดเสี่ยง false positive) เป็นการตัดสินใจที่ผูกกับการ์ดนี้ ไม่ใช่ที่ Souta ต้อง "แก้ให้ฉลาดขึ้น" เอง — ถ้าจะเปลี่ยนพฤติกรรมต้องถาม CEO ก่อน (ตาม TC-09)
