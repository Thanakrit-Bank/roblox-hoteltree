// Save Preview Gate — the panel's layout test.  Run: node tests/panel-view.js
//
// Renders panel.html in a REAL browser at a REAL viewport (Playwright + Chromium,
// page.setViewportSize) and measures the live boxes — never a cropped wider
// render, which is the one thing the build note in docs/ux-notes-kaede-20260919.md
// forbids. Three passes:
//
//   1100x760  the default window   → notes 1, 2, 3 (side by side, summary above, strip at the bottom)
//    420x760  narrow               → note 5 (stacked, each card scrolls, summary pinned, strip slides)
//    420x760  with zero rounds     → note 4 (the empty state)
//
// Nothing here touches Roblox Studio or the daemon: the page is served by a
// throwaway http server on 127.0.0.1 that answers the panel's two GET routes
// with fixtures, and the process exits when the assertions are done.
"use strict";

const fs = require("fs");
const http = require("http");
const path = require("path");
const zlib = require("zlib");

const ROOT = path.join(__dirname, "..");
const PROOF = path.join(__dirname, "proof");
const VIEW = { narrow: 420, wide: 1100, height: 760 };

let failures = 0;
function checkTrue(label, cond, detail = "") {
  if (!cond) failures++;
  console.log(`  ${cond ? "PASS" : "FAIL"}  ${label}${cond || !detail ? "" : `\n          ${detail}`}`);
}
const near = (a, b, slack = 1.5) => Math.abs(a - b) <= slack;

// ---------------------------------------------------------------- fixtures
// A round in the shape index.js `brief()` returns — the panel sees nothing else.
const round = (id, target, summary, counts, minutesAgo, extra = {}) => {
  const t = new Date(Date.parse("2026-09-19T14:00:00Z") - minutesAgo * 60000);
  const iso = (m) => new Date(t.getTime() + m * 60000).toISOString();
  return {
    id, target, status: "closed", createdAt: iso(0), closedAt: iso(9), summary,
    counts, total: counts.added + counts.removed + counts.changed,
    before: { at: iso(0), parts: 128, truncated: false, image: "done" },
    after: { at: iso(8), parts: 130, truncated: false, image: "done" },
    error: null, ...extra,
  };
};
const ROUNDS = [ // newest first, exactly like the state route
  round("mhq7k2b1", "Workspace.โรงแรม.Suite", "15 parts changed · Bedroom + Lighting", { added: 3, removed: 1, changed: 11 }, 12),
  round("mhq6x8a4", "Workspace.โรงแรม.Lobby", "4 parts changed · Reception", { added: 0, removed: 0, changed: 4 }, 95),
  round("mhq5p0c9", "Workspace.HotelSuite", "27 parts changed · Bedroom + Bath + Lighting", { added: 9, removed: 2, changed: 16 }, 400),
  round("mhq4d7e2", "Workspace.HotelSuite.Bath", "no parts changed", { added: 0, removed: 0, changed: 0 }, 900),
  round("mhq3a1f7", "Workspace.Tree", "6 parts changed · Canopy", { added: 1, removed: 0, changed: 5 }, 1500),
];

// ------------------------------------------------------------ a stand-in PNG
// A tiny hand-rolled PNG so the cards and thumbnails render a real image
// without dragging a StudioShot frame (or Studio) into a layout test.
function png(w, h, rgb) {
  const crcTable = [];
  for (let n = 0; n < 256; n++) {
    let c = n;
    for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    crcTable[n] = c >>> 0;
  }
  const crc = (buf) => {
    let c = 0xffffffff;
    for (const b of buf) c = crcTable[(c ^ b) & 0xff] ^ (c >>> 8);
    return (c ^ 0xffffffff) >>> 0;
  };
  const chunk = (type, data) => {
    const len = Buffer.alloc(4); len.writeUInt32BE(data.length);
    const body = Buffer.concat([Buffer.from(type, "ascii"), data]);
    const tail = Buffer.alloc(4); tail.writeUInt32BE(crc(body));
    return Buffer.concat([len, body, tail]);
  };
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(w, 0); ihdr.writeUInt32BE(h, 4);
  ihdr[8] = 8; ihdr[9] = 2; // 8-bit truecolour
  const raw = Buffer.alloc((w * 3 + 1) * h);
  let o = 0;
  for (let y = 0; y < h; y++) {
    raw[o++] = 0;
    for (let x = 0; x < w; x++) {
      const [r, g, b] = rgb(x / w, y / h);
      raw[o++] = r; raw[o++] = g; raw[o++] = b;
    }
  }
  return Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    chunk("IHDR", ihdr), chunk("IDAT", zlib.deflateSync(raw)), chunk("IEND", Buffer.alloc(0)),
  ]);
}
const FRAME = {
  before: png(320, 200, (u, v) => [30 + u * 40, 50 + v * 60, 90 + u * 60]),
  after: png(320, 200, (u, v) => [90 + v * 50, 60 + u * 40, 40 + v * 40]),
};

