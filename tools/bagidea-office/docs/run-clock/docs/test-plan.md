# Run Clock — test plan (M1)

Owner: Rin drafts this at M1; Souta implements the tests alongside the build
at M2 (`milestones.md`); Rin runs acceptance against it at M3 (card
`wmubpmffkn`). Every test traces to a rule in `spec.md`.

## Test doubles needed (M2 must provide these — offline, no live daemon)

- **Mock `onEvent` calls** — invoke the plugin's exported `onEvent(type, evt)`
  directly with synthetic `task.started`/`task.completed`/`task.failed`
  events; no real daemon broadcast needed.
- **Mock hook stdin/env** — the `posttooluse.js` hook reads `OFFICE_TASK` /
  `OFFICE_AGENT` / `OFFICE_SESSION` from env and (per Claude Code's
  PostToolUse contract) a JSON payload from stdin; tests set env vars and
  pipe fixture JSON in, capture stdout.
- **Mock `fetch`/HTTP client** — for the route calls the hook makes
  (`/plugin/run-clock/remaining`, and at T-5 `/plugin/ship-board/cmd` +
  `/plugin/studio-lease/cmd`) — injectable so tests never hit a real port.
- **Fake clock** — `Date.now()` override so `elapsedMs` can be set precisely
  without sleeping in tests.

## A. Time source (spec §0)

| # | scenario | expect |
|---|---|---|
| A1 | `onEvent("task.started", {task:"t1", agent:"a", session:"s"})` | `data/runs.json["t1"]` created with `startedAt` and `firedCheckpoints:[]` |
| A2 | `onEvent("task.completed", {task:"t1", ...})` after A1 | `data/runs.json["t1"]` deleted |
| A3 | `onEvent("task.failed", {task:"t1", ...})` after A1 | same as A2 — deleted |
| A4 | `GET /plugin/run-clock/remaining?task=unknown` (never started) | `{ok:true, running:false}` — never a fabricated `startedAt` |
| A5 | second `task.started` for the same `task` id after A2 (task re-run) | fresh entry, `firedCheckpoints` reset to `[]` |

## B. Checkpoint firing (spec §1)

| # | scenario | expect |
|---|---|---|
| B1 | task started, fake clock at `startedAt + 15min` (default 30min cap), hook invoked | fires checkpoint "15", `additionalContext` contains the one-line message with `elapsedMin=15` |
| B2 | same task, hook invoked again immediately (clock unchanged) | no stdout — checkpoint "15" already in `firedCheckpoints`, not fired twice |
| B3 | clock advances to `startedAt + 22min` | fires "22" only (not "15" again) |
| B4 | clock jumps straight from `startedAt + 5min` to `startedAt + 26min` (a big gap between tool calls) | fires only the checkpoints newly crossed (15, 22, 25) once each, in one hook call or across the next few — never re-fires an already-recorded one, never skips silently without recording |
| B5 | `OFFICE_RUN_TOTAL_MS=600000` (10 min cap) set | thresholds are `cap − {15,8,5,2}` min, i.e. −5 / 2 / 5 / 8 min elapsed — assert the T-5 entry ("25") fires at elapsed **5 min**, exactly 5 minutes before the 10-minute cap (not 8.33, and not at literal minute 25), that "22" fires at 2 min and "28" at 8 min, and that "15" — whose threshold is negative at this cap — never fires at all |
| B6 | clock past all four thresholds (`startedAt + 29min`, default cap) | no further checkpoint stdout — nothing after "28" is defined |

## C. Silence / fail-open (spec §0, §1.2, §3)

| # | scenario | expect |
|---|---|---|
| C1 | `/plugin/run-clock/remaining` unreachable (connection refused) | hook exits 0, no stdout, within the hard-timeout budget |
| C2 | `/plugin/run-clock/remaining` hangs past the hard timeout (~3s) | hook exits 0, no stdout, does not wait past its own hard timer |
| C3 | hook's own process env has no `OFFICE_TASK` (not an office-spawned run) | exits 0 silently, does not guess a task id |
| C4 | route asked about a task with `startedAt` present but no crossing yet | `{ok:true, running:true, elapsedMs, remainingMs, capMs}`, hook emits no stdout (no checkpoint due) |

## D. Landing Checklist at T-5 (spec §2)

| # | scenario | expect |
|---|---|---|
| D1 | at the T-5 checkpoint, `ship-board status` returns clean (no dirty files, no pending publish) and `studio-lease status` shows no `holds` for this session | checklist includes only the "always" lines (เขียนรายงาน / append notes.md), no lease/save lines |
| D2 | `studio-lease status` shows a `holds` entry for `agent=OFFICE_AGENT, session=OFFICE_SESSION` | checklist includes "คืน lease ก่อนหมดเวลา" |
| D3 | D2's held place also shows git-dirty or unpublished saves via `ship-board status` | checklist adds "เซฟผ่าน Save Guard ก่อนโดนตัด ถ้ามี edit ค้าง" |
| D4 | `ship-board status` call fails | checklist includes the explicit "ship-board ไม่ตอบ" warning line — not silently dropped, not reported as "nothing pending" |
| D5 | `studio-lease status` call fails | checklist includes the explicit "studio-lease ไม่ตอบ" warning line |
| D6 | both calls fail | both warning lines present, plus the "always" lines — checklist never comes back empty |

## E. Commands and panel (spec §4)

| # | scenario | expect |
|---|---|---|
| E1 | `POST /plugin/run-clock/cmd {"cmd":"status"}` with two tasks in `runs.json` | returns both with elapsed/remaining computed from the fake clock |
| E2 | `POST /plugin/run-clock/cmd {"cmd":"history"}` after several checkpoints fired across tasks (including a task since completed) | returns fired checkpoints for the completed task too — history survives `runs.json` deletion |
| E3 | `panel.html` load with `runs.json` empty | renders with no active-run rows, no error |

## F. Forbidden list (spec §5) — static checks

| # | scenario | expect |
|---|---|---|
| F1 | static check of M2 source | no file under `daemon/`, `godot/`, or any shell/cli path is modified by this change — diff touches only `plugins/run-clock/**` and the new `PostToolUse` block in `settings.json` |
| F2 | static check of `settings.json` after install | the two existing `PreToolUse` entries (`perm.js`, `studio-lease/hook/pretooluse.js`) are byte-identical and in the same order as before |
| F3 | `hook-integrity-watchdog check` run after install | responds `ok:true` |
| F4 | static check of M2 source and its own test suite | no `git commit`/`git push` invoked by any test or the plugin itself; no call to `POST /plugins/reload`-adjacent daemon-restart endpoints |

## G. Live proof (1 round, M3 acceptance)

Run any real office task (any agent) that runs past 15 minutes. Confirm:

1. A `task.started` for that task appears in the daemon log, and shortly after, `data/runs.json` gains an entry for it.
2. At minute 15 (± one tool call), the session log or transcript shows the injected `additionalContext` checkpoint line.
3. `POST /plugin/run-clock/cmd {"cmd":"status"}` during the run shows that task with the right elapsed range.
4. `GET /plugin/hook-integrity-watchdog/cmd {"cmd":"check"}` (or the equivalent status call) still answers `ok:true` with the new hook installed.
5. After the task completes, `data/runs.json` no longer has an entry for it, but `history` still lists the checkpoint(s) that fired.

No live run needs to reach 25/28 minutes deliberately just to prove this — a
run that happens to run long is enough; forcing one to run needlessly long
just to test the T-5 checklist would waste the very run-time budget this
plugin exists to protect.
