// เทสของ Studio Save Guard — รันด้วย:  node --test tests/guard.test.js
// ไม่ต้องมี Roblox Studio, ไม่ต้องมี daemon, ไม่แตะดิสก์ (mock log + mock studio-lease)
"use strict";

const test = require("node:test");
const assert = require("node:assert");
const { createGuard } = require("../plugin/lib/guard");
const { scanLog, deltaOf } = require("../plugin/lib/logscan");
const { LINES, makeEnv, okLease, blockedLease, noLease, happySchedule } = require("./helpers");

const AGENT = "oribe-souta";
const SESSION = "s1790000000000";
const PLACE = "136109169657302";
const req = (extra = {}) => ({ agent: AGENT, session: SESSION, place: PLACE, ...extra });

// ── 1. หลักฐานใน log ───────────────────────────────────────────────────────────
test("1. scanLog อ่านลำดับการเซฟจริงจาก log ของ Studio ได้ครบสี่บรรทัด", () => {
  const text = [LINES.noise(), LINES.publish(), LINES.saving(), LINES.cloud(), LINES.saved()].join("\n");
  const s = scanLog(text);
  assert.equal(s.publish2.length, 1);
  assert.equal(s.publishOther.length, 0);
  assert.equal(s.saving.length, 1);
  assert.equal(s.cloud.length, 1);
  assert.equal(s.cloud[0].ms, 10178);
  assert.equal(s.saved.length, 1);
  assert.equal(s.saved[0].place, "ต้นไม้เก่าเเก่ เเละ โรงเเรม");   // ชื่อเพลสภาษาไทยต้องไม่หาย
  assert.equal(s.errors.length, 0, "บรรทัด Lua ที่มีคำว่า failed ลอยๆ ต้องไม่ถูกนับเป็น error");
  const d = deltaOf(scanLog(LINES.noise()), s);
  assert.equal(d.saved.length, 1);
});

// ── 2. ด่าน lease ─────────────────────────────────────────────────────────────
test("2. [A2/E3] มีคนอื่นถืออยู่ → 409 พร้อมชื่อคนถือ, ไม่แตะ Studio, broadcast .failed", async () => {
  const env = makeEnv({ lease: blockedLease(AGENT, "kaede-mizuki") });
  const r = await createGuard(env.deps).save(req());
  assert.equal(r.status, 409);
  assert.equal(r.body.ok, false);
  assert.equal(r.body.reason, "held-by-other");
  assert.equal(r.body.holder, "kaede-mizuki");
  assert.equal(r.body.message, r.body.msg, "spec §0 ใช้ชื่อฟิลด์ message");
  assert.equal(env.calls.invoke.length, 0, "ห้ามกดเมนูเมื่อไม่ได้ถือ lease");
  assert.equal(env.calls.shipBoard.length, 0);
  assert.equal(env.events("failed").length, 1, "spec §3.2: ล้มเหลวทุกแบบต้อง broadcast .failed");
  const evt = env.calls.broadcast.find((b) => b.evt.type === "plugin.event").evt;
  assert.equal(evt.event, "studio-save-guard.failed");
  assert.equal(evt.holder, AGENT);
  assert.equal(evt.place, PLACE);
  assert.ok(evt.timestamp && evt.reason);
  assert.equal(env.state.runs.at(-1).reason, "held-by-other");
});

test("3. [A3] allowed:true แต่ไม่มีใครถือ lease เลย → 409 no-lease (ยังไม่ได้ acquire)", async () => {
  const env = makeEnv({ lease: noLease(AGENT) });
  const r = await createGuard(env.deps).save(req());
  assert.equal(r.status, 409);
  assert.equal(r.body.reason, "no-lease");
  assert.equal(r.body.holder, null);
  assert.equal(env.calls.invoke.length, 0);
});

test("4. session ของตัวเองถูกส่งต่อให้ studio-lease เสมอ (sibling session ต้องถูกจับได้)", async () => {
  const env = makeEnv({ lease: blockedLease(AGENT, AGENT, "s_sibling") });
  const r = await createGuard(env.deps).save(req());
  assert.deepEqual(env.calls.lease[0], { agent: AGENT, session: SESSION });
  assert.equal(r.status, 409);
  assert.equal(r.body.holder, AGENT);
  assert.equal(r.body.holderSession, "s_sibling");
});

