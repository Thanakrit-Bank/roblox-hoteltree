// 🖼 Lightbox — server side.
//
// The office's light table. One indexer walks the five image folders under the
// workspace and writes data/items.json; every command and every panel route reads
// that one file, so the agent command and the button in the panel can never
// disagree about what exists.
//
//   POST /plugin/lightbox/cmd   {cmd:"index"|"list"|"pairs"|"star"|"facets"|"status", args}
//   GET  /plugin/lightbox/state         → index freshness + facets (panel bootstrap)
//   GET  /plugin/lightbox/items?…       → the same result as cmd "list"
//   GET  /plugin/lightbox/image?id=…    → the picture's bytes (what <img src> points at)
//
// Paths hold Thai (gallery/ต้นไม้เก่าเเก่ เเละ โรงเเรม/…). They are read and
// written as UTF-8 and never handed to a shell; the panel addresses a picture by
// its id, so no Thai ever has to survive a command line.
"use strict";

const fs = require("fs");
const path = require("path");

// /plugins/reload re-requires this file but leaves our own lib/*.js in require.cache
// (daemon/plugins.js) — evict them ourselves so a reload really re-reads lib/.
for (const f of fs.readdirSync(path.join(__dirname, "lib"))) {
  if (f.endsWith(".js")) delete require.cache[require.resolve(path.join(__dirname, "lib", f))];
}

const indexer = require("./lib/indexer");
const query = require("./lib/query");
const store = require("./lib/store");

const INDEX_VERSION = 1;

