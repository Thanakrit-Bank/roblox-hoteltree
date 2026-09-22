// Argument parsing for the five commands. Agents drive these from a shell, so both
// `before target=Workspace.Hotel` and the bare `before Workspace.Hotel` have to work.
"use strict";

// key=value pairs anywhere in the string; everything left over is the positional rest.
function kv(args) {
  const pairs = {};
  const rest = [];
  for (const tok of String(args == null ? "" : args).trim().split(/\s+/).filter(Boolean)) {
    const m = /^([a-zA-Z][\w-]*)=(.*)$/.exec(tok);
    if (m) pairs[m[1].toLowerCase()] = m[2];
    else rest.push(tok);
  }
  return { pairs, rest };
}

// An instance path like `Workspace.Hotel.Bedroom`, validated before it can reach Studio.
function parseTarget(args) {
  const { pairs, rest } = kv(args);
  const raw = (pairs.target != null ? pairs.target : rest.join(" ")).trim();
  if (!raw) return { ok: false, msg: "target is required, e.g. target=Workspace.Hotel" };
  if (raw.toLowerCase() === "selection")
    return { ok: false, msg: "target=selection is not supported: a preview round must name the same path twice (before and after)" };
  // No whitespace, and nothing that could break out of the Luau string literal the
  // snapshot chunk embeds it in. Letters of every script are welcome (Thai model names
  // are normal here) -- only quotes, backslashes and control chars are not.
  if (/\s/.test(raw) || /["'\\\x00-\x1f]/.test(raw))
    return { ok: false, msg: `target must be an instance path like Workspace.Hotel (got ${JSON.stringify(raw)})` };
  if (raw.includes("..") || raw.startsWith(".") || raw.endsWith("."))
    return { ok: false, msg: `empty path segment in ${JSON.stringify(raw)}` };
  return { ok: true, target: raw };
}

function parseRoundId(args) {
  const { pairs, rest } = kv(args);
  const id = (pairs.id != null ? pairs.id : rest[0] || "").trim();
  if (!id) return { ok: false, msg: "id is required, e.g. id=mfq3k1x2" };
  if (!/^[a-z0-9]{4,32}$/i.test(id)) return { ok: false, msg: `not a round id: ${JSON.stringify(id)}` };
  return { ok: true, id };
}

function parseLimit(args, fallback = 20) {
  const { pairs, rest } = kv(args);
  const raw = pairs.limit != null ? pairs.limit : rest[0];
  if (raw == null || raw === "") return { ok: true, limit: fallback };
  const n = Number(raw);
  if (!Number.isInteger(n) || n < 1 || n > 500) return { ok: false, msg: `limit must be 1..500 (got ${raw})` };
  return { ok: true, limit: n };
}

module.exports = { kv, parseTarget, parseRoundId, parseLimit };
