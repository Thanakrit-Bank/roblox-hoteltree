# Studio Build Health Panel — spec (M1, `scan` command)

Status: **spec**, not yet built. Owner of this file: Rin (M1). Owner of the
build: Souta (M2), see [`milestones.md`](milestones.md).

Plugin id (planned): extends `studio-save-guard` in place, or ships as a
sibling plugin that reuses its libs — Souta's call at M2 (§0 doesn't require
picking this now; either way it reuses `studio-save-guard`'s existing
`lib/logscan.js` + `lib/tailreader.js` untouched, per the assigning card).
This project folder is the design workspace, not the deploy location.

Assigned by Shino (Director) to Rin specifically — card `wmubpk8gsi`. Not an
implement task: no code, no Studio. Builds on 💾 Studio Save Guard v0.1.0
(real plugin at `app/plugins/studio-save-guard/` — read-only reference, must
not be edited by this spec or its M2 build).

---

## 0. Reaching Studio — borrowed agent turn, read-only

A plugin has no MCP client (`save-preview-gate`'s own tech-spike hit this
wall first). `scan` follows `save-preview-gate`'s exact pattern
(`plugins/save-preview-gate/lib/job.js` + its `luau/snapshot.lua` + its
`/snapshot` route):

1. `scan` builds a **read-only** `execute_luau` chunk (walks the requested
   scope — default `Workspace, ReplicatedStorage, ServerStorage, StarterPack`,
   matching the scope of `out/anchor_audit_souta_20260921.md`) and a one-turn
   prompt, both run through an `assertReadOnly(text, what)` guard identical
   in spirit to `save-preview-gate/lib/job.js`'s `FORBIDDEN` list (`SavePlace`,
   `PublishPlace`, `SaveToRoblox`, `:Save(`, `SaveAs`, `DataModel:Save`, plus
   `StartPlay`/`:Play(`-shaped tokens since scan must also refuse Play, not
   just refuse saving).
