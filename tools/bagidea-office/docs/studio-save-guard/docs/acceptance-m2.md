# Studio Save Guard — M3 acceptance review (Rin)

Card: `wmubd61jl8`. Reviewer: Rin. Scope: read-only — spec vs. code, offline test
re-run, static grep for forbidden calls. Per the explicit instruction on the
delegating card (`wmube5zxdc`, item 6: "ห้ามขับ Studio จริง"), this review does
**not** drive a live Studio session — the §H live dry-run witness is deferred to
M4 (Souta), which already carries the live, non-dry-run §H proof run as its own
acceptance bar. `dryRun=1` behavior below is verified by code inspection plus the
offline tests that already exercise it (10, 11), not by a live UIA call.

## Verdict: **ผ่าน (PASS)**

No blocking findings. Two non-blocking notes at the bottom.

## 1. Offline test suite — re-run confirmed

```
node --test tests/guard.test.js tests/plugin.test.js
tests 36, pass 36, fail 0, duration ~665ms
```

Matches Shino's earlier 36/36. Re-ran independently from the project folder,
same result including live-log smoke test #31 against the real
`*_Studio_*_last.log` on this machine (`saved=2 publishType2=2 cloud=2`, read
only, no Invoke).

## 2. Spec §0 — lease gate

`plugin/lib/guard.js` `checkLease()` (lines 97–125):
- `allowed !== true` → 409, `reason:"held-by-other"`, `holder` from `blockedBy.agent`. ✓
- `allowed === true` but `holds` has no entry for the caller's `agent` → 409,
  `reason:"no-lease"`. ✓ — this is the "`allowed` alone is not enough" rule from
  spec §0, correctly implemented as a separate check (line 119).
- `leaseStatus` throw or non-2xx/`ok:false` body → 409, `reason:"lease-unreachable"`,
  never proceeds as if granted. ✓