test("5. [A4] ถาม studio-lease ไม่ได้ → 409 ไม่เดาว่าตัวเองถือ", async () => {
  const env = makeEnv({ leaseThrows: "ECONNREFUSED 127.0.0.1:8787" });
  const r = await createGuard(env.deps).save(req());
  assert.equal(r.status, 409);
  assert.equal(r.body.reason, "lease-unreachable");
  assert.equal(env.calls.invoke.length, 0);
});

test("5b. [A3] holds มีของ agent อื่นแต่ไม่มีของเรา → ยังเป็น no-lease", async () => {
  const env = makeEnv({ lease: { ok: true, allowed: true, agent: AGENT, blockedBy: null,
    holds: [{ leaseId: "l_x", agent: "kaede-mizuki", studioId: "default" }], message: "" } });
  const r = await createGuard(env.deps).save(req());
  assert.equal(r.status, 409);
  assert.equal(r.body.reason, "no-lease");
  assert.equal(env.calls.invoke.length, 0);
});

// ── 3. อินพุต ────────────────────────────────────────────────────────────────
test("6. ขาด agent / place ไม่ใช่ place id → 400 ตั้งแต่ยังไม่ถาม lease", async () => {
  const env = makeEnv();
  const g = createGuard(env.deps);
  const noAgent = await g.save({ place: PLACE });
  assert.equal(noAgent.status, 400);
  const badPlace = await g.save(req({ place: "HotelSuite" }));
  assert.equal(badPlace.status, 400);
  assert.match(badPlace.body.msg, /place/);
  assert.equal(env.calls.lease.length, 0);
  assert.equal(env.calls.invoke.length, 0);
});

test("7. args แบบ key=value ของเอเจนต์ถูกอ่านเหมือน payload", async () => {
  const env = makeEnv({ schedule: happySchedule() });
  const r = await createGuard(env.deps).save({ args: `agent=${AGENT} session=${SESSION} place=${PLACE} timeoutSec=30` });
  assert.equal(r.status, 200);
  assert.equal(r.body.ok, true);
});

// ── 4. เส้นทางสำเร็จ ──────────────────────────────────────────────────────────
test("8. เซฟสำเร็จ: saved 1 บรรทัดพอดี + จดลง ship-board + broadcast studio-save-guard.saved", async () => {
  const env = makeEnv({ schedule: happySchedule() });
  const r = await createGuard(env.deps).save(req());
  assert.equal(r.status, 200);
  assert.equal(r.body.ok, true);
  assert.equal(r.body.saved, 1);
  assert.equal(r.body.cloudMs, 10178);
  assert.equal(r.body.placeName, "ต้นไม้เก่าเเก่ เเละ โรงเเรม");
  assert.equal(env.calls.invoke.length, 1);
  assert.equal(env.calls.invoke[0].dryRun, false);
  assert.deepEqual(env.calls.shipBoard.length, 1);
  assert.equal(env.calls.shipBoard[0].place, PLACE);
  assert.equal(env.calls.shipBoard[0].by, AGENT);
  assert.equal(env.events("saved").length, 1);
  assert.equal(env.events("failed").length, 0);
  assert.equal(env.state.runs.at(-1).ok, true);
  assert.equal(env.state.runs.at(-1).reason, "saved");
});

test("9. ship-board ล้ม ไม่ทำให้การเซฟที่เกิดขึ้นจริงกลายเป็นล้มเหลว", async () => {
  const env = makeEnv({ schedule: happySchedule(), shipBoardThrows: "ship-board ไม่ตอบใน 8000 ms" });
  const r = await createGuard(env.deps).save(req());
  assert.equal(r.status, 200);
  assert.equal(r.body.ok, true);
  assert.equal(r.body.shipBoard.ok, false);
  assert.match(r.body.shipBoard.msg, /ship-board/);
  assert.equal(env.events("saved").length, 1);
});

