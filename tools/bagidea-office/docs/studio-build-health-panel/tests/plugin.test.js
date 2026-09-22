// เทสฝั่ง "ของจริง" ของปลั๊กอิน: manifest, index.js กับ ctx ปลอม, ตัวอ่าน log แบบต่อท้าย
// และกฎห้ามของการ์ดใบนี้ในสคริปต์ PowerShell — ยังไม่ต้องมี Studio และไม่เรียก powershell
// รันด้วย:  node --test tests/plugin.test.js
"use strict";

const test = require("node:test");
const assert = require("node:assert");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");

const PLUGIN_DIR = path.join(__dirname, "..", "plugin");
const { createLogReader, listStudioLogs } = require(path.join(PLUGIN_DIR, "lib", "tailreader"));
const { scanLog } = require(path.join(PLUGIN_DIR, "lib", "logscan"));
const { LINES } = require("./helpers");

const readScript = (n) => fs.readFileSync(path.join(PLUGIN_DIR, "scripts", n), "utf8");
// ตรวจ "โค้ด" ไม่ใช่คำอธิบาย — คอมเมนต์ในไฟล์พูดถึง SendKeys/MainWindowHandle ไว้เตือนตัวเอง
const code = (n) => readScript(n).split(/\r?\n/).filter((l) => !/^\s*#/.test(l)).join("\n");
const SCRIPTS = ["uia_save.ps1", "uia_output_grep.ps1", "uia_capture.ps1"];

test("25. plugin.json ถูกต้องและประกาศคำสั่งครบตามการ์ด", () => {
  const m = JSON.parse(fs.readFileSync(path.join(PLUGIN_DIR, "plugin.json"), "utf8"));
  assert.equal(m.id, "studio-save-guard");
  assert.ok(m.name.startsWith("💾"), "ชื่อต้องขึ้นต้นด้วย emoji — มันคือไอคอนในหน้า PLUGINS");
  assert.equal(m.panel, "panel.html");
  const names = m.commands.map((c) => c.name);
  for (const need of ["save", "status", "history"]) assert.ok(names.includes(need), `ขาดคำสั่ง ${need}`);
  for (const c of m.commands) assert.ok(c.desc && c.desc.length > 20, `คำสั่ง ${c.name} ต้องมีคำอธิบายที่อ่านรู้เรื่อง`);
  for (const f of ["index.js", "panel.html", ...SCRIPTS.map((s) => path.join("scripts", s))]) {
    assert.ok(fs.existsSync(path.join(PLUGIN_DIR, f)), `ขาดไฟล์ ${f}`);
  }
});

test("26. สคริปต์ UIA ไม่มีสิ่งต้องห้ามของการ์ดนี้ (SendKeys / Publish to Roblox / Play)", () => {
  for (const n of SCRIPTS) {
    const s = code(n);
    assert.ok(!/SendKeys/i.test(s), `${n} ใช้ SendKeys — ที่เครื่องนี้ ^s ปิดเพลสทิ้ง`);
    assert.ok(!/Publish to Roblox/i.test(s), `${n} ไปแตะ Publish to Roblox`);
    assert.ok(!/\bStart-Process\b|\bPlay\b.*Invoke/i.test(s), `${n} ดูเหมือนจะสั่ง Play`);
  }
  const save = code("uia_save.ps1");
  assert.ok(/\$MENU_ITEM\s*=\s*"Save to Roblox"/.test(save), "ต้องล็อกชื่อเมนูไว้ตรงๆ");
  assert.equal((save.match(/\.Invoke\(\)/g) || []).length, 1, "ต้องมี Invoke ที่เดียวในไฟล์");
});

test("27. สคริปต์ทั้งสามหาหน้าต่างด้วย UIA RootElement + ClassName ไม่ใช่ MainWindowHandle ของโปรเซส", () => {
  for (const n of SCRIPTS) {
    const s = code(n);
    assert.ok(/RootElement\.FindAll/.test(s), `${n} ไม่ได้เดิน RootElement`);
    assert.ok(/ClassName -eq 'RBX::Studio::MainWindow'/.test(s), `${n} ไม่ได้เทียบ ClassName`);
    assert.ok(!/MainWindowHandle/.test(s), `${n} ยังใช้ MainWindowHandle — เมนูเปิดค้างแล้วจะชี้ผิดบาน`);
    assert.ok(/Get-Process -Name \$ProcessName/.test(s), `${n} ต้องหาโปรเซสตามชื่อ ไม่ฮาร์ดโค้ด pid`);
    assert.ok(!/\b(Stop-Process|Remove-Item|Set-Content)\b/.test(s), `${n} มีคำสั่งที่เขียน/ฆ่าของ`);
  }
});

test("28. uia_save.ps1 หุบเมนู File ทุกทางออก (สำเร็จ / dry run / throw)", () => {
  const s = code("uia_save.ps1");
  assert.ok(/function Close-FileMenu/.test(s));
  assert.ok((s.match(/Close-FileMenu \$exp/g) || []).length >= 3, "ต้องเรียก Collapse ทั้งตอนสำเร็จ ตอน dry run และใน catch");
  assert.ok(/catch \{\s*\n\s*Close-FileMenu \$exp/.test(s), "ทางที่ throw ก็ต้องหุบเมนูก่อน");
  assert.ok(/\$DryRun/.test(s) && /DRYRUN_OK/.test(s), "ต้องมีโหมด -DryRun ที่ไม่กด");
});

test("29. ตัวอ่าน log แบบต่อท้าย: อ่านครั้งแรกเต็ม แล้วอ่านเฉพาะไบต์ที่งอก", () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "ssg-"));
  const file = path.join(dir, "0.739_20260921T123208Z_Studio_AAAAA_last.log");
  fs.writeFileSync(file, LINES.noise() + "\n", "utf8");

  let fullReads = 0, tailReads = 0;
  const spy = { ...fs,
    readFileSync: (...a) => { fullReads++; return fs.readFileSync(...a); },
    readSync: (...a) => { tailReads++; return fs.readSync(...a); } };
  const r = createLogReader(spy);

  const first = r.read(file);
  assert.equal(fullReads, 1);
  assert.equal(scanLog(first).saved.length, 0);

  fs.appendFileSync(file, [LINES.publish(), LINES.saving(), LINES.cloud(), LINES.saved()].join("\n") + "\n", "utf8");
  const second = r.read(file);
  assert.equal(fullReads, 1, "ครั้งที่สองต้องไม่อ่านทั้งไฟล์ซ้ำ");
  assert.equal(tailReads, 1);
  const s = scanLog(second);
  assert.equal(s.saved.length, 1);
  assert.equal(s.saved[0].place, "ต้นไม้เก่าเเก่ เเละ โรงเเรม", "UTF-8 ไทยต้องไม่เพี้ยนตอนต่อไบต์");
  assert.equal(s.publish2.length, 1);

  // log ถูกหมุน (ไฟล์สั้นลง) → กลับไปอ่านเต็มไฟล์ใหม่ ไม่ใช่ต่อท้ายมั่ว
  fs.writeFileSync(file, "สั้น\n", "utf8");
  const third = r.read(file);
  assert.equal(fullReads, 2);
  assert.ok(third.length < second.length);

  assert.equal(listStudioLogs(dir, fs).length, 1);
  assert.equal(listStudioLogs(path.join(dir, "ไม่มีจริง"), fs).length, 0);
  fs.rmSync(dir, { recursive: true, force: true });
});

