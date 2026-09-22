// 🔑 Studio Lease — server side.
//
// The problem: two agent turns drive the SAME Roblox Studio at the same time and
// neither is told. Studio answers one and drops the other — the second turn gets a
// black frame or a command that silently never ran (before.png empty in
// projects/StudioShot/docs/turntable-green-20260919.md; Kaede's HotelSuite case).
//
// The fix is a lease, not a lock: one holder per studioId, with a TTL so a turn that
// dies (watchdog, crash, rate limit) cannot wedge the Studio forever. Nothing here
// touches Roblox Studio; it only answers "who owns it right now, and for how long".
//
// Routes (also reachable as agent commands through /cmd — see plugin.json):
//   POST /plugin/studio-lease/acquire  {agent, studioId?, ttlSec?, reason?, turn?, session?}
//        → 200 {ok:true, leaseId, expiresAt, ...} | 409 {ok:false, holder, reason, remainingSec}
//   POST /plugin/studio-lease/release  {leaseId} | {agent, studioId?}
//   POST /plugin/studio-lease/renew    {leaseId|agent, ttlSec?, turn?, session?}
//   GET  /plugin/studio-lease/status   [?studioId=&agent=]
//
// State lives in ctx.dataDir/leases.json, written atomically (tmp + rename) so a crash
// mid-write never leaves a half lease behind.
"use strict";

const fs = require("fs");
const path = require("path");
const crypto = require("crypto");

const PLUGIN_ID = "studio-lease";
const DEFAULT_STUDIO = "default";   // one unnamed Studio is the common case
const DEFAULT_TTL = 900;            // 15 min — longer than a normal Studio turn
const MIN_TTL = 1;                  // 1s is legal: the TTL-expiry proof needs it
const MAX_TTL = 3600;               // a turn that needs more than an hour should renew
const HISTORY_MAX = 120;
const SWEEP_MS = 30 * 1000;