module.exports = (ctx) => {
  const workspace = ctx.workspace;
  const itemsFile = path.join(ctx.dataDir, "items.json");
  const starsFile = path.join(ctx.dataDir, "stars.json");

  let cache = null; // the parsed items.json, kept in memory between calls
  let starCache = null;

  const log = (m) => (ctx.log ? ctx.log("[lightbox] " + m) : undefined);

  // ---- stars ---------------------------------------------------------------
  // Their own file, keyed by the item id (a hash of the relative path), so a
  // rescan never loses a star and a renamed folder never inherits one.
  function stars() {
    if (!starCache) {
      const doc = store.readJson(starsFile, null);
      starCache = new Set(Array.isArray(doc && doc.ids) ? doc.ids : []);
    }
    return starCache;
  }
  function saveStars() {
    store.writeJson(starsFile, { version: INDEX_VERSION, updated: new Date().toISOString(), ids: [...stars()].sort() });
  }

  // ---- the index -----------------------------------------------------------
  function reindex() {
    const t0 = Date.now();
    const items = indexer.scan(workspace);
    cache = {
      version: INDEX_VERSION,
      indexedAt: new Date().toISOString(),
      workspace,
      sources: indexer.SOURCES,
      count: items.length,
      ms: Date.now() - t0,
      items,
    };
    store.writeJson(itemsFile, cache);
    log(`indexed ${items.length} images in ${cache.ms}ms`);
    return cache;
  }

  // Read-through: the first command after a restart loads items.json, and an office
  // that has never indexed gets its index built on demand instead of an empty panel.
  function indexDoc() {
    if (!cache) cache = store.readJson(itemsFile, null);
    if (!cache || !Array.isArray(cache.items)) cache = reindex();
    return cache;
  }

  // Items carry their live star state; items.json itself always stores starred:false.
  function items() {
    const s = stars();
    return indexDoc().items.map((it) => (s.has(it.id) ? { ...it, starred: true } : it));
  }

  const countsBySource = (list) => {
    const out = {};
    for (const it of list) out[it.source] = (out[it.source] || 0) + 1;
    return out;
  };

  const summary = () => {
    const doc = indexDoc();
    return { indexedAt: doc.indexedAt, count: doc.count, sources: doc.sources, bySource: countsBySource(doc.items), starred: stars().size };
  };

  const changed = (extra) => ctx.broadcast({ type: "plugin.event", plugin: "lightbox", ...extra });

  // ---- commands ------------------------------------------------------------
  function onCommand(cmd, args, reply) {
    const a = query.parseArgs(args);
    switch (String(cmd || "").toLowerCase()) {
      case "index":
      case "reindex":
      case "rescan": {
        const doc = reindex();
        changed({ event: "indexed", count: doc.count, indexedAt: doc.indexedAt });
        return reply({ ok: true, ...summary(), ms: doc.ms });
      }

      case "list": {
        const r = query.list(items(), a);
        return reply({ ok: true, total: r.total, count: r.items.length, offset: r.offset, limit: r.limit, filter: a, items: r.items });
      }

      case "pairs": {
        const r = query.pairs(items(), a);
        return reply({
          ok: true,
          mode: r.mode,
          count: r.pairs.length,
          filter: a,
          note:
            r.mode === "session"
              ? "no two shots share a frame number across days, so frames were matched by position within each day's shoot (mode=session)"
              : "same frame number, two different days (mode=exact)",
          pairs: r.pairs,
        });
      }

      case "star": {
        const id = String(a.id || a._rest || "").trim();
        if (!id) return reply({ ok: false, msg: "star needs an image id: star id=<id>" });
        const hit = indexDoc().items.find((it) => it.id === id);
        if (!hit) return reply({ ok: false, msg: "no image with id: " + id });
        const s = stars();
        const starred = !s.has(id);
        starred ? s.add(id) : s.delete(id);
        saveStars();
        changed({ event: "star", id, starred, starCount: s.size });
        return reply({ ok: true, id, path: hit.path, starred, starCount: s.size });
      }

      case "facets":
        return reply({ ok: true, ...summary(), facets: query.facets(items()) });

      case "status":
      case "state":
        return reply({ ok: true, ...summary() });

      default:
        return reply({ ok: false, msg: "unknown command: " + cmd + " (index | list | pairs | star | facets | status)" });
    }
  }

  // ---- routes --------------------------------------------------------------
  const params = (req) => {
    const out = {};
    for (const [k, v] of new URL(req.url, "http://127.0.0.1").searchParams) if (v !== "") out[k] = v;
    return out;
  };
  const sendJson = (res, status, obj) => {
    res.writeHead(status, { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" });
    res.end(JSON.stringify(obj));
  };

  const routes = {
    // Panel bootstrap: how fresh the index is + every filter menu.
    state(req, res) {
      sendJson(res, 200, { ok: true, ...summary(), facets: query.facets(items()) });
    },

    // The same query as cmd "list", as a GET the panel can call directly.
    items(req, res) {
      const r = query.list(items(), params(req));
      sendJson(res, 200, { ok: true, total: r.total, count: r.items.length, offset: r.offset, limit: r.limit, items: r.items });
    },

    // GET /plugin/lightbox/image?id=<id>  (or ?path=<workspace-relative path>)
    // The bytes behind an item — this is what panel.html puts in <img src>.
    image(req, res) {
      const q = params(req);
      let rel = q.path;
      if (q.id) {
        const hit = indexDoc().items.find((it) => it.id === q.id);
        if (!hit) { res.writeHead(404, { "content-type": "text/plain; charset=utf-8" }); return res.end("no image with that id"); }
        rel = hit.path;
      }
      // resolveItemPath re-proves the file sits under one of the five source folders
      // and still has an image extension — ?path=../../daemon/registry.json is dead here.
      const abs = rel && indexer.resolveItemPath(workspace, rel);
      if (!abs) { res.writeHead(400, { "content-type": "text/plain; charset=utf-8" }); return res.end("image?id=<id> or image?path=<source>/…"); }
      let st;
      try { st = fs.statSync(abs); } catch { res.writeHead(404); return res.end(); }

      // The office rewrites a shot in place only by replacing the file, so mtime+size
      // is a sound ETag and keeps the grid from re-downloading 72 pictures per filter.
      const etag = `"${st.mtimeMs.toString(36)}-${st.size.toString(36)}"`;
      if (req.headers["if-none-match"] === etag) { res.writeHead(304, { etag }); return res.end(); }
      const head = { "content-type": indexer.mimeFor(abs), "content-length": st.size, etag, "cache-control": "private, max-age=300" };
      if (req.method === "HEAD") { res.writeHead(200, head); return res.end(); }
      res.writeHead(200, head);
      const s = fs.createReadStream(abs);
      s.on("error", () => res.end());
      s.pipe(res);
    },
  };

  return { onCommand, routes, _internals: { reindex, items, summary } };
};
