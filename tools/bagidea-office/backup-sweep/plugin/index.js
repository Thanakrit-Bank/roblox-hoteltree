// 🧹 Backup Sweep — server side (M2: scan / status / list / diff เท่านั้น)
//
// ตอบคำถามเดียว: "ไฟล์สำรอง ad-hoc ที่นอนปนกับของจริงในออฟฟิศมีอะไรบ้าง
// และมันต่างจากไฟล์จริงกี่บรรทัด"
//
// กฎเหล็กของไฟล์นี้: **อ่านอย่างเดียวทั้งหมด** — ไม่มี route ไหนเขียน ย้าย หรือลบไฟล์
// แม้แต่ไฟล์เดียว ทั้ง 4 คำสั่งเรียกได้แค่ fs.readdirSync / statSync / readFileSync
// `archive` / `purge` ยังไม่มีในรุ่นนี้โดยตั้งใจ (สเปก §6: M2 ไม่ทำ) — เรียกแล้วจะตอบ
// ปฏิเสธพร้อมบอกว่ารอ M3
//
// ตรรกะทั้งหมดอยู่ใน lib/sweep.js เพื่อให้ tests/ รันได้โดยไม่ต้องบูต daemon
//
// Commands (POST /plugin/backup-sweep/cmd {cmd, args}):
//   scan                        เดิน 3 ราก คืนสรุปนับจำนวน
//   status                      บอร์ดย่อ: รวม/กำพร้า/3 กลุ่มที่ค้างเยอะสุด
//   list  [group=] [project=] [ext=] [orphan=yes|no] [marker=] [limit=N]
//   diff  path=<relative path>  บรรทัดที่ต่างของไฟล์เดียว
"use strict";

const path = require("path");
const { makeSweep } = require("./lib/sweep");

const PLUGIN_ID = "backup-sweep";
const LIST_DEFAULT = 200;
const WRITE_CMDS = new Set(["archive", "purge"]);

function parseArgs(argStr) {
  const out = {};
  const s = String(argStr || "").trim();
  if (!s) return out;
  const re = /(\w+)=("([^"]*)"|'([^']*)'|(\S+))/g;
  let m;
  while ((m = re.exec(s))) out[m[1]] = m[3] !== undefined ? m[3] : m[4] !== undefined ? m[4] : m[5];
  return out;
}

function officeRootFrom(ctx) {
  // ctx.workspace = app/workspace → รากออฟฟิศคือ app/
  if (ctx && ctx.workspace) return path.resolve(String(ctx.workspace), "..");
  if (ctx && ctx.daemonDir) return path.resolve(String(ctx.daemonDir), "..");
  return path.resolve(__dirname, "..", "..");
}

module.exports = (ctx) => {
  const officeRoot = officeRootFrom(ctx);
  const sweep = makeSweep({ officeRoot });
  const log = (m) => { try { ctx.log(`[${PLUGIN_ID}] ${m}`); } catch { /* ไม่มี log ก็ไม่เป็นไร */ } };

  let cache = null; // ผลสแกนล่าสุดในหน่วยความจำ — ไม่เขียนลงดิสก์ (สเปก §5 ให้เป็นทางเลือก)

  function doScan() {
    const r = sweep.scan();
    cache = { ...r, summary: sweep.summarize(r.records) };
    log(`scan: ${cache.summary.total} entries (${cache.summary.orphan} orphan) in ${r.elapsedMs}ms`);
    return cache;
  }
  const fresh = () => doScan();

  function scanCmd() {
    const c = fresh();
    return {
      ok: true, at: c.scannedAt, elapsedMs: c.elapsedMs,
      readOnly: "อ่านอย่างเดียว: ปลั๊กอินนี้ไม่ลบ ไม่ย้าย ไม่แก้ไฟล์ใดๆ",
      ...c.summary,
    };
  }

  function statusCmd() {
    const c = fresh();
    const top = Object.entries(c.summary.byGroup).sort((a, b) => b[1] - a[1]).slice(0, 3)
      .map(([group, count]) => ({ group, count }));
    const identical = c.records.filter((r) => r.diff && r.diff.status === "identical").length;
    return {
      ok: true,
      version: (ctx.manifest && ctx.manifest.version) || "?",
      at: c.scannedAt, elapsedMs: c.elapsedMs,
      total: c.summary.total, orphan: c.summary.orphan, paired: c.summary.paired, identical,
      topGroups: top,
      line: `🧹 ไฟล์สำรอง ${c.summary.total} รายการ · กำพร้า ${c.summary.orphan} · เหมือนต้นฉบับเป๊ะ ${identical}`
        + (top[0] ? ` · เยอะสุด ${top[0].group} (${top[0].count})` : ""),
      readOnly: "อ่านอย่างเดียว: ปลั๊กอินนี้ไม่ลบ ไม่ย้าย ไม่แก้ไฟล์ใดๆ",
    };
  }

  function listCmd(argStr) {
    const a = parseArgs(argStr);
    const c = fresh();
    let rows = c.records;
    if (a.group) rows = rows.filter((r) => r.group.includes(a.group));
    if (a.project) rows = rows.filter((r) => r.group === `โปรเจกต์: ${a.project}`);
    if (a.ext) {
      const want = String(a.ext).replace(/^\./, "").toLowerCase();
      rows = rows.filter((r) => path.extname(r.path).replace(/^\./, "").toLowerCase() === want);
    }
    if (a.orphan === "yes") rows = rows.filter((r) => !r.original);
    if (a.orphan === "no") rows = rows.filter((r) => !!r.original);
    if (a.marker) rows = rows.filter((r) => r.marker === a.marker);
    const limit = Math.max(1, Number(a.limit) || LIST_DEFAULT);
    return {
      ok: true, at: c.scannedAt,
      matched: rows.length, shown: Math.min(rows.length, limit),
      truncated: Math.max(0, rows.length - limit),
      items: rows.slice(0, limit),
    };
  }

  function diffCmd(argStr) {
    const a = parseArgs(argStr);
    return sweep.diffOne(a.path);
  }

  return {
    onCommand(cmd, args, reply) {
      try {
        if (WRITE_CMDS.has(cmd)) {
          return reply({ ok: false, msg: `${cmd} ยังไม่เปิดใช้ในรุ่น M2 — รุ่นนี้อ่านอย่างเดียวล้วน (สเปก §6) รอ M3` });
        }
        if (cmd === "scan") return reply(scanCmd());
        if (cmd === "status") return reply(statusCmd());
        if (cmd === "list") return reply(listCmd(args));
        if (cmd === "diff") return reply(diffCmd(args));
        return reply({ ok: false, msg: `unknown command: ${cmd} — มี scan / status / list / diff` });
      } catch (err) {
        log(`ERROR ${cmd}: ${err && err.stack ? err.stack : err}`);
        return reply({ ok: false, msg: String((err && err.message) || err) });
      }
    },
  };
};

// เปิดให้ tests/ เรียกส่วนบริสุทธิ์ได้โดยไม่ต้องมี daemon
module.exports._internals = { parseArgs, officeRootFrom, WRITE_CMDS };
