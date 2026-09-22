// 🩺 Health Scan — ของที่ยื่นให้เอเจนต์ที่ยืมเทิร์นมา: chunk อ่านอย่างเดียว + prompt เทิร์นเดียว
//
// ทำไมต้องยืมเทิร์น: ปลั๊กอินไม่มี MCP client ของตัวเอง (save-preview-gate เจอกำแพงนี้ก่อน)
// ทางเดียวที่ถึง Studio คือส่งงานให้เอเจนต์ที่ถือ mcp:roblox_studio เดินให้ 1 เทิร์น
// แบบแผนทั้งไฟล์นี้ลอกโครงมาจาก plugins/save-preview-gate/lib/job.js ตรงๆ ตาม spec §0
//
// กฎเหล็ก (spec §5): ไม่มีเส้นทางไหนของ scan ที่เซฟ/publish/Play ได้ — ทั้ง chunk และ prompt
// ต้องผ่าน assertReadOnly ก่อนถูกส่งเสมอ ถ้ามีคนเผลอแก้ luau/health-scan.lua ให้เขียนค่า
// มันจะ throw ตรงนี้ ไม่ใช่ไปเงียบๆ แล้วแก้เพลสของเจ้าของ
"use strict";

function luaString(s) {
  return '"' + String(s)
    .replace(/[\\"]/g, "\\$&")
    .replace(/[\x00-\x1f\x7f]/g, (c) => "\\" + String(c.charCodeAt(0)).padStart(3, "0")) + '"';
}

// รายการนี้เป็น "โทเคนของ API" ล้วนๆ โดยตั้งใจ — prompt ต้องพูดคำว่า "ห้ามกด Ctrl+S" ออกมาดังๆ ได้
// สิ่งที่ห้ามคือ *คำสั่งที่เซฟ/เล่นได้จริง* ไม่ใช่การพูดถึงมัน
// (ต่อจากของ save-preview-gate: เพิ่มฝั่ง Play เพราะ scan ต้องปฏิเสธ Play ด้วย ไม่ใช่แค่ปฏิเสธการเซฟ — spec §0.1)
const FORBIDDEN = [
  /\bSavePlace\b/i,
  /\bPublishPlace\b/i,
  /\bSaveToRoblox\b/i,
  /\bsave_place\b/i,
  /\bpublish_place\b/i,
  /:\s*Save\s*\(/,
  /\bSaveAs\b/i,
  /\bDataModel\s*:\s*Save/i,
  /\bStartPlay\b/i,
  /\bstart_stop_play\b/i,
  /:\s*Play\s*\(/,
  /\bRun\s*\(\s*\)/,
];

function assertReadOnly(text, what) {
  for (const re of FORBIDDEN) {
    const m = re.exec(text);
    if (m) throw new Error(`studio-save-guard refuses to send ${what}: it contains ${JSON.stringify(m[0])} (scan is read-only — it never saves, publishes or plays)`);
  }
  return text;
}

// ขอบเขตเริ่มต้น = ขอบเขตเดียวกับ out/anchor_audit_souta_20260921.md (spec §0.1)
const DEFAULT_SCOPE = ["Workspace", "ReplicatedStorage", "ServerStorage", "StarterPack"];

// เพดานจำนวน "ชิ้นที่น่าสงสัย" ที่ chunk ส่งกลับได้ในรอบเดียว เกินกว่านี้ตั้ง truncated=true
// แล้วรายงานจำนวนจริงต่อ — ไม่ใช่เงียบๆ ส่งมาครึ่งเดียว (spec §4 มีคีย์ truncated อยู่แล้ว)
const FINDING_LIMIT = 4000;

function buildLuauChunk(scope, chunkSrc) {
  const list = (Array.isArray(scope) && scope.length ? scope : DEFAULT_SCOPE).map(luaString).join(", ");
  const chunk = `-- 🩺 Studio Build Health Panel: read-only walk -- changes nothing in the place
local SCOPE = { ${list} }
local FINDING_LIMIT = ${FINDING_LIMIT}

${chunkSrc}`;
  return assertReadOnly(chunk, "the health-scan chunk");
}

function buildPrompt({ scanId, place, base, chunk }) {
  const prompt = [
    `[🩺 Health Scan · ${scanId}] เดินต้นไม้ของเพลส ${place} แบบอ่านอย่างเดียว แล้วส่งผลกลับมา — ทำให้จบในเทิร์นเดียวนี้`,
    `This comes from the studio-save-guard plugin. It is a READ-ONLY job.`,
    `Do not edit anything in the place. Do not save. Do not publish. Do not press Ctrl+S. Do not enter Play. Do not take a studio-lease — a read-only scan does not need one.`,
    ``,
    `1. Roblox_Studio: list_roblox_studios, pin one studio_id, then get_studio_state.`,
    `   It MUST be Edit mode. If it is in Play (or you cannot reach Studio at all), stop and report — make no execute_luau call at all:`,
    `   curl -s -X POST ${base}/scan-fail -H "content-type: application/json" -d '{"scanId":"${scanId}","reason":"studio-in-play"}'`,
    `2. Run this with execute_luau exactly as written. It only reads: one pass over the scope, returning one JSON string`,
    `   {placeId, place, scope, walked, baseParts, truncated, parts:[{path,name,class,parent,anchored,humanoidModel,humanoidRoot,playerOwned}]}.`,
    `   If it errors, report the error through /scan-fail as in step 1.`,
    "```lua",
    chunk,
    "```",
    `3. Write {"scanId":"${scanId}","snapshot":<the JSON the chunk returned, as an object>} to a UTF-8 JSON file`,
    `   (instance names are Thai — never put them inline in the shell, the Windows codepage turns them into "?"), then:`,
    `   curl -s -X POST ${base}/scan-result -H "content-type: application/json" --data-binary @<file>`,
    `4. Reply with one short line: how many instances you walked and how many suspects you sent. Nothing in the place changed.`,
  ].join("\n");
  return assertReadOnly(prompt, "the health-scan prompt");
}

// เอเจนต์ที่ถือ Studio MCP อยู่แล้ว — กลไกเดียวกับ save-preview-gate ไม่คิดวิธีเลือกขึ้นมาใหม่ (spec §0.2)
function pickAgent(reg, preferred = "oribe-souta") {
  const agents = (reg && reg.agents) || {};
  const hasStudio = (a) => Array.isArray(a && a.tools) && a.tools.some((t) => /^mcp:roblox_studio$/i.test(t) || /^mcp__Roblox_Studio__/.test(t));
  if (hasStudio(agents[preferred])) return preferred;
  return Object.keys(agents).find((id) => hasStudio(agents[id])) || preferred;
}

// spec §0.3 — 6 นาที เท่ากับ job timeout ของ save-preview-gate
const SCAN_TIMEOUT_MS = 6 * 60 * 1000;

module.exports = {
  luaString, assertReadOnly, buildLuauChunk, buildPrompt, pickAgent,
  FORBIDDEN, DEFAULT_SCOPE, FINDING_LIMIT, SCAN_TIMEOUT_MS,
};
