# 🩺 Health Panel M3 — acceptance ของ M2 (Souta)

การ์ด `wmubpmesom` · ผู้ตรวจ: Meguro Rin · 2026-09-22
อ้างอิง: `docs/spec.md` (Rin, M1) · `docs/test-plan.md` (Rin, M1) · `out/hp_m2_souta.md` (Souta, M2)

**ผลรวม: PASS** — offline suite ตรงกับที่ Souta รายงาน, โค้ดจริงตรงกับ spec ทุกข้อ,
ไม่มี blocking finding. §H (live round) **ไม่ได้ทำในรอบนี้** — ดูเหตุผลในข้อ 3.

---

## 1. offline suite — รันเอง เทียบกับ `out/hp_m2_souta.md`

```
$ npm test
...
tests 91
pass 91
fail 0
cancelled 0
skipped 0
todo 0
```

ตรงกับที่ Souta รายงานเป๊ะ: **91/91** (เดิม 41 + ใหม่ 50). `npm run test:old` (41 ตัว) และ
`npm run test:new` (50 ตัว) ก็ผ่านครบเมื่อแยกรัน — แท็บเซฟเดิมไม่พัง (ดูข้อ 4). ไฟล์เทสทั้ง 9
ไฟล์ตรงกับที่ `package.json`/`hp_m2_souta.md` ระบุไว้ ไม่มีไฟล์เทสหาย ไม่มีไฟล์เทสที่ไม่ได้รายงาน

**PASS**

## 2. spec.md ทีละข้อ เทียบโค้ดจริงใน `plugin/`

