// Save Preview Gate — smoke test.  Run: node tests/smoke.js
//
// Proves the M1 backend on a fixture pair (tests/before.json + tests/after.json)
// without Roblox Studio, without the daemon and without a single network call:
//
//   1. the diff engine finds the right added / removed / changed parts
//   2. the summary line reads "15 parts changed · Bedroom + Lighting"
//   3. an unedited round says "no parts changed" (a snapshot diffed against itself)
//   4. float slop below EPS is not a change; a real nudge is
//   5. the five commands in plugin.json are exactly the five the brief specifies
//   6. HARD RULE: no save / publish API token exists anywhere in the plugin source,
//      and the read-only gate actually refuses a chunk that contains one
"use strict";

const fs = require("fs");
const path = require("path");

const ROOT = path.join(__dirname, "..");
const { diffSnapshots, summaryLine, EPS } = require(path.join(ROOT, "lib", "diff"));
const { assertReadOnly, FORBIDDEN } = require(path.join(ROOT, "lib", "job"));
const { parseTarget, parseRoundId, parseLimit } = require(path.join(ROOT, "lib", "args"));

let failures = 0;
function check(label, actual, expected) {
  const a = JSON.stringify(actual);
  const e = JSON.stringify(expected);
  const ok = a === e;
  if (!ok) failures++;
  console.log(`  ${ok ? "PASS" : "FAIL"}  ${label}${ok ? "" : `\n          expected ${e}\n          actual   ${a}`}`);
}
function checkTrue(label, cond, detail = "") {
  if (!cond) failures++;
  console.log(`  ${cond ? "PASS" : "FAIL"}  ${label}${cond || !detail ? "" : `\n          ${detail}`}`);
}
const readJson = (f) => JSON.parse(fs.readFileSync(f, "utf8"));

// ---------------------------------------------------------------- 1. the diff
const before = readJson(path.join(__dirname, "before.json"));
const after = readJson(path.join(__dirname, "after.json"));
const d = diffSnapshots(before, after);
const summary = summaryLine(d);

console.log(`round fixture01 · target ${d.target}`);
console.log(`  before: ${d.before.parts} parts @ ${d.before.at}`);
console.log(`  after : ${d.after.parts} parts @ ${d.after.at}`);
console.log("");
console.log(`added   (${d.counts.added})`);
for (const p of d.added) console.log(`  + ${p.path}  [${p.group}]`);
console.log(`removed (${d.counts.removed})`);
for (const p of d.removed) console.log(`  - ${p.path}  [${p.group}]`);
console.log(`changed (${d.counts.changed})`);
for (const p of d.changed) console.log(`  ~ ${p.path}  [${p.group}]  ${p.fields.join(", ")}`);
console.log("");
console.log("by group");
for (const g of d.groups) console.log(`  ${g.group.padEnd(10)} ${g.total}  (+${g.added} -${g.removed} ~${g.changed})`);
console.log("");
console.log("summary.txt");
console.log(`  ${summary}`);
console.log("");
console.log("assertions");

check("counts", d.counts, { added: 3, removed: 1, changed: 11 });
check("total touched parts", d.total, 15);
check("added paths", d.added.map((p) => p.name).sort(), ["Curtain", "Headboard", "Painting"]);
check("removed paths", d.removed.map((p) => p.name), ["OldLamp"]);
check("groups, busiest first", d.groups.map((g) => `${g.group}:${g.total}`), ["Bedroom:10", "Lighting:5"]);
checkTrue("untouched group Lobby is not in the diff", !d.groups.some((g) => g.group === "Lobby"));
check("what changed on Wall2", d.changed.find((p) => p.name === "Wall2").fields, ["material"]);
check("what changed on Wall1", d.changed.find((p) => p.name === "Wall1").fields, ["size"]);
check("what changed on Bed", d.changed.find((p) => p.name === "Bed").fields, ["cframe"]);
checkTrue("Wall4 was not touched", !d.changed.some((p) => p.name === "Wall4"));
checkTrue("the Lighting fixture was not touched", !d.changed.some((p) => p.name === "Fixture"));

// ------------------------------------------------------------- 2. the summary
check("summary line", summary, "15 parts changed · Bedroom + Lighting");

// ------------------------------------------------- 3. a round that changed nothing
const same = diffSnapshots(before, before);
check("before vs before -> nothing", [same.total, summaryLine(same)], [0, "no parts changed"]);
check("one part -> singular", summaryLine({ total: 1, groups: [{ group: "Bedroom" }] }), "1 part changed · Bedroom");
check("four groups -> +N more", summaryLine({ total: 9, groups: ["A", "B", "C", "D"].map((g) => ({ group: g })) }), "9 parts changed · A + B + C + 1 more");

