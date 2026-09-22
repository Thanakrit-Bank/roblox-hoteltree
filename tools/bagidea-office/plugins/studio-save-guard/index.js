// 💾 Studio Save Guard — ฝั่งเซิร์ฟเวอร์
//
// ปัญหา: "กดเซฟแล้ว" กับ "เซฟขึ้นคลาวด์จริง" เป็นคนละเรื่อง SendKeys "^s" ที่เครื่องนี้
// ปิดเพลสทิ้งด้วยซ้ำ (memory 2026-09-21) และ UIA Invoke ก็คืนค่าว่าสำเร็จเสมอแม้เมนู
// จะไม่ทำงาน ปลั๊กอินนี้จึงทำสามอย่างต่อกันเป็นชุดเดียว:
//
//   1) ถาม studio-lease ก่อนว่า agent+session นี้ถือ Studio อยู่จริงไหม (ไม่ใช่ → 409)
//   2) Invoke MenuItem ชื่อตรงเป๊ะว่า "Save to Roblox" ผ่าน UIA — ไม่มี SendKeys,
//      ไม่แตะ "Publish to Roblox", ไม่แตะ Play
//   3) พิสูจน์ด้วย log ของ Studio เอง: publishType=2 → StudioSavePlaceToCloud →
//      [FLog::CreatorOutput] Saved new changes (ต้องได้ 1 บรรทัดพอดี)
//
// แล้วค่อย broadcast studio-save-guard.saved / .failed และจดลง ship-board
//
// แกนกลางอยู่ใน lib/guard.js แบบฉีด dependency ทั้งหมด ไฟล์นี้คือ "ของจริง" ที่ต่อ
// PowerShell/ดิสก์/HTTP เข้าไป — tests/ จึงรันได้ด้วย node เปล่าๆ โดยไม่ต้องมี Studio
"use strict";

const fs = require("fs");
const path = require("path");
const http = require("http");
const { execFile } = require("child_process");
// daemon/plugins.js ตอน reload ล้าง require.cache ของ index.js ไฟล์เดียว — lib/ จะค้างเป็น
// โค้ดเก่าจนกว่าจะ restart daemon (สกิล deploy-office-plugin-update ข้อ 5) จึงล้างเองตรงนี้
for (const m of ["./lib/guard", "./lib/logscan", "./lib/tailreader", "./lib/scan", "./lib/scanjob", "./lib/scanner", "./lib/scanwalk", "./lib/saveproof"]) {
  try { delete require.cache[require.resolve(m)]; } catch {}
}
const { createGuard, parseArgs, PLUGIN_ID } = require("./lib/guard");
const { createLogReader, listStudioLogs } = require("./lib/tailreader");
const { createScanner } = require("./lib/scanner");
const { SCAN_TIMEOUT_MS } = require("./lib/scanjob");
const { scanLog } = require("./lib/logscan");
const { resolveSaveProof } = require("./lib/saveproof");
const { mergeBatches, normalizeLimits } = require("./lib/scanwalk");

const OEP_PORT = process.env.OEP_PORT || 8787;
const PS_TIMEOUT_MS = 90 * 1000;

