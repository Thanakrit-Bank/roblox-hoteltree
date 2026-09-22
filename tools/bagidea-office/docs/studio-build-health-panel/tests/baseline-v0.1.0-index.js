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
for (const m of ["./lib/guard", "./lib/logscan", "./lib/tailreader"]) {
  try { delete require.cache[require.resolve(m)]; } catch {}
}
const { createGuard, parseArgs, PLUGIN_ID } = require("./lib/guard");
const { createLogReader, listStudioLogs } = require("./lib/tailreader");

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
        if (cmd === "status") { const r = await guard.status(input); return reply({ ...r.body, status: r.status }); }
        if (cmd === "history") { const r = guard.history(input); return reply({ ...r.body, status: r.status }); }
        if (cmd === "capture") { const r = await capture(input.out); return reply({ ...r, status: r.ok ? 200 : 500 }); }
        return reply({ ok: false, status: 400, msg: `unknown command: ${cmd} (save | status | history | capture)` });
      } catch (e) {
        ctx.log(`[${PLUGIN_ID}] ${cmd} ล้ม: ${(e && e.stack) || e}`);
        return reply({ ok: false, status: 500, msg: String((e && e.message) || e) });
      }
    },

    routes: {
      save: route(runSave),
      status: route((i) => guard.status(i)),
      history: route((i) => guard.history(i)),
      // สิ่งที่ panel poll: สถานะ + ประวัติในคำขอเดียว
      state: route(async (i) => {
        const s = await guard.status(i);
        const h = guard.history({ limit: i.limit || 20 });
        return { status: 200, body: { ...s.body, history: h.body.runs, logDir } };
      }),
    },
  };

  function stripEnvelope(p) {
    if (!p || typeof p !== "object") return {};
    const { cmd, args, ...rest } = p;
    return rest;
  }
};
