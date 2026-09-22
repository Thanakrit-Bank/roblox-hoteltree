// 💾 H. v0.2.2 (A) — การ์ด "เซฟจริงหรือยัง" มีหลักฐานสำรอง และบอกที่มาเสมอ
//
// อาการที่ต้องหาย: เปิด Studio ใหม่ → log ไฟล์ใหม่ยังไม่มีบรรทัด Saved new changes →
// 0.2.1 ตอบ "ยังไม่เซฟ" ทันที ทั้งที่ data/history.json ของปลั๊กอินเองเพิ่งจดว่าเซฟสำเร็จ
//
// กติกาที่ห้ามแตะ (การ์ด CEO): history ต้องไม่ทำให้ค่า ok ของคำสั่ง save เปลี่ยน — §J
"use strict";

const test = require("node:test");
const assert = require("node:assert");
const path = require("node:path");
const fs = require("node:fs");

const { PLUGIN_DIR, fixtureB, logWithSave, logWithoutSave, shipBoard } = require("./fixtures");
const { resolveSaveProof, lastSavedRun, lastLedgerSave } = require(path.join(PLUGIN_DIR, "lib", "saveproof"));
const { analyze, toPanelView } = require(path.join(PLUGIN_DIR, "lib", "scan"));
const { scanLog } = require(path.join(PLUGIN_DIR, "lib", "logscan"));

const PLACE = "136109169657302";
const T_LOG = "2026-09-21T16:25:05.499Z";
const T_RUN = 1790009467575;            // 2026-09-21 23:51 — รอบเซฟจริงจาก ledger เครื่องนี้
const T_LEDGER = 1790004723769;         // 2026-09-21 22:32

const run = (over = {}) => ({
  id: "ssg_1_abc", kind: "save", ok: true, dryRun: false, agent: "oribe-souta",
  place: PLACE, placeName: "ต้นไม้เก่าเเก่ เเละ โรงเเรม", at: T_RUN, savedAt: T_RUN,
  savedLine: '2026-09-21T16:51:07.575Z,1,1,6,Info [FLog::CreatorOutput] Saved new changes in "ต้นไม้เก่าเเก่ เเละ โรงเเรม" to Roblox.',
  ...over,
});
const ledgerEntry = (over = {}) => ({ id: "sb_1", kind: "saved", place: PLACE, by: "oribe-souta",
  note: "studio-save-guard", at: T_LEDGER, ...over });

const resolve = (o = {}) => resolveSaveProof({
  logScan: scanLog(o.log === undefined ? logWithSave(T_LOG) : o.log),
  runs: o.runs, ledger: o.ledger, shipBoard: o.ship === undefined ? shipBoard(PLACE, 2) : o.ship,
  place: PLACE, logFile: "C:/logs/0.739_20260922T091130Z_Studio_707F3_last.log",
});

test("H1. log ไฟล์ปัจจุบันมีบรรทัดเซฟ → source studio-log และ history ไม่มีสิทธิ์แย่งที่", () => {
  const p = resolve({ runs: [run({ savedAt: T_RUN + 99_000_000 })] });   // history ใหม่กว่าด้วยซ้ำ
  assert.equal(p.source, "studio-log");
  assert.equal(p.lastSavedAt, T_LOG, "log ชนะเสมอเมื่อมีหลักฐานชั้นหนึ่ง");
  assert.equal(p.logHasEvidence, true);
  assert.match(p.evidence, /Saved new changes/);
});

test("H2. log ไฟล์ใหม่ยังว่าง แต่ปลั๊กอินเคยจดว่าเซฟสำเร็จ → source history ไม่ใช่ none", () => {
  const p = resolve({ log: logWithoutSave(), runs: [run()] });
  assert.equal(p.source, "history");
  assert.equal(p.lastSavedAt, new Date(T_RUN).toISOString());
  assert.equal(p.by, "oribe-souta");
  assert.equal(p.placeName, "ต้นไม้เก่าเเก่ เเละ โรงเเรม");
  assert.equal(p.logHasEvidence, false, "ต้องบอกตรงๆ ว่า log ไฟล์นี้ไม่มีหลักฐาน");
  assert.match(p.why, /data\/history\.json/);
  assert.ok(p.fromHistory && p.fromHistory.via === "plugin-history");
});

test("H3. ไม่มีทั้ง log ทั้ง history แต่ ledger ของ ship-board มี → source history (via ship-board)", () => {
  const p = resolve({ log: logWithoutSave(), runs: [], ledger: { entries: [ledgerEntry()] } });
  assert.equal(p.source, "history");
  assert.equal(p.lastSavedAt, new Date(T_LEDGER).toISOString());
  assert.equal(p.fromLedger.via, "ship-board");
  assert.match(p.why, /ledger/);
  // ส่ง entries เป็นอาร์เรย์เปล่าๆ ก็ต้องได้ผลเท่ากัน (ship-board ตอบมาเป็นบอดี้ห่ออีกชั้น)
  assert.equal(resolve({ log: logWithoutSave(), runs: [], ledger: [ledgerEntry()] }).source, "history");
});

test("H4. ไม่มีหลักฐานที่ไหนเลย → source none และ lastSavedAt เป็น null ห้ามเดา", () => {
  const p = resolve({ log: logWithoutSave(), runs: [], ledger: { entries: [] } });
  assert.equal(p.source, "none");
  assert.equal(p.lastSavedAt, null);
  assert.equal(p.evidence, null);
  assert.equal(p.by, null);
  assert.match(p.why, /ไม่พบหลักฐาน/);
});

