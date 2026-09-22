// 📸 StudioShot — server side.
//
// Flow (docs/tech-spike.md, Rin): a plugin has no MCP client, so `studioshot` queues one
// job and hands it to an agent with mcp:roblox_studio through ctx.runClaude — one turn
// for all frames. The agent frames the target with luau/frame.lua, reports place/model
// to /resolve (→ reserved NNN.png paths), captures each frame with screen_capture, saves
// it to its path and calls /frame-done, which drives the panel's progress live.
"use strict";

const fs = require("fs");
const path = require("path");

// /plugins/reload only clears *this* file from require.cache before re-requiring it
// (daemon/plugins.js) — its own `require("./lib/...")` calls below would otherwise still
// hand back whatever lib/*.js looked like on the first load. Evict them ourselves first,
// every time this module runs, so a reload always re-reads lib/ from disk too.
for (const f of fs.readdirSync(path.join(__dirname, "lib"))) {
  if (f.endsWith(".js")) delete require.cache[require.resolve(path.join(__dirname, "lib", f))];
}

const { parseArgs, PRESETS, FRAMES } = require("./lib/args");
const gallery = require("./lib/gallery");
const { buildLuauChunk, buildPrompt, pickAgent, callerOf } = require("./lib/job");

const BASE = "http://127.0.0.1:8787/plugin/studioshot";
const JOB_TIMEOUT_MS = 20 * 60 * 1000; // single-shot jobs (hero/front/top): no progress for this long → interrupted
// Multi-frame (turntable) jobs land a frame every ~25-30s (docs/turntable-stall.md timeline),
// so 20 minutes of silence means a turn that hung ~18 minutes ago, not one still working.
// 120s catches a stuck turn fast enough to resume it (see the `resume` command below)
// instead of burning the rest of a 20-minute window on a dead turn.
const MULTI_FRAME_TIMEOUT_MS = 120 * 1000;
// ...but only once frames are actually landing. Before /resolve the turn reports nothing at
// all while it spawns, connects the Studio MCP, calls list_roblox_studios / get_studio_state
// and runs the framing chunk — that took 190s on job mu15gioybqky (docs/turntable-stall.md
// timeline: created 11:18:35, /resolve 11:21:45). Arming the 120s window over that startup
// is what killed job mu2m0msc597r at 0/12 while its turn was still healthy, so the silent
// startup gets its own, much longer window.
const RESOLVE_TIMEOUT_MS = 8 * 60 * 1000;
// The gap from /resolve to the *first* /frame-done is not a frame-to-frame gap: it also
// covers hideGui, the one-off `save-capture -Mark`, and the first execute_luau +
// screen_capture + save. It ran 57s on mu15gioybqky but blew past 120s on mu5d4rip9xy2,
// which killed that job at 0/12 with hideGui already reported — the same mistake as above,
// one phase later. The window only tightens to MULTI_FRAME_TIMEOUT_MS once a frame has
// actually landed and the job has shown what its real per-frame rhythm is.
const FIRST_FRAME_TIMEOUT_MS = 5 * 60 * 1000;
const ACTIVE = new Set(["running", "shooting"]);

// How long this job may stay silent right now. The window tightens as the job proves
// itself: silent startup → first frame → steady per-frame rhythm.
const timeoutFor = (job) =>
  job.status === "running" ? RESOLVE_TIMEOUT_MS      // still spawning / framing, nothing to report yet
  : job.total === 1 ? JOB_TIMEOUT_MS                 // one shot: unchanged
  : job.done.length === 0 ? FIRST_FRAME_TIMEOUT_MS   // hideGui + mark + first capture
  : MULTI_FRAME_TIMEOUT_MS;                          // frames land every ~25-30s

// Model folder for a dry-run preview: last segment of the path (the real name comes from Studio).
const modelNameFor = (target) =>
  target.kind === "selection" ? "selection" : target.path.split(".").pop() || target.path;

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

function send(res, status, obj) {
  res.writeHead(status, { "content-type": "application/json; charset=utf-8" });
  res.end(JSON.stringify(obj));
}

// The first frame (1-based) not yet in job.done — where a stuck/resumed job should continue.
function firstMissingFrame(job) {
  for (let i = 1; i <= job.total; i++) if (!job.done.includes(i)) return i;
  return job.total;
}

