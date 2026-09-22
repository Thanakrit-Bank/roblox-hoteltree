// 🩺 F. ข้อห้ามของการ์ดใบนี้ (spec §5) — test-plan §F · เช็คแบบ static ไม่ต้องรันอะไร
"use strict";

const test = require("node:test");
const assert = require("node:assert");
const path = require("node:path");
const fs = require("node:fs");
const crypto = require("node:crypto");

const { PLUGIN_DIR } = require("./fixtures");
const PROJECT = path.join(__dirname, "..");
// …/app/workspace/projects/<โปรเจกต์> → ขึ้นไป 3 ชั้นคือ …/app (ของเดิมขึ้นไปแล้วต่อ "app" อีกที
// กลายเป็น …/app/app ที่ไม่มีอยู่จริง F2/F3 จึงข้ามเงียบๆ มาตลอด — 0.2.2 แก้ให้ชี้ถูก)
const APP = path.join(PROJECT, "..", "..", "..");                  // …/app (โฟลเดอร์จริงของออฟฟิศ)
const DEPLOYED = path.join(APP, "plugins", "studio-save-guard");

const SCAN_FILES = ["lib/scan.js", "lib/scanner.js", "lib/scanjob.js", "luau/health-scan.lua", "index.js", "panel.html"];
const read = (f) => fs.readFileSync(path.join(PLUGIN_DIR, f), "utf8");
const sha = (p) => crypto.createHash("sha256").update(fs.readFileSync(p)).digest("hex");

test("F1. ไม่มี SendKeys ในไฟล์ไหนของ scan (ที่เครื่องนี้ ^s ปิดเพลสทิ้ง)", () => {
  for (const f of SCAN_FILES) {
    const code = read(f).split(/\r?\n/).filter((l) => !/^\s*(\/\/|--|<!--)/.test(l)).join("\n");
    assert.ok(!/SendKeys/i.test(code), `${f} มี SendKeys`);
  }
});

// 0.2.2 เปลี่ยนความหมายของข้อนี้: ตอนนี้ deploy ได้แล้ว สิ่งที่ต้องกันคือ "ของที่รันอยู่ต้องเป็น
// ของที่เรารู้จัก" เท่านั้น — ก่อน deploy ต้องเท่ากับรุ่นที่เคยส่งไป (baseline 0.2.1 หรือสำเนาใน backup/)
// หลัง deploy ต้องเท่ากับ source รุ่นปัจจุบันเป๊ะ ห้ามเป็นอย่างที่สาม (มีคนแก้ของที่รันอยู่ในที่)
// 0.2.3 ขยายให้เทียบกับทุกสำเนาใน backup/ ด้วย ไม่งั้นทุก milestone ต้องมาแก้เทสข้อนี้ใหม่
test("F2. ปลั๊กอินที่ deploy อยู่จริงต้องเท่ากับ source ปัจจุบัน หรือรุ่นก่อนหน้าที่เราเก็บสำเนาไว้", () => {
  const backups = (() => {
    const dir = path.join(PROJECT, "backup");
    try { return fs.readdirSync(dir).map((d) => path.join(dir, d)); } catch { return []; }
  })();
  const states = [];
  for (const f of ["index.js", "panel.html", "plugin.json"]) {
    const live = path.join(DEPLOYED, f);
    if (!fs.existsSync(live)) { states.push(`${f}:ไม่มีตัว deploy`); continue; }
    const h = sha(live);
    if (h === sha(path.join(PLUGIN_DIR, f))) { states.push(`${f}:source`); continue; }
    if (h === sha(path.join(__dirname, `baseline-v0.2.1-${f}`))) { states.push(`${f}:0.2.1`); continue; }
    const hit = backups.find((b) => fs.existsSync(path.join(b, f)) && sha(path.join(b, f)) === h);
    if (hit) { states.push(`${f}:${path.basename(hit)}`); continue; }
    assert.fail(`app/plugins/studio-save-guard/${f} ไม่ตรงทั้ง source ปัจจุบัน baseline 0.2.1 และสำเนาใน backup/ — มีคนแก้ของที่รันอยู่ในที่`);
  }
  assert.ok(states.length === 3, states.join(" · "));
});