test("H5. ของที่ไม่ใช่การเซฟจริงต้องไม่ถูกนับ: dry-run / ok:false / คนละเพลส", () => {
  const cases = [
    run({ dryRun: true, kind: "dry-run" }),
    run({ ok: false, reason: "no-changes" }),
    run({ place: "999999" }),
  ];
  for (const r of cases) {
    assert.equal(resolve({ log: logWithoutSave(), runs: [r] }).source, "none", `ไม่ควรนับ: ${JSON.stringify(r).slice(0, 60)}`);
  }
  // ledger ฝั่ง published ก็ไม่ใช่การเซฟ
  assert.equal(resolve({ log: logWithoutSave(), runs: [], ledger: [ledgerEntry({ kind: "published" })] }).source, "none");
});

test("H6. มีหลายรอบใน history → เอารอบที่เซฟสำเร็จล่าสุด ไม่ใช่รอบสุดท้ายในไฟล์", () => {
  const runs = [
    run({ id: "a", savedAt: T_RUN }),
    run({ id: "b", ok: false, savedAt: T_RUN + 60000, reason: "no-changes" }),
    run({ id: "c", savedAt: T_RUN - 60000 }),
  ];
  const p = resolve({ log: logWithoutSave(), runs });
  assert.equal(p.fromHistory.runId, "a");
  assert.equal(p.lastSavedAt, new Date(T_RUN).toISOString());
});

test("H7. history ของปลั๊กอินมาก่อน ledger เสมอ (มันพิสูจน์ด้วย log มาแล้วตอนเซฟ)", () => {
  const p = resolve({ log: logWithoutSave(), runs: [run()], ledger: [ledgerEntry({ at: T_LEDGER + 99999999 })] });
  assert.equal(p.fromHistory.via, "plugin-history");
  assert.equal(p.lastSavedAt, new Date(T_RUN).toISOString());
  assert.ok(p.fromLedger, "ยังต้องแนบ ledger มาให้ดูประกอบ");
});

test("H8. pendingPublishCount ยังมาจาก ship-board status เหมือนเดิม ไม่ปนกับ ledger", () => {
  assert.equal(resolve({ ship: shipBoard(PLACE, 7) }).pendingPublishCount, 7);
  assert.equal(resolve({ ship: shipBoard("999", 7) }).pendingPublishCount, 0);
  assert.equal(resolve({ ship: null }).pendingPublishCount, 0);
});

test("H9. ผลสแกนและ view ของ panel พา source/by/why ไปด้วยครบ", () => {
  const r = analyze(fixtureB(), {
    place: PLACE, excludeNames: [], anchorExclude: {}, history: [],
    save: { logScan: scanLog(logWithoutSave()), shipBoard: shipBoard(PLACE, 1),
      logFile: "x_last.log", runs: [run()], ledger: [ledgerEntry()] },
  });
  assert.equal(r.saveProof.source, "history");
  assert.equal(r.saveProof.by, "oribe-souta");
  const v = toPanelView(r, { state: "done", startedAt: 1 });
  assert.equal(v.save.source, "history");
  assert.equal(v.save.ok, true, "เจอหลักฐานชั้นสองแล้วต้องไม่ขึ้นว่ายังไม่เซฟ");
  assert.equal(v.save.logHasEvidence, false);
  assert.ok(v.save.why.length > 10);
});

test("H10. ไม่ส่ง runs/ledger เข้ามา = ได้พฤติกรรมของ 0.2.1 เป๊ะ (log อย่างเดียว)", () => {
  const withLog = resolve({});
  assert.equal(withLog.source, "studio-log");
  assert.equal(withLog.lastSavedAt, T_LOG);
  const without = resolve({ log: logWithoutSave() });
  assert.equal(without.source, "none");
  assert.equal(without.lastSavedAt, null);
});

test("H11. ตัวช่วยสองตัวทนของพัง: undefined / ไม่ใช่อาร์เรย์ / เวลาอ่านไม่ออก", () => {
  for (const bad of [undefined, null, 5, "x", {}, [{}], [{ ok: true }]]) {
    assert.doesNotThrow(() => lastSavedRun(bad, PLACE));
    assert.doesNotThrow(() => lastLedgerSave(bad, PLACE));
  }
  assert.equal(lastSavedRun([run({ savedAt: NaN, at: NaN, timestamp: "ไม่ใช่เวลา" })], PLACE), null);
  assert.equal(lastLedgerSave([ledgerEntry({ at: "ไม่ใช่เวลา" })], PLACE), null);
});

test("J1. เส้นทาง save ห้ามรู้จัก saveproof เลย — ค่า ok ของ save ยังยึด §1.4 อย่างเดียว", () => {
  const guard = fs.readFileSync(path.join(PLUGIN_DIR, "lib", "guard.js"), "utf8");
  assert.ok(!/saveproof/i.test(guard), "lib/guard.js ต้องไม่ require lib/saveproof.js");
  assert.ok(!/resolveSaveProof/.test(guard));
  const index = fs.readFileSync(path.join(PLUGIN_DIR, "index.js"), "utf8");
  // runSave ต้องไม่มี saveProof แทรกอยู่ในผลลัพธ์
  assert.match(index, /if \(cmd === "save"\) \{\s*\n\s*const r = await runSave\(input\);/);
  assert.ok(!/runSave\([^)]*\)[^\n]*saveProof/.test(index), "ผลของ save ต้องไม่ถูกเติม saveProof");
  assert.match(index, /save: route\(runSave\)/, "route save ต้องยังเป็น runSave ดิบๆ");
});