- Tests A1–A5b (guard.test.js #2,3,4,5,5b) exercise all four shapes. Matches.

## 3. Spec §1.1 — step order / window targeting

- `uia_save.ps1` locates the window by walking `AutomationElement.RootElement`
  children filtered on `ClassName -eq 'RBX::Studio::MainWindow'` (lines 36–44) —
  never `Process.MainWindowHandle` / `AutomationElement.FromHandle`. Grepped all
  three `.ps1` files and `index.js`: every occurrence of `MainWindowHandle` /
  `FromHandle` is inside a comment explaining why it's avoided, none in
  executable code. ✓ matches §1.6.
- Menu item lookup: `AndCondition(ControlType=MenuItem, Name="Save to Roblox")`
  plus a second exact-name check before Invoke (line 74) — no substring/fuzzy
  match, so it cannot resolve to "Publish to Roblox". Grepped: the literal
  string `"Publish to Roblox"` appears only in comments/README/description,
  never as a search target. ✓ matches §1.1 step 3 and §4.
- `dryRun=true` stops after confirming the item exists + `IsEnabled`, before
  `Invoke()` (lines 78–82 of `uia_save.ps1`; `dryRunFlow` in guard.js never
  calls the non-dry `invoke({dryRun:false})` path). ✓
- Menu is collapsed on every exit path (success, dry-run, throw — lines 61–98),
  wrapped in try/catch so a failed Collapse never becomes the command's own
  failure. ✓ matches §1.1 step 4, test B5/B6 (guard.test.js #28).
- `retries` (default 2) bounds only the locate/menu/Invoke loop
  (`realFlow`/`dryRunFlow` attempt loops, guard.js lines 184–189, 223–235) —
  confirmed it does **not** wrap the log-poll loop (separate `for(;;)` below,
  no retry counter touches it). Matches §1.1/§1.5, tests F1–F3.
- `SendKeys`: zero executable occurrences anywhere in `plugin/`; every hit is a
  comment recording the 2026-09-20/21 trap. ✓ matches §1.1 and §4.

## 4. Spec §1.4 — log proof

- Offset recorded as `(readLog(logFile.path)||"").length` before the
  invoke-retry loop starts (`realFlow`, line 217), not cached across calls —
  matches "byte offset right before Invoke." Re-resolves the newest
  `*_Studio_*_last.log` on every `save` call (`listLogs()` called fresh inside
  `save()`, line 162) — matches D5, no cross-call caching (tests #19c, #21).
- Pass condition is exactly "`Saved new changes` appears once in the new
  bytes" (`delta.saved.length === 1` at line 262); `> 1` is a hard failure
  (`double-save`, line 254) rather than a pass. `publishType=2` and
  `StudioSavePlaceToCloud` are recorded as `corroborated` but never gate the
  decision (line 312). Matches spec's "do not match `publishType=2` alone as
  success" and the "exactly once" condition — this is the exact reading the
  delegating card asked me to confirm, and it's implemented as specified.
- "No changes detected" → `reason:"no-changes"`, treated as failure-to-prove,
  never a pass, no ship-board write (lines 264–274). The literal string
  captured by Souta during M2,
  `` `[FLog::Output] No changes to the place detected. Did not save.` ``,
  matches `logscan.js`'s `noChanges` regex exactly (line 24) — accepted per
  the delegating card's item 4.
- `placeName=` is optional (`str(a.placeName)`, guard.js line 133); on mismatch
  the run still succeeds (the log line is real evidence regardless of the
  caller's label) but sets `placeNameMismatch:true`, adds a `warnings[]` entry,
  and logs it server-side (lines 315–321) — never silent. Accepted per the
  delegating card's item 4: this is a reasonable reading of "flag, don't
  silently swallow," since `place` is a numeric id and the log only ever
  prints a name, so a hard string-equality gate on id vs. name would be
  meaningless.
- Stale/old success lines before the offset are excluded by construction
  (`scanSince` slices the text from `offset` before scanning, `logscan.js`
  line 78) — test #19b/D3 confirms a pre-existing line isn't counted.
- Log rotation mid-poll (`text.length < offset`) returns `reason:"log-rotated"`
  rather than guessing pass (lines 243–248) — not explicitly required by spec.md
  but consistent with its "never guess success" posture; no objection.
- Timeout path attaches `outputCapture` from `uia_output_grep.ps1` (read-only,
  confirmed no `Invoke()` calls in that script) before returning failure —
  matches the §1.4 fallback-attachment requirement.

## 5. Spec §1.5 — timeout/retries semantics

Confirmed against the card's item 3: `DEFAULT_TIMEOUT=30`, `DEFAULT_RETRIES=2`
(guard.js line 27–28) — matches spec's defaults table in §1. `retries` only
re-attempts the UIA locate/Invoke step; a log-poll timeout returns failure
without a second `Invoke()` (test #13/F3, and the code path has no call back
into the attempt loop after the poll `for(;;)` breaks). Matches.

## 6. Forbidden list (spec §4)

| forbidden | check | result |
|---|---|---|
| Publish | exact-name UIA match only; grepped, no substring/fuzzy match anywhere | ✓ |
| Play | `plugin.json` commands are `save/status/history/capture` only, no play/start/stop verb anywhere in `index.js` routes | ✓ |
| daemon restart | no reference to restart/reload/process exit in `plugin/` | ✓ |
| core office changes | plugin is self-contained under this project's `plugin/`; `index.js` only calls `studio-lease` and `ship-board` over `/plugin/<id>/cmd`, doesn't touch files outside `ctx.dataDir`/`ctx.pluginDir` | ✓ |
| `SendKeys "^s"` | zero executable occurrences, comment-only | ✓ |
| touching "Publish to Roblox" | exact-name match, no substring | ✓ |
| commit | `workspace/*` is gitignored at the office root (`git check-ignore` confirms), so nothing under this project can enter git; also verified `git status` shows no changes from this project | ✓ |

## 7. §2 status/history, §3 broadcast + Ship Board

- `status`/`history` shapes match spec §2 (place/agent filters, `limit` default
  30, newest-first) — tests #22–24.
- `emit()` broadcasts both a generic `plugin.event` and the named
  `studio-save-guard.saved`/`.failed` event with `holder/session/place/timestamp`
  populated (guard.js lines 79–91) — matches §3.1/§3.2 shape.
- Ship Board's `saved` is called exactly once, only from `succeed()` (i.e. only
  after the §1.4 pass condition is met) — never from any failure path, never
  from `dryRunFlow`. `dryRun=true` broadcasts a distinct `action:"dry-run"`
  event, not `.saved`/`.failed`-shaped success, and calls Ship Board zero
  times. Matches §3's "dry run proves wiring, does not claim a save happened."
- A failed dry run (UIA lookup throws under `dryRun=true`) does still emit a
  `.failed` event (`dryRunFlow`, line 195) — this is correct per spec: §3
  only exempts dry runs from the *success* broadcast/ledger call, not from
  failure reporting.

## 8. .ps1 encoding

All three scripts open with `EF BB BF` (UTF-8 BOM) — confirmed by byte
inspection, not just `file`/extension. Matches the standing rule that
BOM-less `.ps1` on this machine's PowerShell 5.1 corrupts Thai text.

## 9. Souta's two spec-open decisions (from the card)

1. **Pass condition = one `Saved new changes` line, `publishType=2` +
   `StudioSavePlaceToCloud` as corroborating only.** Matches spec §1.4's
   explicit instruction not to use `publishType` as the pass signal. Accepted.
2. **`retries` scoped to UIA-Invoke failures only, defaults 30/2.** Matches
   spec §1.1/§1.5 exactly and the card's own restated defaults. Accepted.

Both of Souta's M2→spec deltas listed in `out/ssg_m2_souta.md` §4 (timeout/retries
defaults, retries-scope, pass condition, publishType demotion, byte-offset
tracking, lease 409 shape, outputCapture on failure, broadcast shape, history
shape) were independently re-checked against the live code above and all hold.

## 10. §H live dry-run witness — deferred, not run

Per the delegating card's explicit constraint ("ห้ามขับ Studio จริง"), no live
Studio interaction was performed for this review. `dryRun=1`'s no-Invoke
guarantee is established by:
- code inspection (`uia_save.ps1` returns before the `InvokePattern` call when
  `-DryRun`, §3 above),
- offline tests #10/#11 (dry-run reaches the menu-item check, never invokes,
  never writes ship-board, is rejected the same as a real save when the lease
  isn't held).

The actual live §H run (Team Create place `136109169657302`, both the
non-dry-run save and the `dryRun=1` confirmation) is M4's own acceptance gate
per `docs/milestones.md` — M4 is explicitly blocked on this M3 clearing, and
should carry that live proof itself rather than M3 duplicating it under a
no-drive constraint.

## Non-blocking notes (not spec violations, just observations for Souta/CEO)

- `README.md`'s Status line still reads "M1 done, M2 pending" — Souta flagged
  this himself in `out/ssg_m2_souta.md` §7 as Rin's to update; leaving it as-is
  since updating `README.md` prose is a docs edit outside this review's
  read-only remit — flagging here instead so whoever moves M3→done also
  updates it.
- `logscan.js`'s `error` regex requires "fail/error" within 40 chars of a
  save/commit/publish/upload token — reasonable per its own comment (avoids
  false positives from in-game scripts printing "failed"), no test exercises a
  false-negative edge case for this, but it's not a spec requirement either;
  noting only as a possible future hardening, not a blocker.

## Disposition

M2 build matches `spec.md` and `test-plan.md` line by line, as far as this
read-only, no-live-Studio review can establish. Clearing card `wmubd61jl8` to
`done`, which unblocks M4 (`wmubd61xc9`, Souta) per `docs/milestones.md`'s
dependency chain.