test("F2b. baseline ของ 0.2.1 ต้องเป็นสำเนาที่ deploy อยู่จริงตอนเริ่ม 0.2.2 (ห้ามแก้ย้อนหลัง)", () => {
  const m = JSON.parse(fs.readFileSync(path.join(__dirname, "baseline-v0.2.1-plugin.json"), "utf8"));
  assert.equal(m.version, "0.2.1", "baseline ต้องเป็น 0.2.1 จริงๆ");
  assert.equal(m.id, "studio-save-guard");
  for (const f of ["guard.js", "logscan.js", "tailreader.js", "scan.js", "scanjob.js", "scanner.js"]) {
    assert.ok(fs.existsSync(path.join(__dirname, "baseline-v0.2.1-lib", f)), `ขาด baseline ของ lib/${f}`);
  }
});

test("F2c. ของเดิมที่ 0.2.2 ห้ามแตะ ต้องเท่า baseline 0.2.1 ทุกไบต์ (เส้นทาง save ทั้งเส้น)", () => {
  for (const f of ["guard.js", "logscan.js", "tailreader.js"]) {
    assert.equal(sha(path.join(PLUGIN_DIR, "lib", f)), sha(path.join(__dirname, "baseline-v0.2.1-lib", f)),
      `lib/${f} ถูกแก้ใน 0.2.2 — การ์ดสั่งว่าค่า ok ของ save ต้องไม่เปลี่ยน`);
  }
  for (const f of ["uia_save.ps1", "uia_output_grep.ps1", "uia_capture.ps1"]) {
    const live = path.join(DEPLOYED, "scripts", f);
    if (fs.existsSync(live)) assert.equal(sha(path.join(PLUGIN_DIR, "scripts", f)), sha(live), `scripts/${f} ถูกแก้`);
  }
});

test("F3. ของเดิมที่ยืมมาใช้ต้องเหมือนตัว deploy เป๊ะ — ยืมโดย require ไม่ใช่ลอกมาแก้", () => {
  for (const f of ["lib/guard.js", "lib/logscan.js", "lib/tailreader.js",
                   "scripts/uia_save.ps1", "scripts/uia_output_grep.ps1", "scripts/uia_capture.ps1"]) {
    const live = path.join(DEPLOYED, f);
    if (!fs.existsSync(live)) continue;
    assert.equal(sha(path.join(PLUGIN_DIR, f)), sha(live), `${f} ถูกแก้ — spec §5 ห้ามลอกมาแก้ในที่`);
  }
});

test("F4. ไม่มีอะไรใน M2 ไปแตะ daemon/ หรือ app/plugins/", () => {
  for (const f of SCAN_FILES) {
    const code = read(f).split(/\r?\n/).filter((l) => !/^\s*(\/\/|--|<!--)/.test(l)).join("\n");
    assert.ok(!/daemon[\\/]/.test(code), `${f} อ้างถึง daemon/`);
    assert.ok(!/app[\\/]plugins/.test(code), `${f} อ้างถึง app/plugins/`);
  }
  // เทสเองก็ห้ามเขียนลงของจริง — อ่านอย่างเดียวเท่านั้น
  for (const t of fs.readdirSync(__dirname).filter((n) => n.startsWith("hp-") && n.endsWith(".test.js"))) {
    const src = fs.readFileSync(path.join(__dirname, t), "utf8");
    const writes = src.match(/fs\.(writeFileSync|rmSync|unlinkSync|copyFileSync|appendFileSync)/g) || [];
    for (const w of writes) {
      assert.ok(/tmpdir|os\.tmpdir/.test(src), `${t} เขียนไฟล์ (${w}) โดยไม่ได้อยู่ใน temp dir`);
    }
  }
});