// ── 5. dry run ───────────────────────────────────────────────────────────────
test("10. dryRun=1 ทำทุกอย่างยกเว้นกด: เช็ก lease, เดินเมนูเจอ Save to Roblox, ไม่จด ship-board", async () => {
  const env = makeEnv();
  const r = await createGuard(env.deps).save(req({ dryRun: 1 }));
  assert.equal(r.status, 200);
  assert.equal(r.body.dryRun, true);
  assert.equal(r.body.wouldInvoke, "Save to Roblox");
  assert.deepEqual(r.body.target, { name: "Save to Roblox", className: "", enabled: true });
  assert.equal(env.calls.lease.length, 1);
  assert.equal(env.calls.invoke.length, 1);
  assert.equal(env.calls.invoke[0].dryRun, true, "ต้องเรียกสคริปต์ด้วยโหมด -DryRun");
  assert.equal(env.calls.shipBoard.length, 0);
  assert.equal(env.events("saved").length, 0, "dry run ห้าม broadcast ว่าเซฟแล้ว");
  assert.equal(env.state.runs.at(-1).kind, "dry-run");
});

test("11. dryRun ที่ไม่ได้ถือ lease ก็ถูกปฏิเสธเหมือนกัน", async () => {
  const env = makeEnv({ lease: blockedLease(AGENT, "kaede-mizuki") });
  const r = await createGuard(env.deps).save(req({ dryRun: 1 }));
  assert.equal(r.status, 409);
  assert.equal(env.calls.invoke.length, 0);
});

// ── 6. เส้นทางพัง ────────────────────────────────────────────────────────────
test("12. [D2/E3] timeout: log ไม่ขยับเลย → 504, แนบ outputCapture, ไม่จด ship-board", async () => {
  const env = makeEnv({ schedule: [] });
  const r = await createGuard(env.deps).save(req({ timeoutSec: 30, retries: 0 }));
  assert.equal(r.status, 504);
  assert.equal(r.body.reason, "timeout");
  assert.equal(r.body.seen.publish2, 0);
  assert.equal(env.calls.capture.length, 1, "spec §1.4: ล้มเหลวต้องแนบ Output pane มาด้วย");
  assert.deepEqual(r.body.outputCapture.hits, ['HIT [ControlType.Text] Saving to Roblox...']);
  assert.equal(env.state.runs.at(-1).outputCapture.ok, true);
  assert.equal(env.calls.shipBoard.length, 0);
  assert.equal(env.events("failed").length, 1);
  assert.equal(env.events("saved").length, 0);
  assert.ok(env.elapsed() >= 30000, "ต้องรอจนครบ timeoutSec จริง");
});

test("13. [F3] timeout ครึ่งทาง (กดติดแต่คลาวด์ไม่ตอบ) → ห้ามกดซ้ำแม้ยังเหลือ retries", async () => {
  const env = makeEnv({ schedule: [{ afterMs: 1000, lines: [LINES.publish(), LINES.saving()] }] });
  const r = await createGuard(env.deps).save(req({ timeoutSec: 20, retries: 2 }));
  assert.equal(r.status, 504);
  assert.equal(r.body.seen.publish2, 1);
  assert.equal(r.body.seen.saved, 0);
  assert.equal(env.calls.invoke.length, 1, "เห็น publishType=2 แล้วห้ามกดใหม่ — กดซ้ำ = เซฟซ้อน");
});

test("14. double-save: log มี Saved new changes สองบรรทัด → ล้มเหลว ไม่ใช่ผ่าน", async () => {
  const env = makeEnv({ schedule: [
    { afterMs: 1000, lines: [LINES.publish(), LINES.saving()] },
    { afterMs: 11000, lines: [LINES.cloud(), LINES.saved(), LINES.saved("2026-09-21T13:29:12.500Z")] },
  ] });
  const r = await createGuard(env.deps).save(req({ timeoutSec: 60 }));
  assert.equal(r.status, 500);
  assert.equal(r.body.reason, "double-save");
  assert.equal(r.body.saved, 2);
  assert.equal(env.calls.shipBoard.length, 0, "เซฟซ้อนห้ามจดลงสมุด ship-board");
  assert.equal(env.events("failed").length, 1);
});

