"use strict";
// 🖲 POST /plugin/owner-desk/act — ปุ่มบนการ์ด (สเปก M1 §5.2, §5.6)
//
// ทางเขียนทางเดียวคือ decision-ledger add/decide/close ผ่าน loopback — ไฟล์นี้ไม่เรียก fs
// เลย (T-12) และไม่เรียก ship-board/save-guard/stale-guard/state-sync-board เพื่อเขียน
// ปุ่มเป็น "การตัดสินใจ" ไม่ใช่การลงมือ publish/push/restart
//
// body: { key, etag, confirm? }                    การ์ด B/C/D
//       { type:"A", id, action:"approve"|"close", confirm? }

const { recordOf, OWNER } = require("./cards");

const BY = "ceo (via owner-desk)";
const res = (status, body) => ({ status, body });

// opts: { snapshot: () => Promise<snap>, loop }
function createAct(opts) {
  const o = opts;
  const locks = new Map();   // key → promise chain

  function withLock(key, fn) {
    const prev = locks.get(key) || Promise.resolve();
    const p = prev.then(fn, fn);
    const tail = p.then(() => {}, () => {});
    locks.set(key, tail);
    tail.then(() => { if (locks.get(key) === tail) locks.delete(key); });
    return p;
  }

  // decision-ledger /cmd ตอบ 200 เสมอ — ตัดสินจาก body.ok/httpStatus (T-16)
  async function ledgerCmd(cmd, args) {
    const r = await o.loop.cmd("decision-ledger", cmd, args);
    if (!r.json || typeof r.json !== "object") return { ok: false, httpStatus: r.status || 0, msg: r.reason || "no-response", down: !r.status };
    return { ok: r.json.ok === true, httpStatus: Number(r.json.httpStatus) || (r.json.ok ? 200 : 500), msg: r.json.msg || null, json: r.json };
  }

  async function actA(b) {
    const id = String(b.id || "").trim();
    if (!/^dl-\d+$/.test(id)) return res(400, { ok: false, code: "bad-field", field: "id" });
    if (!["approve", "close"].includes(b.action)) return res(400, { ok: false, code: "bad-field", field: "action" });
    // ปิดถาวรย้อนไม่ได้ — ต้องผ่านการยืนยันซ้ำของ UI (ด่านฝั่งเซิร์ฟเวอร์อีกชั้น)
    if (b.action === "close" && b.confirm !== true) return res(400, { ok: false, code: "confirm-required", msg: "ปิดถาวรแล้วย้อนไม่ได้ — ต้องกดยืนยันซ้ำ" });
    return withLock(`A ${id}`, async () => {
      // args เป็นอ็อบเจ็กต์เสมอ ไม่ใช่ "k=v" (กันกับดัก parseKv เคส dl-024) · ไม่ส่ง at
      const r = b.action === "approve"
        ? await ledgerCmd("decide", { id, status: "approved", by: BY })
        : await ledgerCmd("close", { id, by: BY, note: "ปิดจาก Owner Desk" });
      if (r.ok) return res(200, { ok: true, id, status: r.json.record ? r.json.record.status : null });
      if (r.down) return res(503, { ok: false, code: "ledger-unavailable", msg: r.msg });
      if (r.httpStatus === 409) {
        const rec = r.json && r.json.record;
        return res(409, { ok: false, code: "already-decided", id, msg: `มีคนตัดสินไปแล้ว: ${rec ? rec.status : "?"} โดย ${rec ? rec.decidedBy || "?" : "?"}` });
      }
      if (r.httpStatus === 404) return res(404, { ok: false, code: "card-gone", id, msg: r.msg });
      return res(r.httpStatus >= 400 ? r.httpStatus : 502, { ok: false, code: "ledger-error", msg: r.msg, raw: r.json || null });
    });
  }

  async function actCard(b) {
    const key = String(b.key || "");
    if (!key) return res(400, { ok: false, code: "bad-field", field: "key" });
    return withLock(key, async () => {
      // 1. snapshot สดใหม่ ไม่เชื่อข้อมูลจาก client
      const snap = await o.snapshot();
      const unavailable = snap.cards.find((c) => c.type === "unavailable" && b.key && c.key === b.key);
      const card = snap.cards.find((c) => c.key === key && c.type !== "unavailable" && c.type !== "A");
      if (!card) {
        if (unavailable) return res(503, { ok: false, code: "source-unavailable", source: unavailable.source, reason: unavailable.reason });
        return res(409, { ok: false, code: "card-gone", key });
      }
      if (card.etag !== b.etag) return res(409, { ok: false, code: "card-changed", key, etag: card.etag, msg: "ข้อมูลการ์ดเปลี่ยนแล้ว — ดูการ์ดใหม่ก่อนกดซ้ำ" });
      // 2. แหล่งที่การ์ดต้องใช้ล่ม (ledger) → 503
      if (!snap.ledgerOk) return res(503, { ok: false, code: "source-unavailable", source: "decision-ledger", reason: snap.ledgerReason });
      if (card.needsConfirm && b.confirm !== true) return res(400, { ok: false, code: "confirm-required", msg: card.confirmText });
      // 3. ค้น ledger ด้วย key ที่ปลั๊กอินสร้างเอง
      const rec = recordOf(snap._ledger, key);
      if (rec && rec.status === "approved") return res(409, { ok: false, code: "already-approved", id: rec.id });
      if (rec && rec.status === "closed-no-repropose") return res(409, { ok: false, code: "closed", id: rec.id });
      if (card.actionable === false) return res(409, { ok: false, code: "card-disabled", msg: card.disabledReason || "ปุ่มปิดอยู่" });
      let id = rec ? rec.id : null;
      // 4. add ผ่าน route จริง (ได้ 400/409 ของจริง ส่งต่อดิบๆ)
      if (!id) {
        const body = { project: card.project || "Owner Desk", title: key, proposedBy: OWNER, evidence: evidenceOf(card), notes: notesOf(card) };
        const r = await o.loop.request("POST", "/plugin/decision-ledger/add", body);
        if (!r.status) return res(503, { ok: false, code: "ledger-unavailable", reason: r.reason });
        if (!(r.status >= 200 && r.status < 300) || !r.json || r.json.ok !== true) return res(r.status >= 400 ? r.status : 502, { ok: false, code: "add-failed", httpStatus: r.status, raw: r.json, msg: r.json && r.json.msg });
        id = r.json.id;
      }
      // 5. decide — ล้มแล้วไม่ rollback (ไม่มีคำสั่งลบ) กดซ้ำจะทำแค่ decide
      const d = await ledgerCmd("decide", { id, status: "approved", by: BY });
      if (!d.ok) return res(502, { ok: false, code: "decide-failed", id, msg: d.msg, httpStatus: d.httpStatus });
      return res(200, { ok: true, id, key, text: "อนุมัติแล้ว รอคนทำ" });
    });
  }

  function evidenceOf(card) {
    if (card.type === "B") {
      const ev = [{ type: "file", ref: card.receipt }];
      if (card.playedArtifact) ev.push({ type: "file", ref: card.playedArtifact });
      return ev;
    }
    return card.evidenceRef ? [card.evidenceRef] : [];
  }

  function notesOf(card) {
    if (card.type === "B") return `เซฟค้าง ${card.pendingText} ครั้ง · played=${card.played === "pass" ? "pass" : card.played === "broken" ? "fail" : card.played}`;
    if (card.type === "C") return `ahead ${card.ahead} → ${card.target}`;
    if (card.sub === "D1") return `bootAt ${card.bootAt} · daemon commit ${card.daemonCommit} · drift ${card.drift}`;
    return `plugins: ${(card.plugins || []).map((p) => `${p.id}:${p.state}`).join(", ")}`;
  }

  // raw body string → {status, body}
  async function handle(raw, headers) {
    const h = headers || {};
    if (String(h["x-bagidea-ui"] || "") !== "1") return res(403, { ok: false, code: "ui-only", msg: "ปุ่มกดได้จากหน้าจอ Owner Desk เท่านั้น (x-bagidea-ui: 1)" });
    let b;
    try { b = JSON.parse(String(raw || "")); } catch { return res(400, { ok: false, code: "bad-json" }); }
    if (!b || typeof b !== "object") return res(400, { ok: false, code: "bad-json" });
    try { return b.type === "A" ? await actA(b) : await actCard(b); }
    catch (e) { return res(500, { ok: false, code: "internal", msg: String((e && e.message) || e) }); }
  }

  return { handle, BY };
}

module.exports = { createAct, BY };