// ------------------------------------------------------------ 4. the float slop
checkTrue(`Wall3 moved by less than EPS (${EPS}) so cframe is not a change`,
  !d.changed.find((p) => p.name === "Wall3").fields.includes("cframe"),
  `it is reported as: ${d.changed.find((p) => p.name === "Wall3").fields.join(", ")}`);
const nudged = { ...after, parts: after.parts.map((p) => (p.name === "Wall4" ? { ...p, cframe: p.cframe.map((v, i) => (i === 2 ? v + 0.01 : v)) } : p)) };
check("a real 0.01 stud nudge IS a change", diffSnapshots(before, nudged).counts.changed, 12);

// --------------------------------------------------------------- 5. the manifest
const manifest = readJson(path.join(ROOT, "plugin.json"));
check("plugin id", manifest.id, "save-preview-gate");
check("commands", manifest.commands.map((c) => c.name), ["before", "after", "diff", "history", "status"]);
check("before/after take target=", manifest.commands.slice(0, 2).map((c) => c.args), ["target=<instance path>", "target=<instance path>"]);
check("diff takes id=", manifest.commands[2].args, "id=<round>");
check("history takes limit=", manifest.commands[3].args, "[limit=N]");

// ----------------------------------------------------------- 6. the HARD RULE
const sources = [
  path.join(ROOT, "index.js"),
  path.join(ROOT, "panel.html"),
  ...fs.readdirSync(path.join(ROOT, "lib")).map((f) => path.join(ROOT, "lib", f)),
  ...fs.readdirSync(path.join(ROOT, "luau")).map((f) => path.join(ROOT, "luau", f)),
];
const hits = [];
for (const f of sources) {
  const text = fs.readFileSync(f, "utf8");
  // lib/job.js is the gate itself: its FORBIDDEN list is the only place the tokens
  // are allowed to appear, as patterns. Skip that one file, scan every other line.
  if (path.basename(f) === "job.js") continue;
  for (const re of FORBIDDEN) {
    const m = re.exec(text);
    if (m) hits.push(`${path.relative(ROOT, f)}: ${m[0]}`);
  }
}
checkTrue(`no save/publish API token in ${sources.length - 1} source files`, hits.length === 0, hits.join("; "));

let refused = null;
try { assertReadOnly("local x = game:SavePlace()", "a test chunk"); } catch (e) { refused = e.message; }
checkTrue("the read-only gate refuses a chunk that would save", !!refused && /SavePlace/.test(refused), String(refused));
checkTrue("the gate lets an ordinary read-only chunk through", assertReadOnly("return #workspace:GetDescendants()", "x").length > 0);

// ------------------------------- 6b. the HARD RULE, again, for the M2 panel
// docs/ux-notes-kaede-20260919.md note 6: no Save / Publish / Apply / Sync control
// anywhere in the panel. The rule is enforced twice: here on the file (it also
// catches a control that only exists inside a JS template string, which a rendered
// DOM check can miss if that branch never runs), and in tests/panel-view.js on the
// real rendered DOM at 1100px and at 420px.
const panelRaw = fs.readFileSync(path.join(ROOT, "panel.html"), "utf8");
// Scan the code, not the prose: the file's own header comment has to be able to
// spell out which endpoints the panel refuses to call, and a comment can neither
// render a control nor send a request.
const panel = panelRaw.replace(/<!--[\s\S]*?-->/g, " ");
const BANNED_CONTROL = /\b(save|publish|apply|sync)\b/i;

// Every interactive element the file can produce, with its attributes and its label.
const controls = [];
const tagRe = /<(button|a|input|select|textarea|form)\b([^>]*)>/gi;
for (let m; (m = tagRe.exec(panel)); ) {
  const [whole, tag, attrs] = m;
  let label = attrs;
  if (tag === "button" || tag === "a") {
    const close = panel.indexOf(`</${tag}`, m.index + whole.length);
    if (close !== -1) label += " " + panel.slice(m.index + whole.length, close).replace(/<[^>]*>/g, " ");
  }
  controls.push(`<${tag}> ${label.replace(/\s+/g, " ").trim()}`);
}
checkTrue(`no Save/Publish/Apply/Sync control in panel.html (${controls.length} controls scanned)`,
  controls.length > 0 && !controls.some((c) => BANNED_CONTROL.test(c)),
  controls.filter((c) => BANNED_CONTROL.test(c)).join(" ; ") || "no control found at all — the scan matched nothing");

