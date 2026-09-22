// Proof for M2.1 + M3 — an event must only release the leases it actually owns.
//
//   node tests/event-scope-proof.js
//
// M3 (v0.1.5): a task.completed carries {agent, task, session}. Until v0.1.5 the plugin
// matched on `agent` alone, so ANY run of that agent id ending swept every lease the id
// held — 2026-09-20 22:33:35, lease l_13dc1b817cc5 (reason=full3-guard) was released
// by:event:task.completed after 103 s because a SECOND oribe-souta session finished its
// turn. v0.1.5 records the owning run (turn=OFFICE_TASK, and session= when the caller
// knows it) on the lease and requires it to match. The M3 table below is run twice for
// the same reason the M2.1 table is: once against index.js, once against a build with the
// v0.1.4 line patched back in, so a pass means the test can still see the bug.
//
// The 2026-09-20 incident: the CEO closed Souta's M2 card (wmu8r5*) while a second
// Souta session was mid-work on the HotelSuite economy card. v0.1.3's onEvent took
// work.done to mean "that agent's turn ended" and released EVERY lease the card's owner
// held — the economy session lost the Studio 19 s after renewing it for 900 s
// (history: released by:event:work.done, heldSec 454).
//
// v0.1.4: work.done only releases the lease explicitly bound to that card, i.e. acquired
// with reason=<cardId>. task.completed (a real turn ending) keeps releasing by agent.
//
// This runs the plugin factory in-process against a throwaway dataDir — no daemon, no
// Studio, no card board touched. Every case is then re-run against a LEGACY build of the
// same file with the v0.1.3 work.done line patched back in, so the suite proves it can
// still see the bug instead of passing on both.
"use strict";

const fs = require("fs");
const os = require("os");
const path = require("path");

const SRC = path.join(__dirname, "..", "index.js");
const source = fs.readFileSync(SRC, "utf8");

// The whole work.done branch as v0.1.4 writes it …
const FIXED_BRANCH = [
  "      if (type !== \"work.done\") return;",
  "      const cardId = String((evt.item && evt.item.id) || \"\").trim();",
  "      if (!cardId) return;",
  "      for (const l of leasesForCard(cardId)) release({ leaseId: l.leaseId }, { by: `event:${type}` });",
].join("\n");
// … swapped for what v0.1.3 did: release every lease of the card's owner and of whoever
// closed it, with no look at the card id at all.
const LEGACY_BRANCH = [
  "      if (type !== \"work.done\") return;",
  "      for (const a of new Set([evt.item && evt.item.owner, evt.by].filter((x) => x && x !== \"you\").map(String)))",
  "        release({ agent: a }, { by: `event:${type}` });",
].join("\n");

if (!source.includes(FIXED_BRANCH)) {
  console.error("cannot find the v0.1.4 work.done branch in index.js — update this test's anchor");
  process.exit(2);
}
const legacySource = source.replace(FIXED_BRANCH, LEGACY_BRANCH);

// The same trick for M3: v0.1.5's task.completed line …
const FIXED_TASK = "        if (agent) release({ agent }, { by: `event:${type}`, match: (l) => scopeMatches(l, evt) });";
// … swapped for v0.1.4's, which released by agent id and never looked at the run.
const LEGACY_TASK = "        if (agent) release({ agent }, { by: `event:${type}` });";
if (!source.includes(FIXED_TASK)) {
  console.error("cannot find the v0.1.5 task.completed branch in index.js — update this test's anchor");
  process.exit(2);
}
const legacyTaskSource = source.replace(FIXED_TASK, LEGACY_TASK);

