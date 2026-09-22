// 🩺 Health Scan — เดินต้นไม้เป็นหลายรอบ (v0.2.2)
//
// ปัญหาของ 0.2.1: chunk เดินต้นไม้รอบเดียวแล้ว "คืนของทั้งก้อน" ผ่านผลลัพธ์ของ execute_luau
// ซึ่งส่งกลับได้ราว ~100 KB (memory: roblox-luau-result-too-big) จึงต้องตั้งเพดานชิ้นที่ส่งได้
// ไว้ที่ 4,000 — รอบ scan_20260922_094541 ไล่ครบ 38,110 ชิ้นแล้วชนเพดานนั้นพอดี
// ได้ truncated:true กลับมา แปลว่า "ผลรอบนั้นไม่ครบ" โดยไม่มีทางรู้ว่าขาดไปเท่าไร
//
// v0.2.2 แยกเป็นสองเรื่องคนละเรื่อง:
//   findingLimit  เพดาน "ของจริง" ว่าเก็บชิ้นน่าสงสัยได้กี่ชิ้นทั้งรอบ — ตั้งได้ใน config
//                 ค่าเริ่มต้นใหม่ 120,000 · ชนเพดานนี้เมื่อไหร่ค่อยเป็น truncated:true
//   batchLimit/batchBytes/walkBudget  เพดาน "ต่อหนึ่ง execute_luau" — แค่ขนาดของหีบห่อ
//                 เต็มแล้วไม่ใช่ truncated แต่คือ done:false แล้วยิงรอบถัดไปต่อจาก cursor เดิม
//
// ของบนสาย (batch) ถูกบีบให้เล็กที่สุดเท่าที่ยังกลับคืนรูปเดิมได้เป๊ะ:
//   parents คือตารางชื่อ parent ที่ไม่ซ้ำ ส่วนแต่ละชิ้นเก็บแค่ {n,c,x,f}
//   path = parents[x] .. "." .. n   (สูตรเดียวกับที่ chunk ใช้สร้าง childPath ใน 0.2.0)
// ชิ้นหนึ่งจึงเหลือราว 38 ไบต์แทนที่จะเป็น ~150 — ต่อรอบส่งได้มากขึ้นราว 4 เท่า
"use strict";

// ธงของแต่ละชิ้น: Luau ส่งมาเป็นตัวเลขตัวเดียว ประหยัดกว่าคีย์ละ boolean
const FLAG = { UNANCHORED: 1, HUMANOID_MODEL: 2, HUMANOID_ROOT: 4, PLAYER_OWNED: 8 };

const DEFAULT_LIMITS = {
  findingLimit: 120000,   // ชิ้นน่าสงสัยทั้งรอบ (การ์ด CEO 2026-09-22: อย่างน้อย 120,000)
  batchLimit: 2000,       // ชิ้นต่อหนึ่ง execute_luau
  batchBytes: 80000,      // ไบต์โดยประมาณต่อหนึ่ง execute_luau (กันชน ~100 KB ของ MCP)
  walkBudget: 25000,      // instance ที่ "ตรวจจริง" ต่อหนึ่ง execute_luau
  maxPasses: 200,         // กันลูปไม่รู้จบเมื่อต้นไม้โตกว่าที่คิด
  timeoutMs: 15 * 60 * 1000,
};

const num = (v, dflt, min, max) => {
  const n = Number(v);
  if (!Number.isFinite(n)) return dflt;
  return Math.max(min, Math.min(max, Math.round(n)));
};

// config ที่พิมพ์ผิด/ขาดคีย์ ต้องไม่ทำให้สแกนพัง — เติมค่าเริ่มต้นแล้วบีบให้อยู่ในช่วงที่รันไหว
function normalizeLimits(cfg) {
  const c = cfg && typeof cfg === "object" ? cfg : {};
  return {
    findingLimit: num(c.findingLimit, DEFAULT_LIMITS.findingLimit, 1, 5000000),
    batchLimit: num(c.batchLimit, DEFAULT_LIMITS.batchLimit, 1, 20000),
    batchBytes: num(c.batchBytes, DEFAULT_LIMITS.batchBytes, 4000, 400000),
    walkBudget: num(c.walkBudget, DEFAULT_LIMITS.walkBudget, 100, 2000000),
    maxPasses: num(c.maxPasses, DEFAULT_LIMITS.maxPasses, 1, 5000),
    timeoutMs: num(c.timeoutMs, DEFAULT_LIMITS.timeoutMs, 30000, 60 * 60 * 1000),
  };
}

