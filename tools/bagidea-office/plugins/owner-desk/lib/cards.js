"use strict";
// 🃏 คอลัมน์ "ต้องใช้มือคุณ" (สเปก M1 §5) — คำนวณจากผลของ snapshot เท่านั้น ไม่มี I/O
// นอกจาก fs.existsSync ของใบรับเซฟ (อ่านอย่างเดียว)
//
// การ์ด B/C/D หายเพราะข้อเท็จจริงเปลี่ยน ไม่ใช่เพราะกดปุ่ม (§0 ข้อ 4)
// แหล่งล่ม → การ์ด "ตรวจไม่ได้" ไม่ใช่ซ่อน (§2.3 ข้อ 3)

const fs = require("fs");
const path = require("path");
const F = require("./facts");

const OWNER = "owner-desk";

function idNum(id) { const m = /(\d+)/.exec(String(id || "")); return m ? Number(m[1]) : Infinity; }

function unavailableCard(forType, source, reason, extra) {
  return { type: "unavailable", for: forType, key: `unavailable:${forType}:${source}`, source, reason: reason || "unknown", title: `ตรวจไม่ได้: ${source} (${reason || "unknown"})`, actionable: false, ...(extra || {}) };
}

// record ของ Owner Desk ที่ title === key (ค้นด้วย key ที่ปลั๊กอินสร้างเอง §5.6 ข้อ 3)
function recordOf(records, key) {
  if (!records) return null;
  const hits = records.filter((r) => r.proposedBy === OWNER && r.title === key);
  return hits.find((r) => r.status === "approved") || hits.find((r) => r.status === "pending-ceo") || hits.find((r) => r.status === "closed-no-repropose") || null;
}

function approvalState(rec) {
  if (!rec) return null;
  return { id: rec.id, status: rec.status, decidedBy: rec.decidedBy || null, decidedAt: rec.decidedAt || null, decidedAtMs: typeof rec.decidedAtMs === "number" ? rec.decidedAtMs : null,
    text: rec.status === "approved" ? "อนุมัติแล้ว รอคนทำ" : rec.status === "pending-ceo" ? "เข้า ledger แล้วแต่ยังไม่ได้ decide (กดอีกครั้งเพื่อ decide)" : "ปิดถาวรแล้ว" };
}