test("15. save ซ้อน save: รันที่สองถูกปฏิเสธ 409 busy ระหว่างรันแรกยังไม่จบ", async () => {
  let release;
  const gate = new Promise((r) => { release = r; });
  const env = makeEnv({ schedule: happySchedule() });
  const slow = { ...env.deps, leaseStatus: async (q) => { await gate; return okLease(AGENT); } };
  const g = createGuard(slow);
  const first = g.save(req());
  const second = await g.save(req());
  assert.equal(second.status, 409);
  assert.equal(second.body.reason, "busy");
  assert.equal(second.body.holder, AGENT);
  release();
  const r1 = await first;
  assert.equal(r1.status, 200);
  assert.equal(env.calls.invoke.length, 1, "กดเมนูครั้งเดียวเท่านั้น");
  assert.equal(g.isBusy(), false);
});

test("16. [spec §1.4] publishType เป็นแค่หลักฐานประกอบ: ไม่มีบรรทัด Saved = ไม่ผ่าน, มี = ผ่านพร้อมคำเตือน", async () => {
  // ก) เห็น publishType=2 แต่ไม่มีบรรทัดจบ → ห้ามนับว่าเซฟ
  const half = makeEnv({ schedule: [{ afterMs: 1000, lines: [LINES.publish(), LINES.saving(), LINES.cloud()] }] });
  const a = await createGuard(half.deps).save(req({ timeoutSec: 20, retries: 0 }));
  assert.equal(a.status, 504);
  assert.equal(half.calls.shipBoard.length, 0);

  // ข) มี publishType แปลกปนมา แต่บรรทัด Saved new changes มาครบ → ผ่าน และเตือนไว้
  const odd = makeEnv({ schedule: [
    { afterMs: 1000, lines: [LINES.publish("2026-09-21T13:29:01.688Z", 1), LINES.saving()] },
    { afterMs: 6000, lines: [LINES.cloud(), LINES.saved()] },
  ] });
  const b = await createGuard(odd.deps).save(req({ timeoutSec: 60 }));
  assert.equal(b.status, 200);
  assert.equal(b.body.corroborated, false, "ไม่มี publishType=2 → ถือว่าหลักฐานประกอบไม่ครบ");
  assert.ok(b.body.warnings.some((w) => /publishType/.test(w)));
  assert.equal(b.body.seen.publishOther, 1);
  assert.equal(odd.calls.shipBoard.length, 1);
});

test("16b. [D6] Studio ตอบ \"No changes to the place detected. Did not save.\" → พิสูจน์ไม่ได้ ไม่ใช่ผ่าน", async () => {
  const env = makeEnv({ schedule: [
    { afterMs: 1000, lines: [LINES.publish()] },
    { afterMs: 3000, lines: [LINES.noChanges()] },
  ] });
  const r = await createGuard(env.deps).save(req({ timeoutSec: 120, retries: 0 }));
  assert.equal(r.status, 500);
  assert.equal(r.body.reason, "no-changes");
  assert.equal(env.calls.shipBoard.length, 0, "ไม่มีหลักฐาน = ไม่จดลงสมุด");
  assert.equal(env.calls.capture.length, 1);
  assert.ok(env.elapsed() < 20000, "เจอบรรทัดนี้แล้วเลิกรอได้เลย");
});

// ── 0.2.1: บั๊กของรอบ ssg_1790068941376 — Studio 0.739 พิมพ์ No changes ลงช่อง CreatorOutput ──
test("16b-1. [0.2.1] บรรทัด No changes ต้องถูกจับทั้งสองช่อง — [FLog::CreatorOutput] (จริง 22 ก.ย.) และ [FLog::Output] (เดิม)", () => {
  // คัดลอกทั้งบรรทัดจาก 0.739.0.7390687_20260922T091130Z_Studio_707F3_last.log:2343
  const real = "2026-09-22T09:22:23.153Z,652.153259,a140,6,Info [FLog::CreatorOutput] No changes to the place detected. Did not save.";
  const s = scanLog(real);
  assert.equal(s.noChanges.length, 1, "regex ของ v0.2.0 จับแค่ [FLog::Output] → บรรทัดนี้หลุด แล้ว guard รอจนหมดเวลา");
  assert.equal(s.noChanges[0].at, Date.parse("2026-09-22T09:22:23.153Z"), "ต้องอ่าน timestamp ของบรรทัดได้");
  assert.equal(s.errors.length, 0, "บรรทัดนี้ไม่ใช่ error ของการเซฟ (else-if ห้ามสลับ)");
  assert.equal(s.saved.length, 0, "ไม่มีอะไรถูกเซฟ");

  const old = scanLog(LINES.noChanges());                       // ช่องเดิมต้องไม่ถูกทำให้เสีย
  assert.equal(old.noChanges.length, 1, "ช่อง [FLog::Output] เดิมยังต้อง match");
  assert.equal(scanLog(LINES.noChangesCreator()).noChanges.length, 1);

  // regex ต้องยังแคบ: ช่องอื่นหรือข้อความที่คล้ายกันแต่ไม่ใช่ ห้าม match
  assert.equal(scanLog("… [FLog::StudioKeyEvents] No changes to the place detected. Did not save.").noChanges.length, 0);
  assert.equal(scanLog(real.replace(" Did not save.", "")).noChanges.length, 0, "ต้องมีท่อน Did not save. ครบ");
});

