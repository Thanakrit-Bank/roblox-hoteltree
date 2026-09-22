#!/usr/bin/env node
// 🔑 Studio Lease — M2 hook proof. Re-runnable, no arguments needed:
//
//   node "tests/hook-proof.js"            # tests the DEPLOYED hook (what settings.json runs)
//   node "tests/hook-proof.js" <path>     # …or any other copy of pretooluse.js
//
// Every case pipes a fake PreToolUse payload into the real hook process with a real
// OFFICE_AGENT and checks what came back on stdout + the exit code. Nothing here
// touches Roblox Studio, and nothing acquires or releases a lease on the live daemon:
// another session of mine is holding the real Studio right now and this proof must be
// safe to run while it works.
//
// Two layers, on purpose:
//   LIVE     → the office daemon on :8787, read-only GETs against whatever lease is
//              really held at this moment. Proves the wiring end to end.
//   HARNESS  → the plugin's own index.js mounted on a throwaway port with an EMPTY
//              temp dataDir, so states the live registry cannot show me right now
//              (above all: "no lease at all") are real plugin output, not a stub.
"use strict";

const assert = require("assert");
const fs = require("fs");
const http = require("http");
const os = require("os");
const path = require("path");
const { spawn } = require("child_process");

const APP = path.resolve(__dirname, "..", "..", "..", "..");   // …/BagIdeaOffice/app
const DEPLOYED = path.join(APP, "plugins", "studio-lease", "hook", "pretooluse.js");
const HOOK = process.argv[2] ? path.resolve(process.argv[2]) : DEPLOYED;
const HOOK_LOG = path.join(path.dirname(HOOK), "..", "data", "hook.log");
const PLUGIN = path.join(__dirname, "..", "index.js");
const LIVE_PORT = 8787;
const WRITE_TOOL = "mcp__Roblox_Studio__execute_luau";   // 🔒 needs a lease (spec §4)
const READ_TOOL = "mcp__Roblox_Studio__script_read";     // 📖 skips the queue (spec §4)

let pass = 0, fail = 0;
const started = new Date();

function check(name, fn) {
  try { fn(); pass++; console.log(`  ✅ ${name}`); }
  catch (e) { fail++; console.log(`  ❌ ${name}\n     ${e && e.message}`); }
}

// ---- running the hook -------------------------------------------------------
function runHook({ payload, agent, port }) {
  return new Promise((resolve) => {
    const env = { ...process.env, OFFICE_AGENT: agent };
    if (port) env.STUDIO_LEASE_PORT = String(port);
    const p = spawn(process.execPath, [HOOK], { env, stdio: ["pipe", "pipe", "pipe"] });
    let out = "", err = "";
    p.stdout.on("data", (c) => { out += c; });
    p.stderr.on("data", (c) => { err += c; });
    p.on("close", (code) => {
      let decision = "allow (no output)", reason = "";
      if (out.trim()) {
        try {
          const j = JSON.parse(out).hookSpecificOutput || {};
          decision = j.permissionDecision || "?";
          reason = j.permissionDecisionReason || "";
        } catch { decision = "UNPARSEABLE"; }
      }
      resolve({ code, out, err, decision, reason });
    });
    p.stdin.end(typeof payload === "string" ? payload : JSON.stringify(payload));
  });
}

const toolPayload = (tool) => ({ session_id: "proof", tool_name: tool, tool_input: { code: "print(1)" } });

// ---- the harness: the real plugin, an empty dataDir, a throwaway port -------
function startHarness() {
  const dataDir = fs.mkdtempSync(path.join(os.tmpdir(), "studio-lease-hookproof-"));
  const ctx = {
    dataDir,
    manifest: { version: "proof" },
    reg: { agents: { "oribe-souta": { name: "Oribe Souta" }, "zoukei-kaede": { name: "Zoukei Kaede" } } },
    broadcast() {}, feed() {}, log() {},
  };
  const plugin = require(PLUGIN)(ctx);
  const server = http.createServer((req, res) => {
    const name = req.url.split("?")[0].replace("/plugin/studio-lease/", "");
    const handler = plugin.routes[name];
    if (!handler) { res.writeHead(404); return res.end("{}"); }
    handler(req, res);
  });
  return new Promise((resolve) => {
    server.listen(0, "127.0.0.1", () => resolve({ server, dataDir, port: server.address().port }));
  });
}

function get(port, p) {
  return new Promise((resolve, reject) => {
    http.get({ host: "127.0.0.1", port, path: p, timeout: 4000 }, (res) => {
      let b = ""; res.setEncoding("utf8");
      res.on("data", (c) => { b += c; });
      res.on("end", () => { try { resolve(JSON.parse(b)); } catch (e) { reject(e); } });
    }).on("error", reject).on("timeout", function () { this.destroy(); reject(new Error("timeout")); });
  });
}

function logLines() {
  try { return fs.readFileSync(HOOK_LOG, "utf8").trim().split("\n").filter(Boolean); }
  catch { return []; }
}

