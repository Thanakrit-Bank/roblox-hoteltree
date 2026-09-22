// 🩺 I. v0.2.2 (B) — เพดานเป็นค่าตั้งได้ + เดินต้นไม้หลายรอบ + truncated พูดความจริง
//
// อาการที่ต้องหาย: scan_20260922_094541 ไล่ครบ 38,110 instance แต่ชนเพดาน 4,000 ที่ hardcode
// อยู่ใน lib/scanjob.js แล้วได้ truncated:true — ผลรอบนั้นไม่ครบโดยไม่มีทางรู้ว่าขาดเท่าไร
"use strict";

const test = require("node:test");
const assert = require("node:assert");
const path = require("node:path");
const fs = require("node:fs");

const { PLUGIN_DIR } = require("./fixtures");
const { normalizeLimits, normalizeState, expandParts, mergeBatches, DEFAULT_LIMITS, FLAG } =
  require(path.join(PLUGIN_DIR, "lib", "scanwalk"));
const scanjob = require(path.join(PLUGIN_DIR, "lib", "scanjob"));
const { analyze } = require(path.join(PLUGIN_DIR, "lib", "scan"));

const chunkSrc = () => fs.readFileSync(path.join(PLUGIN_DIR, "luau", "health-scan.lua"), "utf8");
const defaults = () => JSON.parse(fs.readFileSync(path.join(PLUGIN_DIR, "config", "scan-limits.default.json"), "utf8"));

// batch ที่ chunk คืนมาหนึ่งรอบ (รูปแบบบีบ: parents + {n,c,x,f})
const batch = (o = {}) => ({
  v: 2, placeId: "136109169657302", place: "ต้นไม้เก่าเเก่ เเละ โรงเเรม",
  scope: ["Workspace"], pass: o.pass || 1,
  done: o.done === true, truncated: o.truncated === true, truncatedReason: o.truncatedReason || null,
  state: { cursor: o.cursor || 0, emitted: o.emitted || 0, walked: o.walked || o.cursor || 0, baseParts: o.baseParts || 0, pass: o.pass || 1 },
  parents: o.parents || ["Workspace.Cookie Zone"],
  parts: o.parts || [],
});

test("I1. เพดานเริ่มต้นมาจาก config ไม่ใช่ hardcode และต้องไม่ต่ำกว่า 120,000 ตามการ์ด", () => {
  const cfg = defaults();
  assert.ok(cfg.findingLimit >= 120000, `config บอก ${cfg.findingLimit} — การ์ดสั่งอย่างน้อย 120,000`);
  assert.equal(normalizeLimits(cfg).findingLimit, cfg.findingLimit);
  assert.ok(DEFAULT_LIMITS.findingLimit >= 120000);
  // เลข 4,000 ของเดิมต้องไม่ใช่เพดานที่ใช้จริงอีกต่อไป
  assert.notEqual(normalizeLimits(undefined).findingLimit, scanjob.FINDING_LIMIT);
});

test("I2. config ที่พัง/ขาดคีย์/นอกช่วง ต้องไม่ทำให้สแกนล้ม — เติมค่าเริ่มต้นแล้วบีบเข้าในช่วง", () => {
  assert.deepEqual(normalizeLimits(null), DEFAULT_LIMITS);
  assert.deepEqual(normalizeLimits("ไม่ใช่ออบเจกต์"), DEFAULT_LIMITS);
  assert.equal(normalizeLimits({ findingLimit: "มากๆ" }).findingLimit, DEFAULT_LIMITS.findingLimit);
  assert.equal(normalizeLimits({ findingLimit: 0 }).findingLimit, 1, "ต่ำกว่าช่วงให้บีบขึ้นมา ไม่ใช่ปล่อย 0");
  assert.equal(normalizeLimits({ batchLimit: 9e9 }).batchLimit, 20000);
  assert.equal(normalizeLimits({ maxPasses: 1.4 }).maxPasses, 1);
  assert.deepEqual(normalizeState({ cursor: "12", junk: 1 }),
    { cursor: 12, emitted: 0, walked: 0, baseParts: 0 });
});

