// 🚦 Save Preview Gate — server side.
//
// A preview round is: `before target=<path>` → the owner's agent edits the model →
// `after target=<path>`. Each phase captures two things about the target,
//   1. an image — by calling 📸 StudioShot's own command endpoint (lib/studioshot.js)
//   2. a part snapshot — one read-only execute_luau walk through an agent turn (lib/job.js)
// and stores both under data/rounds/<id>/. `after` then diffs the two snapshots
// (lib/diff.js) and writes summary.txt: "15 parts changed · Bedroom + Lighting".
//
// HARD RULE: nothing here saves or publishes the place, and nothing here can grow one
// by accident — every string that can reach Studio passes lib/job.js `assertReadOnly`
// first, and tests/smoke.js scans this whole plugin for save/publish API tokens.
// The owner presses Ctrl+S themself. That is the entire point of the plugin.
"use strict";

const fs = require("fs");
const path = require("path");

// /plugins/reload only evicts THIS file from require.cache (daemon/plugins.js), so a
// reload would otherwise keep serving whatever lib/*.js looked like on the first load.
// Evict them ourselves, every load — same fix StudioShot carries.
for (const f of fs.readdirSync(path.join(__dirname, "lib"))) {
  if (f.endsWith(".js")) delete require.cache[require.resolve(path.join(__dirname, "lib", f))];
}

const { parseTarget, parseRoundId, parseLimit } = require("./lib/args");
const makeStore = require("./lib/rounds");
const { diffSnapshots, summaryLine } = require("./lib/diff");
const { buildLuauChunk, buildPrompt, pickAgent } = require("./lib/job");
const studioshot = require("./lib/studioshot");
const { inspectPng } = require("./lib/frame");

const BASE = "http://127.0.0.1:8787/plugin/save-preview-gate";
// One execute_luau walk is quick, but the turn around it has to spawn, connect the Studio
// MCP and run list_roblox_studios first — StudioShot measured ~190s of silence before its
// own first callback, so a snapshot gets a generous window before it is called dead.
const SNAPSHOT_TIMEOUT_MS = 6 * 60 * 1000;
// The image is decoration: the diff never depends on it. If StudioShot has not finished
// within this, the command returns with the image marked pending and a background poll
// adopts the PNG later.
const IMAGE_WAIT_MS = 5 * 60 * 1000;
// M4: how many times a phase may re-shoot after the frame came back empty. One. A
// re-shoot costs another ~3 min Studio turn, and if two tries in a row land blank the
// Studio is busy enough that a third would not help — the round says so instead.
const BLANK_RESHOOTS = 1;

