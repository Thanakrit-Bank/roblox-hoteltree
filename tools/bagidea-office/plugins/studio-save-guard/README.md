# 💾 Studio Save Guard — plugin (v0.2.1)

> 0.2.1 (22 ก.ย. 2026): `logscan` รู้จักบรรทัด No changes ช่อง `[FLog::CreatorOutput]` ของ Studio 0.739 จึงตอบ `no-changes` ทันที ไม่รอจน timeout — ดู [`CHANGELOG.md`](./CHANGELOG.md)

โค้ดจริงของปลั๊กอิน ตามสัญญาใน [`../docs/spec.md`](../docs/spec.md)
โฟลเดอร์นี้คือต้นทาง — ตัวที่รันจริงคือสำเนาที่ `app/plugins/studio-save-guard/` (deploy ตอน M4,
หลักฐานการเซฟจริงอยู่ที่ [`../docs/proof-m4.md`](../docs/proof-m4.md)) แก้ที่นี่แล้วต้อง copy ทับ
แล้ว `POST /plugins/reload` เสมอ ห้าม restart daemon

```
plugin/
  plugin.json          manifest + คำสั่งที่เอเจนต์เรียกได้ (save / status / history / capture)
  index.js             ต่อของจริง: PowerShell, ดิสก์, HTTP ไป studio-lease + ship-board
  panel.html           หน้าจอ (ธีมมืดของออฟฟิศ) — ดูสถานะ/ประวัติ + ปุ่ม dry-run
  lib/guard.js         แกนกลาง ฉีด dependency ทั้งหมด → เทสรันได้โดยไม่ต้องมี Studio
  lib/logscan.js       อ่านหลักฐานการเซฟจาก log ของ Studio
  lib/tailreader.js    อ่าน log แบบต่อท้าย (ไฟล์จริงโตได้ถึง ~28 MB)
  scripts/*.ps1        UIA: กดเมนู / อ่าน Output pane / ถ่ายภาพหน้าต่าง
```

เทสอยู่นอกโฟลเดอร์นี้ที่ `../tests/` (สกิล deploy ระบุว่า copy เฉพาะไฟล์ของปลั๊กอิน
ไปที่ `app/plugins/<id>/` — `tests/` ไม่ต้องไปด้วย)

```bash
node --test tests/guard.test.js tests/plugin.test.js     # 36 เคส ไม่ต้องมี Studio
```

## เงื่อนไข "เซฟแล้วจริง"

หลักฐานเดียวที่นับคือบรรทัดนี้ใน `%LOCALAPPDATA%\Roblox\logs\*_Studio_*_last.log`
ที่ถูกเขียน **หลังจาก** ความยาวไฟล์ ณ ตอนกด (นับได้ 1 บรรทัดพอดี):

```
[FLog::CreatorOutput] Saved new changes in "<ชื่อเพลส>" to Roblox.
```

เก็บเป็นหลักฐานประกอบ (ไม่ใช้ตัดสิน ตาม spec §1.4): `publishType=2`,
`StudioSavePlaceToCloud: <ms>ms` — ขาดไปจะขึ้นธง `corroborated:false`

กรณีที่ถือว่า **พิสูจน์ไม่ได้** (ไม่ใช่ผ่าน) และไม่มีการจดลง ship-board:

| reason | เกิดเมื่อ |
|---|---|
| `held-by-other` / `no-lease` / `lease-unreachable` | ด่าน studio-lease ไม่ผ่าน (409) |
| `uia-failed` | กดเมนูไม่ติดครบ retries+1 ครั้ง |
| `timeout` | หมดเวลารอบรรทัดหลักฐาน — แนบ `outputCapture` จาก Output pane มาด้วย |
| `no-changes` | Studio ตอบ `No changes to the place detected. Did not save.` — ทั้งช่อง `[FLog::Output]` และ `[FLog::CreatorOutput]` (0.2.1) |
| `double-save` | มีบรรทัด Saved new changes มากกว่า 1 ในรอบเดียว |
| `studio-error` | Studio บอกเองว่า commit/save ล้ม |
| `log-rotated` | ไฟล์ log สั้นลงระหว่างรอ — หลักฐานหาย |
| `busy` | มี save ของรอบอื่นค้างอยู่ |

> ข้อความจริงของกรณี "ไม่มีอะไรเปลี่ยน" ที่ spec §1.4 (D6) สั่งให้เก็บตัวอย่างระหว่าง M2:
> `2026-05-24T14:17:15.353Z,3518.353760,5088,6 [FLog::Output] No changes to the place detected. Did not save.`
>
> และบรรทัดจริงจากรอบ `ssg_1790068941376` ที่ทำให้ต้องแก้เป็น 0.2.1:
>
> `2026-09-22T09:22:23.153Z,652.153259,a140,6,Info [FLog::CreatorOutput] No changes to the place detected. Did not save.`

## ห้ามเด็ดขาด (บังคับด้วยเทส ไม่ใช่แค่เขียนไว้)

ไม่มี SendKeys · ไม่แตะ "Publish to Roblox" (จับชื่อแบบตรงตัวชื่อเดียว) · ไม่สั่ง Play ·
ไม่ restart daemon · ไม่เขียนอะไรนอกโฟลเดอร์ปลั๊กอินกับ `data/` ของตัวเอง
— ดูเทส 26/27/28 ใน `../tests/plugin.test.js`