// ---- M3-session (v0.1.6) -----------------------------------------------------------
// The office now sets OFFICE_SESSION (daemon/server.js), so `session` is a real owner key.
// v0.1.6 makes it a NECESSARY condition instead of a second way in, and stops a turn
// ending from freeing a lease that is scoped to the whole session. The witness build for
// this table is v0.1.5's matcher — the OR rule — patched back in.
const FIXED_MATCH = [
  "  const scopeMatches = (lease, evt) => {",
  "    if (!hasScope(lease)) return true;",
  "    const turn = String((evt && evt.task) || \"\").trim();",
  "    const session = String((evt && evt.session) || \"\").trim();",
  "    // A session the event names and the lease does not belong to: not ours, hands off.",
  "    if (lease.session && session && lease.session !== session) return false;",
  "    // Turn-scoped (with or without a session): only its own turn ending frees it.",
  "    if (lease.turn) return !!turn && lease.turn === turn;",
  "    // Session-only lease: the turns inside a session end all the time — the session",
  "    // itself has no \"ended\" event, so nothing here may free it.",
  "    return false;",
  "  };",
].join("\n");
const LEGACY_MATCH = [
  "  const scopeMatches = (lease, evt) => {",
  "    if (!hasScope(lease)) return true;",
  "    const turn = String((evt && evt.task) || \"\").trim();",
  "    const session = String((evt && evt.session) || \"\").trim();",
  "    if (lease.turn && turn && lease.turn === turn) return true;",
  "    if (lease.session && session && lease.session === session) return true;",
  "    return false;",
  "  };",
].join("\n");
if (!source.includes(FIXED_MATCH)) {
  console.error("cannot find the v0.1.6 scopeMatches body in index.js — update this test's anchor");
  process.exit(2);
}
const legacyMatchSource = source.replace(FIXED_MATCH, LEGACY_MATCH);

// ---- harness ---------------------------------------------------------------------
let seq = 0;
function boot(src) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "studio-lease-m21-"));
  const dataDir = path.join(dir, "data");
  fs.mkdirSync(dataDir);
  const modFile = path.join(dir, `index-${++seq}.js`);   // fresh path = fresh require cache
  fs.writeFileSync(modFile, src);
  const feed = [];
  const ctx = {
    dataDir, pluginDir: dir, manifest: { id: "studio-lease", version: "test" },
    reg: { agents: { "oribe-souta": { name: "Oribe Souta" }, "kaede-rin": { name: "Kaede Rin" } } },
    broadcast() {}, feed(line) { feed.push(line); }, log() {},
  };
  const mod = require(modFile)(ctx);
  return {
    mod, feed, dataDir,
    state: () => JSON.parse(fs.readFileSync(path.join(dataDir, "leases.json"), "utf8")),
    // the plugin answers commands through onCommand(cmd, args, reply) — the same path
    // agents use, so the test drives exactly what production drives.
    cmd: (name, input) => new Promise((res) => mod.onCommand(name, input, res, null)),
  };
}

const held = (p) => Object.values(p.state().leases).map((l) => `${l.agent}@${l.studioId}:${l.reason || "-"}`).sort();
// M3 needs the owning run in the picture, or "the lease survived" says nothing about WHOSE.
const heldRuns = (p) => Object.values(p.state().leases)
  .map((l) => `${l.agent}/${l.turn || l.session || "-"}@${l.studioId}`).sort();

// ---- the cases -------------------------------------------------------------------
// Each case sets up leases, fires one event, and says which leases must survive.
// `expectLegacy` is what v0.1.3 did — the column that proves the test has teeth.
const CARD = "wmu8r5aaf1c";        // the card that gets closed
const OTHER = "wmu8qeepb17";       // the economy card the other session is working

