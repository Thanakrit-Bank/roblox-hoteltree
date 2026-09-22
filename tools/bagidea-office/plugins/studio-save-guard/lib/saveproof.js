// 💾 "เซฟจริงหรือยัง" — หาหลักฐานการเซฟจากสามแหล่ง แล้วบอกให้ชัดว่าเอามาจากไหน (v0.2.2)
//
// ปัญหาที่ 0.2.1 มี: หลักฐานเดียวที่การ์ดนี้ยอมรับคือบรรทัด
//   [FLog::CreatorOutput] Saved new changes ... to Roblox.
// ใน log ของ Studio "ไฟล์ปัจจุบัน" เท่านั้น พอ Studio ถูกปิดแล้วเปิดใหม่ Studio จะขึ้น
// ไฟล์ log ใหม่ที่ว่างเปล่า การ์ดจึงขึ้น "ยังไม่เซฟ" ทันที ทั้งที่เมื่อ 10 นาทีที่แล้ว
// ปลั๊กอินตัวนี้เองเพิ่งเซฟสำเร็จและจดไว้ใน data/history.json
//
// v0.2.2 จึงไล่หาหลักฐานเป็นลำดับ แล้ว "ติดป้ายที่มา" ไว้เสมอ:
//   source = "studio-log"  log ไฟล์ปัจจุบันมีบรรทัดเซฟ → หลักฐานชั้นหนึ่ง เชื่อได้ที่สุด
//   source = "history"     log ไม่มี แต่ปลั๊กอินเองเคยจดว่าเซฟสำเร็จ (data/history.json)
//                          หรือ ledger ของ ship-board บอกว่ามีการเซฟ → หลักฐานชั้นสอง
//   source = "none"        ไม่มีที่ไหนเลย → "ยังไม่เซฟ" จริงๆ
//
// กฎเหล็กของไฟล์นี้ (การ์ด CEO 2026-09-22): มันถูกเรียกจาก scan/status เท่านั้น
// เส้นทาง save ของ lib/guard.js ไม่ require ไฟล์นี้เลยสักบรรทัด — ค่า ok ของคำสั่ง save
// จึงยังตัดสินจาก log ของรอบนั้นล้วนๆ ตาม spec §1.4 (no-changes = ok:false) เหมือนเดิม
"use strict";

const SOURCE = { LOG: "studio-log", HISTORY: "history", NONE: "none" };

function iso(v) {
  if (v == null) return null;
  const t = typeof v === "number" ? v : Date.parse(v);
  return Number.isFinite(t) ? new Date(t).toISOString() : null;
}

const sameplace = (a, b) => !b || String(a == null ? "" : a) === String(b);

// data/history.json ของปลั๊กอินเอง — เอาเฉพาะรอบที่ "เซฟจริงและสำเร็จ" ไม่นับ dry-run
function lastSavedRun(runs, place) {
  const ok = (Array.isArray(runs) ? runs : [])
    .filter((r) => r && r.ok === true && !r.dryRun && (r.kind === undefined || r.kind === "save"))
    .filter((r) => sameplace(r.place, place));
  if (!ok.length) return null;
  const pick = ok.reduce((best, r) => {
    const t = Number.isFinite(r.savedAt) ? r.savedAt : (Number.isFinite(r.at) ? r.at : Date.parse(r.timestamp || ""));
    const bt = best ? best.t : -Infinity;
    return Number.isFinite(t) && t > bt ? { r, t } : best;
  }, null);
  if (!pick) return null;
  return {
    at: iso(pick.t),
    by: String(pick.r.agent || ""),
    place: String(pick.r.place || ""),
    placeName: String(pick.r.placeName || ""),
    runId: String(pick.r.id || ""),
    session: String(pick.r.session || ""),
    evidence: pick.r.savedLine ? String(pick.r.savedLine).slice(0, 400) : null,
    via: "plugin-history",
  };
}

// ledger ของ ship-board — ของประกอบ: มันจดว่า "มีคนบอกว่าเซฟแล้ว" ไม่ได้พิสูจน์เอง
function lastLedgerSave(entries, place) {
  // รับได้ทั้งอาร์เรย์ตรงๆ และทั้งบอดี้ที่ ship-board history ตอบกลับมา ({entries:[…]})
  const list = Array.isArray(entries) ? entries : (entries && Array.isArray(entries.entries) ? entries.entries : []);
  const rows = list
    .filter((e) => e && String(e.kind) === "saved" && sameplace(e.place, place))
    .map((e) => ({ ...e, t: Number.isFinite(e.at) ? e.at : Date.parse(e.at || e.atText || "") }))
    .filter((e) => Number.isFinite(e.t))
    .sort((a, b) => b.t - a.t);
  if (!rows.length) return null;
  const e = rows[0];
  return { at: iso(e.t), by: String(e.by || ""), place: String(e.place || ""),
    note: String(e.note || ""), id: String(e.id || ""), via: "ship-board" };
}

