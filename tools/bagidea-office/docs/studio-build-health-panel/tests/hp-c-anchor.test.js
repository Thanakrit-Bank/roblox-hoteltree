// 🩺 C. ควร anchor แต่ไม่ anchor (spec §2) — test-plan §C
// กติกาที่ CEO ยืนยัน 2026-09-21 มี 4 หมวดเท่านั้น และ HumanoidRootPart ไม่เคยถูกยกเว้น
"use strict";

const test = require("node:test");
const assert = require("node:assert");
const path = require("node:path");
const fs = require("node:fs");

const { PLUGIN_DIR, CONFIG_DIR, fixtureB, shippedAnchorExclude } = require("./fixtures");
const { analyze, findUnanchored } = require(path.join(PLUGIN_DIR, "lib", "scan"));

const run = (cfg = shippedAnchorExclude()) =>
  analyze(fixtureB(), { place: "136109169657302", anchorExclude: cfg, excludeNames: [] });

const paths = (r) => r.unanchored.map((u) => u.path);

test("C1. ชิ้นริกของโมเดลที่มี Humanoid (ไม่ใช่ root) → ยกเว้น ไม่รายงาน", () => {
  assert.ok(!paths(run()).includes("Workspace.NPC_ยาม.Torso"));
});

test("C2. HumanoidRootPart ของโมเดลเดียวกันที่ไม่ anchor → ต้องรายงาน (ห้ามยกเว้น)", () => {
  assert.ok(paths(run()).includes("Workspace.NPC_ยาม.HumanoidRootPart"),
    "CEO ตัดสิน 2026-09-21 ว่า HRP ที่ไม่ anchor ต้องฟ้อง — mockup M0 ที่ยกเว้นไว้คือของผิด");
});

test("C3. ชิ้นใต้ Workspace.AntVoxel_BagIdea_V3 → ยกเว้น", () => {
  assert.ok(!paths(run()).includes("Workspace.AntVoxel_BagIdea_V3.Voxel_0001"));
});

test("C4. StarterPack.FlyingCarpet.Handle → ยกเว้น", () => {
  assert.ok(!paths(run()).includes("StarterPack.FlyingCarpet.Handle"));
});

test("C5. ของผู้เล่นที่อยู่ในเกมตอนสแกน → ยกเว้น", () => {
  assert.ok(!paths(run()).includes("Workspace.smellsinmmer.ไม้กวาด.Handle"));
});

test("C6. ชิ้นที่ไม่เข้าหมวดไหนเลย → รายงานพร้อม path เต็ม และนับยกเว้นถูกต้อง", () => {
  const r = run();
  assert.deepEqual(paths(r).sort(), [
    "Workspace.Hotel_Floor1.Room_104.Bed.Frame",
    "Workspace.NPC_ยาม.HumanoidRootPart",
  ].sort());
  assert.equal(r.unanchoredExcludedCount, 4, "Torso + AntVoxel + FlyingCarpet + ของผู้เล่น");
  assert.deepEqual(r.unanchoredExcludedBy, { humanoidRig: 1, pathPrefix: 1, exactPath: 1, livePlayerOwned: 1 });
});

test("C7. ถอดหมวดใดหมวดหนึ่งออกจาก config → ชิ้นในหมวดนั้นโผล่เป็นปัญหาทันที ไม่ต้องแก้โค้ด", () => {
  const noAnt = shippedAnchorExclude();
  noAnt.pathPrefixes = [];
  assert.ok(paths(run(noAnt)).includes("Workspace.AntVoxel_BagIdea_V3.Voxel_0001"));

  const noRig = shippedAnchorExclude();
  noRig.categories.humanoidRig.enabled = false;
  assert.ok(paths(run(noRig)).includes("Workspace.NPC_ยาม.Torso"));

  const noCarpet = shippedAnchorExclude();
  noCarpet.exactPaths = [];
  assert.ok(paths(run(noCarpet)).includes("StarterPack.FlyingCarpet.Handle"));

  const noPlayer = shippedAnchorExclude();
  noPlayer.categories.livePlayerOwned.enabled = false;
  assert.ok(paths(run(noPlayer)).includes("Workspace.smellsinmmer.ไม้กวาด.Handle"));
});

test("C7b. exceptNames ก็เป็น config — ถอด HumanoidRootPart ออกได้ แต่ default ต้องมีมันอยู่", () => {
  const cfg = shippedAnchorExclude();
  assert.deepEqual(cfg.categories.humanoidRig.exceptNames, ["HumanoidRootPart"]);
  cfg.categories.humanoidRig.exceptNames = [];
  assert.ok(!paths(run(cfg)).includes("Workspace.NPC_ยาม.HumanoidRootPart"),
    "ถ้าเจ้าของสั่งเปลี่ยนก็เปลี่ยนได้ที่ config — แต่ค่าที่ ship ไปต้องฟ้อง HRP");
});

test("C8. ของที่ anchor แล้วไม่ถูกฟ้อง และ default ต้องไม่มี 2 อย่างที่ CEO ถอดออกไปแล้ว", () => {
  assert.ok(!paths(run()).includes("Workspace.แผ่นทดสอบ"), "anchor แล้ว ไม่มีอะไรต้องรายงาน");
  const raw = fs.readFileSync(path.join(CONFIG_DIR, "anchor-exclude.default.json"), "utf8");
  const cfg = JSON.parse(raw);
  const listed = [...(cfg.pathPrefixes || []), ...(cfg.exactPaths || []), ...(cfg.namePatterns || [])].join(" ");
  assert.ok(!/_Backup_Before_DropSystem_20260910/.test(listed), "โฟลเดอร์ drop-material ถูกถอดออกจาก exclude แล้ว");
  assert.ok(!/แผ่นทดสอบ/.test(listed), "แผ่นทดสอบของ CEO ถูกถอดออกจาก exclude แล้ว");
});

test("C9. ห้ามมี attribute check หรือ constraint check หลงเหลือในโค้ด (ไม่มีใครอนุมัติ)", () => {
  for (const f of ["lib/scan.js", "lib/scanner.js", "lib/scanjob.js", "luau/health-scan.lua"]) {
    const src = fs.readFileSync(path.join(PLUGIN_DIR, f), "utf8");
    assert.ok(!/hp_ignore_anchor/.test(src), `${f} ยังมี attribute escape hatch ที่ถูกตัดทิ้งไปแล้ว`);
    assert.ok(!/GetAttribute/.test(src), `${f} ยังอ่าน attribute อยู่`);
    assert.ok(!/WeldConstraint|Motor6D|HingeConstraint/.test(src), `${f} ยังมี constraint check ที่ถูกตัดทิ้งไปแล้ว`);
  }
});

test("C10. ชิ้นที่ anchor อยู่แล้วไม่มีทางเข้าไปอยู่ในผล ต่อให้เข้าหมวดยกเว้น", () => {
  const r = findUnanchored([
    { path: "A.B", anchored: true, humanoidModel: true },
    { path: "A.C", anchored: true },
    { path: "A.D" },
  ], shippedAnchorExclude());
  assert.deepEqual(r.unanchored, []);
  assert.equal(r.unanchoredExcludedCount, 0);
});