const EMPTY_STATE = { cursor: 0, emitted: 0, walked: 0, baseParts: 0 };

function normalizeState(s) {
  const o = s && typeof s === "object" ? s : {};
  return {
    cursor: num(o.cursor, 0, 0, Number.MAX_SAFE_INTEGER),
    emitted: num(o.emitted, 0, 0, Number.MAX_SAFE_INTEGER),
    walked: num(o.walked, 0, 0, Number.MAX_SAFE_INTEGER),
    baseParts: num(o.baseParts, 0, 0, Number.MAX_SAFE_INTEGER),
  };
}

// คืน batch ที่บีบมาให้กลับเป็นรูปเดิมที่ lib/scan.js รู้จัก — รูปทรงเดียวกับ 0.2.0 เป๊ะ
// (ชิ้นที่ anchor อยู่แล้วไม่มีคีย์ anchored เลย เหมือนเดิม เพราะ findUnanchored ดู !== false)
function expandParts(batch) {
  const b = batch && typeof batch === "object" ? batch : {};
  const parents = Array.isArray(b.parents) ? b.parents.map(String) : [];
  const rows = Array.isArray(b.parts) ? b.parts : [];
  const out = [];
  for (const r of rows) {
    if (!r || typeof r !== "object") continue;
    // รูปแบบเต็ม (ของ 0.2.0 / เทสเดิม) ส่งมาก็รับได้ — ไม่ต้องแปลงอะไร
    if (typeof r.path === "string") { out.push(r); continue; }
    const name = String(r.n == null ? "" : r.n);
    const idx = Number(r.x);
    const parent = Number.isInteger(idx) && idx >= 1 && idx <= parents.length ? parents[idx - 1] : String(r.p || "");
    const f = Number(r.f) || 0;
    const rec = { path: parent ? `${parent}.${name}` : name, name, class: String(r.c || "Part"), parent };
    if (f & FLAG.UNANCHORED) rec.anchored = false;
    if (f & FLAG.HUMANOID_MODEL) rec.humanoidModel = true;
    if (f & FLAG.HUMANOID_ROOT) rec.humanoidRoot = true;
    if (f & FLAG.PLAYER_OWNED) rec.playerOwned = true;
    out.push(rec);
  }
  return out;
}

// รวมทุก batch ของรอบเดียวกันให้เป็น snapshot ก้อนเดียวที่ lib/scan.js analyze() กินได้
//
// truncated พูดความจริงเสมอ สามทาง:
//   - chunk บอกเองว่าชน findingLimit                     → truncated:true
//   - ยิงครบ maxPasses แล้วยังไม่ done                    → truncated:true (reason "max-passes")
//   - รอบจบลงโดยไม่มี batch ที่ done:true                 → truncated:true (reason "incomplete")
function mergeBatches(batches, opts = {}) {
  const list = (Array.isArray(batches) ? batches : []).filter(Boolean);
  const limits = normalizeLimits(opts.limits);
  const parts = [];
  let walked = 0, baseParts = 0, truncated = false, done = false;
  let placeId = "", place = "", scope = null;
  for (const b of list) {
    for (const p of expandParts(b)) parts.push(p);
    const st = normalizeState(b.state);
    walked = Math.max(walked, st.walked, Number(b.walked) || 0);
    baseParts = Math.max(baseParts, st.baseParts, Number(b.baseParts) || 0);
    if (b.truncated === true) truncated = true;
    if (b.done === true) done = true;
    if (!placeId && b.placeId) placeId = String(b.placeId);
    if (!place && b.place) place = String(b.place);
    if (!scope && Array.isArray(b.scope)) scope = b.scope.map(String);
  }
  let reason = null;
  if (truncated) reason = "finding-limit";
  else if (!done) {
    truncated = true;
    reason = list.length >= limits.maxPasses ? "max-passes" : "incomplete";
  }
  return {
    placeId, place, scope: scope || opts.scope || [],
    walked, baseParts, truncated, truncatedReason: reason,
    passes: list.length, done,
    parts,
  };
}

module.exports = { FLAG, DEFAULT_LIMITS, normalizeLimits, normalizeState, EMPTY_STATE, expandParts, mergeBatches };
