"use strict";
// 📒 Decision Ledger — เครื่องยนต์ล้วน (ไม่รู้จัก daemon, ไม่รู้จัก HTTP)
//
// ทุกกฎในสเปก (docs/spec.md §2 §4) อยู่ในไฟล์นี้ไฟล์เดียว เพื่อให้ tests รันได้
// โดยไม่ต้องมี daemon ขึ้น: index.js แค่ต่อสายจาก ctx → createStore() แล้วเอาผล
// ไปตอบ /cmd กับ routes
//
// กฎเหล็ก: ไม่ลบ record ไม่มีคำสั่งย้อนกลับเป็น pending-ceo และเขียนไฟล์แบบ
// atomic (temp + rename) เสมอ

const fs = require("fs");
const path = require("path");

const STATUSES = ["pending-ceo", "approved", "closed-no-repropose"];
const DECIDED = ["approved", "closed-no-repropose"];
const EV_TYPES = ["file", "commit", "chat", "card"];
const CLOSED = "closed-no-repropose";
const DUP_MSG = "already closed, do not repropose";

// ลำดับกลุ่มของ list() — pending อยู่บนสุดเสมอ (มันคือของที่ค้างบนโต๊ะ CEO)
const GROUP_ORDER = { "pending-ceo": 0, approved: 1, "closed-no-repropose": 2 };

// --------------------------------------------------------------------------
// อ่าน args: รับได้ทั้ง object (JSON body) และสตริง key=value
// --------------------------------------------------------------------------
// คีย์ทั้งหมดที่คำสั่งของปลั๊กอินรู้จัก (plugin.json ประกาศไว้เท่านี้) — ใช้เป็น
// "เส้นขอบของค่า" ตอนแยก key=value
//
// ถ้าไม่จำกัดรายชื่อ คำที่บังเอิญเป็น word= กลางข้อความอิสระจะถูกอ่านเป็นคีย์ใหม่
// แล้ว title ขาดกลางทาง — เคสจริง dl-024 "…listener ครบ, MaterialDrops=0 —
// ขอ CEO กดด้วยมือ…" ถูกตัดเหลือ "…listener ครบ" เพราะ MaterialDrops= ถูกนับเป็นคีย์
const KV_KEYS = [
  "id", "project", "title", "status", "by", "proposedby", "notes", "note",
  "evidence", "supersedes", "at", "type", "ref", "open",
];

