// Baseline regression for M3-session (v0.1.5 → v0.1.6).
//
//   node tests/baseline-regression.js
//
// tests/baseline-m3-index.js is a byte-for-byte copy of the index.js that was DEPLOYED as
// v0.1.5. This boots it and the current index.js side by side on throwaway data dirs,
// feeds both the identical inputs, and asserts that everything M1/M2/M2.1/M3 promised is
// still answered the same way — and that the only differences are the three the
// M3-session card asked for, which are listed explicitly below so they can never drift in
// silently.
"use strict";

const fs = require("fs");
const os = require("os");
const path = require("path");

const NEW = fs.readFileSync(path.join(__dirname, "..", "index.js"), "utf8");
const OLD = fs.readFileSync(path.join(__dirname, "baseline-m3-index.js"), "utf8");

let seq = 0;
function boot(src) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "studio-lease-reg-"));
  const dataDir = path.join(dir, "data");
  fs.mkdirSync(dataDir);
  const modFile = path.join(dir, `index-${++seq}.js`);
  fs.writeFileSync(modFile, src);
  const ctx = {
    dataDir, pluginDir: dir, manifest: { id: "studio-lease", version: "test" },
    reg: { agents: { "oribe-souta": { name: "Oribe Souta" }, "kaede-rin": { name: "Kaede Rin" } } },
    broadcast() {}, feed() {}, log() {},
  };
  const mod = require(modFile)(ctx);
  return {
    mod,
    cmd: (name, input) => new Promise((res) => mod.onCommand(name, input, res, null)),
    held: () => Object.values(JSON.parse(fs.readFileSync(path.join(dataDir, "leases.json"), "utf8")).leases)
      .map((l) => `${l.agent}/${l.turn || "-"}/${l.session || "-"}@${l.studioId}`).sort(),
  };
}

