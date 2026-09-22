#!/usr/bin/env node
// 🔑 Studio Lease — M4 proof (v0.1.6 → v0.1.7): a sibling run is a stranger at the door.
//
//   node "tests/m4-session-gate.js"
//
// Two layers, both real code — no stubs of the thing under test:
//
//   ROUTE  · boots tests/baseline-m4-index.js (a byte-for-byte copy of the index.js that
//            was DEPLOYED as v0.1.6) next to the current index.js on throwaway data dirs,
//            asks both the same status() questions and asserts which answers must be
//            identical and which single one is allowed to change.
//   HOOK   · spawns the real hook/pretooluse.js with a real OFFICE_AGENT/OFFICE_SESSION
//            against the current plugin on a throwaway port, so "the hook actually sends
//            the session" is proven by the deny that comes back, not by reading the file.
//
// The four cases the card asks for, in both layers:
//   same session · other session · either side empty · no lease at all.
"use strict";

const assert = require("assert");
const fs = require("fs");
const http = require("http");
const os = require("os");
const path = require("path");
const { spawn } = require("child_process");

const NEW_SRC = fs.readFileSync(path.join(__dirname, "..", "index.js"), "utf8");
const OLD_SRC = fs.readFileSync(path.join(__dirname, "baseline-m4-index.js"), "utf8");
const PLUGIN = path.join(__dirname, "..", "index.js");
const HOOK = process.argv[2]
  ? path.resolve(process.argv[2])
  : path.join(__dirname, "..", "hook", "pretooluse.js");
const WRITE_TOOL = "mcp__Roblox_Studio__execute_luau";   // 🔒 needs a lease (spec §4)

const AGENT = "oribe-souta";
const MINE = "s-mine-1789994328856";
const OTHER = "s-other-1789900000000";

let pass = 0, fail = 0;
const check = (name, fn) => {
  try { fn(); pass++; console.log(`  PASS  ${name}`); }
  catch (e) { fail++; console.log(`  FAIL  ${name}\n        ${e && e.message}`); }
};

let seq = 0;
function boot(src) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "studio-lease-m4-"));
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
  return { mod, dataDir, cmd: (name, input) => new Promise((res) => mod.onCommand(name, input, res, null)) };
}

// Only the fields that must not move: remainingSec ticks between the two runs.
const summarise = (r) => ({
  allowed: r.allowed,
  message: r.message,
  holds: (r.holds || []).length,
  blockedBy: r.blockedBy ? { agent: r.blockedBy.agent, session: r.blockedBy.session, studioId: r.blockedBy.studioId } : null,
});

