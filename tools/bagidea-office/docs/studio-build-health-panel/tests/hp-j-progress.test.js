// 🩺 J. v0.2.3 — scan-status ต้องเดินหน้าจริงระหว่างรอบสแกน
//
// อาการที่ต้องหาย: 0.2.2 ยิง setStep("attach",10) ครั้งเดียวแล้วไป await runTurn ยาว
// รอบจริง scan_20260922_104109 จึงค้างที่ attach/10% ทั้ง 15 นาที ทั้งที่เดินไปแล้ว 20 pass
"use strict";

const test = require("node:test");
const assert = require("node:assert");
const path = require("node:path");
const fs = require("node:fs");
const os = require("node:os");

const { PLUGIN_DIR, fixtureB, shippedAnchorExclude, shippedExcludeNames } = require("./fixtures");
const { createScanner } = require(path.join(PLUGIN_DIR, "lib", "scanner"));

const chunkSrc = () => fs.readFileSync(path.join(PLUGIN_DIR, "luau", "health-scan.lua"), "utf8");

// นาฬิกาปลอมที่เดินเมื่อสั่งเท่านั้น — เวลาต่อ pass จึงเทียบได้เป๊ะ ไม่ต้องพึ่งเวลาจริง
function fakeClock(start = 1790000000000) {
  let t = start;
  return { now: () => t, tick: (ms) => { t += ms; return t; } };
}

function makeScanner(over = {}) {
  const calls = { turns: [], broadcasts: [] };
  const saved = [];
  const clock = over.clock || fakeClock();
  const scanner = createScanner({
    version: "0.2.3-test",
    now: clock.now,
    chunkSrc,
    reg: { agents: { "oribe-souta": { tools: ["mcp:roblox_studio"] } } },
    loadConfig: () => ({ anchorExclude: shippedAnchorExclude(), excludeNames: shippedExcludeNames() }),
    readLogText: () => "",
    logPath: () => "C:/logs/x_Studio_last.log",
    shipBoardStatus: async () => null,
    scanStore: { save: (r) => saved.push(r), history: () => over.history || [], read: () => null },
    broadcast: (e) => calls.broadcasts.push(e),
    log: () => {},
    runTurn: async () => fixtureB(),
    ...over,
  });
  return { scanner, calls, saved, clock };
}

// เทิร์นที่ยืมไปแบบปลอม: ยิง onProgress ทีละ pass ตามเวลาที่กำหนด แล้วค่อยคืน snapshot
function turnWithPasses(clock, passes) {
  return async ({ onProgress }) => {
    let walked = 0;
    for (let i = 0; i < passes.length; i++) {
      clock.tick(passes[i].ms);
      walked += passes[i].walked;
      onProgress({ pass: i + 1, walked, parts: (i + 1) * 100, cursor: walked, done: i === passes.length - 1 });
    }
    return { ...fixtureB(), walked, passes: passes.length };
  };
}

test("J1. ทุก pass ที่ batch มาถึง ต้องมี broadcast step=walk พร้อม pass/walked/elapsed", async () => {
  const clock = fakeClock();
  const passes = [{ ms: 28000, walked: 9000 }, { ms: 31000, walked: 9000 }, { ms: 44000, walked: 9000 }];
  const { scanner, calls } = makeScanner({ clock, runTurn: turnWithPasses(clock, passes), history: [{ parts: 38110 }] });
  await scanner.scan({ place: "136109169657302" }).done;

  const walk = calls.broadcasts.filter((b) => b.step === "walk" && b.pass);
  assert.equal(walk.length, 2, "pass ที่ยังไม่จบต้องรายงาน step=walk ทุกครั้ง");
  assert.equal(walk[0].pass, 1);
  assert.equal(walk[0].walked, 9000);
  assert.equal(walk[0].total, 38110, "ฐานเทียบมาจากจำนวน instance ของรอบก่อนใน history");
  assert.equal(walk[0].passMs, 28000);
  assert.equal(walk[0].elapsedMs, 28000);
  assert.equal(walk[1].passMs, 31000, "เวลาต่อ pass คือส่วนต่างจาก pass ก่อนหน้า ไม่ใช่เวลารวม");
  assert.equal(walk[1].elapsedMs, 59000);
  // pass สุดท้าย (done:true) รายงานเป็น merge ไม่ใช่ walk
  assert.ok(calls.broadcasts.some((b) => b.step === "merge" && b.pass === 3));
});

test("J2. เปอร์เซ็นต์ขยับจริงระหว่างเดิน และไม่ค้างที่ 10 อีกต่อไป", async () => {
  const clock = fakeClock();
  const passes = Array.from({ length: 5 }, () => ({ ms: 30000, walked: 7000 }));
  const { scanner, calls } = makeScanner({ clock, runTurn: turnWithPasses(clock, passes), history: [{ parts: 38110 }] });
  await scanner.scan({ place: "1" }).done;

  const pcts = calls.broadcasts.filter((b) => b.step === "walk" && b.pass).map((b) => b.pct);
  assert.ok(pcts.length >= 4);
  assert.ok(pcts[0] > 10, `pass แรกต้องเกิน 10% แล้ว (ได้ ${pcts[0]})`);
  assert.ok(pcts[pcts.length - 1] > pcts[0], "เปอร์เซ็นต์ต้องเดินหน้าไปเรื่อยๆ");
  assert.ok(pcts.every((p) => p <= 70), "ช่วงเดินต้นไม้ต้องไม่เกิน 70 — ที่เหลือเป็นขั้นวิเคราะห์");
  assert.deepEqual(pcts, [...pcts].sort((a, b) => a - b), "ห้ามถอยหลัง");
});

