// Is the PNG StudioShot handed back an actual picture of the model, or an empty frame?
//
// M3 QA (round mu8eyyaio7uq) caught a `before.png` that was a flat background with only
// the view-cube in it, while `after.png` framed the model normally — so the round's whole
// point, a side-by-side, was quietly worthless. The cause was not framing maths: the
// daemon log shows a second agent turn (meguro-rin t75) driving the same Studio inside the
// 2.5 s between StudioShot's camera `execute_luau` (13:23:41.620Z) and its `screen_capture`
// (13:23:44.096Z). One Studio, two turns — the capture came back before the viewport was
// showing what we had just pointed it at. We cannot stop another agent from touching the
// Studio, so instead we refuse to accept the frame that proves it happened.
//
// Detection is deliberately dependency-free and cheap: a PNG's width and height sit in the
// IHDR at bytes 16..24, so compressed bytes per pixel is one file read and two integers.
// A flat frame compresses away to nothing; a rendered one does not. Measured over all 61
// frames in workspace/gallery on 2026-09-19:
//
//   the blank before.png   0.00711 B/px
//   lowest real frame      0.89478 B/px   (AntVoxel_BagIdea_V2/001.png)
//
// BLANK_DENSITY sits at 0.05 — 7x above the blank, 18x below the cheapest real frame.
"use strict";

const fs = require("fs");

const PNG_MAGIC = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);

// Compressed bytes per pixel at or below this reads as "nothing was rendered".
const BLANK_DENSITY = 0.05;

// { ok, width, height, bytes, density, blank, msg }. Never throws: a frame we cannot
// measure is reported as unmeasurable, not as blank — we don't discard a good shot on
// a stat() we failed to do.
function inspectPng(file) {
  let buf;
  try {
    buf = fs.readFileSync(file);
  } catch (e) {
    return { ok: false, blank: false, msg: `could not read ${file}: ${String((e && e.message) || e)}` };
  }
  if (buf.length < 33 || !buf.subarray(0, 8).equals(PNG_MAGIC))
    return { ok: false, blank: false, bytes: buf.length, msg: `${file} is not a PNG` };

  const width = buf.readUInt32BE(16);
  const height = buf.readUInt32BE(20);
  if (!width || !height)
    return { ok: false, blank: false, bytes: buf.length, msg: `${file} has no usable IHDR size` };

  const density = buf.length / (width * height);
  const blank = density <= BLANK_DENSITY;
  return {
    ok: true,
    width,
    height,
    bytes: buf.length,
    density: Number(density.toFixed(5)),
    blank,
    msg: blank
      ? `the frame is empty — ${buf.length} bytes over ${width}x${height} is ${density.toFixed(5)} B/px, at or under the ${BLANK_DENSITY} B/px floor for a rendered viewport`
      : undefined,
  };
}

module.exports = { inspectPng, BLANK_DENSITY, PNG_MAGIC };