// ---- ROUTE scenarios ---------------------------------------------------------
// Each returns the summarised status() answer. A name starting with CHANGED must differ
// between v0.1.6 and v0.1.7; every other name must be identical.
const scenarios = {
  // 1 · same session — my own run holds it, nothing to block me.
  async "same session → allowed, I am the holder"(p) {
    await p.cmd("acquire", { agent: AGENT, studioId: "s", session: MINE, turn: "tA", reason: "r", ttlSec: 900 });
    return summarise(await p.cmd("status", { agent: AGENT, session: MINE }));
  },
  // 2 · other session — the one thing M4 changes.
  async "CHANGED — other session of my own agent id now blocks me"(p) {
    await p.cmd("acquire", { agent: AGENT, studioId: "s", session: OTHER, turn: "tB", reason: "r", ttlSec: 900 });
    return summarise(await p.cmd("status", { agent: AGENT, session: MINE }));
  },
  // 3a · caller says nothing → no opinion, v0.1.6 behaviour to the byte.
  async "empty caller session → no opinion (0.1.6 behaviour)"(p) {
    await p.cmd("acquire", { agent: AGENT, studioId: "s", session: OTHER, turn: "tB", reason: "r", ttlSec: 900 });
    return summarise(await p.cmd("status", { agent: AGENT }));
  },
  // 3b · the LEASE carries no session (pre-0.1.6 lease, or a caller that sent none).
  async "empty lease session → no opinion (0.1.6 behaviour)"(p) {
    await p.cmd("acquire", { agent: AGENT, studioId: "s", turn: "tB", reason: "r", ttlSec: 900 });
    return summarise(await p.cmd("status", { agent: AGENT, session: MINE }));
  },
  // 3c · neither side knows.
  async "both sides empty → no opinion (0.1.6 behaviour)"(p) {
    await p.cmd("acquire", { agent: AGENT, studioId: "s", turn: "tB", reason: "r", ttlSec: 900 });
    return summarise(await p.cmd("status", { agent: AGENT }));
  },
  // 4 · no lease at all.
  async "no lease → allowed, the friendly line"(p) {
    return summarise(await p.cmd("status", { agent: AGENT, session: MINE }));
  },
  // guardrails: the M2 contract with a DIFFERENT agent must not move an inch.
  async "another agent holds → still denied with the old wording"(p) {
    await p.cmd("acquire", { agent: "kaede-rin", studioId: "s", session: OTHER, turn: "tR", reason: "r", ttlSec: 900 });
    return summarise(await p.cmd("status", { agent: AGENT, session: MINE }));
  },
  async "another agent holds, and I sent no session → unchanged"(p) {
    await p.cmd("acquire", { agent: "kaede-rin", studioId: "s", session: OTHER, turn: "tR", reason: "r", ttlSec: 900 });
    return summarise(await p.cmd("status", { agent: AGENT }));
  },
  // a sibling lease no longer counts as "mine" in holds[].
  async "CHANGED — a sibling lease is no longer listed in holds[]"(p) {
    await p.cmd("acquire", { agent: AGENT, studioId: "s1", session: OTHER, turn: "tB", ttlSec: 900 });
    await p.cmd("acquire", { agent: AGENT, studioId: "s2", session: MINE, turn: "tA", ttlSec: 900 });
    const r = await p.cmd("status", { agent: AGENT, session: MINE });
    return { holds: (r.holds || []).map((l) => l.studioId).sort(), allowed: r.allowed };
  },
  // status without agent= is the panel's call: no verdict at all, before or after.
  async "status with no agent= carries no verdict"(p) {
    await p.cmd("acquire", { agent: AGENT, studioId: "s", session: OTHER, ttlSec: 900 });
    const r = await p.cmd("status", { session: MINE });
    return { allowed: r.allowed, message: r.message, holds: r.holds, blockedBy: r.blockedBy, count: r.count };
  },
};

