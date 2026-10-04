"use strict";
// 📒 Decision Ledger — server side (M1)
//
// สมุดเล่มเดียวที่ตอบคำถามเดียว: "CEO ตัดสินเรื่องนี้ไปแล้วหรือยัง และพิสูจน์ได้ไหม"
// เหตุผลว่าทำไมต้องมี อยู่ใน docs/spec.md §1 — ออฟฟิศเสนอเรื่องที่ปิดไปแล้วซ้ำ
// (VIP option A, Cash count, StartingCash) เพราะบันทึกกระจัดกระจาย
//
// Commands (POST /plugin/decision-ledger/cmd {cmd, args}):
//   list [status=…] [project=…]                       pending-ceo → approved → closed
//   add project=… title=… proposedBy=… evidence=… [notes=…]
//                                                     evidence บังคับ (สเปก §2) —
//                                                     ไม่มี → 400 ไม่ insert
//   decide id=… status=approved|closed-no-repropose by=… [evidence=…]
//   close id=… by=… note=…                            ต่อ note ด้วย " · " ไม่ทับของเดิม
//   status                                            นับต่อสถานะ + รายการบนโต๊ะ CEO
//   open type=… ref=…                                 เปิดหลักฐาน (สำรองของ route open)
//
// Routes:
//   GET  /plugin/decision-ledger/open?type=&ref=      สเปก §5 — เปิด/คลี่ ref เป็นลิงก์
//   POST /plugin/decision-ledger/add                  add ที่คืนรหัส HTTP จริง
//                                                     (409 = title ซ้ำของที่ปิดถาวร,
//                                                      400 = อินพุตไม่ครบ/ไม่มี evidence)
//                                                     (/cmd ของ host ตอบ 200 ตายตัว
//                                                      — ดู README §Deviations)
//
// กฎเหล็ก: ไม่ลบ record · ไม่มีคำสั่งย้อนกลับเป็น pending-ceo · ไฟล์เดียวที่เขียน
// คือ data/ledger.json ของตัวเอง (atomic temp+rename)

const fs = require("fs");
const path = require("path");
const { execFile } = require("child_process");
// POST /plugins/reload ของ daemon ล้าง require.cache ของ index.js ไฟล์เดียว —
// lib/*.js จะค้างเป็นโค้ดเก่าจนกว่าจะรีสตาร์ท daemon ถ้าเราไม่ล้างเอง
// (skill deploy-office-plugin-update ข้อ 5) ต้องล้าง "ก่อน" require ข้างล่าง
for (const f of ["./lib/ledger", "./lib/refs"]) {
  try { delete require.cache[require.resolve(f)]; } catch { /* ยังไม่เคยโหลดก็ไม่ต้องล้าง */ }
}

const L = require("./lib/ledger");
const R = require("./lib/refs");

const PLUGIN_ID = "decision-ledger";