| ข้อ spec | ตรวจยังไง | ผล |
|---|---|---|
| §0 ยืมเทิร์นเอเจนต์, read-only, timeout 6 นาที | `plugin/lib/scanjob.js` (`buildLuauChunk`/`buildPrompt`/`pickAgent`/`SCAN_TIMEOUT_MS=6*60*1000`) + `plugin/lib/scanner.js` (ลำดับ borrow→attach→walk→dup→anchor→savelog→done) + `plugin/index.js:190-222` (`runTurn` ผ่าน `ctx.runClaude`, ไม่ใช่ MCP client ของปลั๊กอินเอง) | **PASS** |
| §0.4 ไม่ต้องถือ lease สำหรับสแกน | เทส A5 + static check ว่าไม่มีการเรียก studio-lease ในเส้นทาง scan เลย; `index.js` route `scan`/`scan-status`/`scan-history` ไม่มี `leaseStatus` เกี่ยวข้อง | **PASS** |
| §1 กติกาชื่อซ้ำ (parent เดียวกันโดยตรง, ข้ามทุก class, ไม่ยกเว้นชื่อธรรมดา, ยกเว้นเฉพาะ `#เลข` และ `Terrain`) | `plugin/lib/scan.js:70-90` (`findDuplicateNames`) นับตรงตาม parent+name เป๊ะ, ไม่มี special-case สำหรับชื่อสั้น; `plugin/config/exclude-names.default.json` = `["/#[0-9]+/", "Terrain"]` — array ล้วนตาม spec | **PASS** |
| §1 exclude list เป็น config ไม่ hardcode | `index.js:143-160` (`seedConfig`/`loadScanConfig`) อ่านจาก `data/exclude-names.json` สดทุกรอบ, seed จาก `config/*.default.json` ครั้งแรกครั้งเดียวเท่านั้น (ของที่ผู้ใช้แก้ไม่ถูกเขียนทับ) | **PASS** |
| §2 กติกา anchor (4 หมวด CEO, HumanoidRootPart ต้องรายงานเสมอ, ไม่มี attribute/constraint escape hatch) | `plugin/lib/scan.js:38-67` (`compileAnchorExcludes`) — หมวด a (`humanoidRig`+`exceptNames`), b (`AntVoxel_BagIdea_V3` prefix), c (`FlyingCarpet.Handle` exact path), d (`livePlayerOwned`) ตรงกับตาราง spec §2 ทุกช่อง; grep ทั้งโปรเจกต์ไม่พบ `hp_ignore_anchor` หรือ `WeldConstraint`/`Motor6D`/`HingeConstraint` เลยสักที่ (เทส C9 คุมซ้ำอีกชั้น) | **PASS** |
| §2 anchor-exclude เป็น config, default ไม่มี 2 รายการที่ CEO ถอดไปแล้ว | `plugin/config/anchor-exclude.default.json` มี `pathPrefixes`/`exactPaths` แค่ 2 รายการตาม spec และมีบล็อก `removedOn20260921` เตือนไว้ชัดว่าอย่าใส่กลับ — ไม่มี "แผ่นทดสอบของ CEO" หรือ `ServerStorage._Backup_Before_DropSystem_20260910` ในลิสต์จริง | **PASS** |
| §3 save-proof reuse `logscan.js`/`tailreader.js` เดิม, ไม่กดเซฟ | sha256 ของ `plugin/lib/guard.js`, `lib/logscan.js`, `lib/tailreader.js`, `scripts/uia_*.ps1` ตรงกับไฟล์ที่ deploy อยู่จริงใน `app/plugins/studio-save-guard/` **เป๊ะทุกไบต์** (คำสั่ง sha256sum เทียบคู่ — ดูรายละเอียดท้ายเอกสาร); `plugin/lib/scan.js` เรียก `scanLog()` อย่างเดียว ไม่มี `invoke()`/`uia_save.ps1` ในเส้นทาง scan | **PASS** |
| §3.4 `editsSinceLastSave` ตอบ `unknown` เมื่อไม่รู้ | `plugin/lib/scan.js:130-141` (`editsSinceLastSave`) คืน `"unknown"` ทันทีถ้าไม่มี `lastSavedAt`/`fingerprint` หรือไม่มี snapshot ก่อนเวลาเซฟใน history — ไม่มีการเดาจาก mtime ที่ไหนเลย | **PASS** |
| §4 รูปทรงผล + `data/scans/<id>.json` + history แบบสรุปเท่านั้น | `plugin/lib/scan.js:172-214` (`analyze`/`summaryOf`) คีย์ครบตาม spec §4 เป๊ะ (`id/at/place/scope/duplicateNames/unanchored/unanchoredExcludedCount/saveProof/truncated/durationMs`); `summaryOf` ไม่มี `paths` เลย (เทส E2 grep ยืนยัน) | **PASS** |
| §5 forbidden: `SavePlace`/`PublishPlace`/`SendKeys`/`MainWindowHandle` ต้องไม่อยู่ในโค้ดจริงของ scan | grep ทั้ง `plugin/` หาทั้ง 4 คำ (+ `SaveToRoblox`/`DataModel:Save`/`SaveAs`/`:Save(`) — เจอเฉพาะใน (ก) `lib/scanjob.js`'s `FORBIDDEN` regex array ที่มีไว้ **ตรวจจับ** คำเหล่านี้ก่อนส่ง ไม่ใช่เรียกมัน (ข) คอมเมนต์อธิบาย/README/plugin.json description (ค) ไฟล์ save-guard เดิมที่ยืมมาใช้ (`lib/guard.js`, `lib/logscan.js`, `scripts/uia_*.ps1`) ซึ่งเป็นเส้นทาง `save` เดิม ไม่ใช่เส้นทาง `scan` — **ไม่มีการเรียกจริงในเส้นทาง scan เลยสักจุด** | **PASS** |
| §5 ไม่แตะ `daemon/*` หรือ `app/plugins/studio-save-guard/*` | sha256 เทียบแล้วตรงเป๊ะ (ดูข้างบน); ไม่มีไฟล์ไหนใน `plugin/` อ้างถึง path `daemon/` | **PASS** |

**assertReadOnly token list**: spec §0.1/§5 ระบุ 8 โทเคนหลัก (`SavePlace`, `PublishPlace`,
`SaveToRoblox`, `:Save(`, `SaveAs`, `DataModel:Save`, `StartPlay`/`:Play(`) — เทส A4 ยืนยันครบ
8 ตัวจริง Souta เติมอีก 4 ตัวเป็นการป้องกันเกิน (`save_place`/`publish_place` ตัวพิมพ์เล็ก,
`start_stop_play`, `Run()`) ตรวจแล้วไม่ก่อ false positive กับ `health-scan.lua` จริง (A2 ผ่าน,
`RunService:IsRunning()` ไม่ชนกับ `/\bRun\s*\(\s*\)/` เพราะไม่มี word boundary ระหว่าง `Is` กับ
`Run`) — **รับได้ ไม่เกินขอบเขต**

