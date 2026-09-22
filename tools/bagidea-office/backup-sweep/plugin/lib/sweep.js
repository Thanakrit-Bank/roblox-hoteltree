"use strict";
// Backup Sweep — ตรรกะล้วน ตามสเปก M1 (spec/backup-sweep-spec.md)
// แยกออกจาก index.js เพื่อให้ tests/ รันได้โดยไม่ต้องมี daemon (ฉีด fs/now เข้ามาได้)
// ไฟล์นี้ **ไม่เขียนดิสก์** เลยแม้แต่บรรทัดเดียว

const nodeFs = require("fs");
const nodePath = require("path");

const ROOTS = ["workspace", "daemon", "plugins"];
const SKIP_DIRS = new Set(["node_modules", ".git", "_trash"]);

// §2.4 — marker หนึ่งตัวต่อหนึ่ง regex (orig ห้ามมี -xxx, pre ต้องมี -xxx)
const MARKERS = [
  ["bak", /^bak(-.*)?$/],
  ["old", /^old(-.*)?$/],
  ["orig", /^orig$/],
  ["backup", /^backup(-.*)?$/],
  ["pre", /^pre-.+$/],
];
const DATE_RE = /^(.+)-(\d{8})\.([A-Za-z0-9]+)$/; // §2.2

/**
 * §2 — ชื่อนี้เป็นไฟล์สำรองไหม
 * @returns {{marker:string, originalName:string}|null}
 *   originalName = "" หมายถึงตัด marker แล้วไม่เหลืออะไร (§3.5 → กำพร้าเสมอ)
 */
function classify(basename) {
  // §2.1 marker component — สแกนขวาไปซ้าย เจอตัวขวาสุดแล้วหยุด
  //
  // ⚠️ ต่างจาก pseudo-code ในสเปก §2.1 หนึ่งจุด: หยุดที่ i >= 1 ไม่ลงไปถึง component
  // แรก เพราะ component แรกคือ "ชื่อไฟล์เอง" ไม่ใช่ marker ที่ใครแปะเพิ่ม — ถ้าไล่ถึง
  // i=0 ไฟล์ชื่อ `backup-sweep-spec.md` จะถูกนับเป็นไฟล์สำรองของ `sweep-spec.md`
  // (สเปกของ Rin เองโดนเป็นไฟล์แรก) ตัวอย่างทั้ง 8 แถวในตาราง §2.1 รวม `plugins/.bak`
  // (components = ["", "bak"] → marker อยู่ i=1) ยังตรงเหมือนเดิมทุกแถว — ดู out/m2-souta.md
  const comps = basename.split(".");
  for (let i = comps.length - 1; i >= 1; i--) {
    for (const [marker, re] of MARKERS) {
      if (re.test(comps[i])) {
        const rest = comps.slice(0, i).concat(comps.slice(i + 1));
        return { marker, originalName: rest.join(".") };
      }
    }
  }
  // §2.2 วันที่ท้ายชื่อ — ประเมินเฉพาะเมื่อไม่ตรง §2.1 เลย (§2.3 กันนับซ้ำ)
  const m = DATE_RE.exec(basename);
  if (m) return { marker: "date", originalName: `${m[1]}.${m[3]}` };
  return null;
}

/** §4.1 */
// จัดกลุ่มจาก **โฟลเดอร์ที่ไฟล์อยู่** ไม่ใช่ path เต็ม — ไม่งั้นชื่อไฟล์จะหลุดเข้าไปอยู่ใน
// ชื่อกลุ่ม (เช่น "อื่นๆ: .claude/settings.json.bak-20260920-m2") ตัวอย่างในสเปก §4.1
// คือ "อื่นๆ: agents/meguro-rin" = ส่วนโฟลเดอร์ล้วน
function groupOf(rel) {
  const p = rel.replace(/\\/g, "/");
  const segs = p.split("/");
  const dir = segs.length > 1 ? segs.slice(0, -1).join("/") : p;
  let m;
  if ((m = dir.match(/^workspace\/projects\/([^/]+)(\/|$)/))) return `โปรเจกต์: ${m[1]}`;
  if ((m = dir.match(/^plugins\/([^/]+)(\/|$)/))) return `ปลั๊กอิน: ${m[1]}`;
  if (dir === "daemon" || dir.startsWith("daemon/")) return "daemon";
  const d = dir.split("/");
  return `อื่นๆ: ${d.slice(1, 3).join("/") || d[0]}`;
}

function isBinary(buf) {
  const n = Math.min(buf.length, 8192);
  for (let i = 0; i < n; i++) if (buf[i] === 0) return true;
  return false;
}

/**
 * §4.2 — นับบรรทัดเหมือน/ต่าง
 * ตัด common prefix/suffix ก่อน แล้วค่อย LCS เฉพาะช่วงกลาง — ไฟล์ที่แก้ไม่กี่บรรทัด
 * (server.js 11k บรรทัด) จึงเหลือ matrix จิ๋ว. ถ้าช่วงกลางยังใหญ่เกิน LCS_MAX
 * (เช่น daemon.log 6.7 MB) ใช้ multiset นับแทนแล้วติดธง approx — กัน scan ค้าง
 */
