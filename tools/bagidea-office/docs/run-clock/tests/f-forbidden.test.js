// test-plan.md §F — the forbidden list, checked against the source itself.
// A behavioural test cannot catch "someone added a git commit here later"; reading the
// files can. Everything here is static: no daemon, no network, no Studio.
"use strict";

const test = require("node:test");
const assert = require("node:assert");
const fs = require("fs");
const path = require("path");

const PLUGIN = path.join(__dirname, "..", "plugin");
const DOCS = path.join(__dirname, "..", "docs");

function walk(dir, out) {
  out = out || [];
  for (const name of fs.readdirSync(dir)) {
    if (name === "data" || name === "node_modules") continue;   // private runtime storage
    const full = path.join(dir, name);
    if (fs.statSync(full).isDirectory()) walk(full, out);
    else out.push(full);
  }
  return out;
}

const shipped = () => walk(PLUGIN);
const sources = () => shipped().filter((f) => /\.(js|html|json)$/.test(f));
const read = (f) => fs.readFileSync(f, "utf8");

// These checks scan CODE, not prose. The files explain in their comments exactly which
// things they must not do ("never rewrites settings.json", "has no permissionDecision"),
// and a scanner that cannot tell a comment from a call would fail on the explanation.
// (the `[^:]` guard keeps a URL's "//" from being read as the start of a comment)
const code = (f) => read(f)
  .replace(/\/\*[\s\S]*?\*\//g, "")
  .replace(/(^|[^:])\/\/[^\n]*/g, "$1");

test("F1 the plugin ships only its own files — no daemon/, godot/, shell or cli path is written", () => {
  for (const f of sources()) {
    const src = code(f);
    const rel = path.relative(PLUGIN, f);
    assert.ok(!/require\(['"][^'"]*daemon\//.test(src), `${rel} requires a daemon module`);
    assert.ok(!/writeFileSync\([^)]*(daemon|godot|\.claude)/.test(src), `${rel} writes outside the plugin`);
    assert.ok(!/settings\.json/.test(src), `${rel} mentions settings.json — M4 merges that by hand, code never rewrites it`);
  }
});

test("F4 nothing in the plugin or the suite commits, pushes, reloads plugins or restarts the daemon", () => {
  // The needles are split so this file does not match itself — it is scanned too.
  const banned = ["git com" + "mit", "git pu" + "sh", "/plugins/re" + "load",
    "/daemon/res" + "tart", "task" + "kill", "exec" + "Sync"];
  const all = sources().concat(walk(__dirname).filter((f) => f.endsWith(".js")));
  for (const f of all) {
    const src = code(f);
    const rel = path.relative(path.join(__dirname, ".."), f);
    for (const bad of banned) {
      assert.ok(!src.includes(bad), `${rel} contains "${bad}"`);
    }
  }
});

test("the shipped folder carries no tests — tests/ is a sibling, so deploy cannot copy them", () => {
  const strays = shipped().filter((f) => /\.test\.js$/.test(f) || /[\\/]tests?[\\/]/.test(f));
  assert.deepEqual(strays, [], "no test files under plugin/");
  assert.ok(fs.existsSync(path.join(__dirname, "helpers.js")), "the harness lives in tests/");
});

test("the hook only ever exits 0, and writes nothing outside its own data dir", () => {
  const src = code(path.join(PLUGIN, "hook", "posttooluse.js"));
  const exits = src.match(/process\.exit\((\d*)\)/g) || [];
  assert.ok(exits.length > 0, "it does exit explicitly");
  for (const e of exits) assert.equal(e, "process.exit(0)", `found ${e} — PostToolUse must never fail a turn`);
  assert.ok(!/permissionDecision/.test(src), "PostToolUse has no permission field; it must not pretend to");
  const writes = src.match(/append[A-Za-z]*Sync\([^,]+/g) || [];
  for (const w of writes) assert.ok(/LOG_FILE/.test(w), `writes to ${w} instead of its own log`);
});

test("the hook's own budget is under the settings.json timeout it asks for", () => {
  const src = read(path.join(PLUGIN, "hook", "posttooluse.js"));
  const hard = Number((src.match(/HARD_TIMEOUT_MS\s*=\s*(\d+)/) || [])[1]);
  const req = Number((src.match(/REQ_TIMEOUT_MS\s*=\s*(\d+)/) || [])[1]);
  assert.ok(hard > 0 && hard <= 3000, `hard timer ~3 s per spec §3 (found ${hard})`);
  assert.ok(req > 0 && req < hard, `one call must not outlive the whole budget (${req} vs ${hard})`);
  const install = read(path.join(DOCS, "install.md"));
  assert.ok(/"timeout":\s*5\b/.test(install), "install.md registers the 5 s timeout spec §3 asks for");
});

test("install.md tells M4 to MERGE a new PostToolUse array and to re-check the watchdog", () => {
  const install = read(path.join(DOCS, "install.md"));
  assert.ok(/PostToolUse/.test(install));
  assert.ok(/PreToolUse/.test(install), "it names what must not be touched");
  assert.ok(/hook-integrity-watchdog/.test(install), "and the check that proves it was not");
  assert.ok(/ok:true|"ok": true|ok: true/.test(install));
});

test("plugin.json is a valid 0.1.0 manifest whose commands match what onCommand answers", () => {
  const m = JSON.parse(read(path.join(PLUGIN, "plugin.json")));
  assert.equal(m.id, "run-clock");
  assert.equal(m.version, "0.1.0");
  assert.equal(m.panel, "panel.html");
  assert.deepEqual(m.commands.map((c) => c.name).sort(), ["history", "status"]);
  assert.ok(fs.existsSync(path.join(PLUGIN, m.panel)));
});
