// test-plan.md §B end-to-end + §C (silence / fail-open) — the REAL hook process,
// spawned the way Claude Code spawns it: env in, tool payload on stdin, stdout captured.
// No daemon, no Studio, no sleeping: the run's age is written into runs.json.
"use strict";

const test = require("node:test");
const assert = require("node:assert");
const http = require("http");

const { startOffice, tmpDir, ageRun, readRuns, runHook } = require("./helpers");

const CLEAN_STUBS = {
  "ship-board": { ok: true, pending: false, git: { pending: false, dirty: { total: 0 } }, roblox: { pending: false, pendingSaves: 0 } },
  "studio-lease": { ok: true, holds: [], allowed: true },
};

const hookEnv = (office, extra) => Object.assign({
  RUN_CLOCK_PORT: String(office.port),
  RUN_CLOCK_DATA_DIR: office.dataDir,
  OFFICE_TASK: "t1", OFFICE_AGENT: "oribe-souta", OFFICE_SESSION: "sess-1",
}, extra);

const started = (office, task) =>
  office.mod.onEvent("task.started", { task: task || "t1", agent: "oribe-souta", session: "sess-1", title: "M2" });

test("B1/B2 end-to-end: minute 15 speaks once, the very next tool call is silent", async () => {
  const dir = tmpDir("hook-b1");
  const office = await startOffice({ dataDir: dir, stubs: CLEAN_STUBS });
  started(office);
  ageRun(dir, "t1", 15);

  const first = await runHook(hookEnv(office));
  assert.equal(first.code, 0);
  assert.ok(first.context, "it said something");
  assert.match(first.context, /ผ่านไป 15 นาที/);
  assert.match(first.context, /เหลือ ~15 นาทีก่อน daemon ตัดที่ 30/);
  assert.deepEqual(readRuns(dir).t1.firedCheckpoints, ["15"]);
  assert.ok(first.ms < 5000, `inside the 5 s budget (${first.ms} ms)`);

  const second = await runHook(hookEnv(office));
  assert.equal(second.stdout, "", "no stdout the second time");
  assert.equal(second.code, 0);
  assert.deepEqual(readRuns(dir).t1.firedCheckpoints, ["15"], "not recorded twice");
  await office.close();
});

test("B3 end-to-end: at minute 22 it fires 22 only", async () => {
  const dir = tmpDir("hook-b3");
  const office = await startOffice({ dataDir: dir, stubs: CLEAN_STUBS });
  started(office);
  ageRun(dir, "t1", 15);
  await runHook(hookEnv(office));
  ageRun(dir, "t1", 22);
  const r = await runHook(hookEnv(office));
  assert.match(r.context, /ผ่านไป 22 นาที/);
  assert.deepEqual(readRuns(dir).t1.firedCheckpoints, ["15", "22"]);
  await office.close();
});

test("B4 end-to-end: a jump from 5 to 26 minutes records 15+22+25 in one call, says the latest", async () => {
  const dir = tmpDir("hook-b4");
  const office = await startOffice({ dataDir: dir, stubs: CLEAN_STUBS });
  started(office);
  ageRun(dir, "t1", 5);
  const early = await runHook(hookEnv(office));
  assert.equal(early.stdout, "", "minute 5 has nothing to say");

  ageRun(dir, "t1", 26);
  const r = await runHook(hookEnv(office));
  assert.deepEqual(readRuns(dir).t1.firedCheckpoints, ["15", "22", "25"], "none skipped");
  assert.match(r.context, /ผ่านไป 26 นาที/);
  assert.match(r.context, /Landing Checklist/, "25 was among them, so the checklist rides along");

  const again = await runHook(hookEnv(office));
  assert.equal(again.stdout, "", "and none of the three repeats");
  await office.close();
});