// ---- the HOOK layer ----------------------------------------------------------
function startHarness() {
  const dataDir = fs.mkdtempSync(path.join(os.tmpdir(), "studio-lease-m4hook-"));
  const ctx = {
    dataDir, manifest: { version: "m4-proof" },
    reg: { agents: { "oribe-souta": { name: "Oribe Souta" }, "kaede-rin": { name: "Kaede Rin" } } },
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

// session === null means "the variable is not set at all"; "" means set but empty.
function runHook({ agent, session, port }) {
  return new Promise((resolve) => {
    const env = { ...process.env, OFFICE_AGENT: agent };
    if (session === null) delete env.OFFICE_SESSION; else env.OFFICE_SESSION = session;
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
    p.stdin.end(JSON.stringify({ session_id: "m4", tool_name: WRITE_TOOL, tool_input: { code: "print(1)" } }));
  });
}

async function main() {
  console.log(`🔑 Studio Lease — M4 session gate`);
  console.log(`   new    : ${PLUGIN}`);
  console.log(`   baseline: tests/baseline-m4-index.js (deployed v0.1.6)`);
  console.log(`   hook   : ${HOOK}\n[ROUTE — v0.1.6 vs v0.1.7]`);

  for (const [name, fn] of Object.entries(scenarios)) {
    const mustDiffer = name.startsWith("CHANGED");
    const a = JSON.stringify(await fn(boot(OLD_SRC)));
    const b = JSON.stringify(await fn(boot(NEW_SRC)));
    check(name, () => {
      if (mustDiffer) assert.notStrictEqual(a, b, `both builds answered ${a}`);
      else assert.strictEqual(b, a, `v0.1.6 ${a}\n        v0.1.7 ${b}`);
    });
    if (mustDiffer) console.log(`        v0.1.6 ${a}\n        v0.1.7 ${b}`);
  }

  // The verdicts themselves, not just "it differs".
  console.log(`\n[ROUTE — what v0.1.7 actually answers]`);
  {
    const p = boot(NEW_SRC);
    await p.cmd("acquire", { agent: AGENT, studioId: "s", session: OTHER, turn: "tB", reason: "vip room", ttlSec: 900 });

    const other = await p.cmd("status", { agent: AGENT, session: MINE });
    check(`other session → allowed:false, blockedBy names the sibling run`, () => {
      assert.strictEqual(other.allowed, false);
      assert.strictEqual(other.blockedBy.session, OTHER);
      assert.strictEqual(other.holds.length, 0);
      assert.ok(other.message.includes("another run of Oribe Souta"), other.message);
      assert.ok(other.message.includes(OTHER), other.message);
      assert.ok(other.message.includes("vip room"), other.message);
    });
    console.log(`        ↳ "${other.message}"`);

    const same = await p.cmd("status", { agent: AGENT, session: OTHER });
    check(`same session → allowed:true, holds it`, () => {
      assert.strictEqual(same.allowed, true);
      assert.strictEqual(same.blockedBy, null);
      assert.strictEqual(same.holds.length, 1);
    });

    const blank = await p.cmd("status", { agent: AGENT, session: "" });
    check(`caller session empty → allowed:true (never read as "someone else")`, () => {
      assert.strictEqual(blank.allowed, true);
      assert.strictEqual(blank.holds.length, 1);
    });

    const free = boot(NEW_SRC);
    const none = await free.cmd("status", { agent: AGENT, session: MINE });
    check(`no lease → allowed:true, "no lease on any Studio right now"`, () => {
      assert.strictEqual(none.allowed, true);
      assert.strictEqual(none.count, 0);
      assert.ok(none.message.includes("no lease on any Studio"), none.message);
    });
  }

  // ---- the hook, spawned for real -------------------------------------------
  console.log(`\n[HOOK — the real process, OFFICE_SESSION from env]`);
  const { server, dataDir, port } = await startHarness();

  const free = await runHook({ agent: AGENT, session: MINE, port });
  check(`no lease → allow (exit 0, no stdout)`, () => {
    assert.strictEqual(free.code, 0, `exit ${free.code}`);
    assert.strictEqual(free.out, "", `expected no stdout, got: ${free.out}`);
  });

  await get(port, `/plugin/studio-lease/acquire?agent=${AGENT}&studioId=harness&session=${OTHER}&ttlSec=120&reason=sibling%20run`);

  const blocked = await runHook({ agent: AGENT, session: MINE, port });
  check(`sibling session holds it → deny, naming the other run`, () => {
    assert.strictEqual(blocked.code, 0, `exit ${blocked.code}`);
    assert.strictEqual(blocked.decision, "deny", `decision was ${blocked.decision}`);
    assert.ok(blocked.reason.includes("another run of Oribe Souta"), blocked.reason);
    assert.ok(blocked.reason.includes(OTHER), blocked.reason);
    assert.ok(/\(\d+s left/.test(blocked.reason), blocked.reason);
  });
  console.log(`        ↳ "${blocked.reason}"`);

  const holder = await runHook({ agent: AGENT, session: OTHER, port });
  check(`same session as the holder → allow`, () => {
    assert.strictEqual(holder.code, 0);
    assert.strictEqual(holder.out, "", `expected no stdout, got: ${holder.out}`);
  });

  const blank = await runHook({ agent: AGENT, session: "", port });
  check(`OFFICE_SESSION empty → allow (fail-open on the unknown run)`, () => {
    assert.strictEqual(blank.code, 0);
    assert.strictEqual(blank.out, "", `expected no stdout, got: ${blank.out}`);
  });

  const unset = await runHook({ agent: AGENT, session: null, port });
  check(`OFFICE_SESSION not set at all → allow`, () => {
    assert.strictEqual(unset.code, 0);
    assert.strictEqual(unset.out, "", `expected no stdout, got: ${unset.out}`);
  });

  const stranger = await runHook({ agent: "kaede-rin", session: MINE, port });
  check(`another agent → still deny, with the old wording (M2 unchanged)`, () => {
    assert.strictEqual(stranger.decision, "deny");
    assert.ok(stranger.reason.includes("Oribe Souta is currently holding"), stranger.reason);
  });

  server.close();
  try { fs.rmSync(dataDir, { recursive: true, force: true }); } catch {}

  console.log(`\n${fail === 0 ? "✅" : "❌"} ${pass} passed, ${fail} failed`);
  process.exit(fail ? 1 : 0);
}

main().catch((e) => { console.error("m4 proof crashed:", e); process.exit(2); });