// Each scenario is a function of a booted plugin that returns a JSON-able answer. Run
// against both builds, the two answers must be identical — unless the scenario is listed
// in CHANGED, where they must differ.
const scenarios = {
  async "acquire on a free studio"(p) {
    const r = await p.cmd("acquire", { agent: "oribe-souta", studioId: "s", turn: "tA", session: "sA", ttlSec: 900 });
    return { ok: r.ok, status: r.status, scoped: r.scoped, owner: r.owner, turn: r.turn, session: r.session,
      ttlSec: r.ttlSec, ttlSecDefault: r.ttlSecDefault, ttlSecMax: r.ttlSecMax, renewed: r.renewed };
  },
  async "a second agent is refused with the holder's details"(p) {
    await p.cmd("acquire", { agent: "oribe-souta", studioId: "s", turn: "tA", session: "sA" });
    const r = await p.cmd("acquire", { agent: "kaede-rin", studioId: "s", turn: "tR", session: "sR" });
    return { ok: r.ok, status: r.status, holder: r.holder, holderName: r.holderName,
      holderTurn: r.holderTurn, holderSession: r.holderSession };
  },
  async "ttl default, clamp and renew echo"(p) {
    const a = await p.cmd("acquire", { agent: "oribe-souta", studioId: "d1", turn: "tA", session: "sA" });
    const b = await p.cmd("acquire", { agent: "kaede-rin", studioId: "d2", turn: "tR", ttlSec: 99999 });
    const c = await p.cmd("renew", { leaseId: b.leaseId, ttlSec: 120 });
    return { def: [a.ttlSec, a.ttlSecRequested, a.ttlClamped], clamp: [b.ttlSec, b.ttlSecRequested, b.ttlClamped],
      renew: [c.ttlSec, c.ttlSecRequested, c.ttlClamped, c.expiresInSec] };
  },
  async "release by leaseId, then renew answers 404"(p) {
    const a = await p.cmd("acquire", { agent: "oribe-souta", studioId: "s", turn: "tA" });
    const rel = await p.cmd("release", { leaseId: a.leaseId });
    const ren = await p.cmd("renew", { leaseId: a.leaseId });
    return { relOk: rel.ok, relCount: rel.count, renOk: ren.ok, renStatus: ren.status };
  },
  async "release by agent drops every lease that agent holds"(p) {
    await p.cmd("acquire", { agent: "oribe-souta", studioId: "s1", turn: "tA" });
    await p.cmd("acquire", { agent: "oribe-souta", studioId: "s2", turn: "tB" });
    await p.cmd("acquire", { agent: "kaede-rin", studioId: "s3", turn: "tR" });
    await p.cmd("release", { agent: "oribe-souta" });
    return p.held();
  },
  async "renew by a different agent is refused"(p) {
    const a = await p.cmd("acquire", { agent: "oribe-souta", studioId: "s", turn: "tA" });
    const r = await p.cmd("renew", { leaseId: a.leaseId, agent: "kaede-rin" });
    return { ok: r.ok, status: r.status, holder: r.holder };
  },
  async "unknown command"(p) {
    const r = await p.cmd("frobnicate", {});
    return { ok: r.ok, msg: r.msg };
  },
  async "M2.1 — work.done frees only the lease bound to that card"(p) {
    await p.cmd("acquire", { agent: "oribe-souta", studioId: "s1", reason: "card1", turn: "tA", session: "sA" });
    await p.cmd("acquire", { agent: "oribe-souta", studioId: "s2", reason: "card2", turn: "tB", session: "sB" });
    p.mod.onEvent("work.done", { item: { id: "card1", owner: "oribe-souta" }, by: "you" });
    return p.held();
  },
  async "M3 — a turn-only lease dies on its own turn's end"(p) {
    await p.cmd("acquire", { agent: "oribe-souta", studioId: "s", turn: "tA" });
    p.mod.onEvent("task.completed", { agent: "oribe-souta", task: "tA", session: "sX" });
    return p.held();
  },
  async "M3 — a turn-only lease survives a sibling run's turn ending"(p) {
    await p.cmd("acquire", { agent: "oribe-souta", studioId: "s", turn: "tA" });
    p.mod.onEvent("task.completed", { agent: "oribe-souta", task: "tB", session: "sB" });
    return p.held();
  },
  async "M3 — an unscoped lease is still freed by agent match alone"(p) {
    await p.cmd("acquire", { agent: "oribe-souta", studioId: "s" });
    p.mod.onEvent("task.completed", { agent: "oribe-souta", task: "tZ", session: "sZ" });
    return p.held();
  },
  async "M3 — another agent's lease is never touched"(p) {
    await p.cmd("acquire", { agent: "kaede-rin", studioId: "s", turn: "tR", session: "sR" });
    p.mod.onEvent("task.completed", { agent: "oribe-souta", task: "tA", session: "sA" });
    return p.held();
  },
  async "M3 — an event with no session falls back to the turn rule"(p) {
    await p.cmd("acquire", { agent: "oribe-souta", studioId: "s", turn: "tA", session: "sA" });
    p.mod.onEvent("task.completed", { agent: "oribe-souta", task: "tA" });
    return p.held();
  },
  async "status names the holder's run"(p) {
    await p.cmd("acquire", { agent: "oribe-souta", studioId: "s", turn: "tA", session: "sA", reason: "r" });
    const r = await p.cmd("status", { agent: "oribe-souta" });
    const l = (r.leaves || r.leases || [])[0] || {};
    return { count: r.count, turn: l.turn, session: l.session, owner: l.owner, scoped: l.scoped, holder: r.holder };
  },

  // ---- the three deliberate changes (must DIFFER) ---------------------------------
  async "CHANGED — another turn of the same session no longer frees it"(p) {
    await p.cmd("acquire", { agent: "oribe-souta", studioId: "s", turn: "tA", session: "sA" });
    p.mod.onEvent("task.completed", { agent: "oribe-souta", task: "tB", session: "sA" });
    return p.held();
  },
  async "CHANGED — another session no longer frees it on a turn-id collision"(p) {
    await p.cmd("acquire", { agent: "oribe-souta", studioId: "s", turn: "tA", session: "sA" });
    p.mod.onEvent("task.completed", { agent: "oribe-souta", task: "tA", session: "sB" });
    return p.held();
  },
  async "CHANGED — a session-only lease outlives the turns inside its session"(p) {
    await p.cmd("acquire", { agent: "oribe-souta", studioId: "s", session: "sA" });
    p.mod.onEvent("task.completed", { agent: "oribe-souta", task: "tA", session: "sA" });
    return p.held();
  },
  async "CHANGED — the same run's next turn takes the turn scope with it"(p) {
    await p.cmd("acquire", { agent: "oribe-souta", studioId: "s", turn: "tA", session: "sA" });
    const r = await p.cmd("acquire", { agent: "oribe-souta", studioId: "s", turn: "tB", session: "sA" });
    return { flagged: !!r.sameAgentOtherTurn, turn: r.turn, held: p.held() };
  },
};

async function main() {
  let same = 0, changed = 0, bad = 0;
  for (const [name, fn] of Object.entries(scenarios)) {
    const mustDiffer = name.startsWith("CHANGED");
    const a = JSON.stringify(await fn(boot(OLD)));
    const b = JSON.stringify(await fn(boot(NEW)));
    const ok = mustDiffer ? a !== b : a === b;
    if (!ok) bad++; else if (mustDiffer) changed++; else same++;
    console.log(`  ${ok ? "PASS" : "FAIL"}  ${name}`);
    if (!ok) console.log(`        v0.1.5 ${a}\n        v0.1.6 ${b}`);
    else if (mustDiffer) console.log(`        v0.1.5 ${a}\n        v0.1.6 ${b}`);
  }
  console.log(`\n${bad ? `${bad} FAILED` : `all ${same + changed} scenarios agree with the v0.1.5 baseline ` +
    `(${same} identical, ${changed} deliberately changed)`}`);
  process.exit(bad ? 1 : 0);
}

main().catch((e) => { console.error("regression run failed:", e); process.exit(2); });