test("30. index.js โหลดได้กับ ctx ปลอม และตอบ status / history / คำสั่งแปลกๆ โดยไม่แตะ Studio", async () => {
  const dataDir = fs.mkdtempSync(path.join(os.tmpdir(), "ssg-data-"));
  const logDir = fs.mkdtempSync(path.join(os.tmpdir(), "ssg-logs-"));
  fs.writeFileSync(path.join(logDir, "0.739_20260921T123208Z_Studio_BBBBB_last.log"),
    [LINES.publish(), LINES.saving(), LINES.cloud(), LINES.saved()].join("\n") + "\n", "utf8");
  process.env.SSG_LOG_DIR = logDir;

  const manifest = JSON.parse(fs.readFileSync(path.join(PLUGIN_DIR, "plugin.json"), "utf8"));
  const sent = [];
  const ctx = { dataDir, pluginDir: PLUGIN_DIR, manifest, reg: { agents: {} },
    broadcast: (e) => sent.push(e), feed: () => {}, log: () => {} };
  const mod = require(path.join(PLUGIN_DIR, "index.js"))(ctx);
  const call = (cmd, args) => new Promise((res) => mod.onCommand(cmd, args, res, { cmd, ...(args || {}) }));

  const st = await call("status", {});
  assert.equal(st.ok, true);
  assert.equal(st.version, manifest.version);
  assert.equal(st.runs, 0);
  assert.equal(st.logsFound, 1);
  assert.ok(st.log.path.endsWith("_last.log"));
  assert.deepEqual([st.scripts.save, st.scripts.outputGrep, st.scripts.capture], [true, true, true]);

  const h = await call("history", { limit: 5 });
  assert.equal(h.ok, true);
  assert.deepEqual(h.runs, []);

  const bad = await call("ลบเกมทิ้ง", {});
  assert.equal(bad.ok, false);
  assert.equal(bad.status, 400);

  // save ที่อินพุตไม่ผ่าน ต้องตายตั้งแต่ก่อนจะไปคุยกับ daemon หรือเรียก powershell
  const badSave = await call("save", { agent: "", place: "" });
  assert.equal(badSave.status, 400);
  assert.equal(badSave.ok, false);

  // v0.2.0 (Health Panel M2): route เดิม 4 เส้นต้องอยู่ครบ — แต่ใบนี้เพิ่ม scan* เข้ามาตาม
  // docs/spec.md §0 จึงเช็ค "มีครบ" แทน "มีเท่านี้เป๊ะ" (เทสฝั่ง regression อยู่ใน hp-g)
  for (const r of ["history", "save", "state", "status"]) {
    assert.ok(Object.keys(mod.routes).includes(r), `route เดิม ${r} หายไป`);
  }
  delete process.env.SSG_LOG_DIR;
  fs.rmSync(dataDir, { recursive: true, force: true });
  fs.rmSync(logDir, { recursive: true, force: true });
});

