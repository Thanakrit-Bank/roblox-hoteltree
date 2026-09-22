// ⏱ Run Clock — PostToolUse hook (spec.md §1–§3).
//
// Contract, in one breath:
//   env    = OFFICE_TASK / OFFICE_AGENT / OFFICE_SESSION  (daemon/server.js:2380-2384)
//   stdout = {hookSpecificOutput:{hookEventName:"PostToolUse", additionalContext:"⏱ …"}}
//            ONLY when a checkpoint fired just now; otherwise nothing at all
//   exit   = ALWAYS 0, ALWAYS inside HARD_TIMEOUT_MS.
//
// PostToolUse has no permissionDecision field — this hook cannot block a tool even if
// it wanted to. What it CAN do is make the owner wait, so every failure path here is
// "exit 0 with no stdout, fast": daemon down, daemon slow, no run for this task, not an
// office-spawned process at all. A checkpoint is recorded as fired only by the route,
// and only after the checklist it needs is already in hand — a broken checklist is
// never banked as "said".
//
// Style and fail-open discipline follow plugins/studio-lease/hook/pretooluse.js.
"use strict";

const fs = require("fs");
const http = require("http");
const path = require("path");

const { buildChecklist, renderContext } = require("../lib/checklist");

const HOST = process.env.RUN_CLOCK_HOST || "127.0.0.1";
// The env override exists so the offline suite can point the hook at a test server —
// and at a dead port, to prove it still exits 0 silently (tests/hook.test.js).
const PORT = Number(process.env.RUN_CLOCK_PORT || process.env.BAGIDEA_PORT || 8787);
const REQ_TIMEOUT_MS = 1200;   // one call
const HARD_TIMEOUT_MS = 3000;  // §3: everything, well inside the 5 s settings.json timeout
// RUN_CLOCK_DATA_DIR keeps the offline suite's log writes out of the shipped folder.
const DATA_DIR = process.env.RUN_CLOCK_DATA_DIR || path.join(__dirname, "..", "data");
const LOG_FILE = path.join(DATA_DIR, "hook.log");
const LOG_MAX = 256 * 1024;

let done = false;

function log(event, extra) {
  try {
    fs.mkdirSync(DATA_DIR, { recursive: true });
    try { if (fs.statSync(LOG_FILE).size > LOG_MAX) fs.truncateSync(LOG_FILE, 0); } catch {}
    fs.appendFileSync(LOG_FILE,
      JSON.stringify({ at: new Date().toISOString(), event, ...extra }) + "\n", "utf8");
  } catch {
    // A hook that cannot write its own log still has nothing to say to the turn.
  }
}

// The two ways out. Both exit 0.
function silent(why, extra) {
  if (done) return;
  done = true;
  if (why) log(why, extra || {});
  process.exit(0);                       // no stdout = no opinion
}

function speak(context, extra) {
  if (done) return;
  done = true;
  log("checkpoint", extra || {});
  process.stdout.write(JSON.stringify({
    hookSpecificOutput: {
      hookEventName: "PostToolUse",
      additionalContext: context,
    },
  }));
  process.exit(0);
}

const hardTimer = setTimeout(() => silent("timeout", { ms: HARD_TIMEOUT_MS }), HARD_TIMEOUT_MS);
hardTimer.unref();

// PostToolUse pipes the tool's whole payload — including tool_response, which can be
// large. We never read it (the clock is about wall time, not which tool ran) but we do
// have to drain it, or a big payload blocks the writer. Drain without waiting for end.
try {
  process.stdin.resume();
  process.stdin.on("data", () => {});
  process.stdin.on("error", () => {});
} catch {}

// ---- tiny HTTP client, always resolving, never throwing ---------------------
function call(opts, cb) {
  let settled = false;
  const finish = (r) => { if (!settled) { settled = true; cb(r); } };
  const req = http.request({
    host: HOST, port: PORT, path: opts.path, method: opts.method || "GET",
    timeout: REQ_TIMEOUT_MS,
    headers: opts.body ? { "content-type": "application/json; charset=utf-8",
      "content-length": Buffer.byteLength(opts.body) } : undefined,
  }, (res) => {
    let buf = "";
    res.setEncoding("utf8");
    res.on("data", (c) => { buf += c; });
    res.on("end", () => {
      if (res.statusCode !== 200) return finish({ ok: false, err: "http-" + res.statusCode });
      try { finish({ ok: true, body: JSON.parse(buf) }); }
      catch { finish({ ok: false, err: "bad-json" }); }
    });
    res.on("error", () => finish({ ok: false, err: "res-error" }));
  });
  req.on("error", (e) => finish({ ok: false, err: String((e && e.code) || (e && e.message) || e) }));
  req.on("timeout", () => { req.destroy(); finish({ ok: false, err: "req-timeout" }); });
  if (opts.body) req.write(opts.body);
  req.end();
}

const cmdCall = (plugin, payload, cb) =>
  call({ path: "/plugin/" + plugin + "/cmd", method: "POST", body: JSON.stringify(payload) }, cb);

// ---- the run ---------------------------------------------------------------
const task = process.env.OFFICE_TASK || "";
const agent = process.env.OFFICE_AGENT || "";
const session = process.env.OFFICE_SESSION || "";

// Not an office-spawned run (the owner's own terminal, a hand-started CLI): there is no
// task id to ask about and guessing one would be worse than saying nothing.
if (!task) silent(null);

call({ path: "/plugin/run-clock/remaining?task=" + encodeURIComponent(task) }, (r) => {
  if (!r.ok) return silent("fail-open", { why: r.err, task });
  const b = r.body;
  if (!b || b.ok !== true || b.running !== true) return silent(null);   // §0 silence rule
  const due = Array.isArray(b.due) ? b.due : [];
  if (!due.length) return silent(null);                                 // nothing crossed

  if (b.landingDue) return withChecklist(b, due);
  return claim(b, due, null);
});

// §2 — the one checkpoint allowed two outbound calls. Both are asked; whichever fails
// contributes a line SAYING it failed. Asked BEFORE the checkpoint is claimed, so a
// timeout here leaves the checkpoint unfired and the next tool call tries again.
function withChecklist(b, due) {
  let ship = null, lease = null;
  const maybe = () => { if (ship && lease) claim(b, due, buildChecklist({ ship, lease })); };
  cmdCall("ship-board", { cmd: "status" }, (r) => { ship = r; maybe(); });
  cmdCall("studio-lease", {
    cmd: "status",
    args: `agent=${agent} session=${session}`,
  }, (r) => { lease = r; maybe(); });
}

// /fired is a route, not a cmd — the claim is what makes a checkpoint "said".
function claim(b, due, lines) {
  call({
    path: "/plugin/run-clock/fired",
    method: "POST",
    body: JSON.stringify({ task, checkpoints: due, agent, session }),
  }, (r) => {
    if (!r.ok || !r.body || !Array.isArray(r.body.claimed) || !r.body.claimed.length) {
      // Someone else already said it, or the route is gone. Either way: not twice.
      return silent(r.ok ? null : "fail-open", r.ok ? undefined : { why: r.err, task });
    }
    const claimed = r.body.claimed;
    const landing = b.landingCheckpoint && claimed.includes(b.landingCheckpoint);
    const text = landing && lines ? renderContext(b.message, lines) : b.message;
    speak(text, { task, agent, session, claimed, landing: !!landing });
  });
}

// Last line of defence: an unexpected throw still leaves the turn alone.
process.on("uncaughtException", (e) => silent("fail-open", { why: "uncaught", err: String((e && e.message) || e) }));