test("F5. ไม่มี commit / Play / Save / Publish ในทุกเส้นทางของ scan และในเทส", () => {
  const files = [...SCAN_FILES.map((f) => path.join(PLUGIN_DIR, f)),
                 ...fs.readdirSync(__dirname).filter((n) => n.startsWith("hp-")).map((n) => path.join(__dirname, n))];
  for (const p of files) {
    // ตัดคอมเมนต์ และตัด "บรรทัดที่เป็น regex literal ล้วน" ออก — รายการ FORBIDDEN ใน scanjob.js
    // ต้องเอ่ยชื่อคำสั่งต้องห้ามได้ ไม่งั้นมันกันอะไรไม่ได้เลย (เช่นเดียวกับ assert ในเทสชุดนี้)
    const code = fs.readFileSync(p, "utf8").split(/\r?\n/)
      .filter((l) => !/^\s*(\/\/|--|<!--|\*)/.test(l))
      .filter((l) => !/^\s*\/.*\/[gimsuy]*,?\s*$/.test(l))
      .filter((l) => !/assert\.(ok|throws|match)/.test(l))
      .filter((l) => !/forbidden-sample/.test(l))
      .join("\n");
    const name = path.basename(p);
    assert.ok(!/git\s+commit/.test(code), `${name} มี git commit`);
    assert.ok(!/start_stop_play/.test(code), `${name} เรียก start_stop_play`);
    assert.ok(!/\bSavePlace\b|\bPublishPlace\b/.test(code), `${name} เรียกคำสั่งเซฟ/publish`);
  }
});

test("F6. luau/health-scan.lua ไม่มีคำสั่งเขียนค่าใดๆ — อ่านอย่างเดียวจริง", () => {
  const lua = read("luau/health-scan.lua").split(/\r?\n/).filter((l) => !/^\s*--/.test(l)).join("\n");
  // ห้ามมีการ assign ลง property ของ instance เช่น x.Anchored = true / child.CFrame = ...
  const assigns = lua.match(/\b[\w.\]]+\.(Anchored|CFrame|Position|Parent|Name|Size|Transparency|Material|Color)\s*=[^=]/g) || [];
  assert.deepEqual(assigns, [], `เจอการเขียนค่า: ${assigns.join(" | ")}`);
  for (const bad of [":Destroy(", ":Remove(", ":Clone(", "Instance.new", ":SetAttribute(", ":Save(", ":Play("]) {
    assert.ok(!lua.includes(bad), `chunk มี ${bad}`);
  }
  assert.match(lua, /RunService:IsRunning\(\)/, "ต้องมีด่านปฏิเสธโหมด Play อยู่ในตัว chunk เอง");
});

// เดิมข้อนี้ล็อกว่า version ต้องเป็น "0.2.0" เป๊ะ — 0.2.1 ก็ขวางทันที เปลี่ยนเป็น
// "ต้องเป็น 0.2.x และไม่ต่ำกว่า 0.2.1" (บั๊ก no-changes ถูกแก้ตั้งแต่ 0.2.1)
test("F7. plugin.json ประกาศครบและเป็น 0.2.1 ขึ้นไป โดยคำสั่งเดิมยังอยู่", () => {
  const m = JSON.parse(read("plugin.json"));
  assert.match(m.version, /^0\.2\.\d+$/, "สายนี้คือ 0.2.x");
  assert.ok(Number(m.version.split(".")[2]) >= 1, `version ${m.version} เก่ากว่า 0.2.1 (ยังมีบั๊ก no-changes)`);
  const names = m.commands.map((c) => c.name);
  for (const need of ["save", "status", "history", "capture", "scan", "scan-status", "scan-history"]) {
    assert.ok(names.includes(need), `ขาดคำสั่ง ${need}`);
  }
  for (const c of m.commands) assert.ok(c.desc && c.desc.length > 20, `คำสั่ง ${c.name} ต้องมีคำอธิบายที่อ่านรู้เรื่อง`);
  for (const f of ["lib/scan.js", "lib/scanner.js", "lib/scanjob.js", "luau/health-scan.lua",
                   "config/anchor-exclude.default.json", "config/exclude-names.default.json"]) {
    assert.ok(fs.existsSync(path.join(PLUGIN_DIR, f)), `ขาดไฟล์ ${f}`);
  }
});