test("31. log ของ Studio ตัวจริงบนเครื่องนี้ยังอ่านออกด้วย scanLog เดิม", (t) => {
  const dir = path.join(process.env.LOCALAPPDATA || "", "Roblox", "logs");
  const logs = listStudioLogs(dir, fs);
  if (!logs.length) return t.skip("เครื่องนี้ไม่มี *_Studio_*_last.log");
  const withSave = logs.slice(0, 5).map((l) => ({ l, s: scanLog(createLogReader(fs).read(l.path)) }))
    .find((x) => x.s.saved.length > 0);
  if (!withSave) return t.skip("ห้าไฟล์ล่าสุดไม่มีรอบเซฟให้ตรวจ");
  assert.ok(withSave.s.publish2.length >= withSave.s.saved.length,
    "ทุกครั้งที่ Saved new changes ต้องมี publishType=2 นำมาก่อน");
  assert.ok(withSave.s.cloud.length >= 1, "ต้องเจอ StudioSavePlaceToCloud ใน log จริง");
  assert.equal(withSave.s.publishOther.length, 0, "log จริงของการเซฟต้องไม่มี publishType อื่น");
  t.diagnostic(`${path.basename(withSave.l.path)}: saved=${withSave.s.saved.length} publishType2=${withSave.s.publish2.length} cloud=${withSave.s.cloud.length}`);
});

// 0.2.1: ด่านกันถอยหลัง — ถ้าไฟล์ log ของรอบ ssg_1790068941376 ยังอยู่บนเครื่องนี้
// บรรทัด No changes ของมันต้องถูก scanLog เห็น (ของจริง ไม่ใช่ fixture ที่เราพิมพ์เอง)
test("32. [0.2.1] บรรทัด No changes ของจริงในไฟล์ log บนเครื่องนี้ต้องถูกนับ ไม่หลุดไปเป็น timeout", (t) => {
  const dir = process.env.SSG_LOG_DIR || path.join(process.env.LOCALAPPDATA || "", "Roblox", "logs");
  const logs = listStudioLogs(dir, fs);
  if (!logs.length) return t.skip("เครื่องนี้ไม่มี *_Studio_*_last.log");
  const hit = logs.slice(0, 8)
    .map((l) => ({ l, text: createLogReader(fs).read(l.path) }))
    .map((x) => ({ ...x, s: scanLog(x.text) }))
    .find((x) => x.text.includes("No changes to the place detected. Did not save."));
  if (!hit) return t.skip("ไฟล์ log ที่ยังอยู่ไม่มีบรรทัด No changes ให้ตรวจ");
  assert.ok(hit.s.noChanges.length >= 1,
    `${path.basename(hit.l.path)} มีข้อความ No changes อยู่ในไฟล์ แต่ scanLog นับได้ ${hit.s.noChanges.length}`);
  const channels = [...new Set(hit.s.noChanges.map((n) => (n.line.match(/\[(?:D?FLog::\w+)\]/) || ["?"])[0]))];
  t.diagnostic(`${path.basename(hit.l.path)}: noChanges=${hit.s.noChanges.length} ${channels.join(" ")}`);
});
