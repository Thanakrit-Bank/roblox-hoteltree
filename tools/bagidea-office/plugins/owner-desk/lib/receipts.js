"use strict";
// ใบรับของเซฟ receipts/save-<saveRunId>.json (สเปก M1 §5.3 แถว "ใบรับของเซฟ")
//
// เขียนโดย onEvent studio-save-guard.saved + รอบเก็บตก 5 นาที — ไม่ใช่ตอนกดปุ่ม
// flag "wx" = ไม่ทับของเดิม (มีอยู่แล้วก็ข้าม) · ไม่เขียนลง out/ หรือ memory/

const fs = require("fs");
const path = require("path");
const F = require("./facts");

const FIELDS = ["id", "place", "savedAt", "savedLine", "logFile", "corroborated", "placeName"];

// opts: { cfg, history(place)→Promise<{ok,runs,reason}>, log }
function createReceipts(opts) {
  const o = opts;
  const cfg = o.cfg;
  const log = o.log || (() => {});
  let running = null;

  async function sweepOnce() {
    const res = { written: [], existing: 0, failed: [] };
    for (const place of Object.keys(cfg.places)) {
      let h;
      try { h = await o.history(place); } catch (e) { h = { ok: false, reason: String((e && e.message) || e) }; }
      if (!h || !h.ok) { res.failed.push({ place, reason: (h && h.reason) || "error" }); continue; }
      for (const run of F.provenSaves(h.runs, place)) {
        const file = path.join(cfg.receiptsDir, `save-${run.id}.json`);
        if (fs.existsSync(file)) { res.existing++; continue; }
        const row = {};
        for (const k of FIELDS) row[k] = run[k] === undefined ? null : run[k];
        row.source = "studio-save-guard history";
        try {
          fs.mkdirSync(cfg.receiptsDir, { recursive: true });
          fs.writeFileSync(file, JSON.stringify(row, null, 2), { encoding: "utf8", flag: "wx" });
          res.written.push(run.id);
        } catch (e) {
          if (e && e.code === "EEXIST") res.existing++;
          else { res.failed.push({ id: run.id, reason: e && e.code }); log(`ใบรับ save-${run.id} เขียนไม่ได้: ${e && e.message}`); }
        }
      }
    }
    return res;
  }

  // รอบซ้อนกันไม่ได้ — event มาระหว่างรอบเดิมยังวิ่งอยู่ ใช้ผลรอบเดิม
  function sweep() {
    if (running) return running;
    running = sweepOnce().finally(() => { running = null; });
    return running;
  }

  return { sweep, FIELDS };
}

module.exports = { createReceipts };