module.exports = (ctx) => {
  const pluginDir = String(ctx.pluginDir || __dirname);
  const workspace = String(ctx.workspace || "");
  const log = (msg) => { try { ctx.log(`[${PLUGIN_ID}] ${msg}`); } catch { /* ไม่มี log ก็ไม่เป็นไร */ } };
  const emit = (extra) => { try { ctx.broadcast({ type: "plugin.event", plugin: PLUGIN_ID, ...extra }); } catch { /* ไม่มีพาเนลเปิดอยู่ */ } };
  const feed = (line) => { try { ctx.feed(line, "main"); } catch { /* feed เงียบ สมุดยังถูก */ } };

  const store = L.createStore({
    dataDir: ctx.dataDir,
    // seed อยู่ในโฟลเดอร์ปลั๊กอิน (ต้องติดไปกับปลั๊กอินตอน deploy) — ถ้าไม่เจอ
    // ค่อยลองสมุดต้นฉบับใน projects/ เผื่อรันจาก repo ของโปรเจกต์ตรงๆ
    seedFiles: [
      path.join(pluginDir, "seed", "seed.json"),
      path.join(pluginDir, "data", "seed.json"),
      path.join(workspace, "projects", "Decision Ledger Panel", "data", "seed.json"),
    ],
    log,
  });

  // boot: แตะสมุดหนึ่งครั้งให้ seed ลงจริง แล้วบอก feed ว่ามีของค้างบนโต๊ะ CEO เท่าไร
  try {
    const st = store.status();
    log(`ledger ${st.total} รายการ — pending ${st.counts["pending-ceo"]} / approved ${st.counts.approved} / closed ${st.counts["closed-no-repropose"]}`);
    if (st.counts["pending-ceo"] > 0) feed(`[Decision] ${st.counts["pending-ceo"]} เรื่องยังรอ CEO ตัดสิน · ปิดถาวรแล้ว ${st.counts["closed-no-repropose"]} เรื่อง (ห้ามเสนอซ้ำ)`);
  } catch (e) { log(`boot อ่านสมุดไม่ได้: ${e && e.message}`); }

  // --- OS opener: ใช้เฉพาะตอนคนกดลิงก์บนพาเนลเท่านั้น --------------------
  function osOpen(full) {
    try {
      if (process.platform === "win32") execFile("cmd", ["/c", "start", "", full], { windowsHide: true }, () => {});
      else if (process.platform === "darwin") execFile("open", [full], () => {});
      else execFile("xdg-open", [full], () => {});
      return true;
    } catch (e) { log(`เปิดไฟล์ไม่ได้: ${e && e.message}`); return false; }
  }

  function openRef(a, doOpen) {
    const res = R.resolveRef(a.type, a.ref, { workspace });
    const out = { ok: res.ok, type: String(a.type || ""), ref: String(a.ref || ""), kind: res.kind, msg: res.msg || null };
    if (res.kind === "file") { out.path = res.path; out.rel = res.rel; out.line = res.line; if (res.ok && doOpen) out.opened = osOpen(res.path); }
    if (res.kind === "url") out.url = res.url;
    if (res.kind === "text") out.text = res.text || String(a.ref || "");
    return out;
  }

  // --- แจ้งพาเนล/ฟีดหลังทุกการเปลี่ยนแปลง --------------------------------
  function announce(kind, r) {
    if (!r || !r.ok) return r;
    const st = store.status();
    emit({ change: kind, id: r.id || null, counts: st.counts });
    return r;
  }

  function run(cmd, a) {
    switch (cmd) {
      case "list": return store.list(a);
      case "add": return announce("add", store.add(a));
      case "decide": return announce("decide", store.decide(a));
      case "close": return announce("close", store.close(a));
      case "status": return store.status();
      case "open": return openRef(a, a.open !== "0" && a.open !== false);
      default: return { ok: false, httpStatus: 400, msg: `unknown command: ${cmd} (list | add | decide | close | status | open)` };
    }
  }

  return {
    onCommand(cmd, args, reply, payload) {
      const a = L.parseArgs(args, payload);
      const name = String(cmd || "").trim().toLowerCase();
      try { return reply(run(name, a)); }
      catch (e) { log(`cmd ${name} ล้ม: ${e && e.stack}`); return reply({ ok: false, httpStatus: 500, msg: String((e && e.message) || e) }); }
    },

    routes: {
      // สเปก §5 — GET /plugin/decision-ledger/open?type=&ref=
      open(req, res) {
        const q = new URL(req.url, "http://127.0.0.1").searchParams;
        const a = { type: q.get("type"), ref: q.get("ref"), open: q.get("open") };
        const out = openRef(a, a.open !== "0");
        res.writeHead(out.ok ? 200 : 404, { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" });
        res.end(JSON.stringify(out));
      },

      // add ที่คืนรหัสสถานะ HTTP จริง (409 ตอนชนกับเรื่องที่ปิดแล้ว) — /cmd ของ
      // host เขียน 200 ตายตัวใน reply() จึงส่ง 409 ทาง envelope ไม่ได้
      add(req, res, h) {
        const finish = (out) => {
          res.writeHead(out.httpStatus || (out.ok ? 200 : 400), { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" });
          res.end(JSON.stringify(out));
        };
        const go = (a) => {
          try { finish(announce("add", store.add(a))); }
          catch (e) { finish({ ok: false, httpStatus: 500, msg: String((e && e.message) || e) }); }
        };
        if (req.method === "GET") return go(L.parseArgs(Object.fromEntries(new URL(req.url, "http://127.0.0.1").searchParams)));
        h.readBody(req, (body) => {
          let payload; try { payload = JSON.parse(body); } catch { payload = {}; }
          go(L.parseArgs(payload.args, payload));
        });
      },
    },
  };
};