## 3. §H live round — **ไม่ได้ทำ ตามคำสั่งการ์ดรอบนี้**

`docs/milestones.md` เขียนไว้ตอน M1 ว่า M3 ควรมีการยืนยัน live round ด้วย แต่การ์ด `wmubpmesom`
ที่ Shino มอบหมายจริงสำหรับรอบนี้ระบุชัดว่า **ห้ามเปิด Studio**. คำสั่งของการ์ดที่ได้รับมอบหมาย
ล่าสุดมีผลเหนือแผนเดิมใน milestones.md จึงไม่เปิด Studio ไม่รัน live scan ในรอบนี้

ผลกระทบ: การยืนยัน "ตัวเลขจริงบนเพลส 136109169657302 ตรงกับ baseline หลังแก้ 2026-09-21"
(ชื่อซ้ำ Dummy ×14, unanchored ≈1, lastSavedAt ตรง log) **ยังไม่ถูกพิสูจน์ในรอบนี้** — เป็นเรื่อง
ที่ต้องทำก่อนหรือระหว่าง M4 (deploy) เพราะ M4 เองก็ต้อง "live read-only scan บน
136109169657302 เป็นหลักฐานการ deploy" อยู่แล้วตาม milestones.md — ไม่ใช่ blocking finding
ของ M3 นี้ เพราะไม่มีอะไรใน spec/test-plan ที่พิสูจน์ไม่ได้แบบ offline บ่งชี้ว่าโค้ดผิด

## 4. แท็บเซฟเดิมยังทำงาน

- `npm run test:old` → 41/41 ผ่าน (เทสชุดเดิมของ Save Guard v0.1.0 ไม่ถูกแก้เลย)
- `hp-g-regression.test.js` (G1–G5) ผ่านครบ: คำสั่งเดิม 4 ตัว (`save`/`status`/`history`/`capture`)
  ยังประกาศเหมือนเดิม, `index.js` เดินเส้นทางเดิมครบ, route `/state` คีย์เดิมครบ + ของใหม่ต่อท้าย,
  `panel.html` แท็บเซฟเดิมมี id ครบ (`s-saved`, `s-failed`, `s-dry`, `s-log`, `k-menu`, `k-log`,
  `k-scripts`, `k-busy`, `runs`, `agent`, `place`, `dry`, `refresh`, `#log`) — อ่านโค้ดจริงยืนยัน
  ตรงกับ baseline v0.1.0 ทุกจุด, ไฟล์ที่ยืมมาใช้ (`guard.js`/`logscan.js`/`tailreader.js`) ไบต์ต่อไบต์
  เท่ากับที่ deploy อยู่จริง (sha256 ตรง)

**PASS**

## 5. เทียบกับ `docs/panel-design.md` (Kaede/Souta)

อ่าน `panel-design.md` (ฉบับที่ Souta แก้แล้วให้ตรง spec ตาม `out/hp_m2_souta.md` §1) เทียบกับ
`plugin/panel.html` จริง — โครงสร้างตรงกันทุกจุดสำคัญ: แท็บ 2 ปุ่ม + `localStorage["ssg.tab"]`,
แถวสั่งงานไม่ disable เพราะ lease, การ์ดสถานะ 3 บรรทัด + progress bar, กติกา 3 ชั้น
(group by top-level model → 50 แรก → ปุ่ม "แสดงเพิ่มอีก 200"), ปุ่ม copy/copy-all/copy-as-luau,
ตาราง `COPY` ก้อนเดียวไม่กระจาย hardcode, กลุ่ม (c) เป็น key-value ไม่ใช่ list พร้อมบรรทัดหลักฐานดิบ
`<code class="ev">`. ปุ่ม "คัดลอกเป็น Luau" คัดลอกโค้ดที่มีแต่ `print(p)` ไม่รันเอง — ไม่นับเป็น
เส้นทางเขียนจริง (ตอบคำถามข้อ 6 ด้านล่างด้วย)

**PASS**

## 6. ชี้ขาดคำถามค้าง 8 ข้อจาก `out/hp_m2_souta.md` §5

