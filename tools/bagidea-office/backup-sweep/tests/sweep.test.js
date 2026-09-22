"use strict";
// Backup Sweep M2 — test matrix ตาม spec/backup-sweep-spec.md §7
// รัน: node --test tests/     (ไม่ต้องบูต daemon ไม่ต้องเปิดอะไรเลย)
//
// เคสที่อ้างไฟล์จริงของออฟฟิศเป็น **read-only assertion เท่านั้น** (§7)
// เคสที่ต้องสร้างไฟล์ใช้ tests/fixtures/ ในโปรเจกต์นี้ — ไม่แตะออฟฟิศ

const test = require("node:test");
const assert = require("node:assert");
const fs = require("fs");
const path = require("path");
const { execFileSync } = require("child_process");

const { makeSweep, classify, groupOf, diffLines } = require("../plugin/lib/sweep");
const factory = require("../plugin/index.js");

const OFFICE = path.resolve(__dirname, "..", "..", "..", "..");   // …/app
const FIXT = path.join(__dirname, "fixtures");
const office = makeSweep({ officeRoot: OFFICE });

let SCAN;
test("สแกนออฟฟิศจริงได้ (อ่านอย่างเดียว)", () => {
  assert.ok(fs.existsSync(path.join(OFFICE, "daemon")), `หา daemon/ ไม่เจอที่ ${OFFICE}`);
  SCAN = office.scan();
  assert.ok(SCAN.records.length > 0);
});
const find = (p) => SCAN.records.find((r) => r.path === p);

// ---- §2 classify: ตารางตัวอย่างจากสเปก §2.1 / §2.4 -------------------------
test("§2.1 marker component — ตัวอย่างจากสเปกทุกแถว", () => {
  assert.deepStrictEqual(classify("server.js.bak-20260919-i18n"), { marker: "bak", originalName: "server.js" });
  assert.deepStrictEqual(classify("wire-hooks-runtime.js.bak-20260920"), { marker: "bak", originalName: "wire-hooks-runtime.js" });
  assert.deepStrictEqual(classify("plugin.json.bak-20260921-pre016"), { marker: "bak", originalName: "plugin.json" });
  assert.deepStrictEqual(classify("settings.backup.json"), { marker: "backup", originalName: "settings.json" });
  assert.deepStrictEqual(classify("p1.old.txt"), { marker: "old", originalName: "p1.txt" });
  assert.deepStrictEqual(classify("daemon.log.pre-restart-20260920"), { marker: "pre", originalName: "daemon.log" });
  assert.deepStrictEqual(classify(".bak"), { marker: "bak", originalName: "" });
});

test("TC-11 `.orig` ไม่รับ suffix ต่อท้าย และ `.pre` เปล่าไม่นับ", () => {
  assert.deepStrictEqual(classify("foo.txt.orig"), { marker: "orig", originalName: "foo.txt" });
  assert.strictEqual(classify("foo.txt.orig-2026"), null);
  assert.strictEqual(classify("foo.txt.pre"), null);
  assert.deepStrictEqual(classify("foo.txt.pre-x"), { marker: "pre", originalName: "foo.txt" });
});

test("REG-01 marker ห้ามอยู่ที่ component แรก (ไม่งั้นสเปกของ Rin นับตัวเองเป็น backup)", () => {
  assert.strictEqual(classify("backup-sweep-spec.md"), null);
  assert.strictEqual(classify("old-notes.txt"), null);
  assert.strictEqual(classify("pre-flight.md"), null);
  assert.strictEqual(classify("bak-2026.log"), null);
  assert.deepStrictEqual(classify(".bak"), { marker: "bak", originalName: "" }); // ["", "bak"] → i=1 ยังจับได้
  assert.strictEqual(SCAN.records.find((r) => r.path.endsWith("spec/backup-sweep-spec.md")), undefined);
});

test("§2.2 วันที่ท้ายชื่อ + §2.3 กันนับซ้ำ (marker มาก่อนเสมอ)", () => {
  assert.deepStrictEqual(classify("antvoxel-v5-fix-20260919.md"), { marker: "date", originalName: "antvoxel-v5-fix.md" });
  assert.strictEqual(classify("anchor_audit_souta_20260921.md"), null); // ขีดล่าง ไม่เข้า regex
  assert.strictEqual(classify("daemon.log.pre-restart-20260920").marker, "pre"); // ไม่ใช่ "date"
});