const cases = [
  {
    name: "work.done: owner's OTHER live lease survives (the 2026-09-20 bug)",
    leases: [{ agent: "oribe-souta", studioId: "economy", reason: OTHER, ttlSec: 900 }],
    event: ["work.done", { item: { id: CARD, owner: "oribe-souta" }, from: "doing", by: "you" }],
    expect: ["oribe-souta@economy:" + OTHER],
    expectLegacy: [],
  },
  {
    name: "work.done: the lease BOUND to that card (reason=<cardId>) is released",
    leases: [{ agent: "oribe-souta", studioId: "default", reason: CARD, ttlSec: 900 }],
    event: ["work.done", { item: { id: CARD, owner: "oribe-souta" }, from: "doing", by: "you" }],
    expect: [],
    expectLegacy: [],
  },
  {
    name: "work.done: bound lease goes, the same agent's unbound one stays",
    leases: [
      { agent: "oribe-souta", studioId: "default", reason: CARD, ttlSec: 900 },
      { agent: "oribe-souta", studioId: "economy", reason: OTHER, ttlSec: 900 },
    ],
    event: ["work.done", { item: { id: CARD, owner: "oribe-souta" }, from: "doing", by: "you" }],
    expect: ["oribe-souta@economy:" + OTHER],
    expectLegacy: [],
  },
  {
    name: "work.done: a lease with no reason at all is never released by a card",
    leases: [{ agent: "oribe-souta", studioId: "default", reason: "", ttlSec: 900 }],
    event: ["work.done", { item: { id: CARD, owner: "oribe-souta" }, from: "doing", by: "you" }],
    expect: ["oribe-souta@default:-"],
    expectLegacy: [],
  },
  {
    name: "work.done: reason=<cardId> wins even when another agent holds it",
    leases: [{ agent: "kaede-rin", studioId: "default", reason: CARD, ttlSec: 900 }],
    event: ["work.done", { item: { id: CARD, owner: "oribe-souta" }, from: "doing", by: "you" }],
    expect: [],
    expectLegacy: ["kaede-rin@default:" + CARD],   // legacy released by owner, so Rin's stayed
  },
  {
    name: "work.done: the closer (by=) no longer loses their own unrelated lease",
    leases: [{ agent: "kaede-rin", studioId: "rin-studio", reason: "play test", ttlSec: 900 }],
    event: ["work.done", { item: { id: CARD, owner: "oribe-souta" }, from: "doing", by: "kaede-rin" }],
    expect: ["kaede-rin@rin-studio:play test"],
    expectLegacy: [],
  },
  {
    name: "work.done with no item.id releases nothing",
    leases: [{ agent: "oribe-souta", studioId: "default", reason: CARD, ttlSec: 900 }],
    event: ["work.done", { item: { owner: "oribe-souta" }, by: "you" }],
    expect: ["oribe-souta@default:" + CARD],
    expectLegacy: [],
  },
  {
    name: "task.completed still releases every lease that agent holds (unchanged)",
    leases: [
      { agent: "oribe-souta", studioId: "default", reason: CARD, ttlSec: 900 },
      { agent: "oribe-souta", studioId: "economy", reason: OTHER, ttlSec: 900 },
      { agent: "kaede-rin", studioId: "rin-studio", reason: "play test", ttlSec: 900 },
    ],
    event: ["task.completed", { agent: "oribe-souta", task: "…", session: "s1" }],
    expect: ["kaede-rin@rin-studio:play test"],
    expectLegacy: ["kaede-rin@rin-studio:play test"],
  },
];

// ---- M3: owner = agent + the run that took the lease ------------------------------
// Two runs of the SAME agent id. tA/sA is the session that holds the Studio; tB/sB is the
// sibling session whose turn ends. `expectLegacy` is v0.1.4 — agent-only matching.
const A = { turn: "tA", session: "sA" };
const B = { turn: "tB", session: "sB" };
const SOUTA = "oribe-souta";

const m3cases = [
  {
    name: "task.completed from ANOTHER run of the same agent leaves the lease alone (the 22:33:35 bug)",
    leases: [{ agent: SOUTA, studioId: "default", reason: "full3-guard", ttlSec: 900, ...A }],
    event: ["task.completed", { agent: SOUTA, task: B.turn, session: B.session }],
    expect: [`${SOUTA}/tA@default`],
    expectLegacy: [],
  },
  {
    name: "task.completed from the run that TOOK it still releases it",
    leases: [{ agent: SOUTA, studioId: "default", reason: "full3-guard", ttlSec: 900, ...A }],
    event: ["task.completed", { agent: SOUTA, task: A.turn, session: A.session }],
    expect: [],
    expectLegacy: [],
  },
  {
    // CHANGED in v0.1.6 (M3-session). v0.1.5 released here on the session match alone;
    // now a session-only lease outlives the turns inside its session — see the
    // "session scope" table below, case 3.
    name: "session-only lease: another turn of that same session does NOT release it (v0.1.6)",
    leases: [{ agent: SOUTA, studioId: "default", ttlSec: 900, session: "sA" }],
    event: ["task.completed", { agent: SOUTA, task: B.turn, session: "sA" }],
    expect: [`${SOUTA}/sA@default`],
    expectLegacy: [],
  },
  {
    name: "a lease with NO owner scope keeps the pre-M3 behaviour — agent match releases it",
    leases: [{ agent: SOUTA, studioId: "default", reason: "legacy lease", ttlSec: 900 }],
    event: ["task.completed", { agent: SOUTA, task: B.turn, session: B.session }],
    expect: [],
    expectLegacy: [],
  },
  {
    name: "one run ending frees only ITS lease, not the agent's other one",
    leases: [
      { agent: SOUTA, studioId: "default", ttlSec: 900, ...A },
      { agent: SOUTA, studioId: "economy", ttlSec: 900, ...B },
    ],
    event: ["task.completed", { agent: SOUTA, task: A.turn, session: A.session }],
    expect: [`${SOUTA}/tB@economy`],
    expectLegacy: [],
  },
  {
    name: "another agent's lease is untouched whatever the run",
    leases: [{ agent: "kaede-rin", studioId: "rin-studio", reason: "play test", ttlSec: 900, turn: "tR" }],
    event: ["task.completed", { agent: SOUTA, task: A.turn, session: A.session }],
    expect: ["kaede-rin/tR@rin-studio"],
    expectLegacy: ["kaede-rin/tR@rin-studio"],
  },
  {
    name: "a task.completed carrying no task/session frees the unscoped lease only",
    leases: [
      { agent: SOUTA, studioId: "default", ttlSec: 900, ...A },
      { agent: SOUTA, studioId: "economy", ttlSec: 900 },
    ],
    event: ["task.completed", { agent: SOUTA }],
    expect: [`${SOUTA}/tA@default`],
    expectLegacy: [],
  },
  {
    name: "M2.1 unchanged: work.done reason=<cardId> frees exactly that lease, whatever run took it",
    leases: [
      { agent: SOUTA, studioId: "default", reason: CARD, ttlSec: 900, ...A },
      { agent: SOUTA, studioId: "economy", reason: OTHER, ttlSec: 900, ...B },
    ],
    event: ["work.done", { item: { id: CARD, owner: SOUTA }, from: "doing", by: "you" }],
    expect: [`${SOUTA}/tB@economy`],
    expectLegacy: [`${SOUTA}/tB@economy`],   // this build only patches task.completed
  },
];

