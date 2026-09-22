// 🔑 Studio Lease — M2 PreToolUse hook (design.md §6.2).
//
// Wired in workspace/.claude/settings.json as a SECOND PreToolUse entry with
// matcher "mcp__Roblox_Studio__.*", next to (never instead of) daemon/perm.js.
// It lives inside the plugin: the daemon is not touched, perm.js is not touched.
//
// Contract, in one breath:
//   stdin  = { tool_name, tool_input, ... }   (same payload perm.js reads)
//   caller = process.env.OFFICE_AGENT         (perm.js:20 — the office sets it)
//            + process.env.OFFICE_SESSION     (M4 — which RUN of that agent; may be "")
//   stdout = { hookSpecificOutput: { hookEventName, permissionDecision, ... } }
//   exit   = ALWAYS 0.
//
// It denies exactly one situation: a Studio-mutating tool while SOMEONE ELSE holds
// a lease. Everything else — read-only Studio tools, no lease at all, a daemon that
// does not answer, a payload that will not parse — is allowed. That fail-open is the
// CEO's call (2026-09-20): a lease is advisory scheduling, and a plugin that is down
// must not brick the owner's own Studio work. Every fail-open is logged to the
// plugin's data dir so "it silently allowed everything" is never a guess.
"use strict";

const fs = require("fs");
const http = require("http");
const path = require("path");

const PREFIX = "mcp__Roblox_Studio__";
const HOST = process.env.STUDIO_LEASE_HOST || "127.0.0.1";
// 8787 is the office daemon. The env override exists so the proof run can point the
// hook at a dead port and show it still exits 0 (docs/proof-m2.md, case 4).
const PORT = Number(process.env.STUDIO_LEASE_PORT || process.env.BAGIDEA_PORT || 8787);
const REQ_TIMEOUT_MS = 2500;   // §6.2 "~2 s"
const HARD_TIMEOUT_MS = 8000;  // well inside the 10 s hook timeout in settings.json
const DATA_DIR = path.join(__dirname, "..", "data");
const LOG_FILE = path.join(DATA_DIR, "hook.log");
const LOG_MAX = 256 * 1024;

// Read-only tools skip the queue (spec.md §4). A lease that blocked
// list_roblox_studios would make it impossible to find out WHICH studioId to lease.
const READ_ONLY = new Set([
  "list_roblox_studios", "get_studio_state", "get_console_output",
  "search_game_tree", "inspect_instance", "script_read", "script_grep",
  "script_search", "search_asset", "http_get", "wait_job_finished",
  "store_image", "upload_image", "skill", "subagent",
]);

let done = false;

function log(event, extra) {
  try {
    fs.mkdirSync(DATA_DIR, { recursive: true });
    try {
      if (fs.statSync(LOG_FILE).size > LOG_MAX) fs.truncateSync(LOG_FILE, 0);
    } catch {}
    fs.appendFileSync(
      LOG_FILE,
      JSON.stringify({ at: new Date().toISOString(), event, ...extra }) + "\n",
      "utf8"
    );
  } catch {
    // A hook that cannot write its log still has to let the turn through.
  }
}

// The only two ways out of this file, and both exit 0.
function allow(why, extra) {
  if (done) return;
  done = true;
  if (why) log(why, extra || {});
  process.exit(0);           // no stdout = "no opinion", normal permissions apply
}

function deny(reason, extra) {
  if (done) return;
  done = true;
  log("deny", { ...(extra || {}), reason });
  process.stdout.write(JSON.stringify({
    hookSpecificOutput: {
      hookEventName: "PreToolUse",
      permissionDecision: "deny",
      permissionDecisionReason: reason,
    },
  }));
  process.exit(0);
}

// Nothing below may outlive this timer — a wedged socket must not hold a turn hostage.
const hardTimer = setTimeout(
  () => allow("fail-open", { why: "hard-timeout", ms: HARD_TIMEOUT_MS }),
  HARD_TIMEOUT_MS
);
hardTimer.unref();

