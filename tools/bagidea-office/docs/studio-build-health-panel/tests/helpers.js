// สนามทดสอบของ Studio Save Guard — ไม่มี Studio, ไม่มี PowerShell, ไม่มีดิสก์
//
// นาฬิกาปลอมเดินเมื่อ guard เรียก sleep() เท่านั้น ทำให้เทส timeout 120 วินาทีจบใน
// เสี้ยววินาที และ log ปลอมจะ "งอก" บรรทัดตามเวลาที่ตั้งไว้ เหมือน Studio เขียนจริง
"use strict";

// บรรทัดจริงจาก 0.739.0.7390687_20260921T123208Z_Studio_40EFF_last.log (2026-09-21 13:29)
const LINES = {
  publish: (iso = "2026-09-21T13:29:01.688Z", type = 2) =>
    `${iso},3412.688721,51dc,6,Info [FLog::StudioKeyEvents] publish request routing through state machine (publishType=${type})`,
  saving: (iso = "2026-09-21T13:29:01.939Z") =>
    `${iso},3412.939697,6ef8,6,Info [FLog::CreatorOutput] Saving to Roblox...`,
  cloud: (iso = "2026-09-21T13:29:11.867Z", ms = 10178) =>
    `${iso},3422.867188,51dc,6,Info [DFLog::StudioPerformanceMeasurementsSummary] StudioPerformanceMeasurements summary for StudioSavePlaceToCloud: ${ms}ms`,
  saved: (iso = "2026-09-21T13:29:11.979Z", place = "ต้นไม้เก่าเเก่ เเละ โรงเเรม") =>
    `${iso},3422.979004,51dc,6,Info [FLog::CreatorOutput] Saved new changes in "${place}" to Roblox.`,
  // ข้อความจริงของกรณี "ไม่มีอะไรเปลี่ยน" ที่เก็บได้จาก log เครื่องนี้ (2026-05-24T14:17:15.353Z)
  noChanges: (iso = "2026-09-21T13:29:05.000Z") =>
    `${iso},3416.000000,5088,6 [FLog::Output] No changes to the place detected. Did not save.`,
  // บรรทัดเดียวกันจาก Studio 0.739 — คนละช่อง (CreatorOutput) คัดลอกทั้งบรรทัดจาก
  // 0.739.0.7390687_20260922T091130Z_Studio_707F3_last.log บรรทัด 2343 (รอบ ssg_1790068941376)
  noChangesCreator: (iso = "2026-09-22T09:22:23.153Z") =>
    `${iso},652.153259,a140,6,Info [FLog::CreatorOutput] No changes to the place detected. Did not save.`,
  commitFailed: (iso = "2026-09-21T13:29:11.979Z") =>
    `${iso},3422.979004,51dc,6,Info [FLog::CreatorOutput] Info: smellsinmmer's commit failed with internal error: Asset Mappings - Http status error (503)`,
  noise: (iso = "2026-09-21T13:29:05.000Z") =>
    `${iso},3415.000000,6ef8,6,Info [FLog::CreatorOutput] Info: Script 'Workspace.Test', Line 3 - attempt failed but nobody cares`,
};

const okLease = (agent, studioId = "default") => ({
  ok: true, allowed: true, agent,
  holds: [{ leaseId: "l_test", agent, studioId, remainingSec: 800 }],
  blockedBy: null, message: `✅ ${agent} holds ${studioId}`,
});

const blockedLease = (agent, holder, session = "s_other") => ({
  ok: true, allowed: false, agent,
  holds: [],
  blockedBy: { leaseId: "l_other", agent: holder, session, studioId: "default", remainingSec: 410 },
  message: `Access denied: ${holder} is currently holding Studio default. It will be available in 7 minutes.`,
});

const noLease = (agent) => ({ ok: true, allowed: true, agent, holds: [], blockedBy: null,
  message: "✅ no lease on any Studio right now" });

