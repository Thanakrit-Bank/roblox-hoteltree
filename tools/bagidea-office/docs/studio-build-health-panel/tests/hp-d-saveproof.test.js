// 🩺 D. เซฟจริงหรือยัง (spec §3) — test-plan §D
// ใช้ lib/logscan.js ของ Save Guard ตัวเดิม ไม่ลอกมาแก้ ไม่กดเซฟเอง
"use strict";

const test = require("node:test");
const assert = require("node:assert");
const path = require("node:path");
const fs = require("node:fs");

const { PLUGIN_DIR, fixtureA, fixtureB, logWithSave, logWithoutSave, shipBoard } = require("./fixtures");
const { analyze, fingerprintOf, editsSinceLastSave } = require(path.join(PLUGIN_DIR, "lib", "scan"));
const { scanLog } = require(path.join(PLUGIN_DIR, "lib", "logscan"));

const PLACE = "136109169657302";
const T1 = "2026-09-21T16:25:05.499Z";

const run = (opts = {}) => analyze(opts.snapshot || fixtureB(), {
  place: PLACE, excludeNames: [], anchorExclude: {}, history: opts.history || [],
  save: {
    logScan: scanLog(opts.log == null ? logWithSave(T1) : opts.log),
    shipBoard: opts.ship === undefined ? shipBoard(PLACE, 0) : opts.ship,
    logFile: "C:/logs/0.739_20260921T123208Z_Studio_40EFF_last.log",
  },
});

test("D1. log มีบรรทัด Saved new changes ที่ T1 → lastSavedAt = T1", () => {
  const r = run();
  assert.equal(r.saveProof.lastSavedAt, T1);
  assert.match(r.saveProof.evidence, /Saved new changes/);
});

test("D1b. log ไม่มีบรรทัดการเซฟ → lastSavedAt = null ไม่ใช่เดาเป็นเวลาปัจจุบัน", () => {
  const r = run({ log: logWithoutSave() });
  assert.equal(r.saveProof.lastSavedAt, null);
  assert.equal(r.saveProof.evidence, null);
});

test("D2. ship-board บอกว่าค้าง publish 3 ครั้ง → pendingPublishCount = 3", () => {
  assert.equal(run({ ship: shipBoard(PLACE, 3) }).saveProof.pendingPublishCount, 3);
  assert.equal(run({ ship: shipBoard("999", 3) }).saveProof.pendingPublishCount, 0, "คนละเพลสต้องไม่นับ");
  assert.equal(run({ ship: null }).saveProof.pendingPublishCount, 0, "ship-board ไม่ตอบก็ต้องไม่พัง");
});

test("D3. ไม่มีผลสแกนคร่อมเวลาเซฟ → editsSinceLastSave = 'unknown' ห้ามเดาเป็น true/false", () => {
  assert.equal(run({ history: [] }).saveProof.editsSinceLastSave, "unknown");
  // มีประวัติ แต่ทุกอันเกิดหลังการเซฟ → ยังตอบไม่ได้
  const after = [{ id: "s0", at: "2026-09-21T17:00:00.000Z", place: PLACE, fingerprint: "zzz" }];
  assert.equal(run({ history: after }).saveProof.editsSinceLastSave, "unknown");
  // ประวัติของเพลสอื่นก็ใช้ตอบแทนกันไม่ได้
  const other = [{ id: "s0", at: "2026-09-21T10:00:00.000Z", place: "999", fingerprint: "zzz" }];
  assert.equal(run({ history: other }).saveProof.editsSinceLastSave, "unknown");
});

test("D4. มีผลสแกนก่อนเซฟ และของตอนนี้ต่างจากตอนนั้น → editsSinceLastSave = true", () => {
  const before = [{ id: "s0", at: "2026-09-21T10:00:00.000Z", place: PLACE, fingerprint: "1:deadbeef" }];
  assert.equal(run({ history: before }).saveProof.editsSinceLastSave, true);
});

test("D5. เหมือน D4 แต่ลายนิ้วมือตรงกัน → editsSinceLastSave = false", () => {
  const fp = fingerprintOf(fixtureB().parts);
  const before = [{ id: "s0", at: "2026-09-21T10:00:00.000Z", place: PLACE, fingerprint: fp }];
  assert.equal(run({ history: before }).saveProof.editsSinceLastSave, false);
});

test("D5b. ลายนิ้วมือขยับเมื่อมีการปลด anchor หรือย้ายของ ไม่ขยับเมื่อแค่สลับลำดับ", () => {
  const a = fixtureB().parts;
  const shuffled = [...a].reverse();
  assert.equal(fingerprintOf(a), fingerprintOf(shuffled), "ลำดับที่เดินต้นไม้ไม่ควรทำให้ผลเปลี่ยน");
  const changed = fixtureB().parts.map((p, i) => (i === 0 ? { ...p, anchored: false } : p));
  assert.notEqual(fingerprintOf(a), fingerprintOf(changed));
  assert.equal(fingerprintOf(fixtureA().parts), fingerprintOf([]));
});

test("D5c. editsSinceLastSave ตอบ unknown เมื่อเวลาเซฟอ่านไม่ออก", () => {
  assert.equal(editsSinceLastSave({ lastSavedAt: "ไม่ใช่เวลา", fingerprint: "x", history: [], place: PLACE }), "unknown");
  assert.equal(editsSinceLastSave({ lastSavedAt: null, fingerprint: "x", history: [], place: PLACE }), "unknown");
});

test("D6. ทั้งเส้นทางของ scan ไม่มีการกดเซฟ: ไม่มี uia_save.ps1 ไม่มี Invoke ไม่มี 'Save to Roblox'", () => {
  for (const f of ["lib/scan.js", "lib/scanner.js", "lib/scanjob.js", "luau/health-scan.lua"]) {
    const src = fs.readFileSync(path.join(PLUGIN_DIR, f), "utf8");
    const code = src.split(/\r?\n/).filter((l) => !/^\s*(\/\/|--)/.test(l)).join("\n");
    assert.ok(!/uia_save\.ps1/.test(code), `${f} ไปแตะสคริปต์กดเซฟ`);
    assert.ok(!/\.Invoke\(\)/.test(code), `${f} มีการ Invoke เมนู`);
    assert.ok(!/"Save to Roblox"/.test(code), `${f} อ้างเมนู Save to Roblox แบบเป็นคำสั่ง`);
    assert.ok(!/SendKeys/i.test(code), `${f} มี SendKeys`);
  }
  // แต่ต้อง "อ่าน" ของ Save Guard ได้ — ใช้ lib เดิมไม่ลอกมาแก้
  const scanner = fs.readFileSync(path.join(PLUGIN_DIR, "lib", "scanner.js"), "utf8");
  assert.match(scanner, /require\("\.\/logscan"\)/);
});