// ---- §7 test matrix กับไฟล์จริง --------------------------------------------
test("TC-01 trailing marker จับคู่ได้ (ไม่ใช่ orphan)", () => {
  const r = find("daemon/wire-hooks-runtime.js.bak-20260920");
  assert.ok(r, "ไม่เจอ fixture จริง — ไฟล์อาจถูกเก็บไปแล้ว");
  assert.strictEqual(r.marker, "bak");
  assert.strictEqual(r.original, "daemon/wire-hooks-runtime.js");
  assert.ok(["identical", "changed"].includes(r.diff.status), `diff=${r.diff.status}`);
});

test("TC-02 infix `.old` — assert ตามผลจริง ไม่ hardcode", () => {
  const r = find("workspace/agents/oribe-souta/i18n-patch/p1.old.txt");
  assert.ok(r);
  assert.strictEqual(r.marker, "old");
  const candExists = fs.existsSync(path.join(OFFICE, "workspace/agents/oribe-souta/i18n-patch/p1.txt"));
  assert.strictEqual(r.original, candExists ? "workspace/agents/oribe-souta/i18n-patch/p1.txt" : null);
  assert.strictEqual(r.diff.status === "orphan", !candExists);
});

test("TC-03 infix `.backup`", () => {
  const r = find("workspace/agents/meguro-rin/settings.backup.json");
  assert.ok(r);
  assert.strictEqual(r.marker, "backup");
  const candExists = fs.existsSync(path.join(OFFICE, "workspace/agents/meguro-rin/settings.json"));
  assert.strictEqual(r.original, candExists ? "workspace/agents/meguro-rin/settings.json" : null);
});

test("TC-04 marker `pre`", () => {
  const r = find("daemon/daemon.log.pre-restart-20260920");
  assert.ok(r);
  assert.strictEqual(r.marker, "pre");
  assert.strictEqual(r.original, "daemon/daemon.log");
});

test("TC-05 many-to-one: 3 backup ชี้ original เดียวกัน", () => {
  const rows = SCAN.records.filter((r) => /^plugins\/studio-lease\/index\.js\.bak-/.test(r.path));
  assert.strictEqual(rows.length, 3, rows.map((r) => r.path).join(", "));
  for (const r of rows) assert.strictEqual(r.original, "plugins/studio-lease/index.js");
});

test("TC-07 ไดเรกทอรีว่างตรงแพทเทิร์น → orphan โดยไม่ต้อง existsSync", () => {
  const r = find("plugins/.bak");
  assert.ok(r, "ไม่เจอ plugins/.bak");
  assert.strictEqual(r.kind, "dir");
  assert.strictEqual(r.marker, "bak");
  assert.strictEqual(r.original, null);
  assert.strictEqual(r.diff.status, "dir");
});

test("TC-08 ไดเรกทอรีสำรอง: size รวม > 0, diff=dir, ไฟล์ข้างในไม่เป็น record แยก", () => {
  const p = "workspace/out/studio-lease-0.1.3-deployed-backup.bak-20260920-m21";
  const r = find(p);
  assert.ok(r, "ไม่เจอโฟลเดอร์ fixture");
  assert.strictEqual(r.kind, "dir");
  assert.ok(r.sizeBytes > 0);
  assert.strictEqual(r.diff.status, "dir");
  assert.strictEqual(SCAN.records.filter((x) => x.path.startsWith(p + "/")).length, 0);
});

test("TC-09 false positive ที่ตั้งใจปล่อยผ่าน (documented, ห้ามแก้เอง)", () => {
  const r = find("workspace/out/antvoxel-v5-fix-20260919.md");
  assert.ok(r, "ไฟล์รายงานหายไป — เคสนี้ยึดไฟล์จริง");
  assert.strictEqual(r.marker, "date");
  assert.strictEqual(r.original, null);
  assert.strictEqual(r.diff.status, "orphan");
});

test("TC-10 ไม่นับซ้ำสองแพทเทิร์น", () => {
  assert.strictEqual(SCAN.records.filter((r) => r.path === "daemon/daemon.log.pre-restart-20260920").length, 1);
  const seen = new Set();
  for (const r of SCAN.records) { assert.ok(!seen.has(r.path), `ซ้ำ: ${r.path}`); seen.add(r.path); }
});

