// 🚢 Ship Board — server side (M1)
//
// หนึ่งกระดาน ตอบคำถามเดียว: "มีอะไรที่ทำเสร็จแล้ว แต่ยังไม่ได้ส่งออกจริง"
// ของค้างในออฟฟิศนี้มีสองชนิด และไม่มีใครเห็นพร้อมกันสักที:
//
//   ฝั่ง git (อัตโนมัติ)  — repo ของออฟฟิศเอง (root = app/). โค้ดที่แก้แล้วยังไม่ commit
//                          หรือ commit แล้วยังไม่ push ก็คือ "ทำแล้วแต่ยังไม่ส่ง"
//                          อ่านจาก git โดยตรงทุกครั้งที่ถาม — ไม่มี cache ให้เก่า
//   ฝั่ง Roblox (ledger)  — ออฟฟิศนี้ไม่มี Open Cloud key จึงถาม Roblox ไม่ได้ว่า place
//                          ถูก publish เมื่อไหร่. แทนที่จะเดา ปลั๊กอินเก็บสมุดที่ agent
//                          จดเอง (saved / published) แล้วคำนวณให้ว่าแต่ละ place มี save
//                          หลัง publish ล่าสุดกี่ครั้ง = จำนวนงานที่ค้างอยู่ใน Studio
//
// กฎเหล็กของไฟล์นี้: **อ่านอย่างเดียว**. มันไม่เคยรัน git commit / git push / git fetch
// และไม่เคย publish อะไรทั้งนั้น — คำสั่ง git ทุกคำสั่งต้องผ่าน allowlist ใน gitRun()
// ไฟล์เดียวที่มันเขียนคือ data/ledger.json ของตัวเอง
//
// Commands (POST /plugin/ship-board/cmd {cmd, args}):
//   status                                              สองฝั่งในคำตอบเดียว
//   git [files=N]                                       ฝั่ง git แบบละเอียด
//   saved place=<id> by=<agent> note=<text> [at=...]    จดว่าเซฟใน Studio แล้ว
//   published place=<id> by=<agent> note=<text> [at=..] จดว่า publish จริงแล้ว
//   history [place=<id>] [kind=...] [limit=N]           สมุด ledger ใหม่สุดก่อน
//
// ตอน boot (ทุกครั้งที่ daemon ขึ้นและทุก /plugins/reload) ถ้ามีของค้างฝั่งใดฝั่งหนึ่ง
// จะโพสต์ feed หนึ่งบรรทัด — แบบเดียวกับ hook-integrity-watchdog. ถ้าไม่มีของค้าง
// มันเงียบ ไม่มารบกวน feed
"use strict";

const fs = require("fs");
const path = require("path");
const { execFileSync } = require("child_process");

const PLUGIN_ID = "ship-board";
const LEDGER_MAX = 2000;            // สมุดยาวกว่านี้ตัดหัวทิ้ง (เก็บรายการใหม่สุดไว้)
const GIT_TIMEOUT_MS = 8000;
const FILES_DEFAULT = 200;          // จำนวนไฟล์สูงสุดที่ `git` ส่งกลับ
const FILES_IN_STATUS = 12;         // `status` ย่อ: โชว์ไฟล์เก่าสุดเท่านี้

// ---------------------------------------------------------------------------
// git: อ่านอย่างเดียว — ตรงนี้คือด่านเดียวที่กันไม่ให้ปลั๊กอินไปแตะ repo จริง
// ---------------------------------------------------------------------------
// subcommand ที่ยอม: ไม่มีตัวไหนเขียน repo, ไม่มีตัวไหนแตะเน็ต (fetch/pull/push/clone
// ไม่อยู่ในรายการโดยตั้งใจ — ahead/behind จึงเทียบกับ origin เท่าที่ fetch ไว้ล่าสุด)
const GIT_READONLY = {
  "rev-parse": () => true,
  "log": () => true,
  "status": () => true,
  "rev-list": () => true,
  "remote": (rest) => rest.every((a) => a === "-v" || a === "show" || a === "--verbose"),
  "config": (rest) => rest[0] === "--get",
};

function gitAllowed(args) {
  const sub = String((args && args[0]) || "");
  const rule = Object.prototype.hasOwnProperty.call(GIT_READONLY, sub) ? GIT_READONLY[sub] : null;
  if (!rule) return false;
  return rule(args.slice(1));
}

