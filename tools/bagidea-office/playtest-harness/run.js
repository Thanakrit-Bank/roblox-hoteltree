#!/usr/bin/env node
/**
 * HotelSuite Playtest Harness — runner (M1)
 *
 *   node run.js                      รันเต็มรอบ (lease -> Play -> inject -> รายงาน -> Edit -> release)
 *   node run.js --low 60 --high 180  ย่อ/ขยายหน้าต่างสังเกตการณ์ของแต่ละเฟส
 *
 * ลำดับงาน: acquire Studio Lease (reason=<cardId>, 409 = รอแล้วลองใหม่ ไม่แย่ง) -> Play ->
 * inject harness/PlaytestHarness.lua (Server) + harness/ClientRecorder.lua (Client) ->
 * รอผล -> เขียน reports/<timestamp>.md -> หยุด Play กลับ Edit -> release lease -> exit 0/1
 * ไม่ Save ไม่ Publish ไม่ commit
 */
const fs = require("fs");
const path = require("path");
const { McpClient } = require("./lib/mcp");

const ROOT = __dirname;
const DAEMON = process.env.BAGIDEA_DAEMON || "http://127.0.0.1:8787";
const PLACE_ID = "136109169657302";

// ---------- args ----------
function parseArgs(argv) {
  const o = {
    low: 100, high: 240, card: "wmu9xhzs6p", agent: "oribe-souta",
    lease: true, leaseRetries: 20, leaseWaitSec: 30, stop: true, label: "", attach: false,
  };
  for (let i = 2; i < argv.length; i++) {
    const a = argv[i];
    const next = () => argv[++i];
    if (a === "--low") o.low = Number(next());
    else if (a === "--high") o.high = Number(next());
    else if (a === "--attach") o.attach = true;
    else if (a === "--card") o.card = next();
    else if (a === "--agent") o.agent = next();
    else if (a === "--label") o.label = next();
    else if (a === "--no-lease") o.lease = false;
    else if (a === "--keep-play") o.stop = false;
    else if (a === "--help" || a === "-h") { console.log(fs.readFileSync(path.join(ROOT, "README.md"), "utf8")); process.exit(0); }
    else throw new Error(`unknown argument: ${a}`);
  }
  return o;
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const stamp = () => {
  const d = new Date();
  const p = (n, w = 2) => String(n).padStart(w, "0");
  return `${d.getFullYear()}${p(d.getMonth() + 1)}${p(d.getDate())}-${p(d.getHours())}${p(d.getMinutes())}${p(d.getSeconds())}`;
};
function log(msg) {
  const t = new Date().toTimeString().slice(0, 8);
  console.log(`[${t}] ${msg}`);
}

// ---------- studio lease ----------
async function leaseCmd(cmd, args) {
  const res = await fetch(`${DAEMON}/plugin/studio-lease/cmd`, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ cmd, args }),
  });
  const text = await res.text();
  let body;
  try { body = JSON.parse(text); } catch { body = { ok: false, msg: text.slice(0, 300) }; }
  return body;
}

async function acquireLease(opts, studioId) {
  // studio-lease v0.1.5: turn=<OFFICE_TASK> marks WHICH RUN owns the lease. Without it the lease
  // is "unscoped" and a task.completed from ANY other session of the same agent id releases it
  // mid-Play — exactly how l_13dc1b817cc5 died 103 s into a round on 2026-09-20.
  const turn = process.env.OFFICE_TASK || "";
  const args = `agent=${opts.agent} studioId=${studioId} ttlSec=1800 reason=${opts.card}` +
    (turn ? ` turn=${turn}` : "");
  for (let attempt = 1; attempt <= opts.leaseRetries; attempt++) {
    const body = await leaseCmd("acquire", args);
    if (body && body.ok && body.leaseId) {
      log(`lease acquired: ${body.leaseId} (reason=${opts.card}${turn ? `, turn=${turn}` : ", UNSCOPED"})`);
      return body.leaseId;
    }
    const who = (body && (body.holder || body.msg)) || "unknown";
    const wait = (body && body.remainingSec ? Math.min(body.remainingSec + 2, 120) : opts.leaseWaitSec);
    log(`lease busy (${JSON.stringify(who).slice(0, 120)}) — retry ${attempt}/${opts.leaseRetries} in ${wait}s`);
    await sleep(wait * 1000);
  }
  throw new Error("could not acquire the Studio lease (still held by someone else)");
}

