# Studio Save Guard — spec (M1)

Status: **spec**, not yet built. Owner of this file: Rin (M1). Owner of the
build: Souta (M2), see [`milestones.md`](milestones.md).

Plugin id: `studio-save-guard`. Lives at `plugins/studio-save-guard/` in the
office root once M2 lands (this project folder is the design workspace, not
the deploy location — see M4).

---

## 0. Contract with Studio Lease

Every command that touches Studio (`save`) MUST start by asking
[`studio-lease`](../../Studio%20Lease) whether the caller may drive Studio
right now:

```bash
curl -s -X POST http://127.0.0.1:8787/plugin/studio-lease/cmd \
  -H "content-type: application/json" \
  -d '{"cmd":"status","args":"agent=<agent> session=<session>"}'
```

The real response shape (from `plugins/studio-lease/index.js:407-439`) is:

```json
{
  "ok": true,
  "agent": "<agent>",
  "session": "<session>",
  "holds": [ { "studioId": "...", "agent": "...", "session": "...", "turn": "...", ... } ],
  "blockedBy": { "agent": "...", "session": "...", "studioId": "...", ... } | null,
  "allowed": true | false,
  "message": "✅ ... | 🔒 ..."
}
```

Save Guard's own pass condition, restated precisely:

- **Pass**: `body.allowed === true` **and** `body.holds` contains an entry
  whose `agent` equals the caller's `agent`. (`allowed:true` alone is not
  enough if `holds` is empty — that means nobody including the caller holds
  a lease, which is not "the caller may drive Studio", it is "no one is
  blocking, but no one has taken it either." `save` MUST NOT proceed without
  an actual held lease, since a save is a drive-Studio action.)
- **Fail (409)**: either `allowed === false`, or `allowed === true` with an
  empty `holds` for this agent. In both cases return the office-standard
  shape:

```json
{ "ok": false, "status": 409, "holder": "<blockedBy.agent or null>", "reason": "no-lease | held-by-other", "message": "<studio-lease's own message, passed through>" }
```

Save Guard never calls `studio-lease acquire` on the caller's behalf — that
would silently paper over a caller who forgot to take the lease. Acquiring
the lease is the caller's job, before it calls `save`.

---

## 1. `save` command

```
save agent=<id> session=$OFFICE_SESSION place=<placeId> [dryRun=false] [timeoutSec=30] [retries=2]
```

| param | required | default | meaning |
|---|---|---|---|
| `agent` | yes | — | the id whose lease is checked, and who is credited in the ledger/broadcast |
| `session` | yes | — | `$OFFICE_SESSION` of the caller; passed straight through to `studio-lease status` (see §0) |
| `place` | yes | — | the placeId being saved (for the ledger entry and the log-match; Save Guard does not open/switch places, it assumes Studio already has this place open) |
| `dryRun` | no | `false` | `true` runs steps 1–2 (lease check + locate the UIA target) and stops before Invoke — proves the wiring without touching the file. Never writes to the ledger or broadcasts `.saved`. |
| `timeoutSec` | no | `30` | how long to poll the Studio log for the success line before giving up |
| `retries` | no | `2` | additional UIA attempts if a step throws (menu not found, Invoke failed) — **not** retries of the whole save after a log-poll timeout (see §1.5) |

### 1.1 Step order

1. **Lease check** — §0. Fail fast with 409 if not satisfied. No UIA touched.
2. **Locate `RBX::Studio::MainWindow`** by walking UIA from the automation
   root, filtered by `ClassName`, exactly like
   `workspace/agents/oribe-souta/uia_capture.ps1` already does:

   ```powershell
   foreach ($w in $AE::RootElement.FindAll($TS::Children, [Condition]::TrueCondition)) {
     if ($w.Current.ClassName -eq 'RBX::Studio::MainWindow') { $h = $w }
   }
   ```

   **Never** resolve the window via `Process.MainWindowHandle` (what
   `uia_save.ps1` does today, see §1.6) — `uia_capture.ps1`'s own comment
   records why: when the File menu is left open, the process's
   `MainWindowHandle` can resolve to the **menu popup**, not the main
   window, and every subsequent `FindFirst` walks the wrong tree.
   If no element with that ClassName exists, fail with a clear "Studio
   window not found" error — never fall back to `MainWindowHandle`.
