"use strict";
// 🔒 git แบบ allowlist (สเปก M1 §3.4) — execFile array เท่านั้น ไม่ผ่าน shell
//
// คำสั่งที่รันได้มีชุดเดียวตายตัว ทุกตัวอ่านอย่างเดียว:
//   cat-file -e <h>^{commit}
//   merge-base --is-ancestor <h> <ref>
//   log -1 --format=%H%x1f%cI <h>
//   log -1 --format=%H%x1f%cI -- daemon/        (ขั้น Daemon restarted §2.4)
//   rev-parse HEAD
//   hash-object --no-filters -- <file…>         (เลน plugins mirror)
//   ls-tree -r HEAD -- <prefix>
// ไม่มี fetch / commit / push / ไม่มีอะไรที่เขียน
//
// ผลลัพธ์แยก 2 แบบให้ชัด เพราะสเปกตอบต่างกัน:
//   { ok:true, stdout }                 exit 0
//   { ok:false, exit:<n>, stderr }      git รันได้แต่ตอบ "ไม่" (เช่น commit ไม่มี) → 422/แดง
//   { ok:false, down:true, reason }     git รันไม่ได้/timeout/cwd ไม่มี → 503/unavailable

const { execFile } = require("child_process");

const HASH_RE = /^[0-9a-f]{40}$/;
const REF_RE = /^(HEAD|refs\/remotes\/[\w.-]+\/[\w./-]+)$/;

function isHash(h) { return typeof h === "string" && HASH_RE.test(h); }

// args ต้องตรงหนึ่งในรูปแบบข้างบน ไม่งั้น throw (บั๊กของเราเอง ไม่ใช่ของผู้ส่ง)
function checkArgs(args) {
  const a = args;
  const bad = () => { throw new Error(`git args not in allowlist: ${JSON.stringify(a)}`); };
  if (!Array.isArray(a) || !a.length || a.some((x) => typeof x !== "string")) bad();
  const [c] = a;
  if (c === "cat-file") { if (!(a.length === 3 && a[1] === "-e" && /^[0-9a-f]{40}\^\{commit\}$/.test(a[2]))) bad(); return; }
  if (c === "merge-base") { if (!(a.length === 4 && a[1] === "--is-ancestor" && isHash(a[2]) && REF_RE.test(a[3]))) bad(); return; }
  if (c === "log") {
    if (a.length === 4 && a[1] === "-1" && a[2] === "--format=%H%x1f%cI" && isHash(a[3])) return;
    if (a.length === 5 && a[1] === "-1" && a[2] === "--format=%H%x1f%cI" && a[3] === "--" && a[4] === "daemon/") return;
    bad();
  }
  if (c === "rev-parse") { if (!(a.length === 2 && a[1] === "HEAD")) bad(); return; }
  if (c === "hash-object") { if (!(a.length >= 4 && a[1] === "--no-filters" && a[2] === "--")) bad(); return; }
  if (c === "ls-tree") { if (!(a.length === 5 && a[1] === "-r" && a[2] === "HEAD" && a[3] === "--" && !a[4].startsWith("-"))) bad(); return; }
  bad();
}

// opts: { execFile, timeoutMs }
function createGit(opts) {
  const o = opts || {};
  const run = o.execFile || execFile;
  const timeoutMs = Number(o.timeoutMs) || 5000;
  let calls = 0;

  // extraMs (M2-11): git ที่เริ่มพร้อม gather รอ event loop ที่ ship-board บล็อกอยู่ด้วย จึงได้เพดานเพิ่ม
  function git(cwd, args, extraMs) {
    checkArgs(args);
    const tmo = timeoutMs + (Number(extraMs) > 0 ? Number(extraMs) : 0);
    calls++;
    return new Promise((resolve) => {
      if (!cwd) return resolve({ ok: false, down: true, reason: "no-cwd" });
      try {
        run("git", ["-C", String(cwd), ...args], { timeout: tmo, windowsHide: true, maxBuffer: 16 * 1024 * 1024, encoding: "utf8" }, (err, stdout, stderr) => {
          if (!err) return resolve({ ok: true, stdout: String(stdout || "") });
          if (err.killed || err.signal || err.code === "ETIMEDOUT") return resolve({ ok: false, down: true, reason: "timeout" });
          if (typeof err.code === "number") {
            // exit 128 กับ "cannot change to" / "not a git repository" = cwd ใช้ไม่ได้ → ล่ม ไม่ใช่ "ไม่มี commit"
            const se = String(stderr || "");
            if (err.code === 128 && /cannot change to|not a git repository|No such file or directory/i.test(se)) {
              return resolve({ ok: false, down: true, reason: "bad-cwd", stderr: se.slice(0, 300) });
            }
            return resolve({ ok: false, exit: err.code, stderr: se.slice(0, 300) });
          }
          resolve({ ok: false, down: true, reason: String(err.code || err.message || "spawn-error") });
        });
      } catch (e) { resolve({ ok: false, down: true, reason: String((e && e.message) || e) }); }
    });
  }

  // %H\x1f%cI → { hash, at(ms) }
  function parseLog(stdout) {
    const line = String(stdout || "").trim().split(/\r?\n/)[0] || "";
    const [hash, iso] = line.split("\x1f");
    const at = Date.parse(iso || "");
    return HASH_RE.test(hash || "") && Number.isFinite(at) ? { hash, at, iso } : null;
  }

  return { git, parseLog, get calls() { return calls; } };
}

module.exports = { createGit, checkArgs, isHash, HASH_RE };