// ---------------------------------------------------------------------------
// เวลา
// ---------------------------------------------------------------------------
function two(n) { return String(n).padStart(2, "0"); }

function timeText(ms) {
  if (!Number.isFinite(ms)) return null;
  const d = new Date(ms);
  return `${d.getFullYear()}-${two(d.getMonth() + 1)}-${two(d.getDate())} ${two(d.getHours())}:${two(d.getMinutes())}:${two(d.getSeconds())}`;
}

// "3 ชม. 12 นาที" — ใช้ทั้งบน feed และในพาเนล
function ageText(sec) {
  if (!Number.isFinite(sec) || sec < 0) return "—";
  const s = Math.floor(sec);
  if (s < 60) return `${s} วิ`;
  const m = Math.floor(s / 60);
  if (m < 60) return `${m} นาที`;
  const h = Math.floor(m / 60);
  if (h < 24) return m % 60 ? `${h} ชม. ${m % 60} นาที` : `${h} ชม.`;
  const d = Math.floor(h / 24);
  return h % 24 ? `${d} วัน ${h % 24} ชม.` : `${d} วัน`;
}

// รับได้ทั้ง "2026-09-20 20:33:20", ISO และ epoch ms — คืน null ถ้าอ่านไม่ออก
function parseWhen(raw) {
  const s = String(raw || "").trim();
  if (!s) return null;
  if (/^\d{10,16}$/.test(s)) {
    const n = Number(s);
    return Number.isFinite(n) ? (s.length <= 11 ? n * 1000 : n) : null;
  }
  // วันเวลาแบบเขียนมือถือว่าเป็น "เวลาเครื่องนี้" เสมอ — ปล่อยให้ Date.parse จัดการ
  // จะกลายเป็น UTC เงียบๆ แล้วเวลาเพี้ยนไปตาม timezone (ไทยเพี้ยน 7 ชม.)
  const m = s.match(/^(\d{4})-(\d{2})-(\d{2})(?:[ T](\d{2}):(\d{2})(?::(\d{2}))?)?$/);
  if (m) {
    const d = new Date(+m[1], +m[2] - 1, +m[3], +(m[4] || 0), +(m[5] || 0), +(m[6] || 0));
    return Number.isNaN(d.getTime()) ? null : d.getTime();
  }
  const t = Date.parse(s);
  return Number.isNaN(t) ? null : t;
}