// ---- M3-session: the three cases the card asks for ---------------------------------
// One agent id, ONE session (sA) whose work spans several turns, and a sibling session sB.
// `expectLegacy` here is v0.1.5 — the OR rule — which released in all three.
const m3sessionCases = [
  {
    name: "another TURN of the same session ending does not release that session's lease",
    leases: [{ agent: SOUTA, studioId: "default", reason: "hotelsuite", ttlSec: 900, turn: "tA", session: "sA" }],
    event: ["task.completed", { agent: SOUTA, task: "tB", session: "sA" }],
    expect: [`${SOUTA}/tA@default`],
    expectLegacy: [],                       // v0.1.5: session matched ⇒ swept
  },
  {
    name: "another SESSION of the same agent never releases it — even on a turn-id collision",
    leases: [{ agent: SOUTA, studioId: "default", reason: "hotelsuite", ttlSec: 900, turn: "tA", session: "sA" }],
    event: ["task.completed", { agent: SOUTA, task: "tA", session: "sB" }],
    expect: [`${SOUTA}/tA@default`],
    expectLegacy: [],                       // v0.1.5: turn matched ⇒ swept
  },
  {
    name: "session-scoped lease: the turn that took it ends, the session lives on ⇒ kept",
    leases: [{ agent: SOUTA, studioId: "default", reason: "hotelsuite", ttlSec: 900, session: "sA" }],
    event: ["task.completed", { agent: SOUTA, task: "tA", session: "sA" }],
    expect: [`${SOUTA}/sA@default`],
    expectLegacy: [],                       // v0.1.5: session matched ⇒ swept
  },
];

async function run(src, label, key, list = cases, proj = held) {
  const results = [];
  for (const c of list) {
    const p = boot(src);
    for (const l of c.leases) await p.cmd("acquire", l);
    p.mod.onEvent(c.event[0], c.event[1]);
    const got = proj(p);
    const want = c[key];
    results.push({ name: c.name, ok: JSON.stringify(got) === JSON.stringify(want), got, want, plugin: p });
  }
  console.log(`\n=== ${label} ===`);
  for (const r of results) {
    // The case names describe v0.1.4. In the legacy table they would read as lies, so
    // that table prints what the old code actually left behind instead.
    const what = key === "expect" ? r.name : `${r.name}\n        → the old build left ${JSON.stringify(r.got)}`;
    console.log(`  ${r.ok ? "PASS" : "FAIL"}  ${what}`);
    if (!r.ok) console.log(`        want ${JSON.stringify(r.want)}\n        got  ${JSON.stringify(r.got)}`);
  }
  return results;
}

