// Parse the `studioshot` command args into { target, preset, frames, place }.
//
// Accepted forms (agents send a string, the panel sends an object):
//   ""                                  → selection, hero
//   "Workspace.Drop material turntable 12"   (positional: trailing preset/frames, rest = target)
//   'target="Workspace.ต้นไม้" preset=top place=โรงแรม'
//   "Workspace.Baseplate hero dry=1"     (mixed: positional target/preset + key=value)
//   { target: "selection", preset: "turntable", frames: 16 }
//   "resume=mu15gioybqky"               (continue a stalled/partial turntable job)
//   "resume=mu15gioybqky start=5"       (re-shoot from frame 5 on, instead of the first gap)
//   "Workspace.Tree by=meguro-rin"      (who is firing this — see callerOf in lib/job.js)
// Mixed positional + key=value is allowed in one command; on a field given both ways,
// key=value wins and a warning is added (unless the two agree).
"use strict";

const PRESETS = ["hero", "front", "top", "turntable"];
const ALIASES = { "3/4": "hero", hero34: "hero", topdown: "top", "top-down": "top", turn: "turntable", spin: "turntable" };
const SELECTION = new Set(["", "selection", "sel", "@selection", "selected"]);
const FRAMES = { min: 8, max: 16, default: 12 };

const normPreset = (p) => {
  const k = String(p).trim().toLowerCase();
  return PRESETS.includes(k) ? k : ALIASES[k] || null;
};

// key=value(s) win, but positional tokens (target/preset/frames) elsewhere in the same
// string are still read — e.g. "Workspace.Baseplate hero dry=1" keeps its target and preset.
function fromString(s) {
  const re = /(target|preset|frames|place|dry|resume|start|by|agent)=("([^"]*)"|'([^']*)'|\S+)/g;
  const kv = {};
  const spans = [];
  let m;
  while ((m = re.exec(s))) {
    kv[m[1]] = m[3] ?? m[4] ?? m[2];
    spans.push([m.index, m.index + m[0].length]);
  }

  // Positional tokens: the string with every key=value span blanked out.
  let rest = s;
  for (const [start, end] of spans.slice().reverse()) rest = rest.slice(0, start) + " " + rest.slice(end);
  const tok = rest.trim().split(/\s+/).filter(Boolean);
  const pos = {};
  if (tok.length && /^\d+$/.test(tok[tok.length - 1])) pos.frames = tok.pop();
  if (tok.length && normPreset(tok[tok.length - 1])) pos.preset = tok.pop();
  if (tok.length) pos.target = tok.join(" ");

  const eq = { preset: (a, b) => normPreset(a) === normPreset(b), frames: (a, b) => Number(a) === Number(b) };
  const warnings = [];
  for (const k of Object.keys(pos)) {
    if (!(k in kv)) continue;
    if (!(eq[k] || ((a, b) => String(a).trim() === String(b).trim()))(pos[k], kv[k]))
      warnings.push(`${k}=${JSON.stringify(kv[k])} (key=value) overrides positional "${pos[k]}"`);
  }
  return { ...pos, ...kv, warnings };
}

function parseArgs(args) {
  const raw = args && typeof args === "object" ? { ...args } : fromString(String(args ?? ""));
  const warnings = Array.isArray(raw.warnings) ? raw.warnings.slice() : [];

  const preset = raw.preset == null || raw.preset === "" ? "hero" : normPreset(raw.preset);
  if (!preset) return { ok: false, msg: `unknown preset "${raw.preset}" — use ${PRESETS.join("/")}` };

  let frames = null;
  if (preset === "turntable") {
    frames = raw.frames == null || raw.frames === "" ? FRAMES.default : Number(raw.frames);
    if (!Number.isInteger(frames) || frames < FRAMES.min || frames > FRAMES.max)
      return { ok: false, msg: `frames must be an integer ${FRAMES.min}–${FRAMES.max} (got "${raw.frames}")` };
  } else if (raw.frames != null && raw.frames !== "") {
    warnings.push(`frames ignored: only the turntable preset uses frames`);
  }

  const t = String(raw.target ?? "").trim();
  const target = SELECTION.has(t.toLowerCase()) ? { kind: "selection" } : { kind: "instance", path: t };
  const place = raw.place != null && String(raw.place).trim() ? String(raw.place).trim() : null;
  const dry = raw.dry === true || /^(1|true|yes)$/i.test(String(raw.dry ?? ""));

  const resume = raw.resume != null && String(raw.resume).trim() ? String(raw.resume).trim() : null;
  let start = null;
  if (raw.start != null && raw.start !== "") {
    start = Number(raw.start);
    if (!Number.isInteger(start) || start < 1) return { ok: false, msg: `start must be a positive integer (got "${raw.start}")` };
    if (!resume) return { ok: false, msg: "start requires resume=<jobId>" };
  }

  // Who says they are firing this command. `agent=` is accepted as a synonym of `by=`;
  // whether the name is real is decided by callerOf (lib/job.js), not here.
  const claimed = raw.by != null && String(raw.by).trim() ? raw.by : raw.agent;
  const by = claimed != null && String(claimed).trim() ? String(claimed).trim() : null;

  return { ok: true, target, preset, frames, place, dry, resume, start, by, warnings };
}

module.exports = { parseArgs, PRESETS, FRAMES };
