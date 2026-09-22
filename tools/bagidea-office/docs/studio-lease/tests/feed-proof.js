// Proof for the renew ⏱ / expire 💀 feed lines (docs/ux-copy-th-en.md rows Feed-Renew,
// Feed-Expire). ctx.feed only broadcasts — nothing about these two lines is written to
// leases.json — so the only honest proof is to hold the office WebSocket open across the
// whole cycle and keep the chat.message frames the plugin actually emitted.
//
//   node tests/feed-proof.js
//
// Uses its own studioId so it can never collide with a real Studio lease, and releases
// whatever it still holds before it exits.
"use strict";

const BASE = "http://127.0.0.1:8787/plugin/studio-lease";
const AGENT = "oribe-souta";
const STUDIO = "bdcf1e98-feedproof";

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const post = (route, body) =>
  fetch(`${BASE}/${route}`, { method: "POST", headers: { "content-type": "application/json" },
    body: JSON.stringify(body) }).then(async (r) => ({ status: r.status, body: await r.json() }));
const get = (route) => fetch(`${BASE}/${route}`, { cache: "no-store" }).then((r) => r.json());

const frames = [];
const startedAt = Date.now();
// /ws carries the whole office chat, so keep only this plugin's own lines for this
// studioId: everything else on that socket is other agents talking and is none of the
// proof's business (and must not be copied into a proof file).
const LEASE_LINE = /^(🔑|🔓|⏱|💀) /u;
// ⚠️ The office replays recent history to every socket that connects, tagged
// `replay: true`. A replayed frame is an OLD run's line — counting it would make a
// second run of this file "prove" twice as many lines as it emitted (that is exactly
// what happened on the first re-run). Only live frames from this run are evidence.
const isLive = (f) => f.replay !== true && !(f.ts && f.ts < startedAt);
const chat = () => frames
  .filter((f) => f.type === "chat.message" && isLive(f)
    && LEASE_LINE.test(String(f.text || "")) && String(f.text).includes(STUDIO))
  .map((f) => f.text);

async function main() {
  const ws = new WebSocket("ws://127.0.0.1:8787/ws");
  ws.addEventListener("message", (m) => {
    try { frames.push(JSON.parse(m.data)); } catch { /* not ours */ }
  });
  await new Promise((res, rej) => {
    ws.addEventListener("open", res, { once: true });
    ws.addEventListener("error", () => rej(new Error("cannot open ws://127.0.0.1:8787/ws")), { once: true });
  });
  console.log("ws open — socket is listening BEFORE the first acquire\n");

  const step = async (label, p) => {
    const r = await p;
    console.log(`$ ${label}\n  → HTTP ${r.status} ${JSON.stringify(r.body).slice(0, 190)}`);
    return r;
  };

  await step(`acquire ttlSec=120`, post("acquire", { agent: AGENT, studioId: STUDIO, ttlSec: 120,
    reason: "renew/expire feed copy proof" }));
  await sleep(150);

  // 180 s → "3 min": Kaede's row verbatim, {min} = ceil(ttlSec/60).
  await step(`renew ttlSec=180`, post("renew", { agent: AGENT, studioId: STUDIO, ttlSec: 180 }));
  await sleep(150);

  // The second renew path: the same agent calling acquire again is re-entrancy, recorded
  // as "renewed", and must post the same sentence. 90 → ceil = 2 min.
  await step(`acquire ttlSec=90 (same agent — re-entrant renew)`,
    post("acquire", { agent: AGENT, studioId: STUDIO, ttlSec: 90 }));
  await sleep(150);

  // Sub-minute renew: the case where "for 1 min" would have been a false statement.
  await step(`renew ttlSec=3`, post("renew", { agent: AGENT, studioId: STUDIO, ttlSec: 3 }));

  console.log(`\n… nobody calls release; waiting out the 3 s TTL`);
  await sleep(3400);
  // The expire line is posted by whoever next reads the registry (the 30 s sweeper, or
  // this call) — a read forces it now instead of up to 30 s later.
  const st = await get(`status?studioId=${STUDIO}`);
  console.log(`$ status → count ${st.count}, leases ${JSON.stringify(st.leases)}`);

  await sleep(250);
  console.log(`\n=== chat.message frames captured on the socket ===`);
  for (const line of chat()) console.log(`  ${line}`);

  const renewed = chat().filter((l) => l.startsWith("⏱"));
  const expiredLines = chat().filter((l) => l.startsWith("💀"));
  const want = [
    `⏱ Oribe Souta renewed the lease for 3 min (Studio ${STUDIO})`,
    `⏱ Oribe Souta renewed the lease for 2 min (Studio ${STUDIO})`,
    `⏱ Oribe Souta renewed the lease for 3s (Studio ${STUDIO})`,
  ];
  const wantExpired = `💀 Oribe Souta lease expired without release (Studio ${STUDIO})`;

  console.log(`\n=== assertions ===`);
  const checks = [
    [`3 renew lines, one per renew path`, renewed.length === 3, `${renewed.length}`],
    ...want.map((w, i) => [`renew line ${i + 1} is exactly the copy`, renewed[i] === w, renewed[i]]),
    [`exactly one expire line (fires once per lease)`, expiredLines.length === 1, `${expiredLines.length}`],
    [`expire line is exactly the copy`, expiredLines[0] === wantExpired, expiredLines[0]],
    [`the lease is really gone`, st.count === 0, `count ${st.count}`],
  ];
  let bad = 0;
  for (const [name, ok, got] of checks) {
    if (!ok) bad++;
    console.log(`  ${ok ? "PASS" : "FAIL"}  ${name}${ok ? "" : `  — got: ${got}`}`);
  }

  // Leave nothing leased even if an assertion failed.
  await post("release", { agent: AGENT, studioId: STUDIO });
  ws.close();
  console.log(`\n${bad ? `${bad} FAILED` : "all assertions passed"}`);
  process.exit(bad ? 1 : 0);
}

main().catch((e) => { console.error("proof run failed:", e); process.exit(2); });
