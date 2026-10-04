"use strict";
// 🧾 route รับหลักฐาน POST /plugin/owner-desk/evidence (สเปก M1 §3)
//
// ลำดับด่านตายตัว: 413 → 400 (รูปทรง) → 400 (ชื่อ place/repo) → 503/422/409 ตามด่าน
// ของ kind → เขียน → 201 · receivedAt = now() ตอนเริ่มจัดการ ใช้ค่าเดียวตลอดคำขอ
// ล้มด่านไหนก็ "ไม่เขียนอะไรลงดิสก์" — การเขียนมีจุดเดียวคือ commit() ท้ายไฟล์นี้
//
// I/O ทุกอย่างฉีดเข้ามา (history, git, forward, now, rand) เพื่อให้เทสรันได้โดยไม่มี
// daemon / Studio — ไฟล์ log/artifact อ่านจากดิสก์จริงผ่าน fs เพราะเทสใช้โฟลเดอร์ชั่วคราว

const fs = require("fs");
const path = require("path");
const F = require("./facts");
const { isHash } = require("./git");

const KINDS = ["played", "published", "committed", "baseline"];
const TIME_KEYS = ["at", "receivedAt", "savedAt", "publishedAt", "time", "timestamp"];

const out = (status, body) => ({ status, body });
const bad = (field, msg) => out(400, { ok: false, code: "bad-field", field, msg: msg || `bad or missing field: ${field}` });
const reject = (code, detail) => out(422, { ok: false, code, detail: detail || null });
const unavailable = (source, detail) => out(503, { ok: false, code: "verify-source-unavailable", source, detail: detail || null });

const isStr = (v) => typeof v === "string" && v.trim() !== "";
const isInt = (v) => Number.isInteger(v) && v >= 0;
const isMs = (v) => Number.isInteger(v) && v > 0;
// by/session ถูกต่อเข้า args ของ ship-board ที่ตัดคำด้วยช่องว่าง — ห้ามมีช่องว่าง/= (กัน "by=x at=…" ประทับเวลาย้อนหลัง)
const isId = (v) => typeof v === "string" && /^[A-Za-z0-9._-]{1,40}$/.test(v);

// path ปลายทางต้องอยู่ใต้ root (เทียบหลัง resolve / realpath แล้ว) — case-insensitive บน Windows
function under(root, p) {
  const norm = (s) => (process.platform === "win32" ? s.toLowerCase() : s);
  const r = norm(path.resolve(root)) + path.sep;
  return norm(path.resolve(p)).startsWith(r);
}