test("16b-2. [0.2.1] เจอ [FLog::CreatorOutput] No changes → ตอบ no-changes ok:false ทันที ไม่รอ timeout และไม่จด ship-board", async () => {
  const env = makeEnv({ schedule: [
    { afterMs: 1000, lines: [LINES.publish(), LINES.saving()] },
    { afterMs: 3000, lines: [LINES.noChangesCreator()] },
  ] });
  const r = await createGuard(env.deps).save(req({ timeoutSec: 120, retries: 0 }));
  assert.equal(r.status, 500);
  assert.equal(r.body.ok, false, "spec §1.4: พิสูจน์ไม่ได้ = ไม่ผ่าน");
  assert.equal(r.body.reason, "no-changes");
  assert.notEqual(r.body.reason, "timeout", "นี่คือบั๊กเดิมของรอบ ssg_1790068941376");
  assert.equal(r.body.seen.noChanges, 1, "รอบของ Rin ได้ seen.noChanges=0 เพราะ regex ไม่ match");
  assert.ok(env.elapsed() < 20000, `ต้องเลิกรอทันทีที่เจอบรรทัด ไม่ใช่รอครบ 120s (ใช้ไป ${env.elapsed()}ms)`);
  assert.equal(env.calls.invoke.length, 1, "ห้ามกดเมนูซ้ำ");
  assert.equal(env.calls.shipBoard.length, 0, "ไม่มีหลักฐาน = ไม่จดลงสมุด");
  assert.equal(env.events("failed").length, 1);
  assert.equal(env.state.runs.at(-1).reason, "no-changes");
});

test("16c. [D4] ชื่อเพลสใน log ไม่ตรงกับที่ผู้เรียกบอก → ผ่านแต่ต้องติดธงไว้ ไม่เงียบ", async () => {
  const env = makeEnv({ schedule: happySchedule("บ้านคนอื่น") });
  const r = await createGuard(env.deps).save(req({ placeName: "ต้นไม้เก่าเเก่ เเละ โรงเเรม" }));
  assert.equal(r.status, 200);
  assert.equal(r.body.placeNameMismatch, true);
  assert.equal(r.body.placeName, "บ้านคนอื่น");
  assert.ok(r.body.warnings.some((w) => /ไม่ตรง/.test(w)));
  assert.ok(env.calls.log.some((m) => /ไม่ตรง/.test(m)), "ต้องเขียนลง daemon log ด้วย");
  assert.equal(env.state.runs.at(-1).placeNameMismatch, true);
});

test("17. Studio บอกเองว่า commit ล้ม → 500 studio-error ไม่ต้องรอจนหมดเวลา", async () => {
  const env = makeEnv({ schedule: [
    { afterMs: 1000, lines: [LINES.publish(), LINES.saving()] },
    { afterMs: 4000, lines: [LINES.commitFailed()] },
  ] });
  const r = await createGuard(env.deps).save(req({ timeoutSec: 120 }));
  assert.equal(r.status, 500);
  assert.equal(r.body.reason, "studio-error");
  assert.ok(env.elapsed() < 10000, `เจอ error แล้วต้องเลิกรอ ไม่ใช่รอครบ 120 วินาที (ผ่านไป ${env.elapsed()} ms)`);
});

