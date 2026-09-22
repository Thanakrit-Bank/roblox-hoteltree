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
    scanStore,                // { save(result), history(limit), read(id) }
    broadcast = () => {},
    feed = null,
    log = () => {},
    timeoutMs = SCAN_TIMEOUT_MS,
  } = deps;

  let busy = null;   // { scanId, place, startedAt, state, step, agent }
  let last = null;   // ผลรอบล่าสุด (ผ่าน toPanelView แล้ว)

  const emit = (extra) => broadcast({ type: `${PLUGIN_ID}.scan`, ...extra });

  function setStep(step, pct, extra) {
    if (!busy) return;
    busy.step = step;
    busy.pct = pct;
    emit({ scanId: busy.scanId, state: busy.state, step, pct, ...extra });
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

    const history = scanStore.history(200) || [];
    const result = analyze(snapshot, {
      id: scanId,
      now: now(),
      place,
      scope: scope || DEFAULT_SCOPE,
      durationMs: now() - startedAt,
      anchorExclude: cfg.anchorExclude,
      excludeNames: cfg.excludeNames,
      history,
      save: { logScan: scanLog(logText), shipBoard: ship, logFile },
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
        chunk = buildLuauChunk(scope, chunkSrc());
        agent = pickAgent(reg);
        prompt = buildPrompt({ scanId, place, base: `http://127.0.0.1:${deps.port || 8787}/plugin/${PLUGIN_ID}`, chunk });
      } catch (e) {
        // assertReadOnly ขวางไว้ — ถือเป็นความล้มเหลวของรอบนี้ ไม่ใช่เรื่องที่จะ "ลองใหม่"
        return fail(scanId, place, startedAt, "refused-read-only", e && e.message);
      }

      busy = { scanId, place, startedAt, state: "queued", step: "borrow", agent };
      emit({ scanId, place, state: "queued", step: "borrow", pct: 5, agent });

      let snapshot;
      try {
        busy.state = "running";
        setStep("attach", 10, { agent });
        snapshot = await runTurn({ agent, prompt, scanId, timeoutMs, chunk });
      } catch (e) {
        const reason = (e && e.reason) || (/timeout|ไม่ตอบ/i.test(String(e && e.message)) ? "timeout" : "turn-died");
        return fail(scanId, place, startedAt, reason, e && e.message);
      }
      if (!snapshot || !Array.isArray(snapshot.parts))
        return fail(scanId, place, startedAt, "turn-died", "ผลที่ส่งกลับมาไม่มีอาร์เรย์ parts");

      setStep("walk", 70, { done: snapshot.walked, total: snapshot.walked });
      try { return await finish(scanId, place, startedAt, snapshot, scope); }
      catch (e) { return fail(scanId, place, startedAt, "error", e && e.message); }
    })();

    // กัน unhandled rejection ถ้าไม่มีใครถือ promise นี้ไว้ (route ตอบไปแล้ว)
    run.catch(() => {});
    return { status: 200, body: { ok: true, scanId, state: "queued", place }, done: run };
  }

  function status() {
    return {
      status: 200,
      body: {
        ok: true, version,
        busy: busy ? { ...busy } : null,
        last,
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
