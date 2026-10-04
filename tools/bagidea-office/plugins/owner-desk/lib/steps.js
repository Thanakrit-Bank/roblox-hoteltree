"use strict";
// แถบ 6 ขั้น — ชนิดของ "ขั้น" + กฎเลื่อนสถานะตามขั้นก่อนหน้า (สเปก M1 §2.1, §2.3)
//
// state: done · missing · not-reached · n/a · unavailable · unreachable · error
// tone : green (done เต็ม) · orange (done มีป้าย/ค้าง) · red (error/fail) · grey · hatched (ล่ม)
//   unavailable = เทาแถบเฉียง ห้ามเขียวและห้ามแดง (§2.3 ข้อ 1)

const STEP_NAMES = ["Saved", "Played", "Published", "Committed", "Pushed", "Restarted"];
const STATES = ["done", "missing", "not-reached", "n/a", "unavailable", "unreachable", "error"];

function step(name, state, extra) {
  const s = { step: name, state, tone: null, label: "", notes: [], warn: false, evidenceAt: null, checkedAt: null, stale: false, reason: null, ahead: false };
  Object.assign(s, extra || {});
  return s;
}
const na = (name) => step(name, "n/a", { label: "ไม่เกี่ยวกับเลนนี้" });
const down = (name, reason, checkedAt, source) => step(name, "unavailable", { reason: reason || "unknown", source: source || null, checkedAt: checkedAt || null, label: `ตรวจไม่ได้: ${source || "แหล่ง"} (${reason || "unknown"})` });

function toneOf(s) {
  switch (s.state) {
    case "done": return s.warn || s.stale ? "orange" : "green";
    case "missing": return s.red ? "red" : "orange";
    case "error": return "red";
    case "unavailable": return "hatched";
    default: return "grey";
  }
}

// ขั้นก่อนหน้ายังไม่ done → ขั้นนี้ห้ามเขียว (แม้มีหลักฐานล่วงหน้า)
// ขั้นก่อนหน้าล่ม/ไปไม่ถึงเพราะล่ม → unreachable (§2.3 ข้อ 2)
// ขั้นที่แหล่งของตัวเองล่มยังคง unavailable (บอกความจริงว่าตรวจไม่ได้)
function gate(steps) {
  let prev = null;
  for (const s of steps) {
    if (s.state === "n/a") { s.tone = toneOf(s); continue; }
    if (prev && s.state !== "unavailable") {
      if (prev.state === "unavailable" || prev.state === "unreachable") {
        s.ahead = s.state === "done";
        s.original = s.state;
        s.state = "unreachable";
        s.label = `ไปไม่ถึง: ขั้น ${prev.step} ตรวจไม่ได้` + (s.ahead ? " (มีหลักฐานล่วงหน้า)" : "");
      } else if (prev.state !== "done") {
        s.ahead = s.state === "done";
        s.original = s.state;
        s.state = "not-reached";
        s.label = s.ahead ? "ยังไปไม่ถึง (มีหลักฐานล่วงหน้า)" : `ยังไปไม่ถึง: รอขั้น ${prev.step}`;
      }
    }
    s.tone = toneOf(s);
    prev = s;
  }
  return steps;
}

function isStale(checkedAt, now, limitMs) {
  return Number.isFinite(checkedAt) && now - checkedAt > limitMs;
}

module.exports = { STEP_NAMES, STATES, step, na, down, gate, toneOf, isStale };
