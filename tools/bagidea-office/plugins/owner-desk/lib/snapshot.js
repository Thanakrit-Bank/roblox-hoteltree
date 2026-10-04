"use strict";
// 📸 snapshot() — อ่านทุกแหล่งขนานกัน แล้วคำนวณเลน 6 ขั้น + การ์ด (สเปก M1 §2, §5.1)
//
// คำนวณใหม่ทุกครั้งที่เปิดจอ/รีเฟรช/กดปุ่ม · แหล่งละ SOURCE_TIMEOUT_MS
// M2-11 cache 2 อย่างเท่านั้น และทั้งคู่ตรวจสดทุกครั้งว่ายังใช้ได้:
//   - ผล ship-board remotes ↔ ลายเซ็น refs ของทุก repo + ไฟล์ของ ship-board (lib/refsig.js)
//     เซ็นไม่ได้แม้ repo เดียว = ไม่ใช้ cache · อายุเกิน REMOTES_CACHE_MAX_MS = อ่านใหม่ · ผลที่ไม่ ok ไม่เก็บ
//   - sha ของไฟล์ปลั๊กอิน (เลน plugins mirror) ↔ size+mtime+ctime ของไฟล์นั้น
//   ship-board git (ไฟล์ค้าง/HEAD) · ledger · history · lag · stale · evidence · log · artifact ไม่ cache
// ไม่เขียนอะไรเลยในไฟล์นี้ (T-12) — มีแต่อ่าน fs + git allowlist + loopback แบบอ่าน
// ห้ามอ่าน atText จากปลั๊กอินไหน (T-14) ใช้ epoch ms อย่างเดียว

const fs = require("fs");
const path = require("path");
const F = require("./facts");
const S = require("./steps");
const { isIgnored } = require("./config");
const { computeMirror, hashPluginFiles } = require("./mirror");
const { buildCards } = require("./cards");
const { repoSig, extraSig } = require("./refsig");

