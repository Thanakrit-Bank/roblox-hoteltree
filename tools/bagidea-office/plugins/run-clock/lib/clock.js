// ⏱ Run Clock — the arithmetic, and nothing else (spec.md §0, §1).
//
// Pure functions only: no fs, no http, no Date.now() of its own. Everything that
// could drift between a test and production — the clock, the cap, the stored entry —
// is passed in. That is what lets tests set minute 22 without sleeping 22 minutes.
"use strict";

// The four checkpoints, named after their minute under the DEFAULT 30-minute cap and
// stored by that name forever (firedCheckpoints holds "15"/"22"/"25"/"28", never a
// recomputed minute) so a cap override mid-life cannot make an already-fired
// checkpoint look unfired.
//
// spec §1.4 (corrected in M3, rc_m3_rin.md §3): what is constant across caps is the
// DISTANCE from the cut, not a ratio of it. Each checkpoint is "offsetMin minutes
// before capMs" — 15/8/5/2 — which reproduces 15/22/25/28 exactly at the default
// 30-minute cap and makes "T-5" literally five minutes before the cut at any cap
// (the ratio version put it 16.7% early, i.e. 1.67 min at a 10-minute cap).
const CHECKPOINTS = [
  { id: "15", offsetMin: 15 },
  { id: "22", offsetMin: 8 },
  { id: "25", offsetMin: 5, landing: true },  // §2 Landing Checklist
  { id: "28", offsetMin: 2 },
];

const DEFAULT_CAP_MS = 30 * 60000;

// Same env var and same default the daemon itself reads (daemon/server.js:49).
// It only exists in a plugin's env when the daemon operator set it — normal runs
// get 30 minutes, exactly like the daemon's own cut.
function capMsFrom(env) {
  const n = Number((env || {}).OFFICE_RUN_TOTAL_MS);
  return Number.isFinite(n) && n > 0 ? n : DEFAULT_CAP_MS;
}

function landingId() {
  return (CHECKPOINTS.find((c) => c.landing) || {}).id;
}

// What a route answers for a live run. `fired` is whatever the store has recorded.
function view(entry, now, capMs) {
  const startedAt = Number(entry.startedAt);
  const elapsedMs = Math.max(0, now - startedAt);
  const remainingMs = capMs - elapsedMs;            // may go negative: the run is overdue
  return {
    running: true,
    task: entry.task,
    agent: entry.agent || "",
    session: entry.session || "",
    title: entry.title || "",
    startedAt,
    elapsedMs,
    remainingMs,
    capMs,
    elapsedMin: Math.floor(elapsedMs / 60000),
    remainingMin: Math.max(0, Math.round(remainingMs / 60000)),
    capMin: Math.round(capMs / 60000),
    checkpointsFired: Array.isArray(entry.firedCheckpoints) ? entry.firedCheckpoints.slice() : [],
  };
}

// Every checkpoint whose threshold this run has crossed and that is not already
// recorded. A 21-minute gap between two tool calls returns several at once (test-plan
// B4) — they are never skipped just because the hook was not called at the minute.
// A cap smaller than an offset puts that checkpoint's threshold at or before minute
// zero (a 10-minute cap has no "15 minutes before the cut"). Such a checkpoint never
// becomes due — firing it at elapsed 0 would be a warning about time already spent.
function dueCheckpoints(elapsedMs, capMs, fired) {
  const done = new Set(fired || []);
  return CHECKPOINTS
    .filter((c) => {
      const thresholdMs = capMs - c.offsetMin * 60000;
      return thresholdMs > 0 && elapsedMs >= thresholdMs && !done.has(c.id);
    })
    .map((c) => c.id);
}

// spec §1.5 — one line, Thai, the numbers the agent actually needs to act on.
function message(v) {
  return `⏱ Run Clock: ผ่านไป ${v.elapsedMin} นาที เหลือ ~${v.remainingMin} นาทีก่อน daemon ตัดที่ ${v.capMin}`;
}

module.exports = { CHECKPOINTS, DEFAULT_CAP_MS, capMsFrom, landingId, view, dueCheckpoints, message };
