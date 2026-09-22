# M2 — PreToolUse hook: live proof

**2026-09-20 · plugin v0.1.3 · CEO-approved (fail-open; no lease = allow)**

The hook is `plugins/studio-lease/hook/pretooluse.js`, built to design.md §6.2 and wired
by the §6.3 diff. `app/daemon/` was not touched; `app/daemon/perm.js` was read, never
edited. Everything below is one re-runnable script:

```
node "tests/hook-proof.js"          # the DEPLOYED hook — what settings.json runs
node "tests/hook-proof.js" <path>   # any other copy
```

Raw output of the run that installed it: [`tests/hook-proof-run.txt`](../tests/hook-proof-run.txt).
**12 assertions passed, 0 failed.**

## How the cases are real

Two layers, because one of the five states could not be produced on the live daemon
without harming another session:

| layer | what it is | why |
|---|---|---|
| **LIVE :8787** | the office daemon, read-only `GET`s only | proves the whole path end to end against the registry that is actually running |
| **HARNESS** | the plugin's own `index.js` on a throwaway port with an empty temp `dataDir` | another session of mine holds the real Studio right now; **"no lease at all" was produced by starting a second copy of the real plugin with empty state, never by releasing anybody's lease**. Same code, same JSON, same HTTP — only the state is mine. |

No lease was acquired, renewed or released on the live daemon by this proof.

## The five cases the CEO asked for

### 1 · The holder asks → allow

Live lease at the time of the run: `Oribe Souta → bdcf1e98-366c-45fb-9b9f-893a7ec05b4b`.

```
OFFICE_AGENT=oribe-souta  ·  tool_name=mcp__Roblox_Studio__execute_luau
→ exit 0, stdout empty
```

Empty stdout is the "no opinion" answer — the tool falls through to the normal
permission flow (the Security Center still gets its say through `perm.js`).
Same result in the harness (`case 1b`) with `zoukei-kaede` as the holder.

### 2 · Somebody else holds it → deny, with who and how long

```
OFFICE_AGENT=zoukei-kaede  ·  tool_name=mcp__Roblox_Studio__execute_luau
→ exit 0, permissionDecision: "deny"
```

```
Access denied: Oribe Souta is currently holding Studio bdcf1e98-366c-45fb-9b9f-893a7ec05b4b
for economy-chunk12. It will be available in 9 minutes.
(512s left · lease l_4ba5e1e012d3 · tool execute_luau)
```

The sentence is the route's own `message` — Kaede's Deny copy, unchanged. The CEO asked
for the exact seconds, so `remainingSec`, the leaseId and the tool ride in a trailing
parenthetical rather than inside her sentence. The harness case (`2b`) reads the same
with `Zoukei Kaede` holding `harness-studio`.

Two carve-outs proved in the same blocked state:

* `script_read` (📖 read-only, spec §4) → **allow**. A lease that blocked
  `list_roblox_studios` would make it impossible to find out *which* Studio to lease.
* `Bash` (not a Studio tool at all) → **allow**, and the hook does not even log it.

### 3 · No lease on any Studio → allow

Harness with empty state: the route answers `count: 0, allowed: true`, the hook exits 0
with no output. M2 is advisory — an office where every Studio call needs a prior
`acquire` is M3 (design.md §6.2, CEO's answer 2).

### 4 · Daemon/plugin does not answer → allow, and say so in the log

`STUDIO_LEASE_PORT=59999` (nothing listening):

```
exit 0, stdout empty
plugins/studio-lease/data/hook.log:
{"at":"2026-09-19T18:47:39.221Z","event":"fail-open","why":"req-error",
 "err":"ECONNREFUSED","agent":"oribe-souta","tool":"execute_luau"}
```

Unlike `perm.js` (which fails **closed**, `perm.js:51-52`), this one fails **open** —
CEO's answer 1. A lease is scheduling, and a plugin that is down must not brick the
owner's own Studio work. Every fail-open is appended to `hook.log` in the plugin's data
dir (capped at 256 KB), so "it silently allowed everything" is never a guess.

The same path covers a request timeout (2.5 s), a non-200, unparseable JSON, an `ok:false`
body, and a hard 8 s watchdog that fires well inside the 10 s hook timeout.

### 5 · Broken payload → exit 0

Truncated JSON on stdin (`{"tool_name": "mcp__Roblox_Studio__execu`):

```
exit 0, stdout empty, stderr empty
{"event":"fail-open","why":"bad-payload","err":"Unterminated string in JSON at position 40 …"}
```

Empty stdin is proved too. A payload we cannot read is not evidence that anyone is blocked.

## The wiring, run rather than eyeballed

`workspace/.claude/settings.json` was backed up to **`settings.json.bak-20260920-m2`**
(sha256 `de72dbd…46d`, identical to the pre-edit file) before any edit.

The proof reads the settings file back and runs the command string it finds, verbatim,
through a shell with a payload on stdin:

```
node "C:\\Users\\Administrator\\AppData\\Local\\BagIdeaOffice\\app\\plugins\\studio-lease\\hook\\pretooluse.js"
→ exit 0, stdout: {"hookSpecificOutput":{…"permissionDecision":"deny"…}}
```

and asserts the shape of the file:

* exactly **2** `PreToolUse` entries;
* entry 0 is still `perm.js` **with no `matcher`** — byte-identical to the backup
  (checked by `JSON.stringify` comparison at edit time);
* entry 1 has `matcher: "mcp__Roblox_Studio__.*"` and `timeout: 10`;
* the file's only top-level key is still `hooks` — no `permissions` key was added or
  touched.

The new command's escaping is derived from `perm.js`'s own command string at edit time,
so the two entries cannot drift apart in style.

## Deploy

| | |
|---|---|
| version | `0.1.2` → **`0.1.3`** |
| mirrored | `plugin.json`, `index.js`, `panel.html`, `hook/pretooluse.js` — sha256 identical, project ↔ `app/plugins/studio-lease` |
| reload | `POST /plugins/reload` → `{"ok":true,"loaded":5}` |
| confirmed | `GET /plugins` → `studio-lease 0.1.3` · `GET /state` → `version 0.1.3` |
| daemon.log | `[plugin] loaded studio-lease v0.1.3`, no load failure |
| not done | no daemon restart, no Roblox Studio call, no push |

## What is now true for the whole office

The hook is live the moment a session reads `settings.json`. While a lease is held,
**every other agent's mutating `mcp__Roblox_Studio__*` call is denied** with the sentence
above; read-only Studio tools and every non-Studio tool are untouched. To take it out,
delete the second entry from `settings.json` (or restore the `.bak-20260920-m2` file) —
the plugin itself needs no change, and M1's API is unaffected.