| # | คำถาม | คำตอบ |
|---|---|---|
| 1 | `data/scans/history.json` แทน `data/history.json` | **รับได้** — เหตุผลชนกับ history เดิมของแท็บเซฟถูกต้อง, เนื้อในยังเป็นสรุปอย่างเดียวตาม §4 (E2 ยืนยัน) ไม่ต้องเปลี่ยนชื่ออีก |
| 2 | ตัด lease queue ออกจากเส้นทาง scan ทั้งหมด | **รับได้** — ตรงตาม spec §0.4 ตัวอักษรต่อตัวอักษร: "a lease is for driving/changing Studio, and scan changes nothing" ไม่ต้องมีคิว lease ใดๆ |
| 3 | `assertReadOnly` เติมโทเคนเกินจาก save-preview-gate (`save_place`/`publish_place`/`start_stop_play`/`Run()`) | **เกินเล็กน้อยแบบตั้งใจ รับได้** — ไม่ก่อ false positive กับ chunk จริง (ตรวจแล้ว ดูข้อ 2 ด้านบน), เป็นการป้องกันเพิ่มไม่ใช่การขาด ไม่ต้องแก้ |
| 4 | ด่าน Play อยู่ในเทิร์นที่ยืม ไม่ใช่ในปลั๊กอิน | **รับได้ตามที่ทำ** — spec §0.4 เขียนไว้แบบนี้เป๊ะอยู่แล้ว ("the borrowed turn calls get_studio_state first") ปลั๊กอินไม่มี MCP client ของตัวเอง (ข้อจำกัดเดียวกับ save-preview-gate) จึงทำแบบอื่นไม่ได้โดยไม่คิดกลไกใหม่ที่ไม่มีใครสั่ง — ด่านสองชั้น (prompt สั่งเช็คก่อน + chunk เองก็ error ถ้า `RunService:IsRunning()`) เกินความต้องการขั้นต่ำของ spec ด้วยซ้ำ |
| 5 | คีย์เสริม `unanchoredExcludedBy` ที่ไม่มีใน spec §4 | **เก็บไว้ได้** — เป็นคีย์เสริมไม่ทำให้คีย์บังคับหาย (เทส E1 เช็ค `hasOwnProperty` ของคีย์บังคับเท่านั้น ไม่ใช่ deepEqual ทั้งอ็อบเจกต์) มีประโยชน์จริงตอนเถียงว่า "ยกเว้นเยอะไปไหม" ไม่ต้องถอดออก |
| 6 | ปุ่ม "คัดลอกเป็น Luau" ไม่นับเป็นเส้นทางเขียน | **ยืนยัน** — อ่านโค้ดจริงใน `panel.html:291` โค้ดที่ copy มีแต่ `print(p)`, panel ไม่รันเอง (ไม่มี `execute_luau` เรียกจากฝั่ง client เลย) |
| 7 | test-plan §G วัดเวลาเดิน tree จริงไม่ได้ offline | **ยืนยันตามที่ทำ** — test-plan.md เองก็เขียนไว้ว่า "no live timing assertion is needed beyond §H below actually finishing" เวลาเดินจริงเลื่อนไปวัดตอน live round (ซึ่งรอบนี้เลื่อนไป M4 ตามข้อ 3 ด้านบน) |
| 8 | รอบแรกของเพลสหนึ่งตอบ `unknown` เสมอ | **ยืนยันตามเจตนา** — ตรงกับ spec §3.4 ("Without two bracketing snapshots ... reports unknown rather than guessing") |

## 7. Blocking findings

**ไม่มี.** ไม่มีข้อไหนที่ต้องส่งกลับ Souta แก้

## 8. สิ่งที่ยังไม่ถูกพิสูจน์ในรอบนี้ (ไม่ block M4 แต่ควรทำก่อน/ระหว่าง deploy)

- §H live round บนเพลสจริง 136109169657302 — เลื่อนไปทำตอน M4 (deploy proof อยู่แล้วในนิยาม
  M4 done ของ milestones.md) เพราะการ์ดรอบนี้ห้ามเปิด Studio

---

### ภาคผนวก — คำสั่งที่รันจริงตอนตรวจ

```
npm test                      # 91 pass, 0 fail
sha256sum ของ index.js/panel.html/plugin.json/lib/guard.js/lib/logscan.js/
  lib/tailreader.js/scripts/uia_*.ps1 เทียบ app/plugins/studio-save-guard/ ตัวจริง
  → ตรงกันทุกไฟล์
grep -rn "SavePlace|PublishPlace|SendKeys|MainWindowHandle|SaveToRoblox|DataModel:Save|SaveAs|:Save(" plugin/
```
