// ⏱ Run Clock — the daemon kills a run at 30 minutes and nobody inside the run is told.
// This plugin listens to the events the daemon already broadcasts, and a PostToolUse
// hook turns that into one line at minute 15 / 22 / 25 / 28 — plus a Landing Checklist
// five minutes before the cut.
//
// It starts nothing and stops nothing: the daemon owns the run, this only reads a clock.
// All arithmetic is in lib/clock.js, all storage in lib/store.js, the T-5 checklist in
// lib/checklist.js — index.js is wiring, so the offline suite can test the logic with
// no daemon running (tests/ is a SIBLING of this folder and never ships).
"use strict";

const { createStore } = require("./lib/store");
const clock = require("./lib/clock");

module.exports = (ctx) => {
  const store = createStore({ dir: ctx.dataDir, now: Date.now });
  const capMs = () => clock.capMsFrom(process.env);

  const log = (m) => { try { ctx.log("[run-clock] " + m); } catch {} };
  const emit = (data) => {
    try { ctx.broadcast({ type: "plugin.event", plugin: "run-clock", ...data }, false); } catch {}
  };

  function parseArgs(s) {
    const out = {};
    String(s || "").split(/\s+/).filter(Boolean).forEach((tok) => {
      const i = tok.indexOf("=");
      if (i > 0) out[tok.slice(0, i)] = tok.slice(i + 1);
    });
    return out;
  }

  function json(res, code, body) {
    res.writeHead(code, { "content-type": "application/json; charset=utf-8" });
    res.end(JSON.stringify(body));
  }

  // The answer for a task that is not running. Said the same way everywhere, because
  // spec §0's silence rule is the whole reason this plugin never guesses a startedAt.
  const notRunning = (task) => ({ ok: true, running: false, task: String(task || "") });

  function remainingFor(task) {
    const entry = store.get(task);
    if (!entry) return notRunning(task);
    const cap = capMs();
    const v = clock.view(entry, Date.now(), cap);
    const due = clock.dueCheckpoints(v.elapsedMs, cap, v.checkpointsFired);
    return {
      ok: true,
      ...v,
      due,
      landingDue: due.includes(clock.landingId()),
      landingCheckpoint: clock.landingId(),
      message: clock.message(v),
    };
  }

  return {
    // ---- events: the only time source (spec §0) ----------------------------
    onEvent(type, evt) {
      if (type === "task.started") {
        const e = store.start(evt);
        if (e) { log(`start ${e.task} agent=${e.agent} session=${e.session}`); emit({ action: "start", task: e.task, agent: e.agent }); }
      } else if (type === "task.completed" || type === "task.failed") {
        if (store.finish(evt)) { log(`end ${evt.task} (${type})`); emit({ action: "end", task: evt.task, why: type }); }
      }
    },

    // ---- agent / panel commands (spec §4) ----------------------------------
    onCommand(cmd, args, reply, payload) {
      const a = { ...parseArgs(args), ...(payload && typeof payload === "object" ? payload : {}) };

      if (cmd === "status") {
        if (a.task) return reply(remainingFor(a.task));
        const all = store.all();
        const runs = Object.keys(all).map((t) => remainingFor(t)).filter((r) => r.running);
        runs.sort((x, y) => y.elapsedMs - x.elapsedMs);
        return reply({
          ok: true,
          version: (ctx.manifest && ctx.manifest.version) || "?",
          now: Date.now(),
          capMs: capMs(),
          capMin: Math.round(capMs() / 60000),
          count: runs.length,
          runs,
          line: runs.length
            ? `⏱ ${runs.length} รอบกำลังวิ่ง — เก่าสุด ${runs[0].elapsedMin} นาที เหลือ ~${runs[0].remainingMin} นาที`
            : "⏱ ไม่มีรอบไหนกำลังวิ่ง",
        });
      }

      if (cmd === "history") {
        const entries = store.history(a.limit, a.task);
        return reply({ ok: true, count: entries.length, entries });
      }

      return reply({ ok: false, msg: `unknown command "${cmd}" — มีแค่ status / history` });
    },

    // ---- routes the hook talks to (spec §4) --------------------------------
    routes: {
      // GET /plugin/run-clock/remaining?task=<id>
      remaining(req, res) {
        let task = "";
        try { task = new URL(req.url, "http://x").searchParams.get("task") || ""; } catch {}
        if (!task) return json(res, 200, notRunning(""));
        return json(res, 200, remainingFor(task));
      },

      // POST /plugin/run-clock/fired {task, checkpoints:["15"]}
      // The store is the only arbiter of "already fired" — the hook prints what this
      // route says it claimed, so two tool calls in the same second cannot both talk.
      fired(req, res, { readBody }) {
        readBody(req, (body) => {
          let p = {};
          try { p = JSON.parse(body || "{}"); } catch {}
          const task = String(p.task || "");
          const ids = Array.isArray(p.checkpoints) ? p.checkpoints
            : (p.checkpoint ? [p.checkpoint] : []);
          if (!task || !ids.length) return json(res, 200, { ok: false, claimed: [], msg: "need task + checkpoints" });
          const r = store.claim(task, ids, { capMs: capMs() });
          if (r.claimed && r.claimed.length) {
            log(`checkpoint ${r.claimed.join(",")} fired for ${task}`);
            emit({ action: "checkpoint", task, checkpoints: r.claimed });
          }
          return json(res, 200, r);
        });
      },
    },
  };
};
