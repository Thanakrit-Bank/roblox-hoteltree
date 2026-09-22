// 💾 Studio Save Guard — แกนกลาง (ไม่รู้จัก HTTP, ไม่รู้จัก PowerShell, ไม่แตะดิสก์เอง)
//
// ทุกอย่างที่แตะโลกภายนอกถูกฉีดเข้ามาทาง deps เพื่อให้ tests/ รันได้ด้วย node เปล่าๆ
// โดยไม่ต้องมี Studio: mock log ที่โตตามเวลา + mock คำตอบของ studio-lease
//
// deps = {
//   now(), sleep(ms),
//   listLogs()      → [{path, mtime}] ใหม่สุดก่อน
//   readLog(path)   → string
//   invoke({dryRun})→ {ok, code, stdout, stderr}      (uia_save.ps1)
//   leaseStatus({agent, session}) → body ของ studio-lease status
//   shipBoardSaved({place, by, note}) → ผลของ ship-board cmd saved
//   captureOutput({match}) → ข้อความใน Output pane (ใช้แนบตอนล้มเหลว, spec §1.4)
//   broadcast(evt), feed(text), log(msg),
//   store: { read(), write(state) },
//   pollMs, version
// }
//
// ค่าเริ่มต้นและเงื่อนไขผ่าน/ไม่ผ่านทั้งหมดอ้างอิง docs/spec.md ของ Rin (M1)
"use strict";

const { scanSince } = require("./logscan");

const PLUGIN_ID = "studio-save-guard";
const MENU_ITEM = "Save to Roblox";      // ชื่อที่ยอมให้ Invoke ได้ชื่อเดียวในโลก
const HISTORY_MAX = 200;
const DEFAULT_TIMEOUT = 30, MIN_TIMEOUT = 5, MAX_TIMEOUT = 600;   // spec §1
const DEFAULT_RETRIES = 2, MAX_RETRIES = 5;                       // spec §1.1: ใช้กับ UIA เท่านั้น
const RETRY_BACKOFF_MS = 1500;

const str = (v) => String(v == null ? "" : v).trim();
const truthy = (v) => v === true || v === 1 || /^(1|true|yes|on)$/i.test(str(v));
const clamp = (v, lo, hi, dflt) => {
  const n = Number(v);
  if (!Number.isFinite(n) || n <= 0) return dflt;
  return Math.min(hi, Math.max(lo, Math.round(n)));
};
const timeText = (t) => new Date(t).toISOString().replace("T", " ").slice(0, 19);

// key=value / JSON / ว่าง — รูปแบบเดียวกับปลั๊กอินอื่นในออฟฟิศ
function parseArgs(args) {
  if (args == null) return {};
  if (typeof args === "object") return args;
  const s = String(args).trim();
  if (!s) return {};
  if (s.startsWith("{")) { try { return JSON.parse(s); } catch { /* ตกไปอ่านแบบ key=value */ } }
  const out = {};
  const re = /(\w+)\s*=\s*("([^"]*)"|'([^']*)'|[^\s]+)/g;
  let m;
  while ((m = re.exec(s))) out[m[1]] = m[3] !== undefined ? m[3] : m[4] !== undefined ? m[4] : m[2];
  return out;
}

