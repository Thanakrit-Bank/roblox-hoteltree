"use strict";
// 🧑‍💼 Owner Desk — server side (M2)
//
// จอเดียวที่ตอบ 2 คำถามของเจ้าของ: "อะไรต้องใช้มือฉัน" และ "งานค้างอยู่ตรงไหนของท่อ"
// สเปก: projects/Owner Desk _ปลั๊กอิน_/M1_spec_rin.md
//
// Routes (รหัส HTTP จริง):
//   POST /plugin/owner-desk/evidence   รับหลักฐาน played|published|committed|baseline (§3)
//   POST /plugin/owner-desk/act        ปุ่มบนการ์ด — ต้องมี x-bagidea-ui: 1 (§5.6) ไม่มี cmd act
//   GET  /plugin/owner-desk/snapshot   เลน 6 ขั้น + การ์ด (คำนวณสดทุกครั้ง)
// Commands (/cmd ตอบ 200 เสมอ ผลจริงอยู่ที่ body.httpStatus):
//   evidence {…}   snapshot   status
//
// กฎเหล็ก: ไม่เรียก state-sync-board ทุกคำสั่ง · ไม่ fetch/commit/push/publish/restart/
// reload/rebaseline ให้ใคร · ที่เขียนได้มีแค่รายการปิดใน §6

const path = require("path");
// /plugins/reload ล้าง require.cache ของ index.js ไฟล์เดียว — ล้าง lib/* เองก่อน require
const LIBS = ["./lib/config", "./lib/facts", "./lib/git", "./lib/refsig", "./lib/loop", "./lib/steps", "./lib/mirror", "./lib/cards", "./lib/snapshot", "./lib/evidence", "./lib/act", "./lib/receipts"];
for (const f of LIBS) { try { delete require.cache[require.resolve(f)]; } catch { /* ยังไม่เคยโหลด */ } }

const { loadConfig } = require("./lib/config");
const { createGit } = require("./lib/git");
const { createLoop, httpTransport } = require("./lib/loop");
const { createEvidence } = require("./lib/evidence");
const { createSnapshot } = require("./lib/snapshot");
const { createAct } = require("./lib/act");
const { createReceipts } = require("./lib/receipts");

const PLUGIN_ID = "owner-desk";
const TIMER_KEY = "__ownerDeskReceiptTimer";

