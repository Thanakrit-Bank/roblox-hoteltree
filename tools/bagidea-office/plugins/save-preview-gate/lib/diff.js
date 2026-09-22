// The diff engine: two part snapshots in, added/removed/changed out, grouped by
// top-level model, plus the one-line summary the panel shows.
//
// Pure: no fs, no ctx, no network. That is what lets tests/smoke.js run it on a
// fixture pair without a daemon (and what lets the panel reuse it later).
"use strict";

// Float slop. Studio hands back CFrame/Size as doubles; a part that was never
// touched can still read back a few ulps off after a round trip through JSON.
// 1e-4 studs is far below anything a human would call "moved".
const EPS = 1e-4;

// Every field a snapshot records for one part, and how to compare it.
// Order matters: it is the order `changes` are reported in.
const FIELDS = [
  ["class", (a, b) => a === b],
  ["cframe", sameNums],
  ["size", sameNums],
  ["color", sameNums],
  ["material", (a, b) => a === b],
  ["name", (a, b) => a === b],
];

function sameNums(a, b) {
  if (!Array.isArray(a) || !Array.isArray(b) || a.length !== b.length) return a === b;
  for (let i = 0; i < a.length; i++) if (Math.abs(Number(a[i]) - Number(b[i])) > EPS) return false;
  return true;
}

// Which top-level model a part belongs to. The snapshot writes it (the first path
// segment below the round's target); parts sitting directly on the target fall back
// to their own name, so a summary never says "(root)" when it can say something.
const groupOf = (p) => p.group || p.name || "(root)";

// A part's identity across the two snapshots. The full instance path: stable for an
// edit that moves/resizes/recolours a part, and deliberately NOT stable when a part
// is renamed or reparented — that reads as removed+added, which is the honest answer
// (the plugin cannot know a renamed part is "the same one").
const keyOf = (p) => p.path || p.name;

function indexParts(snap) {
  const m = new Map();
  for (const p of (snap && snap.parts) || []) m.set(keyOf(p), p);
  return m;
}

function whatChanged(a, b) {
  const out = [];
  for (const [field, same] of FIELDS) if (!same(a[field], b[field])) out.push(field);
  return out;
}

function bump(groups, name, kind) {
  let g = groups.get(name);
  if (!g) groups.set(name, (g = { group: name, added: 0, removed: 0, changed: 0, total: 0 }));
  g[kind]++;
  g.total++;
}

/**
 * Diff two snapshots (the shape lib/rounds.js stores as before.json / after.json).
 * Returns plain data — safe to JSON.stringify straight into diff.json.
 */
function diffSnapshots(before, after) {
  const A = indexParts(before);
  const B = indexParts(after);
  const groups = new Map();

  const added = [];
  const removed = [];
  const changed = [];

  for (const [key, b] of B) {
    const a = A.get(key);
    if (!a) {
      added.push({ path: key, name: b.name, class: b.class, group: groupOf(b) });
      bump(groups, groupOf(b), "added");
      continue;
    }
    const fields = whatChanged(a, b);
    if (fields.length) {
      changed.push({ path: key, name: b.name, class: b.class, group: groupOf(b), fields });
      bump(groups, groupOf(b), "changed");
    }
  }
  for (const [key, a] of A) {
    if (B.has(key)) continue;
    removed.push({ path: key, name: a.name, class: a.class, group: groupOf(a) });
    bump(groups, groupOf(a), "removed");
  }

  const counts = { added: added.length, removed: removed.length, changed: changed.length };
  const total = counts.added + counts.removed + counts.changed;

  return {
    target: (after && after.target) || (before && before.target) || null,
    counts,
    total,
    before: { parts: A.size, at: before && before.at },
    after: { parts: B.size, at: after && after.at },
    // Busiest group first, ties broken by name so the summary line is deterministic.
    groups: [...groups.values()].sort((x, y) => y.total - x.total || x.group.localeCompare(y.group)),
    added,
    removed,
    changed,
  };
}

/**
 * The one line the owner reads: "15 parts changed · Bedroom + Lighting".
 * `changed` here means touched in any way — added, removed or modified — because
 * that is the number a human means by "how much moved in this round".
 */
function summaryLine(d, { maxGroups = 3 } = {}) {
  if (!d || !d.total) return "no parts changed";
  const head = `${d.total} ${d.total === 1 ? "part" : "parts"} changed`;
  const names = d.groups.map((g) => g.group);
  if (!names.length) return head;
  const shown = names.slice(0, maxGroups);
  const rest = names.length - shown.length;
  return `${head} · ${shown.join(" + ")}${rest ? ` + ${rest} more` : ""}`;
}

module.exports = { diffSnapshots, summaryLine, groupOf, keyOf, EPS, FIELDS };
