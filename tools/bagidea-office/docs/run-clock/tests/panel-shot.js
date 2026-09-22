// Not a test — the proof that panel.html actually renders (docs/proof-m2.md).
//
// Boots the real plugin on a throwaway port with two seeded runs, serves panel.html the
// way the daemon does, takes a headless screenshot, and shuts the server down. No window
// is opened on the owner's screen and nothing is left listening.
//
//   node tests/panel-shot.js out/panel-m2.png
"use strict";

const fs = require("fs");
const http = require("http");
const path = require("path");
const { spawn } = require("child_process");

const { loadPlugin, tmpDir } = require("./helpers");

const PLUGIN = path.join(__dirname, "..", "plugin");
const outArg = process.argv[2] || path.join(__dirname, "..", "out", "panel-m2.png");
const OUT = path.isAbsolute(outArg) ? outArg : path.join(process.cwd(), outArg);

const BROWSERS = [
  "C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe",
  "C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe",
];

function readBody(req, cb) {
  let b = ""; req.setEncoding("utf8");
  req.on("data", (c) => { b += c; }); req.on("end", () => cb(b));
}

(async () => {
  const dir = tmpDir("panel");
  const { mod } = loadPlugin(dir);

  // Two runs with real history behind them: one young, one at T-5 with three
  // checkpoints already said — the state the panel exists to show.
  mod.onEvent("task.started", { task: "wmubqb5z5v", agent: "oribe-souta", session: "sess-1", title: "⏱ Run Clock M2 — build ปลั๊กอิน" });
  mod.onEvent("task.started", { task: "wmubpmffkn", agent: "rin-akatsuki", session: "sess-2", title: "M3 acceptance" });
  const f = path.join(dir, "runs.json");
  const all = JSON.parse(fs.readFileSync(f, "utf8"));
  all["wmubqb5z5v"].startedAt = Date.now() - 26 * 60000;
  all["wmubpmffkn"].startedAt = Date.now() - 4 * 60000;
  fs.writeFileSync(f, JSON.stringify(all), "utf8");

  const server = http.createServer((req, res) => {
    const m = req.url.match(/^\/plugin\/run-clock\/(.+?)(\?|$)/);
    if (!m) { res.writeHead(404); return res.end(); }
    const sub = m[1];
    if (sub === "panel" || sub === "panel.html") {
      res.writeHead(200, { "content-type": "text/html; charset=utf-8" });
      return res.end(fs.readFileSync(path.join(PLUGIN, "panel.html")));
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

  // Fire the three checkpoints the older run has crossed, through the real route.
  await fetch(`http://127.0.0.1:${port}/plugin/run-clock/fired`, {
    method: "POST", headers: { "content-type": "application/json" },
    body: JSON.stringify({ task: "wmubqb5z5v", checkpoints: ["15", "22", "25"] }),
  });

  const browser = BROWSERS.find((b) => fs.existsSync(b));
  if (!browser) { console.error("no headless browser found"); server.close(); process.exit(1); }
  fs.mkdirSync(path.dirname(OUT), { recursive: true });

  const profile = tmpDir("chrome-profile");
  const code = await new Promise((resolve) => {
    const child = spawn(browser, [
      "--headless=new", "--disable-gpu", "--hide-scrollbars",
      "--user-data-dir=" + profile,
      "--window-size=620,520",
      "--virtual-time-budget=4000",          // let the panel's first fetch land
      "--screenshot=" + OUT,
      `http://127.0.0.1:${port}/plugin/run-clock/panel`,
    ], { stdio: "ignore" });
    child.on("close", resolve);
  });

  await new Promise((r) => server.close(r));    // nothing is left running
  const okFile = fs.existsSync(OUT) && fs.statSync(OUT).size > 0;
  console.log(JSON.stringify({ ok: okFile, exit: code, out: OUT, bytes: okFile ? fs.statSync(OUT).size : 0 }));
  process.exit(okFile ? 0 : 1);
})();