2. **Which agent runs the turn**: whichever agent already holds
   `mcp:roblox_studio` and is free — `ctx.runClaude(agentId, prompt, opts)`
   (`docs/guide/plugins.md`'s `ctx` table) the same way `save-preview-gate`
   does. The spec does not hardcode a specific agent id; M2 picks the same
   selection strategy `save-preview-gate` already uses (read its `job.js`
   caller for the exact mechanism) so `scan` doesn't invent a second one.
3. **Timeout**: 6 minutes, matching `save-preview-gate`'s job timeout — a
   full-tree walk of a place this size (32k+ BaseParts per the 2026-09-21
   audit) is the same order of work as a snapshot.
4. **Lease**: `scan` is read-only, so it does **not require** holding
   `studio-lease` to run — a lease is for driving/changing Studio, and `scan`
   changes nothing. But it **must refuse to run while Studio is in Play**:
   the borrowed turn calls `get_studio_state` first (same as
   `save-preview-gate`'s prompt step 1) and if the mode is not Edit, `scan`
   reports `{ok:false, reason:"studio-in-play"}` and makes no `execute_luau`
   call at all. Judgment call (Rin, this spec): Play means live players own
   world state (§2 already has to special-case player-owned parts), and a
   full-tree walk during Play risks colliding with in-flight replication —
   refusing outright is simpler and safer than trying to scan around it.
5. The chunk returns one JSON string with everything §1–§3 need computed
   client-side from a single tree walk (not three separate walks) — same
   efficiency reasoning as the anchor audit's own single-pass count.

## 1. "ชื่อซ้ำ" (duplicate name) rule

**Rule**: count sibling `Instance`s under the same immediate parent whose
`Name` matches exactly, across every class, **except** the exclude list
below. Report as full path + count per group (e.g.
`Workspace.Cookie Zone.Dummy` ×14, matching the real case in
`out/anchor_audit_souta_20260921.md`).

**Exclude list (Rin's judgment, with reasoning)**:

- Any name containing `#` followed by digits (Roblox's own de-dup suffix,
  e.g. `Model#3`, `Model#7` — these are already-unique names by
  construction; counting them as "duplicates" of a bare `Model` would be
  wrong, they don't collide).
- Terrain (not an Instance with siblings in the same sense).
- **Not excluded, on purpose**: generic single-word names like `Part`,
  `Union`, `Mesh` under the same parent — the card asks "should `Part` named
  `Part` under the same Model count?" and the answer here is **yes, count
  it**. Reasoning: a name collision is a name collision regardless of how
  generic the name is; excluding "boring" names would hide real cases where
  someone can't reliably reference "the Part called Part" via
  `WaitForChild`/`FindFirstChild` without ambiguity — the same class of bug
  as the 14 duplicate `Dummy`s already found. If this floods reports with
  noise in practice, that is themselves a finding worth surfacing (a
  builder folder that never names anything), not something to filter out
  silently at scan time. `scan`'s exclude list ships as `data/exclude-names.json`
  (a plain array of literal names or `/regex/` strings) so this default can
  be adjusted **without a code change**, per the card's requirement that
  exclusions be config, not hardcoded.

## 2. "ควร anchor แต่ไม่ anchor" (should-be-anchored) rule

**Rule**: report every `BasePart` where `Anchored == false` **except** the
four categories the CEO confirmed on 2026-09-21
(`out/anchor_fix_souta_20260921.md` "exclude สุดท้าย" + its final counts):

| # | excluded category | how `scan` recognizes it |
|---|---|---|
| a | Rig pieces of a `Humanoid`-owning model, except `HumanoidRootPart` | ancestor chain contains a `Model` with a `Humanoid` child; part name ≠ `HumanoidRootPart` |
| b | `AntVoxel_BagIdea_V3` | path starts with `Workspace.AntVoxel_BagIdea_V3` |
| c | `ServerStorage.FlyingCarpet.Handle` (was `StarterPack.FlyingCarpet.Handle` until the carpet moved to ServerStorage in place v4287) | exact path match |
| d | Parts belonging to a live player (a `Tool`/character currently owned by a `Player`) | ancestor is a live `Player`'s `Character`, or a `Tool` currently parented under one — matches the "player who joined mid-session" case the audit's before/after table logged as "ไม่แตะ" |

This exclude list ships as `data/anchor-exclude.json` — an editable config
(paths, name patterns, and the humanoid/AntVoxel/FlyingCarpet/live-player
category flags), **not hardcoded** in the scan logic, per the card.
(As of 2026-12-13 the deployed `data/anchor-exclude.json` and the shipped
`config/anchor-exclude.default.json` still list the old
`StarterPack.FlyingCarpet.Handle` path; updating them is a separate,
CEO-approved plugin change, not a docs edit.) Two
items the CEO explicitly **removed** from the old exclude list on
2026-09-21 (the two CEO test plates, and the drop-material folders under
`Workspace`/`ServerStorage._Backup_Before_DropSystem_20260910`) must **not**
reappear in `anchor-exclude.json`'s default — they are anchored now and
`scan` should flag them again if they ever regress.

**Baseline to check M2's build against**: after Souta's 2026-09-21 fix,
non-excluded `Anchored==false` count ≈ 1 (the one live-player exception at
scan time) — this is the number `test-plan.md §H`'s live round checks
against.

**⚠️ Conflict with `docs/panel-design.md` §3.4 (Kaede/Souta's M0 mockup,
landed 2026-09-22 while this spec was being written) — M2 must follow this
section, not that one:**

- The mockup excludes *all* pieces under `Humanoid`/`Tool`/`Accessory`,
  including `HumanoidRootPart` — the CEO's actual 2026-09-21 answer only
  excludes non-root rig pieces; an unanchored `HumanoidRootPart` **must**
  still be reported.
- The mockup never mentions `AntVoxel_BagIdea_V3` or
  the FlyingCarpet handle (then `StarterPack.FlyingCarpet.Handle`, now
  `ServerStorage.FlyingCarpet.Handle`) as exclusions at all — under its rule
  those 48 intentionally-unanchored pieces (per CEO) would incorrectly show
  up as findings.
- The mockup adds a `hp_ignore_anchor` attribute escape hatch and a
  joint/constraint check (`WeldConstraint`/`Motor6D`/`Weld`/`HingeConstraint`)
  that are not part of the CEO's approved exclude list — the audit already
  confirmed this place has zero constraints of any kind
  (`out/anchor_audit_souta_20260921.md`), so the constraint check is moot
  today but should not be implemented as a substitute for the four
  CEO-approved categories.
- The mockup's example data still shows **2,030** unanchored pieces — that
  is the pre-fix 2026-09-21 audit number. The real place is at ≈1 post-fix;
  M2 should not treat the mockup's sample numbers as current truth.

This is a UX/example-data mismatch, not a code conflict yet (M0 is a static
mockup, no `scan` implementation exists), but Souta should reconcile
`panel-design.md §3.4`'s wording against this section before M2 starts
building, so the panel's copy doesn't advertise a rule the backend won't
implement.

## 3. "เซฟจริงหรือยัง" (save-proof) — reuse, never click Save

`scan` never saves anything. It reuses `studio-save-guard`'s own
`lib/logscan.js` (`scanLog`/`scanSince`) and `lib/tailreader.js`
(`createLogReader`) exactly as they are:

1. Read the current Studio log via `createLogReader().read(logPath)` (same
   append-only-aware tail reader Save Guard already uses).
2. `scanLog(text)` gives `{saved:[...], publish2:[...], noChanges:[...], errors:[...]}`
   — take the most recent `saved` entry's timestamp as "เซฟล่าสุดเมื่อ".
3. Cross-reference `POST /plugin/ship-board/cmd {"cmd":"status"}` for the
   place's "ค้าง publish กี่ครั้ง" count (Ship Board already tracks this per
   place, independent of `scan`).
4. "มี edit หลังเซฟไหม" is reported **only when knowable** — i.e. only if
   this same `scan` run (or a prior one, via `data/scans/` history) captured
   a snapshot *before* the last save timestamp and a snapshot *after* it
   that differs. Without two bracketing snapshots, `scan` reports
   `"editsSinceLastSave": "unknown"` rather than guessing — matching the
   card's rule elsewhere (§0's Landing-Checklist-style honesty: report a
   failure to know, don't report false confidence).
5. `scan` must never itself press Save — it is read-only end to end; no
   code path in it may call `uia_save.ps1` or invoke `"Save to Roblox"`.

## 4. Result shape + storage

```json
{
  "id": "scan_<timestamp>",
  "at": "<ISO>",
  "place": "136109169657302",
  "scope": ["Workspace","ReplicatedStorage","ServerStorage","StarterPack"],
  "duplicateNames": [ { "path": "Workspace.Cookie Zone", "name": "Dummy", "count": 14, "paths": ["Workspace.Cookie Zone.Dummy", "..."] } ],
  "unanchored": [ { "path": "Workspace...", "class": "Part" } ],
  "unanchoredExcludedCount": 138,
  "saveProof": { "lastSavedAt": "<ISO|null>", "pendingPublishCount": 0, "editsSinceLastSave": "unknown|true|false" },
  "truncated": false,
  "durationMs": 0
}
```

Written to `data/scans/<id>.json` plus an append-only `data/history.json`
index (id, at, place, summary counts only — mirrors `studio-save-guard`'s
own `history.json` pattern). Shape aligned with Kaede's
`docs/panel-design.md` if that lands in time (M2's job to reconcile if it
arrives after this spec; not a blocker for M1).

## 5. Forbidden (enforced, not just stated)

- No `Save`/`Publish`/`Play`/any property-writing call in the Luau chunk or
  the prompt sent to the borrowed agent — reuse `save-preview-gate`'s
  `assertReadOnly` pattern verbatim (throw before the chunk is ever sent, so
  a careless edit fails loudly here instead of quietly mutating the place).
- No `SendKeys` anywhere in `scan`'s own code path (it never touches the
  Studio window directly at all — it only talks through `execute_luau` on a
  borrowed turn).
- No edits to `daemon/*` or to `app/plugins/studio-save-guard/*` — `scan`
  reuses those libs by import/reference, never by copy-and-modify in place.