let stdin = "";
process.stdin.setEncoding("utf8");
process.stdin.on("data", (c) => { stdin += c; });
process.stdin.on("error", () => allow("fail-open", { why: "stdin-error" }));
process.stdin.on("end", () => {
  let payload = {};
  try {
    payload = JSON.parse(stdin || "{}");
  } catch (e) {
    // A payload we cannot read is not evidence that anyone is blocked.
    return allow("fail-open", { why: "bad-payload", err: String(e && e.message || e) });
  }
  if (!payload || typeof payload !== "object") {
    return allow("fail-open", { why: "bad-payload", err: "not an object" });
  }

  const tool = String(payload.tool_name || "");
  if (!tool.startsWith(PREFIX)) process.exit(0);          // not ours, not even logged
  const short = tool.slice(PREFIX.length);
  if (READ_ONLY.has(short)) process.exit(0);              // §4 read-only — skip the queue

  const agent = process.env.OFFICE_AGENT || "claude";     // perm.js:20, same source
  // M4: WHICH run of that agent id is asking. Only processes the office spawned carry it
  // (daemon/server.js sets it next to OFFICE_AGENT); anything else — the owner's own
  // terminal, a run started by hand — sends "" and the route treats that as no opinion,
  // so an empty value can never turn into a deny (index.js, siblingRun).
  const session = process.env.OFFICE_SESSION || "";
  ask(agent, short, session);
});

function ask(agent, short, session) {
  const req = http.request({
    host: HOST,
    port: PORT,
    path: "/plugin/studio-lease/status?agent=" + encodeURIComponent(agent) +
          "&session=" + encodeURIComponent(session || ""),
    method: "GET",
    timeout: REQ_TIMEOUT_MS,
  }, (res) => {
    let buf = "";
    res.setEncoding("utf8");
    res.on("data", (c) => { buf += c; });
    res.on("end", () => {
      if (res.statusCode !== 200) {
        return allow("fail-open", { why: "http-" + res.statusCode, agent, tool: short });
      }
      let body;
      try { body = JSON.parse(buf); } catch (e) {
        return allow("fail-open", { why: "bad-json", agent, tool: short });
      }
      // allowed === false is the ONLY thing that denies. Anything else — ok:false, a
      // missing field, a shape we do not recognise — falls through to allow.
      if (!body || body.ok !== true || body.allowed !== false) {
        if (!body || body.ok !== true) {
          return allow("fail-open", { why: "not-ok", agent, tool: short });
        }
        return allow(null);   // holder, or no lease at all → allow, silently
      }
      const blocker = body.blockedBy || {};
      const secs = Number(blocker.remainingSec);
      const line = String(body.message || "Studio is leased by another agent.");
      // The route's own Deny copy (Kaede's, docs/ux-copy-th-en.md) says "in 12 minutes";
      // the CEO asked for the exact seconds, so they ride along at the end.
      const reason = Number.isFinite(secs)
        ? `${line} (${secs}s left · lease ${blocker.leaseId || "?"} · tool ${short})`
        : `${line} (tool ${short})`;
      deny(reason, { agent, session, tool: short, holder: blocker.agent,
        holderSession: blocker.session || "", remainingSec: secs });
    });
    res.on("error", () => allow("fail-open", { why: "res-error", agent, tool: short }));
  });
  req.on("error", (e) => allow("fail-open", {
    why: "req-error", err: String(e && e.code || e && e.message || e), agent, tool: short,
  }));
  req.on("timeout", () => {
    req.destroy();
    allow("fail-open", { why: "req-timeout", ms: REQ_TIMEOUT_MS, agent, tool: short });
  });
  req.end();
}

// Last line of defence: if anything at all throws where we did not expect it, the
// turn still goes through.
process.on("uncaughtException", (e) => allow("fail-open", { why: "uncaught", err: String(e && e.message || e) }));
