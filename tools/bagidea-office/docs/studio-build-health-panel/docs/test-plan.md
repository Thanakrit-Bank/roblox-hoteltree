# Studio Build Health Panel — test plan (M1, `scan`)

Owner: Rin drafts this at M1; Souta implements the tests alongside the build
at M2 (`milestones.md`); Rin runs acceptance against it at M3 (card
`wmubpmesom`). Every test traces to a rule in `spec.md`. Two tiers per the
assigning card: offline (mock snapshot JSON) and one live read-only round.

## Offline fixtures (M2 must provide these — no live Studio required)

- **Fixture A — empty**: `{parts: []}` snapshot shape.
- **Fixture B — small place with 2 duplicate-name pairs + 3 unanchored
  pieces**: hand-built tree exercising §1 (two sibling groups sharing a
  name) and §2 (three `Anchored=false` parts, at least one inside each
  exclude category from the table in `spec.md §2`, so the fixture also
  proves the exclude logic doesn't over- or under-count).
- **Fixture C — large place, ~30k parts**: synthetic generator (flat loop
  building N sibling parts) to check `scan`'s wall-clock stays reasonable
  and `truncated`/`durationMs` reporting behaves — this is a timing check,
  not a correctness check.
- **Mock Studio log** + **mock `ship-board status`** — reuse the same test
  doubles Studio Save Guard's own M1 test plan already specified (mock log
  file variants, mock lease/ship-board HTTP responses) — no need to
  reinvent them.

## A. Reaching Studio (spec §0)

| # | scenario | expect |
|---|---|---|
| A1 | `get_studio_state` (mocked) reports Play mode | `scan` returns `{ok:false, reason:"studio-in-play"}` **before** any `execute_luau` call is attempted (assert the mock chunk-runner was never invoked) |
| A2 | `get_studio_state` reports Edit mode | `scan` proceeds to build and send the chunk |
| A3 | the borrowed-turn call exceeds 6 minutes (simulated) | `scan` reports a timeout failure, not a false success |
| A4 | static check of the chunk-builder + prompt-builder | both pass through an `assertReadOnly`-equivalent guard; a chunk containing any of `SavePlace`, `PublishPlace`, `SaveToRoblox`, `:Save(`, `SaveAs`, `DataModel:Save`, `StartPlay`/`:Play(` throws before being sent |
| A5 | `scan` called with no `studio-lease` held by the caller at all | still proceeds (lease is **not required** for a read-only scan, per §0.4) |

## B. Duplicate-name rule (spec §1)

| # | scenario | expect |
|---|---|---|
| B1 | Fixture B: two `Dummy` siblings under `Workspace.Cookie Zone`, two `Part` siblings under `Workspace.Model#3` | both groups reported, each with full path + count 2 |
| B2 | a name ending in `#3` (e.g. `Model#3` itself, one instance) compared against a bare `Model` elsewhere | **not** merged into one group — `#`-suffixed names are excluded from matching per the exclude rule |
| B3 | Fixture A (empty) | `duplicateNames: []`, no error |
| B4 | a group of 14 same-named siblings (mirrors the real `Dummy` case) | reported as one group with `count:14` and all 14 full paths listed |
| B5 | `data/exclude-names.json` edited to add a literal name, no code change, plugin restarted/reloaded | that name is skipped in the next `scan` — proves the exclude list is config-driven, not hardcoded |

## C. Should-be-anchored rule (spec §2)

