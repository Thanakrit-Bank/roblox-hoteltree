// The image half of a round: drive the 📸 StudioShot plugin through its own public
// command endpoint, exactly as an agent would. We never reimplement the capture.
//
//   POST /plugin/studioshot/cmd {cmd:"studioshot", args:"target=<path> preset=hero"}
//     -> { ok:true, job:{ id, status, total, done, outputs, ... } }   (returns IMMEDIATELY)
//   GET  /plugin/studioshot/state -> { job }                          (poll until it settles)
//
// StudioShot's command is asynchronous: it queues one agent turn and answers with a job,
// so the PNG only exists a while later, under workspace/gallery/<place>/<model>/NNN.png.
// waitForJob() polls its state route until the job leaves running/shooting.
"use strict";

const BASE = "http://127.0.0.1:8787/plugin/studioshot";
const ACTIVE = new Set(["running", "shooting"]);

async function post(url, body, ms = 20000) {
  const res = await fetch(url, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify(body),
    signal: AbortSignal.timeout(ms),
  });
  return res.json();
}

// Queue the shot. Returns {ok, job} or {ok:false, msg} -- StudioShot answers
// "busy: job <id> ..." when another shoot is already running; that is not fatal
// here, the round just records the image as skipped and keeps its part diff.
async function shoot(target) {
  try {
    const r = await post(`${BASE}/cmd`, { cmd: "studioshot", args: `target=${target} preset=hero` });
    if (!r || r.ok !== true) return { ok: false, msg: (r && r.msg) || "studioshot refused the job" };
    return { ok: true, job: r.job };
  } catch (e) {
    return { ok: false, msg: `studioshot unreachable: ${String((e && e.message) || e)}` };
  }
}

// Poll until this job settles or we give up. Giving up is not an error: the round
// keeps the job id, and `status` / `history` show the image as still pending.
async function waitForJob(jobId, { timeoutMs = 5 * 60 * 1000, everyMs = 4000 } = {}) {
  const until = Date.now() + timeoutMs;
  let last = null;
  while (Date.now() < until) {
    try {
      const res = await fetch(`${BASE}/state`, { signal: AbortSignal.timeout(10000) });
      const s = await res.json();
      const job = s && s.job;
      if (job && job.id === jobId) {
        last = job;
        if (!ACTIVE.has(job.status)) return { ok: job.status === "done", job };
      } else if (last) {
        // A different job replaced ours in StudioShot's single job slot.
        return { ok: false, job: last, msg: "another studioshot job replaced this one" };
      }
    } catch { /* daemon busy; try again on the next tick */ }
    await new Promise((r) => setTimeout(r, everyMs));
  }
  return { ok: false, job: last, msg: `studioshot job ${jobId} still running after ${Math.round(timeoutMs / 1000)}s` };
}

// The first PNG a finished job actually produced (hero = one frame).
function firstFrame(job) {
  if (!job || !Array.isArray(job.outputs) || !job.outputs.length) return null;
  const done = Array.isArray(job.done) && job.done.length ? Math.min(...job.done) : 1;
  return job.outputs[done - 1] || null;
}

module.exports = { BASE, shoot, waitForJob, firstFrame, ACTIVE };