3. **Open File, invoke "Save to Roblox"** — find the `MenuBar` descendant,
   its `File` child, `Expand()` it, find the `MenuItem` descendant named
   exactly `"Save to Roblox"`, confirm `IsEnabled`, then `Invoke()` via
   `InvokePattern`. If `dryRun=true`, stop here (after confirming the item
   exists and is enabled) and return `{ok:true, dryRun:true, ...}` without
   invoking.
4. **Collapse the File menu** — Studio does not close it on its own after
   Invoke (confirmed by Souta's 2026-09-21 trap note in `uia_save.ps1`); give
   the save 2–3s to start, then call `Collapse()` on the same `File` element
   regardless of outcome (wrap in try/catch — a failed Collapse is logged,
   never thrown, since the save itself may already be in flight).
5. **Poll the log for proof** — §1.4.
6. **Broadcast + ledger** — §3, only after step 5 confirms success.

`retries` (default 2) applies to steps 2–3: if locating the window, the
MenuBar, File, or the "Save to Roblox" item throws, or `Invoke()` throws,
retry the whole locate-and-invoke sequence up to `retries` more times with a
short backoff before failing the command. Do not retry step 5 automatically
inside one `save` call — see §1.5.

**Never `SendKeys "^s"`, ever, on any retry or fallback path.** On this
machine's Thai keyboard layout, `^s` closed the open place outright on
2026-09-20 02:53. Any failure to reach the menu item is a failure to report,
not a reason to fall back to a key combo.

**Never touch "Publish to Roblox."** The UIA search for the menu item must
match on the exact name `"Save to Roblox"` — a fuzzy/substring match that
could also hit "Publish to Roblox" is a spec violation.

### 1.4 Reading proof from the log

Poll (don't tail-follow) the **newest** file matching
`%LOCALAPPDATA%\Roblox\logs\*_Studio_*_last.log` (newest by filename
timestamp or `LastWriteTime` — a new Studio session rotates to a new file, so
"newest" must be re-resolved on every `save` call, not cached). Read forward
from the **byte offset the poll started at** (record the file's length right
before/at step 3's Invoke) so an old, already-seen success line from a prior
save in the same session is never mistaken for this one.

Expected sequence, confirmed against a real log on this machine
(`0.739.0.7390687_20260921T123208Z_Studio_40EFF_last.log:5734-5757`):

```
[FLog::StudioKeyEvents] publish request routing through state machine (publishType=2)
[FLog::CreatorOutput] Saving to Roblox...
[DFLog::StudioPerformanceMeasurementsSummary] StudioPerformanceMeasurements summary for StudioSavePlaceToCloud: <ms>ms
[FLog::CreatorOutput] Saved new changes in "<place name>" to Roblox.
```

**Success condition**: the line
`[FLog::CreatorOutput] Saved new changes in "<placeName>" to Roblox.`
appears **exactly once** in the new bytes within `timeoutSec`. Do not require
the middle two lines — they're corroborating, not the proof — but do record
them in the result if seen, for debugging. Do not match `publishType=2` alone
as success; `publishType` values other than the save path exist and the
number is not documented as stable — treat it as a weak corroborating signal
only, never the pass condition.

**"No changes detected" is never a negative proof.** If Studio prints
something like "No changes detected" (or nothing at all) instead of the
`Saved new changes` line, `save` reports a **failure to prove**, not a
verified no-op — see the card and README §Why: Team Create places are
essentially never clean, so a real no-change state is itself suspicious and
must be surfaced as "could not confirm", not swallowed as a pass. Exact wording
TBD by Souta during M2 against whatever Studio actually prints in that case
(not observed in the log samples pulled for this spec — capture one during M2
and record it here or in the test plan).

**Fallback: Output pane capture.** If the log line is not found within
`timeoutSec`, before returning failure, capture Studio's Output pane (reuse
the approach in `uia_output_grep.ps1` — walk descendants of the real
`RBX::Studio::MainWindow`, collect `Name` text matching a save-related
substring) and attach it to the failure result as `outputCapture`, so a human
reviewing the failure has something to look at beyond "timed out." This is a
diagnostic attachment, not an alternate proof — a fallback capture showing
"Saving to Roblox..." without the final line is still a failure.

### 1.5 Timeout / retries

- `timeoutSec` (default 30) bounds the log poll in step 5 only.
- On timeout, `save` returns failure (§3.2) with the `outputCapture`
  fallback attached. It does **not** automatically re-invoke the menu item —
  a save that's slow but still running server-side must not be raced by a
  second Invoke. Re-running `save` is the caller's decision.
- `retries` (default 2) bounds UIA element-lookup/Invoke failures in steps
  2–3 only, as in §1.1.

### 1.6 Known divergence from Souta's current scripts

`workspace/agents/oribe-souta/uia_save.ps1` (as of 2026-09-21) resolves the
root via `[AutomationElement]::FromHandle($process.MainWindowHandle)`, not by
walking `RootElement` by `ClassName`. This spec requires the `ClassName`-walk
approach (matching `uia_capture.ps1`, not `uia_save.ps1`) because the
`MainWindowHandle` path is the one `uia_capture.ps1`'s own in-file comment
identifies as unreliable when a menu is left open. M2 should port the
`ClassName`-walk into the save path too, not reuse `uia_save.ps1` verbatim.

---

## 2. `status` and `history`

```
status
```
Returns whether a save round is currently in flight (Save Guard's own state,
not studio-lease's), the last `save` result (place, outcome, timestamp), and
the plugin version. Read-only, no UIA.

```
history [place=<id>] [limit=N]
```
Returns past `save` attempts newest-first (both succeeded and failed),
mirroring the shape of [Ship Board's `history`](../../Ship%20Board) —
`{place, agent, session, outcome, timestamp, note}` — so the two boards read
consistently. Default `limit` 30, matching Ship Board's convention.

---

## 3. Broadcast + Ship Board integration

### 3.1 On verified success (§1.4 success condition met)

Broadcast a `plugin.event`:
```json
{ "type": "plugin.event", "plugin": "studio-save-guard",
  "event": "studio-save-guard.saved",
  "holder": "<agent>", "session": "<session>", "place": "<place>",
  "timestamp": "<ISO8601>" }
```

Then call Ship Board automatically:
```bash
curl -s -X POST http://127.0.0.1:8787/plugin/ship-board/cmd \
  -H "content-type: application/json" \
  -d '{"cmd":"saved","args":"place=<place> by=<agent> note=studio-save-guard"}'
```
(per Ship Board's own contract, `saved` just records the ledger entry — Save
Guard is the thing that actually proved the save happened, per §1.4).

`dryRun=true` runs never broadcast `.saved` and never call Ship Board
`saved` — a dry run proves the wiring, it does not claim a save happened.

### 3.2 On failure (lease denied, UIA error after retries, or log-poll timeout)

Broadcast:
```json
{ "type": "plugin.event", "plugin": "studio-save-guard",
  "event": "studio-save-guard.failed",
  "holder": "<agent>", "session": "<session>", "place": "<place>",
  "timestamp": "<ISO8601>", "reason": "<short code>", "message": "<detail>" }
```
No Ship Board call on failure — an unverified save must not be recorded as
shipped.

---

## 4. Forbidden — restated as implementation constraints

| forbidden | where the constraint lives |
|---|---|
| Publish | §1.1 step 3: exact-name match on `"Save to Roblox"` only |
| Play | no command in this plugin starts/stops play; M2 must not add one |
| daemon restart | this plugin never calls anything that restarts the daemon process |
| core office changes | plugin is self-contained under `plugins/studio-save-guard/`; it does not edit files outside its own folder |
| `SendKeys "^s"` | §1.1 step 3 and §1.5 — UIA `InvokePattern` only, never simulated keystrokes |
| touching "Publish to Roblox" | exact-name match, §1.1 step 3 and §4 row 1 |
| commit | M1–M3 are docs/build/review only; nothing in this project is committed to git without a separate, explicit go-ahead (card instruction) |

---

## 5. Acceptance tests

See [`test-plan.md`](test-plan.md) for the full list. Summary: every rule
above must have at least one test that would fail if the rule were broken,
runnable without Studio open (mocked log file + mocked `studio-lease`
reply), plus one live run against Team Create place `136109169657302`.
