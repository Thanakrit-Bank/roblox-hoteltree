// test-plan.md §D — the Landing Checklist at T-5 (spec.md §2).
// The rule under test everywhere here: a query that FAILED produces a line saying it
// failed. "ship-board ไม่ตอบ" and "ไม่มีอะไรค้าง" must never be the same sentence.
"use strict";

const test = require("node:test");
const assert = require("node:assert");
const path = require("path");

const cl = require(path.join(__dirname, "..", "plugin", "lib", "checklist"));
const { startOffice, tmpDir, ageRun, runHook } = require("./helpers");

const ok = (body) => ({ ok: true, body });
const failed = (err) => ({ ok: false, err: err || "req-timeout" });

const SHIP_CLEAN = { ok: true, pending: false, git: { pending: false, dirty: { total: 0 } }, roblox: { pending: false, pendingSaves: 0 } };
const SHIP_DIRTY = { ok: true, pending: true, git: { pending: true, dirty: { total: 7 } }, roblox: { pending: true, pendingSaves: 2, places: [{ place: "136109169657302", pending: 2 }] } };
const LEASE_NONE = { ok: true, agent: "oribe-souta", session: "sess-1", holds: [], allowed: true };
const LEASE_HELD = { ok: true, agent: "oribe-souta", session: "sess-1", allowed: true,
  holds: [{ leaseId: "l_abc", studioId: "136109169657302", agent: "oribe-souta", session: "sess-1", remainingSec: 400 }] };

test("D1 clean board, no lease: only the always-lines", () => {
  const lines = cl.buildChecklist({ ship: ok(SHIP_CLEAN), lease: ok(LEASE_NONE) });
  assert.deepEqual(lines, [cl.LINE_REPORT, cl.LINE_NOTES]);
});

test("D2 a lease held by THIS session adds the return-the-lease line", () => {
  const lines = cl.buildChecklist({ ship: ok(SHIP_CLEAN), lease: ok(LEASE_HELD) });
  assert.ok(lines.includes(cl.LINE_LEASE));
  assert.ok(!lines.includes(cl.LINE_SAVE), "nothing pending, so nothing to save");
});

test("D3 lease held AND work pending adds the Save Guard line", () => {
  const lines = cl.buildChecklist({ ship: ok(SHIP_DIRTY), lease: ok(LEASE_HELD) });
  assert.ok(lines.includes(cl.LINE_LEASE));
  assert.ok(lines.includes(cl.LINE_SAVE));
  assert.deepEqual(lines, [cl.LINE_LEASE, cl.LINE_SAVE, cl.LINE_REPORT, cl.LINE_NOTES]);
});

test("D3b pending work but no lease of ours: no Save Guard line (not our Studio to save)", () => {
  const lines = cl.buildChecklist({ ship: ok(SHIP_DIRTY), lease: ok(LEASE_NONE) });
  assert.ok(!lines.includes(cl.LINE_SAVE));
});

test("D4 ship-board fails: the warning line, never 'nothing pending'", () => {
  const lines = cl.buildChecklist({ ship: failed(), lease: ok(LEASE_NONE) });
  assert.ok(lines.includes(cl.LINE_SHIP_DOWN));
  assert.ok(!lines.includes(cl.LINE_LEASE_DOWN));
});

test("D5 studio-lease fails: its own warning line", () => {
  const lines = cl.buildChecklist({ ship: ok(SHIP_CLEAN), lease: failed("http-500") });
  assert.ok(lines.includes(cl.LINE_LEASE_DOWN));
  assert.ok(!lines.includes(cl.LINE_SHIP_DOWN));
});

test("D6 both fail: both warnings plus the always-lines — never an empty checklist", () => {
  const lines = cl.buildChecklist({ ship: failed(), lease: failed() });
  assert.deepEqual(lines, [cl.LINE_REPORT, cl.LINE_NOTES, cl.LINE_SHIP_DOWN, cl.LINE_LEASE_DOWN]);
});

test("a 200 that is not ok:true counts as a failure, not as an all-clear", () => {
  const lines = cl.buildChecklist({ ship: ok({ ok: false, msg: "not a repo" }), lease: ok({ ok: false }) });
  assert.ok(lines.includes(cl.LINE_SHIP_DOWN));
  assert.ok(lines.includes(cl.LINE_LEASE_DOWN));
});

// ---- end-to-end: the real hook, the real T-5 checkpoint ---------------------

const hookEnv = (office) => ({
  RUN_CLOCK_PORT: String(office.port), RUN_CLOCK_DATA_DIR: office.dataDir,
  OFFICE_TASK: "t1", OFFICE_AGENT: "oribe-souta", OFFICE_SESSION: "sess-1",
});

async function atLanding(stubs) {
  const dir = tmpDir("d-e2e");
  const office = await startOffice({ dataDir: dir, stubs });
  office.mod.onEvent("task.started", { task: "t1", agent: "oribe-souta", session: "sess-1" });
  // Straight to the T-5 checkpoint: 15 and 22 already said.
  const fs = require("fs");
  const f = path.join(dir, "runs.json");
  const all = JSON.parse(fs.readFileSync(f, "utf8"));
  all.t1.firedCheckpoints = ["15", "22"];
  fs.writeFileSync(f, JSON.stringify(all), "utf8");
  ageRun(dir, "t1", 25);
  const r = await runHook(hookEnv(office));
  await office.close();
  return r;
}

test("T-5 end-to-end: the checklist is built from what the two plugins actually answered", async () => {
  const r = await atLanding({ "ship-board": SHIP_DIRTY, "studio-lease": LEASE_HELD });
  assert.match(r.context, /ผ่านไป 25 นาที เหลือ ~5 นาที/);
  assert.match(r.context, /Landing Checklist \(T-5\)/);
  assert.match(r.context, /คืน lease ก่อนหมดเวลา/);
  assert.match(r.context, /Save Guard/);
  assert.match(r.context, /append notes\.md/);
  assert.ok(r.ms < 5000, `two extra HTTP calls still fit the budget (${r.ms} ms)`);
});

test("T-5 end-to-end: ship-board never answering shows up as a warning, and the checkpoint still fires", async () => {
  const r = await atLanding({ "ship-board": "hang", "studio-lease": LEASE_NONE });
  assert.match(r.context, /ship-board ไม่ตอบ/);
  assert.ok(!/ไม่มีอะไรค้าง/.test(r.context));
  assert.ok(r.ms < 5000, `a dead ship-board does not cost the turn its budget (${r.ms} ms)`);
});

test("T-5 end-to-end: studio-lease answering 500 shows up as a warning", async () => {
  const r = await atLanding({ "ship-board": SHIP_CLEAN, "studio-lease": "500" });
  assert.match(r.context, /studio-lease ไม่ตอบ/);
  assert.match(r.context, /เขียนรายงาน/);
});

test("the checkpoints that are not T-5 make no outbound calls at all", async () => {
  const dir = tmpDir("d-quiet");
  const asked = [];
  const office = await startOffice({ dataDir: dir, stubs: {
    "ship-board": () => { asked.push("ship-board"); return SHIP_CLEAN; },
    "studio-lease": () => { asked.push("studio-lease"); return LEASE_NONE; },
  } });
  office.mod.onEvent("task.started", { task: "t1", agent: "oribe-souta", session: "sess-1" });
  ageRun(dir, "t1", 15);
  const r = await runHook(hookEnv(office));
  assert.match(r.context, /ผ่านไป 15 นาที/);
  assert.ok(!/Landing Checklist/.test(r.context));
  assert.deepEqual(asked, [], "minute 15 is one line, not an audit");
  await office.close();
});