// ship-board status → มี save ค้างหลัง publish ล่าสุดกี่ครั้ง (รูปทรงเดิมของ 0.2.0)
function pendingPublishOf(shipBoard, place) {
  const places = (shipBoard && (shipBoard.places || shipBoard.roblox)) || null;
  if (Array.isArray(places)) {
    const row = places.find((p) => String(p.place || p.placeId || p.id) === String(place));
    return row ? Number(row.pendingSaves ?? row.pending ?? row.unpublished ?? 0) || 0 : 0;
  }
  if (shipBoard && Number.isFinite(Number(shipBoard.pendingSaves))) return Number(shipBoard.pendingSaves) || 0;
  return 0;
}

// ---- ตัวหลัก ----------------------------------------------------------------
//
// logScan     ผลของ lib/logscan.js scanLog(<log ไฟล์ปัจจุบัน>)
// runs        data/history.json ของปลั๊กอิน (คีย์ runs)
// ledger      entries ของ ship-board history (ตัวเลือก)
// shipBoard   ผลของ ship-board status (ไว้หา pendingPublishCount)
//
// คืนก้อนเดียวที่ทั้ง scan และ status ใช้ร่วมกัน — ไม่มีใครคำนวณเองซ้ำอีกที่
function resolveSaveProof({ logScan, runs, ledger, shipBoard, place, logFile } = {}) {
  const saved = (logScan && logScan.saved) || [];
  const fromLogLine = saved.length ? saved[saved.length - 1] : null;
  const fromLog = fromLogLine
    ? { at: iso(fromLogLine.at), placeName: String(fromLogLine.place || ""),
        evidence: String(fromLogLine.line).slice(0, 400), via: "studio-log" }
    : null;
  const fromHistory = lastSavedRun(runs, place);
  const fromLedger = lastLedgerSave(ledger, place);

  // ชั้นที่ 2 เลือก "ของปลั๊กอินเองก่อน" เพราะมันคือรอบที่พิสูจน์ด้วย log มาแล้วตอนเซฟ
  // ledger ใช้เมื่อ history ของปลั๊กอินไม่มี (เช่น เซฟด้วยมือแล้วมาจดทีหลัง)
  const second = fromHistory || (fromLedger ? { ...fromLedger, placeName: "", runId: "", evidence: null } : null);

  let source = SOURCE.NONE;
  let chosen = null;
  if (fromLog) { source = SOURCE.LOG; chosen = fromLog; }
  else if (second) { source = SOURCE.HISTORY; chosen = second; }

  const logHas = !!fromLog;
  const why = logHas
    ? "log ของ Studio ไฟล์ปัจจุบันมีบรรทัด Saved new changes"
    : second
      ? (second.via === "plugin-history"
          ? "log ไฟล์ปัจจุบันยังไม่มีบรรทัดการเซฟ — ใช้ data/history.json ของปลั๊กอินแทน (Studio น่าจะเพิ่งถูกเปิดใหม่)"
          : "log ไฟล์ปัจจุบันยังไม่มีบรรทัดการเซฟ และปลั๊กอินไม่มีประวัติ — ใช้ ledger ของ ship-board แทน")
      : "ไม่พบหลักฐานการเซฟทั้งใน log ไฟล์ปัจจุบัน ใน data/history.json และใน ledger";

  return {
    source,
    lastSavedAt: chosen ? chosen.at : null,
    by: chosen && chosen.by ? chosen.by : null,
    placeName: (chosen && chosen.placeName) || null,
    evidence: chosen ? (chosen.evidence || null) : null,
    logFile: logFile || null,
    logHasEvidence: logHas,
    pendingPublishCount: pendingPublishOf(shipBoard, place),
    why,
    fromLog,
    fromHistory,
    fromLedger,
  };
}

module.exports = { resolveSaveProof, lastSavedRun, lastLedgerSave, pendingPublishOf, SOURCE };
