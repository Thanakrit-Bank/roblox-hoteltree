"use strict";
// 🗂 Owner Desk — โหลดค่าตั้ง (สเปก M1 §2.2)
//
// ลำดับ: seed/config.default.json (ติดไปกับปลั๊กอิน) ← ทับด้วย data/config.json ถ้ามี
// ปลั๊กอินไม่เขียน config เองเด็ดขาด (สเปก §6) — ignore list / รายชื่อ place / repo
// อยู่ที่นี่ที่เดียว ห้ามฝังในโค้ด (สเปก §2.4 หมายเหตุ)

const fs = require("fs");
const path = require("path");

function readJson(file) { return JSON.parse(fs.readFileSync(file, "utf8")); }

function isObj(v) { return v && typeof v === "object" && !Array.isArray(v); }

// ทับแบบลึกเฉพาะอ็อบเจ็กต์ — อาร์เรย์ (ignore list) ทับทั้งก้อน ไม่ต่อกัน
function merge(base, over) {
  if (!isObj(over)) return base;
  const out = { ...base };
  for (const k of Object.keys(over)) {
    out[k] = isObj(base[k]) && isObj(over[k]) ? merge(base[k], over[k]) : over[k];
  }
  return out;
}

// opts: { pluginDir, dataDir, workspace, appRoot, env }
function loadConfig(opts) {
  const o = opts || {};
  const env = o.env || process.env;
  const base = readJson(path.join(o.pluginDir, "seed", "config.default.json"));
  let over = null;
  let overError = null;
  const overFile = o.dataDir ? path.join(o.dataDir, "config.json") : null;
  if (overFile) {
    try { over = readJson(overFile); }
    catch (e) { if (!(e && e.code === "ENOENT")) overError = String((e && e.message) || e); }
  }
  const cfg = merge(base, over || {});
  const appRoot = o.appRoot || path.resolve(o.pluginDir, "..", "..");
  for (const name of Object.keys(cfg.repos || {})) {
    const r = cfg.repos[name];
    if (!r.path && name === "app") r.path = appRoot;
    r.ignore = Array.isArray(r.ignore) ? r.ignore.map(String) : [];
  }
  if (!cfg.logDir) cfg.logDir = path.join(env.LOCALAPPDATA || path.join(env.USERPROFILE || "", "AppData", "Local"), "Roblox", "logs");
  if (!cfg.receiptsDir) cfg.receiptsDir = path.join(o.workspace || "", "projects", "Owner Desk _ปลั๊กอิน_", "receipts");
  cfg.pluginsDir = path.join(appRoot, "plugins");
  cfg.appRoot = appRoot;
  cfg.configFile = overFile;
  cfg.configError = overError;
  return cfg;
}

// ignore list แบบเดียวกับที่ ship-board คืน path: "dir/" = ทั้งโฟลเดอร์, อื่นๆ = ชื่อตรงตัว
function isIgnored(p, ignore) {
  const s = String(p || "").replace(/\\/g, "/");
  for (const pat of ignore || []) {
    if (pat.endsWith("/")) { if (s === pat || s.startsWith(pat)) return true; }
    else if (s === pat) return true;
  }
  return false;
}

module.exports = { loadConfig, merge, isIgnored };