const LCS_MAX = 2500;
function diffLines(aText, bText) {
  const A = aText.split(/\r?\n/);
  const B = bText.split(/\r?\n/);
  let s = 0;
  while (s < A.length && s < B.length && A[s] === B[s]) s++;
  let e = 0;
  while (e < A.length - s && e < B.length - s && A[A.length - 1 - e] === B[B.length - 1 - e]) e++;
  const a = A.slice(s, A.length - e);
  const b = B.slice(s, B.length - e);
  const common = s + e;
  if (a.length === 0 && b.length === 0) return { sameLines: common, diffLines: 0, approx: false };

  if (a.length > LCS_MAX || b.length > LCS_MAX) {
    const bag = new Map();
    for (const l of b) bag.set(l, (bag.get(l) || 0) + 1);
    let shared = 0;
    for (const l of a) { const c = bag.get(l); if (c) { shared++; bag.set(l, c - 1); } }
    return { sameLines: common + shared, diffLines: (a.length - shared) + (b.length - shared), approx: true };
  }

  const w = b.length + 1;
  let prev = new Int32Array(w);
  let cur = new Int32Array(w);
  for (let i = 1; i <= a.length; i++) {
    cur[0] = 0;
    for (let j = 1; j <= b.length; j++) {
      cur[j] = a[i - 1] === b[j - 1] ? prev[j - 1] + 1 : Math.max(prev[j], cur[j - 1]);
    }
    const t = prev; prev = cur; cur = t;
  }
  const lcs = prev[b.length];
  return { sameLines: common + lcs, diffLines: (a.length - lcs) + (b.length - lcs), approx: false };
}