test("I3. chunk ที่ประกอบแล้วพก 4 เพดาน + บรรทัด STATE ที่แก้ค่าได้ และยังอ่านอย่างเดียว", () => {
  const c = scanjob.buildLuauChunk(["Workspace"], chunkSrc(), { findingLimit: 120000, batchLimit: 1234, walkBudget: 555 });
  assert.match(c, /local FINDING_LIMIT = 120000/);
  assert.match(c, /local BATCH_LIMIT = 1234/);
  assert.match(c, /local BATCH_BYTES = \d+/);
  assert.match(c, /local WALK_BUDGET = 555/);
  assert.match(c, /local STATE = \{ cursor = 0, emitted = 0, walked = 0, baseParts = 0, pass = 0 \}/);
  // รอบถัดไป = แก้บรรทัดเดียว
  const next = scanjob.stateLine({ cursor: 25000, emitted: 1200, walked: 25000, baseParts: 9000, pass: 1 });
  assert.match(next, /cursor = 25000/);
  assert.match(next, /pass = 1/);
  assert.equal(c.split("local STATE").length - 1, 1, "ต้องมีบรรทัด STATE เดียว ไม่งั้นแก้ผิดบรรทัดได้");
  // เรียกแบบ 2 อาร์กิวเมนต์ (ของเดิม) ต้องยังได้ค่าเริ่มต้นและไม่ throw
  assert.match(scanjob.buildLuauChunk(["Workspace"], chunkSrc()), /local FINDING_LIMIT = 120000/);
});

test("I4. prompt สั่งให้วนยิงจนกว่า done:true และยิงเข้า /scan-batch — ข้อห้ามเดิมยังอยู่ครบ", () => {
  const p = scanjob.buildPrompt({ scanId: "s1", place: "1", base: "http://x", chunk: "-- ok",
    limits: { maxPasses: 7, walkBudget: 900, batchLimit: 50 } });
  assert.match(p, /scan-batch/);
  assert.match(p, /done:true/);
  assert.match(p, /local STATE = \{ … \}/);
  assert.match(p, /at most 7 passes/);
  assert.match(p, /no-progress/);
  assert.match(p, /Do not press Ctrl\+S/);
  assert.match(p, /Do not take a studio-lease/);
  assert.match(p, /get_studio_state/);
});

test("I5. batch ที่บีบมาแล้วกางกลับได้เป็นรูปเดิมที่ lib/scan.js รู้จัก", () => {
  const b = batch({ parents: ["Workspace.NPC_ยาม", "Workspace.Hotel.Room"], parts: [
    { n: "Torso", c: "Part", x: 1, f: FLAG.UNANCHORED | FLAG.HUMANOID_MODEL },
    { n: "HumanoidRootPart", c: "Part", x: 1, f: FLAG.UNANCHORED | FLAG.HUMANOID_MODEL | FLAG.HUMANOID_ROOT },
    { n: "เตียง", c: "Model", x: 2, f: 0 },
    { n: "ไม้กวาด", c: "Part", x: 2, f: FLAG.UNANCHORED | FLAG.PLAYER_OWNED },
  ] });
  const parts = expandParts(b);
  assert.deepEqual(parts[0], { path: "Workspace.NPC_ยาม.Torso", name: "Torso", class: "Part",
    parent: "Workspace.NPC_ยาม", anchored: false, humanoidModel: true });
  assert.equal(parts[1].humanoidRoot, true);
  assert.equal(parts[2].path, "Workspace.Hotel.Room.เตียง", "ชื่อไทยต้องกลับมาเป๊ะ");
  assert.ok(!("anchored" in parts[2]), "ชิ้นที่ไม่ได้ปลด anchor ต้องไม่มีคีย์ anchored (findUnanchored ดู !== false)");
  assert.equal(parts[3].playerOwned, true);
  // ของรูปแบบเดิม (มี path มาเต็ม) ส่งมาก็ต้องผ่านไปได้ ไม่แปลงซ้ำ
  const old = { path: "Workspace.A", name: "A", class: "Part", parent: "Workspace" };
  assert.deepEqual(expandParts({ parts: [old] })[0], old);
});

test("I6. หลาย batch รวมเป็น snapshot ก้อนเดียว — ชิ้นครบ ไม่ซ้ำ ไม่หาย", () => {
  const b1 = batch({ pass: 1, cursor: 100, walked: 100, baseParts: 40, parents: ["Workspace.A"],
    parts: [{ n: "P1", c: "Part", x: 1, f: 1 }, { n: "P2", c: "Part", x: 1, f: 1 }] });
  const b2 = batch({ pass: 2, cursor: 250, walked: 250, baseParts: 90, done: true, parents: ["Workspace.B"],
    parts: [{ n: "P3", c: "Part", x: 1, f: 0 }] });
  const snap = mergeBatches([b1, b2]);
  assert.equal(snap.parts.length, 3);
  assert.deepEqual(snap.parts.map((p) => p.path), ["Workspace.A.P1", "Workspace.A.P2", "Workspace.B.P3"]);
  assert.equal(snap.walked, 250, "walked คือของรอบล่าสุด ไม่ใช่ผลบวกของทุกรอบ");
  assert.equal(snap.baseParts, 90);
  assert.equal(snap.passes, 2);
  assert.equal(snap.done, true);
  assert.equal(snap.truncated, false, "แบ่งหีบห่อหลายรอบไม่ใช่การตัดผล");
  assert.equal(snap.placeId, "136109169657302");
});

