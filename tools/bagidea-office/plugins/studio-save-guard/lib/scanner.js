// 🩺 Health Scan — ตัวคุมรอบสแกน (ฉีด dependency ทั้งหมด เหมือน lib/guard.js)
//
// ไฟล์นี้ไม่รู้จักดิสก์ ไม่รู้จัก HTTP ไม่รู้จัก Studio — มันรู้แค่ "ลำดับขั้นของรอบสแกน"
// จึงเทสได้ครบด้วย node เปล่าๆ ไม่ต้องเปิด Studio และไม่ต้องรัน daemon
//
// ลำดับ: เช็คโหมด Edit → ประกอบ chunk+prompt (ผ่าน assertReadOnly) → ยืมเทิร์นเอเจนต์ →
//        รอผล (6 นาที) → รวมกับ log การเซฟ + ship-board → เขียนผล → broadcast
"use strict";

const { buildLuauChunk, buildPrompt, pickAgent, SCAN_TIMEOUT_MS, DEFAULT_SCOPE } = require("./scanjob");
const { analyze, summaryOf, toPanelView, newScanId } = require("./scan");
const { scanLog } = require("./logscan");
const { normalizeLimits } = require("./scanwalk");

const PLUGIN_ID = "studio-save-guard";

function createScanner(deps) {
  const {
    version = "0.0.0",
    now = () => Date.now(),
    chunkSrc,                 // () => ซอร์สของ luau/health-scan.lua
    runTurn,                  // ({agent, prompt, scanId, timeoutMs}) => Promise<snapshot>
    reg = null,               // ทะเบียนเอเจนต์ (ctx.reg) ไว้เลือกคนที่ถือ Studio MCP
    studioState = null,       // () => {mode:"Edit"|"Play"} ถ้ารู้ได้ก่อน; null = ไปเช็คในเทิร์นที่ยืม
    loadConfig,               // () => { anchorExclude, excludeNames }  อ่านสดทุกครั้ง
    readLogText = () => "",   // () => ข้อความใน log ของ Studio
    logPath = () => null,
    shipBoardStatus = async () => null,
    // v0.2.2 — หลักฐานสำรองของการ์ด "เซฟจริงหรือยัง" เมื่อ log ไฟล์ปัจจุบันยังว่าง
    saveRuns = () => [],      // () => runs ใน data/history.json ของปลั๊กอินเอง
    shipBoardHistory = async () => null,
    scanStore,                // { save(result), history(limit), read(id) }
    broadcast = () => {},
    feed = null,
    log = () => {},
    timeoutMs = SCAN_TIMEOUT_MS,
  } = deps;

  let busy = null;   // { scanId, place, startedAt, state, step, agent, pass, passLog, … }
  let last = null;   // ผลรอบล่าสุด (ผ่าน toPanelView แล้ว)
  let lastPasses = null;  // v0.2.3 — ตารางเวลาต่อ pass ของรอบล่าสุด (อยู่ต่อหลังรอบจบ)

  const emit = (extra) => broadcast({ type: `${PLUGIN_ID}.scan`, ...extra });

  // เปอร์เซ็นต์ห้ามถอยหลัง — panel อ่านตัวเลขนี้ตรงๆ แถบที่วิ่งย้อนกลับคือการโกหก
  function setStep(step, pct, extra) {
    if (!busy) return;
    const p = Math.max(Number(pct) || 0, Number(busy.pct) || 0);
    busy.step = step;
    busy.pct = p;
    emit({ scanId: busy.scanId, state: busy.state, step, pct: p, ...extra });
  }

  // v0.2.3 — ช่วงของ "เดินต้นไม้" บนแถบเปอร์เซ็นต์ ก่อนหน้านี้ทั้งช่วงนี้เป็น attach/10 นิ่งๆ
  // ทั้ง 15 นาที เพราะ setStep ยิงครั้งเดียวแล้วไป await runTurn ยาว
  const WALK_PCT_FROM = 12;
  const WALK_PCT_TO = 70;

  // ฐานเทียบว่า "ต้นไม้นี้ใหญ่เท่าไร" = จำนวน instance ที่รอบก่อนเดินได้จริง
  // (summaryOf เก็บไว้ในคีย์ parts) ไม่มีประวัติก็ไม่เป็นไร ไปใช้สูตรตาม pass แทน
  function expectedWalkTotal() {
    try {
      for (const h of scanStore.history(20) || []) {
        const n = Number(h && h.parts) || 0;
        if (n > 0) return n;
      }
    } catch (e) { /* ประวัติอ่านไม่ได้ ไม่ใช่เหตุให้รอบสแกนพัง */ }
    return 0;
  }

  function walkPct(walked, total, pass, maxPasses) {
    let frac = 0;
    if (total > 0 && walked > 0) frac = Math.min(0.98, walked / total);
    else if (pass > 0) frac = Math.min(0.98, pass / Math.max(4, Math.min(Number(maxPasses) || 20, 40)));
    return Math.round(WALK_PCT_FROM + (WALK_PCT_TO - WALK_PCT_FROM) * frac);
  }

  // ทุกครั้งที่ batch ของ pass หนึ่งมาถึง (route /scan-batch เรียกเข้ามา) — จดเวลาต่อ pass
  // ไว้ใน busy.passLog แล้วขยับ step/percent ทันที นี่คือจุดเดียวที่ scan-status รู้ว่ารอบนี้ยังเดินอยู่
  function notePass(info = {}) {
    if (!busy) return null;
    const at = now();
    const pass = Number(info.pass) || busy.passLog.length + 1;
    const prevAt = busy.lastPassAt || busy.walkStartedAt || busy.startedAt;
    const rec = {
      pass,
      ms: Math.max(0, at - prevAt),
      walked: Number(info.walked) || 0,
      suspects: Number(info.parts) || 0,
      cursor: Number(info.cursor) || 0,
      done: info.done === true,
      elapsedMs: at - busy.startedAt,
    };
    busy.passLog.push(rec);
    if (busy.passLog.length > 400) busy.passLog.splice(0, busy.passLog.length - 400);
    busy.lastPassAt = at;
    busy.pass = pass;
    busy.passCount = busy.passLog.length;
    busy.walked = rec.walked;
    busy.suspects = rec.suspects;
    if (!busy.total) busy.total = expectedWalkTotal();

    setStep(rec.done ? "merge" : "walk", rec.done ? WALK_PCT_TO : walkPct(rec.walked, busy.total, pass, busy.maxPasses), {
      pass, maxPasses: busy.maxPasses,
      walked: rec.walked, total: busy.total || null,
      suspects: rec.suspects, passMs: rec.ms, elapsedMs: rec.elapsedMs,
    });
    return rec;
  }

  function fail(scanId, place, startedAt, reason, msg) {
    const rec = {
      scanId, place, state: "failed", reason: String(reason || "error"),
      msg: msg ? String(msg).slice(0, 400) : null,
      startedAt, durationMs: now() - startedAt,
    };
    busy = null;
    last = rec;
    emit(rec);
    log(`[${PLUGIN_ID}] scan ${scanId} ล้ม: ${rec.reason}${rec.msg ? ` — ${rec.msg}` : ""}`);
    return rec;
  }

  async function finish(scanId, place, startedAt, snapshot, scope) {
    setStep("dup", 78);
    setStep("anchor", 88);
    const cfg = loadConfig() || {};
    setStep("savelog", 95);

    let logText = "";
    let logFile = null;
    try { logText = readLogText() || ""; logFile = logPath(); } catch (e) { log(`[${PLUGIN_ID}] อ่าน log ไม่ได้: ${e && e.message}`); }
    let ship = null;
    try { ship = await shipBoardStatus({ place }); } catch (e) { log(`[${PLUGIN_ID}] ship-board ไม่ตอบ: ${e && e.message}`); }
    // v0.2.2 — สองแหล่งสำรอง ล้มก็แค่ไม่มีของสำรอง ไม่ทำให้รอบสแกนพัง
    let runs = [];
    try { runs = saveRuns() || []; } catch (e) { log(`[${PLUGIN_ID}] อ่าน history.json ไม่ได้: ${e && e.message}`); }
    let ledger = null;
    try { ledger = await shipBoardHistory({ place }); } catch (e) { log(`[${PLUGIN_ID}] ship-board history ไม่ตอบ: ${e && e.message}`); }

    const history = scanStore.history(200) || [];
    const result = analyze(snapshot, {
      id: scanId,
      now: now(),
      place,
      scope: scope || DEFAULT_SCOPE,
      durationMs: now() - startedAt,
      anchorExclude: cfg.anchorExclude,
      excludeNames: cfg.excludeNames,
      limits: normalizeLimits(cfg.limits),
      history,
      save: { logScan: scanLog(logText), shipBoard: ship, logFile, runs, ledger },
    });

    scanStore.save(result);
    busy = null;
    last = toPanelView(result, { state: "done", startedAt });
    setStep("done", 100);
    emit({ ...last, state: "done" });
    if (feed) {
      const s = summaryOf(result);
      feed(`🩺 health scan ${scanId}: ชื่อซ้ำ ${s.duplicateNameCount} ชิ้น · ไม่ anchor ${s.unanchored} ชิ้น · เซฟล่าสุด ${s.lastSavedAt || "ไม่พบใน log"}`);
    }
    return result;
  }

  // เริ่มรอบสแกน — ตอบกลับทันทีว่า queued แล้วทำงานต่อเบื้องหลัง (panel-design §5:
  // ห้าม block รอ 6 นาที) ตัว promise ของงานจริงส่งกลับมาในคีย์ done ให้เทสรอได้
  function scan(input = {}) {
    const place = String(input.place || "").trim();
    if (!place) return { status: 400, body: { ok: false, reason: "no-place", msg: "ต้องบอก place id" }, done: Promise.resolve(null) };
    if (busy) return { status: 409, body: { ok: false, reason: "busy", scanId: busy.scanId, msg: `กำลังสแกน ${busy.place} อยู่` }, done: Promise.resolve(null) };

    const scope = Array.isArray(input.scope) && input.scope.length ? input.scope.map(String) : DEFAULT_SCOPE;
    const startedAt = now();
    const scanId = newScanId(startedAt);
    // เพดานอ่านสดทุกรอบจาก data/scan-limits.json — แก้ไฟล์แล้วรอบถัดไปใช้ค่าใหม่ทันที
    const limits = normalizeLimits(((loadConfig && loadConfig()) || {}).limits);
    const waitMs = limits.timeoutMs || timeoutMs;

    const run = (async () => {
      // spec §0.4 — Play คือการปฏิเสธ ไม่ใช่การพยายามสแกนรอบๆ; ถ้ารู้ได้ก่อนก็ไม่ต้องยืมเทิร์นเลย
      if (typeof studioState === "function") {
        let st = null;
        try { st = await studioState(); } catch (e) { return fail(scanId, place, startedAt, "no-studio", e && e.message); }
        const mode = String((st && (st.mode || st.state)) || "").toLowerCase();
        if (st && st.ok === false) return fail(scanId, place, startedAt, "no-studio", st.msg);
        if (mode && mode !== "edit") return fail(scanId, place, startedAt, "studio-in-play", `Studio อยู่ในโหมด ${st.mode || st.state}`);
      }

      let chunk, prompt, agent;
      try {
        chunk = buildLuauChunk(scope, chunkSrc(), limits, null);
        agent = pickAgent(reg);
        prompt = buildPrompt({ scanId, place, base: `http://127.0.0.1:${deps.port || 8787}/plugin/${PLUGIN_ID}`, chunk, limits });
      } catch (e) {
        // assertReadOnly ขวางไว้ — ถือเป็นความล้มเหลวของรอบนี้ ไม่ใช่เรื่องที่จะ "ลองใหม่"
        return fail(scanId, place, startedAt, "refused-read-only", e && e.message);
      }

      busy = {
        scanId, place, startedAt, state: "queued", step: "borrow", agent, pct: 5,
        pass: 0, passCount: 0, walked: 0, suspects: 0,
        maxPasses: limits.maxPasses, total: expectedWalkTotal(),
        passLog: [], lastPassAt: null, walkStartedAt: null,
      };
      emit({ scanId, place, state: "queued", step: "borrow", pct: 5, agent });

      let snapshot;
      try {
        busy.state = "running";
        busy.walkStartedAt = now();
        setStep("attach", 10, { agent });
        snapshot = await runTurn({ agent, prompt, scanId, timeoutMs: waitMs, chunk, limits, onProgress: notePass });
      } catch (e) {
        const reason = (e && e.reason) || (/timeout|ไม่ตอบ/i.test(String(e && e.message)) ? "timeout" : "turn-died");
        return fail(scanId, place, startedAt, reason, e && e.message);
      }
      if (!snapshot || !Array.isArray(snapshot.parts))
        return fail(scanId, place, startedAt, "turn-died", "ผลที่ส่งกลับมาไม่มีอาร์เรย์ parts");

      setStep("walk", WALK_PCT_TO, { done: snapshot.walked, total: snapshot.walked, passes: snapshot.passes || 1 });
      lastPasses = { scanId, passes: busy.passLog.slice(), walked: snapshot.walked || 0 };
      try { return await finish(scanId, place, startedAt, snapshot, scope); }
      catch (e) { return fail(scanId, place, startedAt, "error", e && e.message); }
    })();

    // กัน unhandled rejection ถ้าไม่มีใครถือ promise นี้ไว้ (route ตอบไปแล้ว)
    run.catch(() => {});
    return { status: 200, body: { ok: true, scanId, state: "queued", place, limits }, done: run };
  }

  function status() {
    return {
      status: 200,
      body: {
        ok: true, version,
        // passLog ต้องคัดลอกออกมา ไม่งั้นคนที่ถือคำตอบนี้ไว้จะเห็นมันงอกต่อเองทีหลัง
        busy: busy ? { ...busy, passLog: busy.passLog.slice(), elapsedMs: now() - busy.startedAt } : null,
        last,
        // v0.2.3 — เวลาต่อ pass ของรอบล่าสุด ไว้ตอบคำถาม "pass ท้ายๆ ช้าลงไหม" ได้โดยไม่ต้องนั่งจับเวลาเอง
        lastPasses,
        limits: normalizeLimits(((loadConfig && loadConfig()) || {}).limits),
        scans: (scanStore.history(1000) || []).length,
      },
    };
  }

  function history(input = {}) {
    const limit = Math.max(1, Math.min(200, Number(input.limit) || 20));
    return { status: 200, body: { ok: true, scans: (scanStore.history(limit) || []).slice(0, limit) } };
  }

  return { scan, status, history, panelView: () => last, isBusy: () => !!busy };
}

module.exports = { createScanner, PLUGIN_ID };
