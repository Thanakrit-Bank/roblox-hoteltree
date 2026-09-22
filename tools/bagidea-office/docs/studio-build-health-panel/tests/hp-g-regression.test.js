// 🩺 G. ของเดิม v0.1.0 ต้องไม่พัง — เทียบกับ baseline ที่คัดลอกจากตัวที่ deploy อยู่จริง
// (สกิล plugin-milestone-extend ข้อ 2–3: baseline ห้ามแก้ ถ้า regression แดงให้แก้โค้ดใหม่)
"use strict";

const test = require("node:test");
const assert = require("node:assert");
const path = require("node:path");
const fs = require("node:fs");

const { PLUGIN_DIR } = require("./fixtures");
const baseline = (n) => fs.readFileSync(path.join(__dirname, `baseline-v0.1.0-${n}`), "utf8");
const now = (n) => fs.readFileSync(path.join(PLUGIN_DIR, n), "utf8");

test("G1. คำสั่งเดิมทุกตัวยังถูกประกาศเหมือนเดิม (ชื่อ + args ไม่เปลี่ยน)", () => {
  const before = JSON.parse(baseline("plugin.json"));
  const after = JSON.parse(now("plugin.json"));
  assert.equal(after.id, before.id);
  assert.equal(after.panel, before.panel);
  assert.deepEqual(after.window, before.window);
  for (const c of before.commands) {
    const m = after.commands.find((x) => x.name === c.name);
    assert.ok(m, `คำสั่ง ${c.name} หายไป`);
    assert.equal(m.args, c.args, `args ของ ${c.name} เปลี่ยน`);
    assert.equal(m.desc, c.desc, `คำอธิบายของ ${c.name} เปลี่ยน`);
  }
});

test("G2. index.js ยังเดินเส้นทางเดิมของ save/status/history/capture ครบ", () => {
  const before = baseline("index.js");
  const after = now("index.js");
  // ทุกบรรทัดของเดิมต้องยังอยู่ ยกเว้นบรรทัดที่ตั้งใจแก้ (require cache + unknown command + route state)
  const CHANGED = [
    'for (const m of ["./lib/guard", "./lib/logscan", "./lib/tailreader"]) {',
    '        return reply({ ok: false, status: 400, msg: `unknown command: ${cmd} (save | status | history | capture)` });',
    '      // สิ่งที่ panel poll: สถานะ + ประวัติในคำขอเดียว',
    '      state: route(async (i) => {',
    '        return { status: 200, body: { ...s.body, history: h.body.runs, logDir } };',
    '      }),',
    // 0.2.2 — สองบรรทัดนี้ถูกห่อเพื่อเติม saveProof ต่อท้ายผลของ guard.status (คีย์เดิมไม่ถูกแตะ)
    '        if (cmd === "status") { const r = await guard.status(input); return reply({ ...r.body, status: r.status }); }',
    '      status: route((i) => guard.status(i)),',
  ];
  const missing = before.split(/\r?\n/)
    .filter((l) => l.trim() && !CHANGED.includes(l))
    .filter((l) => !after.includes(l));
  assert.deepEqual(missing, [], `บรรทัดเดิมหายไป:\n${missing.join("\n")}`);
  for (const need of ['if (cmd === "save")', 'if (cmd === "status")', 'if (cmd === "history")',
                      'if (cmd === "capture")', "save: route(runSave)", "createGuard({"]) {
    assert.ok(after.includes(need), `เส้นทางเดิม ${need} หายไป`);
  }
});

test("G3. route /state ยังส่งคีย์เดิมครบ แค่เพิ่มของใหม่ต่อท้าย", () => {
  const after = now("index.js");
  assert.match(after, /\.\.\.s\.body, history: h\.body\.runs, logDir/);
  assert.match(after, /scan: scanner\.panelView\(\)/);
});

test("G4. แท็บเซฟเดิมใน panel.html ยังครบทุก id และ logic เดิม", () => {
  const before = baseline("panel.html");
  const after = now("panel.html");
  for (const id of ["sub", "s-saved", "s-failed", "s-dry", "s-log", "agent", "place", "dry", "refresh",
                    "k-menu", "k-log", "k-scripts", "k-busy", "runs", "log"]) {
    assert.ok(new RegExp(`id="${id}"`).test(after), `panel เดิมมี #${id} แต่ของใหม่ไม่มี`);
    assert.ok(new RegExp(`id="${id}"`).test(before));
  }
  for (const need of ['setInterval(refresh, 15000)', 'new WebSocket(`ws://${location.host', '/state?limit=25',
                      'cmd("save", { agent, place: $("place").value.trim(), dryRun: 1 })']) {
    assert.ok(after.includes(need), `ของเดิมใน panel หายไป: ${need}`);
  }
});

// เดิมข้อนี้ deepEqual รายชื่อไฟล์ใน lib/ แบบเป๊ะ 6 ชื่อ — milestone ถัดไปที่เพิ่มไฟล์จะแดงทันที
// ทั้งที่ไม่ได้ทำอะไรผิด เปลี่ยนเป็น "6 ไฟล์เดิมต้องอยู่ครบ + ของใหม่ต้องอยู่ในรายการที่ตั้งใจเพิ่ม"
test("G5. lib/ มีไฟล์เดิมครบ และไม่มีไฟล์แปลกปลอมที่ไม่ได้ตั้งใจเพิ่ม", () => {
  const KEEP = ["guard.js", "logscan.js", "scan.js", "scanjob.js", "scanner.js", "tailreader.js"];
  const ADDED_IN_022 = ["saveproof.js", "scanwalk.js"];
  const libs = fs.readdirSync(path.join(PLUGIN_DIR, "lib")).sort();
  for (const f of KEEP) assert.ok(libs.includes(f), `lib/${f} หายไป`);
  const extra = libs.filter((f) => !KEEP.includes(f) && !ADDED_IN_022.includes(f));
  assert.deepEqual(extra, [], "มีไฟล์ใน lib/ ที่ไม่ได้ตั้งใจเพิ่ม");
});
