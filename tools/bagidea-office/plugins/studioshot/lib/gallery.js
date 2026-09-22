// Save paths for shots: <workspace>/gallery/<place>/<model>/NNN.png
//
// - Names are sanitized per folder segment but keep every letter (Thai, CJK, …):
//   only path separators, control chars and Windows-reserved chars are replaced.
// - Numbering continues after the highest existing NNN.png (gaps are not refilled),
//   and files are reserved with the "wx" flag so two shoots never overwrite each other.
"use strict";

const fs = require("fs");
const path = require("path");

const MAX_SEGMENT = 80; // graphemes, keeps full paths well under Windows MAX_PATH
const RESERVED = /^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\..*)?$/i;
const SHOT_RE = /^(\d+)\.png$/i;
const segmenter = new Intl.Segmenter(undefined, { granularity: "grapheme" });

// Cut by grapheme so a Thai vowel/tone mark is never split from its consonant.
function truncateGraphemes(s, max) {
  let out = "";
  let n = 0;
  for (const { segment } of segmenter.segment(s)) {
    if (n++ >= max) break;
    out += segment;
  }
  return out;
}

function sanitizeSegment(raw, fallback = "untitled") {
  let s = String(raw == null ? "" : raw)
    .normalize("NFC")                          // same name typed two ways → same folder
    .replace(/[\\/]/g, "_")                    // one segment, never a path → blocks ../ traversal
    .replace(/[\x00-\x1f\x7f<>:"|?*]/g, "_")   // control + Windows-reserved → _
    .replace(/\s+/g, " ")
    .replace(/^[.\s]+/, "")                    // no leading dots ("..", hidden files)
    .replace(/[.\s]+$/, "");                   // Windows silently drops trailing dots/spaces
  s = truncateGraphemes(s, MAX_SEGMENT).replace(/[.\s]+$/, "");
  if (!s) s = fallback;
  if (RESERVED.test(s)) s = "_" + s;
  return s;
}

function galleryDir(workspace, place, model) {
  const root = path.resolve(workspace, "gallery");
  const dir = path.join(root, sanitizeSegment(place, "unknown-place"), sanitizeSegment(model, "untitled"));
  if (path.relative(root, dir).startsWith("..")) throw new Error("gallery path escaped its root: " + dir);
  return dir;
}

const formatIndex = (n) => String(n).padStart(3, "0");

// Next number after the highest existing NNN.png (1 when the folder is empty/missing).
function nextIndex(dir) {
  let max = 0;
  let names = [];
  try { names = fs.readdirSync(dir); } catch (e) { if (e.code !== "ENOENT") throw e; }
  for (const name of names) {
    const m = SHOT_RE.exec(name);
    if (m) max = Math.max(max, parseInt(m[1], 10));
  }
  return max + 1;
}

// Where the next `count` shots would go — creates nothing (for previews / dry runs).
function peekShotPaths(workspace, place, model, count = 1) {
  const dir = galleryDir(workspace, place, model);
  const start = nextIndex(dir);
  return Array.from({ length: count }, (_, i) => path.join(dir, formatIndex(start + i) + ".png"));
}

// Claim `count` fresh paths by creating empty files with "wx" (fails if the file exists),
// so a concurrent shoot or an existing file is skipped, never overwritten.
// The caller writes the PNG over each placeholder, or calls releaseShotPaths on failure.
function reserveShotPaths(workspace, place, model, count = 1) {
  const dir = galleryDir(workspace, place, model);
  fs.mkdirSync(dir, { recursive: true });
  const out = [];
  let n = nextIndex(dir);
  while (out.length < count) {
    const p = path.join(dir, formatIndex(n++) + ".png");
    try {
      fs.closeSync(fs.openSync(p, "wx"));
      out.push(p);
    } catch (e) {
      if (e.code !== "EEXIST") throw e;
    }
  }
  return out;
}

// Remove placeholders that were never written (0 bytes). Real shots are left alone.
function releaseShotPaths(paths) {
  for (const p of paths) {
    try { if (fs.statSync(p).size === 0) fs.unlinkSync(p); } catch {}
  }
}

module.exports = { sanitizeSegment, galleryDir, formatIndex, nextIndex, peekShotPaths, reserveShotPaths, releaseShotPaths };