// …and the panel cannot mutate anything even under another label: it is GET-only.
const mutating = [
  [/<form\b/i, "a <form>"],
  [/method\s*:\s*["'](post|put|patch|delete)/i, "a mutating fetch"],
  [/\/cmd\b/, "a call to the /cmd endpoint"],
  [/XMLHttpRequest|sendBeacon/i, "another way to send a body"],
].filter(([re]) => re.test(panel)).map(([, what]) => what);
checkTrue("panel.html is read-only: no form, no POST/PUT/PATCH/DELETE, no /cmd", mutating.length === 0, mutating.join(", "));

const endpoints = [...panel.matchAll(/BASE\s*\+\s*["'](\/[a-z-]+)/gi), ...panel.matchAll(/\$\{BASE\}(\/[a-z-]+)/gi)]
  .map((m) => m[1]);
check("the panel talks to exactly two routes", [...new Set(endpoints)].sort(), ["/image", "/state"]);
check("plugin.json points at the panel", manifest.panel, "panel.html");

// ------------------------------------------------------- 7. argument parsing
check("before target=Workspace.Hotel", parseTarget("target=Workspace.Hotel").target, "Workspace.Hotel");
check("bare positional target", parseTarget("Workspace.Hotel").target, "Workspace.Hotel");
checkTrue("a missing target is refused", parseTarget("").ok === false);
checkTrue("target=selection is refused (a round needs the same path twice)", parseTarget("target=selection").ok === false);
checkTrue("a target with a quote in it is refused", parseTarget('target=Workspace."Hotel').ok === false);
check("a Thai model name survives", parseTarget("target=Workspace.โรงแรม").target, "Workspace.โรงแรม");
check("diff id=abc123", parseRoundId("id=abc123").id, "abc123");
check("history limit=5", parseLimit("limit=5").limit, 5);
check("history with no args", parseLimit("").limit, 20);
checkTrue("limit=0 is refused", parseLimit("limit=0").ok === false);

// ------------------------------------------------- 7. the blank-frame guard (M4)
// M3 QA found a before.png that was an empty viewport while after.png framed the
// model, and nothing in the round said so. lib/frame.js measures compressed bytes
// per pixel off the PNG IHDR; the numbers below are the real ones from round
// mu8eyyaio7uq and from the lowest-density real frame in workspace/gallery.
const { inspectPng, BLANK_DENSITY } = require(path.join(ROOT, "lib", "frame"));

// A PNG only as far as inspectPng reads it: magic + IHDR width/height, padded to size.
function fakePng(width, height, bytes) {
  const buf = Buffer.alloc(Math.max(bytes, 33));
  Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]).copy(buf, 0);
  buf.write("IHDR", 12, "ascii");
  buf.writeUInt32BE(width, 16);
  buf.writeUInt32BE(height, 20);
  return buf;
}
const tmp = fs.mkdtempSync(path.join(require("os").tmpdir(), "spg-frame-"));
const writeTmp = (name, buf) => { const p = path.join(tmp, name); fs.writeFileSync(p, buf); return p; };

const blank = inspectPng(writeTmp("blank.png", fakePng(1761, 864, 10824)));
checkTrue("the real blank before.png (1761x864, 10824 B) reads as blank", blank.ok && blank.blank === true, JSON.stringify(blank));
check("...and reports its density", blank.density, 0.00711);

const real = inspectPng(writeTmp("real.png", fakePng(1761, 864, 1800764)));
checkTrue("the real after.png (1761x864, 1800764 B) does not", real.ok && real.blank === false, JSON.stringify(real));

// The cheapest genuine frame in the gallery, 0.89478 B/px — nowhere near the floor.
const cheapest = inspectPng(writeTmp("cheapest.png", fakePng(1761, 864, 1361404)));
checkTrue("the lowest-density real gallery frame does not", cheapest.blank === false, JSON.stringify(cheapest));
checkTrue("the floor sits well clear of both", BLANK_DENSITY > blank.density * 5 && BLANK_DENSITY < cheapest.density / 5, `floor ${BLANK_DENSITY} vs ${blank.density} / ${cheapest.density}`);

// A frame we cannot measure is not a frame we condemn.
const junk = inspectPng(writeTmp("junk.png", Buffer.alloc(64)));
checkTrue("a non-PNG is unmeasurable, not blank", junk.ok === false && junk.blank === false, JSON.stringify(junk));
const missing = inspectPng(path.join(tmp, "nope.png"));
checkTrue("a missing file is unmeasurable, not blank", missing.ok === false && missing.blank === false, JSON.stringify(missing));
fs.rmSync(tmp, { recursive: true, force: true });

console.log("");
console.log(failures ? `${failures} FAILED` : "all checks passed");
process.exit(failures ? 1 : 0);