// opts: { cfg, srcs, lanes, placeFacts, daemon, plugins, receiptsDir, now }
function buildCards(opts) {
  const { cfg, srcs, placeFacts } = opts;
  const ledgerOk = srcs.ledgerStatus.ok && srcs.ledgerList.ok && Array.isArray(srcs.ledgerList.json.records);
  const records = ledgerOk ? srcs.ledgerList.json.records : null;
  const ledgerReason = !srcs.ledgerStatus.ok ? srcs.ledgerStatus.reason : !srcs.ledgerList.ok ? srcs.ledgerList.reason : ledgerOk ? null : "bad-shape";
  const ledgerCheckedAt = Math.min(srcs.ledgerStatus.checkedAt, srcs.ledgerList.checkedAt);
  const cards = [];

  // ปุ่มทุกใบปิดเมื่อ ledger ล่ม (§2.3 ข้อ 5) — ใส่ disabledReason ร่วมกัน
  const finish = (c) => {
    c.approval = approvalState(recordOf(records, c.key));
    if (!ledgerOk) { c.actionable = false; c.disabledReason = `decision-ledger ตรวจไม่ได้ (${ledgerReason})`; }
    else if (c.approval && c.approval.status !== "pending-ceo") { c.actionable = false; c.disabledReason = c.approval.text; }
    else if (c.actionable !== false) c.actionable = true;
    c.etag = F.etagOf(c.facts);
    return c;
  };

  // ---------------- B: รอ publish (ต่อ place)
  for (const place of Object.keys(cfg.places)) {
    const f = placeFacts[place];
    const hist = srcs[`history:${place}`];
    if (!hist.ok) { cards.push(unavailableCard("B", "studio-save-guard history", hist.reason, { place })); continue; }
    if (!srcs.evidence.ok) { cards.push(unavailableCard("B", "owner-desk evidence", srcs.evidence.reason, { place })); continue; }
    if (!f.lastPub) { cards.push(unavailableCard("B", "ยังไม่มีจุดตั้งต้น publish (รัน baseline)", "no-baseline", { place })); continue; }
    const pend = f.pending || [];
    if (!pend.length || !f.lastSave) continue;
    const last = f.lastSave;
    const key = `Publish place ${place} @ ${last.id}`;
    const receipt = path.join(opts.receiptsDir, `save-${last.id}.json`);
    const hasReceipt = fs.existsSync(receipt);
    const lp = f.lastPlay;
    const c = {
      type: "B", key, place, project: cfg.places[place].project || "", saveRunId: last.id,
      pending: pend.length, pendingText: `${f.truncated ? "≥" : ""}${pend.length}`, evidenceAt: last.savedAt, savedLine: last.savedLine,
      played: f.played, playedText: { pass: `pass @ ${lp && lp.saveRunId}`, fail: "fail", "older-save": "เล่นบนเซฟเก่า", none: "ยังไม่มีหลักฐาน", broken: "หลักฐานเสีย" }[f.played],
      playedCounts: lp ? { passed: lp.passed, total: lp.total } : null, playedArtifact: lp ? lp.artifact : null,
      needsConfirm: f.played !== "pass", confirmText: "ยังไม่มีผลเล่นเทสผ่านบนเซฟล่าสุด — อนุมัติ publish ต่อไป?",
      receipt: `projects/Owner Desk _ปลั๊กอิน_/receipts/save-${last.id}.json`,
      facts: { key, pending: pend.map((s) => s.id), lastSavedAt: last.savedAt, played: f.played, playEv: lp ? lp.evId : null, lastPub: f.lastPub.evId },
    };
    if (!hasReceipt) { c.actionable = false; c.disabledReason = "ใบรับหลักฐานยังไม่ถูกเขียน (รอ ≤ 5 นาที)"; }
    // อนุมัติเก่าที่ครอบคลุมเซฟก่อนหน้า (key เปลี่ยนเมื่อมีเซฟใหม่)
    if (records) {
      const prefix = `Publish place ${place} @ `;
      const older = records.filter((r) => r.proposedBy === OWNER && r.status === "approved" && r.title.startsWith(prefix) && r.title !== key);
      const covered = older.map((r) => ({ r, s: f.saves.find((x) => x.id === r.title.slice(prefix.length)) })).filter((x) => x.s).sort((a, b) => b.s.savedAt - a.s.savedAt)[0];
      if (covered) c.olderApproval = { id: covered.r.id, saveRunId: covered.s.id, decidedAt: covered.r.decidedAt, decidedAtMs: covered.r.decidedAtMs || null, newerSaves: f.saves.filter((x) => x.savedAt > covered.s.savedAt).length };
    }
    cards.push(finish(c));
  }

  // ---------------- C: รอ push (ต่อ repo ที่มี shipTarget)
  for (const repo of Object.keys(cfg.repos)) {
    if (!cfg.repos[repo].shipTarget) continue;
    if (!srcs.remotes.ok) { cards.push(unavailableCard("C", "ship-board remotes", srcs.remotes.reason, { repo })); continue; }
    const rem = (srcs.remotes.json.repos || []).find((r) => r && r.name === repo);
    if (!rem || rem.ok === false || !rem.ship) { cards.push(unavailableCard("C", "ship-board remotes", "bad-shape", { repo })); continue; }
    const target = (rem.remotes || []).find((x) => x.name === rem.ship.target);
    if (!rem.ship.target || (target && target.push === "denied")) continue;
    if (!(Number(rem.ship.ahead) > 0)) continue;
    const g = srcs[`git:${repo}`];
    if (!g || !g.ok || !g.json.head || !g.json.head.hash) { cards.push(unavailableCard("C", `ship-board git repo=${repo}`, g ? g.reason || "bad-shape" : "no-source", { repo })); continue; }
    const head = g.json.head;
    const key = `Push ${repo} @ ${head.hash.slice(0, 12)} -> ${rem.ship.target}`;
    cards.push(finish({
      type: "C", key, repo, project: repo === "app" ? "Office" : (Object.values(cfg.places).find((p) => p.repo === repo) || {}).project || repo,
      ahead: rem.ship.ahead, target: rem.ship.target, head: head.hash, subject: head.subject || "", evidenceAt: Number(head.at) || null,
      repoLastFetchAt: rem.ship.repoLastFetchAt || null, behindMayBeOld: Number.isFinite(rem.ship.repoLastFetchAt) && opts.now - rem.ship.repoLastFetchAt > cfg.timings.BEHIND_NOTE_MS,
      evidenceRef: { type: "commit", ref: `${repo}@${head.hash}` },
      facts: { key, ahead: rem.ship.ahead, head: head.hash },
    }));
  }

  // ---------------- D1: restart daemon / D2: reload plugins
  const dl = opts.daemon.lane.steps.find((s) => s.step === "Restarted");
  if (dl.state === "unavailable") cards.push(unavailableCard("D", dl.source || "git", dl.reason));
  else if (opts.daemon.facts.restartNeeded) {
    const fc = opts.daemon.facts;
    const key = `Restart daemon @ ${fc.daemonCommit.hash} d${fc.drift == null ? "?" : fc.drift}`;
    cards.push(finish({ type: "D", sub: "D1", key, project: "Office", bootAt: dl.bootAt, daemonCommit: fc.daemonCommit.hash, daemonCommitAt: fc.daemonCommit.at, drift: fc.drift, evidenceAt: dl.bootAt,
      evidenceRef: { type: "commit", ref: `app@${fc.daemonCommit.hash}` }, facts: { key, bootAt: dl.bootAt, at: fc.daemonCommit.at, drift: fc.drift } }));
  }
  const pl = opts.plugins.lane.steps.find((s) => s.step === "Restarted");
  if (pl.state === "unavailable") cards.push(unavailableCard("D", pl.source || "ship-board lag", pl.reason));
  else if (opts.plugins.facts.bad && opts.plugins.facts.bad.length) {
    const ids = opts.plugins.facts.bad.map((p) => p.id);
    const shown = ids.slice(0, 3).join(",") + (ids.length > 3 ? ` +${ids.length - 3}` : "");
    const key = `Reload plugins ${shown} @ ${opts.plugins.facts.maxMtime || 0}`;
    const g = srcs[`git:${cfg.mirror.repo}`];
    const head = g && g.ok && g.json.head ? g.json.head.hash : null;
    const c = { type: "D", sub: "D2", key, project: "Office", plugins: opts.plugins.facts.bad.map((p) => ({ id: p.id, state: p.state, action: p.action || null })), evidenceAt: pl.evidenceAt,
      evidenceRef: head ? { type: "commit", ref: `${cfg.mirror.repo}@${head}` } : null, facts: { key, ids } };
    if (!head) { c.actionable = false; c.disabledReason = "ไม่มี evidence ที่เปิดได้"; }
    cards.push(finish(c));
  }

  // ---------------- A: เรื่องรอ CEO
  const liveKeys = new Set(cards.filter((c) => c.type !== "unavailable").map((c) => c.key));
  let noPending = false;
  if (!ledgerOk) cards.unshift(unavailableCard("A", "decision-ledger", ledgerReason));
  else {
    const pending = records.filter((r) => r.status === "pending-ceo").filter((r) => !(r.proposedBy === OWNER && liveKeys.has(r.title)));
    pending.sort((a, b) => {
      const pa = typeof a.proposedAt === "number", pb = typeof b.proposedAt === "number";
      if (pa && pb) return a.proposedAt - b.proposedAt || idNum(a.id) - idNum(b.id);
      if (pa !== pb) return pa ? -1 : 1;
      return idNum(a.id) - idNum(b.id);
    });
    const aCards = pending.map((r) => ({
      type: "A", key: `A ${r.id}`, id: r.id, project: r.project, title: r.title, notes: r.notes || "", evidence: r.evidence || [],
      proposedBy: r.proposedBy, proposedAt: typeof r.proposedAt === "number" ? r.proposedAt : null,
      proposedText: typeof r.proposedAt === "number" ? null : "ไม่ทราบวันเสนอ",
      orphan: r.proposedBy === OWNER, orphanText: r.proposedBy === OWNER ? "จาก Owner Desk (หมดอายุแล้ว)" : null,
      evidenceAt: ledgerCheckedAt, actionable: true, actions: ["approve", "close"],
      facts: { id: r.id, status: r.status },
    }));
    for (const c of aCards) c.etag = F.etagOf(c.facts);
    // "ไม่มีเรื่องค้าง" ขึ้นได้เมื่อ status ตอบ ok + pending ว่าง (+ สดภายใน LIVE_STALE_MS — panel ตรวจซ้ำ)
    const stPending = Array.isArray(srcs.ledgerStatus.json.pending) ? srcs.ledgerStatus.json.pending : null;
    noPending = !!stPending && stPending.length === 0 && aCards.length === 0 && opts.now - ledgerCheckedAt <= cfg.timings.LIVE_STALE_MS;
    cards.unshift(...aCards);
  }
  return { cards, ledgerOk, ledgerReason, ledgerCheckedAt, noPending };
}

module.exports = { buildCards, recordOf, OWNER };