// ------------------------------------------------------------- the stub server
function serve(getRounds) {
  const html = fs.readFileSync(path.join(ROOT, "panel.html"));
  const server = http.createServer((req, res) => {
    const url = new URL(req.url, "http://local");
    if (url.pathname === "/plugin/save-preview-gate/state") {
      const rounds = getRounds();
      res.writeHead(200, { "content-type": "application/json; charset=utf-8" });
      return res.end(JSON.stringify({ rounds, open: rounds.filter((r) => r.status === "open") }));
    }
    if (url.pathname === "/plugin/save-preview-gate/image") {
      const body = FRAME[url.searchParams.get("phase") === "after" ? "after" : "before"];
      res.writeHead(200, { "content-type": "image/png" });
      return res.end(body);
    }
    if (url.pathname === "/" || url.pathname === "/plugin/save-preview-gate/panel") {
      res.writeHead(200, { "content-type": "text/html; charset=utf-8" });
      return res.end(html);
    }
    res.writeHead(404, { "content-type": "application/json" });
    res.end('{"ok":false}');
  });
  return new Promise((resolve) => server.listen(0, "127.0.0.1", () => resolve(server)));
}

// What the browser measures, in one round trip.
const MEASURE = () => {
  const box = (sel) => {
    const el = document.querySelector(sel);
    if (!el) return null;
    const r = el.getBoundingClientRect();
    const cs = getComputedStyle(el);
    return {
      x: r.x, y: r.y, w: r.width, h: r.height, right: r.right, bottom: r.bottom,
      overflowY: cs.overflowY, overflowX: cs.overflowX, display: cs.display,
      scrollW: el.scrollWidth, scrollH: el.scrollHeight, clientW: el.clientWidth, clientH: el.clientHeight,
      text: (el.textContent || "").trim().slice(0, 120), opacity: cs.opacity,
    };
  };
  // Anything wider than the viewport that is NOT inside the history slider is a bug.
  const overflowing = [...document.querySelectorAll("body *")]
    .filter((el) => !el.closest(".strip") && el.getBoundingClientRect().right > window.innerWidth + 1)
    .map((el) => `${el.tagName.toLowerCase()}.${el.className}`);
  // Every live control in the rendered DOM (the thumbnails are built by script).
  const controls = [...document.querySelectorAll("button,a,input,select,textarea,form,[onclick],[role=button]")]
    .map((el) => `${el.tagName.toLowerCase()}|${(el.textContent || "").trim()}|${el.getAttribute("aria-label") || ""}|${el.value || ""}`);
  return {
    docScrollW: document.documentElement.scrollWidth,
    bodyScrollW: document.body.scrollWidth,
    innerW: window.innerWidth,
    overflowing,
    header: box("header.summary"), cards: box("main.cards"),
    before: box("#card-before"), after: box("#card-after"),
    beforeBody: box("#body-before"), afterBody: box("#body-after"),
    strip: box(".strip"), footer: box("footer.history"),
    empty: box("#empty"),
    sumBold: (document.querySelector("#sum b") || {}).textContent || "",
    sumMuted: (document.querySelector("#sum .where") || {}).textContent || "",
    thumbs: [...document.querySelectorAll(".thumb")].map((b) => ({
      id: b.dataset.id, x: b.getBoundingClientRect().x, current: b.getAttribute("aria-current"),
    })),
    controls,
  };
};

