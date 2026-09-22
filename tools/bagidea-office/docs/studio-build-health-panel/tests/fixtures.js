// สนามทดสอบของ 🩺 Health Scan — ไม่มี Studio, ไม่มี daemon, ไม่มี MCP
//
// fixture = "snapshot" ที่ luau/health-scan.lua คืนมา ตาม docs/test-plan.md ของ Rin
//   A = ว่างเปล่า · B = ต้นไม้เล็กที่ครบทุกกฎ · C = 30k ชิ้นสังเคราะห์ (เช็คเวลา ไม่ใช่เช็คความถูก)
"use strict";

const fs = require("node:fs");
const path = require("node:path");

const PLUGIN_DIR = path.join(__dirname, "..", "plugin");
const CONFIG_DIR = path.join(PLUGIN_DIR, "config");

const shippedAnchorExclude = () => JSON.parse(fs.readFileSync(path.join(CONFIG_DIR, "anchor-exclude.default.json"), "utf8"));
const shippedExcludeNames = () => JSON.parse(fs.readFileSync(path.join(CONFIG_DIR, "exclude-names.default.json"), "utf8"));

// --- Fixture A: ว่าง ---------------------------------------------------------
const fixtureA = () => ({ placeId: "136109169657302", place: "ว่าง", scope: ["Workspace"], walked: 0, baseParts: 0, truncated: false, parts: [] });

// --- Fixture B: ชื่อซ้ำ 2 คู่ + ไม่ anchor หลายชิ้น ครบทุกหมวดยกเว้น -------------
// ชื่ออินสแตนซ์เป็นไทยปนอังกฤษ เหมือนเพลสจริง (ไฟล์นี้เป็น UTF-8)
function fixtureB() {
  const p = (o) => ({ class: "Part", ...o });
  return {
    placeId: "136109169657302",
    place: "ต้นไม้เก่าเเก่ เเละ โรงเเรม",
    scope: ["Workspace", "ReplicatedStorage", "ServerStorage", "StarterPack"],
    walked: 20, baseParts: 12, truncated: false,
    parts: [
      // §1 คู่ที่ 1 — Dummy 2 ตัวใต้ parent เดียวกัน (เคสจริงย่อส่วนจาก 14 ตัว)
      p({ path: "Workspace.Cookie Zone.Dummy", name: "Dummy", parent: "Workspace.Cookie Zone", class: "Model", index: 1 }),
      p({ path: "Workspace.Cookie Zone.Dummy", name: "Dummy", parent: "Workspace.Cookie Zone", class: "Model", index: 2 }),
      // §1 คู่ที่ 2 — Part ชื่อ Part 2 ชิ้นใต้ Model#3 (ชื่อธรรมดาก็ต้องนับ — spec §1)
      p({ path: "Workspace.Model#3.Part", name: "Part", parent: "Workspace.Model#3", index: 1, anchored: true }),
      p({ path: "Workspace.Model#3.Part", name: "Part", parent: "Workspace.Model#3", index: 2, anchored: true }),
      // §1 — ชื่อ Model#3 กับ Model ต้องไม่ถูกจับรวมกลุ่มกัน
      p({ path: "Workspace.Model#3", name: "Model#3", parent: "Workspace", class: "Model", index: 3 }),
      p({ path: "Workspace.Model", name: "Model", parent: "Workspace", class: "Model", index: 4 }),

      // §2 C1 — ชิ้นริกของโมเดลที่มี Humanoid (ไม่ใช่ root) → ยกเว้น
      p({ path: "Workspace.NPC_ยาม.Torso", name: "Torso", parent: "Workspace.NPC_ยาม", index: 1, anchored: false, humanoidModel: true }),
      // §2 C2 — HumanoidRootPart ของโมเดลเดียวกัน ไม่ anchor → ต้องรายงาน
      p({ path: "Workspace.NPC_ยาม.HumanoidRootPart", name: "HumanoidRootPart", parent: "Workspace.NPC_ยาม", index: 2, anchored: false, humanoidModel: true, humanoidRoot: true }),
      // §2 C3 — AntVoxel → ยกเว้น
      p({ path: "Workspace.AntVoxel_BagIdea_V3.Voxel_0001", name: "Voxel_0001", parent: "Workspace.AntVoxel_BagIdea_V3", index: 1, anchored: false }),
      // §2 C4 — FlyingCarpet.Handle → ยกเว้น
      p({ path: "StarterPack.FlyingCarpet.Handle", name: "Handle", parent: "StarterPack.FlyingCarpet", index: 1, anchored: false }),
      // §2 C5 — ของผู้เล่นที่อยู่ในเกมตอนสแกน → ยกเว้น
      p({ path: "Workspace.smellsinmmer.ไม้กวาด.Handle", name: "Handle", parent: "Workspace.smellsinmmer.ไม้กวาด", index: 1, anchored: false, playerOwned: true }),
      // §2 C6 — ชิ้นธรรมดาที่ลืม anchor → ต้องรายงาน
      p({ path: "Workspace.Hotel_Floor1.Room_104.Bed.Frame", name: "Frame", parent: "Workspace.Hotel_Floor1.Room_104.Bed", index: 1, anchored: false }),
      // §2 C8 — แผ่นทดสอบของ CEO ที่ anchor แล้ว → ไม่มีอะไรต้องรายงาน
      p({ path: "Workspace.แผ่นทดสอบ", name: "แผ่นทดสอบ", parent: "Workspace", index: 5, anchored: true }),
    ],
  };
}

// --- Fixture C: 30,000 พี่น้องชื่อเดียวกันใต้ parent เดียว ----------------------
function fixtureC(n = 30000) {
  const parts = new Array(n);
  for (let i = 0; i < n; i++) {
    parts[i] = {
      path: `Workspace.BigFolder.Part`, name: "Part", class: "Part",
      parent: "Workspace.BigFolder", index: i + 1,
      anchored: i % 3 === 0 ? false : true,
    };
  }
  return { placeId: "136109169657302", place: "ใหญ่", scope: ["Workspace"], walked: n + 2, baseParts: n, truncated: false, parts };
}

// --- mock log ของ Studio -----------------------------------------------------
const { LINES } = require("./helpers");

const logWithSave = (iso = "2026-09-21T16:25:05.499Z") =>
  [LINES.noise("2026-09-21T12:32:15.496Z"), LINES.publish(iso), LINES.saving(iso), LINES.cloud(iso), LINES.saved(iso)].join("\n") + "\n";
const logWithoutSave = () => LINES.noise("2026-09-21T12:32:15.496Z") + "\n";

// --- mock ship-board status --------------------------------------------------
const shipBoard = (place, pending) => ({ ok: true, places: [{ place: String(place), pendingSaves: pending }] });

module.exports = {
  PLUGIN_DIR, CONFIG_DIR,
  shippedAnchorExclude, shippedExcludeNames,
  fixtureA, fixtureB, fixtureC,
  logWithSave, logWithoutSave, shipBoard,
};