module.exports = (ctx) => {
  const stateFile = path.join(ctx.dataDir, "history.json");
  const scriptsDir = path.join(ctx.pluginDir, "scripts");
  const logDir = process.env.SSG_LOG_DIR ||
    path.join(process.env.LOCALAPPDATA || path.join(process.env.USERPROFILE || "", "AppData", "Local"), "Roblox", "logs");

  // ---- storage (atomic: tmp + rename เหมือน studio-lease/ship-board) -----------
  const store = {
    read() { try { return JSON.parse(fs.readFileSync(stateFile, "utf8")); } catch { return { version: 1, runs: [] }; } },
    write(s) {
      const tmp = `${stateFile}.${process.pid}.tmp`;
      fs.writeFileSync(tmp, JSON.stringify(s, null, 2));
      fs.renameSync(tmp, stateFile);
    },
  };

  // ---- log ของ Studio (อ่านแบบต่อท้าย ดู lib/tailreader.js) ---------------------
  const reader = createLogReader(fs);
  const listLogs = () => listStudioLogs(logDir, fs);

  // ---- UIA: กดเมนู File ▸ Save to Roblox --------------------------------------
  function invoke({ dryRun }) {
    const script = path.join(scriptsDir, "uia_save.ps1");
    const args = ["-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", script];
    if (dryRun) args.push("-DryRun");
    return new Promise((resolve) => {
      execFile("powershell.exe", args, { timeout: PS_TIMEOUT_MS, windowsHide: true, maxBuffer: 1 << 20 },
        (err, stdout, stderr) => {
          const out = String(stdout || "");
          const marker = dryRun ? "DRYRUN_OK" : "INVOKED";
          resolve({
            ok: !err && out.includes(marker),
            code: err ? (err.code ?? 1) : 0,
            stdout: out,
            stderr: String(stderr || "") + (err && !out.includes(marker) ? ` (exit ${err.code ?? "?"})` : ""),
          });
        });
    });
  }

  // อ่านข้อความใน Output pane ไว้แนบตอนล้มเหลว (spec §1.4) — เป็นของแนบให้คนดู
  // ไม่ใช่หลักฐานสำรอง: เห็น "Saving to Roblox..." แต่ไม่มีบรรทัดจบ ก็ยังถือว่าล้มเหลว
  function captureOutput({ match }) {
    const script = path.join(scriptsDir, "uia_output_grep.ps1");
    return new Promise((resolve) => {
      execFile("powershell.exe",
        ["-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", script,
          "-Match", String(match || "Saved new changes"), "-Max", "20"],
        { timeout: 60000, windowsHide: true, maxBuffer: 1 << 20 },
        (err, stdout, stderr) => {
          const lines = String(stdout || "").split(/\r?\n/).filter((l) => l.startsWith("HIT "));
          resolve({ ok: !err, match: String(match || ""), hits: lines,
            stderr: String(stderr || "").slice(0, 400) });
        });
    });
  }

  // ---- คุยกับปลั๊กอินอื่นผ่าน /cmd (เส้นเดียวกับที่เอเจนต์ใช้) -------------------
  function pluginCmd(id, payload, timeoutMs = 8000) {
    return new Promise((resolve, reject) => {
      const body = Buffer.from(JSON.stringify(payload), "utf8");
      const req = http.request({
        host: "127.0.0.1", port: OEP_PORT, path: `/plugin/${id}/cmd`, method: "POST",
        headers: { "content-type": "application/json; charset=utf-8", "content-length": body.length },
      }, (res) => {
        let data = "";
        res.setEncoding("utf8");
        res.on("data", (c) => { data += c; });
        res.on("end", () => {
          try { resolve(JSON.parse(data)); }
          catch { reject(new Error(`${id} ตอบไม่ใช่ JSON: ${data.slice(0, 160)}`)); }
        });
      });
      req.setTimeout(timeoutMs, () => req.destroy(new Error(`${id} ไม่ตอบใน ${timeoutMs} ms`)));
      req.on("error", reject);
      req.end(body);
    });
  }

  const guard = createGuard({
    version: (ctx.manifest && ctx.manifest.version) || "0.0.0",
    pollMs: 1000,
    listLogs, readLog: (p) => reader.read(p), invoke, captureOutput,
    leaseStatus: ({ agent, session }) => pluginCmd("studio-lease", { cmd: "status", agent, session }),
    shipBoardSaved: ({ place, by, note }) => pluginCmd("ship-board", { cmd: "saved", place, by, note }),
    store,
    broadcast: (evt, persist) => ctx.broadcast(evt, persist),
    feed: (text, agent) => ctx.feed(text, agent),
    log: (msg) => ctx.log(msg),
    scriptsPresent: () => ({
      save: fs.existsSync(path.join(scriptsDir, "uia_save.ps1")),
      outputGrep: fs.existsSync(path.join(scriptsDir, "uia_output_grep.ps1")),
      capture: fs.existsSync(path.join(scriptsDir, "uia_capture.ps1")),
      dir: scriptsDir,
    }),
  });

  // ================= 🩺 Health Scan (v0.2.0) ====================================
  // อ่านอย่างเดียวทั้งเส้นทาง: ไม่แตะ uia_save.ps1 ไม่ Invoke เมนูไหน ไม่ SendKeys
  // ของเดิมทั้งหมดข้างบนไม่ถูกแตะ — แท็บเซฟยังเดินเส้นเดิมทุกบรรทัด

  const scansDir = path.join(ctx.dataDir, "scans");
  const scanIndexFile = path.join(scansDir, "history.json");
  const configDir = path.join(ctx.pluginDir, "config");

  // กติกา exclude ต้องเป็น "ของที่แก้ได้โดยไม่แตะโค้ด" (spec §1/§2) → วางไว้ใน data/
  // แล้ว seed จาก config/*.default.json ครั้งแรกครั้งเดียว ของที่ผู้ใช้แก้แล้วไม่ถูกเขียนทับ
  function seedConfig(name) {
    const live = path.join(ctx.dataDir, name);
    if (fs.existsSync(live)) return live;
    const def = path.join(configDir, name.replace(/\.json$/, ".default.json"));
    try { if (fs.existsSync(def)) fs.copyFileSync(def, live); } catch (e) { ctx.log(`[${PLUGIN_ID}] seed ${name} ไม่ได้: ${e.message}`); }
    return live;
  }

  // อ่านสดทุกรอบสแกน — แก้ไฟล์แล้วรอบถัดไปเปลี่ยนทันที ไม่ต้อง reload ปลั๊กอิน
  function loadScanConfig() {
    const readJson = (p, fallback) => {
      try { return JSON.parse(fs.readFileSync(p, "utf8")); } catch { return fallback; }
    };
    return {
      anchorExclude: readJson(seedConfig("anchor-exclude.json"), readJson(path.join(configDir, "anchor-exclude.default.json"), {})),
      excludeNames: readJson(seedConfig("exclude-names.json"), readJson(path.join(configDir, "exclude-names.default.json"), [])),
      // v0.2.2 — เพดานของรอบสแกน (findingLimit 120,000 เป็นต้นไป) แก้ได้ที่ data/scan-limits.json
      limits: normalizeLimits(readJson(seedConfig("scan-limits.json"), readJson(path.join(configDir, "scan-limits.default.json"), {}))),
    };
  }

  // 💾 v0.2.2 — การ์ด "เซฟจริงหรือยัง" สำหรับ scan และ status
  //
  // ใช้ตัวอ่าน log คนละตัวกับของ guard โดยตั้งใจ: guard จำ offset ไว้พิสูจน์รอบเซฟที่
  // กำลังวิ่งอยู่ ถ้าการ์ดนี้ไปอ่านด้วยตัวเดียวกันระหว่าง save กำลังรอบรรทัด Saved
  // จะไปกวน baseline ของรอบนั้น — และเส้นทาง save ก็ไม่เคยเรียกฟังก์ชันนี้เลย
  const proofReader = createLogReader(fs);
  async function saveProofNow(input = {}) {
    const place = String(input.place || "");
    const l = listLogs()[0] || null;
    let logText = "";
    try { logText = l ? proofReader.read(l.path) : ""; } catch { logText = ""; }
    let ship = null;
    try { ship = await pluginCmd("ship-board", { cmd: "status", place }); } catch { ship = null; }
    let ledger = null;
    try { ledger = await pluginCmd("ship-board", { cmd: "history", limit: 100, place }); } catch { ledger = null; }
    let runs = [];
    try { runs = store.read().runs || []; } catch { runs = []; }
    return resolveSaveProof({ logScan: scanLog(logText), runs, ledger, shipBoard: ship,
      place, logFile: l ? l.path : null });
  }

  // data/scans/<id>.json = ผลเต็ม · data/scans/history.json = ดัชนีสรุป
  // (ไม่ใช้ data/history.json เพราะนั่นเป็นของประวัติการเซฟเดิม — เขียนทับแล้วแท็บเซฟพัง)
  const { summaryOf } = require("./lib/scan");
  const scanStore = {
    save(result) {
      fs.mkdirSync(scansDir, { recursive: true });
      const f = path.join(scansDir, `${result.id}.json`);
      const tmp = `${f}.${process.pid}.tmp`;
      fs.writeFileSync(tmp, JSON.stringify(result, null, 2));
      fs.renameSync(tmp, f);
      const idx = scanStore.history(1000);
      idx.unshift(summaryOf(result));
      const t2 = `${scanIndexFile}.${process.pid}.tmp`;
      fs.writeFileSync(t2, JSON.stringify(idx.slice(0, 200), null, 2));
      fs.renameSync(t2, scanIndexFile);
      return f;
    },
    history(limit = 20) {
      try { return JSON.parse(fs.readFileSync(scanIndexFile, "utf8")).slice(0, limit); } catch { return []; }
    },
    read(id) {
      try { return JSON.parse(fs.readFileSync(path.join(scansDir, `${String(id).replace(/[^\w.-]/g, "")}.json`), "utf8")); } catch { return null; }
    },
  };

  // scanId → ตัวที่ route /scan-result (หรือ /scan-fail) จะปลุก — แบบเดียวกับ save-preview-gate
  const waitingScans = new Map();

  // onProgress (v0.2.3) — route /scan-batch เรียกกลับทุก pass เพื่อให้ scan-status ขยับจริง
  function runTurn({ agent, prompt, scanId, timeoutMs, onProgress }) {
    if (typeof ctx.runClaude !== "function") {
      const e = new Error("ctx.runClaude ใช้ไม่ได้ — ปลั๊กอินไปถึง Studio ไม่ได้");
      e.reason = "no-agent";
      return Promise.reject(e);
    }
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        const e = new Error(`ไม่มีผลสแกนกลับมาใน ${Math.round(timeoutMs / 60000)} นาที — เทิร์นที่ยืมไปไม่เคยเรียกกลับ`);
        e.reason = "timeout";
        settle(e);
      }, timeoutMs);
      if (timer.unref) timer.unref();

      function settle(err, snap) {
        if (!waitingScans.has(scanId)) return;
        waitingScans.delete(scanId);
        clearTimeout(timer);
        err ? reject(err) : resolve(snap);
      }
      waitingScans.set(scanId, {
        settle, agent, startedAt: Date.now(),
        progress: typeof onProgress === "function" ? onProgress : null,
      });

      let turn;
      try { turn = ctx.runClaude(agent, prompt); }
      catch (e) { return settle(e instanceof Error ? e : new Error(String(e))); }
      if (turn && typeof turn.then === "function") {
        turn.then(
          () => { const e = new Error(`เทิร์นของ ${agent} จบโดยไม่ส่งผลสแกนกลับมา`); e.reason = "turn-died"; settle(e); },
          (e) => { const x = new Error(`เทิร์นของ ${agent} ล้ม: ${String((e && e.message) || e)}`); x.reason = "turn-died"; settle(x); },
        );
      }
    });
  }

  const scanner = createScanner({
    version: (ctx.manifest && ctx.manifest.version) || "0.0.0",
    port: OEP_PORT,
    reg: ctx.reg,
    chunkSrc: () => fs.readFileSync(path.join(ctx.pluginDir, "luau", "health-scan.lua"), "utf8"),
    runTurn,
    // โหมด Edit/Play รู้ได้จากในเทิร์นที่ยืมเท่านั้น (ปลั๊กอินไม่มี MCP client ของตัวเอง)
    // prompt จึงสั่งให้เช็ค get_studio_state ก่อน แล้วยิง /scan-fail reason=studio-in-play
    // โดยไม่เรียก execute_luau เลย และตัว chunk เองก็ error ซ้ำอีกชั้นถ้า RunService:IsRunning()
    studioState: null,
    loadConfig: loadScanConfig,
    readLogText: () => { const l = listLogs()[0]; return l ? reader.read(l.path) : ""; },
    logPath: () => { const l = listLogs()[0]; return l ? l.path : null; },
    shipBoardStatus: ({ place }) => pluginCmd("ship-board", { cmd: "status", place }),
    saveRuns: () => store.read().runs || [],
    shipBoardHistory: ({ place }) => pluginCmd("ship-board", { cmd: "history", limit: 100, place }),
    scanStore,
    broadcast: (evt) => ctx.broadcast(evt),
    feed: (text) => ctx.feed(text),
    log: (m) => ctx.log(m),
    timeoutMs: SCAN_TIMEOUT_MS,
  });

  // ปล่อย cache ของ log ทิ้งหลังจบงาน (ไฟล์ใหญ่ ไม่ต้องกอดไว้ทั้งวัน)
  async function runSave(input) {
    try { return await guard.save(input); }
    finally { reader.reset(); }
  }

  // ---- ภาพ Output pane ไว้แนบเป็นหลักฐาน (ไม่อยู่ใน 3 คำสั่งหลัก แต่ M4 ต้องใช้) --
  function capture(outPath) {
    const script = path.join(scriptsDir, "uia_capture.ps1");
    const out = outPath || path.join(ctx.dataDir, `capture_${Date.now()}.png`);
    return new Promise((resolve) => {
      execFile("powershell.exe",
        ["-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", script, "-Out", out],
        { timeout: PS_TIMEOUT_MS, windowsHide: true },
        (err, stdout, stderr) => resolve({ ok: !err && String(stdout).includes("SAVED"), path: out,
          stdout: String(stdout || ""), stderr: String(stderr || "") }));
    });
  }

  const route = (fn) => (req, res, helpers) => {
    const finish = (r) => {
      res.writeHead(r.status, { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" });
      res.end(JSON.stringify(r.body));
    };
    const go = (input) => Promise.resolve(fn(input)).then(finish).catch((e) => {
      res.writeHead(500, { "content-type": "application/json; charset=utf-8" });
      res.end(JSON.stringify({ ok: false, msg: String((e && e.message) || e) }));
    });
    if (req.method === "POST") helpers.readBody(req, (body) => {
      let p = {}; try { p = JSON.parse(body || "{}"); } catch { p = {}; }
      go(p);
    });
    else go(queryOf(req.url));
  };

  function queryOf(url) {
    const q = String(url).split("?")[1] || "";
    const out = {};
    for (const kv of q.split("&")) {
      if (!kv) continue;
      const i = kv.indexOf("=");
      const k = decodeURIComponent(i < 0 ? kv : kv.slice(0, i));
      out[k] = i < 0 ? "1" : decodeURIComponent(kv.slice(i + 1).replace(/\+/g, " "));
    }
    return out;
  }

  return {
    // เอเจนต์และ panel เรียกเส้นเดียวกัน: POST /plugin/studio-save-guard/cmd
    async onCommand(cmd, args, reply, payload) {
      const input = { ...parseArgs(args), ...stripEnvelope(payload) };
      try {
        if (cmd === "save") {
          const r = await runSave(input);
          // /cmd ตอบ 200 เสมอ — HTTP status จริงจึงติดไปในบอดี้ (แบบเดียวกับ studio-lease)
          return reply({ ...r.body, status: r.status });
        }
        if (cmd === "status") {
          const r = await guard.status(input);
          // saveProof ต่อท้ายอย่างเดียว คีย์เดิมของ guard.status ไม่ถูกแตะ
          return reply({ ...r.body, saveProof: await saveProofNow(input), status: r.status });
        }
        if (cmd === "history") { const r = guard.history(input); return reply({ ...r.body, status: r.status }); }
        if (cmd === "capture") { const r = await capture(input.out); return reply({ ...r, status: r.ok ? 200 : 500 }); }
        // 🩺 v0.2.0 — อ่านอย่างเดียว ไม่ต้องถือ lease (spec §0.4)
        if (cmd === "scan") { const r = scanner.scan(input); return reply({ ...r.body, status: r.status }); }
        if (cmd === "scan-status") { const r = scanner.status(input); return reply({ ...r.body, status: r.status }); }
        if (cmd === "scan-history") { const r = scanner.history(input); return reply({ ...r.body, status: r.status }); }
        return reply({ ok: false, status: 400, msg: `unknown command: ${cmd} (save | status | history | capture | scan | scan-status | scan-history)` });
      } catch (e) {
        ctx.log(`[${PLUGIN_ID}] ${cmd} ล้ม: ${(e && e.stack) || e}`);
        return reply({ ok: false, status: 500, msg: String((e && e.message) || e) });
      }
    },

    routes: {
      save: route(runSave),
      status: route(async (i) => {
        const r = await guard.status(i);
        return { status: r.status, body: { ...r.body, saveProof: await saveProofNow(i) } };
      }),
      history: route((i) => guard.history(i)),
      // สิ่งที่ panel poll: สถานะ + ประวัติในคำขอเดียว
      // v0.2.0 เพิ่มคีย์ scan/scanBusy เข้าไป — คีย์เดิมทุกตัวยังอยู่ครบ ไม่งั้นแท็บเซฟพัง
      state: route(async (i) => {
        const s = await guard.status(i);
        const h = guard.history({ limit: i.limit || 20 });
        const sc = scanner.status();
        return { status: 200, body: {
          ...s.body, history: h.body.runs, logDir,
          scan: scanner.panelView(), scanBusy: sc.body.busy, scanHistory: scanner.history({ limit: 10 }).body.scans,
          saveProof: await saveProofNow(i), scanLimits: sc.body.limits,
        } };
      }),

      // 🩺 POST {scanId, snapshot} — ผลเดินต้นไม้จากเทิร์นที่ยืมไป
      scan: route((i) => { const r = scanner.scan(i); return { status: r.status, body: r.body }; }),
      "scan-status": route(() => scanner.status()),
      "scan-history": route((i) => scanner.history(i)),
      // 🩺 v0.2.2 POST {scanId, batch} — ผลหนึ่ง execute_luau ของการเดินต้นไม้แบบหลายรอบ
      // batch ที่ done:true เป็นตัวปิดรอบ (ไม่ต้องยิง /scan-result ซ้ำ)
      "scan-batch": route((b) => {
        const id = String(b.scanId || "");
        const w = waitingScans.get(id);
        if (!w) return { status: 404, body: { ok: false, msg: `ไม่มีใครรอผลของ ${id}` } };
        let batch = b.batch === undefined ? b.snapshot : b.batch;
        if (typeof batch === "string") { try { batch = JSON.parse(batch); } catch { /* ฟ้องข้างล่าง */ } }
        if (!batch || typeof batch !== "object" || !Array.isArray(batch.parts))
          return { status: 400, body: { ok: false, msg: "batch ต้องเป็นออบเจกต์ที่ chunk คืนมา และต้องมีอาร์เรย์ parts" } };
        if (!Array.isArray(w.batches)) w.batches = [];
        const prev = w.batches.length ? w.batches[w.batches.length - 1] : null;
        const curCursor = Number((batch.state || {}).cursor) || 0;
        const prevCursor = prev ? Number((prev.state || {}).cursor) || 0 : -1;
        // ยิงรอบใหม่แล้ว cursor ไม่ขยับ = ลูปที่ไม่มีวันจบ ปิดรอบแล้วฟ้องดีกว่าปล่อยวน
        if (batch.done !== true && curCursor === prevCursor) {
          const e = new Error(`pass ${w.batches.length + 1} ไม่เดินหน้า (cursor ค้างที่ ${curCursor})`);
          e.reason = "no-progress";
          w.settle(e);
          return { status: 409, body: { ok: false, reason: "no-progress", msg: e.message } };
        }
        w.batches.push(batch);
        const limits = normalizeLimits((loadScanConfig() || {}).limits);
        const tooMany = w.batches.length >= limits.maxPasses;
        // v0.2.3 — บอก scanner ทันทีว่า pass นี้ถึงแล้ว: step/percent ของ scan-status ขยับตรงนี้
        // ที่เดียว (ก่อนหน้านี้ค้าง attach/10% ทั้งรอบ) ล้มก็ไม่เป็นไร ห้ามทำให้ batch ตกหาย
        if (w.progress) {
          try {
            w.progress({
              pass: w.batches.length,
              walked: Number((batch.state || {}).walked) || curCursor,
              parts: w.batches.reduce((n, x) => n + (Array.isArray(x.parts) ? x.parts.length : 0), 0),
              cursor: curCursor,
              done: batch.done === true || tooMany,
            });
          } catch (e) { ctx.log(`[${PLUGIN_ID}] scan progress ล้ม: ${e && e.message}`); }
        }
        if (batch.done === true || tooMany) {
          const snap = mergeBatches(w.batches, { limits });
          w.settle(null, snap);
          return { status: 200, body: { ok: true, done: true, passes: snap.passes, parts: snap.parts.length,
            walked: snap.walked, truncated: snap.truncated, truncatedReason: snap.truncatedReason } };
        }
        const soFar = w.batches.reduce((n, x) => n + (Array.isArray(x.parts) ? x.parts.length : 0), 0);
        return { status: 200, body: { ok: true, done: false, passes: w.batches.length, parts: soFar,
          cursor: curCursor, next: { cursor: curCursor, emitted: (batch.state || {}).emitted || soFar,
            walked: (batch.state || {}).walked || curCursor, baseParts: (batch.state || {}).baseParts || 0,
            pass: w.batches.length } } };
      }),
      "scan-result": route((b) => {
        const w = waitingScans.get(String(b.scanId || ""));
        if (!w) return { status: 404, body: { ok: false, msg: `ไม่มีใครรอผลของ ${b.scanId}` } };
        let snap = b.snapshot;
        if (typeof snap === "string") { try { snap = JSON.parse(snap); } catch { /* ฟ้องข้างล่าง */ } }
        if (!snap || !Array.isArray(snap.parts))
          return { status: 400, body: { ok: false, msg: "snapshot ต้องเป็นออบเจกต์ที่ chunk คืนมา และต้องมีอาร์เรย์ parts" } };
        w.settle(null, snap);
        return { status: 200, body: { ok: true, parts: snap.parts.length, walked: snap.walked || null } };
      }),
      "scan-fail": route((b) => {
        const w = waitingScans.get(String(b.scanId || ""));
        if (!w) return { status: 404, body: { ok: false, msg: `ไม่มีใครรอผลของ ${b.scanId}` } };
        const e = new Error(String(b.msg || b.reason || "เอเจนต์รายงานว่าทำไม่ได้"));
        e.reason = String(b.reason || "turn-died");
        w.settle(e);
        return { status: 200, body: { ok: true } };
      }),
    },
  };

  function stripEnvelope(p) {
    if (!p || typeof p !== "object") return {};
    const { cmd, args, ...rest } = p;
    return rest;
  }
};
