// test-plan.md §A (time source) + §E (commands) — spec.md §0, §4.
"use strict";

const test = require("node:test");
const assert = require("node:assert");
const path = require("path");

const { loadPlugin, startOffice, tmpDir, ageRun, readRuns } = require("./helpers");
const { createStore } = require(path.join(__dirname, "..", "plugin", "lib", "store"));

const evt = (task, extra) => Object.assign({ task, agent: "oribe-souta", session: "s1", title: "t" }, extra);

test("A1 task.started writes runs.json with startedAt and an empty firedCheckpoints", () => {
  const dir = tmpDir("a1");
  const { mod } = loadPlugin(dir);
  const before = Date.now();
  mod.onEvent("task.started", evt("t1"));
  const e = readRuns(dir).t1;
  assert.ok(e, "entry created");
  assert.equal(e.agent, "oribe-souta");
  assert.equal(e.session, "s1");
  assert.deepEqual(e.firedCheckpoints, []);
  assert.ok(e.startedAt >= before && e.startedAt <= Date.now());
});

test("A2 task.completed deletes the entry", () => {
  const dir = tmpDir("a2");
  const { mod } = loadPlugin(dir);
  mod.onEvent("task.started", evt("t1"));
  mod.onEvent("task.completed", evt("t1"));
  assert.equal(readRuns(dir).t1, undefined);
});

test("A3 task.failed deletes the entry too", () => {
  const dir = tmpDir("a3");
  const { mod } = loadPlugin(dir);
  mod.onEvent("task.started", evt("t1"));
  mod.onEvent("task.failed", evt("t1"));
  assert.equal(readRuns(dir).t1, undefined);
});

test("A4 remaining for a task that never started says running:false, no startedAt", async () => {
  const office = await startOffice({ dataDir: tmpDir("a4") });
  const r = await fetch(`http://127.0.0.1:${office.port}/plugin/run-clock/remaining?task=never`);
  const b = await r.json();
  assert.equal(b.ok, true);
  assert.equal(b.running, false);
  assert.equal(b.startedAt, undefined, "never fabricates a startedAt");
  await office.close();
});

test("A5 a re-run of the same task id starts clean (firedCheckpoints reset)", () => {
  const dir = tmpDir("a5");
  const { mod } = loadPlugin(dir);
  mod.onEvent("task.started", evt("t1"));
  const store = createStore({ dir, now: Date.now });
  store.claim("t1", ["15"], {});
  assert.deepEqual(readRuns(dir).t1.firedCheckpoints, ["15"]);
  mod.onEvent("task.completed", evt("t1"));
  mod.onEvent("task.started", evt("t1"));
  assert.deepEqual(readRuns(dir).t1.firedCheckpoints, [], "fresh life, fresh checkpoints");
});

test("C4 a live run below every threshold answers running:true with no due checkpoint", async () => {
  const dir = tmpDir("c4");
  const office = await startOffice({ dataDir: dir });
  office.mod.onEvent("task.started", evt("t1"));
  ageRun(dir, "t1", 9);
  const b = await (await fetch(`http://127.0.0.1:${office.port}/plugin/run-clock/remaining?task=t1`)).json();
  assert.equal(b.running, true);
  assert.equal(b.elapsedMin, 9);
  assert.equal(b.capMin, 30);
  assert.equal(b.remainingMin, 21);
  assert.deepEqual(b.due, []);
  await office.close();
});

test("E1 status returns both live runs with elapsed/remaining", async () => {
  const dir = tmpDir("e1");
  const office = await startOffice({ dataDir: dir });
  office.mod.onEvent("task.started", evt("t1"));
  office.mod.onEvent("task.started", evt("t2", { agent: "rin" }));
  ageRun(dir, "t1", 20);
  ageRun(dir, "t2", 3);
  const b = await (await fetch(`http://127.0.0.1:${office.port}/plugin/run-clock/cmd`, {
    method: "POST", headers: { "content-type": "application/json" },
    body: JSON.stringify({ cmd: "status" }),
  })).json();
  assert.equal(b.count, 2);
  assert.equal(b.runs[0].task, "t1", "oldest first");
  assert.equal(b.runs[0].elapsedMin, 20);
  assert.equal(b.runs[0].remainingMin, 10);
  assert.equal(b.runs[1].elapsedMin, 3);
  await office.close();
});

test("E2 history survives the task's completion", async () => {
  const dir = tmpDir("e2");
  const office = await startOffice({ dataDir: dir });
  office.mod.onEvent("task.started", evt("t1"));
  office.mod.onEvent("task.started", evt("t2"));
  ageRun(dir, "t1", 23);
  ageRun(dir, "t2", 16);

  const fire = async (task) => (await (await fetch(`http://127.0.0.1:${office.port}/plugin/run-clock/fired`, {
    method: "POST", headers: { "content-type": "application/json" },
    body: JSON.stringify({ task, checkpoints: task === "t1" ? ["15", "22"] : ["15"] }),
  })).json());
  await fire("t1");
  await fire("t2");

  office.mod.onEvent("task.completed", evt("t1"));
  assert.equal(readRuns(dir).t1, undefined, "runs.json forgot t1");

  const h = await (await fetch(`http://127.0.0.1:${office.port}/plugin/run-clock/cmd`, {
    method: "POST", headers: { "content-type": "application/json" },
    body: JSON.stringify({ cmd: "history" }),
  })).json();
  const t1 = h.entries.filter((e) => e.task === "t1").map((e) => e.checkpoint).sort();
  assert.deepEqual(t1, ["15", "22"], "history still knows what t1 was told");
  assert.equal(h.entries[0].task, "t2", "newest first");
  await office.close();
});

test("E3 panel.html loads standalone and computes no clock of its own", () => {
  const fs = require("fs");
  const html = fs.readFileSync(path.join(__dirname, "..", "plugin", "panel.html"), "utf8");
  assert.ok(html.includes("/plugin/run-clock/cmd"), "asks the plugin");
  assert.ok(/ไม่มีรอบไหนกำลังวิ่ง/.test(html), "has an explicit empty state (no rows, no error)");
  assert.ok(!/startedAt\s*\+/.test(html), "never extrapolates a clock locally");
});
