"use strict";
// แปลง evidence ref ให้เป็นสิ่งที่คลิกได้ — ดูสเปก §3 และ §5
//
//   file / chat  → path จริงใต้ workspace/ (ตัด anchor :84 หรือ :L84 ออกก่อนเช็ค)
//   commit       → URL github ของ repo ที่รู้จัก (repo ไม่รู้จัก = โชว์ hash เฉยๆ)
//   card         → กระดานงานของออฟฟิศ กรองด้วย id นั้น
//
// ไฟล์นี้ตัดสินใจอย่างเดียว ไม่เปิดอะไรเอง — index.js เป็นคนเรียก OS opener
// เพื่อให้ tests ตรวจการ resolve ได้โดยไม่มีหน้าต่างอะไรเด้งขึ้นมา

const fs = require("fs");
const path = require("path");

// repo ที่ ref แบบ "<repo>@<hash>" อ้างถึงได้ (สเปก §3) — repo อื่นไม่เดา
const REPOS = {
  app: "https://github.com/bagidea/bagidea-office",
  "bagidea-office": "https://github.com/bagidea/bagidea-office",
  // M2b (Owner Desk บรีฟ M2 §5 ข้อ 2): repo private — ลิงก์เปิดได้เฉพาะคนที่ล็อกอิน
  hoteltree: "https://github.com/Thanakrit-Bank/roblox-hoteltree",
  "roblox-hoteltree": "https://github.com/Thanakrit-Bank/roblox-hoteltree",
};

const OFFICE = "http://127.0.0.1:8787";

// "memory/main.md:84" → { rel:"memory/main.md", line:84 }
function splitAnchor(ref) {
  const s = String(ref || "").trim().replace(/\\/g, "/");
  const m = /^(.*?):L?(\d+)$/.exec(s);
  if (m) return { rel: m[1], line: Number(m[2]) };
  return { rel: s, line: null };
}

// กันออกนอก workspace: ทั้ง ../ และ path แบบ absolute (C:\… , /etc/…)
function insideWorkspace(workspace, full) {
  const root = path.resolve(workspace) + path.sep;
  return path.resolve(full).startsWith(root);
}

// คืน { ok, kind:"file"|"url"|"text", ... } — ไม่โยน error
function resolveRef(type, ref, opts) {
  const o = opts || {};
  const t = String(type || "").trim().toLowerCase();
  const raw = String(ref == null ? "" : ref).trim();
  if (!raw) return { ok: false, kind: "text", msg: "empty ref" };

  if (t === "file" || t === "chat") {
    const workspace = o.workspace;
    if (!workspace) return { ok: false, kind: "text", msg: "no workspace path" };
    const { rel, line } = splitAnchor(raw);
    if (!rel || path.isAbsolute(rel) || /^[A-Za-z]:/.test(rel)) return { ok: false, kind: "text", msg: `ref must be relative to workspace/: ${raw}` };
    const full = path.join(workspace, rel);
    if (!insideWorkspace(workspace, full)) return { ok: false, kind: "text", msg: `ref escapes workspace/: ${raw}` };
    const exists = fs.existsSync(full);
    return { ok: exists, kind: "file", path: full, rel, line, msg: exists ? null : `MISSING FILE: ${rel}` };
  }

  if (t === "commit") {
    const m = /^(?:([\w.-]+)@)?([0-9a-f]{6,40})$/i.exec(raw);
    if (!m) return { ok: false, kind: "text", text: raw, msg: `not a commit ref: ${raw}` };
    const repo = (m[1] || "").toLowerCase();
    const hash = m[2];
    const base = REPOS[repo] || null;
    if (!base) return { ok: false, kind: "text", text: raw, hash, repo: repo || null, msg: repo ? `unknown repo "${repo}" — showing the hash as text` : "no repo prefix — showing the hash as text" };
    return { ok: true, kind: "url", url: `${base}/commit/${hash}`, hash, repo };
  }

  if (t === "card") {
    if (!/^[\w-]{3,40}$/.test(raw)) return { ok: false, kind: "text", text: raw, msg: `not a card id: ${raw}` };
    return { ok: true, kind: "url", url: `${OFFICE}/tasks?id=${encodeURIComponent(raw)}`, card: raw, board: "tasks" };
  }

  return { ok: false, kind: "text", text: raw, msg: `unknown evidence type: ${type}` };
}

module.exports = { resolveRef, splitAnchor, insideWorkspace, REPOS, OFFICE };
