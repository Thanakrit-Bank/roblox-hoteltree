# M4 — deploy `studio-save-guard` 0.2.1 + live scan (หลักฐาน)

การ์ด **wmubpnz2ho** (M4) · ทำต่อจาก **wmuch59138** (0.2.1 logscan fix) ในรันเดียว
ผู้ทำ: oribe-souta · session `s1790069565016` · 22 ก.ย. 2026 · 09:38–09:55Z

---

## 0. สรุปบรรทัดเดียว

0.2.1 ขึ้นของจริงแล้ว (`GET /plugins` → `studio-save-guard@0.2.1` + คำสั่ง `scan`),
คำสั่งเดิม `save/status/history` ตอบเหมือน 0.1.0 ทุกฟิลด์ (ประวัติ 6 รอบครบ รวม
`ssg_1790068941376` ของ Rin), live scan อ่านอย่างเดียว 1 รอบบน `136109169657302` เสร็จใน
**2:14** เดิน 38,110 instance, hook-integrity-watchdog ยัง `ok:true`, ไม่ได้ restart daemon
ไม่ได้ Play/Save/Publish ไม่ได้ commit

## 1. ก่อนแตะของจริง

| ข้อ | ผล |
|---|---|
| peer session ที่ถือการ์ดใบเดียวกัน | `ListAgents` → ไม่มี (ตอนเริ่ม) |
| ของที่รันอยู่ = baseline v0.1.0 จริงไหม | sha256 ของ `index.js` / `plugin.json` / `panel.html` ที่ deploy อยู่ **ตรงกับ** `tests/baseline-v0.1.0-*` ทั้งสามไฟล์ (`26a1e1d4be97e4f8` / `2f67d255ee2bb56d` / `3445c738a7024368`) ⇒ ไม่มีใครแก้ตัวจริงหลัง M2 |
| suite ก่อน deploy | `npm test` → **94/94 pass** (91 เดิม + 3 ใหม่ของ 0.2.1) — `out/test-run-021.txt` |
| Studio | `list_roblox_studios` → `ต้นไม้เก่าเเก่ เเละ โรงเเรม (placeId: 136109169657302)` · `get_studio_state` → **Edit** |
| studio-lease | ว่าง (Rin คืนไปแล้ว 09:24Z) → acquire `l_45842095e04c` studioId `default` reason `wmubpnz2ho` session `s1790069565016` ttl 1500s |

## 2. Backup

```
backup/studio-save-guard.bak-20260922-pre021/    (1.8 MB, 14 ไฟล์ รวม data/ เดิม)
```

**ตั้งใจวางไว้ในโฟลเดอร์โปรเจกต์ ไม่ใช่ `app/plugins/studio-save-guard.bak-...`** — daemon
สแกนทุกโฟลเดอร์ใต้ `app/plugins/` แล้วโหลดตัวที่มี `plugin.json` วาง backup ไว้ที่นั่นจะกลาย
เป็นปลั๊กอิน id ซ้ำทันทีตอน reload (ยืนยันว่าไม่ซ้ำ: reload ตอบ `loaded: 9` เท่าเดิม)

## 3. Copy + reload

- `cp -r plugin/. app/plugins/studio-save-guard/` — ไม่แตะ `data/`:
  `data/history.json` sha256 `aaf8b6cd…bde930` **เท่ากันก่อน/หลัง** และ `data/*.png` เดิมอยู่ครบ
- อ่านไฟล์ที่ติดตั้งกลับมา (ไม่เชื่อคำสั่ง copy): `plugin.json` บรรทัด 4 = `"version": "0.2.1"`,
  `lib/logscan.js` บรรทัด 28 = `noChanges: /\[FLog::(?:Creator)?Output\]\s+No changes to the place detected\.\s*Did not save\./`
- sha256 **source = installed** ทั้ง 9 ไฟล์รันไทม์ (`index.js`, `plugin.json`, `panel.html`,
  `lib/{guard,logscan,scan,scanner,scanjob}.js`, `luau/health-scan.lua`)
- `POST /plugins/reload -H "x-bagidea-ui: 1"` → `{"ok":true,"loaded":9}` — **ไม่ restart daemon**
- `GET /plugins` → `studio-save-guard@0.2.1` · commands `save,status,history,capture,scan,scan-status,scan-history`
  (ก่อน deploy: `0.1.0` · `save,status,history,capture`)