// opts: { cfg, dataDir, workspace, now, rand, history(place)→Promise<{ok,runs,reason}>,
//         git: createGit(), forward(row)→Promise<{ok,msg}>, broadcast(evt), log }
function createEvidence(opts) {
  const o = opts || {};
  const cfg = o.cfg;
  const T = cfg.timings;
  const L = cfg.limits;
  const now = o.now || (() => Date.now());
  const rand = o.rand || (() => Math.random().toString(36).slice(2, 7).padEnd(5, "0"));
  const log = o.log || (() => {});
  const file = path.join(o.dataDir, "evidence.jsonl");
  const workspace = path.resolve(o.workspace);

  // ---------------------------------------------------------------- store
  // อ่านทั้งไฟล์ทุกครั้ง (append-only, เล็ก) — ไม่มีไฟล์ = ยังไม่มีหลักฐาน ไม่ใช่ล่ม
  function readRows() {
    let text;
    try { text = fs.readFileSync(file, "utf8"); }
    catch (e) {
      if (e && e.code === "ENOENT") return { ok: true, rows: [], all: [] };
      return { ok: false, reason: String((e && e.code) || (e && e.message) || e) };
    }
    const all = [];
    for (const line of text.split(/\r?\n/)) {
      if (!line.trim()) continue;
      try { all.push(JSON.parse(line)); } catch { /* แถวเสียแถวเดียวไม่ทำให้ทั้งไฟล์ล่ม */ }
    }
    return { ok: true, rows: all.filter((r) => KINDS.includes(r.kind)), all };
  }

  // จุดเขียนจุดเดียว: ต่อท้าย jsonl → ใบรับ wx (ไม่ทับ) → broadcast
  function commit(row) {
    fs.mkdirSync(o.dataDir, { recursive: true });
    fs.appendFileSync(file, JSON.stringify(row) + "\n", "utf8");
    const warnings = [];
    try {
      fs.mkdirSync(cfg.receiptsDir, { recursive: true });
      fs.writeFileSync(path.join(cfg.receiptsDir, `${row.evId}.json`), JSON.stringify(row, null, 2), { encoding: "utf8", flag: "wx" });
    } catch (e) { warnings.push(`receipt-not-written: ${(e && e.code) || (e && e.message)}`); log(`ใบรับ ${row.evId} เขียนไม่ได้: ${e && e.message}`); }
    try { o.broadcast && o.broadcast({ type: "owner-desk.evidence", evId: row.evId, kind: row.kind, place: row.place || null, repo: row.repo || null }); } catch { /* ไม่มีใครฟังก็ได้ */ }
    return warnings;
  }

  function appendForward(evId, res, at) {
    try { fs.appendFileSync(file, JSON.stringify({ kind: "forward", of: evId, at, ok: !!res.ok, msg: res.msg || null }) + "\n", "utf8"); }
    catch (e) { log(`จดผลส่งต่อ ${evId} ไม่ได้: ${e && e.message}`); }
  }

  // คิวเดียวทั้งปลั๊กอิน — คำขอซ้อนกัน 2 อันจะไม่ผ่านด่าน "ซ้ำ" พร้อมกัน
  let chain = Promise.resolve();
  function serial(fn) {
    const p = chain.then(fn, fn);
    chain = p.then(() => {}, () => {});
    return p;
  }

  // ---------------------------------------------------------------- shape (400)
  function shape(b) {
    if (!b || typeof b !== "object" || Array.isArray(b)) return out(400, { ok: false, code: "bad-json", msg: "body must be a JSON object" });
    for (const k of TIME_KEYS) {
      if (Object.prototype.hasOwnProperty.call(b, k)) return out(400, { ok: false, code: "server-stamps-time", field: k, msg: `do not send ${k}= — the server stamps receivedAt itself` });
    }
    if (!KINDS.includes(b.kind)) return bad("kind", `kind must be one of ${KINDS.join("|")}`);
    if (!isId(b.by)) return bad("by", "by must match [A-Za-z0-9._-]{1,40}");
    if (!isId(b.session)) return bad("session", "session must match [A-Za-z0-9._-]{1,40}");
    if (b.card != null && typeof b.card !== "string") return bad("card");
    if (b.kind === "committed") {
      if (!isStr(b.repo)) return bad("repo");
      if (!isHash(b.hash)) return bad("hash", "hash must be 40 lowercase hex (checked before any git call)");
      const c = b.covers;
      if (!c || typeof c !== "object" || Array.isArray(c)) return bad("covers");
      const keys = Object.keys(c);
      if (keys.length !== 1 || !["publishedId", "saveRunId"].includes(keys[0]) || !isStr(c[keys[0]])) return bad("covers", "covers must have exactly one key: publishedId or saveRunId");
      return null;
    }
    if (!isStr(b.place)) return bad("place");
    if (b.kind === "played") {
      if (!isStr(b.saveRunId)) return bad("saveRunId");
      if (!["pass", "fail"].includes(b.result)) return bad("result", "result must be pass|fail");
      if (!isInt(b.passed)) return bad("passed");
      if (!isInt(b.total)) return bad("total");
      if (!isStr(b.artifact)) return bad("artifact");
      if (typeof b.artifactSha256 !== "string" || !/^[0-9a-f]{64}$/i.test(b.artifactSha256)) return bad("artifactSha256");
      if (!isMs(b.startedAt)) return bad("startedAt");
      if (!isMs(b.endedAt)) return bad("endedAt");
      if (b.harness != null && typeof b.harness !== "string") return bad("harness");
      return null;
    }
    // published / baseline
    if (!isStr(b.logFile)) return bad("logFile");
    if (!isStr(b.publishedLine)) return bad("publishedLine");
    if (b.version != null && typeof b.version !== "string" && typeof b.version !== "number") return bad("version");
    return null;
  }

  // ---------------------------------------------------------------- shared gates
  async function proven(place) {
    let h;
    try { h = await o.history(place); } catch (e) { h = { ok: false, reason: String((e && e.message) || e) }; }
    if (!h || !h.ok) return { down: unavailable("studio-save-guard history", h && h.reason) };
    return { saves: F.provenSaves(h.runs, place), all: F.provenSaves(h.runs, null) };
  }

  // ด่าน 1–4 + 6 + 9 ของ §3.2 (ใช้ทั้ง published และ baseline)
  async function checkLogLine(b, receivedAt, rows, isBaseline) {
    // 1. อยู่ใต้โฟลเดอร์ log จริง (lexical ก่อน แล้ว realpath กัน symlink) + ชื่อไฟล์
    let logDirReal;
    try { logDirReal = fs.realpathSync(cfg.logDir); }
    catch (e) { return { fail: unavailable("roblox-log-dir", (e && e.code) || String(e)) }; }
    const given = path.resolve(b.logFile);
    if (!under(cfg.logDir, given) && !under(logDirReal, given)) return { fail: reject("logfile-outside-dir", given) };
    if (!F.LOG_NAME_RE.test(path.basename(given))) return { fail: reject("logfile-bad-name", path.basename(given)) };
    // 2. มีไฟล์จริงไหม (ENOENT = 422, อื่นๆ = 503)
    let real;
    try { real = fs.realpathSync(given); }
    catch (e) { return { fail: e && e.code === "ENOENT" ? reject("logfile-missing", given) : unavailable("roblox-log-file", e && e.code) }; }
    if (!under(logDirReal, real)) return { fail: reject("logfile-outside-dir", real) };
    let tail;
    try {
      const st = fs.statSync(real);
      const len = Math.min(st.size, L.LOG_TAIL_BYTES);
      const fd = fs.openSync(real, "r");
      try {
        const buf = Buffer.alloc(len);
        fs.readSync(fd, buf, 0, len, st.size - len);
        tail = buf.toString("utf8");
      } finally { fs.closeSync(fd); }
    } catch (e) { return { fail: e && e.code === "ENOENT" ? reject("logfile-missing", real) : unavailable("roblox-log-file", e && e.code) }; }
    // 3. รูปทรงบรรทัด (บรรทัดเดียว + เวลา ISO Z นำหน้า + ชื่อ place บังคับ)
    const line = b.publishedLine;
    const m = F.PUBLISHED_RE.exec(line);
    const lineAt = F.lineTime(line);
    if (/[\r\n]/.test(line) || !m || lineAt == null) return { fail: reject("line-bad-format", "need: <ISO Z>,…[FLog::CreatorOutput] Published new changes in \"<place name>\" to Roblox.") };
    // 4. ตรงทุกตัวอักษร = เท่ากับบรรทัดใดบรรทัดหนึ่งทั้งบรรทัด (ไม่ใช่แค่ substring)
    const lines = tail.split(/\r?\n/);
    const idx = lines.lastIndexOf(line);
    if (idx < 0) return { fail: reject("line-not-in-file", path.basename(real)) };
    // 5. หน้าต่างเวลา (baseline ใช้แค่ "ไม่อยู่ในอนาคต")
    if (isBaseline) {
      if (lineAt > receivedAt + T.FUTURE_SKEW_MS) return { fail: reject("line-in-future", { lineAt, receivedAt }) };
    } else if (lineAt < receivedAt - T.PUBLISH_MAX_AGE_MS || lineAt > receivedAt + T.FUTURE_SKEW_MS) {
      return { fail: reject("line-time-window", { lineAt, receivedAt, maxAgeMs: T.PUBLISH_MAX_AGE_MS, futureSkewMs: T.FUTURE_SKEW_MS }) };
    }
    // 6. ชื่อ place ต้องตรงชื่อจากเซฟที่พิสูจน์แล้วล่าสุดของ place นี้
    const pv = await proven(b.place);
    if (pv.down) return { fail: pv.down };
    const last = F.latest(pv.saves);
    if (!last) return { fail: reject("no-proven-save", b.place) };
    if (m[1] !== last.placeName) return { fail: reject("place-name-mismatch", { line: m[1], lastSave: last.placeName, saveRunId: last.id }) };
    // 9. corroborated: publishType=1 ในไฟล์เดียวกันภายใน 120 วินาทีก่อน lineAt
    let corroborated = false;
    for (let i = idx; i >= 0; i--) {
      const t = F.lineTime(lines[i]);
      if (t != null && t < lineAt - 120000) break;
      if (lines[i].includes(F.PUBLISH_TYPE1) && t != null && t <= lineAt) { corroborated = true; break; }
    }
    const before = pv.saves.filter((s) => s.savedAt <= lineAt);
    const sb = F.latest(before);
    return {
      real, lineAt, placeName: m[1], corroborated,
      savedAtBefore: sb ? sb.savedAt : null, saveRunIdBefore: sb ? sb.id : null,
      pairKey: F.sha1(`${real}\n${line}`),
    };
  }

  // ---------------------------------------------------------------- kinds
  async function kindPublished(b, receivedAt, rows, isBaseline) {
    const c = await checkLogLine(b, receivedAt, rows, isBaseline);
    if (c.fail) return c.fail;
    const pubs = F.publishesOf(rows, b.place);
    if (isBaseline && pubs.length) return out(409, { ok: false, code: "baseline-exists", evId: pubs[0].evId, msg: "this place already has a published/baseline — baseline is allowed once" });
    // ซ้ำก่อน not-newer: ส่งคู่เดิมซ้ำต้องได้ "duplicate + evId เดิม" (T-06) ไม่ใช่ not-newer
    const dup = rows.find((r) => (r.kind === "published" || r.kind === "baseline") && r.pairKey === c.pairKey);
    if (dup) return out(409, { ok: false, code: "duplicate", evId: dup.evId });
    const prev = F.latest(pubs);
    if (!isBaseline && prev && !(c.lineAt > prev.lineAt)) return out(409, { ok: false, code: "not-newer", evId: prev.evId, prevLineAt: prev.lineAt, lineAt: c.lineAt });
    const row = {
      kind: isBaseline ? "baseline" : "published", place: b.place,
      logFile: c.real, publishedLine: b.publishedLine, lineAt: c.lineAt, placeName: c.placeName,
      corroborated: c.corroborated, savedAtBefore: c.savedAtBefore, saveRunIdBefore: c.saveRunIdBefore, pairKey: c.pairKey,
    };
    if (isBaseline) row.baseline = true;
    else if (b.version != null) row.version = { value: String(b.version), source: "agent-reported" };
    const warnings = c.corroborated ? [] : ["no-publishType1"];
    return { row, warnings, summary: { lineAt: c.lineAt, placeName: c.placeName, corroborated: c.corroborated, savedAtBefore: c.savedAtBefore, baseline: !!isBaseline } };
  }

  async function kindPlayed(b, receivedAt, rows) {
    if (b.result === "pass" && !(b.passed === b.total && b.total > 0)) return reject("pass-counts-inconsistent", { passed: b.passed, total: b.total });
    if (b.result === "fail" && !(b.passed < b.total)) return reject("fail-counts-inconsistent", { passed: b.passed, total: b.total });
    const pv = await proven(b.place);
    if (pv.down) return pv.down;
    const run = pv.all.find((r) => r.id === b.saveRunId);
    if (!run) return reject("saverun-unknown", b.saveRunId);
    if (String(run.place) !== String(b.place)) return reject("saverun-wrong-place", { saveRunId: b.saveRunId, place: run.place });
    // artifact: สัมพัทธ์กับ workspace, ห้ามออกนอก, ห้ามอยู่ใน receipts/ ของเราเอง
    if (path.isAbsolute(b.artifact) || /^[A-Za-z]:/.test(b.artifact)) return reject("artifact-outside-workspace", b.artifact);
    const full = path.resolve(workspace, b.artifact);
    if (!under(workspace, full)) return reject("artifact-outside-workspace", b.artifact);
    let real;
    try { real = fs.realpathSync(full); }
    catch (e) { return e && e.code === "ENOENT" ? reject("artifact-missing", b.artifact) : unavailable("artifact", e && e.code); }
    let wsReal = workspace;
    try { wsReal = fs.realpathSync(workspace); } catch { /* ใช้ค่าเดิม */ }
    if (!under(wsReal, real)) return reject("artifact-outside-workspace", b.artifact);
    if (under(cfg.receiptsDir, real)) return reject("artifact-in-receipts", b.artifact);
    let st; let buf;
    try { st = fs.statSync(real); buf = fs.readFileSync(real); }
    catch (e) { return e && e.code === "ENOENT" ? reject("artifact-missing", b.artifact) : unavailable("artifact", e && e.code); }
    if (!st.isFile() || st.size === 0) return reject("artifact-empty", b.artifact);
    const sha = F.sha256(buf);
    if (sha !== b.artifactSha256.toLowerCase()) return reject("artifact-sha-mismatch", { expected: b.artifactSha256, actual: sha });
    if (b.startedAt > b.endedAt) return reject("time-order", { startedAt: b.startedAt, endedAt: b.endedAt });
    if (!(b.startedAt > run.savedAt)) return reject("played-before-save", { startedAt: b.startedAt, savedAt: run.savedAt });
    if (b.endedAt < receivedAt - T.PLAYED_MAX_AGE_MS || b.endedAt > receivedAt + T.FUTURE_SKEW_MS) return reject("ended-time-window", { endedAt: b.endedAt, receivedAt });
    const mt = st.mtimeMs;
    if (mt < b.startedAt || mt > receivedAt + T.FUTURE_SKEW_MS) return reject("artifact-mtime-out-of-range", { mtime: mt, startedAt: b.startedAt });
    const dup = rows.find((r) => r.kind === "played" && r.saveRunId === b.saveRunId && r.artifactSha256 === sha);
    if (dup) return out(409, { ok: false, code: "duplicate", evId: dup.evId });
    const rel = path.relative(workspace, full).replace(/\\/g, "/");
    const row = {
      kind: "played", place: b.place, saveRunId: b.saveRunId, savedAt: run.savedAt, result: b.result,
      passed: b.passed, total: b.total, harness: b.harness || null, artifact: rel, artifactSha256: sha,
      artifactSize: st.size, startedAt: b.startedAt, endedAt: b.endedAt,
    };
    return { row, warnings: [], summary: { result: b.result, passed: b.passed, total: b.total, saveRunId: b.saveRunId } };
  }

  async function kindCommitted(b, receivedAt, rows) {
    const repoCfg = cfg.repos[b.repo];
    const placesOfRepo = Object.keys(cfg.places).filter((p) => cfg.places[p].repo === b.repo);
    let refAt;  // เวลาที่ commit ห้ามเก่ากว่า (§3.4 ด่าน 4)
    let place;
    if (b.covers.publishedId) {
      const pub = rows.find((r) => (r.kind === "published" || r.kind === "baseline") && r.evId === b.covers.publishedId);
      if (!pub || !placesOfRepo.includes(String(pub.place))) return reject("covers-unknown", b.covers);
      refAt = pub.savedAtBefore; place = pub.place;
    } else {
      // saveRunId: ต้องเป็นเซฟที่พิสูจน์แล้วของ place ที่ผูกกับ repo นี้
      let found = null;
      for (const p of placesOfRepo) {
        const pv = await proven(p);
        if (pv.down) return pv.down;
        found = pv.saves.find((r) => r.id === b.covers.saveRunId) || found;
        if (found) { place = p; break; }
      }
      if (!found) return reject("covers-unknown", b.covers);
      refAt = found.savedAt;
    }
    const cwd = repoCfg.path;
    const e1 = await o.git.git(cwd, ["cat-file", "-e", `${b.hash}^{commit}`]);
    if (e1.down) return unavailable("git", e1.reason);
    if (!e1.ok) return reject("commit-not-found", b.hash);
    const e2 = await o.git.git(cwd, ["merge-base", "--is-ancestor", b.hash, "HEAD"]);
    if (e2.down) return unavailable("git", e2.reason);
    if (!e2.ok) { if (e2.exit === 1) return reject("not-in-head", b.hash); return unavailable("git", `merge-base exit ${e2.exit}`); }
    const e3 = await o.git.git(cwd, ["log", "-1", "--format=%H%x1f%cI", b.hash]);
    if (e3.down) return unavailable("git", e3.reason);
    const info = e3.ok ? o.git.parseLog(e3.stdout) : null;
    if (!info) return unavailable("git", "log-unparseable");
    if (Number.isFinite(refAt) && info.at < refAt) return reject("commit-older-than-save", { commitAt: info.at, savedAt: refAt });
    if (info.at > receivedAt + T.FUTURE_SKEW_MS) return reject("commit-in-future", { commitAt: info.at, receivedAt });
    const coversKey = JSON.stringify(b.covers);
    const dup = rows.find((r) => r.kind === "committed" && r.repo === b.repo && r.hash === b.hash && JSON.stringify(r.covers) === coversKey);
    if (dup) return out(409, { ok: false, code: "duplicate", evId: dup.evId });
    const row = { kind: "committed", repo: b.repo, place: place || null, hash: b.hash, covers: b.covers, commitAt: info.at, refSavedAt: Number.isFinite(refAt) ? refAt : null };
    return { row, warnings: [], summary: { hash: b.hash, commitAt: info.at, covers: b.covers } };
  }

  // ---------------------------------------------------------------- entry
  // raw: string|Buffer ของ body ดิบ → Promise<{status, body}>
  async function handle(raw) {
    const receivedAt = now();
    const size = Buffer.isBuffer(raw) ? raw.length : Buffer.byteLength(String(raw == null ? "" : raw), "utf8");
    if (size > L.BODY_MAX_BYTES) return out(413, { ok: false, code: "too-large", limit: L.BODY_MAX_BYTES, size });
    let b;
    try { b = JSON.parse(Buffer.isBuffer(raw) ? raw.toString("utf8") : String(raw)); }
    catch { return out(400, { ok: false, code: "bad-json", msg: "body is not valid JSON" }); }
    const s = shape(b);
    if (s) return s;
    if (b.kind === "committed") { if (!Object.prototype.hasOwnProperty.call(cfg.repos, b.repo)) return out(400, { ok: false, code: "unknown-repo", repo: b.repo }); }
    else if (!Object.prototype.hasOwnProperty.call(cfg.places, b.place)) return out(400, { ok: false, code: "unknown-place", place: b.place });

    return serial(async () => {
      const store = readRows();
      if (!store.ok) return unavailable("owner-desk evidence.jsonl", store.reason);
      let r;
      if (b.kind === "published") r = await kindPublished(b, receivedAt, store.rows, false);
      else if (b.kind === "baseline") r = await kindPublished(b, receivedAt, store.rows, true);
      else if (b.kind === "played") r = await kindPlayed(b, receivedAt, store.rows);
      else r = await kindCommitted(b, receivedAt, store.rows);
      if (!r.row) return r;   // 4xx/5xx — ไม่ได้เขียนอะไร
      const evId = `ev_${receivedAt}_${rand()}`;
      const row = { evId, receivedAt, by: b.by.trim(), session: b.session.trim(), card: b.card || null, ...r.row };
      const warnings = r.warnings.concat(commit(row));
      let forward = null;
      if (row.kind === "published" && o.forward) {
        try { forward = await o.forward(row); } catch (e) { forward = { ok: false, msg: String((e && e.message) || e) }; }
        appendForward(evId, forward, now());
      }
      return out(201, { ok: true, evId, receivedAt, kind: row.kind, ...r.summary, warnings, forward });
    });
  }

  return { handle, readRows, file, KINDS };
}

module.exports = { createEvidence, KINDS, TIME_KEYS, under };