// schedule: [{ afterMs, lines: [...] }] — บรรทัดจะโผล่เมื่อนาฬิกาปลอมเดินผ่านจุดนั้น
function makeEnv(opts = {}) {
  const o = {
    lease: okLease("oribe-souta"),
    leaseThrows: null,
    logs: [{ path: "C:/logs/0.739_20260921T123208Z_Studio_40EFF_last.log", mtime: 0 }],
    initialLog: [LINES.noise("2026-09-21T12:32:15.496Z")].join("\n") + "\n",
    schedule: [],
    invokeResults: null,        // null = สำเร็จทุกครั้ง
    shipBoard: { ok: true, pendingSaves: 3 },
    shipBoardThrows: null,
    capture: { ok: true, match: "Saved new changes", hits: ['HIT [ControlType.Text] Saving to Roblox...'] },
    captureThrows: null,
    ...opts,
  };

  let t = 1_790_000_000_000;              // 2026-09-21 ~ เวลาคงที่ เทสจะได้ทายผลได้
  const start = t;
  let text = o.initialLog;
  const pending = o.schedule.map((s) => ({ ...s, done: false }));
  const calls = { invoke: [], lease: [], shipBoard: [], capture: [], broadcast: [], feed: [], log: [] };
  const state = { version: 1, runs: [] };

  const tick = () => {
    for (const s of pending) {
      if (!s.done && t - start >= s.afterMs) { text += s.lines.join("\n") + "\n"; s.done = true; }
    }
  };

  const deps = {
    version: "0.1.0-test",
    pollMs: 1000,
    now: () => t,
    sleep: async (ms) => { t += ms; tick(); },
    listLogs: () => o.logs.map((l) => ({ ...l, mtime: l.mtime || t - 5000 })),
    readLog: () => { tick(); return text; },
    invoke: async ({ dryRun }) => {
      calls.invoke.push({ dryRun, at: t });
      if (typeof o.invokeResults === "function") return o.invokeResults(calls.invoke.length, dryRun);
      if (Array.isArray(o.invokeResults)) {
        const r = o.invokeResults[calls.invoke.length - 1] || o.invokeResults[o.invokeResults.length - 1];
        return r;
      }
      return { ok: true, code: 0, stdout: "STUDIO_PID 123 [place]\nTARGET name=[Save to Roblox] class=[] enabled=True\n" +
        (dryRun ? "DRYRUN_OK\n" : "INVOKE_AT 13:29:01.600\nINVOKED\nCOLLAPSED_AT 13:29:04.700\n"), stderr: "" };
    },
    leaseStatus: async (q) => {
      calls.lease.push(q);
      if (o.leaseThrows) throw new Error(o.leaseThrows);
      return typeof o.lease === "function" ? o.lease(q) : o.lease;
    },
    captureOutput: async (q) => {
      calls.capture.push(q);
      if (o.captureThrows) throw new Error(o.captureThrows);
      return o.capture;
    },
    shipBoardSaved: async (q) => {
      calls.shipBoard.push(q);
      if (o.shipBoardThrows) throw new Error(o.shipBoardThrows);
      return o.shipBoard;
    },
    store: { read: () => JSON.parse(JSON.stringify(state)), write: (s) => { state.runs = s.runs; } },
    broadcast: (evt, persist) => calls.broadcast.push({ evt, persist }),
    feed: (text2, agent) => calls.feed.push({ text: text2, agent }),
    log: (m) => calls.log.push(m),
    scriptsPresent: () => ({ save: true, outputGrep: true, capture: true, dir: "C:/plugin/scripts" }),
  };

  return {
    deps, calls, state,
    clock: () => t,
    elapsed: () => t - start,        // เวลาที่ "ผ่านไป" ในเทส — อย่าใช้ clock() เทียบตัวเลขดิบ
    appendLog: (lines) => { text += lines.join("\n") + "\n"; },
    setLog: (s) => { text = s; },
    logText: () => text,
    events: (name) => calls.broadcast.filter((b) => b.evt.type === `studio-save-guard.${name}`),
  };
}

// รอบเซฟที่สมบูรณ์: กด → 0.3s publishType=2 → Saving → 10s ขึ้นคลาวด์ → Saved new changes
const happySchedule = (place) => [
  { afterMs: 1000, lines: [LINES.publish(), LINES.saving()] },
  { afterMs: 11000, lines: [LINES.cloud(), LINES.saved(undefined, place)] },
];

module.exports = { LINES, makeEnv, okLease, blockedLease, noLease, happySchedule };
