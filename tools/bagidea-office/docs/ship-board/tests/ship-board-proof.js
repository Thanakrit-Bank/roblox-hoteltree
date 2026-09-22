// tests/ship-board-proof.js — รันซ้ำได้ตลอด ไม่แตะของจริง
//
//   node "tests/ship-board-proof.js"            เทสกับไฟล์ที่ deploy แล้ว (app/plugins/ship-board)
//   node "tests/ship-board-proof.js" --src      เทสกับไฟล์ต้นฉบับในโปรเจกต์ (plugin/)
//
// เทสนี้โหลด index.js จริงด้วย ctx ปลอม + dataDir ชั่วคราวใน os.tmpdir() จึงไม่มีทาง
// ไปเขียนทับ data/ledger.json ของออฟฟิศ. ฝั่ง git มันอ่าน repo จริงแบบ read-only
// (git status/log/rev-parse) ซึ่งไม่เปลี่ยนอะไรใน repo เลย
"use strict";

const fs = require("fs");
const os = require("os");
const path = require("path");
const crypto = require("crypto");
const { execFileSync } = require("child_process");

const PROJECT = path.resolve(__dirname, "..");
const SRC_DIR = path.join(PROJECT, "plugin");
const APP = path.resolve(PROJECT, "..", "..", "..");             // …/app
const DEPLOY_DIR = path.join(APP, "plugins", "ship-board");
const WORKSPACE = path.join(APP, "workspace");

const useSrc = process.argv.includes("--src");
const PLUGIN_DIR = useSrc ? SRC_DIR : DEPLOY_DIR;

let pass = 0, fail = 0;
const T = (name, fn) => {
  try { fn(); pass++; console.log(`  ok   ${name}`); }
  catch (e) { fail++; console.log(`  FAIL ${name}\n       ${e && e.message}`); }
};
const eq = (a, b, m) => { if (a !== b) throw new Error(`${m || ""} ได้ ${JSON.stringify(a)} คาด ${JSON.stringify(b)}`); };
const ok = (v, m) => { if (!v) throw new Error(m || "คาดว่าจริง"); };

const sha = (f) => crypto.createHash("sha256").update(fs.readFileSync(f)).digest("hex");

console.log(`🚢 ship-board proof — ใช้ปลั๊กอินจาก ${PLUGIN_DIR}\n`);

// --- โหลดปลั๊กอินด้วย ctx ปลอม ------------------------------------------------
const indexPath = path.join(PLUGIN_DIR, "index.js");
const mod = require(indexPath);
const I = mod._internals;

function makeCtx(extra) {
  const dataDir = fs.mkdtempSync(path.join(os.tmpdir(), "shipboard-test-"));
  const calls = { feed: [], broadcast: [], log: [] };
  return {
    dataDir,
    pluginDir: PLUGIN_DIR,
    workspace: WORKSPACE,
    manifest: JSON.parse(fs.readFileSync(path.join(PLUGIN_DIR, "plugin.json"), "utf8")),
    log: (m) => calls.log.push(m),
    feed: (l) => calls.feed.push(l),
    broadcast: (e) => calls.broadcast.push(e),
    _calls: calls,
    ...(extra || {}),
  };
}

const call = (api, cmd, args, payload) => {
  let out;
  api.onCommand(cmd, args, (r) => { out = r; }, payload);
  return out;
};