## 4. คำสั่งเดิมยังตอบเหมือน 0.1.0

| ตรวจ | ก่อน (0.1.0) | หลัง (0.2.1) |
|---|---|---|
| `status` runs / saved / failed / dryRuns | 6 / 3 / 2 / 1 | **6 / 3 / 2 / 1** |
| `status` busy · menuItem · scripts | null · Save to Roblox · save+outputGrep+capture ครบ | เท่าเดิม (dir ชี้ไป `app/plugins/studio-save-guard/scripts`) |
| `status` lastRun | `ssg_1790068941376_9cazm` reason `timeout` | เท่าเดิม |
| `history` (limit=50) | 6 รอบ | **6 รอบ · ทุก id เดิมอยู่ครบ · เทียบ JSON ทั้งก้อนแล้วเท่ากันเป๊ะ** |
| `ssg_1790068941376` (timeout ของ Rin) | มี | **ยังมี** |

ไฟล์ดิบ: `out/m4/status-before.json` / `status-after.json` / `history-before.json` / `history-after.json` / `plugins-before.json` / `plugins-after.json`

> ไม่ได้เรียก `save` ของจริงเลย (การ์ดห้าม Save) — และไม่เรียกแม้แบบ `dryRun` เพราะรอบนี้ผมถือ
> lease อยู่ ความเสี่ยงที่พารามิเตอร์ผิดแล้วกดเมนูจริงไม่คุ้มกับหลักฐานที่ได้เพิ่ม
> ตัวที่พิสูจน์ว่าเส้น `save` ยังทำงานคือ 94 เทสในโปรเจกต์ (รวมด่าน lease/UIA/log ทุกกรณี)

## 5. Live scan 1 รอบ (อ่านอย่างเดียว)

`scan place=136109169657302` → `scan_20260922_094541` · queued 09:45:41Z · เสร็จ 09:47:55Z ·
**133,889 ms (2:14)** · scope `Workspace,ReplicatedStorage,ServerStorage,StarterPack`

| กลุ่ม | ตัวเลข |
|---|---|
| เดินต้นไม้ | 38,110 instance · `truncated: true` (ชนเพดานของรอบสแกน) |
| ชื่อซ้ำ | **3,952 ชิ้น · 222 ชื่อ** — path จริงทั้งหมด เช่น `Workspace.Model.Part` ×381, `Workspace.Union` ×286, `Workspace.Model.Model.Part` ×240, `ReplicatedStorage.RoomModels.ห้องพักธรรมดา-1.พุ่มดอกไม้.ดอกไม้.Union` ×168 (ชื่อไทยไม่เพี้ยน) |
| ควร anchor แต่ไม่ anchor | **2 ชิ้น** จาก 38,110 · ยกเว้นไป 126 ชิ้น · ทั้งคู่เป็นชิ้นลอยใต้ Workspace: `Workspace.Part` (Part), `Workspace.Union` (UnionOperation) |
| เซฟจริงหรือยัง | `lastSavedAt: null` · `pendingPublishCount: 0` · log ที่ใช้ตัดสิน `0.739.0.7390687_20260922T091130Z_Studio_707F3_last.log` |

ผลเต็ม: `app/plugins/studio-save-guard/data/scans/scan_20260922_094541.json` (284 KB) ·
ดัชนี `data/scans/history.json` · ไม่มีการแก้อะไรในเพลส ไม่ Play ไม่ Save ไม่ Publish
(ด่าน Edit-mode อยู่ทั้งใน prompt ของเทิร์นที่ยืม และใน chunk เอง `RunService:IsRunning()`)

### ต่างจากที่การ์ดคาดไว้ 2 จุด — ทั้งคู่ไม่ใช่ผลของ deploy

1. **ไม่ anchor = 2 ไม่ใช่ ≈1** · เป็นแผ่นทดสอบที่ลอยอยู่ใต้ Workspace ตรงๆ 2 ชิ้น
   (`Workspace.Part`, `Workspace.Union`) — เพลสถูกแก้ต่อหลัง audit 21 ก.ย. ตัวเลขนี้จึงขยับได้เอง
   ไม่ได้แปลว่าตัวตรวจเปลี่ยนพฤติกรรม
