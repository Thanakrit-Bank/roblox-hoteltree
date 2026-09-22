# Studio Save Guard — test plan (M1)

Owner: Rin drafts this at M1; Souta implements the tests alongside the build
at M2 ([`milestones.md`](milestones.md)); Rin runs acceptance against it at
M3 (card `wmubd61jl8`). Every test below traces to a rule in
[`spec.md`](spec.md).

## Test doubles needed (M2 must provide these — no live Studio required)

- **Mock Studio log file** — a plain text file with lines shaped like the
  real sample captured for this spec (`spec.md §1.4`), placed wherever the
  `save` implementation is told to look via a test-only override of the log
  directory (do not hardcode `%LOCALAPPDATA%\Roblox\logs` into the code path
  under test — inject the path so tests can point at a fixture file). Needs
  at least three variants: (a) full success sequence, (b) `Saving to
  Roblox...` with no terminal `Saved new changes` line (timeout case), (c) a
  file with an *old* success line already present before the poll's start
  offset, to prove stale lines aren't mistaken for a new result.
- **Mock `studio-lease status` reply** — a stub HTTP responder (or an
  injectable client) returning the exact shapes from `spec.md §0`:
  `allowed:true` + `holds` containing the caller, `allowed:true` + empty
  `holds`, and `allowed:false` + `blockedBy`.
- **Mock UIA layer** — for the pure-logic tests (menu-name matching, retry
  counting, Collapse-always-runs), the UIA calls themselves should be behind
  an interface M2 can substitute in tests, since real UIA requires a live
  Studio window.

## A. Lease gate (spec §0)

