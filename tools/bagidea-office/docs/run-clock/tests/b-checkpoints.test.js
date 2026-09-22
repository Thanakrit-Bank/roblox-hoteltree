// test-plan.md §B (checkpoint firing) at the arithmetic level — spec.md §1.
// The end-to-end version (a real hook process against a real route) is in c-hook.test.js.
"use strict";

const test = require("node:test");
const assert = require("node:assert");
const path = require("path");

const clock = require(path.join(__dirname, "..", "plugin", "lib", "clock"));
const { createStore } = require(path.join(__dirname, "..", "plugin", "lib", "store"));
const { tmpDir } = require("./helpers");

const MIN = 60000;
const CAP = 30 * MIN;
const due = (min, fired, cap) => clock.dueCheckpoints(min * MIN, cap || CAP, fired || []);

test("B1 minute 15 under the default cap is the first checkpoint, and the line says the numbers", () => {
  assert.deepEqual(due(15), ["15"]);
  assert.deepEqual(due(14.99), [], "not a minute early");
  const v = clock.view({ task: "t", startedAt: 0, firedCheckpoints: [] }, 15 * MIN, CAP);
  assert.equal(clock.message(v), "⏱ Run Clock: ผ่านไป 15 นาที เหลือ ~15 นาทีก่อน daemon ตัดที่ 30");
});

test("B2 an already-recorded checkpoint is never due again", () => {
  assert.deepEqual(due(15, ["15"]), []);
});

test("B2b claim() is the arbiter: the second claim of the same checkpoint gets nothing", () => {
  const dir = tmpDir("b2b");
  const store = createStore({ dir, now: Date.now });
  store.start({ task: "t1", agent: "a", session: "s" });
  const first = store.claim("t1", ["15"], {});
  const second = store.claim("t1", ["15"], {});
  assert.deepEqual(first.claimed, ["15"]);
  assert.deepEqual(second.claimed, [], "a burst of tool calls cannot double-fire");
  assert.deepEqual(store.get("t1").firedCheckpoints, ["15"]);
  assert.equal(store.history(10, "t1").length, 1, "history got one row, not two");
});

test("B3 minute 22 fires 22 only", () => {
  assert.deepEqual(due(22, ["15"]), ["22"]);
});

test("B4 a 21-minute gap between tool calls fires every crossed checkpoint, once each", () => {
  assert.deepEqual(due(5), [], "nothing crossed at minute 5");
  assert.deepEqual(due(26, []), ["15", "22", "25"], "none skipped silently");
  assert.deepEqual(due(26, ["15", "22", "25"]), [], "and none repeated afterwards");
});

test("B5 a 10-minute cap keeps the offsets fixed (T-5 entry at 5 min, not 8.33, not literal 25)", () => {
  const cap = 600000;
  assert.deepEqual(due(1.9, [], cap), [], "nothing is due before the first threshold");
  assert.deepEqual(due(2, [], cap), ["22"], "cap - 8 min");
  assert.deepEqual(due(5, ["22"], cap), ["25"], "the landing checkpoint, 5 real minutes before the cut");
  assert.equal(clock.landingId(), "25");
  assert.deepEqual(due(8, ["22", "25"], cap), ["28"], "cap - 2 min");
  // "15" wants 15 minutes before a 10-minute cut, which is before the run began: it
  // never fires at this cap, and in particular is not due at elapsed 0.
  assert.deepEqual(due(0, [], cap), [], '"15" does not fire at elapsed 0');
  assert.ok(!due(9.9, ["22", "25", "28"], cap).includes("15"), '"15" never fires under a 10-min cap');
  // T-5 means T-5 at every cap — the point of the fixed offset.
  const landing = clock.CHECKPOINTS.find((c) => c.landing);
  assert.equal(landing.offsetMin * MIN, 5 * MIN, "5 minutes before the cut, whatever the cap");
  assert.equal(CAP - landing.offsetMin * MIN, 25 * MIN, "which is minute 25 at the default 30-min cap");
});

test("B6 past the last checkpoint there is nothing more to say", () => {
  assert.deepEqual(due(29, ["15", "22", "25", "28"]), []);
  assert.deepEqual(due(45, ["15", "22", "25", "28"]), [], "even overdue");
  const v = clock.view({ task: "t", startedAt: 0, firedCheckpoints: [] }, 45 * MIN, CAP);
  assert.equal(v.remainingMin, 0, "an overdue run reports 0 left, never a negative minute");
});

test("capMs comes from OFFICE_RUN_TOTAL_MS, and only when it is a sane number", () => {
  assert.equal(clock.capMsFrom({}), 30 * MIN);
  assert.equal(clock.capMsFrom({ OFFICE_RUN_TOTAL_MS: "600000" }), 600000);
  assert.equal(clock.capMsFrom({ OFFICE_RUN_TOTAL_MS: "nonsense" }), 30 * MIN);
  assert.equal(clock.capMsFrom({ OFFICE_RUN_TOTAL_MS: "-5" }), 30 * MIN);
});
