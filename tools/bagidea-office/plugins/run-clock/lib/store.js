// ⏱ Run Clock — data/runs.json + data/history.json (spec.md §0, §4).
//
// Two files on purpose:
//   runs.json     — live runs only, keyed by task id, DELETED on task.completed/failed
//   history.json  — append-only list of checkpoints that actually fired; it outlives
//                   the run so `history` can still answer about a finished task
//                   (test-plan E2).
//
// Injected: the directory and the clock. No Date.now() inside, so tests own time.
"use strict";

const fs = require("fs");
const path = require("path");

const HISTORY_MAX = 2000;

function readJson(file, fallback) {
  try {
    const raw = fs.readFileSync(file, "utf8");
    const v = JSON.parse(raw);
    return v && typeof v === "object" ? v : fallback;
  } catch {
    // Missing or half-written: an unreadable clock file is never worth a throw —
    // onEvent is fire-and-forget (docs/guide/plugins.md) and a route must still answer.
    return fallback;
  }
}

// tmp + rename: a hook reading runs.json while a task starts must never see half a file.
function writeJson(file, value) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  const tmp = file + ".tmp";
  fs.writeFileSync(tmp, JSON.stringify(value, null, 2), "utf8");
  fs.renameSync(tmp, file);
}

function createStore(opts) {
  const dir = opts.dir;
  const now = opts.now || Date.now;
  const runsFile = path.join(dir, "runs.json");
  const histFile = path.join(dir, "history.json");

  const runs = () => readJson(runsFile, {});
  const hist = () => {
    const v = readJson(histFile, { entries: [] });
    return Array.isArray(v.entries) ? v.entries : [];
  };

  return {
    runsFile,
    histFile,

    // task.started — a re-run of the same task id starts clean, firedCheckpoints
    // included (test-plan A5). Nothing is merged from the previous life of that id.
    start(evt) {
      const task = String((evt && evt.task) || "").trim();
      if (!task) return null;
      const all = runs();
      const entry = {
        task,
        agent: String((evt && evt.agent) || ""),
        session: String((evt && evt.session) || ""),
        title: String((evt && evt.title) || ""),
        startedAt: now(),
        firedCheckpoints: [],
      };
      all[task] = entry;
      writeJson(runsFile, all);
      return entry;
    },

    // task.completed / task.failed — a finished task has no clock (spec §0).
    finish(evt) {
      const task = String((evt && evt.task) || "").trim();
      if (!task) return false;
      const all = runs();
      if (!(task in all)) return false;
      delete all[task];
      writeJson(runsFile, all);
      return true;
    },

    get(task) {
      const all = runs();
      const e = all[String(task || "")];
      return e || null;      // no entry = not running. Never a fabricated startedAt.
    },

    all() {
      return runs();
    },

    // The only writer of firedCheckpoints, and the reason the hook cannot double-fire:
    // read → filter what is already there → write → report ONLY what this call added.
    // Two hooks racing in the same minute: the second one gets claimed: [] and stays
    // silent (test-plan B2).
    claim(task, ids, extra) {
      const key = String(task || "");
      const all = runs();
      const entry = all[key];
      if (!entry) return { ok: true, running: false, claimed: [] };
      const already = new Set(Array.isArray(entry.firedCheckpoints) ? entry.firedCheckpoints : []);
      const claimed = [];
      for (const id of ids || []) {
        const s = String(id);
        if (already.has(s)) continue;
        already.add(s);
        claimed.push(s);
      }
      if (!claimed.length) {
        return { ok: true, running: true, claimed: [], firedCheckpoints: Array.from(already) };
      }
      entry.firedCheckpoints = Array.from(already);
      writeJson(runsFile, all);

      const at = now();
      const entries = hist();
      for (const id of claimed) {
        entries.push({
          task: key,
          agent: entry.agent || "",
          session: entry.session || "",
          checkpoint: id,
          at,
          elapsedMs: at - Number(entry.startedAt),
          ...(extra && extra.capMs ? { capMs: extra.capMs } : {}),
        });
      }
      writeJson(histFile, { entries: entries.slice(-HISTORY_MAX) });
      return { ok: true, running: true, claimed, firedCheckpoints: entry.firedCheckpoints.slice() };
    },

    history(limit, task) {
      let entries = hist();
      if (task) entries = entries.filter((e) => e.task === String(task));
      const n = Number(limit) > 0 ? Number(limit) : 30;
      return entries.slice(-n).reverse();     // newest first (spec §4)
    },
  };
}

module.exports = { createStore, readJson, writeJson };