test("TC-12 โฟลเดอร์ต้องห้ามถูกข้าม", () => {
  for (const r of SCAN.records) {
    assert.ok(!r.path.split("/").some((s) => ["node_modules", ".git", "_trash"].includes(s)), r.path);
  }
});

test("TC-13 group แบ่งถูกครบ 4 ประเภท", () => {
  assert.strictEqual(groupOf("daemon/server.js.bak-20260919-i18n"), "daemon");
  assert.strictEqual(groupOf("plugins/studio-lease/index.js.bak-x"), "ปลั๊กอิน: studio-lease");
  assert.strictEqual(groupOf("workspace/projects/Studio Lease/index.js.bak-20260921-m3session"), "โปรเจกต์: Studio Lease");
  assert.strictEqual(groupOf("workspace/agents/meguro-rin/settings.backup.json"), "อื่นๆ: agents/meguro-rin");
});

test("TC-17 path traversal ถูกกัน", () => {
  for (const bad of ["../../../etc/passwd", "daemon/../../secrets.txt", "/etc/passwd", "workspace/_trash/x.bak", "docs/guide/plugins.md.bak"]) {
    assert.strictEqual(office.checkPath(bad).ok, false, bad);
  }
  assert.strictEqual(office.checkPath("daemon/server.js").ok, false); // ไม่ใช่ backup → ปฏิเสธ
  assert.strictEqual(office.checkPath("daemon/wire-hooks-runtime.js.bak-20260920").ok, true);
});

// ---- fixtures ที่ต้องสร้างเอง (ไม่แตะออฟฟิศ) --------------------------------
test("TC-06 / TC-18 fixture: กำพร้าจริง + identical", (t) => {
  fs.rmSync(FIXT, { recursive: true, force: true });
  fs.mkdirSync(path.join(FIXT, "node_modules", "pkg"), { recursive: true });
  t.after(() => fs.rmSync(FIXT, { recursive: true, force: true }));

  fs.writeFileSync(path.join(FIXT, "ghost.bak"), "ไม่มีต้นฉบับ\n");
  fs.writeFileSync(path.join(FIXT, "same.txt"), "a\nb\nc\n");
  fs.writeFileSync(path.join(FIXT, "same.txt.bak"), "a\nb\nc\n");
  fs.writeFileSync(path.join(FIXT, "edited.txt"), "a\nB2\nc\nd\n");
  fs.writeFileSync(path.join(FIXT, "edited.txt.bak"), "a\nb\nc\n");
  fs.writeFileSync(path.join(FIXT, "node_modules", "pkg", "index.js.bak"), "x\n"); // TC-12

  const s = makeSweep({ officeRoot: FIXT });
  const recs = s.scan().records;   // FIXT ไม่มี workspace/daemon/plugins → ต้องว่าง
  assert.deepStrictEqual(recs, [], "scan ต้องเดินเฉพาะ 3 รากที่อนุญาตเท่านั้น");

  // เรียก computeDiff ตรงๆ ผ่าน sweep ที่ตั้งรากเป็น FIXT/.. เพื่อทดสอบตรรกะ diff
  const s2 = makeSweep({ officeRoot: FIXT });
  assert.deepStrictEqual(s2.computeDiff({ kind: "file", path: "ghost.bak", original: null }), { status: "orphan" });
  assert.deepStrictEqual(s2.computeDiff({ kind: "file", path: "same.txt.bak", original: "same.txt" }), { status: "identical" });
  const d = s2.computeDiff({ kind: "file", path: "edited.txt.bak", original: "edited.txt" });
  assert.strictEqual(d.status, "changed");
  assert.ok(d.diffLines > 0 && d.sameLines > 0, JSON.stringify(d));
});

test("diffLines: prefix/suffix trim ให้ผลเท่า LCS ตรงๆ", () => {
  assert.deepStrictEqual(diffLines("a\nb\nc", "a\nb\nc"), { sameLines: 3, diffLines: 0, approx: false });
  assert.deepStrictEqual(diffLines("a\nb\nc", "a\nX\nc"), { sameLines: 2, diffLines: 2, approx: false });
  const big = Array.from({ length: 30000 }, (_, i) => "line" + i).join("\n");
  const r = diffLines(big, big + "\nextra");
  assert.strictEqual(r.diffLines, 1);
});