async function main() {
  const fixed = await run(source, "work.done scope — index.js as it stands", "expect");

  // Same cases, legacy work.done line. These must match v0.1.3's behaviour — which is how
  // we know case 1 would still catch the regression if somebody undid the fix.
  const legacy = await run(legacySource, "v0.1.3 work.done behaviour, replayed (regression witness)", "expectLegacy");

  // ---- M3 -------------------------------------------------------------------------
  const m3 = await run(source, "task.completed owner scope (M3) — index.js as it stands",
    "expect", m3cases, heldRuns);
  const m3legacy = await run(legacyTaskSource, "v0.1.4 task.completed behaviour, replayed (regression witness)",
    "expectLegacy", m3cases, heldRuns);
  // ---- M3-session ------------------------------------------------------------------
  const m3s = await run(source, "session scope (M3-session) — index.js as it stands",
    "expect", m3sessionCases, heldRuns);
  const m3sLegacy = await run(legacyMatchSource, "v0.1.5 OR-matching, replayed (regression witness)",
    "expectLegacy", m3sessionCases, heldRuns);
  // All three session cases must differ between the builds, or the table is decoration.
  const m3sBugSeen = m3sessionCases.every((_, i) =>
    m3s[i].got.length === 1 && m3sLegacy[i].got.length === 0);

  // The M3 bug, stated once: the sibling-run case must differ between the two builds.
  const m3BugSeen = JSON.stringify(m3[0].got) !== JSON.stringify(m3legacy[0].got)
    && m3legacy[0].got.length === 0 && m3[0].got.length === 1;

  // The bug itself, stated once: case 1 must differ between the two builds.
  const bugSeen = JSON.stringify(fixed[0].got) !== JSON.stringify(legacy[0].got)
    && legacy[0].got.length === 0 && fixed[0].got.length === 1;

  // The release must be recorded as coming from the event, not from a request.
  const bound = boot(source);
  await bound.cmd("acquire", { agent: "oribe-souta", studioId: "default", reason: CARD, ttlSec: 900 });
  bound.mod.onEvent("work.done", { item: { id: CARD, owner: "oribe-souta" }, by: "you" });
  const last = bound.state().history.slice(-1)[0];
  const byOk = last && last.kind === "released" && last.by === "event:work.done" && last.reason === CARD;
  const feedOk = bound.feed.some((l) => l.startsWith("🔓") && l.includes("(turn ended)"));

  // (d) status must name the run holding each lease, not just the agent id.
  const st = boot(source);
  await st.cmd("acquire", { agent: SOUTA, studioId: "default", reason: "full3-guard", ttlSec: 900, ...A });
  const sBody = await st.cmd("status", { agent: SOUTA });
  const sl = (sBody.leases || [])[0] || {};
  const statusOk = sl.turn === "tA" && sl.session === "sA" && sl.owner === `${SOUTA}/turn tA · session sA`;
  const histOk = (st.state().history.slice(-1)[0] || {}).turn === "tA";

  // (e) acquire/renew must state the TTL they actually granted.
  const tt = boot(source);
  const tDefault = await tt.cmd("acquire", { agent: SOUTA, studioId: "d1", ...A });
  const tClamped = await tt.cmd("acquire", { agent: "kaede-rin", studioId: "d2", ttlSec: 99999, turn: "tR" });
  const tRenew = await tt.cmd("renew", { leaseId: tClamped.leaseId, ttlSec: 120 });
  const ttlDefaultOk = tDefault.ttlSec === 900 && tDefault.ttlSecRequested === null
    && tDefault.ttlClamped === false && tDefault.ttlSecDefault === 900 && tDefault.ttlSecMax === 3600;
  const ttlClampOk = tClamped.ttlSec === 3600 && tClamped.ttlSecRequested === 99999 && tClamped.ttlClamped === true;
  const ttlRenewOk = tRenew.ttlSec === 120 && tRenew.ttlSecRequested === 120 && tRenew.ttlClamped === false
    && tRenew.expiresInSec === 120;

  // A sibling run re-acquiring must not silently inherit ownership.
  const sib = boot(source);
  await sib.cmd("acquire", { agent: SOUTA, studioId: "default", ttlSec: 900, ...A });
  const reAcq = await sib.cmd("acquire", { agent: SOUTA, studioId: "default", ttlSec: 900, ...B });
  sib.mod.onEvent("task.completed", { agent: SOUTA, task: B.turn, session: B.session });
  const siblingOk = reAcq.sameAgentOtherTurn === true && reAcq.turn === "tA" && heldRuns(sib).length === 1;

  // M3-session: the SAME run coming back in a later turn is not a sibling — it keeps the
  // lease and the turn scope follows it, so the OLD turn's end can no longer free it.
  const cont = boot(source);
  await cont.cmd("acquire", { agent: SOUTA, studioId: "default", ttlSec: 900, turn: "tA", session: "sA" });
  const reTurn = await cont.cmd("acquire", { agent: SOUTA, studioId: "default", ttlSec: 900, turn: "tB", session: "sA" });
  cont.mod.onEvent("task.completed", { agent: SOUTA, task: "tA", session: "sA" });
  const survivedOldTurn = heldRuns(cont).length === 1;
  cont.mod.onEvent("task.completed", { agent: SOUTA, task: "tB", session: "sA" });
  const goneOnOwnTurn = heldRuns(cont).length === 0;
  const continuityOk = !reTurn.sameAgentOtherTurn && reTurn.turn === "tB" && survivedOldTurn && goneOnOwnTurn;

  console.log(`\n=== bookkeeping ===`);
  console.log(`  ${byOk ? "PASS" : "FAIL"}  the bound release is written to history as by:event:work.done` +
    (byOk ? "" : `  — got ${JSON.stringify(last)}`));
  console.log(`  ${feedOk ? "PASS" : "FAIL"}  it still posts the 🔓 feed line` +
    (feedOk ? "" : `  — got ${JSON.stringify(bound.feed)}`));
  console.log(`  ${bugSeen ? "PASS" : "FAIL"}  work.done case 1 separates the fix from v0.1.3 (the test has teeth)`);
  console.log(`  ${m3BugSeen ? "PASS" : "FAIL"}  M3 case 1 separates v0.1.5 from v0.1.4 (the test has teeth)`);
  console.log(`  ${m3sBugSeen ? "PASS" : "FAIL"}  all 3 session cases separate v0.1.6 from v0.1.5 (the test has teeth)`);
  console.log(`  ${continuityOk ? "PASS" : "FAIL"}  the same run's next turn keeps the lease; the OLD turn's end no longer frees it` +
    (continuityOk ? "" : `  — got ${JSON.stringify({ flag: reTurn.sameAgentOtherTurn, turn: reTurn.turn, survivedOldTurn, goneOnOwnTurn })}`));
  console.log(`  ${statusOk ? "PASS" : "FAIL"}  (d) status names the holding run: turn + session + owner` +
    (statusOk ? "" : `  — got ${JSON.stringify({ turn: sl.turn, session: sl.session, owner: sl.owner })}`));
  console.log(`  ${histOk ? "PASS" : "FAIL"}  history records the owning run`);
  console.log(`  ${ttlDefaultOk ? "PASS" : "FAIL"}  (e) acquire with no ttlSec answers 900 + ttlSecRequested:null` +
    (ttlDefaultOk ? "" : `  — got ${JSON.stringify(tDefault)}`));
  console.log(`  ${ttlClampOk ? "PASS" : "FAIL"}  (e) acquire ttlSec=99999 answers ttlSec:3600 ttlClamped:true` +
    (ttlClampOk ? "" : `  — got ${JSON.stringify(tClamped)}`));
  console.log(`  ${ttlRenewOk ? "PASS" : "FAIL"}  (e) renew ttlSec=120 answers the granted 120 s` +
    (ttlRenewOk ? "" : `  — got ${JSON.stringify(tRenew)}`));
  console.log(`  ${siblingOk ? "PASS" : "FAIL"}  a sibling run re-acquiring is told so and does NOT take ownership` +
    (siblingOk ? "" : `  — got ${JSON.stringify({ flag: reAcq.sameAgentOtherTurn, turn: reAcq.turn, left: heldRuns(sib) })}`));

  const extra = [byOk, feedOk, bugSeen, m3BugSeen, m3sBugSeen, statusOk, histOk,
    ttlDefaultOk, ttlClampOk, ttlRenewOk, siblingOk, continuityOk];
  const bad = [fixed, legacy, m3, m3legacy, m3s, m3sLegacy].reduce((n, t) => n + t.filter((r) => !r.ok).length, 0)
    + extra.filter((x) => !x).length;
  const total = fixed.length + legacy.length + m3.length + m3legacy.length
    + m3s.length + m3sLegacy.length + extra.length;
  console.log(`\n${bad ? `${bad} FAILED` : `all ${total} assertions passed`}`);
  process.exit(bad ? 1 : 0);
}

main().catch((e) => { console.error("proof run failed:", e); process.exit(2); });