module.exports = (ctx) => {
  const file = path.join(ctx.dataDir, "leases.json");

  // ---- storage ---------------------------------------------------------------
  function load() {
    try {
      const s = JSON.parse(fs.readFileSync(file, "utf8"));
      if (!s || typeof s !== "object") throw new Error("bad state");
      s.leases = s.leases && typeof s.leases === "object" ? s.leases : {};
      s.history = Array.isArray(s.history) ? s.history : [];
      return s;
    } catch {
      return { version: 1, leases: {}, history: [] };
    }
  }

  function save(state) {
    state.history = state.history.slice(-HISTORY_MAX);
    const tmp = file + "." + process.pid + ".tmp";
    fs.writeFileSync(tmp, JSON.stringify(state, null, 2));
    fs.renameSync(tmp, file);          // atomic on the same volume
  }

  const now = () => Date.now();
  const agentName = (id) => {
    const a = ctx.reg && ctx.reg.agents && ctx.reg.agents[id];
    return (a && a.name) || id;
  };
  const remainingSec = (lease, t = now()) => Math.max(0, Math.ceil((lease.expiresAt - t) / 1000));
  const remainingMin = (sec) => Math.ceil(sec / 60);
  const expired = (lease, t = now()) => lease.expiresAt <= t;
  // Kaede's copy is written in minutes, but under a minute "0 minutes" reads like a bug
  // (docs/ux-copy-th-en.md, Shino's note 1) — say seconds there.
  const humanLeft = (sec) => (sec < 60 ? `${sec} seconds` : `${remainingMin(sec)} minutes`);
  // "for <reason>" disappears when there is no reason (note 2) instead of trailing empty.
  const denyLine = (lease, t = now()) =>
    `Access denied: ${agentName(lease.agent)} is currently holding Studio ${lease.studioId}` +
    (lease.reason ? ` for ${lease.reason}` : "") +
    `. It will be available in ${humanLeft(remainingSec(lease, t))}.`;
  // M4: the blocker carries the SAME agent id as the caller, so denyLine would read
  // "Oribe Souta is holding it" to Oribe Souta — as if it blocked itself. Name the run.
  const siblingDenyLine = (lease, t = now()) =>
    `Access denied: another run of ${agentName(lease.agent)} (session ${lease.session}) ` +
    `is currently holding Studio ${lease.studioId}` +
    (lease.reason ? ` for ${lease.reason}` : "") +
    `. It will be available in ${humanLeft(remainingSec(lease, t))}.`;

  function note(state, kind, lease, extra) {
    state.history.push({ at: now(), kind, leaseId: lease.leaseId, agent: lease.agent,
      turn: lease.turn || "", session: lease.session || "",
      studioId: lease.studioId, reason: lease.reason || "", ...(extra || {}) });
  }

  // ---- M3: the owner is an agent AND the turn that took it ---------------------
  // One agent id can have two live runs at once (two "oribe-souta" sessions). Until
  // v0.1.5 a lease only remembered the agent, so ANY of those runs ending swept every
  // lease that id held — 2026-09-20 22:33:35, lease l_13dc1b817cc5 (reason=full3-guard)
  // died by:event:task.completed after 103 s because a DIFFERENT oribe-souta session
  // finished its turn.
  //
  // What the office actually hands a hook/agent process (daemon/server.js:2380, the same
  // place OFFICE_AGENT comes from — perm.js:20-21) is:
  //     OFFICE_AGENT=oribe-souta   OFFICE_TASK=t115
  // and the event it later broadcasts (server.js:2740) is
  //     { type:"task.completed", agent:"oribe-souta", task:"t115", session:"s1789919633293", … }
  // So `task` — the RUN id — is the one owner field that is readable from env on the
  // caller's side and present on the event. `session` (entry.key) is on the event but is
  // in NO env var, so a caller can only supply it if something else told it. Both are
  // therefore accepted and both are recorded.
  //
  // ---- M3-session (v0.1.6): the office now hands out OFFICE_SESSION too ---------
  // daemon/server.js sets OFFICE_SESSION = entry.key next to OFFICE_AGENT/OFFICE_TASK at
  // all three spawn sites, so a caller CAN finally say which session it is. That makes
  // `session` a real owner key — and changes what matching has to mean, because the two
  // keys are not interchangeable:
  //
  //   turn    ends every few minutes (task.completed fires at the end of EVERY turn)
  //   session spans all the turns of one run — which is the unit of work that actually
  //           holds Studio across a Play round (2026-09-21 03:55: l_fdc205b86fb0, taken
  //           in turn t151, swept mid-Play while the work carried on in t156)
  //
  // So session is now a NECESSARY condition, never a second way in:
  //   • lease has a session and the event names a DIFFERENT one → never released
  //     (a sibling session of the same agent id cannot touch it)
  //   • lease also has a turn → the turn rule is unchanged: only its own turn's end
  //     releases it (so the end of ANOTHER turn in the same session does not)
  //   • lease has ONLY a session → a turn ending is not the session ending, so
  //     task.completed never releases it; release/TTL/closing its card still do
  //   • lease with no scope at all → pre-M3 behaviour, agent match alone releases it
  //   • event with no session (the meeting/track path, server.js:918, broadcasts none)
  //     → fall back to the turn rule, exactly as v0.1.5 behaved
  const scopeOf = (input) => ({
    turn: String((input && (input.turn ?? input.task)) || "").trim(),
    session: String((input && (input.session ?? input.sessionId)) || "").trim(),
  });
  const hasScope = (l) => !!(l && (l.turn || l.session));
  const scopeMatches = (lease, evt) => {
    if (!hasScope(lease)) return true;
    const turn = String((evt && evt.task) || "").trim();
    const session = String((evt && evt.session) || "").trim();
    // A session the event names and the lease does not belong to: not ours, hands off.
    if (lease.session && session && lease.session !== session) return false;
    // Turn-scoped (with or without a session): only its own turn ending frees it.
    if (lease.turn) return !!turn && lease.turn === turn;
    // Session-only lease: the turns inside a session end all the time — the session
    // itself has no "ended" event, so nothing here may free it.
    return false;
  };
  // Is the caller the SAME run as the holder? That is a different question from "may this
  // event release the lease": with OFFICE_SESSION available the session is the truthful
  // answer, because the turns inside one session are slices of one run. Only when a session
  // is missing on either side does this fall back to comparing turns (v0.1.5 behaviour).
  const sameRun = (lease, want) => {
    if (!hasScope(lease) || !hasScope(want)) return true;
    if (lease.session && want.session) return lease.session === want.session;
    if (lease.turn && want.turn) return lease.turn === want.turn;
    return false;
  };
  // ---- M4 (v0.1.7): a sibling run is a stranger at the Studio door --------------
  // M3-session stopped a sibling run from RELEASING this lease. It did not stop one from
  // DRIVING the Studio: status() decided `allowed` from the agent id alone (v0.1.6:405),
  // so the hook waved through any process whose OFFICE_AGENT matched the holder —
  // including the other oribe-souta session that was typing into the same place.
  //
  // The rule, and it is deliberately narrow: a lease blocks the caller when BOTH sides
  // name a session and the two differ. If EITHER side is empty there is no opinion and
  // the answer is byte-identical to v0.1.6. That asymmetry is the whole safety argument:
  // OFFICE_SESSION is only set in processes the patched daemon spawned, so a run the CEO
  // starts by hand, an owner's terminal, anything older than the 2026-09-21 restart, all
  // send nothing — and "nothing" must never be read as "a different run", or the owner's
  // own Studio work would be denied by a plugin that is supposed to be advisory
  // (hook/pretooluse.js:14-19, the CEO's fail-open call).
  const siblingRun = (lease, session) =>
    !!session && !!lease.session && lease.session !== session;
  const scopeLabel = (l) =>
    !hasScope(l) ? "unscoped" : [l.turn && `turn ${l.turn}`, l.session && `session ${l.session}`].filter(Boolean).join(" · ");

  const pub = (lease, t = now()) => ({
    leaseId: lease.leaseId,
    agent: lease.agent,
    agentName: agentName(lease.agent),
    // (d) who is holding it, down to the run — not just the agent id.
    turn: lease.turn || "",
    session: lease.session || "",
    owner: `${lease.agent}${hasScope(lease) ? "/" + scopeLabel(lease) : ""}`,
    scoped: hasScope(lease),
    studioId: lease.studioId,
    reason: lease.reason || "",
    ttlSec: lease.ttlSec,
    acquiredAt: lease.acquiredAt,
    expiresAt: lease.expiresAt,
    remainingSec: remainingSec(lease, t),
    remainingMin: remainingMin(remainingSec(lease, t)),   // display unit Kaede's copy asks for
    renewals: lease.renewals || 0,
  });

  // A lease nobody released is dropped the moment anyone looks. Every read and every
  // write sweeps first, so an expired holder can never block an acquire — the TTL is
  // enforced by the data, not by a timer that might not have fired yet.
  function sweep(state, t = now()) {
    const dropped = [];
    for (const [studioId, lease] of Object.entries(state.leases)) {
      if (expired(lease, t)) {
        delete state.leases[studioId];
        note(state, "expired", lease, { heldSec: Math.round((t - lease.acquiredAt) / 1000) });
        dropped.push(lease);
      }
    }
    return dropped;
  }

  function emit(extra) {
    try { ctx.broadcast({ type: "plugin.event", plugin: PLUGIN_ID, ...(extra || {}) }); }
    catch { /* a panel that isn't open is not an error */ }
  }

  // Feed lines follow Kaede's copy (docs/ux-copy-th-en.md). A feed that refuses a line
  // must never break a lease operation.
  function feed(line) {
    try { ctx.feed(line, "main"); } catch { /* the lease still holds */ }
  }

  // The two feed lines Kaede delivered 2026-09-20 (rows Feed-Renew / Feed-Expire), kept
  // verbatim. One place for both because renew happens down two paths — renew(), and
  // acquire() by the agent that already holds it — and they must read identically.
  // EN like the 🔑/🔓 lines above: the feed stays one language (note 6) and the TH column
  // is filed in the copy doc for a future toggle.
  // Kaede's sentences never name a Studio, but the registry holds one lease per studioId,
  // so the id rides in a trailing parenthetical rather than inside her sentence.
  // {min} is Math.ceil(ttlSec/60) of the NEW ttl as note 5 says; below a minute it says
  // seconds, because a 3 s renew reading "for 1 min" is simply not what happened.
  const ttlPhrase = (sec) => (sec < 60 ? `${sec}s` : `${Math.ceil(sec / 60)} min`);
  const renewLine = (lease) =>
    `⏱ ${agentName(lease.agent)} renewed the lease for ${ttlPhrase(lease.ttlSec)} (Studio ${lease.studioId})`;
  const expireLine = (lease) =>
    `💀 ${agentName(lease.agent)} lease expired without release (Studio ${lease.studioId})`;

  // read → sweep → (maybe) write, in one place so no caller forgets the sweep.
  function withState(fn) {
    const state = load();
    const dropped = sweep(state);
    const out = fn(state);
    if (dropped.length || (out && out.dirty)) save(state);
    if (dropped.length) {
      for (const l of dropped) ctx.log(`[${PLUGIN_ID}] lease ${l.leaseId} (${l.agent} → ${l.studioId}) expired`);
      emit({ action: "expired", leases: dropped.map((l) => pub(l)) });
      // Fires exactly once per lease: sweep() deletes it before this runs, so the next
      // reader finds nothing to drop and cannot post the line a second time.
      for (const l of dropped) feed(expireLine(l));
    }
    return out;
  }

  // ---- the four operations ---------------------------------------------------
  // Each returns { status, body } so the HTTP route and the agent command answer
  // with exactly the same thing.

  function acquire(input) {
    const agent = String(input.agent || "").trim();
    if (!agent) return { status: 400, body: { ok: false, msg: "acquire needs agent=<agent id>" } };
    const studioId = String(input.studioId || DEFAULT_STUDIO).trim() || DEFAULT_STUDIO;
    const ttlSec = clampTtl(input.ttlSec);
    const ttl = ttlEcho(input.ttlSec, ttlSec);
    const reason = String(input.reason || "").trim();
    const want = scopeOf(input);

    return withState((state) => {
      const t = now();
      const held = state.leases[studioId];
      if (held && held.agent !== agent) {
        return { status: 409, body: {
          ok: false,
          msg: denyLine(held, t),
          holder: held.agent,
          holderName: agentName(held.agent),
          reason: held.reason || "",
          remainingSec: remainingSec(held, t),
          remainingMin: remainingMin(remainingSec(held, t)),
          studioId,
          leaseId: held.leaseId,
          expiresAt: held.expiresAt,
          holderTurn: held.turn || "",
          holderSession: held.session || "",
        } };
      }

      // Same agent asking again is re-entrancy, not contention: extend, keep the id.
      // (A turn that calls acquire twice must not deadlock against itself.)
      if (held && held.agent === agent) {
        // …but "same agent" is no longer the same as "same run". When a DIFFERENT turn of
        // this agent id asks, the lease keeps the scope of whoever actually took it — so
        // the original turn's task.completed is still the thing that frees it, and a
        // sibling run cannot quietly inherit ownership. The answer says so out loud.
        const sameAgentOtherTurn = !sameRun(held, want);
        if (!hasScope(held)) { held.turn = want.turn; held.session = want.session; }
        // M3-session: the SAME run coming back in a later turn is not a sibling — it is the
        // run that took the lease, one turn on. Move the turn scope with it, or the lease
        // would still be freed by the end of the turn it happened to be taken in (exactly
        // what happened to l_fdc205b86fb0 on 2026-09-21, mid-Play).
        else if (!sameAgentOtherTurn && want.turn && held.turn && held.turn !== want.turn) held.turn = want.turn;
        held.ttlSec = ttlSec;
        held.expiresAt = t + ttlSec * 1000;
        held.renewals = (held.renewals || 0) + 1;
        if (reason) held.reason = reason;
        note(state, "renewed", held, { via: "acquire", ...(sameAgentOtherTurn ? { sameAgentOtherTurn: true } : {}) });
        save(state);
        emit({ action: "renewed", lease: pub(held, t) });
        feed(renewLine(held));
        return { status: 200, body: { ok: true, renewed: true, ...pub(held, t), ...ttl,
          ...(sameAgentOtherTurn ? { sameAgentOtherTurn: true,
            msg: `⚠ ${agentName(agent)} already holds Studio ${studioId} from another run (${scopeLabel(held)}) — extended, but that run still owns it` } : {}) } };
      }

      const lease = {
        leaseId: "l_" + crypto.randomBytes(6).toString("hex"),
        agent, studioId, reason, ttlSec,
        turn: want.turn, session: want.session,
        acquiredAt: t,
        expiresAt: t + ttlSec * 1000,
        renewals: 0,
      };
      state.leases[studioId] = lease;
      note(state, "acquired", lease);
      save(state);
      ctx.log(`[${PLUGIN_ID}] ${agent} took ${studioId} for ${ttlSec}s (${lease.leaseId}, ${scopeLabel(lease)})`);
      emit({ action: "acquired", lease: pub(lease, t) });
      feed(`🔑 ${agentName(agent)} has acquired Studio ${studioId}.`);
      return { status: 200, body: { ok: true, renewed: false, ...pub(lease, t), ...ttl } };
    });
  }

  function release(input, opts) {
    const by = (opts && opts.by) || "request";
    const leaseId = String(input.leaseId || "").trim();
    const agent = String(input.agent || "").trim();
    const studioId = String(input.studioId || "").trim();
    if (!leaseId && !agent) return { status: 400, body: { ok: false, msg: "release needs leaseId=<id> or agent=<id>" } };

    return withState((state) => {
      const t = now();
      // opts.match is the M3 owner-scope filter: an agent-wide release still only touches
      // the leases the CALLING run actually owns (onEvent below). Nothing else passes it,
      // so a manual release by agent= behaves exactly as it always did.
      const match = (opts && opts.match) || null;
      const hit = Object.entries(state.leases).filter(([sid, l]) =>
        (leaseId ? l.leaseId === leaseId : (l.agent === agent && (!studioId || sid === studioId)))
        && (!match || match(l)));
      if (!hit.length) {
        return { status: 404, body: { ok: false, released: [],
          msg: leaseId ? `no live lease ${leaseId}` : `${agentName(agent)} holds no lease${studioId ? " on " + studioId : ""}${match ? " taken by this run" : ""}` } };
      }
      const out = [];
      for (const [sid, lease] of hit) {
        delete state.leases[sid];
        note(state, "released", lease, { by, heldSec: Math.round((t - lease.acquiredAt) / 1000) });
        out.push(pub(lease, t));
        ctx.log(`[${PLUGIN_ID}] released ${lease.leaseId} (${lease.agent} → ${sid}) by ${by}`);
      }
      save(state);
      emit({ action: "released", by, leases: out });
      for (const l of out) {
        feed(`🔓 ${l.agentName} has released Studio ${l.studioId}.` +
          (by.startsWith("event:") ? " (turn ended)" : ""));
      }
      return { status: 200, body: { ok: true, released: out, count: out.length } };
    });
  }

  function renew(input) {
    const leaseId = String(input.leaseId || "").trim();
    const agent = String(input.agent || "").trim();
    const studioId = String(input.studioId || "").trim();
    const ttlSec = clampTtl(input.ttlSec);
    if (!leaseId && !agent) return { status: 400, body: { ok: false, msg: "renew needs leaseId=<id> or agent=<id>" } };

    return withState((state) => {
      const t = now();
      const found = Object.entries(state.leases).find(([sid, l]) =>
        leaseId ? l.leaseId === leaseId : (l.agent === agent && (!studioId || sid === studioId)));
      if (!found) {
        // Expired or never held: the caller must acquire again, and must NOT assume the
        // Studio is still theirs in the meantime.
        return { status: 404, body: { ok: false,
          msg: leaseId ? `no live lease ${leaseId} — it expired or was released; acquire again`
                       : `${agentName(agent)} holds no live lease; acquire again` } };
      }
      const lease = found[1];
      // Only the holder may renew. Guards the case where an agent renews by leaseId it
      // copied from a status call that belongs to somebody else.
      if (agent && lease.agent !== agent) {
        return { status: 409, body: { ok: false, msg: `lease ${lease.leaseId} belongs to ${agentName(lease.agent)}`,
          holder: lease.agent, holderName: agentName(lease.agent), reason: lease.reason || "",
          remainingSec: remainingSec(lease, t), studioId: lease.studioId } };
      }
      // (a) renew records the owner scope too — but only fills a blank one. A lease that
      // already knows which run took it never changes hands on a renew.
      const want = scopeOf(input);
      if (!hasScope(lease) && (want.turn || want.session)) { lease.turn = want.turn; lease.session = want.session; }
      // M3-session: a renew from the same run in a LATER turn moves the turn scope with it
      // (same rule, same reason as acquire). Still never changes hands between runs.
      else if (sameRun(lease, want) && want.turn && lease.turn && lease.turn !== want.turn) lease.turn = want.turn;
      lease.ttlSec = ttlSec;
      lease.expiresAt = t + ttlSec * 1000;
      lease.renewals = (lease.renewals || 0) + 1;
      note(state, "renewed", lease, { via: "renew" });
      save(state);
      emit({ action: "renewed", lease: pub(lease, t) });
      feed(renewLine(lease));
      return { status: 200, body: { ok: true, ...pub(lease, t), ...ttlEcho(input.ttlSec, ttlSec) } };
    });
  }

  function status(input) {
    const studioId = String((input && input.studioId) || "").trim();
    const agent = String((input && input.agent) || "").trim();
    // M4: who is asking, down to the run. Empty = "I cannot say", never "someone else".
    const session = String((input && (input.session ?? input.sessionId)) || "").trim();
    return withState((state) => {
      const t = now();
      let leases = Object.values(state.leases).map((l) => pub(l, t));
      if (studioId) leases = leases.filter((l) => l.studioId === studioId);
      const body = {
        ok: true,
        now: t,
        count: leases.length,
        leases,
        history: state.history.slice(-20).reverse(),
      };
      if (agent) {
        // The shape the M2 PreToolUse hook needs: one boolean plus a sentence to show.
        // M4: a lease of MY agent id taken by another session counts as somebody else's —
        // only when both sessions are known (siblingRun), so an unknown caller still sees
        // exactly what v0.1.6 answered.
        const sibling = (l) => l.agent === agent && siblingRun(l, session);
        const mine = leases.filter((l) => l.agent === agent && !sibling(l));
        const blocking = leases.filter((l) => l.agent !== agent || sibling(l));
        body.agent = agent;
        body.session = session;
        body.holds = mine;
        body.blockedBy = blocking.length ? blocking[0] : null;
        body.allowed = blocking.length === 0;
        // Kaede's Deny copy (docs/ux-copy-th-en.md) — this is the sentence the M2 hook
        // will print back to the blocked agent, so it stays EN (note 6).
        body.message = blocking.length
          ? (sibling(blocking[0]) ? siblingDenyLine(blocking[0], t) : denyLine(blocking[0], t))
          : (mine.length ? `✅ ${agentName(agent)} holds ${mine.map((l) => l.studioId).join(", ")}`
                         : `✅ no lease on any Studio right now`);
      }
      return { status: 200, body };
    });
  }

  function clampTtl(v) {
    const n = Number(v);
    if (!Number.isFinite(n) || n <= 0) return DEFAULT_TTL;
    return Math.min(MAX_TTL, Math.max(MIN_TTL, Math.round(n)));
  }

  // (e) The caller asked for one TTL and got another — say which, instead of leaving them
  // to diff `ttlSec` against what they sent. `ttlSec` in the body is always the EFFECTIVE
  // one; these four say where it came from. The 900 s default and the 1–3600 clamp are
  // unchanged (spec.md §5, design.md).
  function ttlEcho(requested, effective) {
    const n = Number(requested);
    const asked = Number.isFinite(n) && n > 0 ? Math.round(n) : null;
    return {
      ttlSec: effective,
      ttlSecRequested: asked,
      ttlSecDefault: DEFAULT_TTL,
      ttlSecMax: MAX_TTL,
      ttlClamped: asked !== null && asked !== effective,
      expiresInSec: effective,
    };
  }

  // ---- HTTP plumbing ---------------------------------------------------------
  function send(res, status, obj) {
    res.writeHead(status, { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" });
    res.end(JSON.stringify(obj));
  }

  function query(req) {
    const out = {};
    const qs = req.url.split("?")[1];
    if (!qs) return out;
    for (const [k, v] of new URLSearchParams(qs)) out[k] = v;
    return out;
  }

  function readJson(req) {
    return new Promise((resolve) => {
      if (req.method === "GET" || req.method === "HEAD") return resolve({});
      const chunks = [];
      req.on("data", (c) => chunks.push(Buffer.from(c)));
      req.on("end", () => {
        const s = Buffer.concat(chunks).toString("utf8");
        try { resolve(s ? JSON.parse(s) : {}); } catch { resolve({}); }
      });
      req.on("error", () => resolve({}));
    });
  }

  // GET carries the query string, POST carries JSON; query wins only when the body
  // did not say anything, so `?agent=x` still works on a POST with an empty body.
  const route = (fn) => (req, res) =>
    readJson(req).then((body) => {
      const r = fn({ ...query(req), ...body });
      send(res, r.status, r.body);
    }).catch((e) => send(res, 500, { ok: false, msg: String((e && e.message) || e) }));

  // ---- agent commands --------------------------------------------------------
  // Agents send `args` as a string. Accept both `{"cmd":"acquire","args":"agent=x ttlSec=60"}`
  // and the whole thing as JSON — plus top-level fields on the payload itself.
  function parseArgs(args) {
    if (args == null) return {};
    if (typeof args === "object") return args;
    const s = String(args).trim();
    if (!s) return {};
    if (s.startsWith("{")) { try { return JSON.parse(s); } catch { /* fall through */ } }
    const out = {};
    // key=value, key="value with spaces"; a bare word becomes the reason.
    const re = /(\w+)\s*=\s*("([^"]*)"|'([^']*)'|[^\s]+)/g;
    let m, matched = false;
    while ((m = re.exec(s))) { matched = true; out[m[1]] = m[3] !== undefined ? m[3] : m[4] !== undefined ? m[4] : m[2]; }
    if (!matched) out.reason = s;
    return out;
  }

  // ---- auto-release when a turn ends ------------------------------------------
  // The whole point: a turn that forgets to release must not hold the Studio until the
  // TTL runs out. Only ONE office event really means "that agent's turn is over" —
  //   task.completed → { type, agent, task, session, ... }        (daemon/server.js)
  // It carries no studioId, so it releases every lease that agent holds.
  //
  //   work.done      → { type, item: {…, id, owner}, from, by }   (daemon/tasks.js)
  // is a CARD being closed, which is NOT the same thing: the same agent can have another
  // session still driving Studio for another card, and anyone — the CEO, a teammate —
  // can close a card from outside that turn. Releasing every lease of the card's owner
  // there took the Studio away from a live turn: 2026-09-20, closing Souta's M2 card
  // released the economy session's lease (released by:event:work.done, heldSec 454) 19 s
  // after that session had renewed it for 900 s.
  // So a closed card releases only the lease explicitly BOUND to that card, i.e.
  // acquired with reason=<cardId>. No lease carries that reason → nothing is released.
  function leasesForCard(cardId) {
    return (status({}).body.leases || []).filter((l) => l.reason === cardId);
  }

  // One sweeper for the whole process: /plugins/reload re-runs this factory, so clear
  // the previous interval or every reload would leave another timer behind.
  if (globalThis.__studioLeaseSweep) clearInterval(globalThis.__studioLeaseSweep);
  globalThis.__studioLeaseSweep = setInterval(() => {
    try { withState(() => ({ dirty: false })); } catch { /* next tick */ }
  }, SWEEP_MS);
  if (globalThis.__studioLeaseSweep.unref) globalThis.__studioLeaseSweep.unref();

  return {
    onCommand(cmd, args, reply, payload) {
      const input = { ...parseArgs(args), ...(payload && typeof payload === "object" ? stripEnvelope(payload) : {}) };
      const run = { acquire, release, renew, status }[cmd];
      if (!run) return reply({ ok: false, msg: `unknown command: ${cmd} (acquire | release | renew | status)` });
      const r = cmd === "release" ? run(input, { by: "command" }) : run(input);
      // /cmd always answers 200, so the HTTP status rides along in the body for agents
      // that drive the plugin through /cmd instead of the routes.
      return reply({ ...r.body, status: r.status });
    },

    // release() writes the history, broadcasts and posts the feed line itself.
    onEvent(type, evt) {
      if (!evt) return;
      // M3: a turn ending frees the leases THAT TURN took — not every lease its agent id
      // happens to hold. `evt.task`/`evt.session` name the run that ended; a lease keeps
      // the same two fields from whoever acquired it. A lease with neither (pre-0.1.5, or
      // a caller that sent no turn=/session=) is still released on agent match alone, so
      // nothing that used to be cleaned up is now left behind.
      if (type === "task.completed") {
        const agent = String(evt.agent || "").trim();
        if (agent) release({ agent }, { by: `event:${type}`, match: (l) => scopeMatches(l, evt) });
        return;
      }
      if (type !== "work.done") return;
      const cardId = String((evt.item && evt.item.id) || "").trim();
      if (!cardId) return;
      for (const l of leasesForCard(cardId)) release({ leaseId: l.leaseId }, { by: `event:${type}` });
    },

    routes: {
      acquire: route(acquire),
      release: route((input) => release(input, { by: "request" })),
      renew: route(renew),
      status: route(status),
      // What the panel polls: state plus the manifest version, in one call.
      state: route((input) => {
        const r = status(input);
        return { status: 200, body: { ...r.body, version: ctx.manifest.version, defaultTtlSec: DEFAULT_TTL } };
      }),
    },
  };

  // A /cmd payload is {cmd, args, ...}; anything else on it is treated as a field.
  function stripEnvelope(p) {
    const { cmd, args, ...rest } = p;
    return rest;
  }
};
