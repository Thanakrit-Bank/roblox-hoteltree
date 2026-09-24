// 🪝 Hook Integrity Watchdog — server side (M1: check + shout. M2: see the file on disk,
// look again on a timer, keep a backup — and still never write on its own).
//
// The office's PreToolUse hooks in workspace/.claude/settings.json are two safety
// rails: daemon/perm.js (the permission gate) and the studio-lease pretooluse hook
// (stops two turns driving one Studio). Anything that rewrites that file on boot —
// daemon/wire-hooks-runtime.js does — can drop a rail, reorder them, or change a
// matcher, and today NOTHING says a word. The next agent just works, unguarded.
//
// So: on every daemon boot and every /plugins/reload the plugin factory runs, reads
// that file, compares it with a manifest of the hooks that must be there, and posts
// one line to the office feed (plus a plugin.event broadcast and a daemon log line).
// M1 only looks and shouts — it NEVER writes settings.json.
//
// M2 adds the three things M1 could not see or survive:
//   1. a rail can be listed and still not run — settings.json points at a .js that is
//      not on disk. The check now asks the disk (reason "hook-file-missing").
//   2. a rewrite between two boots used to go unseen until the next reload, so the
//      check repeats on a timer (plugin.json / data/config.json, default 10 min) and
//      speaks on the feed ONLY when the verdict flips ok→fail or fail→ok.
//   3. every check that comes back ok stores the file in data/backup/, and `restore`
//      can put it back — but only when the caller passes confirm=yes. NOTHING in this
//      file restores by itself; the timer and the boot check can only look and say.
//
// M3 adds the event the hook hangs off. Until now the watchdog only ever read
// settings.hooks.PreToolUse, so when the update of 2026-09-24 rewrote settings.json and
// dropped the Run Clock PostToolUse hook, the check still said "hooks ok (2/2)" — it was
// looking at the wrong half of the file. Every manifest entry now carries `event`
// ("PreToolUse", the default, or "PostToolUse"); readGroups reads settings.hooks[event];
// present/total counts every event at once (3/3 today). Order is checked WITHIN an event
// only: a PostToolUse group's index says nothing about a PreToolUse group's index, and
// comparing the two would have the watchdog crying "reordered" at a healthy office.
//
// Commands (POST /plugin/hook-integrity-watchdog/cmd {cmd, args}):
//   check                                            run the comparison now → JSON
//   manifest                                         list the required hooks
//   manifest add <label> matcher=<regex|-> endsWith=<path> [event=<PreToolUse|PostToolUse>]
//   manifest remove <label>
//   status                                           last result, without re-checking
//   restore                                          dry run: what a restore would do
//   restore confirm=yes [by=<agent>]                 write the backup over settings.json
//
// Matching is deliberately loose on the path and strict on the matcher: an install
// path differs per machine, so an entry matches when a hook command ENDS WITH the
// manifest path (separators and case normalised); the matcher must then be exactly
// what the manifest says (`-` = the group must carry no matcher at all).
"use strict";

const fs = require("fs");
const path = require("path");
const crypto = require("crypto");

const PLUGIN_ID = "hook-integrity-watchdog";
const HISTORY_MAX = 60;
const SETTINGS_REL = path.join(".claude", "settings.json");
const SETTINGS_LABEL = "workspace/.claude/settings.json";   // what the feed lines say

// The repeat check (M2 §2). Humans set minutes; checkIntervalMs exists so the proof can
// drive three ticks in a second without sleeping for half an hour.
const DEFAULT_INTERVAL_MIN = 10;
const MIN_INTERVAL_MS = 250;
const MAX_INTERVAL_MS = 24 * 60 * 60 * 1000;
// /plugins/reload re-runs this factory with a fresh require cache, so a module-level
// handle would not survive to be cleared — the timer hangs off globalThis instead, the
// way studio-lease's sweeper does.
const TIMER_KEY = "__hookIntegrityWatchdogTimer";

// The events a manifest entry may hang off. Anything else in a manifest file falls back
// to the default — a typo must not quietly exclude a rail from the check.
const EVENTS = ["PreToolUse", "PostToolUse"];
const DEFAULT_EVENT = "PreToolUse";
const normEvent = (e) => EVENTS.find((x) => x.toLowerCase() === String(e == null ? "" : e).trim().toLowerCase()) || DEFAULT_EVENT;

// The three rails as they stand on 2026-09-24. `manifest add/remove` edits this list
// afterwards; the file is only created when it is missing (see loadManifest for how a
// version 1 file on disk is migrated instead of replaced).
const MANIFEST_VERSION = 2;
const RUN_CLOCK_POST = "plugins\\run-clock\\hook\\posttooluse.js";
const DEFAULT_MANIFEST = {
  version: MANIFEST_VERSION,
  entries: [
    {
      label: "perm.js",
      event: "PreToolUse",
      matcher: null,
      endsWith: "daemon\\perm.js",
    },
    {
      label: "studio-lease pretooluse",
      event: "PreToolUse",
      matcher: "mcp__Roblox_Studio__.*",
      endsWith: "plugins\\studio-lease\\hook\\pretooluse.js",
    },
    {
      label: "run-clock posttooluse",
      event: "PostToolUse",
      matcher: null,
      endsWith: RUN_CLOCK_POST,
    },
  ],
};

