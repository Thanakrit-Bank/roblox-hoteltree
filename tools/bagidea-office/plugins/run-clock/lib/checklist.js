// ⏱ Run Clock — Landing Checklist at T-5 (spec.md §2).
//
// Pure assembly: it is handed the two answers (or the two failures) and returns lines.
// The one rule that matters here — a query that failed produces a LINE SAYING IT
// FAILED. "ship-board ไม่ตอบ" and "ไม่มีอะไรค้าง" are different sentences, and only
// one of them is true when the socket died.
"use strict";

const LINE_LEASE = "คืน lease ก่อนหมดเวลา (studio-lease release)";
const LINE_SAVE = "เซฟผ่าน Save Guard ก่อนโดนตัด ถ้ามี edit ค้าง";
const LINE_REPORT = "เขียนรายงาน";
const LINE_NOTES = "append notes.md 1 บรรทัด";
const LINE_SHIP_DOWN = "ship-board ไม่ตอบ — เช็ค git/publish เองก่อนหมดเวลา";
const LINE_LEASE_DOWN = "studio-lease ไม่ตอบ — เช็คว่าถือ lease ค้างอยู่ไหมเอง";

// probe = { ok: true, body } | { ok: false, err }
function bodyOf(probe) {
  return probe && probe.ok && probe.body && typeof probe.body === "object" ? probe.body : null;
}

// ship-board statusCmd(): { ok, pending, git:{ dirty:{total,…}, pending }, roblox:{ pending, pendingSaves } }
function hasPendingWork(ship) {
  const b = bodyOf(ship);
  if (!b || b.ok !== true) return false;
  const git = b.git || {};
  const dirty = Number((git.dirty || {}).total || 0);
  const rob = b.roblox || {};
  return dirty > 0 || !!git.pending || !!rob.pending || Number(rob.pendingSaves || 0) > 0;
}

// studio-lease status(agent=,session=): { ok, holds:[…] } — holds is already scoped to
// this session by the lease plugin's M4 logic, so a sibling run's lease is NOT ours.
function heldLeases(lease) {
  const b = bodyOf(lease);
  if (!b || b.ok !== true || !Array.isArray(b.holds)) return [];
  return b.holds;
}

function buildChecklist(probes) {
  const ship = (probes || {}).ship;
  const lease = (probes || {}).lease;
  const lines = [];

  const holds = heldLeases(lease);
  if (holds.length) lines.push(LINE_LEASE);
  // §2 row 2: only when a lease is held AND ship-board says something is actually
  // uncommitted/unpublished. No lease held = nothing of ours to save under the gun.
  if (holds.length && hasPendingWork(ship)) lines.push(LINE_SAVE);

  // Always — at T-5 these are never the wrong thing to say.
  lines.push(LINE_REPORT, LINE_NOTES);

  // Never omitted, never dressed up as "nothing pending".
  if (!bodyOf(ship) || bodyOf(ship).ok !== true) lines.push(LINE_SHIP_DOWN);
  if (!bodyOf(lease) || bodyOf(lease).ok !== true) lines.push(LINE_LEASE_DOWN);

  return lines;
}

// The string the hook puts in additionalContext: the checkpoint line, then the list.
function renderContext(message, lines) {
  if (!lines || !lines.length) return message;
  return [message, "Landing Checklist (T-5):"].concat(lines.map((l) => "  • " + l)).join("\n");
}

module.exports = {
  buildChecklist,
  renderContext,
  hasPendingWork,
  heldLeases,
  LINE_LEASE, LINE_SAVE, LINE_REPORT, LINE_NOTES, LINE_SHIP_DOWN, LINE_LEASE_DOWN,
};