// ---------------------------------------------------------------------------
// อ่าน args ของคำสั่ง: key=value + note= ที่กิน "ทั้งท้ายบรรทัด"
// ---------------------------------------------------------------------------
// note เป็นข้อความอิสระ (ไทยได้ เว้นวรรคได้ มี = ข้างในได้) จึงต้องตัดที่ note= แล้ว
// เอาที่เหลือทั้งหมด ไม่ใช่ split ด้วยช่องว่างแล้วหวังว่าจะพอดี
function parseArgs(raw) {
  const str = typeof raw === "string" ? raw : "";
  const out = { note: "" };
  let head = str;
  const m = str.match(/(^|\s)note=/);
  if (m) {
    head = str.slice(0, m.index);
    out.note = str.slice(m.index + m[0].length).trim().replace(/^(["'])([\s\S]*)\1$/, "$2").trim();
  }
  // at=2026-09-19 08:00:00 คือ "ค่าเดียวที่มีช่องว่าง" — เย็บวันกับเวลากลับเป็นโทเคน
  // เดียวก่อนตัด ไม่งั้นครึ่งหลังหลุดหายและเหลือแค่วันที่ (เวลาเพี้ยนแบบเงียบๆ)
  head = head.replace(/\b(at)=(\d{4}-\d{2}-\d{2})\s+(\d{2}:\d{2}(?::\d{2})?)/gi, "$1=$2T$3");
  for (const tok of head.trim().split(/\s+/).filter(Boolean)) {
    const eq = tok.indexOf("=");
    if (eq > 0) out[tok.slice(0, eq).toLowerCase()] = tok.slice(eq + 1).replace(/^(["'])([\s\S]*)\1$/, "$2");
  }
  return out;
}

function placeOk(v) { return /^\d{3,25}$/.test(String(v || "").trim()); }

// ---------------------------------------------------------------------------
// ledger: คำนวณของค้างฝั่ง Roblox
// ---------------------------------------------------------------------------
// pending ของ place = จำนวน saved ที่เกิด "หลัง" published ล่าสุด
// ถ้า place นั้นไม่เคย published เลย → saved ทุกครั้งนับเป็นค้างหมด
function summarize(entries) {
  const byPlace = new Map();
  for (const e of entries) {
    if (!e || !e.place) continue;
    if (!byPlace.has(e.place)) byPlace.set(e.place, []);
    byPlace.get(e.place).push(e);
  }
  const places = [];
  for (const [place, list] of byPlace) {
    const sorted = list.slice().sort((a, b) => a.at - b.at);
    const saves = sorted.filter((e) => e.kind === "saved");
    const pubs = sorted.filter((e) => e.kind === "published");
    const lastPub = pubs.length ? pubs[pubs.length - 1] : null;
    const pendingSaves = saves.filter((e) => !lastPub || e.at > lastPub.at);
    const lastSave = saves.length ? saves[saves.length - 1] : null;
    places.push({
      place,
      pending: pendingSaves.length,
      saves: saves.length,
      publishes: pubs.length,
      lastSave: lastSave ? publicEntry(lastSave) : null,
      lastPublish: lastPub ? publicEntry(lastPub) : null,
      pendingSince: pendingSaves.length ? publicEntry(pendingSaves[0]) : null,
      by: Array.from(new Set(pendingSaves.map((e) => e.by).filter(Boolean))),
    });
  }
  places.sort((a, b) => (b.pending - a.pending) || ((b.lastSave ? b.lastSave.at : 0) - (a.lastSave ? a.lastSave.at : 0)));
  const pendingPlaces = places.filter((p) => p.pending > 0);
  const oldest = pendingPlaces
    .map((p) => p.pendingSince)
    .filter(Boolean)
    .sort((a, b) => a.at - b.at)[0] || null;
  return {
    ok: true,
    places,
    entries: entries.length,
    pendingPlaces: pendingPlaces.length,
    pendingSaves: pendingPlaces.reduce((n, p) => n + p.pending, 0),
    oldestPending: oldest,
    pending: pendingPlaces.length > 0,
  };
}

function publicEntry(e) {
  return {
    id: e.id, kind: e.kind, place: e.place, by: e.by || null, note: e.note || "",
    at: e.at, atText: e.atText || timeText(e.at),
    ageSec: Math.max(0, Math.round((Date.now() - e.at) / 1000)),
    source: e.source || "cmd",
  };
}

// ---------------------------------------------------------------------------
// บรรทัดเดียวที่โพสต์ขึ้น feed ตอน boot
// ---------------------------------------------------------------------------
function feedLine(git, rob) {
  const bits = [];
  if (git && git.ok && git.pending) {
    const parts = [];
    if (git.dirty.total) parts.push(`${git.dirty.total} ไฟล์ค้าง (M ${git.dirty.modified} / ?? ${git.dirty.untracked})`);
    if (git.ahead) parts.push(`${git.ahead} commit ยังไม่ push`);
    const old = git.oldest ? ` เก่าสุด ${ageText(git.oldest.ageSec)}` : "";
    bits.push(`git ${git.branch}: ${parts.join(" + ")}${old}`);
  }
  if (rob && rob.pending) {
    const p = rob.places.find((x) => x.pending > 0);
    const more = rob.pendingPlaces > 1 ? ` (+${rob.pendingPlaces - 1} place)` : "";
    const since = p && p.pendingSince ? ` ค้างมา ${ageText(p.pendingSince.ageSec)}` : "";
    bits.push(`Roblox place ${p ? p.place : "?"} เซฟแล้วยังไม่ publish ${rob.pendingSaves} ครั้ง${since}${more}`);
  }
  if (!bits.length) return `[Ship] ส่งออกครบแล้ว — git สะอาดและทุก place publish หลังเซฟล่าสุดแล้ว`;
  return `[Ship] ยังไม่ได้ส่งออกจริง — ${bits.join(" · ")}`;
}

// ---------------------------------------------------------------------------
module.exports = (ctx) => {
  const dataDir = ctx.dataDir;
  const ledgerFile = path.join(dataDir, "ledger.json");
  const seedFile = path.join(String(ctx.pluginDir || ""), "seed", "ledger.seed.json");

  try { fs.mkdirSync(dataDir, { recursive: true }); } catch { /* ออฟฟิศสร้างให้อยู่แล้ว */ }

  const log = (msg) => { try { ctx.log(`[${PLUGIN_ID}] ${msg}`); } catch { /* ไม่มี log ก็ไม่เป็นไร */ } };
  const emit = (extra) => { try { ctx.broadcast({ type: "plugin.event", plugin: PLUGIN_ID, ...extra }); } catch { /* ไม่มีพาเนลเปิดอยู่ */ } };
  const feed = (line) => { try { ctx.feed(line, "main"); } catch { /* feed เงียบ กระดานยังถูก */ } };

  // ---- ledger storage -------------------------------------------------------
  function writeAtomic(file, obj) {
    const tmp = `${file}.${process.pid}.tmp`;
    fs.writeFileSync(tmp, JSON.stringify(obj, null, 2), "utf8");
    fs.renameSync(tmp, file);          // atomic บนไดรฟ์เดียวกัน: ไม่มีใครอ่านไฟล์ครึ่งใบ
  }

  function normEntry(e, i) {
    const at = Number.isFinite(e && e.at) ? e.at : parseWhen(e && (e.atText || e.at));
    if (!e || !e.place || (e.kind !== "saved" && e.kind !== "published") || !Number.isFinite(at)) return null;
    return {
      id: String(e.id || `sb_${at}_${i}`),
      kind: e.kind,
      place: String(e.place),
      by: e.by ? String(e.by) : null,
      note: e.note ? String(e.note) : "",
      at,
      atText: e.atText || timeText(at),
      source: e.source || "cmd",
    };
  }

  // ไม่มีสมุด → หยิบ seed ที่แถมมากับปลั๊กอินมาตั้งต้น (ของจริงวันที่ 2026-09-20)
  // seed ทำครั้งเดียวตอน data/ledger.json ยังไม่มี — การ copy ทับปลั๊กอินภายหลัง
  // จะไม่แตะ data/ จึงไม่มีทางเขียนทับสมุดที่ใช้งานจริง
  function loadLedger() {
    try {
      const raw = JSON.parse(fs.readFileSync(ledgerFile, "utf8"));
      const entries = (Array.isArray(raw.entries) ? raw.entries : []).map(normEntry).filter(Boolean);
      return { version: raw.version || 1, entries, seeded: !!raw.seeded };
    } catch (e) {
      if (!(e && e.code === "ENOENT")) log(`ledger อ่านไม่ได้ (${e && e.message}) — ตั้งต้นใหม่จาก seed`);
      let entries = [];
      let note = "empty";
      try {
        const seed = JSON.parse(fs.readFileSync(seedFile, "utf8"));
        entries = (Array.isArray(seed.entries) ? seed.entries : []).map(normEntry).filter(Boolean);
        note = seed.seed || "seed";
      } catch { /* ไม่มี seed ก็เริ่มจากสมุดเปล่า */ }
      const led = { version: 1, entries, seeded: true, seedNote: note };
      try { writeAtomic(ledgerFile, led); log(`สร้าง ledger ใหม่จาก seed: ${entries.length} รายการ`); }
      catch (err) { log(`เขียน ledger ไม่ได้: ${err && err.message}`); }
      return led;
    }
  }

  function saveLedger(led) {
    led.entries = led.entries.slice(-LEDGER_MAX);
    writeAtomic(ledgerFile, led);
  }

  function robloxStatus() {
    const led = loadLedger();
    const s = summarize(led.entries);
    s.file = ledgerFile;
    s.source = "ledger (ไม่มี Open Cloud key — ตัวเลขนี้เชื่อได้เท่าที่ agent จดเข้ามา)";
    return s;
  }

  // ---- git (read-only) ------------------------------------------------------
  function gitRun(args, opts) {
    if (!gitAllowed(args)) {
      // ด่านนี้ไม่ได้มีไว้สวย: ship-board เป็นกระดานอ่านอย่างเดียว การ commit/push/fetch
      // ต้องเป็นมนุษย์สั่งเองเสมอ
      throw new Error(`ship-board ไม่รัน git ${args[0]} — ปลั๊กอินนี้อ่านอย่างเดียว`);
    }
    return execFileSync("git", ["--no-pager", ...args], {
      cwd: (opts && opts.cwd) || repoRoot(),
      encoding: "utf8",
      timeout: GIT_TIMEOUT_MS,
      windowsHide: true,
      maxBuffer: 8 * 1024 * 1024,
      stdio: ["ignore", "pipe", "pipe"],
    });
  }

  function gitTry(args, opts) {
    try { return { ok: true, out: gitRun(args, opts).replace(/\r?\n$/, "") }; }
    catch (e) { return { ok: false, err: String((e && e.stderr) || (e && e.message) || e).trim().split("\n")[0] }; }
  }

  // root ของ repo = โฟลเดอร์ app/ (workspace อยู่ใต้มันหนึ่งชั้น)
  let cachedRoot = null;
  function repoRoot() {
    if (cachedRoot) return cachedRoot;
    const guess = path.resolve(String(ctx.workspace || process.cwd()), "..");
    cachedRoot = guess;
    try {
      const top = execFileSync("git", ["--no-pager", "rev-parse", "--show-toplevel"], {
        cwd: guess, encoding: "utf8", timeout: GIT_TIMEOUT_MS, windowsHide: true, stdio: ["ignore", "pipe", "pipe"],
      }).trim();
      if (top) cachedRoot = path.normalize(top);
    } catch { /* ไม่ใช่ repo → gitStatus() จะรายงานเอง */ }
    return cachedRoot;
  }

  // porcelain v1 -z: คั่นด้วย NUL ไม่มี quote — ชื่อไฟล์ไทย/มีช่องว่างจึงไม่เพี้ยน
  // (rename/copy กินอีกหนึ่งช่อง = path เดิม จึงต้องเดินด้วย index ไม่ใช่ map)
  function parseStatusZ(out) {
    const parts = String(out || "").split("\0").filter((s) => s.length);
    const files = [];
    for (let i = 0; i < parts.length; i++) {
      const rec = parts[i];
      if (rec.length < 4) continue;
      const code = rec.slice(0, 2);
      const p = rec.slice(3);
      let from = null;
      if (/[RC]/.test(code)) from = parts[++i] || null;
      if (code === "!!") continue;
      files.push({ code, path: p, from, kind: code === "??" ? "untracked" : "modified" });
    }
    return files;
  }

  function gitStatus(limit) {
    const root = repoRoot();
    const head = gitTry(["rev-parse", "--show-toplevel"]);
    if (!head.ok) {
      return { ok: false, repo: root, reason: "not-a-repo", why: head.err, pending: false,
        dirty: { modified: 0, untracked: 0, total: 0 }, files: [], branch: null, head: null, oldest: null,
        remote: null, upstream: null, ahead: 0, behind: 0 };
    }
    const branch = gitTry(["rev-parse", "--abbrev-ref", "HEAD"]);
    const logOut = gitTry(["log", "-1", "--format=%H%x1f%h%x1f%an%x1f%aI%x1f%s"]);
    let headInfo = null;
    if (logOut.ok && logOut.out) {
      const [hash, short, author, iso, subject] = logOut.out.split("\x1f");
      const at = Date.parse(iso);
      headInfo = { hash, short, author, at: Number.isFinite(at) ? at : null, atText: Number.isFinite(at) ? timeText(at) : iso,
        ageSec: Number.isFinite(at) ? Math.max(0, Math.round((Date.now() - at) / 1000)) : null, subject };
    }

    const st = gitTry(["status", "--porcelain=v1", "-z", "--untracked-files=normal"]);
    const files = st.ok ? parseStatusZ(st.out) : [];
    for (const f of files) {
      const rel = f.path.replace(/[\\/]+$/, "");
      try {
        const abs = path.join(root, rel);
        const s = fs.lstatSync(abs);
        f.dir = s.isDirectory();
        f.mtime = s.mtimeMs;
        f.mtimeText = timeText(s.mtimeMs);
        f.ageSec = Math.max(0, Math.round((Date.now() - s.mtimeMs) / 1000));
      } catch {
        // ไฟล์ที่ git บอกว่า deleted ย่อมไม่มี mtime — ไม่ใช่ข้อผิดพลาด
        f.dir = false; f.mtime = null; f.mtimeText = null; f.ageSec = null;
      }
    }
    const dated = files.filter((f) => Number.isFinite(f.mtime));
    const oldest = dated.length ? dated.reduce((a, b) => (a.mtime <= b.mtime ? a : b)) : null;
    const newest = dated.length ? dated.reduce((a, b) => (a.mtime >= b.mtime ? a : b)) : null;

    const modified = files.filter((f) => f.kind === "modified").length;
    const untracked = files.filter((f) => f.kind === "untracked").length;

    // remote / upstream / ahead-behind — เทียบกับ origin เท่าที่ fetch ไว้ล่าสุด
    // ปลั๊กอินไม่ fetch เอง (fetch ไม่อยู่ใน allowlist) จึงบอกไว้ตรงๆ ใน note
    const remoteName = gitTry(["remote"]);
    const names = remoteName.ok ? remoteName.out.split(/\r?\n/).filter(Boolean) : [];
    let remote = null;
    if (names.length) {
      const url = gitTry(["config", "--get", `remote.${names[0]}.url`]);
      remote = { name: names[0], url: url.ok ? url.out : null, all: names };
    }
    let upstream = null, ahead = 0, behind = 0, cmpNote = null;
    const up = gitTry(["rev-parse", "--abbrev-ref", "--symbolic-full-name", "@{upstream}"]);
    if (up.ok && up.out) {
      upstream = up.out;
      const counts = gitTry(["rev-list", "--left-right", "--count", `HEAD...${upstream}`]);
      if (counts.ok) {
        const [a, b] = counts.out.split(/\s+/).map((n) => Number(n) || 0);
        ahead = a; behind = b;
        cmpNote = "เทียบกับ origin ที่ fetch ไว้ล่าสุด — ปลั๊กอินไม่ fetch เอง";
      } else cmpNote = `เทียบ ahead/behind ไม่ได้: ${counts.err}`;
    } else cmpNote = remote ? "branch นี้ไม่มี upstream — ahead/behind เทียบไม่ได้" : "ไม่มี remote";

    const max = Number.isFinite(limit) && limit > 0 ? limit : FILES_DEFAULT;
    const shown = files.slice().sort((a, b) => (a.mtime || Infinity) - (b.mtime || Infinity));

    return {
      ok: true,
      repo: root,
      branch: branch.ok ? branch.out : null,
      head: headInfo,
      dirty: { modified, untracked, total: files.length },
      files: shown.slice(0, max).map((f) => ({ path: f.path, code: f.code, kind: f.kind, from: f.from,
        dir: f.dir, mtime: f.mtime, mtimeText: f.mtimeText, ageSec: f.ageSec })),
      filesTruncated: Math.max(0, files.length - max),
      oldest: oldest ? { path: oldest.path, code: oldest.code, kind: oldest.kind, mtime: oldest.mtime, mtimeText: oldest.mtimeText, ageSec: oldest.ageSec } : null,
      newest: newest ? { path: newest.path, mtimeText: newest.mtimeText, ageSec: newest.ageSec } : null,
      remote, upstream, ahead, behind, compareNote: cmpNote,
      statusError: st.ok ? null : st.err,
      pending: files.length > 0 || ahead > 0,
      readOnly: "อ่านอย่างเดียว: ปลั๊กอินนี้ไม่รัน commit / push / fetch / publish",
    };
  }

  // ---- คำสั่ง ---------------------------------------------------------------
  function statusCmd() {
    const git = gitStatus(FILES_IN_STATUS);
    const rob = robloxStatus();
    return {
      ok: true,
      version: (ctx.manifest && ctx.manifest.version) || "?",
      at: Date.now(),
      atText: timeText(Date.now()),
      pending: !!(git.pending || rob.pending),
      line: feedLine(git, rob),
      git: { ...git, files: git.files, note: `โชว์ไฟล์เก่าสุด ${git.files.length}/${git.dirty.total} — ดูครบด้วยคำสั่ง git` },
      roblox: rob,
    };
  }

  function recordCmd(kind, argStr, payload) {
    const a = parseArgs(argStr);
    const place = String(a.place || (payload && payload.place) || "").trim();
    const by = String(a.by || (payload && payload.by) || "").trim();
    const note = String(a.note || (payload && payload.note) || "").trim();
    if (!placeOk(place)) return { ok: false, msg: `place ไม่ถูกต้อง: "${place || "(ว่าง)"}" — ต้องเป็นตัวเลข place id เช่น place=136109169657302` };
    if (!by) return { ok: false, msg: "ขาด by=<agent id> — ต้องรู้ว่าใครเป็นคนทำ" };
    let at = Date.now();
    if (a.at || (payload && payload.at)) {
      const parsed = parseWhen(a.at || (payload && payload.at));
      if (!Number.isFinite(parsed)) return { ok: false, msg: `at อ่านไม่ออก: "${a.at}" — ใช้ "YYYY-MM-DD HH:MM:SS" หรือ ISO` };
      at = parsed;
    }
    const led = loadLedger();
    const entry = normEntry({ id: `sb_${at}_${Math.random().toString(36).slice(2, 7)}`, kind, place, by, note, at, source: "cmd" }, led.entries.length);
    led.entries.push(entry);
    led.entries.sort((x, y) => x.at - y.at);
    saveLedger(led);
    const rob = summarize(led.entries);
    const p = rob.places.find((x) => x.place === place) || null;
    log(`${kind} place=${place} by=${by} → ค้าง ${p ? p.pending : 0}`);
    emit({ action: kind, place, pending: p ? p.pending : 0 });
    return { ok: true, recorded: publicEntry(entry), place: p, pendingSaves: rob.pendingSaves, file: ledgerFile,
      msg: kind === "saved"
        ? `จดแล้ว: place ${place} เซฟโดย ${by} — ตอนนี้ค้าง ${p ? p.pending : 0} ครั้งที่ยังไม่ publish`
        : `จดแล้ว: place ${place} publish โดย ${by} — ตัวนับค้างกลับเป็น ${p ? p.pending : 0}` };
  }

  function historyCmd(argStr) {
    const a = parseArgs(argStr);
    const limit = Math.max(1, Math.min(500, Number(a.limit) || 30));
    const led = loadLedger();
    let rows = led.entries.slice().sort((x, y) => y.at - x.at);
    if (a.place) rows = rows.filter((e) => e.place === String(a.place).trim());
    if (a.kind) rows = rows.filter((e) => e.kind === String(a.kind).trim());
    return { ok: true, total: led.entries.length, matched: rows.length, limit,
      entries: rows.slice(0, limit).map(publicEntry), file: ledgerFile };
  }

  function gitCmd(argStr) {
    const a = parseArgs(argStr);
    const n = Number(a.files);
    return gitStatus(Number.isFinite(n) && n > 0 ? n : FILES_DEFAULT);
  }

  // ---- boot: มีของค้างค่อยพูด ------------------------------------------------
  // factory นี้ถูกเรียกทุก daemon boot และทุก /plugins/reload — พูดในรอบถัดไป (tick)
  // เพราะตอนนี้ daemon ยังต่อ feed/websocket ไม่เสร็จ
  let bootSummary = null;
  try { bootSummary = { git: gitStatus(FILES_IN_STATUS), roblox: robloxStatus() }; }
  catch (e) { log(`boot อ่านสถานะไม่ได้: ${e && e.message}`); }
  setTimeout(() => {
    try {
      if (!bootSummary) return;
      const pending = !!(bootSummary.git.pending || bootSummary.roblox.pending);
      const line = feedLine(bootSummary.git, bootSummary.roblox);
      log(`boot: ${line}`);
      emit({ action: "boot", pending, line });
      if (pending) feed(line);          // ไม่มีของค้าง = ไม่รบกวน feed
    } catch (e) { log(`boot announce ล้มเหลว: ${e && e.message}`); }
  }, 0);

  return {
    onCommand(cmd, args, reply, payload) {
      const argStr = typeof args === "string" ? args
        : args && typeof args === "object" ? String(args.args || "")
        : "";
      try {
        if (cmd === "status") return reply(statusCmd());
        if (cmd === "git") return reply(gitCmd(argStr));
        if (cmd === "saved") return reply(recordCmd("saved", argStr, payload));
        if (cmd === "published") return reply(recordCmd("published", argStr, payload));
        if (cmd === "history") return reply(historyCmd(argStr));
        return reply({ ok: false, msg: `unknown command: ${cmd} (status | git | saved | published | history)` });
      } catch (e) {
        return reply({ ok: false, msg: String((e && e.message) || e) });
      }
    },

    routes: {
      // พาเนลเรียกอันเดียวจบ: สองฝั่ง + ledger ล่าสุด
      state(req, res) {
        let body;
        try {
          const s = statusCmd();
          body = { ...s, git: gitCmd("files=200"), history: historyCmd("limit=40").entries };
        } catch (e) {
          body = { ok: false, msg: String((e && e.message) || e) };
        }
        res.writeHead(200, { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" });
        res.end(JSON.stringify(body));
      },
    },
  };
};

// เปิดไว้ให้ tests/ship-board-proof.js เรียกส่วนที่บริสุทธิ์ได้โดยไม่ต้องมี daemon
module.exports._internals = {
  GIT_READONLY, gitAllowed, parseArgs, parseWhen, summarize, feedLine, timeText, ageText, placeOk, publicEntry,
};