| # | scenario | expect |
|---|---|---|
| C1 | Fixture B: one unanchored part that is a non-root rig piece under a `Humanoid` model | excluded, not reported |
| C2 | Fixture B: the same rig model's `HumanoidRootPart`, also unanchored | **reported** (root is never excluded) |
| C3 | an unanchored part under `Workspace.AntVoxel_BagIdea_V3` | excluded |
| C4 | `ServerStorage.FlyingCarpet.Handle` (was `StarterPack.FlyingCarpet.Handle` before place v4287), unanchored | excluded |
| C5 | an unanchored part under a `Tool` currently parented to a live `Player`'s character (mocked) | excluded |
| C6 | an unanchored part with no matching exclude category | reported, with full path |
| C7 | `data/anchor-exclude.json` edited to remove one of the four default categories, no code change | that category's parts now appear as findings in the next `scan` |
| C8 | one of the two removed-from-exclude items from the 2026-09-21 answer (a CEO test plate path, or a drop-material folder path), now anchored, appears anchored in the fixture | **not** flagged (it's anchored — nothing to report); separately, static check confirms `anchor-exclude.json`'s shipped default does **not** contain either of those two paths |

## D. Save-proof (spec §3) — reusing Save Guard's own libs

| # | scenario | expect |
|---|---|---|
| D1 | mock log with a `Saved new changes` line at T1, `scan` run at T2 > T1 | `saveProof.lastSavedAt` = T1 |
| D2 | mock `ship-board status` reporting 3 pending-publish saves for the place | `saveProof.pendingPublishCount = 3` |
| D3 | no bracketing before/after snapshot exists for this place | `saveProof.editsSinceLastSave = "unknown"` — never guessed as `true` or `false` |
| D4 | two `scan` runs exist in `data/history.json`, one before and one after the last save timestamp, with differing snapshots | `editsSinceLastSave = true` |
| D5 | same as D4 but snapshots identical | `editsSinceLastSave = false` |
| D6 | static check of `scan`'s whole code path | no call to `uia_save.ps1`, no `Invoke()` on any menu item, no reference to `"Save to Roblox"` as an action — `scan` only *reads* Save Guard's log/lease/ship-board data |

## E. Result shape + storage (spec §4)

| # | scenario | expect |
|---|---|---|
| E1 | a completed scan | written to `data/scans/<id>.json` matching the documented shape exactly |
| E2 | after several scans | `data/history.json` has one summary entry per scan, newest first, and does **not** grow to contain full part lists (only summary counts) |
| E3 | Fixture C (30k parts) | `truncated` and `durationMs` populated; scan does not crash or hang the test run |

## F. Forbidden list (spec §5) — static checks

| # | scenario | expect |
|---|---|---|
| F1 | static check of M2 source | no `SendKeys` call anywhere in `scan`'s files |
| F2 | static check of M2 source | `app/plugins/studio-save-guard/**` is imported/required, never copied-and-modified; a diff of that folder before/after M2's build is empty |
| F3 | static check of M2 source | no edits to any file under `daemon/` |
| F4 | static check of M2 source and its test suite | no `git commit`, no `Play`/`start_stop_play` call, no `Save`/`Publish` call anywhere reachable from `scan` |

## G. Timing budget

`scan`'s single-pass tree walk should complete well inside the 6-minute
job timeout for a place the size of the real target (32k+ parts,
`out/anchor_audit_souta_20260921.md`) — Fixture C's synthetic 30k-part case
is the proxy for this in the offline suite; no live timing assertion is
needed beyond §H below actually finishing.

## H. Live round (1 pass, M3 acceptance) — place `136109169657302`

Read-only. No Save, no Publish, no Play.

1. Confirm Studio is in Edit mode (`get_studio_state`) before anything else.
2. Run `scan` once against the real place, default scope.
3. **Duplicate names**: spot-check against the known case — the `Dummy`
   group under `Workspace.Cookie Zone` (or wherever it currently lives)
   should still appear if it hasn't been renamed since 2026-09-21.
4. **Unanchored count**: non-excluded `Anchored==false` should be **≈ 1**
   (the live-player exception), matching the post-fix baseline in
   `spec.md §2` and `out/anchor_fix_souta_20260921.md`'s final table. A
   number wildly different from 1 is itself a finding to report, not a test
   failure to silently retry past.
5. **Save-proof**: `lastSavedAt` should match one of the two logged save
   timestamps from `out/anchor_fix_souta_20260921.md`
   (`2026-09-21T16:25:05.499Z` or `2026-09-21T16:51:07.283Z`) unless a save
   has happened since — cross-check against Ship Board's own `history`
   command for the place before treating a mismatch as a bug.
6. Confirm the whole run produced zero property writes — no `Anchored`,
   `CFrame`, or any other property was set anywhere (verifiable by the
   chunk itself containing no assignment statements, per §0's
   `assertReadOnly`).