module.exports = (ctx) => {
  const pluginDir = String(ctx.pluginDir || __dirname);
  const workspace = String(ctx.workspace || path.resolve(pluginDir, "..", "..", "workspace"));
  const dataDir = String(ctx.dataDir || path.join(pluginDir, "data"));
  const log = (msg) => { try { ctx.log(`[${PLUGIN_ID}] ${msg}`); } catch { /* ไม่มี log ก็ได้ */ } };
  const emit = (extra) => { try { ctx.broadcast({ type: "plugin.event", plugin: PLUGIN_ID, ...extra }); } catch { /* ไม่มีพาเนลเปิด */ } };
  const now = typeof ctx.now === "function" ? ctx.now : () => Date.now();
  // ปลั๊กอินรันในโปรเซส daemon → เวลาบูตของ daemon คำนวณจาก uptime ของโปรเซสนี้เอง (§2.4)
  const bootAt = Number.isFinite(ctx.bootAt) ? ctx.bootAt : Math.round(Date.now() - process.uptime() * 1000);

  const cfg = loadConfig({ pluginDir, dataDir, workspace, appRoot: ctx.appRoot });
  if (cfg.configError) log(`data/config.json อ่านไม่ได้ (${cfg.configError}) — ใช้ค่าเริ่มต้น`);
  const T = cfg.timings;
  const port = Number(process.env.BAGIDEA_PORT || process.env.PORT || (ctx.reg && ctx.reg.port) || 8787);
  const loop = createLoop({ transport: ctx.transport || httpTransport(port), timeoutMs: T.SOURCE_TIMEOUT_MS });
  const git = createGit({ execFile: ctx.execFile, timeoutMs: T.GIT_TIMEOUT_MS });

  const history = async (place) => {
    const r = await loop.source("studio-save-guard", "history", `limit=${T.HISTORY_LIMIT} place=${place}`);
    if (!r.ok) return { ok: false, reason: r.reason };
    if (!Array.isArray(r.json.runs)) return { ok: false, reason: "bad-shape" };
    return { ok: true, runs: r.json.runs };
  };

  // ส่งต่อ published ให้ ship-board รีเซ็ตตัวนับเดิม — ห้ามส่ง at= (ship-board ประทับเอง)
  const forward = async (row) => {
    const r = await loop.cmd("ship-board", "published", `place=${row.place} by=${row.by} note=owner-desk ${row.evId}`);
    const ok = !!(r.json && r.json.ok !== false && r.status >= 200 && r.status < 300);
    return { ok, msg: ok ? null : (r.json && (r.json.msg || r.json.error)) || r.reason || "forward-failed" };
  };

  const evidence = createEvidence({ cfg, dataDir, workspace, now, rand: ctx.rand, history, git, forward, broadcast: (e) => { try { ctx.broadcast(e); } catch {} emit({ change: "evidence", evId: e.evId }); }, log });
  const snap = createSnapshot({ cfg, loop, git, evidence, workspace, now, bootAt });
  const act = createAct({ snapshot: snap.snapshot, loop });
  const receipts = createReceipts({ cfg, history, log });

  // รอบเก็บตกใบรับเซฟ — ตัวจับเวลาตัวเดียวแม้ reload ซ้ำ (unref ไม่ค้ำ event loop)
  if (globalThis[TIMER_KEY]) { try { clearInterval(globalThis[TIMER_KEY]); } catch {} }
  let timer = null;
  if (ctx.noTimers !== true) {
    timer = setInterval(() => { receipts.sweep().catch((e) => log(`sweep ล้ม: ${e && e.message}`)); }, T.RECEIPT_SWEEP_MS);
    if (timer && typeof timer.unref === "function") timer.unref();
    globalThis[TIMER_KEY] = timer;
    setTimeout(() => { receipts.sweep().catch(() => {}); }, 5000).unref();
  }

  const send = (res, status, body) => {
    res.writeHead(status, { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" });
    res.end(JSON.stringify(body));
  };

  function evidenceBody(args, payload) {
    if (args && typeof args === "object" && !Array.isArray(args)) return args;
    if (typeof args === "string" && args.trim().startsWith("{")) { try { return JSON.parse(args); } catch { return null; } }
    const out = {};
    if (payload && typeof payload === "object") for (const k of Object.keys(payload)) if (k !== "cmd" && k !== "args") out[k] = payload[k];
    return out;
  }

  function statusLine(s) {
    const pick = (t) => s.cards.filter((c) => c.type === t).length;
    return { ok: true, checkedAt: s.checkedAt, cards: { A: pick("A"), B: pick("B"), C: pick("C"), D: pick("D"), unavailable: pick("unavailable") }, noPending: s.noPending,
      lanes: s.lanes.map((l) => ({ id: l.id, steps: l.steps.map((x) => `${x.step}:${x.state}`).join(" ") })) };
  }

  return {
    stop() { try { clearInterval(timer); } catch {} if (globalThis[TIMER_KEY] === timer) globalThis[TIMER_KEY] = null; },

    onCommand(cmd, args, reply, payload) {
      const name = String(cmd || "").trim().toLowerCase();
      const fail = (e) => { log(`cmd ${name} ล้ม: ${e && e.stack}`); reply({ ok: false, httpStatus: 500, msg: String((e && e.message) || e) }); };
      try {
        if (name === "evidence") {
          const body = evidenceBody(args, payload);
          if (!body) return reply({ ok: false, httpStatus: 400, code: "bad-json" });
          return evidence.handle(JSON.stringify(body)).then((r) => reply({ ...r.body, httpStatus: r.status }), fail);
        }
        if (name === "snapshot") return snap.snapshot().then((s) => { delete s._ledger; reply({ ...s, httpStatus: 200 }); }, fail);
        if (name === "status") return snap.snapshot().then((s) => reply(statusLine(s)), fail);
        return reply({ ok: false, httpStatus: 400, msg: `unknown command: ${cmd} (evidence | snapshot | status) — ปุ่มอนุมัติไม่มีทาง /cmd` });
      } catch (e) { return fail(e); }
    },

    onEvent(type, evt) {
      const t = String(type || (evt && evt.type) || "");
      if (t !== "studio-save-guard.saved") return;
      receipts.sweep().then((r) => { if (r.written.length) emit({ change: "save-receipt", ids: r.written }); }).catch((e) => log(`sweep ล้ม: ${e && e.message}`));
    },

    routes: {
      evidence(req, res, h) {
        if (req.method !== "POST") return send(res, 405, { ok: false, code: "method" });
        h.readBody(req, (body) => {
          evidence.handle(body).then((r) => send(res, r.status, r.body), (e) => send(res, 500, { ok: false, msg: String((e && e.message) || e) }));
        });
      },
      act(req, res, h) {
        if (req.method !== "POST") return send(res, 405, { ok: false, code: "method" });
        h.readBody(req, (body) => {
          act.handle(body, req.headers || {}).then((r) => { send(res, r.status, r.body); if (r.status === 200) emit({ change: "act" }); }, (e) => send(res, 500, { ok: false, msg: String((e && e.message) || e) }));
        });
      },
      snapshot(req, res) {
        snap.snapshot().then((s) => { delete s._ledger; send(res, 200, s); }, (e) => send(res, 500, { ok: false, msg: String((e && e.message) || e) }));
      },
    },

    // เทสเข้าถึงชิ้นส่วนภายในได้โดยไม่ต้องมี daemon
    _internals: { cfg, loop, git, evidence, snap, act, receipts, bootAt },
  };
};
