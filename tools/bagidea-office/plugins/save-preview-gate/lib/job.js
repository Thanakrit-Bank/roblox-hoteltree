// What the Studio agent gets for one snapshot: the read-only execute_luau chunk
// (luau/snapshot.lua with its header) and the one-turn prompt for ctx.runClaude.
//
// Why an agent turn at all: a plugin has no MCP client (StudioShot hit the same wall,
// docs/tech-spike.md), so the only way to reach Studio is to hand one turn to an agent
// that holds mcp:roblox_studio. One execute_luau call walks the whole tree, which is far
// cheaper than N inspect_instance calls -- see README "Snapshot source".
"use strict";

// Luau string literal. UTF-8 (Thai model names) passes through; quotes, backslashes and
// control chars are escaped (\ddd padded to 3 digits so a following digit can't join it).
function luaString(s) {
  return '"' + String(s)
    .replace(/[\\"]/g, "\\$&")
    .replace(/[\x00-\x1f\x7f]/g, (c) => "\\" + String(c.charCodeAt(0)).padStart(3, "0")) + '"';
}

// HARD RULE (README): no code path of this plugin may save or publish the place.
// Everything that can reach Studio -- the chunk and the prompt -- goes through this
// gate first, so a careless edit to snapshot.lua or to the prompt fails loudly here
// instead of quietly writing to the owner's place. tests/smoke.js asserts it too.
const FORBIDDEN = [
  /\bSavePlace\b/i,
  /\bPublishPlace\b/i,
  /\bSaveToRoblox\b/i,
  /\bsave_place\b/i,
  /\bpublish_place\b/i,
  /:\s*Save\s*\(/,
  /\bSaveAs\b/i,
  /\bDataModel\s*:\s*Save/i,
];
// Note: the list is Roblox *API* tokens only, on purpose. The prompt below has to be
// able to say the words "do not press Ctrl+S" out loud, so a prose ban on the keystroke
// is not in FORBIDDEN -- what is banned is any call that could actually perform a save.

function assertReadOnly(text, what) {
  for (const re of FORBIDDEN) {
    const m = re.exec(text);
    if (m) throw new Error(`save-preview-gate refuses to send ${what}: it contains ${JSON.stringify(m[0])} (this plugin never saves or publishes)`);
  }
  return text;
}

// PART_LIMIT: a runaway target (someone points `before` at Workspace) must not return a
// 50 MB JSON blob through an agent turn. Past this the snapshot still reports the true
// `count` and sets truncated:true, so the round says so instead of silently diffing half.
const PART_LIMIT = 4000;

function buildLuauChunk(target, snapshotSrc) {
  const chunk = `-- Save Preview Gate: read-only snapshot of ${target} -- changes nothing in the place
local TARGET_PATH = ${luaString(target)}
local PART_LIMIT = ${PART_LIMIT}

${snapshotSrc}`;
  return assertReadOnly(chunk, "the snapshot chunk");
}

function buildPrompt({ round, phase, target, base, chunk }) {
  const prompt = [
    `[Save Preview Gate · round ${round} · ${phase}] อ่านสภาพของ ${target} แบบอ่านอย่างเดียว แล้วส่งกลับมา — ทำให้จบในเทิร์นเดียวนี้`,
    `This comes from the save-preview-gate plugin. It is a READ-ONLY job.`,
    `Do not edit anything in the place. Do not save. Do not publish. Do not press Ctrl+S. Do not enter Play. The owner saves by hand, never an agent.`,
    ``,
    `1. Roblox_Studio: list_roblox_studios, pin one studio_id, then get_studio_state.`,
    `   It must be Edit mode. If it is in Play (or you cannot reach Studio at all), stop and report:`,
    `   curl -s -X POST ${base}/snapshot-fail -H "content-type: application/json" -d '{"round":"${round}","phase":"${phase}","reason":"<why>"}'`,
    `2. Run this with execute_luau exactly as written. It only reads: it walks ${target} and returns one JSON string`,
    `   {target, path, placeId, place, count, truncated, parts:[{path,name,class,group,cframe,size,color,material}]}.`,
    `   If it errors, report the error through /snapshot-fail as in step 1 — if several instances share a name it lists them as Name[n], do not pick one yourself.`,
    "```lua",
    chunk,
    "```",
    `3. Write {"round":"${round}","phase":"${phase}","snapshot":<the JSON the chunk returned, as an object>} to a UTF-8 JSON file`,
    `   (part names may be Thai — never put them inline in the shell, the Windows codepage turns them into "?"), then:`,
    `   curl -s -X POST ${base}/snapshot -H "content-type: application/json" --data-binary @<file>`,
    `4. Reply with one short line: how many parts you sent and the target. Nothing in the place changed.`,
  ].join("\n");
  return assertReadOnly(prompt, "the snapshot prompt");
}

// Prefer Souta (he holds the Studio MCP by name), else any agent that has it.
function pickAgent(reg, preferred = "oribe-souta") {
  const agents = (reg && reg.agents) || {};
  const hasStudio = (a) => Array.isArray(a && a.tools) && a.tools.some((t) => /^mcp:roblox_studio$/i.test(t) || /^mcp__Roblox_Studio__/.test(t));
  if (hasStudio(agents[preferred])) return preferred;
  return Object.keys(agents).find((id) => hasStudio(agents[id])) || preferred;
}

module.exports = { luaString, assertReadOnly, buildLuauChunk, buildPrompt, pickAgent, FORBIDDEN, PART_LIMIT };
