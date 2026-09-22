// ไม่ใช่เทส — ถ่ายภาพแท็บ 🩺 Health Scan ที่มี "ผลจริง" ของปลั๊กอินที่ deploy แล้ว
//
// ต่างจาก tests/panel-shot.js: ตัวนั้นบูตปลั๊กอินบนพอร์ตชั่วคราวแล้วป้อน snapshot ปลอม
// ตัวนี้ไม่บูตอะไรเลย — มันคือ proxy บางๆ ที่ยิงต่อไปที่ daemon ตัวจริง 127.0.0.1:8787
// เหตุที่ต้องมี proxy: panel เลือกแท็บจาก localStorage ของ origin ตัวเอง จะ set ค่าได้
// ก็ต้องเป็น origin เดียวกัน — เปิด http://127.0.0.1:8787 ตรงๆ แล้วสั่ง set ไม่ได้
// ข้อมูลทุกตัวเลขในภาพมาจาก /plugin/studio-save-guard/state ของ daemon จริง
// ไม่เปิดหน้าต่างให้เจ้าของรำคาญ (headless) และปิดเซิร์ฟเวอร์ทิ้งทุกทาง
//
//   node tests/panel-shot-live.js out/m4/panel-health-m4.png
"use strict";

const fs = require("node:fs");
const os = require("node:os");
const http = require("node:http");
const path = require("node:path");
const { spawn } = require("node:child_process");

const ID = "studio-save-guard";
const UP = { host: "127.0.0.1", port: 8787 };
const outArg = process.argv[2] || path.join(__dirname, "..", "out", "m4", "panel-health-m4.png");
const OUT = path.isAbsolute(outArg) ? outArg : path.join(process.cwd(), outArg);
const BROWSERS = [
  "C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe",
  "C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe",
];

(async () => {
  const server = http.createServer((req, res) => {
    // หน้าเดียวที่ proxy ตอบเอง: ตั้งแท็บไว้ที่ health แล้วเด้งเข้า panel
    if (req.url === "/go") {
      res.writeHead(200, { "content-type": "text/html; charset=utf-8" });
      return res.end('<!doctype html><meta charset="utf-8"><script>' +
        `localStorage.setItem("ssg.tab","health");location.replace("/plugin/${ID}/panel");` +
        "</script>");
    }
    const chunks = [];
    req.on("data", (c) => chunks.push(c));
    req.on("end", () => {
      const body = Buffer.concat(chunks);
      const headers = { ...req.headers, host: `${UP.host}:${UP.port}`, "x-bagidea-ui": "1" };
      const isPanel = /\/panel(\.html)?$/.test(req.url.split("?")[0]);
      const up = http.request({ ...UP, method: req.method, path: req.url, headers }, (r) => {
        // หน้า panel: ต่อสคริปต์ 1 ก้อนท้ายไฟล์ที่ "กดหุบการ์ดชื่อซ้ำ" ให้เหมือนคนกด —
        // 222 กลุ่มดันการ์ด anchor/save-proof ตกจอไป ภาพเดียวจะไม่เห็นครบทั้งสามกลุ่ม
        // มันกดปุ่มเท่านั้น ไม่แตะตัวเลขใดๆ ตัวเลขทั้งหมดยังมาจาก /state ของ daemon จริง
        if (!isPanel) { res.writeHead(r.statusCode || 502, r.headers); return r.pipe(res); }
        const buf = [];
        r.on("data", (c) => buf.push(c));
        r.on("end", () => {
          const html = Buffer.concat(buf).toString("utf8") + `
<script>
(function () {
  let n = 0;
  const t = setInterval(function () {
    const heads = document.querySelectorAll("#tab-health .group > header");
    for (const h of heads) if (/ซ้อน|ซ้ำ/.test(h.textContent) && h.getAttribute("aria-expanded") === "true") h.click();
    if (heads.length || ++n > 30) clearInterval(t);
  }, 150);
})();
</script>`;
          const h2 = { ...r.headers };
          delete h2["content-length"];
          res.writeHead(r.statusCode || 502, h2);
          res.end(html);
        });
      });
      up.on("error", (e) => { res.writeHead(502); res.end(String(e.message)); });
      if (body.length) up.write(body);
      up.end();
    });
  });
  await new Promise((r) => server.listen(0, "127.0.0.1", r));
  const port = server.address().port;

  const browser = BROWSERS.find((b) => fs.existsSync(b));
  if (!browser) { console.error("ไม่เจอเบราว์เซอร์สำหรับ headless"); server.close(); process.exit(1); }
  fs.mkdirSync(path.dirname(OUT), { recursive: true });
  const profile = fs.mkdtempSync(path.join(os.tmpdir(), "hp-live-profile-"));
  const code = await new Promise((resolve) => {
    const child = spawn(browser, [
      "--headless=new", "--disable-gpu", "--hide-scrollbars",
      "--user-data-dir=" + profile,
      "--window-size=560,1100",
      "--virtual-time-budget=8000",
      "--screenshot=" + OUT,
      `http://127.0.0.1:${port}/go`,
    ], { stdio: "ignore" });
    child.on("close", resolve);
  });

  await new Promise((r) => server.close(r));
  const ok = fs.existsSync(OUT) && fs.statSync(OUT).size > 0;
  console.log(JSON.stringify({ ok, exit: code, out: OUT, bytes: ok ? fs.statSync(OUT).size : 0 }, null, 2));
  process.exit(ok ? 0 : 1);
})();