(async () => {
  const { chromium } = require("playwright");
  fs.mkdirSync(PROOF, { recursive: true });

  let rounds = ROUNDS;
  const server = await serve(() => rounds);
  const url = `http://127.0.0.1:${server.address().port}/`;
  const browser = await chromium.launch();
  const proofs = {};

  async function open(width, height) {
    const page = await browser.newPage({ viewport: { width, height }, deviceScaleFactor: 2 });
    await page.goto(url, { waitUntil: "load" });
    await page.waitForFunction(() => document.querySelectorAll(".thumb").length > 0 || /No saved history/.test(document.body.textContent));
    await page.waitForFunction(() => [...document.images].every((i) => i.complete));
    return page;
  }

  // =============================================== 1100x760 — notes 1, 2, 3
  console.log(`\n${VIEW.wide}x${VIEW.height} — the default window`);
  {
    const page = await open(VIEW.wide, VIEW.height);
    const m = await page.evaluate(MEASURE);
    proofs.wide = path.join(PROOF, "panel-1100.png");
    await page.screenshot({ path: proofs.wide });

    checkTrue("note 1 · Before is left of After, no overlap", m.before.right <= m.after.x + 0.5,
      `before.right=${m.before.right} after.x=${m.after.x}`);
    checkTrue("note 1 · the two cards are equal width (50/50)", near(m.before.w, m.after.w),
      `${m.before.w} vs ${m.after.w}`);
    checkTrue("note 1 · one vertical gutter between them", m.after.x - m.before.right > 8 && m.after.x - m.before.right < 40,
      `gutter=${m.after.x - m.before.right}px`);
    checkTrue("note 1 · both cards share the same top and height", near(m.before.y, m.after.y) && near(m.before.h, m.after.h));
    checkTrue("note 2 · the summary line sits above the cards, full width",
      m.header.bottom <= m.cards.y + 0.5 && near(m.header.w, VIEW.wide),
      `header.bottom=${m.header.bottom} cards.y=${m.cards.y} header.w=${m.header.w}`);
    checkTrue("note 2 · bold count + muted model names", /^15 parts changed$/.test(m.sumBold.trim()) && /Bedroom \+ Lighting/.test(m.sumMuted),
      `bold=${JSON.stringify(m.sumBold)} muted=${JSON.stringify(m.sumMuted)}`);
    checkTrue("note 3 · the history strip is at the very bottom", m.footer.bottom >= VIEW.height - 1 && m.footer.y >= m.cards.bottom - 0.5,
      `footer.y=${m.footer.y} cards.bottom=${m.cards.bottom} footer.bottom=${m.footer.bottom}`);
    checkTrue("note 3 · chronological, newest on the right",
      m.thumbs.length === ROUNDS.length && m.thumbs[m.thumbs.length - 1].id === ROUNDS[0].id && m.thumbs[0].id === ROUNDS[ROUNDS.length - 1].id,
      m.thumbs.map((t) => t.id).join(" → "));

    // note 3 · selecting a thumbnail updates BOTH cards immediately
    const other = ROUNDS[2];
    await page.click(`.thumb[data-id="${other.id}"]`);
    const after = await page.evaluate(() => ({
      sum: (document.querySelector("#sum b") || {}).textContent,
      meta: document.querySelector("#meta").textContent,
      whenBefore: document.querySelector("#when-before").textContent,
      whenAfter: document.querySelector("#when-after").textContent,
      src: [...document.querySelectorAll(".card-body img")].map((i) => new URL(i.src).search),
    }));
    checkTrue("note 3 · a thumbnail click updates the summary and both cards",
      /27 parts changed/.test(after.sum) && after.meta.includes(other.id) &&
      after.src.length === 2 && after.src.every((s) => s.includes(`id=${other.id}`)) &&
      !!after.whenBefore && !!after.whenAfter,
      JSON.stringify(after));

    checkTrue("note 6 · no Save / Publish / Apply / Sync control in the rendered DOM",
      !m.controls.some((c) => /\b(save|publish|apply|sync)\b/i.test(c)),
      m.controls.filter((c) => /\b(save|publish|apply|sync)\b/i.test(c)).join(" ; "));
    await page.close();
  }

  // ==================================================== 420x760 — note 5
  console.log(`\n${VIEW.narrow}x${VIEW.height} — narrow, the real viewport`);
  {
    const page = await open(VIEW.narrow, VIEW.height);
    const m = await page.evaluate(MEASURE);
    proofs.narrow = path.join(PROOF, "panel-420.png");
    await page.screenshot({ path: proofs.narrow });

    checkTrue(`note 5 · scrollWidth <= ${VIEW.narrow} (the build note's assertion)`, m.docScrollW <= VIEW.narrow,
      `document.scrollWidth=${m.docScrollW}, body.scrollWidth=${m.bodyScrollW}, viewport=${m.innerW}`);
    checkTrue("note 5 · nothing outside the slider overflows the viewport", m.overflowing.length === 0, m.overflowing.join(", "));
    checkTrue("note 5 · vertical stack: Before on top, After below it", m.after.y >= m.before.bottom - 0.5,
      `before.bottom=${m.before.bottom} after.y=${m.after.y}`);
    checkTrue("note 5 · one column, both cards full width", near(m.before.w, m.after.w) && m.before.w > VIEW.narrow * 0.85,
      `w=${m.before.w}/${m.after.w}`);
    checkTrue("note 5 · top half / bottom half (equal card heights)", near(m.before.h, m.after.h, 2),
      `${m.before.h} vs ${m.after.h}`);
    checkTrue("note 5 · each card scrolls its own overflow", m.beforeBody.overflowY === "auto" && m.afterBody.overflowY === "auto",
      `${m.beforeBody.overflowY} / ${m.afterBody.overflowY}`);
    checkTrue("note 5 · the summary line stays pinned at the top", near(m.header.y, 0) && m.header.h > 0 && near(m.header.w, VIEW.narrow));
    checkTrue("note 5 · the history strip is a horizontal slider",
      m.strip.overflowX === "auto" && m.strip.scrollW > m.strip.clientW,
      `overflowX=${m.strip.overflowX} scrollW=${m.strip.scrollW} clientW=${m.strip.clientW}`);
    checkTrue("note 6 · no Save / Publish / Apply / Sync control at 420px either",
      !m.controls.some((c) => /\b(save|publish|apply|sync)\b/i.test(c)),
      m.controls.filter((c) => /\b(save|publish|apply|sync)\b/i.test(c)).join(" ; "));

    // the page itself must not scroll sideways even after a card is scrolled
    const stillPinned = await page.evaluate(() => {
      const b = document.querySelector("#body-before");
      b.scrollTop = b.scrollHeight;
      const h = document.querySelector("header.summary").getBoundingClientRect();
      return { top: h.y, docScrollW: document.documentElement.scrollWidth, scrolled: b.scrollTop };
    });
    checkTrue("note 5 · scrolling a card does not move the summary line or the page",
      near(stillPinned.top, 0) && stillPinned.docScrollW <= VIEW.narrow, JSON.stringify(stillPinned));
    await page.close();
  }

  // =========================================== 420x760, no rounds — note 4
  console.log(`\n${VIEW.narrow}x${VIEW.height} — no rounds yet`);
  {
    rounds = [];
    const page = await open(VIEW.narrow, VIEW.height);
    const m = await page.evaluate(MEASURE);
    proofs.empty = path.join(PROOF, "panel-420-empty.png");
    await page.screenshot({ path: proofs.empty });

    checkTrue('note 4 · "No saved history yet" is shown', /No saved history yet/.test(m.empty.text) && m.empty.display !== "none", m.empty.text);
    checkTrue("note 4 · it is centred over the card area",
      near(m.empty.x + m.empty.w / 2, m.cards.x + m.cards.w / 2, 2) && near(m.empty.y + m.empty.h / 2, m.cards.y + m.cards.h / 2, 2),
      `empty=${m.empty.x},${m.empty.y} ${m.empty.w}x${m.empty.h} cards=${m.cards.x},${m.cards.y} ${m.cards.w}x${m.cards.h}`);
    checkTrue("note 4 · the cards are still there, dimmed", Number(m.before.opacity) < 0.5 && m.before.w > 0,
      `opacity=${m.before.opacity}`);
    checkTrue("note 4 · the empty page does not scroll sideways", m.docScrollW <= VIEW.narrow, String(m.docScrollW));
    await page.close();
    rounds = ROUNDS;
  }

  await browser.close();
  await new Promise((r) => server.close(r));

  console.log("\nproof");
  for (const [k, p] of Object.entries(proofs)) console.log(`  ${k.padEnd(7)} ${p}`);
  console.log("");
  console.log(failures ? `${failures} FAILED` : "all checks passed");
  process.exit(failures ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(1); });