2. **save-proof อ่านการเซฟ 21 ก.ย. 16:51Z ไม่ได้** · การ์ดคาดว่าจะเห็น แต่ Studio ถูกเปิดใหม่
   09:11Z วันนี้ ⇒ `*_last.log` เป็นไฟล์ใหม่ (`…20260922T091130Z…`) ที่ยังไม่มีบรรทัด
   `Saved new changes` เลย บรรทัดของ 21 ก.ย. อยู่ในไฟล์ `…20260921T123208Z…` ที่ scan ไม่ได้อ่าน
   ⇒ `lastSavedAt: null` คือคำตอบที่ **ถูก** ตามกฎ "หลักฐานต้องมาจาก log ที่ใช้อยู่" (spec §1.4)
   แต่ข้อความบนแผงอ่านเหมือน "ยังไม่เคยเซฟ" ทั้งที่ประวัติของปลั๊กอินเองมีรอบ
   `ssg_1790009438521` saved 21 ก.ย. 16:50Z อยู่ → **ข้อเสนอ 0.2.2**: ให้ save-proof ถอย
   ไปอ่าน `data/history.json` ของตัวเอง (หรือไฟล์ log ก่อนหน้า) เมื่อ log ปัจจุบันไม่มีหลักฐาน
   แล้วบอกให้ชัดว่า "ไม่มีในไฟล์นี้" ≠ "ไม่เคยเซฟ" — ยังไม่ทำในการ์ดนี้ (นอกขอบเขต M4)

## 6. ภาพแท็บ Health Scan (ผลจริง)

`out/m4/panel-health-m4.png` — เห็นครบ v0.2.1 · สแกนเสร็จ 02:14 · 38,110 ชิ้น (ตัดที่เพดาน) ·
ชื่อซ้ำ 3,952 · ไม่ anchor 2 (ยกเว้น 126) · การ์ด "เซฟจริงหรือยัง" สถานะ "ยังไม่เซฟ"

ถ่ายด้วย `tests/panel-shot-live.js` (สร้างใหม่ในการ์ดนี้): headless Edge + proxy บางๆ บน
พอร์ตชั่วคราวที่ยิงต่อไป daemon จริง 8787 — ต้องมี proxy เพราะแท็บเลือกจาก `localStorage`
ของ origin เดียวกัน และสคริปต์ที่ต่อท้าย panel ทำแค่ "กดหุบการ์ดชื่อซ้ำ" ให้เห็นครบสามการ์ด
ในภาพเดียว **ตัวเลขทุกตัวมาจาก `/plugin/studio-save-guard/state` ของ daemon จริง**
เซิร์ฟเวอร์ชั่วคราวปิดทิ้งทุกทางออก ไม่มีโปรเซสค้าง

## 7. Hook Integrity Watchdog

`POST /plugin/hook-integrity-watchdog/cmd {"cmd":"check"}` (หลัง deploy + reload)

```json
{ "ok": true, "reason": "ok", "missing": [], "missingFiles": [], "reordered": null, "mismatch": [] }
```

ไฟล์ดิบ: `out/m4/watchdog-check.json`

## 8. ของที่ไม่ได้ทำ (ตามข้อห้ามของการ์ด)

restart daemon · Play · Save · Publish · commit · แก้อะไรในเพลส — ไม่มีข้อไหนเกิดขึ้น
lease `l_45842095e04c` คืนตอนจบด้วย **leaseId** (ไม่ใช่ `agent=` ซึ่งจะดึง lease ของ session อื่นหลุด)

## 9. ถ้าต้องถอย (ยังไม่ต้องใช้)

```bash
cd "workspace/projects/Studio Build Health Panel _ต่อยอด Save Guard_"
cp -r backup/studio-save-guard.bak-20260922-pre021/. \
      "../../../plugins/studio-save-guard/"
curl -s -X POST http://127.0.0.1:8787/plugins/reload -H "x-bagidea-ui: 1"
```
(ไฟล์ของ 0.2.0/0.2.1 ที่ 0.1.0 ไม่มี — `lib/scan*.js`, `luau/`, `config/`, `CHANGELOG.md` —
ต้องลบทิ้งด้วยถ้าจะให้เหมือนเดิมเป๊ะ; ตัว `data/` ไม่ต้องคืน มันไม่เคยถูกแตะ)
