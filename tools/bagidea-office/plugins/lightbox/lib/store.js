// Tiny JSON storage for the plugin's private data/ folder.
//
// Everything is read and written as UTF-8 — the paths we store contain Thai
// (gallery/ต้นไม้เก่าเเก่ เเละ โรงเเรม/…), and a file written in the system
// codepage would come back as "?" the next time it is read.
// Writes go through temp + rename so a crash mid-write never leaves a
// half-written items.json behind (same pattern as Scar Board in the guide).
"use strict";

const fs = require("fs");
const path = require("path");

function readJson(file, fallback = null) {
  try {
    return JSON.parse(fs.readFileSync(file, "utf8"));
  } catch (e) {
    if (e.code !== "ENOENT") throw e;
    return fallback;
  }
}

function writeJson(file, obj) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  const tmp = `${file}.tmp-${process.pid}`;
  fs.writeFileSync(tmp, JSON.stringify(obj, null, 2), "utf8");
  fs.renameSync(tmp, file);
  return file;
}

module.exports = { readJson, writeJson };
