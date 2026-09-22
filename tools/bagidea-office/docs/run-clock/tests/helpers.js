// Offline harness: the real plugin, a real HTTP server, no daemon and no Studio.
//
// The whole suite runs in seconds because nothing here sleeps — a run's age is set by
// writing startedAt into the past, which is also exactly what a 15-minute-old run looks
// like on disk.
"use strict";

const fs = require("fs");
const http = require("http");
const os = require("os");
const path = require("path");
const { spawn } = require("child_process");

const PLUGIN_DIR = path.join(__dirname, "..", "plugin");
const HOOK = path.join(PLUGIN_DIR, "hook", "posttooluse.js");

function tmpDir(tag) {
  const d = fs.mkdtempSync(path.join(os.tmpdir(), "run-clock-" + tag + "-"));
  return d;
}

function makeCtx(dataDir) {
  const events = [];
  return {
    dataDir,
    pluginDir: PLUGIN_DIR,
    manifest: { id: "run-clock", version: "0.1.0" },
    log: () => {},
    broadcast: (e) => events.push(e),
    feed: () => {},
    events,
  };
}

function loadPlugin(dataDir) {
  // require fresh each time so one test's module state can never leak into another
  delete require.cache[require.resolve(path.join(PLUGIN_DIR, "index.js"))];
  const factory = require(path.join(PLUGIN_DIR, "index.js"));
  const ctx = makeCtx(dataDir);
  return { mod: factory(ctx), ctx };
}

function readBody(req, cb) {
  let b = "";
  req.setEncoding("utf8");
  req.on("data", (c) => { b += c; });
  req.on("end", () => cb(b));
}

// A stand-in for the daemon's /plugin/<id>/… dispatch (daemon/plugins.js handleHttp),
// carrying the real run-clock module plus whatever stubs a test wants for the two
// plugins the T-5 checklist interrogates.
function startOffice(opts) {
  const o = opts || {};
  const dataDir = o.dataDir || tmpDir("data");
  const { mod, ctx } = loadPlugin(dataDir);
  const stubs = Object.assign({}, o.stubs);      // { "ship-board": (payload)=>({...}) | "hang" | "500" }

  const server = http.createServer((req, res) => {
    const m = req.url.match(/^\/plugin\/([\w-]+)\/(.+?)(\?|$)/);
    if (!m) { res.writeHead(404); return res.end(); }
    const [, id, sub] = m;

    if (id === "run-clock") {
      if (sub === "cmd") {
        return readBody(req, (body) => {
          let p = {}; try { p = JSON.parse(body || "{}"); } catch {}
          const reply = (data) => {
            res.writeHead(200, { "content-type": "application/json; charset=utf-8" });
            res.end(JSON.stringify(data));
          };
          mod.onCommand(p.cmd, p.args, reply, p);
        });
      }
      if (mod.routes && mod.routes[sub]) return mod.routes[sub](req, res, { readBody });
      res.writeHead(404); return res.end();
    }

    const stub = stubs[id];
    if (!stub) { res.writeHead(404); return res.end(); }
    return readBody(req, (body) => {
      let p = {}; try { p = JSON.parse(body || "{}"); } catch {}
      const out = typeof stub === "function" ? stub(p) : stub;
      if (out === "hang") return;                       // never answers: the timeout path
      if (out === "500") { res.writeHead(500); return res.end("nope"); }
      res.writeHead(200, { "content-type": "application/json; charset=utf-8" });
      res.end(JSON.stringify(out));
    });
  });

  return new Promise((resolve) => {
    server.listen(0, "127.0.0.1", () => {
      resolve({
        port: server.address().port,
        mod, ctx, dataDir, stubs,
        setStub: (id, fn) => { stubs[id] = fn; },
        runsFile: path.join(dataDir, "runs.json"),
        close: () => new Promise((r) => server.close(r)),
      });
    });
  });
}

// Age a run: rewrite startedAt so the plugin sees a run that began `minutes` ago.
function ageRun(dataDir, task, minutes) {
  const f = path.join(dataDir, "runs.json");
  const all = JSON.parse(fs.readFileSync(f, "utf8"));
  all[task].startedAt = Date.now() - minutes * 60000;
  fs.writeFileSync(f, JSON.stringify(all, null, 2), "utf8");
  return all[task];
}

function readRuns(dataDir) {
  try { return JSON.parse(fs.readFileSync(path.join(dataDir, "runs.json"), "utf8")); }
  catch { return {}; }
}

// Run the hook exactly the way Claude Code does: env in, tool payload on stdin,
// stdout captured. Returns { stdout, code, ms, context }.
function runHook(env, payload) {
  const started = Date.now();
  return new Promise((resolve) => {
    const child = spawn(process.execPath, [HOOK], {
      env: Object.assign({}, process.env, {
        OFFICE_TASK: "", OFFICE_AGENT: "", OFFICE_SESSION: "",
        RUN_CLOCK_DATA_DIR: env.RUN_CLOCK_DATA_DIR || tmpDir("hooklog"),
      }, env),
      stdio: ["pipe", "pipe", "pipe"],
    });
    let out = "", err = "";
    child.stdout.on("data", (c) => { out += c; });
    child.stderr.on("data", (c) => { err += c; });
    child.stdin.end(JSON.stringify(payload || {
      session_id: "s", tool_name: "Bash", tool_input: { command: "ls" },
      tool_response: { stdout: "x".repeat(2000) },
    }));
    child.on("close", (code) => {
      let context = null;
      if (out.trim()) {
        try { context = JSON.parse(out).hookSpecificOutput.additionalContext; } catch {}
      }
      resolve({ stdout: out, stderr: err, code, ms: Date.now() - started, context });
    });
  });
}

module.exports = { PLUGIN_DIR, HOOK, tmpDir, makeCtx, loadPlugin, startOffice, ageRun, readRuns, runHook };