// ---- the proof --------------------------------------------------------------
(async () => {
  console.log(`🔑 Studio Lease — M2 PreToolUse hook proof`);
  console.log(`   hook   : ${HOOK}`);
  console.log(`   when   : ${started.toISOString()}`);
  assert.ok(fs.existsSync(HOOK), `hook not found: ${HOOK}`);

  // ============ LIVE daemon (read-only) =====================================
  let live = null;
  try { live = await get(LIVE_PORT, "/plugin/studio-lease/status"); } catch { /* offline */ }

  if (live && live.ok && live.count > 0) {
    const held = live.leases[0];
    const holder = held.agent;
    const stranger = holder === "zoukei-kaede" ? "oribe-souta" : "zoukei-kaede";
    console.log(`\n[LIVE :8787] real lease right now: ${held.agentName} → ${held.studioId} (${held.remainingSec}s left)`);

    const r1 = await runHook({ payload: toolPayload(WRITE_TOOL), agent: holder });
    check(`case 1 · LIVE holder "${holder}" → allow`, () => {
      assert.strictEqual(r1.code, 0, `exit ${r1.code}`);
      assert.strictEqual(r1.out, "", `expected no stdout, got: ${r1.out}`);
    });

    const r2 = await runHook({ payload: toolPayload(WRITE_TOOL), agent: stranger });
    check(`case 2 · LIVE someone else holds, "${stranger}" asks → deny + who/how long`, () => {
      assert.strictEqual(r2.code, 0, `exit ${r2.code}`);
      assert.strictEqual(r2.decision, "deny", `decision was ${r2.decision}`);
      assert.ok(r2.reason.includes(held.agentName), `reason must name the holder: ${r2.reason}`);
      assert.ok(r2.reason.includes(held.studioId), `reason must name the Studio: ${r2.reason}`);
      assert.ok(/\(\d+s left/.test(r2.reason), `reason must carry the seconds left: ${r2.reason}`);
    });
    console.log(`     ↳ "${r2.reason}"`);

    const r3 = await runHook({ payload: toolPayload(READ_TOOL), agent: stranger });
    check(`extra · LIVE read-only tool (script_read) while blocked → allow (spec §4)`, () => {
      assert.strictEqual(r3.code, 0);
      assert.strictEqual(r3.out, "");
    });

    const r4 = await runHook({ payload: toolPayload("Bash"), agent: stranger });
    check(`extra · non-Studio tool (Bash) → no opinion`, () => {
      assert.strictEqual(r4.code, 0);
      assert.strictEqual(r4.out, "");
    });
  } else {
    console.log(`\n[LIVE :8787] no live lease to lean on — the harness below covers every case.`);
  }

  // ============ HARNESS: real plugin, empty state ===========================
  const { server, dataDir, port } = await startHarness();
  console.log(`\n[HARNESS :${port}] plugin index.js on a temp dataDir (${dataDir})`);

  // 3 · no lease at all → allow. This is the state the live registry cannot show me
  //     right now, which is exactly why the harness exists.
  const empty = await get(port, "/plugin/studio-lease/status?agent=oribe-souta");
  const h3 = await runHook({ payload: toolPayload(WRITE_TOOL), agent: "oribe-souta", port });
  check(`case 3 · no lease on any Studio → allow (CEO: allow, M2 is advisory)`, () => {
    assert.strictEqual(empty.count, 0, `harness should start empty, saw ${empty.count}`);
    assert.strictEqual(empty.allowed, true);
    assert.strictEqual(h3.code, 0);
    assert.strictEqual(h3.out, "", `expected no stdout, got: ${h3.out}`);
  });

  // Now give the harness a lease held by somebody else.
  await get(port, "/plugin/studio-lease/acquire?agent=zoukei-kaede&studioId=harness-studio&ttlSec=120&reason=hook%20proof");
  const busy = await get(port, "/plugin/studio-lease/status?agent=oribe-souta");

  const h2 = await runHook({ payload: toolPayload(WRITE_TOOL), agent: "oribe-souta", port });
  check(`case 2b · HARNESS zoukei-kaede holds, oribe-souta asks → deny`, () => {
    assert.strictEqual(busy.allowed, false);
    assert.strictEqual(h2.code, 0);
    assert.strictEqual(h2.decision, "deny");
    assert.ok(h2.reason.includes("Zoukei Kaede"), h2.reason);
    assert.ok(h2.reason.includes("harness-studio"), h2.reason);
    assert.ok(/\(\d+s left/.test(h2.reason), h2.reason);
  });
  console.log(`     ↳ "${h2.reason}"`);

  const h1 = await runHook({ payload: toolPayload(WRITE_TOOL), agent: "zoukei-kaede", port });
  check(`case 1b · HARNESS the holder itself asks → allow`, () => {
    assert.strictEqual(h1.code, 0);
    assert.strictEqual(h1.out, "", `expected no stdout, got: ${h1.out}`);
  });

  server.close();
  try { fs.rmSync(dataDir, { recursive: true, force: true }); } catch {}

  // ============ 4 · daemon does not answer → fail-open + a log line =========
  console.log(`\n[FAIL-OPEN]`);
  const before = logLines().length;
  const dead = await runHook({ payload: toolPayload(WRITE_TOOL), agent: "oribe-souta", port: 59999 });
  const afterDead = logLines();
  check(`case 4 · daemon/plugin unreachable (port 59999) → allow + logged`, () => {
    assert.strictEqual(dead.code, 0, `exit ${dead.code}`);
    assert.strictEqual(dead.out, "", `expected no stdout, got: ${dead.out}`);
    assert.ok(afterDead.length > before, `nothing was appended to ${HOOK_LOG}`);
    const last = JSON.parse(afterDead[afterDead.length - 1]);
    assert.strictEqual(last.event, "fail-open", `last log entry: ${afterDead[afterDead.length - 1]}`);
    assert.ok(/ECONNREFUSED|req-error|req-timeout/.test(JSON.stringify(last)), JSON.stringify(last));
  });
  console.log(`     ↳ ${afterDead[afterDead.length - 1]}`);

  // ============ 5 · a payload that will not parse → exit 0 ==================
  const brokeCount = logLines().length;
  const broke = await runHook({ payload: '{"tool_name": "mcp__Roblox_Studio__execu', agent: "oribe-souta" });
  check(`case 5 · malformed stdin payload → exit 0, no opinion, logged`, () => {
    assert.strictEqual(broke.code, 0, `exit ${broke.code}`);
    assert.strictEqual(broke.out, "", `expected no stdout, got: ${broke.out}`);
    assert.strictEqual(broke.err, "", `expected no stderr, got: ${broke.err}`);
    const lines = logLines();
    assert.ok(lines.length > brokeCount, "bad payload should be logged too");
    assert.strictEqual(JSON.parse(lines[lines.length - 1]).why, "bad-payload");
  });
  const tail = logLines();
  console.log(`     ↳ ${tail[tail.length - 1]}`);

  const emptyStdin = await runHook({ payload: "", agent: "oribe-souta" });
  check(`extra · empty stdin → exit 0`, () => {
    assert.strictEqual(emptyStdin.code, 0);
    assert.strictEqual(emptyStdin.out, "");
  });

  // ============ the wiring itself ==========================================
  // Not "a file exists" — the command string settings.json holds, run verbatim
  // through a shell, with a real payload on stdin.
  console.log(`\n[WIRING]`);
  const SETTINGS = path.join(APP, "workspace", ".claude", "settings.json");
  const cfg = JSON.parse(fs.readFileSync(SETTINGS, "utf8"));
  const entries = cfg.hooks.PreToolUse;
  const ours = entries.filter((e) => JSON.stringify(e).includes("studio-lease"));
  check(`wiring · settings.json has a second entry, matcher mcp__Roblox_Studio__.* only`, () => {
    assert.strictEqual(entries.length, 2, `expected 2 PreToolUse entries, saw ${entries.length}`);
    assert.ok(entries[0].matcher === undefined, "perm.js entry must keep running for every tool");
    assert.ok(JSON.stringify(entries[0]).includes("perm.js"), "entry 0 is no longer perm.js");
    assert.strictEqual(ours.length, 1);
    assert.strictEqual(ours[0].matcher, "mcp__Roblox_Studio__.*");
    assert.strictEqual(ours[0].hooks[0].timeout, 10);
    assert.ok(Object.keys(cfg).join(",") === "hooks", `settings.json grew keys: ${Object.keys(cfg)}`);
  });

  const cmd = ours[0].hooks[0].command;
  const shelled = await new Promise((resolve) => {
    const p = spawn(cmd, {
      shell: true,
      env: { ...process.env, OFFICE_AGENT: "zoukei-kaede" },
      stdio: ["pipe", "pipe", "pipe"],
    });
    let out = "", err = "";
    p.stdout.on("data", (c) => { out += c; });
    p.stderr.on("data", (c) => { err += c; });
    p.on("close", (code) => resolve({ code, out, err }));
    p.stdin.end(JSON.stringify(toolPayload(WRITE_TOOL)));
  });
  check(`wiring · the command string in settings.json actually runs`, () => {
    assert.strictEqual(shelled.code, 0, `exit ${shelled.code}: ${shelled.err}`);
    assert.ok(!/Cannot find module|MODULE_NOT_FOUND/.test(shelled.err), shelled.err);
    // With the live lease held by someone else this denies; with none it stays silent.
    if (shelled.out.trim()) {
      assert.strictEqual(JSON.parse(shelled.out).hookSpecificOutput.permissionDecision, "deny");
    }
  });
  console.log(`     ↳ ${cmd}`);
  console.log(`     ↳ exit ${shelled.code}, stdout: ${shelled.out.trim() || "(empty = allow)"}`);

  console.log(`\n${fail === 0 ? "✅" : "❌"} ${pass} passed, ${fail} failed`);
  process.exit(fail === 0 ? 0 : 1);
})().catch((e) => { console.error("proof crashed:", e); process.exit(1); });