// What a finished job says about the HUD, from what the agent posted to /gui-state.
function guiWarnings(g) {
  if (!g || !g.hide) return ["hideGui state never reported"];
  if (!g.restore) return ["restore was never confirmed - HUD may still be hidden"];
  const w = [];
  if (g.hide.n !== g.restore.n)
    w.push(`restore turned ${g.restore.n}/${g.restore.total} ScreenGuis back on, hideGui turned off ${g.hide.n}/${g.hide.total}`);
  if (g.hide.dev !== true || g.restore.dev !== true)
    w.push(`ShowDevelopmentGui not confirmed set: hide dev=${g.hide.dev}, restore dev=${g.restore.dev}`);
  return w;
}

module.exports = (ctx) => {
  const jobFile = path.join(ctx.dataDir, "job.json");
  let timer = null;
  let job = (() => {
    try {
      const j = JSON.parse(fs.readFileSync(jobFile, "utf8"));
      // Pre-0.1.9 records stored pickAgent's answer in `agent`, which made every job look
      // like Souta's (job mu8gpj81hxxt was Rin's). Put that value where it belongs — the
      // runner — and leave the caller unknown: a record written before /cmd was signed
      // has no evidence of who ordered it, and inventing one is the bug being fixed.
      if (j && !("runner" in j)) {
        j.runner = j.agent || null;
        j.agent = null;
        fs.writeFileSync(jobFile, JSON.stringify(j, null, 2));
      }
      if (ACTIVE.has(j.status)) { // office restarted mid-job: that agent turn is gone
        gallery.releaseShotPaths(j.outputs || []);
        (j.warnings ||= []).push(...guiWarnings(j.guiState));
        delete j.ending;
        Object.assign(j, { status: "interrupted", error: "office restarted during the job" });
        fs.writeFileSync(jobFile, JSON.stringify(j, null, 2));
      }
      return j;
    } catch { return null; }
  })();

  function save() {
    fs.mkdirSync(ctx.dataDir, { recursive: true });
    fs.writeFileSync(jobFile, JSON.stringify(job, null, 2));
  }
  const emit = () => ctx.broadcast({ type: "plugin.event", plugin: "studioshot", job });

  function arm() {
    clearTimeout(timer);
    const id = job.id;
    const ms = timeoutFor(job);
    const startingUp = job.status === "running";
    timer = setTimeout(() => {
      if (!job || job.id !== id) return;
      // The short per-frame window reads as "120s"; the multi-minute ones as "N min".
      const how = ms < 5 * 60 * 1000 ? `${Math.round(ms / 1000)}s` : `${Math.round(ms / 60000)} min`;
      const error = startingUp
        ? `no progress for ${how}, the turn never reached /resolve`
        : job.total > 1
        ? `no progress for ${how}, stuck at frame ${firstMissingFrame(job)}/${job.total}`
        : `no progress for ${how}`;
      finish("interrupted", error);
    }, ms);
    if (timer.unref) timer.unref();
  }

  function finish(status, error) {
    if (!job || !ACTIVE.has(job.status)) return;
    clearTimeout(timer);
    gallery.releaseShotPaths(job.outputs); // drop placeholders that never got a frame
    const hud = guiWarnings(job.guiState);
    (job.warnings ||= []).push(...hud);
    delete job.ending;
    Object.assign(job, { status, error: error || null, endedAt: new Date().toISOString() });
    save();
    emit();
    ctx.feed(`📸 StudioShot ${job.id}${job.agent ? ` (for ${job.agent})` : ""}: ${status} ${job.done.length}/${job.total}${error ? " — " + error : ""}${hud.length ? " ⚠ " + hud.join("; ") : ""}`);
  }

  // Restore is the agent's last step, after the last /frame-done or a /fail. While hideGui
  // is reported and restore isn't, the HUD is still off: keep the job open and let
  // /gui-state phase=restore close it (or the turn ending / the timeout, which then warn).
  function settle(status, error) {
    const g = job.guiState;
    if (!(g && g.hide && !g.restore)) return finish(status, error);
    job.ending = { status, error: error || null };
    save();
    emit();
  }

  // Starts ctx.runClaude for the current `job` (a fresh job or a resume) and wires up
  // settlement when the turn ends. Returns an error reply object if runClaude threw
  // synchronously (job is already "failed" by then), or null on a normal launch.
  function launchTurn(agent, promptOpts) {
    const id = job.id;
    save();
    emit();
    arm();
    let turn;
    try {
      turn = ctx.runClaude(agent, buildPrompt(job, promptOpts));
    } catch (e) {
      finish("failed", String((e && e.message) || e));
      return { ok: false, msg: job.error, job };
    }
    // If runClaude gives us the turn, settle the job when it ends; otherwise the
    // callbacks (/frame-done, /fail) and the timeout do it.
    if (turn && typeof turn.then === "function") {
      turn.then(
        () => job && job.id === id && (job.ending
          ? finish(job.ending.status, job.ending.error)
          : finish(job.done.length ? "partial" : "failed", `agent turn ended at ${job.done.length}/${job.total}`)),
        (e) => job && job.id === id && finish("failed", String((e && e.message) || e)),
      );
    }
    return null;
  }

  // Body of an agent callback, checked against the active job. Sends the error itself.
  async function activeJob(req, res) {
    let b;
    try { b = await readJson(req); } catch { send(res, 400, { ok: false, msg: "body must be JSON" }); return null; }
    if (!job || b.job !== job.id) {
      ctx.log(`[studioshot] 404 unknown job: ${JSON.stringify(b.job)} (current job: ${job ? `${job.id} ${job.status}` : "none"})`);
      send(res, 404, { ok: false, msg: "unknown job: " + b.job });
      return null;
    }
    if (!ACTIVE.has(job.status)) {
      ctx.log(`[studioshot] 409 job ${job.id} is ${job.status} (rejected callback, body.job=${JSON.stringify(b.job)})`);
      send(res, 409, { ok: false, msg: `job ${job.id} is ${job.status}` });
      return null;
    }
    return b;
  }

  return {
    // `payload` is the raw POST body the daemon read for /cmd (daemon/plugins.js) — the
    // only place the *caller's* identity can come from, since no header reaches a plugin.
    onCommand(cmd, args, reply, payload) {
      if (cmd !== "studioshot") return reply({ ok: false, msg: "unknown command: " + cmd });
      const a = parseArgs(args);
      if (!a.ok) return reply(a);
      const total = a.preset === "turntable" ? a.frames : 1;

      // Resolved per /cmd, for this command only: never a default, never the last job's.
      const caller = callerOf(payload, a, ctx.reg);
      a.warnings.push(...caller.warnings);

      if (a.dry) {
        const place = a.place || "unknown-place";
        const model = modelNameFor(a.target);
        return reply({
          ok: true, dry: true, target: a.target, preset: a.preset, frames: a.frames, place, model, by: caller.by,
          outputs: gallery.peekShotPaths(ctx.workspace, place, model, total), warnings: a.warnings,
        });
      }
      if (job && ACTIVE.has(job.status))
        return reply({ ok: false, msg: `busy: job ${job.id} ${job.done.length}/${job.total} (${job.status})` });

      // resume=<jobId>[ start=N]: continue a stalled/partial/interrupted turntable job in a
      // fresh turn instead of re-shooting from frame 1. Frames already on disk (< the resume
      // point) are kept; docs/turntable-stall.md "resume, not frame-per-turn" explains why
      // this is a whole new turn (with its own hideGui/restore) rather than one turn per frame.
      if (a.resume) {
        if (!job || job.id !== a.resume)
          return reply({ ok: false, msg: `no such job to resume: ${a.resume}` });
        if (job.outputs.length !== job.total)
          return reply({ ok: false, msg: `job ${job.id} never reached /resolve — nothing to resume, start a fresh job instead` });
        if (job.done.length >= job.total)
          return reply({ ok: false, msg: `job ${job.id} already has all ${job.total} frames` });
        if (typeof ctx.runClaude !== "function")
          return reply({ ok: false, msg: "ctx.runClaude is not available — StudioShot can't reach Studio" });

        const startAt = a.start || firstMissingFrame(job);
        if (startAt > job.total)
          return reply({ ok: false, msg: `start must be 1..${job.total} (got ${startAt})` });

        for (let i = startAt; i <= job.total; i++) {
          const at = job.done.indexOf(i);
          if (at !== -1) job.done.splice(at, 1);
          fs.writeFileSync(job.outputs[i - 1], ""); // back to an empty placeholder, recaptured below
        }
        const resumeAgent = pickAgent(ctx.reg);
        // A resume is its own /cmd: whoever fires it becomes the job's agent, even if
        // someone else started it — the stored value is never carried over.
        Object.assign(job, {
          agent: caller.by, runner: resumeAgent,
          status: "running", error: null, warnings: a.warnings, guiState: null,
        });
        const rchunk = buildLuauChunk(job, fs.readFileSync(path.join(ctx.pluginDir, "luau", "frame.lua"), "utf8"));
        const err = launchTurn(resumeAgent, {
          base: BASE, chunk: rchunk, saver: path.join(ctx.pluginDir, "tools", "save-capture.ps1"), startAt,
        });
        return reply(err || { ok: true, job, resumedFrom: startAt });
      }

      if (typeof ctx.runClaude !== "function")
        return reply({ ok: false, msg: "ctx.runClaude is not available — StudioShot can't reach Studio" });

      const agent = pickAgent(ctx.reg);
      job = {
        id: Date.now().toString(36) + Math.random().toString(36).slice(2, 6),
        target: a.target, preset: a.preset, frames: a.frames, total, place: a.place, model: null,
        // agent = who ordered the shot (null if the caller didn't sign the /cmd);
        // runner = whose Claude turn drives Studio. They are rarely the same agent.
        agent: caller.by, runner: agent,
        status: "running", outputs: [], done: [], error: null, warnings: a.warnings, guiState: null,
        createdAt: new Date().toISOString(),
      };
      const chunk = buildLuauChunk(job, fs.readFileSync(path.join(ctx.pluginDir, "luau", "frame.lua"), "utf8"));
      const err = launchTurn(agent, { base: BASE, chunk, saver: path.join(ctx.pluginDir, "tools", "save-capture.ps1") });
      return reply(err || { ok: true, job });
    },

    routes: {
      // GET /plugin/studioshot/state → presets, frame limits and the current/last job.
      state(req, res) {
        send(res, 200, { presets: PRESETS, frames: FRAMES, job });
      },

      // POST {job, place, model} from the agent → reserves the NNN.png paths (idempotent).
      async resolve(req, res) {
        const b = await activeJob(req, res);
        if (!b) return;
        if (!job.outputs.length) {
          const place = job.place || b.place;
          if (!place || !b.model) return send(res, 400, { ok: false, msg: "place and model are required" });
          job.place = place;
          job.model = b.model;
          job.outputs = gallery.reserveShotPaths(ctx.workspace, place, b.model, job.total);
          job.status = "shooting";
          arm();
          save();
          emit();
        } else if (job.status === "running") { // a resumed turn: paths are already reserved
          job.status = "shooting";
          arm();
          save();
          emit();
        }
        send(res, 200, { ok: true, outputs: job.outputs });
      },

      // POST {job, i} after the agent saved frame i (1-based) to outputs[i-1].
      async "frame-done"(req, res) {
        const b = await activeJob(req, res);
        if (!b) return;
        const i = Number(b.i);
        if (!Number.isInteger(i) || i < 1 || i > job.outputs.length)
          return send(res, 400, { ok: false, msg: `i must be 1..${job.outputs.length} (call /resolve first)` });
        const file = job.outputs[i - 1];
        let size = 0;
        try { size = fs.statSync(file).size; } catch {}
        if (!size) return send(res, 409, { ok: false, msg: `${file} is still empty — save the capture there first` });
        if (!job.done.includes(i)) job.done.push(i);
        arm();
        save();
        emit();
        if (job.done.length === job.total) settle("done");
        send(res, 200, { ok: true, done: job.done.length, total: job.total, status: job.status });
      },

      // POST {job, reason} when the agent can't continue (Play mode, bad target, …).
      async fail(req, res) {
        const b = await activeJob(req, res);
        if (!b) return;
        settle("failed", String(b.reason || "reported by agent"));
        send(res, 200, { ok: true, status: job.status });
      },

      // POST {job, phase: "hide"|"restore", n, total, dev} with what hideGui / restore returned
      // ("hidden <n>/<total> dev=<dev>", "ok gui <n>/<total> dev=<dev>"). finish() checks them.
      async "gui-state"(req, res) {
        const b = await activeJob(req, res);
        if (!b) return;
        if (b.phase !== "hide" && b.phase !== "restore")
          return send(res, 400, { ok: false, msg: `phase must be "hide" or "restore", got ${JSON.stringify(b.phase)}` });
        job.guiState = { ...job.guiState, [b.phase]: { n: Number(b.n), total: Number(b.total), dev: b.dev === true || b.dev === "true", at: new Date().toISOString() } };
        arm();
        save();
        emit();
        if (b.phase === "restore" && job.ending) finish(job.ending.status, job.ending.error);
        send(res, 200, { ok: true, status: job.status });
      },

      // GET ?job=<id>&i=<n> → a saved frame of the current job (panel thumbnails).
      shot(req, res) {
        const q = new URL(req.url, "http://local").searchParams;
        const i = Number(q.get("i"));
        if (!job || q.get("job") !== job.id || !job.done.includes(i)) return send(res, 404, { ok: false, msg: "no such shot" });
        res.writeHead(200, { "content-type": "image/png", "cache-control": "no-store" });
        fs.createReadStream(job.outputs[i - 1]).pipe(res);
      },
    },
  };
};
