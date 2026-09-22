# Studio Lease — M2 Acceptance Test Plan (PreToolUse hook)

**Author:** Meguro Rin (Analyst) · **Code lead:** Oribe Souta · **Status:** CEO approved M2 2026-09-20 — fail-open, no-lease = allow (per `design.md` §6.2's recommendation). Docs + tests only — this task does not touch Roblox Studio or `workspace/.claude/settings.json`.

Scope: `plugins/studio-lease/hook/pretooluse.js`, invoked as a PreToolUse hook matched on `mcp__Roblox_Studio__.*` (design.md §6.3). Reads `tool_name`/`tool_input` from stdin JSON, calls `GET /plugin/studio-lease/status?agent=$OFFICE_AGENT` (~2s timeout), writes `{ hookSpecificOutput: { hookEventName: "PreToolUse", permissionDecision, permissionDecisionReason } }` to stdout, always intends `exit 0` per design.md §6.2 step 5 and §6.1's stdout-JSON convention.

## Test harness

Each case invokes the hook as a child process, feeding `tool_name`/`tool_input` as JSON on stdin with `OFFICE_AGENT` set in the environment, and asserts on: exit code, stdout JSON's `permissionDecision`, and (when denying) that `permissionDecisionReason` matches the plugin's own `message`/`holderName` fields — not a hardcoded string, since design.md §6.2 step 4 says the reason **is** the route's own message.

For cases needing a real lease state (1, 2, 7), acquire it first via `POST /plugin/studio-lease/acquire` with `studioId=rin-m2test-<epoch ms>` — never the real Studio's `studioId` (`bdcf1e98…`) — and release everything created in an `afterEach`/finally block.

## Cases

| # | Scenario | Input (`OFFICE_AGENT` env + stdin payload) | Expected output |
|---|---|---|---|
| 1 | **Holder calls own lease** | `OFFICE_AGENT=rin-m2test-holder`. Pre-step: `acquire {agent:"rin-m2test-holder", studioId:"rin-m2test-<ts>", ttlSec:60}`. Stdin: `{"tool_name":"mcp__Roblox_Studio__screen_capture","tool_input":{"target":"selection"}}` | `exit 0`, stdout `permissionDecision:"allow"` (status route returns `allowed:true, holds:true` for the holder per spec.md §3 `status`). |
| 2 | **Non-holder blocked** | `OFFICE_AGENT=rin-m2test-blocked`. Pre-step: `acquire {agent:"rin-m2test-holder2", studioId:"rin-m2test-<ts>", ttlSec:60, reason:"m2 test"}`. Stdin: `{"tool_name":"mcp__Roblox_Studio__execute_luau","tool_input":{"script":"print(1)"}}` | `exit 0`, stdout `permissionDecision:"deny"`, `permissionDecisionReason` equals the `status?agent=` route's `message` field (names `rin-m2test-holder2` as holder, per design.md §6.2 step 4's Kaede-copy example). |
| 3 | **No lease at all → allow** | `OFFICE_AGENT=rin-m2test-nolease`, no prior `acquire` on this `studioId`. Stdin: `{"tool_name":"mcp__Roblox_Studio__multi_edit","tool_input":{}}` | `exit 0`, stdout `permissionDecision:"allow"` — CEO-approved policy (design.md §6.2 "No lease at all → allow for now"). |
| 4 | **Daemon/plugin unreachable → fail-open** | Point the hook's base URL at an unreachable port (e.g. `http://127.0.0.1:1`) or stop the daemon under test. `OFFICE_AGENT=rin-m2test-anyone`. Stdin: `{"tool_name":"mcp__Roblox_Studio__start_stop_play","tool_input":{"action":"play"}}` | `exit 0`, stdout `permissionDecision:"allow"` — fail-open per design.md §6.2 step 5 (opposite of `perm.js`'s fail-closed). Hook logs the failure into the plugin's data dir (assert a new line/file appears, not that the tool call is blocked). |
| 5 | **Malformed stdin → exit 0, no opinion** | `OFFICE_AGENT=rin-m2test-anyone`. Stdin: `not valid json{{{` (or empty stdin). | `exit 0`. No `hookSpecificOutput` required to parse as a deny — hook must not crash/hang; worst acceptable case is silently falling through (`allow` or empty stdout), never a non-zero exit or a hang past its own timeout budget. |
| 6 | **Non-Studio tool never reaches the plugin** | `OFFICE_AGENT=rin-m2test-anyone`. Stdin: `{"tool_name":"Read","tool_input":{"file_path":"C:\\x.txt"}}` (also try `Bash`, `mcp__claude_ai_Notion__notion-search`). | `exit 0`, **no HTTP call made** to `/plugin/studio-lease/status` (assert via a request counter/mock on the status route, or by pointing at an unreachable port and confirming the hook still returns instantly instead of timing out — step 2 of design.md §6.2's own dispatch: regex `^mcp__Roblox_Studio__` must not match, so it returns before ever reaching step 4). Output is a no-opinion pass-through, matching `perm.js:17`'s pattern for `Read`/`Glob`/`Grep`. |
| 7 | **Lease expires exactly during the check (TTL boundary)** | `OFFICE_AGENT=rin-m2test-late`. Pre-step: `acquire {agent:"rin-m2test-early", studioId:"rin-m2test-<ts>", ttlSec:1}`, sleep 1.5s (past `expiresAt`), then invoke hook. Stdin: `{"tool_name":"mcp__Roblox_Studio__screen_capture","tool_input":{}}` | `exit 0`, stdout `permissionDecision:"allow"` — spec.md §5 test #2 established TTL is enforced lazily on read, so `status?agent=` must already report the expired lease as free (`allowed:true`) by the time the hook's GET lands, same as case 3. |

## Notes for the runner

- Cases 1/2/7 create real leases; **release every `studioId=rin-m2test-*` lease created**, even on assertion failure, via `POST /plugin/studio-lease/release {studioId}` in a `finally`.
- Case 4's "unreachable daemon" must not touch the real daemon other tasks may be using — point the hook's target URL/port at a value that is unreachable by construction (closed port), not by stopping the shared daemon process.
- None of these cases touch `workspace/.claude/settings.json` or invoke the hook through the real Claude Code hook pipeline — they exec `pretooluse.js` directly as a child process, which is sufficient to verify its own contract before it is ever wired in.