module.exports = (ctx) => {
  const store = makeStore(ctx.dataDir);
  const snapshotSrc = () => fs.readFileSync(path.join(ctx.pluginDir, "luau", "snapshot.lua"), "utf8");

  // round+phase → the deferred that /snapshot (or /snapshot-fail) settles.
  const waiting = new Map();
  const keyOf = (round, phase) => `${round}:${phase}`;

  const emit = (round) => ctx.broadcast({ type: "plugin.event", plugin: "save-preview-gate", round });

  function send(res, status, obj) {
    res.writeHead(status, { "content-type": "application/json; charset=utf-8" });
    res.end(JSON.stringify(obj));
  }

  function readJson(req) {
    return new Promise((resolve, reject) => {
      const chunks = [];
      req.on("data", (c) => chunks.push(Buffer.from(c)));
      req.on("end", () => {
        try {
          const s = Buffer.concat(chunks).toString("utf8");
          resolve(s ? JSON.parse(s) : {});
        } catch (e) { reject(e); }
      });
      req.on("error", reject);
    });
  }

  // ---- the part snapshot -----------------------------------------------------
  // Hands one read-only turn to a Studio agent and resolves with what it posts back
  // to /snapshot. Rejects on /snapshot-fail, on a turn that ends without posting,
  // and on the timeout.
  function takeSnapshot(round, phase, target) {
    if (typeof ctx.runClaude !== "function")
      return Promise.reject(new Error("ctx.runClaude is not available — save-preview-gate can't reach Studio"));

    const chunk = buildLuauChunk(target, snapshotSrc());
    const prompt = buildPrompt({ round, phase, target, base: BASE, chunk });
    const agent = pickAgent(ctx.reg);
    const key = keyOf(round, phase);

    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => settle(new Error(`no snapshot after ${Math.round(SNAPSHOT_TIMEOUT_MS / 60000)} min — the Studio turn never called back`)), SNAPSHOT_TIMEOUT_MS);
      if (timer.unref) timer.unref();

      function settle(err, snap) {
        if (!waiting.has(key)) return;
        waiting.delete(key);
        clearTimeout(timer);
        err ? reject(err) : resolve(snap);
      }
      waiting.set(key, { settle, agent, target, startedAt: Date.now() });

      let turn;
      try { turn = ctx.runClaude(agent, prompt); } catch (e) { return settle(e instanceof Error ? e : new Error(String(e))); }
      if (turn && typeof turn.then === "function") {
        turn.then(
          () => settle(new Error(`the ${agent} turn ended without posting a snapshot`)),
          (e) => settle(new Error(`the ${agent} turn failed: ${String((e && e.message) || e)}`)),
        );
      }
    });
  }

  // ---- the image -------------------------------------------------------------
  // One attempt: queue the StudioShot job, wait for it, copy its frame into the round
  // folder and measure it. Never throws: a missing image degrades the round, it does
  // not fail it.
  async function shootOnce(round, phase, target) {
    const queued = await studioshot.shoot(target);
    if (!queued.ok) return { status: "skipped", msg: queued.msg };

    const jobId = queued.job && queued.job.id;
    const settled = await studioshot.waitForJob(jobId, { timeoutMs: IMAGE_WAIT_MS });
    const frame = studioshot.firstFrame(settled.job);
    if (!settled.ok || !frame)
      return { status: settled.job && studioshot.ACTIVE.has(settled.job.status) ? "pending" : "failed", job: jobId, msg: settled.msg || (settled.job && settled.job.error) || "studioshot produced no frame" };
    try {
      const file = store.adoptImage(round, phase, frame);
      const seen = inspectPng(file);
      const img = { status: "done", job: jobId, file, source: frame };
      if (seen.ok) Object.assign(img, { width: seen.width, height: seen.height, bytes: seen.bytes, density: seen.density });
      if (seen.blank) Object.assign(img, { blank: true, msg: seen.msg });
      return img;
    } catch (e) {
      return { status: "failed", job: jobId, msg: `could not copy ${frame}: ${String((e && e.message) || e)}` };
    }
  }

  // Queue the StudioShot job, wait for it, copy its frame into the round folder, and
  // check the frame is a picture of something. Never throws: a missing image degrades
  // the round, it does not fail it.
  //
  // A blank frame is not framing maths going wrong, it is another agent turn touching the
  // same Studio between StudioShot pointing the camera and taking the shot (see
  // lib/frame.js for the log evidence from round mu8eyyaio7uq). That is transient, so the
  // answer is to shoot it again rather than to hand back a useless side-by-side. If the
  // retry is blank too we keep it and say so — a marked-empty frame the panel can warn
  // about beats a silent one.
  async function takeImage(round, phase, target) {
    let img = await shootOnce(round, phase, target);
    for (let n = 1; n <= BLANK_RESHOOTS && img.blank; n++) {
      const first = img;
      const again = await shootOnce(round, phase, target);
      if (again.status !== "done") { again.blankRetryOf = first.job; img = again; break; }
      img = Object.assign(again, { reshot: n, previousJob: first.job });
    }
    return img;
  }

  // ---- one phase of a round --------------------------------------------------
  // Snapshot FIRST, image second, and strictly one after the other: both need the
  // Studio MCP through an agent turn, and two turns racing for one Studio is how a
  // capture ends up half-done. The snapshot also fails fast when Studio is in Play,
  // which then spares us queueing a StudioShot job that could only fail too.
  async function capture(round, phase, target) {
    const snap = await takeSnapshot(round.id, phase, target);
    store.saveSnapshot(round.id, phase, snap);

    round[phase] = {
      at: snap.at,
      parts: (snap.parts || []).length,
      count: snap.count != null ? snap.count : (snap.parts || []).length,
      truncated: !!snap.truncated,
      path: snap.path || null,
      placeId: snap.placeId || null,
      image: { status: "pending" },
    };
    store.save(round);
    emit(round);

    round[phase].image = await takeImage(round.id, phase, target);
    // A blank frame is the one failure that fails nothing else — the diff is still
    // exact — so it has to be said out loud, or the round looks fine and is not.
    if (round[phase].image && round[phase].image.blank) {
      round.warnings = (round.warnings || []).filter((w) => w.phase !== phase);
      round.warnings.push({ phase, kind: "blank-frame", msg: phase + ".png: " + round[phase].image.msg });
    }
    store.save(round);
    return snap;
  }

  // ---- the diff --------------------------------------------------------------
  function closeRound(round) {
    const before = store.snapshot(round.id, "before");
    const after = store.snapshot(round.id, "after");
    const d = diffSnapshots(before, after);
    const summary = summaryLine(d);
    store.saveDiff(round.id, d, summary);
    Object.assign(round, { status: "closed", closedAt: new Date().toISOString(), summary, counts: d.counts, total: d.total });
    store.save(round);
    return { diff: d, summary };
  }

  // The public shape of a round for `history` / `status` / the panel.
  const brief = (r) => ({
    id: r.id,
    target: r.target,
    status: r.status,
    createdAt: r.createdAt,
    closedAt: r.closedAt,
    summary: r.summary,
    counts: r.counts,
    total: r.total,
    before: r.before && { at: r.before.at, parts: r.before.parts, truncated: r.before.truncated, image: r.before.image && r.before.image.status, blank: !!(r.before.image && r.before.image.blank) },
    after: r.after && { at: r.after.at, parts: r.after.parts, truncated: r.after.truncated, image: r.after.image && r.after.image.status, blank: !!(r.after.image && r.after.image.blank) },
    warnings: r.warnings || [],
    error: r.error || null,
  });

  return {
    async onCommand(cmd, args, reply) {
      try {
        // ---- before ------------------------------------------------------------
        if (cmd === "before") {
          const a = parseTarget(args);
          if (!a.ok) return reply(a);

          const open = store.openRound(a.target);
          if (open)
            return reply({ ok: false, msg: `round ${open.id} on ${a.target} is still open (opened ${open.createdAt}) — close it with \`after target=${a.target}\` first`, round: brief(open) });

          const round = store.create(a.target);
          ctx.feed(`🚦 preview round ${round.id}: before ${a.target}`, "main");
          try {
            await capture(round, "before", a.target);
          } catch (e) {
            Object.assign(round, { status: "failed", error: String((e && e.message) || e) });
            store.save(round);
            emit(round);
            return reply({ ok: false, msg: round.error, round: brief(round) });
          }
          emit(round);
          return reply({ ok: true, round: brief(round), dir: store.dirOf(round.id), next: `after target=${a.target}` });
        }

        // ---- after -------------------------------------------------------------
        if (cmd === "after") {
          const a = parseTarget(args);
          if (!a.ok) return reply(a);

          const round = store.openRound(a.target);
          if (!round) return reply({ ok: false, msg: `no open round on ${a.target} — run \`before target=${a.target}\` first` });

          try {
            await capture(round, "after", a.target);
          } catch (e) {
            round.error = String((e && e.message) || e); // stays open: the before is still good, retry `after`
            store.save(round);
            emit(round);
            return reply({ ok: false, msg: round.error, round: brief(round) });
          }
          round.error = null;
          const { diff, summary } = closeRound(round);
          ctx.feed(`🚦 preview round ${round.id}: ${summary} — ${a.target} (nothing was saved)`, "main");
          emit(round);
          return reply({
            ok: true, round: brief(round), summary, counts: diff.counts, total: diff.total,
            groups: diff.groups, dir: store.dirOf(round.id),
          });
        }

        // ---- diff --------------------------------------------------------------
        if (cmd === "diff") {
          const a = parseRoundId(args);
          if (!a.ok) return reply(a);
          const round = store.read(a.id);
          if (!round) return reply({ ok: false, msg: `no such round: ${a.id}` });
          const d = store.diff(a.id);
          if (!d) return reply({ ok: false, msg: `round ${a.id} has no diff yet (status ${round.status}) — run \`after target=${round.target}\``, round: brief(round) });
          return reply({ ok: true, round: brief(round), summary: store.summary(a.id), ...d });
        }

        // ---- history -----------------------------------------------------------
        if (cmd === "history") {
          const a = parseLimit(args);
          if (!a.ok) return reply(a);
          const rounds = store.list(a.limit).map(brief);
          return reply({ ok: true, count: rounds.length, rounds });
        }

        // ---- status ------------------------------------------------------------
        if (cmd === "status") {
          const all = store.list();
          const last = all[0] || null;
          return reply({
            ok: true,
            rounds: all.length,
            open: all.filter((r) => r.status === "open").map((r) => ({ id: r.id, target: r.target, since: r.createdAt })),
            lastRoundAt: last ? last.closedAt || last.createdAt : null,
            last: last ? brief(last) : null,
            savesPerformed: 0, // structurally: this plugin has no save/publish code path at all
          });
        }

        return reply({ ok: false, msg: "unknown command: " + cmd });
      } catch (e) {
        ctx.log(`[save-preview-gate] ${cmd} failed: ${(e && e.stack) || e}`);
        return reply({ ok: false, msg: String((e && e.message) || e) });
      }
    },

    routes: {
      // GET /plugin/save-preview-gate/state → everything the panel (M2) needs.
      state(req, res) {
        const all = store.list(50);
        send(res, 200, { rounds: all.map(brief), open: all.filter((r) => r.status === "open").map(brief) });
      },

      // POST {round, phase, snapshot} — the Studio agent's read-only walk coming back.
      async snapshot(req, res) {
        let b;
        try { b = await readJson(req); } catch { return send(res, 400, { ok: false, msg: "body must be JSON" }); }
        const w = waiting.get(keyOf(b.round, b.phase));
        if (!w) return send(res, 404, { ok: false, msg: `nobody is waiting for ${b.round}/${b.phase}` });

        let snap = b.snapshot;
        if (typeof snap === "string") { try { snap = JSON.parse(snap); } catch { /* reported below */ } }
        if (!snap || !Array.isArray(snap.parts))
          return send(res, 400, { ok: false, msg: "snapshot must be the object the chunk returned, with a parts array" });

        snap.round = b.round;
        snap.phase = b.phase;
        snap.target = snap.target || w.target;
        snap.at = new Date().toISOString();
        snap.agent = w.agent;
        w.settle(null, snap);
        send(res, 200, { ok: true, parts: snap.parts.length });
      },

      // POST {round, phase, reason} — Studio was in Play, the path was ambiguous, …
      async "snapshot-fail"(req, res) {
        let b;
        try { b = await readJson(req); } catch { return send(res, 400, { ok: false, msg: "body must be JSON" }); }
        const w = waiting.get(keyOf(b.round, b.phase));
        if (!w) return send(res, 404, { ok: false, msg: `nobody is waiting for ${b.round}/${b.phase}` });
        w.settle(new Error(String(b.reason || "reported by agent")));
        send(res, 200, { ok: true });
      },

      // GET ?id=<round>&phase=before|after → the stored PNG (panel thumbnails, M2).
      image(req, res) {
        const q = new URL(req.url, "http://local").searchParams;
        const id = q.get("id") || "";
        const phase = q.get("phase") === "after" ? "after" : "before";
        if (!/^[a-z0-9]{4,32}$/i.test(id)) return send(res, 400, { ok: false, msg: "bad round id" });
        const file = store.fileOf(id, `${phase}.png`);
        if (!fs.existsSync(file)) return send(res, 404, { ok: false, msg: "no image for that phase" });
        res.writeHead(200, { "content-type": "image/png", "cache-control": "no-store" });
        fs.createReadStream(file).pipe(res);
      },
    },
  };
};
