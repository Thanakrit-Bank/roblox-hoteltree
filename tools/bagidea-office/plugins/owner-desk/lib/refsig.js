"use strict";
// 🔏 ลายเซ็น refs ของ repo (M2-11) — ใช้ตัดสินว่าผล ship-board remotes ที่ cache ไว้ยังใช้ได้ไหม
//
// ship-board remotes คำนวณจาก ref ล้วนๆ (HEAD, branch, refs/remotes/*, remote -v, FETCH_HEAD
// และ data/config.json ของ ship-board) ไม่อ่าน worktree — ไฟล์ค้างอยู่ที่ ship-board git ซึ่งไม่ cache
// ลายเซ็น = ชื่อ+size+mtimeMs ของทุกไฟล์ที่ git ใช้เก็บของพวกนั้น ไฟล์ไหนเปลี่ยน = ลายเซ็นเปลี่ยน
// stat อย่างเดียว ไม่ spawn git ไม่เขียนอะไร
//
// คืน null เมื่อเซ็นไม่ได้ (ไม่ใช่ repo / ไม่มี HEAD หรือ config) → ผู้เรียกต้องไม่ใช้ cache

const fs = require("fs");
const path = require("path");

function statTok(file) {
  try { const st = fs.statSync(file); return `${st.size}:${st.mtimeMs}`; }
  catch (e) { return e && e.code === "ENOENT" ? "none" : null; }
}

// ไล่ทุกไฟล์ใต้ dir (refs/heads, refs/remotes) — โฟลเดอร์ไม่มี = "none"
function treeTok(dir) {
  const out = [];
  const walk = (d, rel) => {
    let ents;
    try { ents = fs.readdirSync(d, { withFileTypes: true }); }
    catch (e) { if (e && e.code === "ENOENT" && !rel) { out.push("none"); return true; } return false; }
    ents.sort((a, b) => (a.name < b.name ? -1 : 1));
    for (const e of ents) {
      const r = rel ? `${rel}/${e.name}` : e.name;
      if (e.isDirectory()) { if (!walk(path.join(d, e.name), r)) return false; continue; }
      const t = statTok(path.join(d, e.name));
      if (t == null) return false;
      out.push(`${r}=${t}`);
    }
    return true;
  };
  return walk(dir, "") ? out.join(",") : null;
}

// .git เป็นไฟล์ได้ (worktree/submodule: "gitdir: …") และ commondir ชี้ที่เก็บ refs ร่วม
function gitDirs(repoPath) {
  const dotgit = path.join(repoPath, ".git");
  let gitDir = dotgit;
  try {
    const st = fs.statSync(dotgit);
    if (st.isFile()) {
      const m = /^gitdir:\s*(.+?)\s*$/m.exec(fs.readFileSync(dotgit, "utf8"));
      if (!m) return null;
      gitDir = path.resolve(repoPath, m[1]);
    } else if (!st.isDirectory()) return null;
  } catch { return null; }
  let common = gitDir;
  try { common = path.resolve(gitDir, fs.readFileSync(path.join(gitDir, "commondir"), "utf8").trim()); } catch { /* repo ธรรมดา */ }
  return { gitDir, common };
}

function repoSig(repoPath) {
  if (!repoPath) return null;
  const d = gitDirs(String(repoPath));
  if (!d) return null;
  const head = statTok(path.join(d.gitDir, "HEAD"));
  const config = statTok(path.join(d.common, "config"));
  if (!head || head === "none" || !config || config === "none") return null;
  const parts = [
    `HEAD=${head}`, `config=${config}`,
    `packed=${statTok(path.join(d.common, "packed-refs"))}`,
    `fetch=${statTok(path.join(d.common, "FETCH_HEAD"))}`,
    `heads=${treeTok(path.join(d.common, "refs", "heads"))}`,
    `remotes=${treeTok(path.join(d.common, "refs", "remotes"))}`,
  ];
  if (d.gitDir !== d.common) parts.push(`wtHEAD-dir=${d.gitDir}`);
  return parts.some((p) => /=null$/.test(p)) ? null : parts.join("|");
}

// ไฟล์ของ ship-board ที่เปลี่ยนผล remotes ได้โดย ref ไม่ขยับ (config: shipTarget/push, โค้ด)
function extraSig(files) {
  return (files || []).map((f) => `${path.basename(f)}=${statTok(f)}`).join("|");
}

module.exports = { repoSig, extraSig, statTok, treeTok, gitDirs };