function createGuard(deps) {
  const d = {
    now: () => Date.now(),
    sleep: (ms) => new Promise((r) => setTimeout(r, ms)),
    pollMs: 1000,
    version: "0.0.0",
    broadcast() {}, feed() {}, log() {},
    ...deps,
  };
  // กัน save ซ้อน save ในโปรเซสเดียวกัน — สองรันพร้อมกันคือทางตรงไปสู่ double-save
  let busy = null;

  // ---- สมุดบันทึก -------------------------------------------------------------
  const loadState = () => {
    const s = d.store.read() || {};
    return { version: 1, runs: Array.isArray(s.runs) ? s.runs : [] };
  };
  function record(entry) {
    const s = loadState();
    s.runs.push(entry);
    s.runs = s.runs.slice(-HISTORY_MAX);
    d.store.write(s);
    return entry;
  }

  function emit(name, run) {
    // spec §3: plugin.event ที่มี event/holder/session/place/timestamp ครบ
    const evt = {
      type: "plugin.event", plugin: PLUGIN_ID, event: `${PLUGIN_ID}.${name}`, action: name,
      holder: run.agent, session: run.session || "", place: run.place || "",
      timestamp: new Date(run.at).toISOString(),
      ...(name === "failed" ? { reason: run.reason, message: run.msg } : {}),
      run,
    };
    d.broadcast(evt, false);
    // และอีกใบด้วยชื่ออีเวนต์เต็มตามการ์ด (studio-save-guard.saved / .failed) เข้าสตรีมออฟฟิศ
    d.broadcast({ ...evt, type: `${PLUGIN_ID}.${name}` }, true);
  }

  // ---- lease: เจ้าของ Studio ต้องเป็นเราเท่านั้น (spec §0) ----------------------
  //   allowed:false                  → มีคนอื่น (หรือ session อื่นของเราเอง) ถืออยู่ → held-by-other
  //   allowed:true แต่ holds ไม่มีเรา → ไม่มีใครถือเลย = ยังไม่ได้ acquire → no-lease
  // ทุกทางที่ไม่ผ่านตอบ 409 รูปแบบเดียวกัน และห้ามไป acquire ให้ผู้เรียกเองเด็ดขาด
  async function checkLease(agent, session) {
    let body;
    try { body = await d.leaseStatus({ agent, session }); }
    catch (e) {
      return { status: 409, body: { ok: false, reason: "lease-unreachable", holder: null,
        msg: `ถาม studio-lease ไม่ได้: ${(e && e.message) || e} — ถือว่ายังไม่ได้รับอนุญาต` } };
    }
    if (!body || body.ok === false) {
      return { status: 409, body: { ok: false, reason: "lease-unreachable", holder: null,
        msg: `studio-lease ตอบผิดรูป: ${JSON.stringify(body || null).slice(0, 200)}` } };
    }
    const holds = Array.isArray(body.holds) ? body.holds : [];
    const blocker = body.blockedBy || null;
    if (body.allowed !== true) {
      const holder = blocker ? blocker.agent : null;
      return { status: 409, body: { ok: false, reason: "held-by-other", holder,
        holderSession: blocker ? (blocker.session || "") : "",
        studioId: blocker ? blocker.studioId : null,
        remainingSec: blocker ? blocker.remainingSec : null,
        msg: body.message || `Studio ถูก ${holder || "คนอื่น"} ถืออยู่ — ${agent} สั่งเซฟไม่ได้` } };
    }
    // spec §0: allowed:true เฉยๆ ไม่พอ — ต้องมี lease ของ agent คนนี้อยู่จริงในมือ
    if (!holds.some((l) => l && l.agent === agent)) {
      return { status: 409, body: { ok: false, reason: "no-lease", holder: null,
        msg: `${agent} ยังไม่ได้ถือ lease ของ Studio — acquire ก่อนแล้วค่อยสั่ง save ` +
             `(Save Guard ไม่ acquire ให้เอง จะได้ไม่กลบคนที่ลืมจอง)` } };
    }
    return { status: 200, body: { ok: true, holder: agent, holds, message: body.message || "" } };
  }

  // ---- save -------------------------------------------------------------------
  async function save(input) {
    const a = { ...parseArgs(input && input.args), ...(input || {}) };
    const agent = str(a.agent);
    const session = str(a.session ?? a.sessionId);
    const place = str(a.place);
    const placeName = str(a.placeName);   // ไม่บังคับ — ใส่มาเมื่อไหร่จะเทียบกับชื่อใน log ให้ (D4)
    const note = str(a.note);
    const dryRun = truthy(a.dryRun ?? a.dryrun);
    const timeoutSec = clamp(a.timeoutSec ?? a.timeout, MIN_TIMEOUT, MAX_TIMEOUT, DEFAULT_TIMEOUT);
    const retries = Math.min(MAX_RETRIES, Math.max(0, Number.isFinite(Number(a.retries)) ? Math.round(Number(a.retries)) : DEFAULT_RETRIES));
    const startedAt = d.now();

    if (!agent) return { status: 400, body: { ok: false, reason: "bad-input", msg: "save ต้องมี agent=<agent id>" } };
    if (!/^\d{4,}$/.test(place)) {
      return { status: 400, body: { ok: false, reason: "bad-input",
        msg: `place ไม่ถูกต้อง: "${place || "(ว่าง)"}" — ต้องเป็น place id ตัวเลข เช่น place=136109169657302` } };
    }
    if (busy) {
      return { status: 409, body: { ok: false, reason: "busy", holder: busy.agent,
        msg: `มี save ของ ${busy.agent} กำลังทำงานอยู่ (เริ่ม ${timeText(busy.at)}) — กันเซฟซ้อน` } };
    }

    // จองคิวตั้งแต่ก่อนถาม lease: ถ้าปล่อยให้สองรันเดินเข้ามาพร้อมกันแล้วค่อยกัน
    // ทีหลัง ทั้งคู่จะผ่านด่าน lease ไปแล้ว — ซึ่งจบที่กดเมนูสองครั้ง
    busy = { agent, at: startedAt };
    try {
      const lease = await checkLease(agent, session);
      if (lease.status !== 200) {
        const run = failRun({ agent, session, place, dryRun, startedAt, reason: lease.body.reason,
          msg: lease.body.msg, extra: { holder: lease.body.holder || null } });
        emit("failed", run);      // spec §3.2: ความล้มเหลวทุกแบบรวม lease ต้อง broadcast
        return { status: lease.status, body: { ...lease.body, message: lease.body.msg, run } };
      }

      const logs = d.listLogs() || [];
      if (!logs.length) {
        const run = failRun({ agent, session, place, dryRun, startedAt, reason: "no-studio-log",
          msg: "ไม่เจอไฟล์ *_Studio_*_last.log — Studio เปิดอยู่จริงหรือเปล่า" });
        return { status: 424, body: { ok: false, reason: "no-studio-log", msg: run.msg, run } };
      }
      // spec §1.4 (D5): หา log ใหม่สุด "ทุกครั้งที่เรียก" ไม่ใช่จำไว้จากรอบก่อน
      const logFile = logs[0];
      const logAgeSec = Math.max(0, Math.round((d.now() - (logFile.mtime || 0)) / 1000));
      const c = { agent, session, place, placeName, note, startedAt, logFile, logAgeSec, timeoutSec, retries };

      return dryRun ? await dryRunFlow(c) : await realFlow(c);
    } finally {
      busy = null;
    }
  }

  // dryRun=1 ทำทุกอย่างยกเว้น Invoke: เช็ก lease แล้ว (ข้างบน), เดินเมนูจริงจนเจอ
  // MenuItem ชื่อ "Save to Roblox", อ่าน log เส้นเดียวกับของจริง — แล้วหุบเมนูทิ้ง
  async function dryRunFlow(c) {
    const offset = (d.readLog(c.logFile.path) || "").length;
    let probe = null;
    for (let attempt = 0; attempt <= c.retries; attempt++) {
      try { probe = await d.invoke({ dryRun: true }); }
      catch (e) { probe = { ok: false, stdout: "", stderr: (e && e.message) || String(e) }; }
      if (probe && probe.ok) break;
      if (attempt < c.retries) await d.sleep(RETRY_BACKOFF_MS);
    }
    const delta = scanSince(d.readLog(c.logFile.path) || "", offset);
    if (!probe || !probe.ok) {
      const run = failRun({ ...c, dryRun: true, reason: "uia-failed", attempts: c.retries + 1,
        msg: `เดินเมนู File ไม่สำเร็จ: ${str((probe && (probe.stderr || probe.stdout)) || "ไม่มีข้อความ")}`.slice(0, 400),
        extra: { stdout: str(probe && probe.stdout).slice(0, 2000) } });
      emit("failed", run);
      return { status: 500, body: { ok: false, reason: "uia-failed", msg: run.msg, message: run.msg, run } };
    }
    const target = parseTarget(probe.stdout);
    const run = record({
      id: runId(c.startedAt), at: c.startedAt, atText: timeText(c.startedAt), kind: "dry-run",
      ok: true, dryRun: true, agent: c.agent, session: c.session, place: c.place,
      durationMs: d.now() - c.startedAt, attempts: 1, reason: "dry-run", outcome: "dry-run",
      timestamp: new Date(c.startedAt).toISOString(), note: c.note || "",
      logFile: c.logFile.path, logAgeSec: c.logAgeSec, target,
      savedAlready: delta.saved.length,
      msg: `dry-run ผ่าน: เจอ MenuItem "${MENU_ITEM}" และอ่าน log ได้ — ไม่ได้กด`,
    });
    d.broadcast({ type: "plugin.event", plugin: PLUGIN_ID, action: "dry-run", run }, false);
    return { status: 200, body: { ok: true, dryRun: true, wouldInvoke: MENU_ITEM, target,
      logFile: c.logFile.path, logAgeSec: c.logAgeSec, timeoutSec: c.timeoutSec, retries: c.retries,
      msg: run.msg, run } };
  }

  async function realFlow(c) {
    // spec §1.4: จำความยาวไฟล์ "ตรงก่อนกด" แล้วอ่านเฉพาะไบต์ที่เขียนหลังจากนั้น
    // บรรทัด Saved new changes ของรอบก่อนในไฟล์เดียวกันจึงไม่ถูกนับเป็นหลักฐานของรอบนี้
    const offset = (d.readLog(c.logFile.path) || "").length;
    let attempts = 0;
    let lastInvoke = null;

    // spec §1.1/§1.5: retries ใช้กับขั้นหาหน้าต่าง/หาเมนู/Invoke เท่านั้น
    // รวมแล้วกดได้มากสุด retries+1 ครั้ง และเฉพาะตอนที่ "กดไม่ติด" เท่านั้น
    for (let attempt = 0; attempt <= c.retries; attempt++) {
      attempts++;
      try { lastInvoke = await d.invoke({ dryRun: false }); }
      catch (e) { lastInvoke = { ok: false, stdout: "", stderr: (e && e.message) || String(e) }; }
      if (lastInvoke && lastInvoke.ok) break;
      if (attempt < c.retries) { await d.sleep(RETRY_BACKOFF_MS); continue; }

      const run = failRun({ ...c, reason: "uia-failed", attempts,
        msg: `Invoke "${MENU_ITEM}" ไม่สำเร็จหลังลอง ${attempts} ครั้ง: ` +
             `${str((lastInvoke && (lastInvoke.stderr || lastInvoke.stdout)) || "ไม่มีข้อความ")}`.slice(0, 400) });
      emit("failed", run);
      return { status: 500, body: { ok: false, reason: "uia-failed", msg: run.msg, message: run.msg, attempts, run } };
    }

    // spec §1.5: หมดเวลาแล้ว "ไม่กดซ้ำ" — การเซฟที่ช้าแต่ยังวิ่งอยู่ต้องไม่โดนกดทับ
    const deadline = d.now() + c.timeoutSec * 1000;
    let seen = scanSince("", 0);
    for (;;) {
      const text = d.readLog(c.logFile.path) || "";
      // log ถูกหมุน/ตัดทิ้งกลางคัน → หลักฐานของรอบนี้หายไปแล้ว อย่าเดาว่าเซฟผ่าน
      if (text.length < offset) {
        const run = failRun({ ...c, reason: "log-rotated", attempts,
          msg: `${c.logFile.path} สั้นลงระหว่างรอ — Studio หมุน log ใหม่ พิสูจน์การเซฟไม่ได้` });
        emit("failed", run);
        return { status: 500, body: { ok: false, reason: "log-rotated", msg: run.msg, message: run.msg, run } };
      }
      const delta = scanSince(text, offset);
      seen = delta;

      // เงื่อนไขผ่านตาม spec §1.4 คือบรรทัด Saved new changes "ครั้งเดียวพอดี"
      // publishType=2 กับ StudioSavePlaceToCloud เป็นหลักฐานประกอบ (บันทึกไว้ ไม่ใช้ตัดสิน)
      if (delta.saved.length > 1) {
        const run = failRun({ ...c, reason: "double-save", attempts,
          msg: `log มี "Saved new changes" ${delta.saved.length} บรรทัดในรอบเดียว — เซฟซ้อน ต้องได้ 1 เท่านั้น`,
          extra: { savedLines: delta.saved.map((s) => s.line) } });
        emit("failed", run);
        return { status: 500, body: { ok: false, reason: "double-save", saved: delta.saved.length,
          msg: run.msg, message: run.msg, run } };
      }
      if (delta.saved.length === 1) return await succeed(c, delta, attempts);

      // "No changes to the place detected. Did not save." = พิสูจน์ไม่ได้ ไม่ใช่ผ่าน (spec §1.4)
      if (delta.noChanges.length) {
        const outputCapture = await grabOutput();
        const run = failRun({ ...c, reason: "no-changes", attempts,
          msg: 'Studio ตอบ "No changes to the place detected. Did not save." — ยืนยันการเซฟไม่ได้ ' +
               "(เพลส Team Create แทบไม่มีทางไม่มีอะไรเปลี่ยน ให้ถือว่าน่าสงสัย)",
          extra: { outputCapture, seen: countsOf(delta) } });
        emit("failed", run);
        return { status: 500, body: { ok: false, reason: "no-changes", msg: run.msg, message: run.msg,
          outputCapture, seen: countsOf(delta), run } };
      }
      if (delta.errors.length) {
        const outputCapture = await grabOutput();
        const run = failRun({ ...c, reason: "studio-error", attempts,
          msg: `Studio รายงานว่าเซฟไม่สำเร็จ: ${delta.errors[delta.errors.length - 1].line.slice(-220)}`,
          extra: { outputCapture } });
        emit("failed", run);
        return { status: 500, body: { ok: false, reason: "studio-error", msg: run.msg, message: run.msg,
          outputCapture, run } };
      }
      if (d.now() >= deadline) break;
      await d.sleep(d.pollMs);
    }

    // spec §1.4: ล้มเหลวเพราะหมดเวลา ต้องแนบภาพ/ข้อความจาก Output pane ไปให้คนอ่านด้วย
    const outputCapture = await grabOutput();
    const why = seen.publish2.length === 0
      ? `รอ ${c.timeoutSec}s แล้ว log ไม่ขยับเลย — เมนูอาจไม่ทำงาน (ไม่กดซ้ำให้ ตามสเปก §1.5)`
      : `รอ ${c.timeoutSec}s: เริ่มเซฟแล้ว (publishType=2 ${seen.publish2.length}, cloud ${seen.cloud.length}) ` +
        `แต่ยังไม่มีบรรทัด Saved new changes — ยืนยันไม่ได้`;
    const run = failRun({ ...c, reason: "timeout", attempts, msg: why,
      extra: { seen: countsOf(seen), outputCapture } });
    emit("failed", run);
    return { status: 504, body: { ok: false, reason: "timeout", msg: why, message: why,
      seen: countsOf(seen), outputCapture, run } };
  }

  // Output pane เป็น "ของแนบไว้ให้คนดู" ไม่ใช่หลักฐานสำรอง — ล้มเหลวก็ไม่เป็นไร
  async function grabOutput() {
    if (!d.captureOutput) return null;
    try { return await d.captureOutput({ match: "Saved new changes" }); }
    catch (e) { return { ok: false, msg: (e && e.message) || String(e) }; }
  }

  async function succeed(c, delta, attempts) {
    const savedLine = delta.saved[0];
    const cloudMs = delta.cloud.length ? delta.cloud[delta.cloud.length - 1].ms : null;
    // หลักฐานประกอบ: ครบทั้งสองอย่างคือรอบเซฟที่ "หน้าตาปกติ" ทุกประการ
    const corroborated = delta.publish2.length >= 1 && delta.cloud.length >= 1;
    // D4: เทียบชื่อเพลสได้ก็ต่อเมื่อผู้เรียกบอกชื่อที่คาดไว้มาด้วย (log มีแต่ชื่อ ไม่มี id)
    // ไม่ตรง = เตือนและบันทึกไว้ ไม่ใช่ล้มทั้งรอบ — บรรทัดที่พิสูจน์แล้วคือของจริงอยู่ดี
    const placeNameMismatch = !!(c.placeName && savedLine.place && c.placeName !== savedLine.place);
    const warn = [
      corroborated ? null : "⚠ ไม่เห็น publishType=2 หรือ StudioSavePlaceToCloud ประกอบ",
      placeNameMismatch ? `⚠ ชื่อเพลสใน log ("${savedLine.place}") ไม่ตรงกับที่ส่งมา ("${c.placeName}")` : null,
      delta.publishOther.length ? `⚠ เจอ publishType อื่น ${delta.publishOther.map((p) => p.publishType).join(",")} ในช่วงเดียวกัน` : null,
    ].filter(Boolean);
    if (warn.length) d.log(`[${PLUGIN_ID}] ${warn.join(" · ")}`);
    // ship-board ล้มไม่ทำให้การเซฟที่เกิดขึ้นจริงกลายเป็นไม่เกิด — จดไว้ว่าจดไม่ลง
    let shipBoard = { ok: false, msg: "ไม่ได้เรียก" };
    try {
      const r = await d.shipBoardSaved({ place: c.place, by: c.agent,
        note: c.note || `studio-save-guard ${c.session ? "session " + c.session : ""}`.trim() });
      shipBoard = r && r.ok ? { ok: true, pending: r.pendingSaves ?? (r.place && r.place.pending) ?? null }
                            : { ok: false, msg: str(r && r.msg) || "ship-board ตอบ ok:false" };
    } catch (e) { shipBoard = { ok: false, msg: (e && e.message) || String(e) }; }

    const run = record({
      id: runId(c.startedAt), at: c.startedAt, atText: timeText(c.startedAt), kind: "save",
      ok: true, dryRun: false, agent: c.agent, session: c.session, place: c.place,
      durationMs: d.now() - c.startedAt, attempts, reason: "saved", outcome: "saved",
      timestamp: new Date(c.startedAt).toISOString(), note: c.note || "",
      logFile: c.logFile.path, logAgeSec: c.logAgeSec,
      savedAt: savedLine.at, savedLine: savedLine.line, placeName: savedLine.place || "",
      cloudMs, publishType2: delta.publish2.length, corroborated, placeNameMismatch,
      otherPublish: delta.publishOther.length, shipBoard,
      msg: `เซฟขึ้น Roblox แล้ว: place ${c.place}${savedLine.place ? ` ("${savedLine.place}")` : ""}` +
           `${cloudMs ? ` — StudioSavePlaceToCloud ${cloudMs}ms` : ""}${warn.length ? " · " + warn.join(" · ") : ""}`,
    });
    d.feed(`💾 ${c.agent} saved place ${c.place} to Roblox${savedLine.place ? ` — "${savedLine.place}"` : ""}`, c.agent);
    emit("saved", run);
    return { status: 200, body: { ok: true, saved: 1, place: c.place, placeName: savedLine.place || "",
      cloudMs, corroborated, placeNameMismatch, warnings: warn, attempts, durationMs: run.durationMs,
      logFile: c.logFile.path, savedLine: savedLine.line, seen: countsOf(delta),
      shipBoard, msg: run.msg, message: run.msg, run } };
  }

  function failRun(c) {
    const at = c.startedAt || d.now();
    const run = record({
      id: runId(at), at, atText: timeText(at), kind: c.dryRun ? "dry-run" : "save",
      ok: false, dryRun: !!c.dryRun, agent: c.agent, session: c.session || "", place: c.place || "",
      durationMs: d.now() - at, attempts: c.attempts || 0, reason: c.reason, msg: c.msg,
      outcome: "failed", timestamp: new Date(at).toISOString(), note: c.note || "",
      logFile: c.logFile ? c.logFile.path : null,
      ...(c.extra || {}),
    });
    d.log(`[${PLUGIN_ID}] save failed (${c.reason}) agent=${c.agent} place=${c.place || "-"} — ${c.msg}`);
    return run;
  }

  const countsOf = (s) => ({ publish2: s.publish2.length, publishOther: s.publishOther.length,
    saving: s.saving.length, cloud: s.cloud.length, saved: s.saved.length,
    noChanges: s.noChanges.length, errors: s.errors.length });

  function runId(at) { return `ssg_${at}_${Math.random().toString(36).slice(2, 7)}`; }

  function parseTarget(stdout) {
    const m = /TARGET name=\[([^\]]*)\] class=\[([^\]]*)\] enabled=(\w+)/.exec(str(stdout));
    if (!m) return null;
    return { name: m[1], className: m[2], enabled: /true/i.test(m[3]) };
  }

  // ---- status -----------------------------------------------------------------
  async function status(input) {
    const a = { ...parseArgs(input && input.args), ...(input || {}) };
    const agent = str(a.agent);
    const session = str(a.session ?? a.sessionId);
    const runs = loadState().runs;
    const saves = runs.filter((r) => !r.dryRun);
    const logs = d.listLogs() || [];
    const logFile = logs.length ? logs[0] : null;
    const body = {
      ok: true, version: d.version, plugin: PLUGIN_ID, menuItem: MENU_ITEM,
      busy: busy ? { agent: busy.agent, sinceText: timeText(busy.at) } : null,
      runs: runs.length,
      saved: saves.filter((r) => r.ok).length,
      failed: saves.filter((r) => !r.ok).length,
      dryRuns: runs.filter((r) => r.dryRun).length,
      lastRun: runs.length ? runs[runs.length - 1] : null,
      lastSaved: [...saves].reverse().find((r) => r.ok) || null,
      lastFailed: [...saves].reverse().find((r) => !r.ok) || null,
      log: logFile ? { path: logFile.path, mtime: logFile.mtime,
        ageSec: Math.max(0, Math.round((d.now() - (logFile.mtime || 0)) / 1000)) } : null,
      logsFound: logs.length,
      scripts: d.scriptsPresent ? d.scriptsPresent() : null,
    };
    if (agent) {
      const l = await checkLease(agent, session);
      body.lease = { ok: l.status === 200, status: l.status, holder: l.body.holder || null,
        reason: l.body.reason || "holder", msg: l.body.msg || l.body.message || "" };
      body.canSave = l.status === 200;
    }
    return { status: 200, body };
  }

  // ---- history ----------------------------------------------------------------
  function history(input) {
    const a = { ...parseArgs(input && input.args), ...(input || {}) };
    const limit = clamp(a.limit, 1, HISTORY_MAX, 30);
    const agent = str(a.agent);
    const place = str(a.place);
    let runs = loadState().runs.slice().reverse();
    if (agent) runs = runs.filter((r) => r.agent === agent);
    if (place) runs = runs.filter((r) => String(r.place) === place);
    return { status: 200, body: { ok: true, count: runs.length, runs: runs.slice(0, limit) } };
  }

  return { save, status, history, checkLease, isBusy: () => !!busy };
}

module.exports = { createGuard, parseArgs, PLUGIN_ID, MENU_ITEM, HISTORY_MAX,
  DEFAULT_TIMEOUT, DEFAULT_RETRIES };