// ===========================================================================
console.log("1) git allowlist — ปลั๊กอินต้องรันได้เฉพาะคำสั่งอ่าน");
T("อนุญาต: status / log / rev-parse / rev-list", () => {
  ok(I.gitAllowed(["status", "--porcelain=v1"]));
  ok(I.gitAllowed(["log", "-1"]));
  ok(I.gitAllowed(["rev-parse", "HEAD"]));
  ok(I.gitAllowed(["rev-list", "--count", "HEAD"]));
  ok(I.gitAllowed(["remote"]));
  ok(I.gitAllowed(["config", "--get", "remote.origin.url"]));
});
T("ห้าม: commit / push / fetch / pull / checkout / reset / clean / publish", () => {
  for (const sub of ["commit", "push", "fetch", "pull", "checkout", "reset", "clean", "merge", "rebase", "tag", "add", "rm", "stash", "gc", "apply", "cherry-pick", "revert", "submodule", "worktree", "branch", "switch", "restore", "am", "filter-branch", "update-ref", "symbolic-ref"]) {
    ok(!I.gitAllowed([sub]), `git ${sub} ต้องถูกปฏิเสธ`);
  }
});
T("ห้ามแอบเขียนผ่านคำสั่งที่อนุญาต (remote add / config --unset)", () => {
  ok(!I.gitAllowed(["remote", "add", "evil", "url"]));
  ok(!I.gitAllowed(["remote", "remove", "origin"]));
  ok(!I.gitAllowed(["config", "--unset", "remote.origin.url"]));
  ok(!I.gitAllowed(["config", "user.email", "x@y"]));
});
T("index.js ไม่มีคำว่า commit/push/publish ในโค้ดที่รันจริง", () => {
  const src = fs.readFileSync(indexPath, "utf8").split("\n")
    .filter((l) => !/^\s*\/\//.test(l)).join("\n");
  for (const bad of [/execFileSync\(\s*["'`]git["'`]\s*,\s*\[\s*["'`]commit/, /["'`]push["'`]\s*[,\]]/, /spawnSync/, /exec\(/]) {
    ok(!bad.test(src), `พบรูปแบบต้องห้าม: ${bad}`);
  }
});

// ===========================================================================
console.log("\n2) parseArgs — note เป็นข้อความอิสระ (ไทย/เว้นวรรค/มี = ข้างใน)");
T("อ่าน place/by/note ครบ", () => {
  const a = I.parseArgs("place=136109169657302 by=oribe-souta note=celebrity option B + GuestAppearance chunk 4");
  eq(a.place, "136109169657302"); eq(a.by, "oribe-souta");
  eq(a.note, "celebrity option B + GuestAppearance chunk 4");
});
T("note ภาษาไทยและมีเครื่องหมาย = ข้างใน", () => {
  const a = I.parseArgs("place=1 by=me note=แก้ห้องสวีท scale=2 แล้วเซฟ");
  eq(a.note, "แก้ห้องสวีท scale=2 แล้วเซฟ"); eq(a.place, "1");
});
T("ไม่มี note ก็ได้ และ quote ถูกถอด", () => {
  eq(I.parseArgs("place=9 by=x").note, "");
  eq(I.parseArgs('place=9 by=x note="มี quote"').note, "มี quote");
});
T("parseWhen รับ 'YYYY-MM-DD HH:MM:SS' แบบเวลาท้องถิ่น", () => {
  eq(I.parseWhen("2026-09-20 20:33:20"), new Date(2026, 8, 20, 20, 33, 20).getTime());
  eq(I.parseWhen("2026-09-20T20:33:20"), new Date(2026, 8, 20, 20, 33, 20).getTime());
  eq(I.parseWhen("2026-09-20"), new Date(2026, 8, 20, 0, 0, 0).getTime(), "วันเปล่า = เที่ยงคืนเวลาเครื่องนี้ ไม่ใช่ UTC");
  eq(I.parseWhen("ไม่ใช่เวลา"), null);
});
T("at= ที่มีช่องว่างระหว่างวันกับเวลา ไม่ถูกตัดขาด", () => {
  eq(I.parseArgs("place=1 by=x at=2026-09-19 08:00:00 note=ย้อนหลัง").at, "2026-09-19T08:00:00");
  eq(I.parseArgs("place=1 by=x at=2026-09-19 08:00:00 note=ย้อนหลัง").note, "ย้อนหลัง");
});
T("placeOk รับเฉพาะเลข place id", () => {
  ok(I.placeOk("136109169657302")); ok(!I.placeOk("abc")); ok(!I.placeOk("")); ok(!I.placeOk("12"));
});

// ===========================================================================
console.log("\n3) การคำนวณของค้าง — save หลัง publish ล่าสุดกี่ครั้ง");
const E = (kind, place, at, by) => ({ id: `${kind}${at}`, kind, place, by: by || "t", note: "", at, atText: I.timeText(at) });
T("ไม่เคย publish → save ทุกครั้งนับเป็นค้าง", () => {
  const s = I.summarize([E("saved", "1", 100), E("saved", "1", 200)]);
  eq(s.places[0].pending, 2); eq(s.pendingSaves, 2); eq(s.pending, true);
  eq(s.places[0].pendingSince.at, 100, "ค้างตั้งแต่ save แรก");
});
T("publish แล้วตัวนับกลับเป็น 0", () => {
  const s = I.summarize([E("saved", "1", 100), E("saved", "1", 200), E("published", "1", 300)]);
  eq(s.places[0].pending, 0); eq(s.pending, false); eq(s.places[0].publishes, 1);
});
T("save หลัง publish นับใหม่", () => {
  const s = I.summarize([E("saved", "1", 100), E("published", "1", 200), E("saved", "1", 300), E("saved", "1", 400)]);
  eq(s.places[0].pending, 2); eq(s.places[0].pendingSince.at, 300);
});
T("save ก่อน publish แต่ใส่เข้ามาทีหลัง (ลำดับสลับ) ก็ยังถูก", () => {
  const s = I.summarize([E("published", "1", 300), E("saved", "1", 100), E("saved", "1", 400)]);
  eq(s.places[0].pending, 1); eq(s.places[0].pendingSince.at, 400);
});
T("หลาย place แยกกันคนละตัวนับ", () => {
  const s = I.summarize([E("saved", "1", 100), E("saved", "2", 150), E("published", "2", 160), E("saved", "1", 200)]);
  eq(s.pendingPlaces, 1); eq(s.pendingSaves, 2);
  eq(s.places.find((p) => p.place === "2").pending, 0);
});
T("สมุดว่าง = ไม่มีของค้าง", () => { const s = I.summarize([]); eq(s.pending, false); eq(s.pendingSaves, 0); });

// ===========================================================================
console.log("\n4) feed บรรทัดเดียว — พูดเมื่อมีของค้างเท่านั้น");
const gitClean = { ok: true, pending: false, branch: "main", dirty: { total: 0, modified: 0, untracked: 0 }, ahead: 0, oldest: null };
const gitDirty = { ok: true, pending: true, branch: "main", dirty: { total: 8, modified: 6, untracked: 2 }, ahead: 0, oldest: { ageSec: 3600 } };
T("สองฝั่งสะอาด → บรรทัด 'ส่งออกครบแล้ว'", () => {
  const l = I.feedLine(gitClean, I.summarize([]));
  ok(/ส่งออกครบแล้ว/.test(l), l); eq(l.split("\n").length, 1);
});
T("ฝั่ง git ค้าง → บอกจำนวนไฟล์ + อายุ", () => {
  const l = I.feedLine(gitDirty, I.summarize([]));
  ok(/8 ไฟล์ค้าง/.test(l), l); ok(/1 ชม\./.test(l), l); eq(l.split("\n").length, 1);
});
T("ฝั่ง Roblox ค้าง → บอก place + จำนวนครั้ง", () => {
  const l = I.feedLine(gitClean, I.summarize([E("saved", "136109169657302", Date.now() - 7200000)]));
  ok(/136109169657302/.test(l), l); ok(/1 ครั้ง/.test(l), l); eq(l.split("\n").length, 1);
});
T("ค้างทั้งสองฝั่ง → บรรทัดเดียวมีทั้งคู่", () => {
  const l = I.feedLine(gitDirty, I.summarize([E("saved", "9", Date.now() - 1000)]));
  ok(/git main/.test(l) && /Roblox place 9/.test(l), l); eq(l.split("\n").length, 1);
});

// ===========================================================================
console.log("\n5) ปลั๊กอินจริง + ledger จริงบนดิสก์ (dataDir ชั่วคราว)");
const ctx = makeCtx();
const api = mod(ctx);

T("seed ติดมาตั้งแต่เปิดครั้งแรก: place 136109169657302 ค้าง 1", () => {
  const led = JSON.parse(fs.readFileSync(path.join(ctx.dataDir, "ledger.json"), "utf8"));
  eq(led.entries.length, 1);
  const e = led.entries[0];
  eq(e.place, "136109169657302"); eq(e.kind, "saved"); eq(e.by, "oribe-souta");
  eq(e.note, "celebrity option B + GuestAppearance chunk 4");
  eq(e.atText, "2026-09-20 20:33:20");
});
T("status: Roblox ค้าง 1 รายการ และ git ค้างจริงตาม repo", () => {
  const s = call(api, "status");
  eq(s.ok, true);
  eq(s.roblox.pendingSaves, 1); eq(s.roblox.pendingPlaces, 1);
  eq(s.roblox.places[0].place, "136109169657302");
  eq(s.roblox.places[0].lastPublish, null, "ยังไม่เคย publish");
  eq(s.git.ok, true); ok(s.git.branch, "ต้องอ่าน branch ได้");
  ok(s.git.head && /^[0-9a-f]{40}$/.test(s.git.head.hash), "ต้องอ่าน commit ล่าสุดได้");
  eq(s.pending, true);
});
T("git: รายการไฟล์ตรงกับ `git status --porcelain` ที่รันเอง", () => {
  const g = call(api, "git", "files=500");
  const real = execFileSync("git", ["--no-pager", "status", "--porcelain=v1", "-z", "--untracked-files=normal"],
    { cwd: g.repo, encoding: "utf8", windowsHide: true }).split("\0").filter(Boolean);
  const realPaths = new Set();
  for (let i = 0; i < real.length; i++) {
    const code = real[i].slice(0, 2);
    if (/[RC]/.test(code)) { realPaths.add(real[i].slice(3)); i++; continue; }
    if (code === "!!") continue;
    realPaths.add(real[i].slice(3));
  }
  eq(g.dirty.total, realPaths.size, "จำนวนไฟล์ค้าง");
  for (const f of g.files) ok(realPaths.has(f.path), `git บอกว่ามี ${f.path} แต่ของจริงไม่มี`);
  eq(g.dirty.modified + g.dirty.untracked, g.dirty.total);
});
T("git: ไฟล์ทุกไฟล์มี mtime และ oldest คือไฟล์ที่ mtime เก่าสุดจริง", () => {
  const g = call(api, "git", "files=500");
  const dated = g.files.filter((f) => f.mtime);
  ok(dated.length > 0, "ต้องมีอย่างน้อยหนึ่งไฟล์ที่ stat ได้");
  const min = Math.min(...dated.map((f) => f.mtime));
  eq(g.oldest.mtime, min, "oldest ต้องเป็น mtime ต่ำสุด");
  ok(g.oldest.ageSec >= 0);
});
T("git: ahead/behind ตรงกับ git rev-list ที่รันเอง (ถ้ามี upstream)", () => {
  const g = call(api, "git", "");
  if (!g.upstream) { ok(g.compareNote, "ไม่มี upstream ต้องบอกเหตุผล"); return; }
  const out = execFileSync("git", ["--no-pager", "rev-list", "--left-right", "--count", `HEAD...${g.upstream}`],
    { cwd: g.repo, encoding: "utf8", windowsHide: true }).trim().split(/\s+/).map(Number);
  eq(g.ahead, out[0]); eq(g.behind, out[1]);
});
T("saved: จดแล้วตัวนับค้างเพิ่ม", () => {
  const r = call(api, "saved", "place=999888777 by=tester note=เทสอัตโนมัติ ห้องน้ำชั้น 2");
  eq(r.ok, true); eq(r.place.pending, 1); eq(r.recorded.note, "เทสอัตโนมัติ ห้องน้ำชั้น 2");
  eq(call(api, "status").roblox.pendingSaves, 2);
});
T("published: ตัวนับของ place นั้นกลับเป็น 0 (place อื่นไม่ขยับ)", () => {
  const r = call(api, "published", "place=999888777 by=tester note=ขึ้นจริงแล้ว");
  eq(r.ok, true); eq(r.place.pending, 0);
  const s = call(api, "status");
  eq(s.roblox.pendingSaves, 1);
  eq(s.roblox.places.find((p) => p.place === "136109169657302").pending, 1);
});
T("saved หลัง published นับใหม่เป็น 1", () => {
  const r = call(api, "saved", "place=999888777 by=tester note=รอบสอง");
  eq(r.place.pending, 1); eq(call(api, "status").roblox.pendingSaves, 2);
});
T("at= ย้อนหลังได้ และเรียงถูกใน history", () => {
  const r = call(api, "saved", "place=555444333 by=tester at=2026-09-19 08:00:00 note=ย้อนหลัง");
  eq(r.ok, true); eq(r.recorded.atText, "2026-09-19 08:00:00");
  const h = call(api, "history", "place=555444333");
  eq(h.matched, 1); eq(h.entries[0].atText, "2026-09-19 08:00:00");
});
T("args ผิด → ปฏิเสธพร้อมบอกเหตุ ไม่เขียนสมุด", () => {
  const before = JSON.parse(fs.readFileSync(path.join(ctx.dataDir, "ledger.json"), "utf8")).entries.length;
  const a = call(api, "saved", "place=abc by=x note=y");
  eq(a.ok, false); ok(/place/.test(a.msg), a.msg);
  const b = call(api, "saved", "place=123456 note=y");
  eq(b.ok, false); ok(/by/.test(b.msg), b.msg);
  const c = call(api, "saved", "place=123456 by=x at=พรุ่งนี้ note=y");
  eq(c.ok, false); ok(/at/.test(c.msg), c.msg);
  eq(JSON.parse(fs.readFileSync(path.join(ctx.dataDir, "ledger.json"), "utf8")).entries.length, before);
});
T("history: limit / kind / place กรองได้", () => {
  eq(call(api, "history", "limit=2").entries.length, 2);
  ok(call(api, "history", "kind=published").entries.every((e) => e.kind === "published"));
  eq(call(api, "history", "place=136109169657302").matched, 1);
});
T("คำสั่งที่ไม่รู้จัก → ตอบชัด ไม่ throw", () => {
  const r = call(api, "publish-now", "");
  eq(r.ok, false); ok(/unknown command/.test(r.msg), r.msg);
});
T("สมุดถูกเขียนแบบ atomic: ไม่มีไฟล์ .tmp ค้าง", () => {
  const left = fs.readdirSync(ctx.dataDir).filter((f) => f.includes(".tmp"));
  eq(left.length, 0, `พบ ${left.join(",")}`);
});

// ===========================================================================
console.log("\n6) boot: โพสต์ feed หนึ่งบรรทัดเมื่อมีของค้าง / เงียบเมื่อไม่มี");
{
  const c1 = makeCtx();
  mod(c1);                                        // factory ตั้ง setTimeout(0) ไว้
  const c2 = makeCtx();
  fs.writeFileSync(path.join(c2.dataDir, "ledger.json"), JSON.stringify({ version: 1, entries: [] }), "utf8");
  mod(c2);
  const done = new Promise((res) => setTimeout(res, 30));
  done.then(() => {
    T("boot กับสมุดที่มีของค้าง → feed 1 บรรทัด ขึ้นต้น [Ship]", () => {
      eq(c1._calls.feed.length, 1, `feed: ${JSON.stringify(c1._calls.feed)}`);
      ok(c1._calls.feed[0].startsWith("[Ship]"), c1._calls.feed[0]);
      eq(c1._calls.feed[0].split("\n").length, 1);
      ok(/136109169657302/.test(c1._calls.feed[0]), "ต้องพูดถึง place ที่ค้าง");
      ok(c1._calls.broadcast.some((b) => b.type === "plugin.event" && b.plugin === "ship-board"), "ต้อง broadcast ด้วย");
    });
    T("boot กับสมุดว่าง: ฝั่ง Roblox ไม่ค้าง — พูดเฉพาะเมื่อฝั่ง git ค้าง", () => {
      const gitPending = call(api, "status").git.pending;
      eq(c2._calls.feed.length, gitPending ? 1 : 0);
      if (gitPending) ok(!/Roblox/.test(c2._calls.feed[0]), c2._calls.feed[0]);
    });

    // =====================================================================
    console.log("\n7) deploy: ไฟล์ที่รันอยู่ตรงกับต้นฉบับในโปรเจกต์");
    T("index.js / panel.html / plugin.json เหมือนกันทุกไบต์", () => {
      if (useSrc) { console.log("       (ข้าม: --src)"); return; }
      for (const f of ["index.js", "panel.html", "plugin.json", path.join("seed", "ledger.seed.json")]) {
        eq(sha(path.join(DEPLOY_DIR, f)), sha(path.join(SRC_DIR, f)), f);
      }
    });
    T("data/ ของจริงไม่ถูกเทสแตะ (สมุดออฟฟิศยังมี seed เดิม)", () => {
      const live = path.join(DEPLOY_DIR, "data", "ledger.json");
      if (!fs.existsSync(live)) { console.log("       (ยังไม่มี data/ledger.json — ปลั๊กอินยังไม่ถูกเรียกในออฟฟิศ)"); return; }
      const led = JSON.parse(fs.readFileSync(live, "utf8"));
      ok(led.entries.some((e) => e.place === "136109169657302" && e.kind === "saved"), "seed ของจริงต้องยังอยู่");
      ok(!led.entries.some((e) => e.by === "tester"), "รายการจากเทสต้องไม่หลุดเข้าสมุดจริง");
    });

    // --- สรุป
    for (const c of [ctx, c1, c2]) { try { fs.rmSync(c.dataDir, { recursive: true, force: true }); } catch {} }
    console.log(`\n${fail ? "❌" : "✅"} ผ่าน ${pass} · ตก ${fail}`);
    process.exit(fail ? 1 : 0);
  });
}