test("I7. truncated พูดความจริง 3 แบบ และการแบ่ง batch ไม่ใช่หนึ่งในนั้น", () => {
  // (ก) chunk ชน findingLimit จริง
  const hit = mergeBatches([batch({ done: true, truncated: true, truncatedReason: "finding-limit" })]);
  assert.equal(hit.truncated, true);
  assert.equal(hit.truncatedReason, "finding-limit");
  // (ข) ยิงครบ maxPasses แล้วยังไม่ done
  const many = mergeBatches([batch({ pass: 1, cursor: 10 }), batch({ pass: 2, cursor: 20 })], { limits: { maxPasses: 2 } });
  assert.equal(many.truncated, true);
  assert.equal(many.truncatedReason, "max-passes");
  // (ค) รอบจบโดยไม่มี batch ไหน done เลย
  const cut = mergeBatches([batch({ pass: 1, cursor: 10 })], { limits: { maxPasses: 200 } });
  assert.equal(cut.truncated, true);
  assert.equal(cut.truncatedReason, "incomplete");
  // (ง) ครบจริง = ต้องไม่ truncated
  const ok = mergeBatches([batch({ pass: 1, cursor: 10 }), batch({ pass: 2, cursor: 20, done: true })]);
  assert.equal(ok.truncated, false);
  assert.equal(ok.truncatedReason, null);
});

test("I8. truncated/passes เดินทางจาก snapshot ไปถึงผลสแกนและดัชนีประวัติ", () => {
  const snap = mergeBatches([batch({ pass: 1, cursor: 9 }), batch({ pass: 2, cursor: 18, done: true, truncated: true, truncatedReason: "finding-limit",
    parents: ["Workspace"], parts: [{ n: "X", c: "Part", x: 1, f: 1 }] })]);
  const r = analyze(snap, { place: "1", excludeNames: [], anchorExclude: {}, history: [],
    limits: normalizeLimits({}), save: { logScan: { saved: [] } } });
  assert.equal(r.truncated, true);
  assert.equal(r.passes, 2);
  assert.equal(r.limits.findingLimit, DEFAULT_LIMITS.findingLimit);
  assert.equal(r.unanchored.length, 1);
});

test("I9. ตัว chunk เองยังอ่านอย่างเดียวและมี cursor จริง (ไม่ได้เก็บ state ไว้ใน Studio)", () => {
  const lua = chunkSrc();
  const code = lua.split(/\r?\n/).filter((l) => !/^\s*--/.test(l)).join("\n");
  assert.match(code, /local CURSOR = STATE\.cursor/);
  assert.match(code, /ordinal <= CURSOR/, "ต้องมีโหมดข้าม ไม่ใช่เดินใหม่ทั้งต้นแล้วส่งซ้ำ");
  assert.match(code, /RunService:IsRunning\(\)/);
  assert.ok(!/_G\b|shared\b/.test(code), "ห้ามฝาก state ไว้ใน _G/shared ของ Studio");
  assert.ok(!/HttpService:(Request|Post|Get)Async/.test(code), "chunk ต้องไม่ยิงเน็ตเอง — เทิร์นที่ยืมเป็นคนส่ง");
  const assigns = code.match(/\b[\w.\]]+\.(Anchored|CFrame|Position|Parent|Name|Size|Transparency|Material|Color)\s*=[^=]/g) || [];
  assert.deepEqual(assigns, [], `เจอการเขียนค่า: ${assigns.join(" | ")}`);
  assert.doesNotThrow(() => scanjob.buildLuauChunk(["Workspace"], lua, { findingLimit: 120000 }));
});

test("I10. index.js มีเส้น /scan-batch ที่ปิดรอบเมื่อ done:true และกันรอบที่ไม่เดินหน้า", () => {
  const src = fs.readFileSync(path.join(PLUGIN_DIR, "index.js"), "utf8");
  assert.match(src, /"scan-batch": route/);
  assert.match(src, /no-progress/);
  assert.match(src, /mergeBatches\(w\.batches/);
  assert.match(src, /"scan-result": route/, "เส้นเดิมแบบยิงรอบเดียวต้องยังอยู่");
  assert.match(src, /seedConfig\("scan-limits\.json"\)/);
});
