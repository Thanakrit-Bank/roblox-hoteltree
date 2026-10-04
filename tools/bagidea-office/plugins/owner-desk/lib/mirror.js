"use strict";
// เลน plugins ขั้น Committed(mirror) — คำนวณสด ไม่ต้องมีใครส่งเข้ามา (สเปก M1 §2.4)
//
// ทุกไฟล์ใต้ app/plugins/<id>/ (ยกเว้น data/ backup/ node_modules/ *.bak* *.tmp)
//   git -C <hoteltree> hash-object --no-filters -- <ไฟล์…>
//   เทียบ git -C <hoteltree> ls-tree -r HEAD -- tools/bagidea-office/plugins
// ไม่เขียนอะไร ไม่ commit ให้ใคร

const fs = require("fs");
const path = require("path");

function globToRe(g) {
  return new RegExp("^" + String(g).replace(/[.+^${}()|[\]\\]/g, "\\$&").replace(/\*/g, ".*").replace(/\?/g, ".") + "$", "i");
}

// คืน [{id, files:[{rel, full}]}] — ปลั๊กอิน = โฟลเดอร์ที่มี plugin.json
function listPlugins(pluginsDir, mcfg) {
  const exDirs = new Set((mcfg.excludeDirs || []).map((s) => s.toLowerCase()));
  const exFiles = (mcfg.excludeFiles || []).map(globToRe);
  const out = [];
  for (const ent of fs.readdirSync(pluginsDir, { withFileTypes: true })) {
    if (!ent.isDirectory()) continue;
    const root = path.join(pluginsDir, ent.name);
    if (!fs.existsSync(path.join(root, "plugin.json"))) continue;
    const files = [];
    const walk = (dir, rel) => {
      for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
        if (e.isDirectory()) { if (!exDirs.has(e.name.toLowerCase())) walk(path.join(dir, e.name), rel ? `${rel}/${e.name}` : e.name); continue; }
        if (!e.isFile() || exFiles.some((re) => re.test(e.name))) continue;
        files.push({ rel: rel ? `${rel}/${e.name}` : e.name, full: path.join(dir, e.name) });
      }
    };
    walk(root, "");
    files.sort((a, b) => (a.rel < b.rel ? -1 : 1));
    out.push({ id: ent.name, files });
  }
  return out.sort((a, b) => (a.id < b.id ? -1 : 1));
}

// hash-object ทุกไฟล์ของทุกปลั๊กอิน (M2-11: แยกออกมาให้เริ่มได้ก่อน/ขนานกับแหล่งอื่น)
// cache: Map(full → {sig, sha}) — sig = size:mtimeMs:ctimeMs ; ไฟล์ที่ stat ไม่เปลี่ยนไม่ต้อง spawn git ซ้ำ
// → { ok:true, plugins, hashes:Map("<id>/<rel>" → sha), spawned } | { ok:false, reason }
async function hashPluginFiles(opts) {
  const { git, repoPath, pluginsDir } = opts;
  const mcfg = opts.mirror || {};
  const cache = opts.cache || null;
  let plugins;
  try { plugins = listPlugins(pluginsDir, mcfg); }
  catch (e) { return { ok: false, reason: `plugins-dir: ${(e && e.code) || (e && e.message)}` }; }
  const all = plugins.flatMap((p) => p.files.map((f) => ({ id: p.id, ...f })));
  const hashes = new Map();
  const todo = [];
  for (const f of all) {
    let sig = null;
    if (cache) { try { const st = fs.statSync(f.full); sig = `${st.size}:${st.mtimeMs}:${st.ctimeMs}`; } catch { sig = null; } }
    const hit = sig && cache.get(f.full);
    if (hit && hit.sig === sig) hashes.set(`${f.id}/${f.rel}`, hit.sha);
    else todo.push({ ...f, sig });
  }
  // hash-object ทีละก้อน (argv ของ Windows ยาวได้จำกัด) — ก้อนรันขนานกัน
  const chunks = [];
  for (let i = 0; i < todo.length; i += 100) chunks.push(todo.slice(i, i + 100));
  const results = await Promise.all(chunks.map((chunk) => git.git(repoPath, ["hash-object", "--no-filters", "--", ...chunk.map((f) => f.full)], opts.extraMs)));
  for (let c = 0; c < chunks.length; c++) {
    const r = results[c];
    const chunk = chunks[c];
    if (!r.ok) return { ok: false, reason: r.down ? r.reason : `hash-object exit ${r.exit}` };
    const lines = r.stdout.trim().split(/\r?\n/);
    if (lines.length !== chunk.length) return { ok: false, reason: "hash-object-count" };
    chunk.forEach((f, j) => {
      const sha = lines[j].trim();
      hashes.set(`${f.id}/${f.rel}`, sha);
      if (cache && f.sig) cache.set(f.full, { sig: f.sig, sha });
    });
  }
  return { ok: true, plugins, hashes, spawned: chunks.length };
}

