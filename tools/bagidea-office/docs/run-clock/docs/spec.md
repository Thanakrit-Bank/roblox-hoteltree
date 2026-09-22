# Run Clock — spec (M1)

Status: **spec**, not yet built. Owner of this file: Rin (M1). Owner of the
build: Souta (M2), see [`milestones.md`](milestones.md).

Plugin id: `run-clock`. Lives at `plugins/run-clock/` in the office root once
M2 lands (this project folder is the design workspace, not the deploy
location).

Assigned by Shino (Director) to Rin specifically — card `wmubpk90tj`. Not an
implement task: no code, no daemon/godot/shell/cli edits. Everything a
plugin can do without touching core (`docs/guide/plugins.md` §Hooks,
§Built-in HTTP routes).

Problem this closes: the daemon kills a run at 30 minutes
(`RUN_TOTAL_MS`, `daemon/server.js:49`) and after 5 idle minutes, with no
warning visible to the agent inside the run. Real case, 2026-09-21: Souta
was cut off mid-report, after the anchor fix was done and saved, while
writing `out/anchor_fix_souta_20260921.md` and returning the lease (see that
file's "สิ่งที่ Shino ปิดให้หลังโดนตัด" section — Shino had to clean up a
lease left by a session that died mid-turn).

---

## 0. Time source — `data/runs.json`, no guessing

The daemon already broadcasts everything needed; this plugin listens, it
never polls the daemon for "how long has this been running":

- `onEvent("task.started", evt)` — `evt` carries `{agent, task, session,
  title}` (`daemon/server.js:2283`, also `:4105` for the sub-agent path).
  On this event, write/merge into `data/runs.json`:
  ```json
  { "<task>": { "agent": "...", "session": "...", "startedAt": 1758500000000, "firedCheckpoints": [] } }
  ```
- `onEvent("task.completed" | "task.failed", evt)` — delete
  `data/runs.json[evt.task]`. A finished task has no clock; the next run of
  that same task id gets a fresh `task.started` and a fresh entry.