| # | scenario | expect |
|---|---|---|
| A1 | `studio-lease status` returns `allowed:true`, `holds:[{agent:"me",...}]` | `save` proceeds past the lease check |
| A2 | `studio-lease status` returns `allowed:false`, `blockedBy:{agent:"other",...}` | `save` returns 409 immediately, `holder:"other"`, no UIA call attempted |
| A3 | `studio-lease status` returns `allowed:true`, `holds:[]` (no one holds it, including caller) | `save` returns 409 (own agent isn't in `holds`), no UIA call attempted — this is the "allowed alone is not enough" rule |
| A4 | `studio-lease` unreachable / errors | `save` returns 409-shaped failure, never proceeds to UIA as if lease were granted |

## B. Window/menu targeting (spec §1.1 steps 2–3)

| # | scenario | expect |
|---|---|---|
| B1 | root resolution walks `AutomationElement.RootElement` children filtered by `ClassName == "RBX::Studio::MainWindow"` | test asserts the implementation does **not** call `Process.MainWindowHandle` / `AutomationElement.FromHandle(process handle)` anywhere in the save path (code-inspection or mock-call-count test) |
| B2 | no element with that ClassName found | fails with a clear "Studio window not found" message; does not fall back to any other handle |
| B3 | menu item lookup uses exact name `"Save to Roblox"` | a mock tree containing both `"Save to Roblox"` and `"Publish to Roblox"` items resolves to the Save item only |
| B4 | `"Save to Roblox"` item missing from the mock tree | fails cleanly; never matches a different item as a fallback |
| B5 | after `Invoke()`, `Collapse()` is called on the File element | assert Collapse is invoked exactly once, both on the success path and on a path where step 5 (log poll) subsequently fails — Collapse must not depend on the outcome of the save itself |
| B6 | `Collapse()` itself throws | `save` still returns the log-poll's outcome (success or failure) — a Collapse error is caught/logged, never propagated as the command's own failure |

## C. No SendKeys / no Publish (spec §1.1, §4)

| # | scenario | expect |
|---|---|---|
| C1 | static check of the M2 source | no call to `SendKeys` (or any function wrapping it) anywhere reachable from `save`, including retry and fallback paths |
| C2 | static check of the M2 source | no code path that can `Invoke()` an element named `"Publish to Roblox"` — the only invoked name in the whole save path is the literal string `"Save to Roblox"` |
| C3 | `dryRun=true` | reaches step 3 (confirms item exists + enabled) but never calls `Invoke()`; returns `{ok:true, dryRun:true}`; no ledger write, no broadcast |

## D. Log proof (spec §1.4) — the mock-log tests

| # | scenario | expect |
|---|---|---|
| D1 | fixture (a): full success sequence appended after the recorded start offset | `save` succeeds; result includes the matched place name |
| D2 | fixture (b): `Saving to Roblox...` present, no `Saved new changes` line, `timeoutSec` elapses | `save` fails with a timeout reason; `outputCapture` fallback field is populated (mock the Output-pane capture too) |
| D3 | fixture (c): an old `Saved new changes` line exists **before** the recorded start offset, and nothing new is appended after it | `save` fails (does not treat the pre-existing line as new proof) — proves offset-tracking, not whole-file search |
| D4 | the `Saved new changes in "X"` line's place name X differs from the `place` argument passed to `save` | flag this as a spec gap for M2 to resolve explicitly (the spec does not currently say whether a name mismatch is a hard failure or a warning) — at minimum M2 must not silently treat it as unrelated success without logging the mismatch |
| D5 | log directory has multiple `*_Studio_*_last.log` files | `save` polls only the newest one, re-resolved at call time (not cached from a previous `save` call in the same process) |
| D6 | Studio prints something other than "Saved new changes..." for a genuine no-op save (exact string TBD during M2 — capture a real sample) | treated as failure-to-prove, not success; never short-circuits on absence of change as a pass (spec §1.4 "No changes detected is never a negative proof") |

## E. Broadcast + Ship Board (spec §3)

| # | scenario | expect |
|---|---|---|
| E1 | D1 (verified success) | `plugin.event` broadcast with `event:"studio-save-guard.saved"`, `holder`, `session`, `place`, `timestamp` all populated | 
| E2 | E1 | Ship Board `saved` command is called exactly once with matching `place`/`by` |
| E3 | D2/A2/A3 (any failure) | `plugin.event` broadcast with `event:"studio-save-guard.failed"` and a `reason`; Ship Board `saved` is **never** called |
| E4 | `dryRun=true` (C3) even though step 3 succeeded | neither `.saved` broadcast nor Ship Board call happens |

## F. Retries (spec §1.1, §1.5)

| # | scenario | expect |
|---|---|---|
| F1 | step 2/3 throws once, succeeds on the 1st retry, `retries=2` | `save` succeeds; retry count used ≤ `retries` |
| F2 | step 2/3 throws on every attempt through `retries` | `save` fails after exactly `retries+1` total attempts, not more |
| F3 | step 5 (log poll) times out | `save` does NOT auto-retry the whole command (no second `Invoke()`); returns failure once |

## G. Command surface — `status` / `history`

| # | scenario | expect |
|---|---|---|
| G1 | `status` with no save ever run | reports idle state, no last result, plugin version present |
| G2 | `status` called while a `save` is mid-flight (if M2's architecture allows concurrent calls) | reports in-flight, does not return a stale "idle" |
| G3 | `history` after several saves (mix of success/failure) | newest-first, respects `limit`, respects `place` filter, shape matches spec §2 |

## H. Live test (one run, real Studio — before M4 ships)

Run against **Team Create place `136109169657302`**, per the card. This is
the one test in this plan that needs Studio actually open and the place
actually loaded.

1. Acquire the studio-lease for the running agent/session first (outside
   Save Guard, per spec §0 — Save Guard does not acquire on the caller's
   behalf).
2. Make one trivial, visible edit in Studio (e.g. nudge a test part) so the
   save is not a no-op.
3. Call `save agent=<real agent> session=$OFFICE_SESSION place=136109169657302 dryRun=false`.
4. Confirm: the File menu visibly opens and closes on screen (or capture
   before/after screenshots via `uia_capture.ps1`-equivalent), the command
   returns success, the matched log line is the real
   `Saved new changes in "..." to Roblox.` from the actual newest log file,
   Ship Board's ledger shows a new `saved` entry for `136109169657302`, and
   **Publish was never invoked** (spot-check: place's last-published time on
   Roblox, or Ship Board's publish counter, is unchanged after the run).
5. Also run `save ... dryRun=true` once live, and confirm no file save
   actually occurs (no new `Saved new changes` line appears) and nothing is
   written to Ship Board.

This live run is the evidence Rin's M3 acceptance review (`wmubd61jl8`)
checks for — see the card: "acceptance review of M2 against spec + live
dry-run witness."

## Non-goals for this test plan

- Does not test `studio-lease` itself (that plugin has its own tests).
- Does not test Ship Board's own ledger math (only that Save Guard calls it
  correctly on success and never on failure).
- Does not cover Publish, Play, or daemon-restart behavior, since Save Guard
  must never reach any code path that touches them (see spec §4) — there is
  nothing to test there beyond C1/C2's static absence checks.
