// The round store: data/rounds/<id>/ on disk.
//
//   round.json    meta (target, phases, image jobs, summary)
//   before.json   part snapshot taken by `before`
//   after.json    part snapshot taken by `after`
//   before.png    the StudioShot frame for the before (copied out of the gallery)
//   after.png     the StudioShot frame for the after
//   diff.json     the full diff, written when `after` closes the round
//   summary.txt   the one line, e.g. "15 parts changed · Bedroom + Lighting"
//
// Writes are atomic (temp + rename) so a crash mid-write can never leave a round
// with a half-parsed round.json -- the same pattern the plugin guide recommends.
"use strict";

const fs = require("fs");
const path = require("path");

const newId = () => Date.now().toString(36) + Math.random().toString(36).slice(2, 6);

function writeAtomic(file, text) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  const tmp = `${file}.${process.pid}.tmp`;
  fs.writeFileSync(tmp, text, "utf8");
  fs.renameSync(tmp, file);
}

const readJson = (file) => {
  try { return JSON.parse(fs.readFileSync(file, "utf8")); } catch { return null; }
};

module.exports = function store(dataDir) {
  const root = path.join(dataDir, "rounds");
  const dirOf = (id) => path.join(root, id);
  const fileOf = (id, name) => path.join(dirOf(id), name);

  const api = {
    root,
    dirOf,
    fileOf,

    ids() {
      try {
        return fs.readdirSync(root, { withFileTypes: true })
          .filter((e) => e.isDirectory())
          .map((e) => e.name);
      } catch { return []; }
    },

    read(id) {
      return readJson(fileOf(id, "round.json"));
    },

    // Newest first, by createdAt (falls back to the id, which is time-prefixed).
    list(limit = Infinity) {
      const all = api.ids().map((id) => api.read(id)).filter(Boolean);
      all.sort((a, b) => String(b.createdAt || b.id).localeCompare(String(a.createdAt || a.id)));
      return limit === Infinity ? all : all.slice(0, limit);
    },

    create(target) {
      const round = {
        id: newId(),
        target,
        status: "open",            // open -> closed (after landed) | failed
        createdAt: new Date().toISOString(),
        closedAt: null,
        before: null,              // { at, parts, truncated, image:{...} }
        after: null,
        summary: null,
        counts: null,
        error: null,
      };
      api.save(round);
      return round;
    },

    save(round) {
      round.updatedAt = new Date().toISOString();
      writeAtomic(fileOf(round.id, "round.json"), JSON.stringify(round, null, 2));
      return round;
    },

    // The raw part snapshot for one phase.
    saveSnapshot(id, phase, snap) {
      writeAtomic(fileOf(id, `${phase}.json`), JSON.stringify(snap, null, 2));
    },
    snapshot(id, phase) {
      return readJson(fileOf(id, `${phase}.json`));
    },

    saveDiff(id, diff, summary) {
      writeAtomic(fileOf(id, "diff.json"), JSON.stringify(diff, null, 2));
      writeAtomic(fileOf(id, "summary.txt"), summary + "\n");
    },
    diff(id) {
      return readJson(fileOf(id, "diff.json"));
    },
    summary(id) {
      try { return fs.readFileSync(fileOf(id, "summary.txt"), "utf8").trim(); } catch { return null; }
    },

    // Copy a StudioShot frame into the round. The gallery keeps the original --
    // the round gets its own copy so a round folder is self-contained.
    adoptImage(id, phase, src) {
      const dest = fileOf(id, `${phase}.png`);
      fs.mkdirSync(dirOf(id), { recursive: true });
      fs.copyFileSync(src, dest);
      return dest;
    },

    // The newest round still waiting for its `after` on this target.
    openRound(target) {
      return api.list().find((r) => r.status === "open" && r.target === target) || null;
    },
  };

  return api;
};

module.exports.newId = newId;
module.exports.writeAtomic = writeAtomic;
