// 🩺 E. รูปทรงผล + การเก็บ (spec §4) — test-plan §E
"use strict";

const test = require("node:test");
const assert = require("node:assert");
const path = require("node:path");
const fs = require("node:fs");
const os = require("node:os");

const { PLUGIN_DIR, fixtureB, fixtureC, shippedAnchorExclude, shippedExcludeNames, logWithSave, shipBoard } = require("./fixtures");
const { analyze, summaryOf, toPanelView } = require(path.join(PLUGIN_DIR, "lib", "scan"));
const { scanLog } = require(path.join(PLUGIN_DIR, "lib", "logscan"));

const PLACE = "136109169657302";
const run = (snap) => analyze(snap, {
  place: PLACE, durationMs: 276000,
  anchorExclude: shippedAnchorExclude(), excludeNames: shippedExcludeNames(),
  history: [], save: { logScan: scanLog(logWithSave()), shipBoard: shipBoard(PLACE, 0), logFile: "x_last.log" },
});

test("E1. ผลที่เขียนลงไฟล์มีคีย์ครบตาม spec §4 และชนิดถูก", () => {
  const r = run(fixtureB());
  for (const k of ["id", "at", "place", "scope", "duplicateNames", "unanchored",
                   "unanchoredExcludedCount", "saveProof", "truncated", "durationMs"]) {
    assert.ok(Object.prototype.hasOwnProperty.call(r, k), `ขาดคีย์ ${k}`);
  }
  assert.match(r.id, /^scan_\d{8}_\d{6}$/);
  assert.match(r.at, /^\d{4}-\d{2}-\d{2}T/);
  assert.equal(r.place, PLACE);
  assert.ok(Array.isArray(r.scope) && r.scope.length === 4);
  assert.ok(Array.isArray(r.duplicateNames) && Array.isArray(r.unanchored));
  assert.equal(typeof r.unanchoredExcludedCount, "number");
  assert.equal(typeof r.truncated, "boolean");
  assert.equal(r.durationMs, 276000);
  for (const k of ["lastSavedAt", "pendingPublishCount", "editsSinceLastSave"]) {
    assert.ok(Object.prototype.hasOwnProperty.call(r.saveProof, k), `saveProof ขาด ${k}`);
  }
  assert.ok(["unknown", true, false].includes(r.saveProof.editsSinceLastSave));
  // ต้อง serialize เป็น JSON ได้จริง (เขียนลง data/scans/<id>.json)
  const tmp = path.join(os.tmpdir(), `hp_${process.pid}.json`);
  fs.writeFileSync(tmp, JSON.stringify(r, null, 2));
  assert.deepEqual(JSON.parse(fs.readFileSync(tmp, "utf8")).unanchored, r.unanchored);
  fs.unlinkSync(tmp);
});

test("E2. ดัชนีประวัติเก็บแค่ตัวเลขสรุป ไม่พก path ทั้งก้อนไปด้วย", () => {
  const s = summaryOf(run(fixtureB()));
  assert.equal(typeof s.unanchored, "number");
  assert.equal(typeof s.duplicateNameGroups, "number");
  const json = JSON.stringify(s);
  assert.ok(!/Hotel_Floor1/.test(json), "ประวัติต้องไม่มี path รายชิ้น");
  assert.ok(!/paths/.test(json));
  assert.ok(s.fingerprint, "ต้องมีลายนิ้วมือไว้ตอบ editsSinceLastSave รอบหน้า");
  assert.ok(json.length < 600, `รายการประวัติต้องเล็ก (ได้ ${json.length} ไบต์)`);
});

test("E3. Fixture C 30,000 ชิ้น → ไม่ค้าง ไม่พัง และรายงาน durationMs/truncated ได้", () => {
  const t0 = Date.now();
  const r = run(fixtureC(30000));
  const ms = Date.now() - t0;
  assert.equal(r.parts, 30002);
  assert.equal(r.truncated, false);
  assert.equal(r.duplicateNames.length, 1);
  assert.equal(r.duplicateNames[0].count, 30000);
  assert.equal(r.unanchored.length, 10000, "1 ใน 3 ถูกตั้งไว้ว่าไม่ anchor");
  assert.ok(ms < 10000, `วิเคราะห์ 30k ชิ้นควรจบเร็วกว่า 10 วินาที (ใช้ไป ${ms} ms)`);
});

test("E3b. snapshot ที่ chunk ตัดกลางทาง → truncated เดินทางมาถึงผล", () => {
  const snap = { ...fixtureB(), truncated: true };
  assert.equal(run(snap).truncated, true);
});

test("E4. view ที่ panel อ่าน ย่อมาจากผลก้อนเดียวกัน ไม่ใช่ของที่เก็บแยก", () => {
  const r = run(fixtureB());
  const v = toPanelView(r, { state: "done", startedAt: 1790000000000 });
  assert.equal(v.scanId, r.id);
  assert.equal(v.anchor.count, r.unanchored.length);
  assert.equal(v.anchor.excluded, r.unanchoredExcludedCount);
  assert.equal(v.dup.names, r.duplicateNames.length);
  assert.equal(v.dup.count, r.duplicateNames.reduce((n, g) => n + g.count, 0));
  assert.equal(v.save.editsSinceLastSave, r.saveProof.editsSinceLastSave);
  assert.ok(!("lastEditAt" in v.save), "ห้ามมีคีย์ที่เดาเวลาแก้ล่าสุด");
  // จัดกลุ่มตาม model ชั้นบนสุด (panel-design §3.2)
  const models = v.anchor.groups.map((g) => g.model);
  assert.ok(models.includes("Workspace.Hotel_Floor1"));
  assert.ok(models.includes("Workspace.NPC_ยาม"));
  assert.equal(v.anchor.groups.reduce((n, g) => n + g.count, 0), v.anchor.count);
});