- **Silence rule**: if a hook or route asks about a `task` with no entry in
  `data/runs.json`, the answer is `{ok:true, running:false}` — never
  fabricate a `startedAt`. `onEvent` is fire-and-forget per
  `docs/guide/plugins.md` ("a throw is logged and never reaches another
  plugin"), so a plugin restart mid-run legitimately loses that run's clock
  until its next event; that is an accepted gap, not a bug to guess around.
- `data/runs.json` is a plain object keyed by task id, not an array — task
  ids are already unique (`daemon/server.js` uses them as map keys
  throughout, e.g. `runChildren.set(task, ...)`).

## 1. Checkpoint hook — PostToolUse, fires at most once per threshold

New hook file `plugins/run-clock/hook/posttooluse.js`, registered as a
**new** `PostToolUse` array in `workspace/.claude/settings.json` (none exists
today — see `settings.json` currently having only `PreToolUse`). No
`matcher` (`"-"` in Hook Integrity Watchdog's manifest vocabulary): it must
see every tool call, since the clock is about wall time, not which tool ran.

On every invocation:

1. Read `OFFICE_TASK`, `OFFICE_AGENT`, `OFFICE_SESSION` from its own env —
   these ride down to the hook process because `spawnAgent` sets them on the
   agent's child (`daemon/server.js:2380-2384`) and the CLI's PostToolUse
   hook is spawned as a child of that same process tree, inheriting them.
2. `GET /plugin/run-clock/remaining?task=<OFFICE_TASK>` (§4). If the daemon
   doesn't answer inside the hook's own budget (§3), exit 0 with no stdout —
   "no opinion", exactly like `plugins/studio-lease/hook/pretooluse.js`'s
   fail-open pattern.
3. The route computes `elapsedMs = now - startedAt` and
   `capMs = Number(process.env.OFFICE_RUN_TOTAL_MS) || 30 * 60000` — same
   default and same env var the daemon itself reads at `server.js:49`. Since
   `OFFICE_RUN_TOTAL_MS` is not one of the vars `spawnAgent` explicitly sets,
   it only reaches the child if it was present in the daemon's own process
   env (`spawnAgent`'s `env: {...process.env, ...}` spreads the daemon's env
   first, `server.js:2388`) — that is the daemon-operator override path
   (same shape as `STUDIO_LEASE_PORT`/`BAGIDEA_PORT` in the lease hook), not
   a per-run knob. Normal runs get the 30-minute default.
4. Checkpoints are **fixed minutes remaining before the cut**, not a ratio of
   it: thresholds are `capMs - {15, 8, 5, 2} min`. Against the default
   30-minute cap that is exactly minutes 15 / 22 / 25 / 28, which is where
   the ids come from. Judgment call (Rin, this spec; corrected in M3 after
   Souta's arithmetic — see `out/rc_m3_rin.md` §3): the whole point of the
   25-minute entry is "5 minutes before the cut" (§2's T-5), and only a fixed
   offset keeps that true when `capMs` differs. Scaling by ratio kept a
   constant *share* of the cap in reserve instead (83.3% of a 10-minute cap
   is 1.67 min before the cut, not 5), so ratio was the wrong arithmetic for
   the stated intent. A cap smaller than an offset (a 10-minute cap vs. the
   15-minute offset) puts that threshold at or before minute zero: that
   checkpoint simply never fires, rather than firing at elapsed 0.
5. A checkpoint fires the first time `elapsedMs` crosses one of the four
   thresholds for this `task` — checked against `firedCheckpoints` in
   `data/runs.json[task]`, appended immediately so a burst of tool calls in
   the same minute cannot double-fire. Message (one line):
   `⏱ Run Clock: ผ่านไป {elapsedMin} นาที เหลือ ~{remainMin} นาทีก่อน daemon ตัดที่ {capMin}`
6. When a checkpoint just fired, stdout is
   `{"hookSpecificOutput":{"hookEventName":"PostToolUse","additionalContext":"<message>"}}`.
   Otherwise: no stdout, exit 0 (same "silent unless there's something to
   say" contract as the lease hook's `allow()`).

## 2. Landing Checklist at T-5 — ask, never assume

At the checkpoint five minutes before the cut — `capMs - 5min`, the "25"
entry (see §1.4's fixed offsets) — the hook's `additionalContext`
is a checklist, not just the one-line message, built from two live queries
— both required, both reported by failure mode, never silently skipped:

- `POST /plugin/ship-board/cmd {"cmd":"status"}` — git dirty file count and,
  per Roblox place, saves pending publish (`plugins/ship-board/index.js`
  `statusCmd()`).
- `POST /plugin/studio-lease/cmd {"cmd":"status","args":"agent=<OFFICE_AGENT> session=<OFFICE_SESSION>"}`
  — whether this session currently holds a lease (`holds` entries scoped to
  `session`, per `studio-lease`'s M4 session-scoping in
  `plugins/studio-lease/index.js`).

Checklist assembly rules:

| condition | line added |
|---|---|
| `studio-lease status` shows a `holds` entry for this `session` | "คืน lease ก่อนหมดเวลา (studio-lease release)" |
| that held lease's place has uncommitted Studio edits (git dirty or unpublished saves per ship-board) | "เซฟผ่าน Save Guard ก่อนโดนตัด ถ้ามี edit ค้าง" |
| always (T-5 is close enough that these are never wrong to say) | "เขียนรายงาน" · "append notes.md 1 บรรทัด" |
| `ship-board status` call fails/times out | "ship-board ไม่ตอบ — เช็ค git/publish เองก่อนหมดเวลา" (never omitted, never presented as "nothing pending") |
| `studio-lease status` call fails/times out | "studio-lease ไม่ตอบ — เช็คว่าถือ lease ค้างอยู่ไหมเอง" |

This is the one checkpoint allowed to make two outbound HTTP calls instead
of zero; §3's timeout budget still applies to the pair together.

## 3. Hook time budget

- `settings.json` timeout for the new `PostToolUse` entry: 5 seconds
  (mirrors the lease hook's own internal `HARD_TIMEOUT_MS` discipline, just
  tighter since PostToolUse runs on every tool call, not just Studio ones).
- Internally: a hard timer (same pattern as `pretooluse.js`'s `hardTimer`)
  that, if the daemon hasn't answered by ~3s, exits 0 with no stdout —
  silent, not a broken checkpoint recorded as fired.
- A daemon that is down or slow must never block the tool call it's
  attached to — the hook can only add `additionalContext`, it has no
  `permissionDecision` field, so there's no path by which it could deny or
  stall a tool the way `PreToolUse` can. Still: never make the user wait —
  fail-open means "return fast with nothing to say."

## 4. Commands and routes

- `GET /plugin/run-clock/remaining?task=<id>` — `{ok, running, elapsedMs, remainingMs, capMs}` or `{ok:true, running:false}`.
- `POST /plugin/run-clock/cmd {"cmd":"status"}` — every task currently in `data/runs.json` with elapsed/remaining.
- `POST /plugin/run-clock/cmd {"cmd":"history"}` — checkpoints already fired, per task, newest first (persisted separately from `runs.json` so history survives a task's completion — `runs.json` entries are deleted on completion per §0, `history` is append-only and keeps `task`, `agent`, `checkpoint`, `at`).
- `panel.html` — one small clock per active run: elapsed/remaining bar, ticks at each fired checkpoint. Read-only, no controls (no button starts/stops a run — that's the daemon's job, not this plugin's).

## 5. Forbidden (enforced, not just stated)

- No edits to `daemon/*`, `godot/*`, any shell/cli files — this ships as a plugin only.
- No edits to the two existing `PreToolUse` entries in `workspace/.claude/settings.json`, and no reordering them — the new hook is a new `PostToolUse` array, added after, never touching the `PreToolUse` block Hook Integrity Watchdog already fingerprints. M2's acceptance must include a `hook-integrity-watchdog check` call that still answers `ok:true` after the new hook is installed.
- No daemon restart to pick up the change (plugins reload via `POST /plugins/reload`; hooks in `settings.json` take effect on the next Claude Code turn without a daemon restart).
- No commits from this plugin or its build.