// ---------- luau helpers ----------
function luaLongString(src) {
  if (src.includes("]=====]")) throw new Error("harness source contains ]=====] — cannot wrap it");
  return `[=====[\n${src}\n]=====]`;
}

function jsonFromText(text) {
  const a = text.indexOf("{");
  const b = text.lastIndexOf("}");
  if (a < 0 || b <= a) return null;
  try { return JSON.parse(text.slice(a, b + 1)); } catch { return null; }
}

// ---------- report ----------
function cell(v) {
  return String(v == null ? "" : v).replace(/\|/g, "\\|").replace(/\r?\n/g, " ");
}

function writeReport(reportPath, ctx) {
  const r = ctx.result || {};
  const checks = r.checks || [];
  const passed = checks.filter((c) => c.pass).length;
  const lines = [];
  lines.push(`# HotelSuite Playtest Harness — ${ctx.startedIso}`);
  lines.push("");
  lines.push(`- place: **${PLACE_ID}** (universe 10469471668) · studio \`${ctx.studioName || "?"}\``);
  lines.push(`- harness: \`harness/PlaytestHarness.lua\` ${r.version || "?"} · runner: \`run.js\``);
  lines.push(`- lease: \`${ctx.leaseId || "(none)"}\` reason=\`${ctx.opts.card}\` agent=\`${ctx.opts.agent}\``);
  lines.push(`- windows: low ${ctx.opts.low}s · high ${ctx.opts.high}s · wall clock ${ctx.elapsedSec}s`);
  lines.push(`- status: **${r.status || ctx.fatal || "unknown"}**${r.error ? ` — \`${r.error}\`` : ""}`);
  if (r.env) {
    lines.push(`- env: plot \`${r.env.plot}\` treeLevel ${r.env.treeLevel} · player \`${r.env.player}\``);
  }
  lines.push("");
  lines.push(`## Checks — ${passed}/${checks.length} passed`);
  lines.push("");
  lines.push("| # | check | expected | actual | result |");
  lines.push("|---|-------|----------|--------|--------|");
  for (const c of checks) {
    lines.push(`| ${cell(c.id)} | ${cell(c.key)} | ${cell(c.expected)} | ${cell(c.actual)} | ${c.pass ? "✅ PASS" : "❌ FAIL"} |`);
  }
  lines.push("");
  const withNotes = checks.filter((c) => c.notes);
  if (withNotes.length) {
    lines.push("### Notes");
    for (const c of withNotes) lines.push(`- **${c.id}** ${c.notes}`);
    lines.push("");
  }
  const phases = r.phases || {};
  if (Object.keys(phases).length) {
    lines.push("### Phases");
    lines.push("");
    lines.push("| phase | window | rep | rooms | budget | max active | spawned |");
    lines.push("|-------|--------|-----|-------|--------|------------|---------|");
    for (const [name, p] of Object.entries(phases)) {
      const spawned = Object.entries(p.counts || {}).map(([k, v]) => `${k}×${v}`).join(", ") || "—";
      lines.push(`| ${name} | ${p.window}s | ${p.rep} | ${p.rooms} | ${p.budget} | ${p.maxActive} | ${cell(spawned)} |`);
    }
    lines.push("");
  }
  if ((r.payments || []).length) {
    lines.push("### Guest payments seen (client GuestPaid)");
    lines.push("");
    lines.push("| at | phase | guest | grade | amount |");
    lines.push("|----|-------|-------|-------|--------|");
    for (const p of r.payments) lines.push(`| ${p.at}s | ${p.phase} | ${cell(p.name)} | ${p.grade} | ${p.amount} |`);
    lines.push("");
  }
  if ((r.errors || []).length) {
    lines.push("### Console errors");
    for (const e of r.errors) lines.push(`- \`${e.phase}\` +${e.at}s — ${cell(e.text)}`);
    lines.push("");
  }
  if ((r.warnings || []).length) {
    lines.push(`### Console warnings (${r.warnings.length}, not a failure)`);
    for (const w of r.warnings.slice(0, 40)) lines.push(`- \`${w.phase}\` +${w.at}s — ${cell(w.text)}`);
    lines.push("");
  }
  if ((r.log || []).length) {
    lines.push("<details><summary>harness log</summary>");
    lines.push("");
    lines.push("```");
    for (const l of r.log) lines.push(l);
    lines.push("```");
    lines.push("");
    lines.push("</details>");
    lines.push("");
  }
  if (ctx.runnerLog && ctx.runnerLog.length) {
    lines.push("<details><summary>runner log</summary>");
    lines.push("");
    lines.push("```");
    lines.push(...ctx.runnerLog);
    lines.push("```");
    lines.push("");
    lines.push("</details>");
    lines.push("");
  }
  fs.mkdirSync(path.dirname(reportPath), { recursive: true });
  fs.writeFileSync(reportPath, lines.join("\n"), "utf8");
}

