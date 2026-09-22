// 🩺 B. ชื่อซ้ำ (spec §1) — test-plan §B
"use strict";

const test = require("node:test");
const assert = require("node:assert");
const path = require("node:path");

const { PLUGIN_DIR, fixtureA, fixtureB, shippedExcludeNames } = require("./fixtures");
const { analyze, findDuplicateNames, compileNameExcludes } = require(path.join(PLUGIN_DIR, "lib", "scan"));

const run = (snap, excludeNames = shippedExcludeNames()) =>
  analyze(snap, { place: "136109169657302", excludeNames, anchorExclude: {} });

test("B1. Fixture B: Dummy 2 ตัวใต้ Cookie Zone และ Part 2 ชิ้นใต้ Model#3 → รายงานทั้ง 2 กลุ่ม พร้อม path เต็ม", () => {
  const g = run(fixtureB()).duplicateNames;
  const dummy = g.find((x) => x.name === "Dummy");
  const part = g.find((x) => x.name === "Part");
  assert.ok(dummy, "ต้องเจอกลุ่ม Dummy");
  assert.equal(dummy.count, 2);
  assert.equal(dummy.path, "Workspace.Cookie Zone");
  assert.deepEqual(dummy.paths, ["Workspace.Cookie Zone.Dummy", "Workspace.Cookie Zone.Dummy"]);
  assert.ok(part, "ชื่อธรรมดาอย่าง Part ก็ต้องนับ — spec §1 ตัดสินไว้แล้ว");
  assert.equal(part.count, 2);
  assert.equal(part.path, "Workspace.Model#3");
});

test("B2. ชื่อที่ลงท้าย #<เลข> ไม่ถูกจับรวมกับชื่อเปล่า และไม่ถูกนับเป็นชื่อซ้ำ", () => {
  const g = run(fixtureB()).duplicateNames;
  assert.ok(!g.some((x) => x.name === "Model#3"), "Model#3 เป็นชื่อที่ Roblox แยกให้อยู่แล้ว");
  assert.ok(!g.some((x) => x.name === "Model"), "Model ตัวเดียวไม่ใช่ชื่อซ้ำ");
  const ex = compileNameExcludes(shippedExcludeNames());
  assert.equal(ex.test("Model#3"), true);
  assert.equal(ex.test("Model"), false);
  assert.equal(ex.test("Terrain"), true);
});

test("B3. Fixture A (ว่าง) → duplicateNames = [] ไม่ error", () => {
  const r = run(fixtureA());
  assert.deepEqual(r.duplicateNames, []);
  assert.deepEqual(r.unanchored, []);
  assert.equal(r.parts, 0);
});

test("B4. พี่น้องชื่อเดียวกัน 14 ตัว (เคสจริง) → กลุ่มเดียว count 14 และมี path ครบ 14", () => {
  const parts = Array.from({ length: 14 }, (_, i) => ({
    path: "Workspace.Cookie Zone.Dummy", name: "Dummy", class: "Model",
    parent: "Workspace.Cookie Zone", index: i + 1,
  }));
  const g = findDuplicateNames(parts, compileNameExcludes([]));
  assert.equal(g.length, 1);
  assert.equal(g[0].count, 14);
  assert.equal(g[0].paths.length, 14);
});

test("B5. เติมชื่อลง exclude-names.json แล้วชื่อนั้นหายไป — ไม่ต้องแก้โค้ดสักบรรทัด", () => {
  const before = run(fixtureB()).duplicateNames.map((g) => g.name);
  assert.ok(before.includes("Dummy"));
  const after = run(fixtureB(), [...shippedExcludeNames(), "Dummy"]).duplicateNames.map((g) => g.name);
  assert.ok(!after.includes("Dummy"), "ชื่อที่เติมใน config ต้องถูกข้าม");
  assert.ok(after.includes("Part"), "ชื่ออื่นต้องยังถูกนับเหมือนเดิม");
  // รูปแบบ /regex/ ก็ต้องใช้ได้
  const viaRegex = run(fixtureB(), ["/^Dum/"]).duplicateNames.map((g) => g.name);
  assert.ok(!viaRegex.includes("Dummy"));
});

test("B5b. ไฟล์ default ที่ ship ไปเป็นอาร์เรย์ล้วนตาม spec §1", () => {
  const list = shippedExcludeNames();
  assert.ok(Array.isArray(list), "spec §1 บอกว่าเป็น plain array ของชื่อหรือ /regex/");
  assert.ok(list.every((s) => typeof s === "string"));
});
