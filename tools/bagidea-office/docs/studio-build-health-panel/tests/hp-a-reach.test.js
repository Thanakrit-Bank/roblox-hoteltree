// 🩺 A. ไปถึง Studio (spec §0) — test-plan §A
"use strict";

const test = require("node:test");
const assert = require("node:assert");
const path = require("node:path");
const fs = require("node:fs");

const { PLUGIN_DIR, fixtureB, shippedAnchorExclude, shippedExcludeNames } = require("./fixtures");
const { createScanner } = require(path.join(PLUGIN_DIR, "lib", "scanner"));
const scanjob = require(path.join(PLUGIN_DIR, "lib", "scanjob"));

const chunkSrc = () => fs.readFileSync(path.join(PLUGIN_DIR, "luau", "health-scan.lua"), "utf8");

function makeScanner(over = {}) {
  const calls = { turns: [], broadcasts: [] };
  const saved = [];
  const scanner = createScanner({
    version: "0.2.0-test",
    chunkSrc,
    reg: { agents: { "oribe-souta": { tools: ["mcp:roblox_studio"] } } },
    loadConfig: () => ({ anchorExclude: shippedAnchorExclude(), excludeNames: shippedExcludeNames() }),
    readLogText: () => "",
    logPath: () => "C:/logs/x_Studio_last.log",
    shipBoardStatus: async () => null,
    scanStore: { save: (r) => saved.push(r), history: () => [], read: () => null },
    broadcast: (e) => calls.broadcasts.push(e),
    log: () => {},
    runTurn: async (a) => { calls.turns.push(a); return fixtureB(); },
    ...over,
  });
  return { scanner, calls, saved };
}

test("A1. Studio อยู่ใน Play → ตอบ studio-in-play และไม่ยิง execute_luau เลยสักครั้ง", async () => {
  const { scanner, calls } = makeScanner({ studioState: async () => ({ ok: true, mode: "Play" }) });
  const r = scanner.scan({ place: "136109169657302" });
  const done = await r.done;
  assert.equal(done.state, "failed");
  assert.equal(done.reason, "studio-in-play");
  assert.equal(calls.turns.length, 0, "ห้ามยืมเทิร์นหรือส่ง chunk เข้าไปเลยเมื่อรู้ว่าอยู่ใน Play");
});

test("A2. Studio อยู่ใน Edit → ประกอบ chunk แล้วส่งต่อ", async () => {
  const { scanner, calls } = makeScanner({ studioState: async () => ({ ok: true, mode: "Edit" }) });
  const done = await scanner.scan({ place: "136109169657302" }).done;
  assert.equal(calls.turns.length, 1);
  assert.match(calls.turns[0].prompt, /get_studio_state/);
  assert.ok(done.id && done.duplicateNames, "ต้องได้ผลวิเคราะห์กลับมา");
});

test("A3. เทิร์นที่ยืมไปเกินเวลา → รายงาน timeout ไม่ใช่รายงานว่าสำเร็จ", async () => {
  const { scanner } = makeScanner({
    runTurn: async () => { const e = new Error("ไม่มีผลสแกนกลับมาใน 6 นาที"); e.reason = "timeout"; throw e; },
  });
  const done = await scanner.scan({ place: "136109169657302" }).done;
  assert.equal(done.state, "failed");
  assert.equal(done.reason, "timeout");
});

test("A4. chunk และ prompt ต้องผ่าน assertReadOnly — ของต้องห้ามถูก throw ก่อนส่ง", () => {
  // forbidden-sample: บรรทัดนี้ต้องเอ่ยชื่อคำสั่งต้องห้ามได้ ไม่งั้นเทสไม่ได้พิสูจน์อะไรเลย
  for (const bad of ["game:SavePlace()", "PublishPlace(1)", "SaveToRoblox()", "x:Save()", "SaveAs('a')", // forbidden-sample
                     "DataModel:Save()", "StartPlay()", "svc:Play()"]) { // forbidden-sample
    assert.throws(() => scanjob.assertReadOnly(`local a = 1\n${bad}\n`, "test"),
      /refuses to send/, `ต้องปฏิเสธ ${bad}`);
  }
  // ของจริงต้องผ่าน
  assert.doesNotThrow(() => scanjob.buildLuauChunk(["Workspace"], chunkSrc()));
  assert.doesNotThrow(() => scanjob.buildPrompt({ scanId: "s1", place: "1", base: "http://x", chunk: "-- ok" }));
  // prompt พูดคำว่า "ห้ามกด Ctrl+S" ได้ แต่เรียกคำสั่งเซฟไม่ได้
  const prompt = scanjob.buildPrompt({ scanId: "s1", place: "1", base: "http://x", chunk: "-- ok" });
  assert.match(prompt, /Do not press Ctrl\+S/);
  assert.match(prompt, /Do not take a studio-lease/);
});

test("A4b. ถ้ามีคนเผลอใส่คำสั่งเซฟลง health-scan.lua ตัว build ต้องพังทันที", () => {
  const tainted = chunkSrc() + '\ngame:SavePlace()\n'; // forbidden-sample
  assert.throws(() => scanjob.buildLuauChunk(["Workspace"], tainted), /refuses to send/);
});

test("A5. ไม่ถือ studio-lease เลยก็สแกนได้ (spec §0.4) — ไม่มีการถาม lease ในเส้นทางนี้", async () => {
  let leaseAsked = false;
  const { scanner } = makeScanner({
    shipBoardStatus: async (q) => { if (String(q && q.cmd) === "status") leaseAsked = true; return null; },
  });
  const done = await scanner.scan({ place: "136109169657302" }).done;
  assert.ok(done.id, "ต้องสแกนจบแม้ไม่มี lease");
  assert.equal(leaseAsked, false);
  const src = fs.readFileSync(path.join(PLUGIN_DIR, "lib", "scanner.js"), "utf8");
  assert.ok(!/studio-lease/.test(src.replace(/^.*\/\/.*$/gm, "")), "โค้ด scanner ต้องไม่ไปขอ studio-lease");
});

test("A6. กำลังสแกนอยู่แล้ว สั่งซ้ำ → 409 busy ไม่ใช่ยืมเทิร์นซ้อน", async () => {
  let release;
  const gate = new Promise((r) => { release = r; });
  const { scanner, calls } = makeScanner({ runTurn: async (a) => { calls.turns.push(a); await gate; return fixtureB(); } });
  const first = scanner.scan({ place: "1" });
  await new Promise((r) => setImmediate(r));
  const second = scanner.scan({ place: "1" });
  assert.equal(second.status, 409);
  assert.equal(second.body.reason, "busy");
  release();
  await first.done;
  assert.equal(calls.turns.length, 1);
});
