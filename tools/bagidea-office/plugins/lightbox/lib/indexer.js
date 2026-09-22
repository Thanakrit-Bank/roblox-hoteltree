// The indexer: walk the office's image folders and turn every file into one item.
//
//   <workspace>/<source>/<place>/<model>/<file>.png
//     gallery/ต้นไม้เก่าเเก่ เเละ โรงเเรม/AntVoxel_BagIdea_V2/001.png  → place + model
//     renders/hotelsuite/02_bedroom.png                              → place, no model
//     office-life-shots/01-work-10-12.png                            → neither
//
// Paths are kept exactly as they are on disk (Thai included) and are never passed
// through a shell — the panel asks for bytes by `id`, not by name.
"use strict";

const fs = require("fs");
const path = require("path");
const crypto = require("crypto");

// The five folders the office drops pictures into. A missing one is not an error:
// office-life-shots only exists once someone has shot office life.
const SOURCES = ["gallery", "renders", "hotel-suite-shots", "office-life-shots", "uploads"];
const EXTS = new Set([".png", ".jpg", ".jpeg", ".webp"]);
const MIME = { ".png": "image/png", ".jpg": "image/jpeg", ".jpeg": "image/jpeg", ".webp": "image/webp" };

// StudioShot's four presets. Gallery files are numbered (001.png) and carry no
// preset in the name, so `preset` is null for most shots — see docs/API.md.
const PRESETS = ["hero", "front", "top", "turntable"];
const PRESET_RE = new RegExp(`(?:^|[^a-z])(${PRESETS.join("|")})(?:[^a-z]|$)`, "i");

// A stable id: the same file keeps the same id across rescans, which is what makes
// data/stars.json survive an `index`. Hex, so it is safe in a URL and in a shell.
const idOf = (relPath) => crypto.createHash("sha1").update(relPath, "utf8").digest("hex").slice(0, 12);

// 001.png → 1 · 02_bedroom.png → 2 · 01-work-10-12.png → 1
// An upload named 1788877041613_Screenshot….png starts with a 13-digit epoch, not a
// frame number, so only a leading run of at most 4 digits counts.
function frameOf(name) {
  const m = /^(\d{1,4})(?!\d)/.exec(name);
  return m ? parseInt(m[1], 10) : null;
}

// Look for a preset word in the file name first, then in the folders it sits in.
function presetOf(...names) {
  for (const n of names) {
    const m = n && PRESET_RE.exec(n);
    if (m) return m[1].toLowerCase();
  }
  return null;
}

// Local calendar day, not UTC: a shot taken at 23:58 belongs to the day the owner
// took it, and `day=2026-09-11` has to mean what the file listing shows.
function dayOf(ms) {
  const d = new Date(ms);
  const p = (n) => String(n).padStart(2, "0");
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}`;
}

// One item from a workspace-relative POSIX path plus its stat.
function itemFor(relPath, stat) {
  const segs = relPath.split("/");
  const name = segs[segs.length - 1];
  const source = segs[0];
  const mid = segs.slice(1, -1); // folders between the source folder and the file
  const place = mid[0] || null;
  const model = mid[1] || null;
  const id = idOf(relPath);
  return {
    id,
    path: relPath,
    url: `/plugin/lightbox/image?id=${id}`,
    name,
    source,
    place,
    model,
    preset: presetOf(name, model, place),
    frame: frameOf(name),
    date: dayOf(stat.mtimeMs),
    mtime: Math.round(stat.mtimeMs),
    size: stat.size,
    starred: false,
  };
}

// Recursive walk. Hidden folders and the odd data/ dropping are skipped; a folder we
// cannot read is skipped rather than killing the whole scan.
function walk(absDir, relDir, out) {
  let entries;
  try {
    entries = fs.readdirSync(absDir, { withFileTypes: true });
  } catch (e) {
    if (e.code === "ENOENT" || e.code === "EACCES" || e.code === "EPERM") return out;
    throw e;
  }
  for (const ent of entries) {
    if (ent.name.startsWith(".")) continue;
    const abs = path.join(absDir, ent.name);
    const rel = `${relDir}/${ent.name}`;
    if (ent.isDirectory()) {
      walk(abs, rel, out);
      continue;
    }
    if (!ent.isFile()) continue; // symlinks and devices stay out of the light table
    if (!EXTS.has(path.extname(ent.name).toLowerCase())) continue;
    let st;
    try {
      st = fs.statSync(abs);
    } catch {
      continue;
    }
    out.push(itemFor(rel, st));
  }
  return out;
}

// Scan every source folder → items, newest first.
function scan(workspace, opts = {}) {
  const sources = opts.sources || SOURCES;
  const items = [];
  for (const src of sources) {
    const root = path.join(workspace, src);
    if (!fs.existsSync(root)) continue;
    walk(root, src, items);
  }
  items.sort((a, b) => b.mtime - a.mtime || a.path.localeCompare(b.path));
  return items;
}

// The absolute file behind an item, proven to still live under one of the source
// folders — an items.json edited by hand can never point the image route at
// daemon/registry.json or at C:\Windows.
function resolveItemPath(workspace, relPath) {
  const rel = String(relPath || "").replace(/\\/g, "/");
  const source = rel.split("/")[0];
  if (!SOURCES.includes(source)) return null;
  if (!EXTS.has(path.extname(rel).toLowerCase())) return null;
  const root = path.resolve(workspace, source);
  const abs = path.resolve(workspace, rel);
  const inside = path.relative(root, abs);
  if (inside.startsWith("..") || path.isAbsolute(inside)) return null;
  return abs;
}

const mimeFor = (p) => MIME[path.extname(p).toLowerCase()] || "application/octet-stream";

module.exports = { SOURCES, EXTS, PRESETS, scan, walk, itemFor, idOf, frameOf, presetOf, dayOf, resolveItemPath, mimeFor };