// ค่าของ key หนึ่งกินไปจนถึง key ถัดไป (หรือจบสตริง) เพราะ project/title/note
// เป็นข้อความอิสระที่มีช่องว่างได้ — "project=Backup Sweep" ต้องไม่ขาดเป็น "Backup"
// keys: ระบุรายชื่อคีย์เองได้ (ไว้เทส/ใช้ซ้ำ) ไม่ระบุ = KV_KEYS
function parseKv(raw, keys) {
  const s = String(raw == null ? "" : raw);
  const known = new Set((keys || KV_KEYS).map((k) => String(k).toLowerCase()));
  const re = /(?:^|[\s,])([A-Za-z][\w-]*)\s*=/g;
  const hits = [];
  let m;
  while ((m = re.exec(s))) {
    const key = m[1].toLowerCase();
    if (!known.has(key)) continue;   // word= ที่ไม่ใช่คีย์จริง = ส่วนหนึ่งของค่าก่อนหน้า
    hits.push({ key, from: m.index + m[0].length, at: m.index });
  }
  const out = {};
  if (!hits.length) {
    const bare = s.trim();
    if (bare) out._ = bare;
    return out;
  }
  hits.forEach((h, i) => {
    const end = i + 1 < hits.length ? hits[i + 1].at : s.length;
    let v = s.slice(h.from, end).trim().replace(/,+$/, "").trim();
    v = v.replace(/^(["'])([\s\S]*)\1$/, "$2");
    out[h.key] = v;
  });
  return out;
}

function parseArgs(raw, payload) {
  const out = {};
  if (raw && typeof raw === "object" && !Array.isArray(raw)) Object.assign(out, raw);
  else if (typeof raw === "string") Object.assign(out, parseKv(raw));
  // เผื่อ agent ยิงฟิลด์มาที่ระดับบนสุดของ body เลย ({cmd:"add", title:"…"})
  if (payload && typeof payload === "object") {
    for (const k of Object.keys(payload)) {
      if (k === "cmd" || k === "args") continue;
      if (out[k] === undefined) out[k] = payload[k];
    }
  }
  return out;
}

// evidence รับได้ 3 แบบ: array ของ {type,ref} · "file:memory/main.md:84" ·
// หลายชิ้นคั่นด้วย | หรือ ;  (ไม่ใช้ , เพราะ ref มี , ได้ และ , เป็นตัวคั่น key)
function parseEvidence(v) {
  if (v == null || v === "") return [];
  const arr = Array.isArray(v) ? v : String(v).split(/\s*[|;]\s*/);
  const out = [];
  for (const it of arr) {
    if (!it) continue;
    if (typeof it === "object") {
      if (it.type && it.ref) out.push({ type: String(it.type), ref: String(it.ref) });
      continue;
    }
    const s = String(it).trim();
    if (!s) continue;
    const i = s.indexOf(":");
    if (i > 0) {
      const t = s.slice(0, i).trim().toLowerCase();
      if (EV_TYPES.includes(t)) { out.push({ type: t, ref: s.slice(i + 1).trim() }); continue; }
    }
    out.push({ type: "file", ref: s });     // ไม่ระบุชนิด → ถือเป็น path ไฟล์
  }
  return out.filter((e) => e.ref);
}

function normTitle(t) { return String(t == null ? "" : t).trim().toLowerCase(); }

function isoDate(ms) {
  const d = new Date(ms);
  const p = (n) => String(n).padStart(2, "0");
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}`;
}

// M2b (Owner Desk สเปก §4.3): เวลาเต็มเป็น epoch ms — ไม่ใช่จำนวนจำกัด = null
// record เก่าไม่มีฟิลด์นี้ → null เสมอ (ไม่ backfill, ไม่เดาเวลาย้อนหลัง)
function msOrNull(v) {
  return typeof v === "number" && Number.isFinite(v) ? v : null;
}

// record ที่อ่านจากไฟล์อาจมาจากมือคน — เติมฟิลด์ที่สเปกบอกว่า "ห้ามหาย" ให้ครบ
// ฟิลด์ที่ไม่ประกาศที่นี่จะหายตอน load/save ถัดไป — proposedAt/decidedAtMs จึงต้องอยู่ในนี้
function normRecord(r) {
  if (!r || typeof r !== "object") return null;
  const id = String(r.id || "").trim();
  if (!id) return null;
  const status = STATUSES.includes(r.status) ? r.status : "pending-ceo";
  return {
    id,
    project: String(r.project == null ? "" : r.project),
    title: String(r.title == null ? "" : r.title),
    status,
    proposedBy: String(r.proposedBy == null ? "" : r.proposedBy),
    decidedBy: r.decidedBy == null ? null : String(r.decidedBy),
    decidedAt: r.decidedAt == null ? null : String(r.decidedAt),
    evidence: parseEvidence(r.evidence),
    notes: String(r.notes == null ? "" : r.notes),
    supersedes: Array.isArray(r.supersedes) ? r.supersedes.map(String) : [],
    proposedAt: msOrNull(r.proposedAt),
    decidedAtMs: msOrNull(r.decidedAtMs),
  };
}

function writeAtomic(file, obj) {
  const tmp = `${file}.${process.pid}.tmp`;
  fs.writeFileSync(tmp, JSON.stringify(obj, null, 2), "utf8");
  fs.renameSync(tmp, file);   // atomic บนไดรฟ์เดียวกัน — ไม่มีใครอ่านสมุดครึ่งใบ
}

function readJson(file) { return JSON.parse(fs.readFileSync(file, "utf8")); }

function recordsOf(raw) {
  if (Array.isArray(raw)) return raw;
  if (raw && Array.isArray(raw.records)) return raw.records;
  if (raw && Array.isArray(raw.entries)) return raw.entries;
  return [];
}

// --------------------------------------------------------------------------
// store
// --------------------------------------------------------------------------
// opts: { dataDir, seedFiles:[path], now:()=>ms, log:(msg)=>{} }
function createStore(opts) {
  const o = opts || {};
  const dataDir = o.dataDir;
  const ledgerFile = path.join(dataDir, "ledger.json");
  const seedFiles = (o.seedFiles || []).filter(Boolean);
  const now = typeof o.now === "function" ? o.now : () => Date.now();
  const log = typeof o.log === "function" ? o.log : () => {};

  try { fs.mkdirSync(dataDir, { recursive: true }); } catch { /* มีอยู่แล้วก็ดี */ }

  // ไม่มีสมุด → คัดลอก seed มาเป็นสมุดตั้งต้น (ทำครั้งเดียว: การ deploy ทับ
  // ปลั๊กอินภายหลังไม่แตะ data/ จึงไม่มีทางเขียนทับสมุดที่ใช้งานจริง)
  function load() {
    try {
      const raw = readJson(ledgerFile);
      return { records: recordsOf(raw).map(normRecord).filter(Boolean), seeded: !!(raw && raw.seeded), seededFrom: (raw && raw.seededFrom) || null };
    } catch (e) {
      if (!(e && e.code === "ENOENT")) log(`ledger อ่านไม่ได้ (${e && e.message}) — ตั้งต้นใหม่จาก seed`);
      let records = [];
      let from = null;
      for (const f of seedFiles) {
        try { records = recordsOf(readJson(f)).map(normRecord).filter(Boolean); from = f; break; }
        catch { /* ลองไฟล์ถัดไป */ }
      }
      const led = { version: 1, seeded: true, seededFrom: from, records };
      try { writeAtomic(ledgerFile, led); log(`สร้าง ledger จาก seed: ${records.length} รายการ`); }
      catch (err) { log(`เขียน ledger ไม่ได้: ${err && err.message}`); }
      return led;
    }
  }

  function save(records) {
    const cur = (() => { try { return readJson(ledgerFile); } catch { return {}; } })();
    writeAtomic(ledgerFile, { version: 1, seeded: cur.seeded !== false, seededFrom: cur.seededFrom || null, records });
  }

  function nextId(records) {
    let max = 0;
    for (const r of records) {
      const m = /^dl-0*(\d+)/.exec(r.id);
      if (m) max = Math.max(max, Number(m[1]));
    }
    return `dl-${String(max + 1).padStart(3, "0")}`;
  }

  // --- list ---------------------------------------------------------------
  function list(args) {
    const a = args || {};
    const records = load().records;
    const wantStatus = a.status ? String(a.status).trim() : "";
    if (wantStatus && !STATUSES.includes(wantStatus)) {
      return { ok: false, httpStatus: 400, msg: `unknown status: ${wantStatus} (${STATUSES.join(" | ")})` };
    }
    const wantProject = a.project == null || a.project === "" ? null : String(a.project);
    const rows = records
      .map((r, i) => ({ r, i }))
      .filter(({ r }) => (!wantStatus || r.status === wantStatus))
      .filter(({ r }) => (wantProject === null || r.project === wantProject))   // case-sensitive ตามสเปก §4
      .sort((x, y) => {
        const g = GROUP_ORDER[x.r.status] - GROUP_ORDER[y.r.status];
        if (g) return g;
        if (x.r.status === "pending-ceo") return x.i - y.i;            // insertion order
        const dx = Date.parse(x.r.decidedAt || "") || 0;
        const dy = Date.parse(y.r.decidedAt || "") || 0;
        return (dy - dx) || (x.i - y.i);                              // decidedAt ใหม่สุดก่อน
      })
      .map(({ r }) => r);
    return {
      ok: true,
      count: rows.length,
      total: records.length,
      filter: { status: wantStatus || null, project: wantProject },
      projects: Array.from(new Set(records.map((r) => r.project).filter(Boolean))).sort(),
      records: rows,
    };
  }

  // --- add ---------------------------------------------------------------
  function add(args) {
    const a = args || {};
    const title = String(a.title == null ? "" : a.title).trim();
    const project = String(a.project == null ? "" : a.project).trim();
    if (!title) return { ok: false, httpStatus: 400, msg: "add needs title=" };
    if (!project) return { ok: false, httpStatus: 400, msg: "add needs project=" };
    // สเปก §2: evidence อย่างน้อย 1 ชิ้น — record ที่ไม่มีหลักฐานพิสูจน์ย้อนหลังไม่ได้
    // สมุดเล่มนี้เป็นสมุดหลักฐาน ไม่ใช่ to-do list (test-plan #8b)
    // ตรวจอินพุตให้ครบก่อน (400) แล้วค่อยถึงกฎเรื่องซ้ำ (409) ตามลำดับ HTTP ปกติ
    const evidence = parseEvidence(a.evidence);
    if (!evidence.length) {
      return { ok: false, httpStatus: 400, msg: "add needs evidence= (at least one {type,ref}) — spec §2: a ledger record with no proof can't be checked later" };
    }

    const records = load().records;
    // กฎ 409: เทียบ title (trim + case-insensitive) กับทุก record ที่ปิดแล้ว
    const clash = records.find((r) => r.status === CLOSED && normTitle(r.title) === normTitle(title));
    if (clash) return { ok: false, httpStatus: 409, msg: DUP_MSG, id: clash.id, title: clash.title, project: clash.project, notes: clash.notes };

    const rec = {
      id: nextId(records),
      project,
      title,
      status: "pending-ceo",
      // parseKv ลดรูปคีย์เป็นตัวพิมพ์เล็ก — "proposedBy=" จากสตริง args จึงมาเป็น
      // proposedby ต้องรับทั้งสองทรง ไม่งั้นชื่อคนเสนอหายเงียบ
      proposedBy: String(a.proposedBy || a.proposedby || a.by || "").trim(),
      decidedBy: null,
      decidedAt: null,
      evidence,
      notes: String(a.notes == null ? "" : a.notes),
      supersedes: Array.isArray(a.supersedes) ? a.supersedes.map(String) : [],
      // M2b §4.1: เวลาเข้าสมุดประทับโดยเซิร์ฟเวอร์ — a.proposedAt จากผู้เรียกถูกเมิน
      proposedAt: now(),
      decidedAtMs: null,
    };
    records.push(rec);
    save(records);
    return { ok: true, httpStatus: 200, id: rec.id, record: rec };
  }

  // --- decide ------------------------------------------------------------
  function decide(args) {
    const a = args || {};
    const id = String(a.id == null ? "" : a.id).trim();
    const status = String(a.status == null ? "" : a.status).trim();
    const by = String(a.by == null ? "" : a.by).trim();
    if (!id) return { ok: false, httpStatus: 400, msg: "decide needs id=" };
    if (!DECIDED.includes(status)) return { ok: false, httpStatus: 400, msg: `decide needs status=${DECIDED.join(" | ")} (decide is not an undo — no command moves a record back to pending-ceo)` };
    if (!by) return { ok: false, httpStatus: 400, msg: "decide needs by=" };

    const records = load().records;
    const rec = records.find((r) => r.id === id);
    if (!rec) return { ok: false, httpStatus: 404, msg: `no such record: ${id}` };
    if (rec.status !== "pending-ceo") {
      return { ok: false, httpStatus: 409, msg: `already decided: ${id} is ${rec.status} (decidedBy ${rec.decidedBy || "?"} ${rec.decidedAt || "?"}) — decide is not an undo`, id: rec.id, record: rec };
    }
    rec.status = status;
    rec.decidedBy = by;
    rec.decidedAt = a.at ? String(a.at) : isoDate(now());
    // M2b §4.2: decidedAt (วันที่) ยังรับ at= ตามเดิม แต่ decidedAtMs เมิน at= เสมอ
    rec.decidedAtMs = now();
    const extra = parseEvidence(a.evidence);
    if (extra.length) rec.evidence = rec.evidence.concat(extra);   // ต่อท้าย ไม่ทับของเดิม
    if (a.note) rec.notes = rec.notes ? `${rec.notes} · ${String(a.note).trim()}` : String(a.note).trim();
    save(records);
    return { ok: true, httpStatus: 200, id: rec.id, record: rec };
  }

  // --- close (sugar ของ decide + ต่อ note) -------------------------------
  function close(args) {
    const a = args || {};
    return decide({ ...a, status: CLOSED, note: a.note });
  }

  // --- status ------------------------------------------------------------
  function status() {
    const records = load().records;
    const counts = { "pending-ceo": 0, approved: 0, "closed-no-repropose": 0 };
    for (const r of records) counts[r.status] = (counts[r.status] || 0) + 1;
    return {
      ok: true,
      httpStatus: 200,
      counts,
      total: records.length,
      ledgerFile,
      pending: records
        .filter((r) => r.status === "pending-ceo")
        .map((r) => ({ id: r.id, project: r.project, title: r.title })),   // id+project+title เท่านั้น
    };
  }

  return { list, add, decide, close, status, load, save, ledgerFile, nextId };
}

module.exports = {
  createStore, parseArgs, parseKv, parseEvidence, normTitle, normRecord,
  writeAtomic, isoDate, STATUSES, DECIDED, EV_TYPES, CLOSED, DUP_MSG, KV_KEYS,
};