// ---- ด่านกันพลาด: source assertion (สเปก §6 "อ่านอย่างเดียว") --------------
test("index.js + lib/sweep.js ต้องไม่มีคำสั่งเขียน/ลบ/ย้ายไฟล์เลย", () => {
  const FORBIDDEN = [
    /\bfs\.writeFileSync\b/, /\bfs\.appendFileSync\b/, /\bfs\.rmSync\b/, /\bfs\.unlinkSync\b/,
    /\bfs\.renameSync\b/, /\bfs\.mkdirSync\b/, /\bfs\.rmdirSync\b/, /\bfs\.copyFileSync\b/,
    /\bfs\.promises\b/, /\bchild_process\b/, /\bexecFileSync\b/,
  ];
  for (const f of ["index.js", "lib/sweep.js"]) {
    const src = fs.readFileSync(path.join(__dirname, "..", "plugin", f), "utf8");
    for (const re of FORBIDDEN) assert.strictEqual(re.test(src), false, `${f} มี ${re}`);
  }
});

test("archive / purge ต้องถูกปฏิเสธในรุ่น M2", async () => {
  const api = factory({ workspace: path.join(OFFICE, "workspace"), manifest: { version: "0.1.0" }, log() {} });
  for (const cmd of ["archive", "purge"]) {
    const res = await new Promise((r) => api.onCommand(cmd, "path=daemon/server.js.bak-20260919-i18n confirm=yes", r));
    assert.strictEqual(res.ok, false, cmd);
    assert.match(res.msg, /M2|M3/);
  }
});

test("คำสั่ง scan/status/list/diff ตอบผ่าน onCommand ได้จริง", async () => {
  const api = factory({ workspace: path.join(OFFICE, "workspace"), manifest: { version: "0.1.0" }, log() {} });
  const call = (c, a) => new Promise((r) => api.onCommand(c, a, r));
  const sc = await call("scan", "");
  assert.strictEqual(sc.ok, true);
  assert.strictEqual(sc.total, SCAN.records.length);
  const st = await call("status", "");
  assert.ok(st.line.includes("ไฟล์สำรอง"));
  const li = await call("list", "marker=bak limit=5");
  assert.ok(li.items.length <= 5 && li.items.every((r) => r.marker === "bak"));
  const li2 = await call("list", "orphan=yes");
  assert.ok(li2.items.every((r) => r.original === null));
  const df = await call("diff", "path=daemon/wire-hooks-runtime.js.bak-20260920");
  assert.strictEqual(df.ok, true);
  assert.strictEqual(df.original, "daemon/wire-hooks-runtime.js");
  const bad = await call("diff", "path=daemon/server.js");
  assert.strictEqual(bad.ok, false);
  assert.match(bad.msg, /not a tracked backup file/);
});

// ---- พิสูจน์ตัวเลขตรงกับ Get-ChildItem (การ์ด M2) ---------------------------
test("PROOF: จำนวน marker-entry ตรงกับ Get-ChildItem ณ เวลารันจริง", () => {
  const ps = `$a='${OFFICE.replace(/\//g, "\\")}'; ` +
    `@('workspace','daemon','plugins') | % { (Get-ChildItem -Path "$a\\$_" -Recurse -File -Include *.bak*,*.old*,*.orig,*.backup* -ErrorAction SilentlyContinue | ? { $_.FullName -notmatch '\\\\(node_modules|\\.git|_trash)\\\\' }).Count }`;
  let out;
  try { out = execFileSync("powershell", ["-NoProfile", "-Command", ps], { encoding: "utf8" }); }
  catch (e) { return; } // ไม่มี powershell ก็ข้าม ไม่ทำให้ suite แดง
  const [w, d, p] = out.trim().split(/\s+/).map(Number);
  const mine = { workspace: 0, daemon: 0, plugins: 0 };
  for (const r of SCAN.records) {
    if (r.kind !== "file") continue;
    if (!["bak", "old", "orig", "backup"].includes(r.marker)) continue;  // Get-ChildItem ไม่จับ pre/date
    mine[r.path.split("/")[0]]++;
  }
  console.log(`   Get-ChildItem: w=${w} d=${d} p=${p}  |  backup-sweep: w=${mine.workspace} d=${mine.daemon} p=${mine.plugins}`);
  assert.deepStrictEqual([mine.workspace, mine.daemon, mine.plugins], [w, d, p]);
});