test("J3. ไม่มีประวัติให้เทียบ ก็ยังต้องขยับ (ใช้ pass/maxPasses แทน) และไม่มีวันถึง 70 ก่อนจบ", async () => {
  const clock = fakeClock();
  const passes = Array.from({ length: 6 }, () => ({ ms: 10000, walked: 5000 }));
  const { scanner, calls } = makeScanner({ clock, runTurn: turnWithPasses(clock, passes), history: [] });
  await scanner.scan({ place: "1" }).done;
  const walk = calls.broadcasts.filter((b) => b.step === "walk" && b.pass);
  assert.equal(walk[0].total, null, "ไม่มีฐานเทียบก็บอกตรงๆ ว่า null ไม่ใช่เดาตัวเลขขึ้นมา");
  assert.ok(walk[0].pct >= 12 && walk[0].pct < 70);
  assert.ok(walk[walk.length - 1].pct > walk[0].pct);
});

test("J4. scan-status ระหว่างรอบ บอก pass ล่าสุด / walked / elapsed / ตารางเวลาต่อ pass", async () => {
  const clock = fakeClock();
  let seen = null;
  const { scanner } = makeScanner({
    clock, history: [{ parts: 38110 }],
    runTurn: async ({ onProgress }) => {
      clock.tick(28000); onProgress({ pass: 1, walked: 9000, parts: 100, cursor: 9000, done: false });
      clock.tick(33000); onProgress({ pass: 2, walked: 18000, parts: 250, cursor: 18000, done: false });
      seen = scanner.status().body;     // ถามสถานะ "ระหว่าง" รอบ — นี่คือสิ่งที่การ์ดต้องการ
      clock.tick(40000); onProgress({ pass: 3, walked: 38110, parts: 400, cursor: 38110, done: true });
      return { ...fixtureB(), walked: 38110, passes: 3 };
    },
  });
  await scanner.scan({ place: "1" }).done;

  assert.ok(seen.busy, "ระหว่างรอบต้องมี busy");
  assert.equal(seen.busy.step, "walk");
  assert.equal(seen.busy.pass, 2);
  assert.equal(seen.busy.passCount, 2);
  assert.equal(seen.busy.walked, 18000);
  assert.equal(seen.busy.elapsedMs, 61000);
  assert.ok(seen.busy.pct > 10);
  assert.deepEqual(seen.busy.passLog.map((p) => p.ms), [28000, 33000]);
});

test("J5. ตารางเวลาต่อ pass ยังอ่านได้หลังรอบจบแล้ว (lastPasses)", async () => {
  const clock = fakeClock();
  const passes = [{ ms: 28000, walked: 9000 }, { ms: 52000, walked: 9000 }, { ms: 101000, walked: 9000 }];
  const { scanner } = makeScanner({ clock, runTurn: turnWithPasses(clock, passes), history: [{ parts: 38110 }] });
  await scanner.scan({ place: "1" }).done;
  const b = scanner.status().body;
  assert.equal(b.busy, null, "จบแล้วต้องไม่มีงานค้าง");
  assert.equal(b.lastPasses.passes.length, 3);
  assert.deepEqual(b.lastPasses.passes.map((p) => p.ms), [28000, 52000, 101000]);
  assert.equal(b.lastPasses.passes[2].done, true);
});

test("J6. ไม่มี onProgress ยิงเข้ามาเลย (เช่นเทิร์นเก่าที่ยิง /scan-result ทีเดียว) รอบสแกนต้องยังจบปกติ", async () => {
  const { scanner, saved } = makeScanner({ runTurn: async () => fixtureB() });
  const done = await scanner.scan({ place: "1" }).done;
  assert.ok(done && done.id, "ต้องได้ผลวิเคราะห์เหมือนเดิม");
  assert.equal(saved.length, 1);
  assert.equal(scanner.status().body.busy, null);
});

test("J7. index.js ต่อสายจริง: route /scan-batch เรียก onProgress ของ scanner ทุก pass", () => {
  const src = fs.readFileSync(path.join(PLUGIN_DIR, "index.js"), "utf8");
  assert.match(src, /function runTurn\(\{ agent, prompt, scanId, timeoutMs, onProgress \}\)/);
  assert.match(src, /progress: typeof onProgress === "function" \? onProgress : null/);
  assert.match(src, /if \(w\.progress\) \{/, "route /scan-batch ต้องเรียก progress กลับ");
  const scanner = fs.readFileSync(path.join(PLUGIN_DIR, "lib", "scanner.js"), "utf8");
  assert.match(scanner, /onProgress: notePass/, "scanner ต้องยื่น notePass ให้ runTurn");
});

test("J8. progress ที่ระเบิด ต้องไม่ทำให้ batch ตกหาย (index.js ห่อ try/catch ไว้)", () => {
  const src = fs.readFileSync(path.join(PLUGIN_DIR, "index.js"), "utf8");
  const i = src.indexOf("if (w.progress) {");
  assert.ok(i > 0);
  const block = src.slice(i, i + 700);
  assert.match(block, /try \{/);
  assert.match(block, /catch \(e\)/);
  // batch ต้องถูก push ก่อนเรียก progress เสมอ
  assert.ok(src.indexOf("w.batches.push(batch);") < i, "ต้อง push batch ก่อนแล้วค่อยรายงานความคืบหน้า");
});