test("B6 end-to-end: past 28 there is nothing further", async () => {
  const dir = tmpDir("hook-b6");
  const office = await startOffice({ dataDir: dir, stubs: CLEAN_STUBS });
  started(office);
  ageRun(dir, "t1", 29);
  await runHook(hookEnv(office));                       // claims all four
  assert.deepEqual(readRuns(dir).t1.firedCheckpoints, ["15", "22", "25", "28"]);
  const r = await runHook(hookEnv(office));
  assert.equal(r.stdout, "", "nothing after 28 is defined");
  await office.close();
});

test("C1 daemon not listening at all: exit 0, no stdout, fast", async () => {
  const dead = 1;                                        // nothing listens on port 1
  const r = await runHook({
    RUN_CLOCK_PORT: String(dead),
    OFFICE_TASK: "t1", OFFICE_AGENT: "a", OFFICE_SESSION: "s",
  });
  assert.equal(r.code, 0);
  assert.equal(r.stdout, "");
  assert.ok(r.ms < 3500, `connection refused returns immediately (${r.ms} ms)`);
});

test("C2 a daemon that accepts and never answers: the hard timer wins, still silent", async () => {
  const sockets = [];
  const server = http.createServer((req, res) => { sockets.push(res); });   // never responds
  await new Promise((r) => server.listen(0, "127.0.0.1", r));
  const r = await runHook({
    RUN_CLOCK_PORT: String(server.address().port),
    OFFICE_TASK: "t1", OFFICE_AGENT: "a", OFFICE_SESSION: "s",
  });
  assert.equal(r.code, 0);
  assert.equal(r.stdout, "");
  assert.ok(r.ms < 5000, `never waits past its own budget (${r.ms} ms)`);
  sockets.forEach((res) => { try { res.destroy(); } catch {} });
  await new Promise((r) => server.close(r));
});

test("C3 not an office-spawned run (no OFFICE_TASK): silent, and it does not guess", async () => {
  const dir = tmpDir("hook-c3");
  const office = await startOffice({ dataDir: dir, stubs: CLEAN_STUBS });
  started(office);
  ageRun(dir, "t1", 26);
  const r = await runHook({ RUN_CLOCK_PORT: String(office.port), RUN_CLOCK_DATA_DIR: dir });
  assert.equal(r.code, 0);
  assert.equal(r.stdout, "");
  assert.deepEqual(readRuns(dir).t1.firedCheckpoints, [], "nobody else's clock was touched");
  assert.ok(r.ms < 1500, `leaves immediately (${r.ms} ms)`);
  await office.close();
});

test("C4 a live run with nothing due: the route answers, the hook stays quiet", async () => {
  const dir = tmpDir("hook-c4");
  const office = await startOffice({ dataDir: dir, stubs: CLEAN_STUBS });
  started(office);
  ageRun(dir, "t1", 9);
  const r = await runHook(hookEnv(office));
  assert.equal(r.stdout, "");
  assert.equal(r.code, 0);
  await office.close();
});

test("a task the plugin never saw (plugin restarted mid-run): silent, never a fabricated clock", async () => {
  const dir = tmpDir("hook-gap");
  const office = await startOffice({ dataDir: dir, stubs: CLEAN_STUBS });
  const r = await runHook(hookEnv(office, { OFFICE_TASK: "ghost" }));
  assert.equal(r.stdout, "");
  assert.equal(r.code, 0);
  await office.close();
});

test("a fat tool_response on stdin does not wedge the hook", async () => {
  const dir = tmpDir("hook-fat");
  const office = await startOffice({ dataDir: dir, stubs: CLEAN_STUBS });
  started(office);
  ageRun(dir, "t1", 15);
  const r = await runHook(hookEnv(office), {
    tool_name: "Bash", tool_response: { stdout: "y".repeat(400000) },   // 400 KB, past a pipe buffer
  });
  assert.equal(r.code, 0);
  assert.match(r.context, /ผ่านไป 15 นาที/);
  assert.ok(r.ms < 5000, `still inside the budget (${r.ms} ms)`);
  await office.close();
});