test("18. [F1] retry: ขั้นกดเมนูพังครั้งแรก แล้วครั้งที่สองสำเร็จ → save ผ่าน", async () => {
  const fail = { ok: false, code: 1, stdout: "", stderr: "MenuBar not found" };
  const good = { ok: true, code: 0, stdout: "TARGET name=[Save to Roblox] class=[] enabled=True\nINVOKED\n", stderr: "" };
  const env = makeEnv({ invokeResults: [fail, good], schedule: happySchedule() });
  const r = await createGuard(env.deps).save(req({ timeoutSec: 30, retries: 2 }));
  assert.equal(r.status, 200);
  assert.equal(r.body.attempts, 2, "ใช้ retry ไปหนึ่งครั้ง");
  assert.equal(env.calls.invoke.length, 2);
  assert.equal(env.calls.shipBoard.length, 1);
});

test("19. [B2/F2] สคริปต์ UIA พังทุกครั้ง → กดรวม retries+1 ครั้งพอดี แล้วตอบ uia-failed", async () => {
  const env = makeEnv({ invokeResults: [{ ok: false, code: 1, stdout: "",
    stderr: "Studio window not found — ไม่พบหน้าต่าง RBX::Studio::MainWindow" }] });
  const r = await createGuard(env.deps).save(req({ retries: 2 }));
  assert.equal(r.status, 500);
  assert.equal(r.body.reason, "uia-failed");
  assert.equal(r.body.attempts, 3, "retries=2 → กดได้ 3 ครั้ง ไม่ใช่ 4");
  assert.equal(env.calls.invoke.length, 3);
  assert.match(r.body.msg, /RBX::Studio::MainWindow/);
  assert.equal(env.events("failed").length, 1);
  assert.equal(env.calls.shipBoard.length, 0);
});

test("19b. [D3] บรรทัด Saved new changes ของรอบก่อนที่อยู่ในไฟล์อยู่แล้ว ห้ามถูกนับเป็นของรอบนี้", async () => {
  const stale = [LINES.publish("2026-09-21T13:00:00.000Z"), LINES.saving("2026-09-21T13:00:01.000Z"),
    LINES.cloud("2026-09-21T13:00:10.000Z"), LINES.saved("2026-09-21T13:00:11.000Z")].join("\n") + "\n";
  const env = makeEnv({ initialLog: stale, schedule: [] });
  const r = await createGuard(env.deps).save(req({ timeoutSec: 20, retries: 0 }));
  assert.equal(r.status, 504, "ไฟล์มีบรรทัดสำเร็จเก่าอยู่ แต่รอบนี้ไม่มีอะไรใหม่ = ยังไม่ผ่าน");
  assert.equal(r.body.seen.saved, 0);
  assert.equal(env.calls.shipBoard.length, 0);
});

test("19c. [D5] มีหลายไฟล์ log → ใช้ไฟล์ใหม่สุด และหาใหม่ทุกครั้งที่เรียก ไม่จำของเดิม", async () => {
  const older = { path: "C:/logs/old_Studio_11111_last.log", mtime: 1 };
  const newer = { path: "C:/logs/new_Studio_22222_last.log", mtime: 2 };
  const seen = [];
  const env = makeEnv({ logs: [older, newer], schedule: happySchedule() });
  const g = createGuard({ ...env.deps,
    listLogs: () => (seen.length === 0 ? [newer, older] : [older, newer]).map((l) => ({ ...l })),
    readLog: (p) => { if (seen.at(-1) !== p) seen.push(p); return env.deps.readLog(p); } });
  const first = await g.save(req());
  assert.equal(first.body.logFile, newer.path);
  const second = await g.save(req({ timeoutSec: 10, retries: 0 }));
  assert.equal(second.body.run.logFile, older.path, "รอบที่สองต้องหาไฟล์ใหม่สุดใหม่ ไม่ใช้ค่าที่จำไว้");
});

test("20. ไม่มีไฟล์ log ของ Studio → 424 ไม่กดอะไรทั้งนั้น", async () => {
  const env = makeEnv({ logs: [] });
  const r = await createGuard(env.deps).save(req());
  assert.equal(r.status, 424);
  assert.equal(r.body.reason, "no-studio-log");
  assert.equal(env.calls.invoke.length, 0);
});