// opts: { cfg, loop, git, evidence (createEvidence), workspace, now, bootAt }
function createSnapshot(opts) {
  const o = opts;
  const cfg = o.cfg;
  const T = cfg.timings;
  const now = o.now || (() => Date.now());
  const workspace = path.resolve(o.workspace);

  // ห่อแหล่งให้ได้ {ok, reason, json, checkedAt} เสมอ ไม่ throw
  async function src(name, fn) {
    let r;
    try { r = await fn(); } catch (e) { r = { ok: false, reason: String((e && e.message) || e) }; }
    const out = { name, ok: !!(r && r.ok), reason: r && r.ok ? null : (r && r.reason) || "error", json: r && r.json, checkedAt: now() };
    if (r && r.cached) out.cached = r.cached;
    return out;
  }

  // ---------------------------------------------------------------- cache ของ ship-board remotes (M2-11)
  const sbDir = path.join(cfg.pluginsDir || path.join(cfg.appRoot || "", "plugins"), "ship-board");
  const sbFiles = [path.join(sbDir, "data", "config.json"), path.join(sbDir, "index.js"), path.join(sbDir, "plugin.json")];
  const remotesCache = { sigs: null, extra: null, json: null, at: 0 };
  const remotesStats = { hit: 0, partial: 0, full: 0 };
  function sigsNow() {
    const sigs = {};
    for (const r of Object.keys(cfg.repos)) { const s = repoSig(cfg.repos[r].path); if (!s) return null; sigs[r] = s; }
    return sigs;
  }
  const clone = (j) => JSON.parse(JSON.stringify(j));
  async function remotesSource() {
    const maxAge = Number(T.REMOTES_CACHE_MAX_MS);
    const useCache = o.remotesCache !== false && Number.isFinite(maxAge) && maxAge > 0;
    // เซ็นก่อนยิง — ref ที่ขยับระหว่างรอคำตอบจะทำให้ลายเซ็นรอบหน้าไม่ตรง แล้วอ่านใหม่เอง
    const sigs = useCache ? sigsNow() : null;
    const extra = sigs ? extraSig(sbFiles) : null;
    const c = remotesCache;
    const t = now();
    const fresh = !!(sigs && c.json && c.extra === extra && t >= c.at && t - c.at <= maxAge);
    if (fresh) {
      const changed = Object.keys(sigs).filter((r) => c.sigs[r] !== sigs[r]);
      if (!changed.length) { remotesStats.hit++; return { ok: true, json: clone(c.json), cached: "hit" }; }
      // บาง repo ขยับ → อ่านเฉพาะ repo นั้นจาก ship-board (remotes repo=<name>) แล้วแทนที่แถวเดิม
      const json = clone(c.json);
      let okAll = Array.isArray(json.repos);
      for (const r of changed) {
        if (!okAll) break;
        const one = await o.loop.source("ship-board", "remotes", `repo=${r}`);
        const rows = one.ok && Array.isArray(one.json.repos) ? one.json.repos : null;
        const row = rows && rows.length === 1 && rows[0] && rows[0].name === r ? rows[0] : null;
        const i = row ? json.repos.findIndex((x) => x && x.name === r) : -1;
        if (!row || i < 0) okAll = false; else json.repos[i] = row;
      }
      if (okAll) {
        json.pendingRepos = json.repos.filter((x) => x && x.ok && x.ship && x.ship.pending).length;
        json.pending = json.pendingRepos > 0;
        c.sigs = sigs; c.json = clone(json); c.at = t;
        remotesStats.partial++;
        return { ok: true, json, cached: `partial:${changed.join(",")}` };
      }
    }
    const r = await o.loop.source("ship-board", "remotes", "");
    remotesStats.full++;
    if (r.ok && sigs) { c.sigs = sigs; c.extra = extra; c.json = clone(r.json); c.at = t; }
    else { c.json = null; }
    return r;
  }

  async function gather() {
    const places = Object.keys(cfg.places);
    const repos = Object.keys(cfg.repos);
    const jobs = {
      ledgerStatus: src("decision-ledger status", () => o.loop.source("decision-ledger", "status", "")),
      ledgerList: src("decision-ledger list", () => o.loop.source("decision-ledger", "list", "")),
      remotes: src("ship-board remotes", remotesSource),
      lag: src("ship-board lag", () => o.loop.source("ship-board", "lag", "")),
      stale: src("stale-guard status", () => o.loop.source("stale-guard", "status", "")),
    };
    for (const p of places) jobs[`history:${p}`] = src("studio-save-guard history", () => o.loop.source("studio-save-guard", "history", `limit=${T.HISTORY_LIMIT} place=${p}`));
    for (const r of repos) jobs[`git:${r}`] = src(`ship-board git repo=${r}`, () => o.loop.source("ship-board", "git", `repo=${r}`));
    const keys = Object.keys(jobs);
    const vals = await Promise.all(keys.map((k) => jobs[k]));
    const out = {};
    keys.forEach((k, i) => { out[k] = vals[i]; });
    // cache ห้ามบัง ship-board ที่ล่มจริง: คำสั่งอื่นของ ship-board รอบเดียวกันล้ม → remotes ล้มด้วยเหตุผลนั้น
    if (out.remotes.cached) {
      const sbDown = keys.find((k) => (k === "lag" || k.startsWith("git:")) && !out[k].ok);
      if (sbDown) { remotesCache.json = null; out.remotes = { name: out.remotes.name, ok: false, reason: out[sbDown].reason, json: null, checkedAt: out.remotes.checkedAt }; }
    }
    const ev = o.evidence.readRows();
    out.evidence = { name: "owner-desk evidence", ok: ev.ok, reason: ev.ok ? null : ev.reason, rows: ev.ok ? ev.rows : [], checkedAt: now() };
    return out;
  }

  // ---------------------------------------------------------------- helpers
  function dirtyCount(gitJson, repo) {
    const files = Array.isArray(gitJson && gitJson.files) ? gitJson.files : [];
    const ign = (cfg.repos[repo] && cfg.repos[repo].ignore) || [];
    const left = files.filter((f) => !isIgnored(f.path, ign));
    return { count: left.length, files: left.map((f) => `${f.code || "?"} ${f.path}`), truncated: Number(gitJson && gitJson.filesTruncated) || 0 };
  }

  function remoteOf(src0, repo) {
    if (!src0.ok) return null;
    const list = Array.isArray(src0.json.repos) ? src0.json.repos : [];
    return list.find((r) => r && r.name === repo) || null;
  }

  // อ่าน log ทั้งไฟล์แล้วหาบรรทัด (ตรวจซ้ำสดของขั้น Published) — อ่านใหม่เฉพาะเมื่อ size/mtime เปลี่ยน
  const logCheckCache = new Map();
  function recheckLogLine(file, line) {
    try {
      const st = fs.statSync(file);
      const sig = `${st.size}:${st.mtimeMs}`;
      const key = `${file}\n${line}`;
      const hit = logCheckCache.get(key);
      if (hit && hit.sig === sig) return hit.result;
      const text = fs.readFileSync(file, "utf8");
      const result = text.split(/\r?\n/).includes(line) ? "ok" : "line-gone";
      logCheckCache.clear();
      logCheckCache.set(key, { sig, result });
      return result;
    } catch (e) { return e && e.code === "ENOENT" ? "file-gone" : `read-error:${e && e.code}`; }
  }

  function recheckArtifact(rel, sha) {
    try {
      const buf = fs.readFileSync(path.resolve(workspace, rel));
      return F.sha256(buf) === sha ? "ok" : "sha-mismatch";
    } catch (e) { return e && e.code === "ENOENT" ? "missing" : `busy:${e && e.code}`; }
  }

  // ---------------------------------------------------------------- Pushed (ใช้ทั้ง 3 เลน)
  async function pushedStep(srcs, repo, hash) {
    const rem = remoteOf(srcs.remotes, repo);
    if (!srcs.remotes.ok) return S.down("Pushed", srcs.remotes.reason, srcs.remotes.checkedAt, "ship-board remotes");
    if (!rem || rem.ok === false || !rem.ship) return S.down("Pushed", "bad-shape", srcs.remotes.checkedAt, "ship-board remotes");
    const ship = rem.ship;
    const st = S.step("Pushed", "done", { checkedAt: srcs.remotes.checkedAt, evidenceAt: Number(ship.repoLastFetchAt) || null, target: ship.target, ahead: ship.ahead, behind: ship.behind });
    if (Number.isFinite(ship.repoLastFetchAt) && now() - ship.repoLastFetchAt > T.BEHIND_NOTE_MS) st.notes.push("ค่า behind อาจเก่า (fetch ล่าสุดเกิน 24 ชม.)");
    if (!ship.target) { st.state = "missing"; st.label = "ไม่มีปลายทางส่งออก (shipTarget)"; return st; }
    if (Number(ship.ahead) > 0) { st.state = "missing"; st.label = `ยังไม่ push: ahead ${ship.ahead} → ${ship.target}`; return st; }
    if (hash) {
      const branch = (cfg.repos[repo] && cfg.repos[repo].branch) || "main";
      const r = await o.git.git(cfg.repos[repo].path, ["merge-base", "--is-ancestor", hash, `refs/remotes/${ship.target}/${branch}`]);
      st.checkedAt = now();
      if (r.down) return S.down("Pushed", `git-${r.reason}`, st.checkedAt, "git");
      if (!r.ok) { st.state = "missing"; st.label = `commit ${hash.slice(0, 7)} ยังไม่อยู่บน ${ship.target}/${branch}`; return st; }
    }
    st.label = `ส่งแล้ว → ${ship.target} (ahead 0, behind ${ship.behind})`;
    return st;
  }

  // ---------------------------------------------------------------- เลน place
  async function placeLane(srcs, place) {
    const pc = cfg.places[place];
    const repo = pc.repo;
    const hist = srcs[`history:${place}`];
    const ev = srcs.evidence;
    const facts = { place, saves: [], lastSave: null, pending: null, truncated: false, lastPub: null, played: "none", lastPlay: null, historyOk: hist.ok, evidenceOk: ev.ok };

    // 1 Saved
    let saved;
    if (!hist.ok) saved = S.down("Saved", hist.reason, hist.checkedAt, "studio-save-guard history");
    else {
      const runs = Array.isArray(hist.json.runs) ? hist.json.runs : null;
      if (!runs) saved = S.down("Saved", "bad-shape", hist.checkedAt, "studio-save-guard history");
      else {
        facts.truncated = runs.length >= T.HISTORY_LIMIT;
        facts.saves = F.provenSaves(runs, place);
        facts.lastSave = F.latest(facts.saves);
        const n = facts.saves.length;
        const shown = facts.truncated ? `≥${n}` : `${n}`;
        saved = facts.lastSave
          ? S.step("Saved", "done", { checkedAt: hist.checkedAt, evidenceAt: facts.lastSave.savedAt, label: `เซฟที่พิสูจน์แล้ว ${shown} ครั้ง · ล่าสุด ${facts.lastSave.id}`, count: n, countText: shown, truncated: facts.truncated, saveRunId: facts.lastSave.id, savedLine: facts.lastSave.savedLine })
          : S.step("Saved", "missing", { checkedAt: hist.checkedAt, label: "ยังไม่มีเซฟที่พิสูจน์แล้ว", count: 0, countText: shown, truncated: facts.truncated });
      }
    }
    saved.stale = S.isStale(saved.checkedAt, now(), T.LIVE_STALE_MS);

    // 2 Played
    let played;
    if (!ev.ok) played = S.down("Played", ev.reason, ev.checkedAt, "owner-desk evidence");
    else {
      const plays = ev.rows.filter((r) => r.kind === "played" && String(r.place) === place).sort((a, b) => a.receivedAt - b.receivedAt);
      const lp = F.latest(plays);
      facts.lastPlay = lp;
      if (!lp) played = S.step("Played", "missing", { checkedAt: ev.checkedAt, label: "ยังไม่มีหลักฐาน" });
      else {
        played = S.step("Played", "done", { checkedAt: ev.checkedAt, evidenceAt: lp.endedAt, evId: lp.evId, result: lp.result, passed: lp.passed, total: lp.total, artifact: lp.artifact, saveRunId: lp.saveRunId });
        const chk = recheckArtifact(lp.artifact, lp.artifactSha256);
        if (chk === "missing" || chk === "sha-mismatch") { played.state = "error"; played.label = `หลักฐานเสีย (${chk === "missing" ? "ไฟล์ artifact หาย" : "sha256 ไม่ตรง"})`; facts.played = "broken"; }
        else if (lp.result === "fail") { played.state = "error"; played.label = `เล่นเทสไม่ผ่าน ${lp.passed}/${lp.total}`; facts.played = "fail"; }
        else if (facts.lastSave && lp.saveRunId !== facts.lastSave.id) {
          const base = facts.saves.find((s) => s.id === lp.saveRunId);
          const n = base ? facts.saves.filter((s) => s.savedAt > base.savedAt).length : null;
          played.state = "missing"; played.label = `เล่นบนเซฟเก่า (${n == null ? "?" : n} เซฟก่อนล่าสุด)`; facts.played = "older-save";
        } else { played.label = `ผ่าน ${lp.passed}/${lp.total} @ ${lp.saveRunId}`; facts.played = "pass"; }
        if (chk.startsWith("busy:")) { played.warn = true; played.notes.push(`ตรวจ artifact ซ้ำไม่ได้ (${chk.slice(5)})`); }
      }
    }

    // 3 Published
    let published;
    if (!ev.ok) published = S.down("Published", ev.reason, ev.checkedAt, "owner-desk evidence");
    else {
      const pubs = F.publishesOf(ev.rows, place);
      const lp = F.latest(pubs);
      facts.lastPub = lp;
      if (!lp) published = S.step("Published", "missing", { checkedAt: ev.checkedAt, label: "ยังไม่มีจุดตั้งต้น publish (รัน baseline)" });
      else {
        published = S.step("Published", "done", { checkedAt: ev.checkedAt, evidenceAt: lp.lineAt, evId: lp.evId, baseline: !!lp.baseline, corroborated: !!lp.corroborated, label: lp.baseline ? "จุดตั้งต้น (publish เก่า)" : `publish ${lp.version ? `v${lp.version.value} (agent-reported)` : ""}`.trim() });
        const chk = recheckLogLine(lp.logFile, lp.publishedLine);
        if (chk === "file-gone") published.notes.push("log ถูกลบไปแล้ว พิสูจน์ซ้ำไม่ได้");
        else if (chk === "line-gone") { published.state = "error"; published.label = "บรรทัด Published หายจาก log ที่ยังอยู่"; }
        else if (chk !== "ok") { published.warn = true; published.notes.push(`ตรวจ log ซ้ำไม่ได้ (${chk})`); }
        if (hist.ok && facts.lastSave) {
          const pend = facts.saves.filter((s) => s.savedAt > lp.lineAt);
          facts.pending = pend;
          if (pend.length) { published.warn = true; published.notes.push(`เซฟค้าง ${facts.truncated ? "≥" : ""}${pend.length} ครั้งหลัง publish นี้`); }
        }
      }
    }

    // 4 Committed (repo ของ place)
    const committed = await placeCommitted(srcs, place, repo, facts);
    committed.stale = S.isStale(committed.checkedAt, now(), T.LIVE_STALE_MS);
    const gsrc = srcs[`git:${repo}`];
    const head = gsrc.ok && gsrc.json.head ? gsrc.json.head.hash : null;
    const pushed = await pushedStep(srcs, repo, committed.state === "done" ? committed.hash : head);
    pushed.stale = S.isStale(pushed.checkedAt, now(), T.LIVE_STALE_MS);

    const steps = S.gate([saved, played, published, committed, pushed, S.na("Restarted")]);
    return { lane: { id: `place:${place}`, kind: "place", title: `Place ${place}`, label: pc.label || place, steps }, facts };
  }

  async function placeCommitted(srcs, place, repo, facts) {
    const gsrc = srcs[`git:${repo}`];
    const ev = srcs.evidence;
    if (!gsrc.ok) return S.down("Committed", gsrc.reason, gsrc.checkedAt, `ship-board git repo=${repo}`);
    if (!ev.ok) return S.down("Committed", ev.reason, ev.checkedAt, "owner-desk evidence");
    const dirty = dirtyCount(gsrc.json, repo);
    const binds = ev.rows.filter((r) => r.kind === "committed" && r.repo === repo && String(r.place) === place).sort((a, b) => a.receivedAt - b.receivedAt);
    // มีเซฟหลัง publish ล่าสุด → ผูกด้วย publishedId ไม่พอ (เซฟ Studio ไม่ทำให้ git dirty) ต้องเป็น saveRunId ของเซฟล่าสุด
    const savedAfterPub = !!(facts.lastPub && facts.lastSave && facts.lastSave.savedAt > facts.lastPub.lineAt);
    const wanted = binds.filter((r) => (!savedAfterPub && facts.lastPub && r.covers.publishedId === facts.lastPub.evId) || (facts.lastSave && r.covers.saveRunId === facts.lastSave.id));
    const b = F.latest(wanted);
    const st = S.step("Committed", "done", { checkedAt: gsrc.checkedAt, repo, dirty: dirty.count, dirtyFiles: dirty.files });
    if (!b) {
      st.state = "missing";
      const pubOnly = savedAfterPub && binds.some((r) => r.covers.publishedId === facts.lastPub.evId);
      st.label = pubOnly ? "commit ผูกกับ publish แต่มีเซฟใหม่หลังนั้น — ผูกด้วย saveRunId ล่าสุด"
        : binds.length ? "commit ที่ผูกไว้เป็นของ publish/เซฟเก่า" : "ยังไม่ผูก commit กับเซฟ/publish";
      if (dirty.count) st.notes.push(`ไฟล์ค้าง ${dirty.count}`);
      return st;
    }
    st.hash = b.hash;
    const cwd = cfg.repos[repo].path;
    const e1 = await o.git.git(cwd, ["cat-file", "-e", `${b.hash}^{commit}`]);
    if (e1.down) return S.down("Committed", `git-${e1.reason}`, now(), "git");
    if (!e1.ok) { st.state = "error"; st.label = `commit หาย: ${b.hash.slice(0, 7)}`; st.checkedAt = now(); return st; }
    const e2 = await o.git.git(cwd, ["merge-base", "--is-ancestor", b.hash, "HEAD"]);
    if (e2.down) return S.down("Committed", `git-${e2.reason}`, now(), "git");
    if (!e2.ok) { st.state = "error"; st.label = `commit ไม่อยู่ใน HEAD: ${b.hash.slice(0, 7)}`; st.checkedAt = now(); return st; }
    const e3 = await o.git.git(cwd, ["log", "-1", "--format=%H%x1f%cI", b.hash]);
    if (e3.down) return S.down("Committed", `git-${e3.reason}`, now(), "git");
    const info = e3.ok ? o.git.parseLog(e3.stdout) : null;
    st.checkedAt = now();
    if (!info) return S.down("Committed", "git-log-unparseable", st.checkedAt, "git");
    st.evidenceAt = info.at;
    if (Number.isFinite(b.refSavedAt) && info.at < b.refSavedAt) { st.state = "error"; st.label = "commit เก่ากว่าเซฟที่อ้าง"; return st; }
    if (dirty.count) { st.state = "missing"; st.label = `ผูก ${b.hash.slice(0, 7)} แล้ว แต่ไฟล์ค้าง ${dirty.count}`; return st; }
    st.label = `${b.hash.slice(0, 7)} อยู่ใน HEAD`;
    return st;
  }

  // ---------------------------------------------------------------- เลน daemon
  async function daemonLane(srcs, pre) {
    const repo = cfg.daemonRepo || "app";
    const gsrc = srcs[`git:${repo}`];
    let committed;
    if (!gsrc.ok) committed = S.down("Committed", gsrc.reason, gsrc.checkedAt, `ship-board git repo=${repo}`);
    else {
      const d = dirtyCount(gsrc.json, repo);
      const head = gsrc.json.head || {};
      committed = S.step("Committed", d.count ? "missing" : "done", { checkedAt: gsrc.checkedAt, evidenceAt: Number(head.at) || null, hash: head.hash || null, dirty: d.count, dirtyFiles: d.files, label: d.count ? `ไฟล์ค้าง ${d.count}: ${d.files.slice(0, 3).join(", ")}` : `HEAD ${String(head.short || "").trim()}` });
    }
    committed.stale = S.isStale(committed.checkedAt, now(), T.LIVE_STALE_MS);
    const head = gsrc.ok && gsrc.json.head ? gsrc.json.head.hash : null;
    const pushed = await pushedStep(srcs, repo, head);
    pushed.stale = S.isStale(pushed.checkedAt, now(), T.LIVE_STALE_MS);

    // 6 Daemon restarted
    const facts = { restartNeeded: null, daemonCommit: null, drift: null };
    let restarted;
    const lg = await (pre && pre.daemonLog ? pre.daemonLog : o.git.git(cfg.repos[repo].path, ["log", "-1", "--format=%H%x1f%cI", "--", "daemon/"]));
    const lgAt = now();
    const info = lg.ok ? o.git.parseLog(lg.stdout) : null;
    if (lg.down || !info) restarted = S.down("Restarted", lg.down ? `git-${lg.reason}` : "git-log-unparseable", lgAt, "git");
    else {
      facts.daemonCommit = info;
      const bootAt = o.bootAt;
      restarted = S.step("Restarted", "done", { checkedAt: lgAt, evidenceAt: bootAt, bootAt, daemonCommit: info.hash, daemonCommitAt: info.at });
      const timeOk = bootAt > info.at;
      const sg = srcs.stale;
      let drift = null;
      if (!sg.ok) { restarted.warn = true; restarted.notes.push(`drift ตรวจไม่ได้ (${sg.reason})`); }
      else {
        const zones = sg.json.zones || {};
        drift = zones.core ? Number(zones.core.driftedCount) || 0 : null;
        const sgAt = typeof sg.json.lastCheckAt === "number" ? sg.json.lastCheckAt : Date.parse(sg.json.lastCheckAt || "");
        const lim = (Number(sg.json.intervalMs) || 300000) * (T.DRIFT_STALE_FACTOR || 2);
        if (drift == null) { restarted.warn = true; restarted.notes.push("drift ตรวจไม่ได้ (ไม่มีโซน core)"); }
        if (!Number.isFinite(sgAt) || now() - sgAt > lim) { restarted.warn = true; restarted.notes.push("drift ตรวจไม่ได้/เก่า"); restarted.driftStale = true; }
      }
      facts.drift = drift;
      facts.restartNeeded = !timeOk || drift > 0;
      if (!timeOk) { restarted.state = "missing"; restarted.label = `ต้อง restart: commit daemon/ ${info.hash.slice(0, 7)} ใหม่กว่า boot`; }
      else if (drift > 0) { restarted.state = "missing"; restarted.label = `ต้อง restart: core drift ${drift}`; }
      else restarted.label = "boot ใหม่กว่า commit daemon/ ล่าสุด";
    }
    const steps = S.gate([S.na("Saved"), S.na("Played"), S.na("Published"), committed, pushed, restarted]);
    return { lane: { id: "daemon", kind: "daemon", title: `Office daemon (${repo})`, steps }, facts };
  }

  // ---------------------------------------------------------------- เลน plugins
  const hashCache = new Map();
  function mirrorOpts() { return { git: o.git, repoPath: cfg.repos[cfg.mirror.repo].path, pluginsDir: cfg.pluginsDir, mirror: cfg.mirror, cache: o.hashCache === false ? null : hashCache }; }

  async function pluginsLane(srcs, pre) {
    const repo = cfg.mirror.repo;
    const mir = await computeMirror({ ...mirrorOpts(), prehashed: pre && pre.hashes });
    const mAt = now();
    let committed;
    if (!mir.ok) committed = S.down("Committed", mir.reason, mAt, "mirror (git)");
    else {
      const c = mir.counts;
      committed = S.step("Committed", c.mismatch || c["no-mirror"] ? "missing" : "done", { checkedAt: mAt, evidenceAt: mAt, mirror: mir.plugins, counts: c, label: `ตรง ${c.match} · ไม่ตรง ${c.mismatch} · ไม่มี mirror ${c["no-mirror"]}` });
    }
    const gsrc = srcs[`git:${repo}`];
    const head = gsrc.ok && gsrc.json.head ? gsrc.json.head.hash : null;
    const pushed = await pushedStep(srcs, repo, head);

    // Plugin reloaded
    const facts = { bad: [], lagOk: srcs.lag.ok };
    let reloaded;
    const lag = srcs.lag;
    if (!lag.ok || !Array.isArray(lag.json.plugins)) reloaded = S.down("Restarted", lag.ok ? "bad-shape" : lag.reason, lag.checkedAt, "ship-board lag");
    else {
      const BAD = ["lagging", "version-mismatch", "not-loaded"];
      const WARN = ["future-mtime", "unknown-loaded"];
      const bad = lag.json.plugins.filter((p) => BAD.includes(p.state));
      const warn = lag.json.plugins.filter((p) => WARN.includes(p.state));
      reloaded = S.step("Restarted", "done", { checkedAt: lag.checkedAt, evidenceAt: Number(lag.json.loadedAt) || null, label: "ปลั๊กอินทุกตัวโหลดตรงดิสก์", lagging: bad.map((p) => `${p.id}:${p.state}`) });
      facts.bad = bad;
      facts.maxMtime = Math.max(0, ...bad.flatMap((p) => (Array.isArray(p.newer) ? p.newer : []).map((n) => Number(n && n.mtime) || 0)));
      if (warn.length) { reloaded.warn = true; reloaded.notes.push(`ป้ายส้ม: ${warn.map((p) => `${p.id}:${p.state}`).join(", ")}`); }
      const sg = srcs.stale;
      if (!sg.ok) { reloaded.warn = true; reloaded.notes.push(`drift ตรวจไม่ได้ (${sg.reason})`); }
      else {
        const zones = sg.json.zones || {};
        const drifted = Object.keys(zones).filter((z) => z.startsWith("plugin:") && Number(zones[z].driftedCount) > 0);
        facts.drifted = drifted;
        const sgAt = typeof sg.json.lastCheckAt === "number" ? sg.json.lastCheckAt : Date.parse(sg.json.lastCheckAt || "");
        const lim = (Number(sg.json.intervalMs) || 300000) * (T.DRIFT_STALE_FACTOR || 2);
        if (!Number.isFinite(sgAt) || now() - sgAt > lim) { reloaded.warn = true; reloaded.notes.push("drift ตรวจไม่ได้/เก่า"); reloaded.driftStale = true; }
        if (drifted.length) { reloaded.state = "missing"; reloaded.label = `drift: ${drifted.join(", ")}`; }
      }
      if (bad.length) { reloaded.state = "missing"; reloaded.label = `ต้อง reload: ${bad.map((p) => `${p.id}(${p.state})`).join(", ")}`; }
    }
    reloaded.stale = S.isStale(reloaded.checkedAt, now(), T.LIVE_STALE_MS);
    reloaded.step = "Restarted";
    reloaded.title = "Plugin reloaded";
    const steps = S.gate([S.na("Saved"), S.na("Played"), S.na("Published"), committed, pushed, reloaded]);
    return { lane: { id: "plugins", kind: "plugins", title: "Office plugins (mirror ใน hoteltree)", steps }, facts };
  }

  // ---------------------------------------------------------------- entry
  async function snapshot() {
    const startedAt = now();
    // M2-11: ยิงแหล่งสดออกไปก่อน แล้วเริ่ม git ที่ไม่ขึ้นกับแหล่งสด (hash-object ของ mirror, log -- daemon/)
    // child process วิ่งต่อได้แม้ event loop ถูก ship-board (execFileSync) บล็อก — ls-tree ยังรันที่เดิมในเลน plugins
    const gathering = gather();
    const pre = {
      hashes: hashPluginFiles({ ...mirrorOpts(), extraMs: T.SOURCE_TIMEOUT_MS }),
      daemonLog: o.git.git(cfg.repos[cfg.daemonRepo || "app"].path, ["log", "-1", "--format=%H%x1f%cI", "--", "daemon/"], T.SOURCE_TIMEOUT_MS),
    };
    const srcs = await gathering;
    // เลนไม่แชร์สถานะที่เขียนกัน → รอ git ของแต่ละเลนขนานกันได้ ลำดับใน lanes คงเดิม
    const places = Object.keys(cfg.places);
    const [placeRes, d, pl] = await Promise.all([Promise.all(places.map((p) => placeLane(srcs, p))), daemonLane(srcs, pre), pluginsLane(srcs, pre)]);
    const lanes = [];
    const placeFacts = {};
    places.forEach((p, i) => { lanes.push(placeRes[i].lane); placeFacts[p] = placeRes[i].facts; });
    lanes.push(d.lane, pl.lane);
    const at = now();
    for (const lane of lanes) for (const s of lane.steps) {
      if (s.state !== "n/a" && !s.stale) s.stale = S.isStale(s.checkedAt, at, T.LIVE_STALE_MS);
      s.tone = S.toneOf(s);
    }
    const cards = buildCards({ cfg, srcs, lanes, placeFacts, daemon: d, plugins: pl, receiptsDir: cfg.receiptsDir, now: at });
    const sources = {};
    for (const k of Object.keys(srcs)) sources[k] = { name: srcs[k].name, ok: srcs[k].ok, reason: srcs[k].reason, checkedAt: srcs[k].checkedAt, stale: S.isStale(srcs[k].checkedAt, at, T.LIVE_STALE_MS), ...(srcs[k].cached ? { cached: srcs[k].cached } : {}) };
    return { ok: true, startedAt, checkedAt: at, bootAt: o.bootAt, timings: T, lanes, ...cards, sources, _ledger: srcs.ledgerList.ok ? srcs.ledgerList.json.records : null };
  }

  return { snapshot, gather, _remotesCache: remotesCache, _remotesStats: remotesStats, _hashCache: hashCache };
}

module.exports = { createSnapshot };
