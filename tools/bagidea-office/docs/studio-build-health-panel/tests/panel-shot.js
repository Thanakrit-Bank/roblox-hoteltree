// ไม่ใช่เทส — หลักฐานว่า panel.html แท็บ 🩺 Health Scan เรนเดอร์ได้จริง
//
// บูตปลั๊กอินตัวจริงบนพอร์ตชั่วคราว ป้อน snapshot ปลอมเข้าทาง route /scan-result เส้นจริง
// (ไม่เปิด Studio ไม่แตะ daemon ตัวจริง — ship-board/log เป็นของปลอมในพอร์ตเดียวกันนี้)
// แล้วถ่ายภาพแบบ headless ปิดเซิร์ฟเวอร์ทิ้งทุกครั้ง ไม่เปิดหน้าต่างให้เจ้าของรำคาญ
//
//   node tests/panel-shot.js out/panel-health-m2.png
"use strict";

const fs = require("node:fs");
const os = require("node:os");
const http = require("node:http");
const path = require("node:path");
const { spawn } = require("node:child_process");

const PLUGIN = path.join(__dirname, "..", "plugin");
const { fixtureB, logWithSave } = require("./fixtures");

const outArg = process.argv[2] || path.join(__dirname, "..", "out", "panel-health-m2.png");
const OUT = path.isAbsolute(outArg) ? outArg : path.join(process.cwd(), outArg);
const BROWSERS = [
  "C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe",
  "C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe",
];

const tmp = (tag) => fs.mkdtempSync(path.join(os.tmpdir(), `hp-${tag}-`));
const readBody = (req, cb) => { let b = ""; req.setEncoding("utf8"); req.on("data", (c) => { b += c; }); req.on("end", () => cb(b)); };

(async () => {
  const dataDir = tmp("data");
  const logDir = tmp("logs");
  fs.writeFileSync(path.join(logDir, "0.739_20260922T033000Z_Studio_ABCDE_last.log"), logWithSave(), "utf8");

  // เซิร์ฟเวอร์เดียวทำสองหน้าที่: เป็น daemon ปลอมให้ panel และเป็น ship-board ปลอมให้ปลั๊กอิน
  const server = http.createServer((req, res) => {
    const m = String(req.url).match(/^\/plugin\/([\w-]+)\/(.+?)(\?|$)/);
    if (!m) { res.writeHead(404); return res.end(); }
    const [, id, sub] = m;
    if (id === "ship-board") {
      return readBody(req, () => {
        res.writeHead(200, { "content-type": "application/json; charset=utf-8" });
        res.end(JSON.stringify({ ok: true, places: [{ place: "136109169657302", pendingSaves: 2 }] }));
      });
    }
    if (sub === "panel" || sub === "panel.html") {
      res.writeHead(200, { "content-type": "text/html; charset=utf-8" });
      return res.end(fs.readFileSync(path.join(PLUGIN, "panel.html")));
    }
    // เปิดที่แท็บ Health เลย (panel จำแท็บไว้ใน localStorage ของ origin เดียวกันนี้)
    if (sub === "panel-health") {
      res.writeHead(200, { "content-type": "text/html; charset=utf-8" });
      return res.end('<!doctype html><meta charset="utf-8"><script>localStorage.setItem("ssg.tab","health");location.replace("panel");</script>');
    }
    if (sub === "cmd") {
      return readBody(req, (body) => {
        let p = {}; try { p = JSON.parse(body || "{}"); } catch {}
        mod.onCommand(p.cmd, p.args, (data) => {
          res.writeHead(200, { "content-type": "application/json; charset=utf-8" });
          res.end(JSON.stringify(data));
        }, p);
      });
    }
    if (mod.routes && mod.routes[sub]) return mod.routes[sub](req, res, { readBody });
    res.writeHead(404); res.end();
  });
  await new Promise((r) => server.listen(0, "127.0.0.1", r));
  const port = server.address().port;

  // ปลั๊กอินต้องคุยกับ ship-board ผ่านพอร์ตปลอมนี้ ไม่ใช่ daemon ตัวจริง
  process.env.OEP_PORT = String(port);
  process.env.SSG_LOG_DIR = logDir;
  delete require.cache[require.resolve(path.join(PLUGIN, "index.js"))];
  const mod = require(path.join(PLUGIN, "index.js"))({
    dataDir, pluginDir: PLUGIN, manifest: { id: "studio-save-guard", version: "0.2.0" },
    log: () => {}, broadcast: () => {}, feed: () => {},
    reg: { agents: { "oribe-souta": { tools: ["mcp:roblox_studio"] } } },
    runClaude: () => new Promise(() => {}),   // เทิร์นที่ "ยืม" ไป — ไม่มีเอเจนต์จริงในเครื่องนี้
  });

  // เริ่มรอบสแกนผ่านคำสั่งจริง แล้วป้อนผลกลับทาง route จริง
  const started = await new Promise((r) => mod.onCommand("scan", "", r, { cmd: "scan", place: "136109169657302" }));
  const snap = fixtureB();
  // ให้เลขในภาพดูเหมือนของจริงหลังแก้ 2026-09-21: ไม่ anchor ≈1 + HumanoidRootPart ที่ต้องฟ้อง
  await fetch(`http://127.0.0.1:${port}/plugin/studio-save-guard/scan-result`, {
    method: "POST", headers: { "content-type": "application/json" },
    body: JSON.stringify({ scanId: started.scanId, snapshot: snap }),
  });
  await new Promise((r) => setTimeout(r, 400));

  const browser = BROWSERS.find((b) => fs.existsSync(b));
  if (!browser) { console.error("ไม่เจอเบราว์เซอร์สำหรับ headless"); server.close(); process.exit(1); }
  fs.mkdirSync(path.dirname(OUT), { recursive: true });
  const profile = tmp("profile");
  const code = await new Promise((resolve) => {
    const child = spawn(browser, [
      "--headless=new", "--disable-gpu", "--hide-scrollbars",
      "--user-data-dir=" + profile,
      "--window-size=560,760",
      "--virtual-time-budget=4000",
      "--screenshot=" + OUT,
      `http://127.0.0.1:${port}/plugin/studio-save-guard/panel-health`,
    ], { stdio: "ignore" });
    child.on("close", resolve);
  });

  await new Promise((r) => server.close(r));   // ไม่ทิ้งอะไรค้างบนเครื่องเจ้าของ
  const ok = fs.existsSync(OUT) && fs.statSync(OUT).size > 0;
  const stored = JSON.parse(fs.readFileSync(path.join(dataDir, "scans", `${started.scanId}.json`), "utf8"));
  console.log(JSON.stringify({
    ok, exit: code, out: OUT, bytes: ok ? fs.statSync(OUT).size : 0,
    scanId: started.scanId,
    unanchored: stored.unanchored.map((u) => u.path),
    excluded: stored.unanchoredExcludedCount,
    dup: stored.duplicateNames.map((g) => `${g.name}×${g.count}`),
    saveProof: stored.saveProof,
  }, null, 2));
  process.exit(ok ? 0 : 1);
})();