test("21. log ถูกหมุนใหม่ระหว่างรอ → ไม่เดาว่าผ่าน ตอบ log-rotated", async () => {
  const env = makeEnv({ initialLog: new Array(50).fill(LINES.noise()).join("\n") + "\n" });
  const g = createGuard({ ...env.deps, sleep: async (ms) => { await env.deps.sleep(ms); env.setLog("สั้นจู๋\n"); } });
  const r = await g.save(req({ timeoutSec: 30, retries: 0 }));
  assert.equal(r.status, 500);
  assert.equal(r.body.reason, "log-rotated");
  assert.equal(env.calls.shipBoard.length, 0);
});

// ── 7. status / history ──────────────────────────────────────────────────────
test("22. history เรียงใหม่สุดก่อน กรองตาม agent/place ได้ และ status นับถูก", async () => {
  const env = makeEnv({ schedule: happySchedule() });
  const g = createGuard(env.deps);
  await g.save(req({ dryRun: 1 }));
  await g.save(req());
  await g.save(req({ agent: "kaede-mizuki", place: "999999999" , dryRun: 1 }));

  const h = g.history({ limit: 10 }).body;
  assert.equal(h.runs.length, 3);
  assert.equal(h.runs[0].agent, "kaede-mizuki", "ใหม่สุดต้องมาก่อน");
  assert.equal(g.history({ agent: AGENT }).body.count, 2);
  assert.equal(g.history({ place: "999999999" }).body.count, 1);

  const s = (await g.status({})).body;
  assert.equal(s.ok, true);
  assert.equal(s.runs, 3);
  assert.equal(s.saved, 1);
  assert.equal(s.failed, 0);
  assert.equal(s.dryRuns, 2);
  assert.equal(s.busy, null);
  assert.equal(s.menuItem, "Save to Roblox");
  assert.equal(s.scripts.save, true);
});

test("23. status ที่ใส่ agent= บอกได้ว่าตอนนี้เซฟได้หรือใครขวางอยู่", async () => {
  const blocked = makeEnv({ lease: blockedLease(AGENT, "kaede-mizuki") });
  const s1 = (await createGuard(blocked.deps).status({ agent: AGENT, session: SESSION })).body;
  assert.equal(s1.canSave, false);
  assert.equal(s1.lease.holder, "kaede-mizuki");

  const free = makeEnv();
  const s2 = (await createGuard(free.deps).status({ agent: AGENT, session: SESSION })).body;
  assert.equal(s2.canSave, true);
  assert.equal(s2.lease.holder, AGENT);
});

test("24. ประวัติเก็บสิ่งที่ M4 ต้องใช้เป็นหลักฐาน: บรรทัด Saved new changes และเวลาที่ใช้", async () => {
  const env = makeEnv({ schedule: happySchedule() });
  const r = await createGuard(env.deps).save(req());
  const run = env.state.runs.at(-1);
  assert.match(run.savedLine, /\[FLog::CreatorOutput\] Saved new changes/);
  assert.equal(run.publishType2, 1);
  assert.equal(run.corroborated, true);
  assert.equal(run.outcome, "saved");
  assert.ok(/^\d{4}-\d{2}-\d{2}T/.test(run.timestamp), "history ต้องมี timestamp ISO ตาม spec §2");
  assert.equal(run.place, PLACE);
  assert.equal(run.session, SESSION);
  assert.ok(run.durationMs >= 11000);
  assert.equal(r.body.logFile, env.deps.listLogs()[0].path);
});

// ── 8. ขอบของ regex จับ error (โน้ตของ Rin จากการตรวจรับ M2) ──────────────────
// RE.error แคบไว้ตั้งใจ: นับเป็น error ก็ต่อเมื่อคำว่า fail/error เกาะกับ
// save/commit/publish/upload ในระยะ 40 ตัวอักษร และบรรทัดนั้นต้องเป็น [FLog::CreatorOutput]
// เคสเหล่านี้คือขอบที่ถ้าเผลอขยาย/หดี regex แล้วจะพังทันที
const CO = (msg, iso = "2026-09-21T13:29:06.000Z") =>
  `${iso},3416.000000,51dc,6,Info [FLog::CreatorOutput] ${msg}`;
const errCount = (line) => scanLog(line).errors.length;

