#!/usr/bin/env node
/**
 * baseline-scan.js — read-only sweep ของไฟล์สำรอง ad-hoc ทั้งออฟฟิศ
 * ใช้ทำ out/baseline-20260922.md ให้ Rin ใช้ร่างสเปก M1
 * อ่านอย่างเดียวล้วน: ไม่เขียน ไม่ลบ ไม่ย้ายอะไรนอกจาก stdout
 */
const fs = require("fs");
const path = require("path");
const { execFileSync } = require("child_process");

const APP = "C:/Users/Administrator/AppData/Local/BagIdeaOffice/app";
const ROOTS = ["workspace", "daemon", "plugins"];
const SKIP_DIRS = new Set(["node_modules", ".git", "_trash"]);

// segment ที่ถือว่าเป็น "เครื่องหมายสำรอง" เมื่อคั่นด้วยจุด
const MARKER = /^(bak|backup|old|orig|original|pre)([-_][^.]*)?\d*$/i;
// date stamp: -20260920 / _20260920_104109 / .20260920
const DATE = /[-_.](20\d{6})([-_.]\d{6})?/;

function walk(dir, out) {
  let ents;
  try { ents = fs.readdirSync(dir, { withFileTypes: true }); } catch { return out; }
  for (const e of ents) {
    const p = path.join(dir, e.name);
    if (e.isDirectory()) {
      if (SKIP_DIRS.has(e.name)) continue;
      walk(p, out);
    } else if (e.isFile()) {
      out.push(p);
    }
  }
  return out;
}

/** คืน {original, rule} หรือ null */
function guessOriginal(file) {
  const dir = path.dirname(file);
  const name = path.basename(file);
  const segs = name.split(".");

  // rule 1: marker segment (ไม่นับ segment แรก = ชื่อไฟล์)
  for (let i = 1; i < segs.length; i++) {
    if (MARKER.test(segs[i])) {
      const rest = segs.slice(0, i).concat(segs.slice(i + 1));
      return { original: path.join(dir, rest.join(".")), rule: "marker:" + segs[i] };
    }
  }

  // rule 2: date-stamped copy — ตัด datestamp (+ _before/-before ถ้ามี) แล้วต้องมีพี่น้องอยู่จริง
  const ext = path.extname(name);
  const stem = ext ? name.slice(0, -ext.length) : name;
  if (DATE.test(stem)) {
    const cands = new Set();
    const noDate = stem.replace(DATE, "");
    for (const s of [noDate, noDate.replace(/[-_](before|after|old|copy)$/i, ""), noDate.replace(/^(before|after)[-_]/i, "")]) {
      const cleaned = s.replace(/[-_.]+$/, "").replace(/^[-_.]+/, "");
      if (cleaned && cleaned !== stem) cands.add(cleaned + ext);
    }
    for (const c of cands) {
      const cand = path.join(dir, c);
      if (fs.existsSync(cand) && fs.statSync(cand).isFile()) {
        return { original: cand, rule: "date-copy" };
      }
    }
    return { original: null, rule: "date-only" }; // มี datestamp แต่ไม่มีต้นฉบับ = ไม่ใช่ backup
  }
  return null;
}

function diffLines(a, b) {
  try {
    execFileSync("git", ["diff", "--no-index", "--numstat", "--", a, b], { encoding: "utf8", cwd: APP });
    return { same: true, added: 0, removed: 0 };
  } catch (err) {
    const out = (err.stdout || "").trim();
    if (!out) return { error: "git-diff-failed" };
    const [add, del] = out.split("\n")[0].split("\t");
    if (add === "-" || del === "-") return { binary: true };
    return { same: false, added: +add, removed: +del };
  }
}

function groupOf(rel) {
  const p = rel.replace(/\\/g, "/");
  let m;
  if ((m = p.match(/^workspace\/projects\/([^/]+)\//))) return "โปรเจกต์ · " + m[1];
  if ((m = p.match(/^workspace\/agents\/([^/]+)\//))) return "agent · " + m[1];
  if ((m = p.match(/^plugins\/([^/]+)\//))) return "ปลั๊กอิน · " + m[1];
  if (p.startsWith("daemon/")) return "daemon (core)";
  if ((m = p.match(/^workspace\/([^/]+)\//))) return "workspace/" + m[1];
  return "workspace (root)";
}

const files = [];
for (const r of ROOTS) walk(path.join(APP, r), files);

const rows = [];
const dateOnly = [];
for (const f of files) {
  const g = guessOriginal(f);
  if (!g) continue;
  const rel = path.relative(APP, f).replace(/\\/g, "/");
  if (g.rule === "date-only") { dateOnly.push(rel); continue; }
  const st = fs.statSync(f);
  const row = {
    rel,
    group: groupOf(rel),
    size: st.size,
    mtime: st.mtime.toISOString(),
    rule: g.rule,
    original: g.original ? path.relative(APP, g.original).replace(/\\/g, "/") : null,
    originalExists: g.original ? fs.existsSync(g.original) : false,
  };
  if (row.originalExists) row.diff = diffLines(f, g.original);
  rows.push(row);
}

console.log(JSON.stringify({ scannedFiles: files.length, backups: rows, dateOnlyCount: dateOnly.length, dateOnly }, null, 2));