function makeSweep(opts = {}) {
  const fs = opts.fs || nodeFs;
  const path = opts.path || nodePath;
  const now = opts.now || (() => Date.now());
  const officeRoot = opts.officeRoot;
  if (!officeRoot) throw new Error("makeSweep: ต้องมี officeRoot");

  const abs = (rel) => path.join(officeRoot, rel.split("/").join(path.sep));
  const rel = (p) => path.relative(officeRoot, p).split(path.sep).join("/");

  function dirSize(dir) {
    let total = 0;
    let ents;
    try { ents = fs.readdirSync(dir, { withFileTypes: true }); } catch { return 0; }
    for (const e of ents) {
      if (e.isSymbolicLink()) continue;              // §1 ไม่ follow symlink
      const p = path.join(dir, e.name);
      if (e.isDirectory()) { if (!SKIP_DIRS.has(e.name)) total += dirSize(p); }
      else if (e.isFile()) { try { total += fs.statSync(p).size; } catch { /* หายไประหว่างเดิน */ } }
    }
    return total;
  }

  /** เดินหา entry ที่ตรงแพทเทิร์น — ไม่ลงไปในโฟลเดอร์ที่เป็น backup entry แล้ว (§3.5) */
  function walk(dir, hits) {
    let ents;
    try { ents = fs.readdirSync(dir, { withFileTypes: true }); } catch { return; }
    for (const e of ents) {
      if (e.isSymbolicLink()) continue;
      const p = path.join(dir, e.name);
      if (e.isDirectory()) {
        if (SKIP_DIRS.has(e.name)) continue;
        const c = classify(e.name);
        if (c) { hits.push({ p, kind: "dir", c }); continue; }  // ไม่ recurse เข้า backup dir
        walk(p, hits);
      } else if (e.isFile()) {
        const c = classify(e.name);
        if (c) hits.push({ p, kind: "file", c });
      }
    }
  }

  /** §3 — original candidate มีจริงไหม และเป็น "ของจริง" ไม่ใช่ backup ซ้อน backup */
  function resolveOriginal(entryPath, originalName) {
    if (!originalName) return null;                        // §3.5 ตัดแล้วว่าง = กำพร้า
    const cand = path.join(path.dirname(entryPath), originalName);
    if (cand === entryPath) return null;                   // §3.6 ห้าม self-reference
    if (classify(originalName)) return null;               // §3.2 original ต้องไม่ใช่ backup เอง
    try { if (!fs.statSync(cand)) return null; } catch { return null; }
    return cand;
  }

  function computeDiff(entry) {
    if (entry.kind === "dir") return { status: "dir" };
    if (!entry.original) return { status: "orphan" };
    let a, b;
    try {
      a = fs.readFileSync(abs(entry.path));
      b = fs.readFileSync(abs(entry.original));
    } catch (err) { return { status: "unreadable", err: String(err.message || err) }; }
    if (a.length === b.length && a.equals(b)) return { status: "identical" };
    if (isBinary(a) || isBinary(b)) return { status: "binary-changed" };
    const d = diffLines(a.toString("utf8"), b.toString("utf8"));
    return { status: "changed", sameLines: d.sameLines, diffLines: d.diffLines, ...(d.approx ? { approx: true } : {}) };
  }

  function scan({ withDiff = true } = {}) {
    const t0 = now();
    const hits = [];
    for (const r of ROOTS) {
      const root = abs(r);
      try { if (!fs.statSync(root).isDirectory()) continue; } catch { continue; }
      walk(root, hits);
    }
    const records = [];
    for (const h of hits) {
      let st;
      try { st = fs.statSync(h.p); } catch { continue; }
      const rp = rel(h.p);
      const orig = resolveOriginal(h.p, h.c.originalName);
      const record = {
        path: rp,
        kind: h.kind,
        group: groupOf(rp),
        marker: h.c.marker,
        sizeBytes: h.kind === "dir" ? dirSize(h.p) : st.size,
        mtime: new Date(st.mtimeMs).toISOString(),
        ageSec: Math.max(0, Math.round((t0 - st.mtimeMs) / 1000)),
        original: orig ? rel(orig) : null,
      };
      record.diff = withDiff ? computeDiff(record) : { status: "not-computed" };
      records.push(record);
    }
    records.sort((x, y) => x.path.localeCompare(y.path));
    return { records, scannedAt: t0, elapsedMs: now() - t0 };
  }

  function summarize(records) {
    const byGroup = {};
    const byMarker = {};
    let orphan = 0;
    for (const r of records) {
      byGroup[r.group] = (byGroup[r.group] || 0) + 1;
      byMarker[r.marker] = (byMarker[r.marker] || 0) + 1;
      if (!r.original) orphan++;
    }
    return { total: records.length, orphan, paired: records.length - orphan, byGroup, byMarker };
  }

  /** §5.3 — ด่านความปลอดภัยของ path (M2 ใช้กับ diff; M3 archive/purge ใช้ตัวเดียวกัน) */
  function checkPath(rawPath) {
    const p = String(rawPath || "").trim();
    if (!p) return { ok: false, msg: "ขาด path=<relative path>" };
    if (path.isAbsolute(p)) return { ok: false, msg: `path ต้องเป็น relative กับรากออฟฟิศ: ${p}` };
    const resolved = path.resolve(officeRoot, p);
    const r = rel(resolved);
    if (r.startsWith("../") || r === "..") return { ok: false, msg: `path ออกนอกรากออฟฟิศ: ${p}` };
    if (!ROOTS.some((root) => r === root || r.startsWith(root + "/"))) {
      return { ok: false, msg: `path ต้องอยู่ใต้ workspace/ daemon/ หรือ plugins/ เท่านั้น: ${p}` };
    }
    if (r.split("/").some((seg) => SKIP_DIRS.has(seg))) {
      return { ok: false, msg: `path อยู่ในโฟลเดอร์ต้องห้าม (node_modules/.git/_trash): ${p}` };
    }
    if (!classify(path.basename(r))) return { ok: false, msg: `not a tracked backup file: ${r}` };
    return { ok: true, rel: r, abs: resolved };
  }

  /** §5 diff path=<...> — รายละเอียดไฟล์เดียว จำกัด 2000 บรรทัดแรก */
  function diffOne(rawPath, { maxLines = 2000 } = {}) {
    const chk = checkPath(rawPath);
    if (!chk.ok) return chk;
    let st;
    try { st = fs.statSync(chk.abs); } catch { return { ok: false, msg: `not a tracked backup file: ${chk.rel}` }; }
    const c = classify(path.basename(chk.rel));
    const kind = st.isDirectory() ? "dir" : "file";
    const orig = kind === "dir" ? null : resolveOriginal(chk.abs, c.originalName);
    const base = {
      path: chk.rel, kind, marker: c.marker, group: groupOf(chk.rel),
      sizeBytes: kind === "dir" ? dirSize(chk.abs) : st.size,
      mtime: new Date(st.mtimeMs).toISOString(),
      original: orig ? rel(orig) : null,
    };
    base.diff = computeDiff(base);
    if (base.diff.status !== "changed") return { ok: true, ...base, lines: [] };
    const A = fs.readFileSync(chk.abs, "utf8").split(/\r?\n/).slice(0, maxLines);
    const B = fs.readFileSync(abs(base.original), "utf8").split(/\r?\n/).slice(0, maxLines);
    const setB = new Set(B);
    const setA = new Set(A);
    const lines = [];
    A.forEach((l, i) => { if (!setB.has(l)) lines.push({ side: "backup", n: i + 1, text: l.slice(0, 300) }); });
    B.forEach((l, i) => { if (!setA.has(l)) lines.push({ side: "original", n: i + 1, text: l.slice(0, 300) }); });
    return {
      ok: true, ...base,
      truncated: A.length >= maxLines || B.length >= maxLines,
      lines: lines.slice(0, maxLines),
    };
  }

  return { scan, summarize, checkPath, diffOne, computeDiff, groupOf, classify, diffLines, ROOTS, SKIP_DIRS };
}

module.exports = { makeSweep, classify, groupOf, diffLines, isBinary, ROOTS, SKIP_DIRS, MARKERS, DATE_RE };