test("25. [edge] error เฉพาะตอน fail/error เกาะกับ save/commit/publish/upload เท่านั้น", () => {
  // เกาะกัน → เป็น error (ทั้งสองลำดับคำ)
  assert.equal(errCount(CO("Info: commit failed with internal error: Http status error (503)")), 1);
  assert.equal(errCount(CO("failed to save place to Roblox")), 1, "fail มาก่อน save ก็ต้องจับได้");
  assert.equal(errCount(CO("Upload error: asset rejected")), 1);
  assert.equal(errCount(CO("ERROR while Saving to Roblox")), 1, "ต้องไม่สนตัวพิมพ์เล็กใหญ่");
  assert.equal(errCount(CO("savePlaceToCloud failed")), 1, "คำที่มีหางอย่าง savePlace… ต้องยังจับได้ (\w* ต่อท้ายได้)");
  // ขอบที่ต้องรู้ไว้: regex ต่อหางได้ แต่ต่อหัวไม่ได้ —  บังคับให้ต้องขึ้นคำใหม่
  // "StudioSavePlaceToCloud" จึงไม่ถูกจับ ซึ่งปลอดภัยเพราะพลาดแล้ว fail closed:
  // ไม่มีบรรทัด Saved new changes → รอจนหมดเวลาแล้วตอบ timeout (พิสูจน์ไม่ได้) ไม่ใช่ผ่าน
  assert.equal(errCount(CO("StudioSavePlaceToCloud failed")), 0,
    "คำที่ถูกต่อหัวแบบ camelCase ไม่ถูกจับ — ถ้าจะขยาย regex ต้องตั้งใจแก้เทสนี้ด้วย");
  // ไม่เกาะกัน → ไม่ใช่ error ของการเซฟ
  assert.equal(errCount(CO("Info: Script 'Workspace.Test', Line 3 - attempt failed")), 0,
    "สคริปต์ในเกม print คำว่า failed ลอยๆ ห้ามทำให้การเซฟกลายเป็นล้มเหลว");
  assert.equal(errCount(CO("Saving to Roblox...")), 0);
});

test("26. [edge] ระยะ 40 ตัวอักษรคือเส้นแบ่งจริง ไม่ใช่ทั้งบรรทัด", () => {
  const gap = (n) => CO(`save ${"x".repeat(n)} failed`);
  assert.equal(errCount(gap(35)), 1, "ห่างพอดีในระยะ → ยังเป็น error");
  assert.equal(errCount(gap(60)), 0,
    "คนละเรื่องในบรรทัดเดียวกัน (ห่างเกิน 40) ห้ามถูกมัดรวมเป็น error ของการเซฟ");
});

test("27. [edge] ขอบของคำ: failover / unsaved / errorless ไม่ใช่ error", () => {
  assert.equal(errCount(CO("save failover scheduled")), 0, "failover ไม่ใช่ failed");
  assert.equal(errCount(CO("unsaved changes error counter reset")), 0, "unsaved ไม่ใช่ save");
  assert.equal(errCount(CO("publish errorless run")), 0, "errorless ไม่ใช่ error");
});

test("28. [edge] บรรทัดที่ไม่ใช่ [FLog::CreatorOutput] ไม่ถูกนับเป็น error ของการเซฟ", () => {
  const other = "2026-09-21T13:29:06.000Z,3416.000000,51dc,6,Info [FLog::Output] save failed";
  assert.equal(scanLog(other).errors.length, 0);
  assert.equal(errCount(CO("save failed")), 1, "บรรทัดเดียวกันแต่เป็น CreatorOutput → เป็น error");
});

test("29. [edge] saved / noChanges มาก่อน error เสมอ (else-if ห้ามสลับ)", () => {
  // บรรทัด Saved new changes ที่บังเอิญมีคำว่า failed อยู่ในชื่อเพลส ต้องยังเป็น 'saved'
  const s = scanLog(CO('Saved new changes in "save failed hotel" to Roblox.'));
  assert.equal(s.saved.length, 1);
  assert.equal(s.saved[0].place, "save failed hotel");
  assert.equal(s.errors.length, 0, "บรรทัดหลักฐานการเซฟห้ามถูกนับซ้ำเป็น error");
  const n = scanLog(LINES.noChanges());
  assert.equal(n.noChanges.length, 1);
  assert.equal(n.errors.length, 0);
});
