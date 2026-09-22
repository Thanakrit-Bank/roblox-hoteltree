// 💾 Studio Save Guard — อ่าน log ของ Roblox Studio แล้วบอกว่า "เซฟขึ้นคลาวด์จริงไหม"
//
// ทำไมต้องอ่าน log: UIA Invoke คืนค่า "กดแล้ว" เสมอ แม้เมนูจะไม่ทำงาน (trap เดิมของ
// Ctrl+S ก็เรื่องเดียวกัน — คีย์ถูกส่ง แต่ไม่มีการเซฟ). หลักฐานเดียวที่เชื่อได้คือ
// 4 บรรทัดนี้ใน %LOCALAPPDATA%\Roblox\logs\*_Studio_*_last.log (ของจริง 2026-09-21):
//
//   [FLog::StudioKeyEvents] publish request routing through state machine (publishType=2)
//   [FLog::CreatorOutput] Saving to Roblox...
//   [DFLog::StudioPerformanceMeasurementsSummary] StudioPerformanceMeasurements summary for StudioSavePlaceToCloud: 10178ms
//   [FLog::CreatorOutput] Saved new changes in "ต้นไม้เก่าเเก่ เเละ โรงเเรม" to Roblox.
//
// publishType=2 คือ "Save to Roblox" — ค่าอื่นแปลว่ามีคนสั่ง publish ซึ่งการ์ดนี้ห้ามเด็ดขาด
// จึงนับแยกไว้เพื่อให้ save fail ทันทีถ้าเจอ
"use strict";

const RE = {
  publish: /publish request routing through state machine \(publishType=(\d+)\)/,
  saving: /\[FLog::CreatorOutput\]\s+Saving to Roblox\.\.\./,
  cloud: /StudioPerformanceMeasurements summary for StudioSavePlaceToCloud:\s*(\d+)\s*ms/,
  saved: /\[FLog::CreatorOutput\]\s+Saved new changes(?:\s+in\s+"([^"]*)")?\s+to Roblox\./,
  // spec §1.4 (D6) สั่งให้เก็บข้อความจริงของกรณี "ไม่มีอะไรเปลี่ยน" — เก็บได้แล้ว
  // 2026-05-24T14:17:15.353Z …  [FLog::Output] No changes to the place detected. Did not save.
  // 2026-09-22T09:22:23.153Z …  [FLog::CreatorOutput] No changes to the place detected. Did not save.
  // Studio 0.739 พิมพ์ข้อความเดียวกันนี้ลงช่อง CreatorOutput — v0.2.0 จับแค่ Output ทำให้รอบ
  // ssg_1790068941376 ของ Rin รอจนหมดเวลา 35.9s แล้วตอบ timeout (seen.noChanges=0) ทั้งที่
  // guard มี branch no-changes รออยู่ ⇒ ต้องรับทั้งสองช่อง
  // ถือเป็น "พิสูจน์ไม่ได้" ไม่ใช่ "ผ่านแบบไม่มีอะไรทำ"
  noChanges: /\[FLog::(?:Creator)?Output\]\s+No changes to the place detected\.\s*Did not save\./,
  // แคบไว้ตั้งใจ: สคริปต์ในเกม print คำว่า failed ได้ตลอด — จะถือเป็น error ก็ต่อเมื่อ
  // คำว่า fail/error เกาะอยู่กับ save/commit/publish/upload เท่านั้น
  error: /\b(?:fail(?:ed|ure)?|error)\b[^\n]{0,40}\b(?:sav(?:e|ing)|commit|publish|upload)\b|\b(?:sav(?:e|ing)|commit|publish|upload)\w*\b[^\n]{0,40}\b(?:fail(?:ed|ure)?|error)\b/i,
};

function lineTs(line) {
  const t = Date.parse(String(line).split(",")[0]);
  return Number.isFinite(t) ? t : null;
}

// สแกนทั้งไฟล์แล้วคืน "เหตุการณ์ทั้งหมดที่เจอ" เป็นลิสต์ — ไม่จำ offset เพราะ log
// เป็น append-only: การหา "ของใหม่" ทำได้ด้วยการตัดหัวลิสต์เท่ากับ baseline (ดู deltaOf)
function scanLog(text) {
  const out = { publish2: [], publishOther: [], saving: [], cloud: [], saved: [], noChanges: [], errors: [], lines: 0 };
  if (!text) return out;
  const lines = String(text).split(/\r?\n/);
  out.lines = lines.length;
  for (const line of lines) {
    if (!line) continue;
    const at = lineTs(line);
    const p = RE.publish.exec(line);
    if (p) {
      const ev = { at, line, publishType: Number(p[1]) };
      (ev.publishType === 2 ? out.publish2 : out.publishOther).push(ev);
    }
    if (RE.saving.test(line)) out.saving.push({ at, line });
    const c = RE.cloud.exec(line);
    if (c) out.cloud.push({ at, line, ms: Number(c[1]) });
    const s = RE.saved.exec(line);
    if (s) out.saved.push({ at, line, place: s[1] || "" });
    else if (RE.noChanges.test(line)) out.noChanges.push({ at, line });
    else if (line.includes("[FLog::CreatorOutput]") && RE.error.test(line)) out.errors.push({ at, line });
  }
  return out;
}

// ของใหม่ = ส่วนที่งอกจาก baseline ของแต่ละหมวด
function deltaOf(base, now) {
  const cut = (k) => now[k].slice(base[k].length);
  return {
    publish2: cut("publish2"),
    publishOther: cut("publishOther"),
    saving: cut("saving"),
    cloud: cut("cloud"),
    saved: cut("saved"),
    noChanges: cut("noChanges"),
    errors: cut("errors"),
  };
}

// spec §1.4: หลักฐานต้องมาจาก "ไบต์ที่เขียนหลังจากจุดที่เริ่มรอ" เท่านั้น บรรทัด
// Saved new changes ของรอบก่อนหน้าในไฟล์เดียวกันจึงไม่มีทางถูกนับเป็นของรอบนี้
function scanSince(text, offset) {
  return scanLog(String(text || "").slice(Math.max(0, offset | 0)));
}

module.exports = { scanLog, deltaOf, scanSince, lineTs, RE };