// opts: { git, repoPath, pluginsDir, mirror:{prefix, excludeDirs, excludeFiles}, prehashed?:Promise<hashPluginFiles()>, cache? }
// → { ok:true, plugins:[{id, state:"match"|"mismatch"|"no-mirror", mismatched:[], missing:[]}], counts }
// → { ok:false, reason }  (git ล่ม / อ่านโฟลเดอร์ไม่ได้)
// ลำดับตัดสินเหมือนเดิม: อ่านโฟลเดอร์ไม่ได้ → ls-tree ล่ม → hash-object ล่ม
async function computeMirror(opts) {
  const { git, repoPath } = opts;
  const mcfg = opts.mirror || {};
  const prefix = String(mcfg.prefix || "").replace(/\/+$/, "");
  const hp = opts.prehashed || hashPluginFiles(opts);
  // listPlugins ใน hashPluginFiles รันแบบ sync ตอนเรียก → รู้ผลโฟลเดอร์ก่อน ls-tree เสมอ
  const early = await Promise.race([hp, Promise.resolve(null)]);
  if (early && !early.ok && /^plugins-dir:/.test(early.reason)) return early;

  const tree = await git.git(repoPath, ["ls-tree", "-r", "HEAD", "--", prefix]);
  if (!tree.ok) { hp.catch(() => {}); return { ok: false, reason: tree.down ? tree.reason : `ls-tree exit ${tree.exit}` }; }
  const mirrored = new Map();   // "<id>/<rel>" → sha
  for (const line of tree.stdout.split(/\r?\n/)) {
    const m = /^\d+\s+blob\s+([0-9a-f]{40})\t(.+)$/.exec(line);
    if (!m) continue;
    let p = m[2];
    if (p.startsWith('"')) { try { p = JSON.parse(p); } catch { /* ชื่อแปลกก็ข้าม */ } }
    if (!p.startsWith(prefix + "/")) continue;
    mirrored.set(p.slice(prefix.length + 1), m[1]);
  }

  const h = await hp;
  if (!h.ok) return { ok: false, reason: h.reason };
  const { plugins, hashes } = h;

  const res = plugins.map((p) => {
    const hasMirror = [...mirrored.keys()].some((k) => k.startsWith(p.id + "/"));
    if (!hasMirror) return { id: p.id, state: "no-mirror", files: p.files.length, mismatched: [], missing: [] };
    const mismatched = [];
    const missing = [];
    for (const f of p.files) {
      const key = `${p.id}/${f.rel}`;
      const want = mirrored.get(key);
      if (!want) missing.push(f.rel);
      else if (want !== hashes.get(key)) mismatched.push({ rel: f.rel, disk: (hashes.get(key) || "").slice(0, 7), mirror: want.slice(0, 7) });
    }
    return { id: p.id, state: mismatched.length || missing.length ? "mismatch" : "match", files: p.files.length, mismatched, missing };
  });
  const counts = { match: 0, mismatch: 0, "no-mirror": 0 };
  for (const r of res) counts[r.state]++;
  return { ok: true, plugins: res, counts };
}

module.exports = { computeMirror, hashPluginFiles, listPlugins, globToRe };