// ---- pure comparison core (no ctx, no fs) --------------------------------------
// Kept free of the office so tests can drive it directly and so the anchors below
// stay small enough for tests/check-proof.js to patch old bugs back in.

// The office's settings.json stores the command DOUBLE-escaped — the file holds
// `daemon\\\\perm.js`, so JSON.parse hands back `daemon\\perm.js` (two real backslashes).
// Collapsing runs of separators is therefore not cosmetic: without it the live file
// normalises to `daemon//perm.js`, matches nothing, and the watchdog screams 0/2 on a
// perfectly healthy office. tests/check-proof.js case 1 uses the real escaping.
// ANCHOR:norm-begin
const normPath = (s) => String(s == null ? "" : s)
  .replace(/\\/g, "/").replace(/\/+/g, "/").replace(/"/g, "").trim().toLowerCase();
// ANCHOR:norm-end

// ANCHOR:match-begin
function commandMatches(command, endsWith) {
  const c = normPath(command);
  const want = normPath(endsWith);
  return want.length > 0 && c.endsWith(want);
}
// ANCHOR:match-end

// ---- M2 §1: does the file the hook points at actually exist? ----------------------

// normPath is for COMPARING; this one is for ASKING THE DISK and for SHOWING A HUMAN,
// so it keeps the case and only fixes the separators. The office writes the command
// double-escaped, so the token JSON.parse hands back is `C:\\Users\\…\\daemon\\perm.js`
// with two real backslashes. Win32 happens to forgive that when opening a file — but
// this string is also what goes into the feed line, state.json and the panel, and
// `C:\\Users\\…` is not a path anyone can paste into a shell; on a non-Windows host it
// would not resolve at all. Runs of separators are collapsed (a leading `//` is kept so
// a UNC path survives) and forward slashes are fine for fs on Windows.
// ANCHOR:fspath-begin
function toFsPath(token) {
  return String(token == null ? "" : token)
    .trim().replace(/^["']|["']$/g, "")
    .replace(/\\/g, "/").replace(/(?!^)\/+/g, "/");
}
// ANCHOR:fspath-end

// Only an ABSOLUTE path can be checked honestly. `node hooks/perm.js` resolves against
// the daemon's working directory, which this plugin does not get to know — and a bare
// unquoted path with spaces splits into fragments, so `C:\Program Files\…\perm.js`
// yields the token `Files\…\perm.js`, which ends with the manifest path, does not exist
// anywhere, and would have the watchdog shouting about a hook that is perfectly fine.
const isAbsolutePath = (p) => /^[a-z]:[\\/]/i.test(p) || /^[\\/]/.test(p);

// `node "C:\\…\\perm.js" --flag` — the path is one argument inside a command line, and
// on a machine whose install path has spaces it is only findable because it is quoted.
// Quoted runs are pulled out first, then the bare words; the winner is whichever token
// the manifest entry matched on, so this can never disagree with commandMatches.
// ANCHOR:extract-begin
function commandTokens(command) {
  const s = String(command == null ? "" : command);
  const quoted = (s.match(/"[^"]*"|'[^']*'/g) || []).map((t) => t.slice(1, -1));
  const bare = s.replace(/"[^"]*"|'[^']*'/g, " ").split(/\s+/).filter(Boolean);
  return [...quoted, ...bare];
}

// null = the command matched the manifest but no single ABSOLUTE token did — an unquoted
// path with spaces, or a relative command. Callers must NOT read that as "the file is
// gone": a path we cannot resolve is a path we have no business shouting about.
function fileForCommand(command, endsWith) {
  const hit = commandTokens(command)
    .map(toFsPath)
    .find((t) => isAbsolutePath(t) && commandMatches(t, endsWith));
  return hit || null;
}
// ANCHOR:extract-end

// settings.json → the groups of ONE event, in file order, as plain data. The index is
// the position within that event's array and is only ever meaningful next to another
// index from the same event.
function readGroups(settings, event = DEFAULT_EVENT) {
  const ev = normEvent(event);
  const arr = settings && settings.hooks && settings.hooks[ev];
  if (!Array.isArray(arr)) return [];
  return arr.map((g, index) => ({
    index,
    event: ev,
    matcher: g && typeof g.matcher === "string" && g.matcher.length ? g.matcher : null,
    commands: Array.isArray(g && g.hooks)
      ? g.hooks.map((h) => String((h && h.command) || "")).filter(Boolean)
      : [],
  }));
}

// Every event at once: { PreToolUse: [...], PostToolUse: [...] }.
function readAllGroups(settings) {
  const out = {};
  for (const ev of EVENTS) out[ev] = readGroups(settings, ev);
  return out;
}

// evaluate() takes the map above. A bare array still means "the PreToolUse groups", so
// anything written against M1/M2 keeps working.
function asGroupMap(groups) {
  if (Array.isArray(groups)) return { [DEFAULT_EVENT]: groups };
  const out = {};
  for (const ev of EVENTS) out[ev] = Array.isArray(groups && groups[ev]) ? groups[ev] : [];
  return out;
}

const shownMatcher = (m) => (m == null || m === "" ? "-" : String(m));

// entries (manifest order) vs groups (file order) → what is wrong, if anything.
// `exists` is injected (not required directly) so this half stays free of fs: the proof
// drives it with a fake disk, and the plugin passes fs.existsSync.
function evaluate(entries, groups, exists = () => true) {
  const byEvent = asGroupMap(groups);
  const found = entries.map((e) => {
    const event = normEvent(e.event);
    return {
      label: e.label,
      event,
      entry: e,
      group: (byEvent[event] || []).find((g) => g.commands.some((c) => commandMatches(c, e.endsWith))) || null,
    };
  });
  const present = found.filter((f) => f.group);
  const missing = found.filter((f) => !f.group).map((f) => f.label);

  // ANCHOR:order-begin
  // The rails run in manifest order: perm.js decides "is this allowed at all" before
  // the lease hook decides "is the Studio yours". Found positions must climb.
  //
  // M3: within ONE event. The indices come from two different arrays in settings.json,
  // so perm.js sitting at PreToolUse[2] while run-clock sits at PostToolUse[0] is not a
  // swap — it is two lists that happen to be numbered from zero each. Comparing across
  // events would make the healthy office of 2026-09-24 report "ลำดับสลับ" forever.
  let reordered = null;
  for (const ev of EVENTS) {
    const inEvent = present.filter((f) => f.event === ev);
    for (let i = 1; i < inEvent.length; i++) {
      if (inEvent[i].group.index < inEvent[i - 1].group.index) {
        reordered = { event: ev, first: inEvent[i].label, shouldBeFirst: inEvent[i - 1].label };
        break;
      }
    }
    if (reordered) break;
  }
  // ANCHOR:order-end

  // ANCHOR:matcher-begin
  // A rail that is present but scoped wrong is a rail that does not fire. The manifest
  // already carries the matcher, so this costs nothing to check.
  const mismatch = [];
  for (const f of present) {
    const expected = shownMatcher(f.entry.matcher);
    const actual = shownMatcher(f.group.matcher);
    if (expected !== actual) mismatch.push({ label: f.label, event: f.event, expected, actual });
  }
  // ANCHOR:matcher-end

  // ANCHOR:files-begin
  // M2 §1. A rail that is listed, in order and correctly scoped still does not run if the
  // .js it points at is not there — an uninstalled plugin, a renamed file, a deploy that
  // stopped half way. Claude Code fails that hook at spawn time and the turn goes on
  // unguarded, which is the exact hole M1 was built to see. So: ask the disk.
  const files = [];
  for (const f of present) {
    const file = f.group.commands.map((c) => fileForCommand(c, f.entry.endsWith)).find(Boolean) || null;
    files.push({ label: f.label, event: f.event, file, exists: file ? !!exists(file) : null });
  }
  // exists === null means "could not parse a path out of the command" — reported, never
  // counted as damage.
  const missingFiles = files.filter((x) => x.exists === false).map((x) => ({ label: x.label, event: x.event, file: x.file }));
  // ANCHOR:files-end

  return { found, present: present.length, missing, reordered, mismatch, files, missingFiles };
}

// One feed line per check — the most serious problem wins. Copy reviewed by Kaede Rin
// 2026-09-20 (the card's five approved lines); do not reword without her.
function feedLine(r) {
  if (r.reason === "file-missing" || r.reason === "parse-error" || r.reason === "unreadable")
    return `[HIW] settings.json เสียหาย: อ่าน ${SETTINGS_LABEL} ไม่ได้ (${r.why}) — หยุด deploy แล้วคืนไฟล์จาก backup ก่อน`;
  if (r.reason === "missing")
    return `[HIW] hook หาย: ${r.missing.join(", ")} ไม่อยู่ใน ${SETTINGS_LABEL} (มี ${r.present}/${r.total}) — อย่า deploy หรือใช้ Studio จนกว่าจะคืน entry นี้`;
  // M2 §1 — the entry is there, the file it runs is not. Worded so nobody reads it as
  // "settings.json is fine": the hook is listed and still dead.
  if (r.reason === "hook-file-missing") {
    const f = r.missingFiles[0];
    return `[HIW] ไฟล์ hook หาย: ${f.label} ใน ${SETTINGS_LABEL} ชี้ไป ${f.file} แต่ไม่มีไฟล์นั้นบนดิสก์ — hook นี้ error ทุกครั้งที่ถูกเรียก อย่า deploy หรือใช้ Studio จนกว่าจะคืนไฟล์`;
  }
  if (r.reason === "reordered")
    return `[HIW] ลำดับสลับ: ${r.reordered.first} อยู่ก่อน ${r.reordered.shouldBeFirst} ใน ${SETTINGS_LABEL} (มี ${r.present}/${r.total}) — คืนลำดับ ${r.reordered.shouldBeFirst} ก่อน แล้ว reload`;
  if (r.reason === "mismatch") {
    const m = r.mismatch[0];
    return `[HIW] matcher ไม่ตรง: ${m.label} ใน ${SETTINGS_LABEL} คาด ${m.expected} แต่พบ ${m.actual} — คืนค่าจาก backup แล้ว reload`;
  }
  return `[HIW] hooks ok (${r.present}/${r.total}) — ${r.labels.join(", ")} อยู่ครบใน .claude/settings.json`;
}

module.exports = (ctx) => {
  const dataDir = ctx.dataDir;
  const manifestFile = path.join(dataDir, "manifest.json");
  const stateFile = path.join(dataDir, "state.json");
  const configFile = path.join(dataDir, "config.json");
  const backupDir = path.join(dataDir, "backup");
  const backupFile = path.join(backupDir, "settings.ok.json");     // the last file that passed
  const backupMetaFile = path.join(backupDir, "backup.json");
  const rejectedDir = path.join(backupDir, "rejected");            // what a restore overwrote
  const settingsPath = path.join(String(ctx.workspace || ""), SETTINGS_REL);

  try { fs.mkdirSync(dataDir, { recursive: true }); } catch { /* the office makes it too */ }
  try { fs.mkdirSync(backupDir, { recursive: true }); } catch { /* checked again on write */ }

  // ---- storage ---------------------------------------------------------------
  function writeAtomic(file, obj) {
    const tmp = `${file}.${process.pid}.tmp`;
    fs.writeFileSync(tmp, JSON.stringify(obj, null, 2), "utf8");
    fs.renameSync(tmp, file);          // atomic on the same volume
  }

  function normEntry(e) {
    return {
      label: String((e && e.label) || "").trim(),
      // M3. A version 1 entry has no event at all; PreToolUse is what it always meant.
      event: normEvent(e && e.event),
      matcher: e && e.matcher != null && e.matcher !== "" && e.matcher !== "-" ? String(e.matcher) : null,
      endsWith: String((e && e.endsWith) || "").trim(),
    };
  }

  const sameTarget = (a, b) => normPath(a) === normPath(b);

  // A manifest that is missing or unreadable is re-seeded with the default, so a fresh
  // install protects the three rails without anyone configuring anything.
  //
  // A manifest that IS there is migrated, never replaced: the CEO or an agent may have
  // added entries of their own with `manifest add`, and a deploy that silently threw
  // those away would be the same class of bug this plugin exists to catch. v1 → v2 is
  // exactly two moves — stamp every event-less entry PreToolUse (normEntry already does),
  // and append the run-clock PostToolUse rail if nothing in the file points at it.
  function loadManifest() {
    try {
      const m = JSON.parse(fs.readFileSync(manifestFile, "utf8"));
      if (!m || !Array.isArray(m.entries)) throw new Error("bad manifest");
      const entries = m.entries.map(normEntry).filter((e) => e.label && e.endsWith);
      if (!entries.length) throw new Error("empty manifest");

      const version = Number(m.version) || 1;
      // Only a file older than the current version is migrated. Once it says v2 the list
      // is the owner's: `manifest remove run-clock posttooluse` has to stay removed, and
      // re-adding the rail on every load would make that command impossible to obey.
      if (version >= MANIFEST_VERSION) return { version, entries };

      const post = DEFAULT_MANIFEST.entries.find((e) => sameTarget(e.endsWith, RUN_CLOCK_POST));
      const hasPost = entries.some((e) => sameTarget(e.endsWith, RUN_CLOCK_POST));
      if (!hasPost) entries.push(normEntry(post));
      const migrated = { version: MANIFEST_VERSION, entries };
      try {
        writeAtomic(manifestFile, migrated);
        log(`manifest migrated v${version} → v${MANIFEST_VERSION} (${entries.length} entries${hasPost ? "" : `, added "${post.label}"`})`);
      } catch (e) { log(`cannot migrate manifest: ${e.message}`); }
      return migrated;
    } catch {
      const seeded = { version: MANIFEST_VERSION, entries: DEFAULT_MANIFEST.entries.map(normEntry) };
      try { writeAtomic(manifestFile, seeded); } catch (e) { log(`cannot seed manifest: ${e.message}`); }
      return seeded;
    }
  }

  function saveManifest(m) {
    writeAtomic(manifestFile, { version: MANIFEST_VERSION, entries: m.entries.map(normEntry) });
  }

  function loadState() {
    try {
      const s = JSON.parse(fs.readFileSync(stateFile, "utf8"));
      if (!s || typeof s !== "object") throw new Error("bad state");
      s.history = Array.isArray(s.history) ? s.history : [];
      return s;
    } catch {
      return { version: 1, last: null, history: [] };
    }
  }

  function saveState(s) {
    s.history = s.history.slice(-HISTORY_MAX);
    try { writeAtomic(stateFile, s); } catch (e) { log(`cannot write state: ${e.message}`); }
  }

  // ---- M2 §2: how often to look again ------------------------------------------
  // data/config.json beats plugin.json, because the manifest is overwritten by the next
  // deploy and the data folder is not. Junk falls back to the default — a typo in a
  // config must never quietly switch the watchdog off.
  function readConfig() {
    const man = (ctx.manifest && typeof ctx.manifest === "object") ? ctx.manifest : {};
    const fromManifest = { ...(man.config && typeof man.config === "object" ? man.config : {}) };
    if (man.checkIntervalMin != null && fromManifest.checkIntervalMin == null) fromManifest.checkIntervalMin = man.checkIntervalMin;
    let fromFile = {};
    try {
      const f = JSON.parse(fs.readFileSync(configFile, "utf8"));
      if (f && typeof f === "object") fromFile = f;
    } catch { /* no config file is the normal case */ }
    const merged = { ...fromManifest, ...fromFile };
    return {
      ...merged,
      source: fromFile.checkIntervalMs != null || fromFile.checkIntervalMin != null ? "data/config.json"
        : (fromManifest.checkIntervalMs != null || fromManifest.checkIntervalMin != null) ? "plugin.json"
        : "default",
    };
  }

  function intervalMs(cfg) {
    const raw = cfg.checkIntervalMs != null ? Number(cfg.checkIntervalMs)
      : cfg.checkIntervalMin != null ? Number(cfg.checkIntervalMin) * 60000
      : DEFAULT_INTERVAL_MIN * 60000;
    if (!Number.isFinite(raw)) return DEFAULT_INTERVAL_MIN * 60000;   // garbage → the default
    if (raw <= 0) return 0;                                           // 0 or negative → off, on purpose
    return Math.min(MAX_INTERVAL_MS, Math.max(MIN_INTERVAL_MS, raw));
  }

  // ---- M2 §3: the backup of the last file that passed ----------------------------
  const sha = (text) => crypto.createHash("sha256").update(text, "utf8").digest("hex");

  function readBackup() {
    try {
      const text = fs.readFileSync(backupFile, "utf8");
      let meta = {};
      try { meta = JSON.parse(fs.readFileSync(backupMetaFile, "utf8")) || {}; } catch { /* meta is a nicety */ }
      return { exists: true, text, file: backupFile, bytes: Buffer.byteLength(text, "utf8"), sha256: sha(text), ...meta };
    } catch {
      return { exists: false, file: backupFile };
    }
  }

  // Called only from a check whose verdict is ok — that is the whole contract: the thing
  // on disk here is a settings.json this plugin has seen pass, never a hopeful copy.
  function saveBackup(rawText, r) {
    try {
      fs.mkdirSync(backupDir, { recursive: true });
      const digest = sha(rawText);
      const prev = readBackup();
      const meta = {
        at: r.at, sha256: digest, bytes: Buffer.byteLength(rawText, "utf8"),
        source: settingsPath, present: r.present, total: r.total, labels: r.labels,
      };
      if (prev.exists && prev.sha256 === digest) {
        // Unchanged file: keep the bytes, just note that it passed again. An unchanged
        // office would otherwise rewrite this file 144 times a day for nothing.
        writeAtomic(backupMetaFile, { ...prev, ...meta, at: prev.at || r.at, lastVerifiedAt: r.at });
        return { saved: false, unchanged: true, sha256: digest, at: prev.at || r.at, file: backupFile };
      }
      const tmp = `${backupFile}.${process.pid}.tmp`;
      fs.writeFileSync(tmp, rawText, "utf8");
      fs.renameSync(tmp, backupFile);
      writeAtomic(backupMetaFile, { ...meta, lastVerifiedAt: r.at });
      log(`backup updated (${meta.bytes} bytes, sha ${digest.slice(0, 12)})`);
      return { saved: true, unchanged: false, sha256: digest, at: r.at, file: backupFile };
    } catch (e) {
      log(`cannot write backup: ${e && e.message}`);
      return { saved: false, error: String((e && e.message) || e), file: backupFile };
    }
  }

  // ---- office plumbing (never let a missing panel break a check) ---------------
  const log = (msg) => { try { ctx.log(`[${PLUGIN_ID}] ${msg}`); } catch { /* no log, no problem */ } };
  const emit = (extra) => { try { ctx.broadcast({ type: "plugin.event", plugin: PLUGIN_ID, ...extra }); } catch { /* nobody listening */ } };
  const feed = (line) => { try { ctx.feed(line, "main"); } catch { /* the check still stands */ } };

  // ---- the check --------------------------------------------------------------
  function readSettings() {
    let raw;
    try {
      raw = fs.readFileSync(settingsPath, "utf8");
    } catch (e) {
      return e && e.code === "ENOENT"
        ? { ok: false, reason: "file-missing", why: "ไม่พบไฟล์" }
        : { ok: false, reason: "unreadable", why: String((e && e.message) || e) };
    }
    try {
      return { ok: true, data: JSON.parse(raw), raw };
    } catch (e) {
      return { ok: false, reason: "parse-error", why: `JSON ${String((e && e.message) || e).split("\n")[0]}` };
    }
  }

  function check() {
    const manifest = loadManifest();
    const entries = manifest.entries;
    const labels = entries.map((e) => e.label);
    const base = {
      at: Date.now(),
      settingsPath,
      total: entries.length,
      labels,
      expected: entries.map((e) => ({ label: e.label, event: normEvent(e.event), matcher: shownMatcher(e.matcher), endsWith: e.endsWith })),
    };

    const read = readSettings();
    if (!read.ok) {
      const r = {
        ...base, ok: false, level: "alert", reason: read.reason, why: read.why,
        present: 0, missing: labels, reordered: null, mismatch: [],
        files: [], missingFiles: [], actual: [],
      };
      r.feed = feedLine(r);
      return r;
    }

    const groups = readAllGroups(read.data);
    const v = evaluate(entries, groups, (p) => { try { return fs.existsSync(p); } catch { return false; } });
    // Order of severity: a rail that is not listed at all, then one that is listed but
    // has no file to run, then order, then scope. M1's four reasons keep their meaning
    // and their wording — hook-file-missing is a new fifth, not a rename of file-missing
    // (which stays what it always was: settings.json itself is not there).
    const reason = v.missing.length ? "missing"
      : v.missingFiles.length ? "hook-file-missing"
      : v.reordered ? "reordered"
      : v.mismatch.length ? "mismatch"
      : "ok";
    const r = {
      ...base,
      ok: reason === "ok",
      level: reason === "ok" ? "ok" : "alert",
      reason,
      why: "",
      present: v.present,
      missing: v.missing,
      reordered: v.reordered,
      mismatch: v.mismatch,
      files: v.files,
      missingFiles: v.missingFiles,
      // Every event's groups, flattened but each carrying the event it came from — the
      // panel and the reports have to be able to tell PreToolUse[0] from PostToolUse[0].
      actual: EVENTS.flatMap((ev) => (groups[ev] || []).map((g) =>
        ({ event: ev, index: g.index, matcher: shownMatcher(g.matcher), commands: g.commands }))),
    };
    r.feed = feedLine(r);
    // M2 §3 — the ONLY place a backup is taken, and only from a file that just passed.
    if (r.ok) r.backup = saveBackup(read.raw, r);
    return r;
  }

  // Record + tell the office. `origin` is "boot" (the factory), "command", "interval"
  // (M2 §2) or "restore" (M2 §3). `last` is always written — even a silent interval tick
  // must leave a fresh timestamp behind, or `status` would look stale — while history,
  // log and broadcast are what the quiet ticks skip.
  function record(r, origin, { postFeed, pushHistory, announce } = {}) {
    const s = loadState();
    s.last = { ...r, origin };
    if (pushHistory !== false)
      s.history.push({ at: r.at, origin, ok: r.ok, reason: r.reason, present: r.present, total: r.total, feed: r.feed });
    saveState(s);

    if (announce !== false) {
      log(`${origin}: ${r.reason} (${r.present}/${r.total}) — ${r.feed}`);
      emit({ level: r.ok ? "info" : "alert", origin, result: r });
    }
    if (postFeed !== false) feed(r.feed);
    return r;
  }

  // ---- M2 §2: the repeat check --------------------------------------------------
  let lastTickAt = null;

  // ANCHOR:changed-begin
  // A rewrite that lands BETWEEN two boots used to sit there unseen until the next
  // reload; this is what finds it. But it runs 144 times a day, so it may only speak
  // when the verdict FLIPS (ok→fail or fail→ok) — a line every ten minutes is wallpaper,
  // and the one time it matters nobody would see it. A changed failure reason (missing →
  // parse-error) stays quiet too: the office was already told something is wrong.
  function intervalTick() {
    const prev = loadState().last;
    const r = check();
    const changed = !prev || prev.ok !== r.ok;
    lastTickAt = r.at;
    record(r, "interval", { postFeed: changed, pushHistory: changed, announce: changed });
    return { result: r, changed };
  }
  // ANCHOR:changed-end

  // ---- manifest editing --------------------------------------------------------
  // `manifest add my hook matcher=- endsWith=daemon\x.js` — key=value pairs are pulled
  // out first, whatever is left is the label (labels have spaces in them).
  function splitLabelAndKeys(rest) {
    const kv = {};
    const label = String(rest || "")
      .replace(/(\w+)\s*=\s*("[^"]*"|'[^']*'|\S+)/g, (_m, k, v) => {
        kv[k] = v.replace(/^["']|["']$/g, "");
        return " ";
      })
      .trim();
    return { label, ...kv };
  }

  function manifestCmd(argStr) {
    const s = String(argStr || "").trim();
    const m = loadManifest();
    const list = () => ({
      ok: true, count: m.entries.length, version: m.version,
      entries: m.entries.map((e) => ({ label: e.label, event: normEvent(e.event), matcher: shownMatcher(e.matcher), endsWith: e.endsWith })),
      file: manifestFile,
    });
    if (!s || /^list\b/i.test(s)) return list();

    const verb = s.split(/\s+/)[0].toLowerCase();
    const rest = s.slice(verb.length).trim();

    if (verb === "add") {
      const { label, matcher, endsWith, event } = splitLabelAndKeys(rest);
      if (!label) return { ok: false, msg: "manifest add <label> matcher=<regex|-> endsWith=<path> [event=<PreToolUse|PostToolUse>]  — label missing" };
      if (!endsWith) return { ok: false, msg: `manifest add ${label} … — endsWith=<path> is required` };
      // An event nobody recognises is refused rather than quietly filed under PreToolUse:
      // `event=PostToolse` would otherwise create an entry that watches the wrong half of
      // settings.json and reports ok while the real hook is gone. Leaving event out is
      // still fine — that is the documented default.
      if (event != null && String(event).trim() !== "" && !EVENTS.some((x) => x.toLowerCase() === String(event).trim().toLowerCase()))
        return { ok: false, msg: `manifest add ${label} … — event=${event} ไม่รู้จัก (ใช้ ${EVENTS.join(" | ")})` };
      const entry = normEntry({ label, event, matcher, endsWith });
      const at = m.entries.findIndex((e) => e.label.toLowerCase() === label.toLowerCase());
      if (at >= 0) m.entries[at] = entry; else m.entries.push(entry);
      saveManifest(m);
      emit({ level: "info", origin: "manifest", action: at >= 0 ? "update" : "add", label, event: entry.event });
      return { ok: true, action: at >= 0 ? "updated" : "added", entry: { ...entry, matcher: shownMatcher(entry.matcher) }, ...list() };
    }

    if (verb === "remove" || verb === "rm") {
      const label = splitLabelAndKeys(rest).label;
      const at = m.entries.findIndex((e) => e.label.toLowerCase() === label.toLowerCase());
      if (at < 0) return { ok: false, msg: `no manifest entry called "${label}" (have: ${m.entries.map((e) => e.label).join(", ")})` };
      m.entries.splice(at, 1);
      saveManifest(m);
      emit({ level: "info", origin: "manifest", action: "remove", label });
      return { ok: true, action: "removed", label, ...list() };
    }

    return { ok: false, msg: `unknown: manifest ${verb} (list | add | remove)` };
  }

  // ---- M2 §3: restore, and only when told twice ---------------------------------
  // The whole point of M2 is that the watchdog still does not repair anything on its own.
  // Nothing calls this function except the `restore` command, and the command itself
  // refuses to write until the caller has said confirm=yes: an automatic rollback would
  // race whatever is legitimately editing settings.json (wire-hooks-runtime on boot, the
  // CEO in an editor) and could put a file back on top of a fix.
  // ANCHOR:confirm-begin
  function restoreCmd(argStr) {
    const kv = splitLabelAndKeys(String(argStr || ""));
    const confirmed = String(kv.confirm || "").toLowerCase() === "yes";
    const by = String(kv.by || "").trim() || null;
    const b = readBackup();
    const head = { ok: false, backup: { exists: b.exists, file: backupFile, at: b.at || null, sha256: b.sha256 || null, bytes: b.bytes || null }, settingsPath, by };

    if (!b.exists)
      return { ...head, msg: `ยังไม่มี backup ใน ${backupFile} — backup จะถูกเก็บครั้งแรกตอนที่ check ผ่าน (ok) หนึ่งครั้ง` };

    let current = null;
    try { current = fs.readFileSync(settingsPath, "utf8"); } catch { /* gone or unreadable — that is why we are here */ }
    const identical = current != null && current === b.text;

    if (!confirmed)
      return {
        ...head, dryRun: true, wouldWrite: !identical, identical,
        currentReadable: current != null,
        currentBytes: current == null ? null : Buffer.byteLength(current, "utf8"),
        msg: identical
          ? `${SETTINGS_LABEL} ตรงกับ backup อยู่แล้ว — ไม่ต้องคืน`
          : `จะเขียนทับ ${SETTINGS_LABEL} (${current == null ? "อ่านไม่ได้/ไม่มีไฟล์" : Buffer.byteLength(current, "utf8") + " bytes"}) ด้วย backup ${b.bytes} bytes จาก ${new Date(b.at || 0).toLocaleString()} — สั่งซ้ำด้วย confirm=yes ถ้าจะคืนจริง`,
      };

    if (identical) return { ...head, ok: true, restored: false, identical: true, msg: `${SETTINGS_LABEL} ตรงกับ backup อยู่แล้ว — ไม่ได้เขียนอะไร` };

    // Never throw the bad file away: it is the evidence of whatever broke it.
    let rejected = null;
    if (current != null) {
      try {
        fs.mkdirSync(rejectedDir, { recursive: true });
        rejected = path.join(rejectedDir, `settings.${new Date().toISOString().replace(/[:.]/g, "-")}.json`);
        fs.writeFileSync(rejected, current, "utf8");
      } catch (e) { rejected = null; log(`cannot keep the rejected file: ${e && e.message}`); }
    }

    try {
      const tmp = `${settingsPath}.${process.pid}.hiw.tmp`;
      fs.writeFileSync(tmp, b.text, "utf8");
      fs.renameSync(tmp, settingsPath);              // atomic: no reader ever sees half a file
    } catch (e) {
      return { ...head, msg: `เขียน ${SETTINGS_LABEL} ไม่ได้: ${String((e && e.message) || e)}`, rejectedCopy: rejected };
    }

    const r = check();
    r.feed = `[HIW] คืนไฟล์แล้ว: เขียน ${SETTINGS_LABEL} ทับด้วย backup ที่ผ่าน check เมื่อ ${new Date(b.at || 0).toLocaleString()}${by ? ` (สั่งโดย ${by})` : ""} — ตรวจซ้ำได้ ${r.reason} (${r.present}/${r.total})`;
    record(r, "restore");
    return {
      ...head, ok: true, restored: true, identical: false,
      bytes: b.bytes, sha256: b.sha256, rejectedCopy: rejected, check: r,
    };
  }
  // ANCHOR:confirm-end

  function statusCmd() {
    const s = loadState();
    const m = loadManifest();
    const cfg = readConfig();
    const every = intervalMs(cfg);
    const b = readBackup();
    return {
      ok: true,
      version: (ctx.manifest && ctx.manifest.version) || "?",
      settingsPath,
      manifestVersion: m.version,
      manifest: m.entries.map((e) => ({ label: e.label, event: normEvent(e.event), matcher: shownMatcher(e.matcher), endsWith: e.endsWith })),
      last: s.last || null,
      lastAgoSec: s.last ? Math.round((Date.now() - s.last.at) / 1000) : null,
      history: s.history.slice(-10).reverse(),
      interval: {
        enabled: every > 0, ms: every, min: every > 0 ? +(every / 60000).toFixed(3) : 0,
        source: cfg.source, lastTickAt, configFile,
      },
      backup: {
        exists: b.exists, file: backupFile, at: b.at || null, lastVerifiedAt: b.lastVerifiedAt || null,
        bytes: b.bytes || null, sha256: b.sha256 || null,
        note: "กู้อัตโนมัติไม่มีใน M2 — restore ต้องสั่งเองพร้อม confirm=yes",
      },
    };
  }

  // ---- boot check --------------------------------------------------------------
  // Runs on every factory call, i.e. every daemon boot and every /plugins/reload —
  // which is exactly when something could have rewritten settings.json. The result is
  // computed now (so `status` is truthful immediately) and announced on the next tick,
  // after the daemon has finished wiring the feed and the websocket.
  const bootResult = check();
  setTimeout(() => { try { record(bootResult, "boot"); } catch (e) { log(`boot announce failed: ${e && e.message}`); } }, 0);

  // ---- the timer ---------------------------------------------------------------
  // One timer for the whole process. /plugins/reload re-runs this factory with a fresh
  // require cache, so the previous handle has to be cleared from globalThis or every
  // reload would leave another checker ticking behind it (studio-lease learned this).
  // unref() so the watchdog can never be the reason the daemon refuses to exit.
  const startCfg = readConfig();
  const everyMs = intervalMs(startCfg);
  // ANCHOR:timer-begin
  if (globalThis[TIMER_KEY]) { try { clearInterval(globalThis[TIMER_KEY]); } catch { /* already gone */ } }
  globalThis[TIMER_KEY] = null;
  // ANCHOR:timer-end
  if (everyMs > 0) {
    const timer = setInterval(() => {
      try { intervalTick(); } catch (e) { log(`interval check failed: ${e && e.message}`); }
    }, everyMs);
    if (timer.unref) timer.unref();
    globalThis[TIMER_KEY] = timer;
    log(`repeat check every ${(everyMs / 60000).toFixed(3)} min (${startCfg.source}) — posts to the feed only when ok↔fail flips`);
  } else {
    log("repeat check is off (checkIntervalMin <= 0)");
  }

  return {
    onCommand(cmd, args, reply, payload) {
      const argStr = typeof args === "string" ? args
        : args && typeof args === "object" ? (args.args || "")
        : "";
      try {
        if (cmd === "check") {
          // An on-demand check only takes the feed when something is wrong — an agent
          // polling `check` must not spam the office with "hooks ok".
          const r = check();
          record(r, "command", { postFeed: !r.ok });
          return reply(r);
        }
        if (cmd === "manifest") return reply(manifestCmd(argStr || (payload && payload.manifest)));
        if (cmd === "status") return reply(statusCmd());
        // restore WRITES settings.json — the one command in this plugin that does. It
        // stays behind confirm=yes; with no confirm it only says what it would do.
        if (cmd === "restore") return reply(restoreCmd(argStr || (payload && payload.restore)));
        return reply({ ok: false, msg: `unknown command: ${cmd} (check | manifest | status | restore)` });
      } catch (e) {
        return reply({ ok: false, msg: String((e && e.message) || e) });
      }
    },

    routes: {
      // What the panel polls: last result + manifest + plugin version in one call.
      state(req, res) {
        const body = { ...statusCmd(), boot: bootResult };
        res.writeHead(200, { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" });
        res.end(JSON.stringify(body));
      },
    },
  };
};

// Exported for tests/check-proof.js — the pure half, drivable without a daemon.
module.exports._internals = {
  commandMatches, readGroups, readAllGroups, evaluate, feedLine, DEFAULT_MANIFEST,
  toFsPath, commandTokens, fileForCommand, TIMER_KEY, DEFAULT_INTERVAL_MIN,
  EVENTS, DEFAULT_EVENT, normEvent, MANIFEST_VERSION, RUN_CLOCK_POST,
};