// ---------- main ----------
async function main() {
  const opts = parseArgs(process.argv);
  const startedAt = Date.now();
  const startedIso = new Date().toISOString().replace("T", " ").slice(0, 19);
  const runnerLog = [];
  const origLog = log;
  const say = (m) => { runnerLog.push(m); origLog(m); };

  const serverSrc = fs.readFileSync(path.join(ROOT, "harness", "PlaytestHarness.lua"), "utf8");
  const clientSrc = fs.readFileSync(path.join(ROOT, "harness", "ClientRecorder.lua"), "utf8");

  const ctx = { opts, startedIso, runnerLog, leaseId: null, result: null, fatal: null, studioName: null };
  const reportPath = path.join(ROOT, "reports", `${stamp()}${opts.label ? "-" + opts.label : ""}.md`);

  const mcp = await new McpClient().start();
  let leaseId = null;
  let renewTimer = null;
  let playing = false;

  const exec = (code, dm, timeoutMs) =>
    mcp.call("execute_luau", { code, datamodel_type: dm, studio_id: ctx.studioId }, timeoutMs || 120000);

  try {
    const studio = await mcp.findStudio(PLACE_ID);
    ctx.studioId = studio.id;
    ctx.studioName = studio.name;
    say(`studio: ${studio.name} (${studio.id})`);

    if (opts.lease) {
      leaseId = await acquireLease(opts, studio.id);
      ctx.leaseId = leaseId;
      renewTimer = setInterval(() => {
        leaseCmd("renew", `leaseId=${leaseId} ttlSec=1800`).catch(() => {});
      }, 120000);
    } else {
      say("lease skipped (--no-lease)");
    }

    // ----- Play -----
    let st = await mcp.call("get_studio_state", { studio_id: studio.id }, 30000);
    if (opts.attach) {
      // --attach: เกาะ Play session ที่รันอยู่แล้ว (เช่นตัวรันเดิมถูกฆ่าไปกลางทาง แต่ Script ในเกมยังเดินอยู่)
      // ไม่กด Play ใหม่ ไม่ inject harness ทับ — แค่รอผล เก็บ console แล้วปิดให้เรียบร้อย
      if (!/Server/.test(st)) throw new Error("--attach ต้องมี Play session อยู่แล้ว แต่ไม่เจอ Server datamodel");
      playing = true;
      say("attached to the running play session (no Play, no re-inject)");
    } else {
    if (!/Current Studio Mode:\s*Edit/i.test(st)) {
      say("studio was not in Edit mode — stopping the running play session first");
      await mcp.call("start_stop_play", { is_start: false, studio_id: studio.id }, 60000);
      await sleep(4000);
    }
    say("starting Play…");
    await mcp.call("start_stop_play", { is_start: true, studio_id: studio.id }, 120000);
    playing = true;
    const playDeadline = Date.now() + 180000;
    while (Date.now() < playDeadline) {
      st = await mcp.call("get_studio_state", { studio_id: studio.id }, 30000);
      if (/Server/.test(st)) break;
      await sleep(2000);
    }
    if (!/Server/.test(st)) throw new Error("Play started but the Server datamodel never appeared");
    say("play session up — waiting for the game to boot");
    await sleep(8000);

    // ----- inject server harness -----
    const injectServer = `
local src = ${luaLongString(serverSrc)}
local SSS = game:GetService("ServerScriptService")
for _, n in ipairs({"PlaytestHarness_TEMP", "PlaytestHarnessResult"}) do
	local old = SSS:FindFirstChild(n)
	if old then old:Destroy() end
end
local s = Instance.new("Script")
s.Name = "PlaytestHarness_TEMP"
s:SetAttribute("LowWindow", ${opts.low})
s:SetAttribute("HighWindow", ${opts.high})
s.Source = src
s.Parent = SSS
return "injected"`;
    await exec(injectServer, "Server", 120000);
    say("server harness injected");
    }   // end !attach

    // ----- poll, inject the client recorder as soon as the link is up -----
    const readResult = `
local v = game:GetService("ServerScriptService"):FindFirstChild("PlaytestHarnessResult")
return v and v.Value or ""`;
    const injectClient = `
local src = ${luaLongString(clientSrc)}
local plr = game:GetService("Players").LocalPlayer
local pg = plr:WaitForChild("PlayerGui")
local old = pg:FindFirstChild("PlaytestHarnessRecorder")
if old then old:Destroy() end
local ls = Instance.new("LocalScript")
ls.Name = "PlaytestHarnessRecorder"
ls.Source = src
ls.Parent = pg
return "client-injected"`;

    let clientInjected = false;
    let result = null;
    const runDeadline = Date.now() + (opts.low + opts.high + 420) * 1000;
    let lastStatus = "";
    while (Date.now() < runDeadline) {
      const text = await exec(readResult, "Server", 60000);
      const parsed = jsonFromText(text);
      if (parsed) {
        result = parsed;
        if (opts.attach && parsed.env && parsed.env.highWindow) {
          // รายงานต้องบอกหน้าต่างจริงของรอบที่กำลังเกาะอยู่ ไม่ใช่ค่า default ของ flag
          opts.low = parsed.env.lowWindow;
          opts.high = parsed.env.highWindow;
        }
        if (parsed.status !== lastStatus) {
          lastStatus = parsed.status;
          say(`harness status: ${parsed.status}`);
        }
        if (!clientInjected && parsed.status === "awaiting-client") {
          await exec(injectClient, "Client", 60000);
          clientInjected = true;
          say("client recorder injected");
        }
        if (parsed.status === "done" || parsed.status === "error") break;
      }
      await sleep(5000);
    }
    ctx.result = result;
    if (!result) throw new Error("harness never published a result");
    if (result.status !== "done") ctx.fatal = `harness status ${result.status}`;

    // ----- console evidence + cleanup -----
    try {
      const console_ = await mcp.call("get_console_output", { studio_id: studio.id }, 60000);
      fs.mkdirSync(path.join(ROOT, "reports"), { recursive: true });
      fs.writeFileSync(reportPath.replace(/\.md$/, ".console.txt"), console_, "utf8");
      say(`console output saved (${console_.length} chars)`);
    } catch (e) {
      say(`could not read console output: ${e.message}`);
    }
    await exec(`
local SSS = game:GetService("ServerScriptService")
for _, n in ipairs({"PlaytestHarness_TEMP", "PlaytestHarnessResult"}) do
	local x = SSS:FindFirstChild(n)
	if x then x:Destroy() end
end
return "cleaned"`, "Server", 60000).catch(() => {});
  } catch (e) {
    ctx.fatal = e.message;
    say(`FATAL: ${e.message}`);
  } finally {
    if (renewTimer) clearInterval(renewTimer);
    if (playing && opts.stop) {
      try {
        await mcp.call("start_stop_play", { is_start: false, studio_id: ctx.studioId }, 120000);
        await sleep(3000);
        const st = await mcp.call("get_studio_state", { studio_id: ctx.studioId }, 30000);
        say(`stopped play — studio state: ${st.replace(/\s+/g, " ").slice(0, 120)}`);
      } catch (e) {
        say(`could not stop play: ${e.message}`);
      }
    }
    if (leaseId) {
      const rel = await leaseCmd("release", `leaseId=${leaseId}`).catch((e) => ({ ok: false, msg: e.message }));
      say(`lease released: ${rel && rel.ok ? "ok" : JSON.stringify(rel).slice(0, 160)}`);
    }
    mcp.close();
  }

  ctx.elapsedSec = Math.round((Date.now() - startedAt) / 1000);
  writeReport(reportPath, ctx);
  console.log(`\nreport: ${reportPath}`);

  const checks = (ctx.result && ctx.result.checks) || [];
  const failed = checks.filter((c) => !c.pass);
  if (ctx.fatal || !checks.length || failed.length) {
    console.log(`FAIL — ${failed.length}/${checks.length} checks failed${ctx.fatal ? ` (${ctx.fatal})` : ""}`);
    process.exitCode = 1;
  } else {
    console.log(`PASS — ${checks.length}/${checks.length} checks passed`);
    process.exitCode = 0;
  }
  await sleep(300);   // ให้ handle ของ child process ปิดให้เรียบร้อยก่อนออก
  process.exit(process.exitCode);
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
