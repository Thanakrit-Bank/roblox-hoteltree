"use strict";
// ข้อเท็จจริงที่ทั้ง route evidence และ snapshot ใช้ร่วมกัน — ไม่มี I/O ในไฟล์นี้

const crypto = require("crypto");

// บรรทัด Published ของ Studio — ชื่อ place ในเครื่องหมายคำพูดบังคับ (สเปก §3.2 ด่าน 3)
const PUBLISHED_RE = /\[FLog::CreatorOutput\]\s+Published new changes\s+in\s+"([^"]+)"\s+to Roblox\./;
// ทุกบรรทัด log ของ Studio ขึ้นต้นด้วยเวลา ISO แบบ Z แล้วตามด้วยจุลภาค
const LINE_TIME_RE = /^(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?Z),/;
const LOG_NAME_RE = /^[0-9.]+_\d{8}T\d{6}Z_Studio_[A-Za-z0-9]+(_last)?\.log$/;
const PUBLISH_TYPE1 = "publishType=1";

function lineTime(line) {
  const m = LINE_TIME_RE.exec(String(line || ""));
  if (!m) return null;
  const t = Date.parse(m[1]);
  return Number.isFinite(t) ? t : null;
}

// เซฟที่ "พิสูจน์แล้ว" ตามสเปก §2.4 แถว Saved — ใช้ epoch ms เท่านั้น ไม่แตะ atText (T-14)
function provenSaves(runs, place) {
  return (Array.isArray(runs) ? runs : [])
    .filter((r) => r && r.kind === "save" && r.ok === true && r.dryRun === false)
    .filter((r) => place == null || String(r.place) === String(place))
    .filter((r) => Number.isFinite(r.savedAt) && r.savedLine && r.logFile)
    .sort((a, b) => a.savedAt - b.savedAt);
}

function latest(arr) { return arr.length ? arr[arr.length - 1] : null; }

// แถว evidence ที่นับเป็น "publish" ของ place (published + baseline) เรียงตาม lineAt
function publishesOf(rows, place) {
  return rows.filter((r) => (r.kind === "published" || r.kind === "baseline") && String(r.place) === String(place))
    .sort((a, b) => a.lineAt - b.lineAt);
}

function sha1(s) { return crypto.createHash("sha1").update(String(s)).digest("hex"); }
function sha256(buf) { return crypto.createHash("sha256").update(buf).digest("hex"); }

// etag ของการ์ด = sha1 ของข้อเท็จจริงที่ใช้ตัดสิน (สเปก §5.1) — เรียงคีย์ก่อนให้แน่นอน
function etagOf(facts) {
  const norm = (v) => {
    if (Array.isArray(v)) return v.map(norm);
    if (v && typeof v === "object") return Object.keys(v).sort().reduce((o, k) => { o[k] = norm(v[k]); return o; }, {});
    return v;
  };
  return sha1(JSON.stringify(norm(facts)));
}

module.exports = {
  PUBLISHED_RE, LINE_TIME_RE, LOG_NAME_RE, PUBLISH_TYPE1,
  lineTime, provenSaves, latest, publishesOf, sha1, sha256, etagOf,
};
