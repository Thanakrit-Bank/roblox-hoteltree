# Studio Build Health Panel — milestones

Staffed by Shino, 2026-09-22 (notes.md). Rin leads spec + acceptance and
does not touch code (house rule — no script edits); Souta builds the
`scan` command and the Health Scan tab; Kaede's M0 mockup moved to Souta
after 5 rounds with no files in the project folder (notes.md). CEO can
override any of this. Across all milestones: no Play, no Save, no Publish,
no commit, no daemon restart, no more than 25 minutes per round.

| # | card | owner | due | scope |
|---|---|---|---|---|
| M0 | `wmubptpa0t` (was `wmubpk7voh`, Kaede) | Souta | 2026-09-22 | UX mockup + copy for the Health Scan tab. |
| M1 | `wmubpk8gsi` | Rin | 2026-09-22 | This folder: `docs/spec.md`, `docs/test-plan.md`, `docs/milestones.md`. Docs only, no code, no Studio. |
| M2 | `wmubplmrpk` | Souta | 2026-09-23 | Build `scan` (§0 borrowed read-only turn, §1 duplicate names, §2 anchor exclude list, §3 save-proof reuse, §4 result shape) in this project folder + offline tests from `test-plan.md` §A–G. No live Studio required for M2 itself. |
| M3 | `wmubpmesom` | Rin | 2026-09-24 | Acceptance review: M2's build checked against `spec.md` line by line, offline suite run and read by Rin herself, plus the live read-only round (`test-plan.md` §H) on place `136109169657302`. Rin does not edit Souta's code to fix findings; findings go back to Souta via notes.md. |
| M4 | `wmubpnz2ho` | Souta | 2026-09-25 | Deploy: install into `app/plugins/` (as an extension of `studio-save-guard` 0.2.0, or a sibling plugin — Souta's call), `POST /plugins/reload`, confirm Hook Integrity Watchdog still `ok:true`, and one more live read-only scan on `136109169657302` as deploy proof. Blocked on M3 passing. |

## Dependencies

```
M0 (Souta, UX) ─┐
                ├─▶ M2 (Souta, build) ──▶ M3 (Rin, acceptance) ──▶ M4 (Souta, deploy)
M1 (Rin, docs) ─┘
```

M2 can start once M1's spec exists (M0's mockup informs the panel tab but
isn't a hard blocker for the `scan` command itself, since §4's JSON shape
is spec'd independently of the UI). M3 needs a build to review. M4 is
gated on M3 passing.

## Definition of done, per milestone

- **M1 done when:** all three files listed above exist in this project
  folder, each of the spec's six required sections from the assigning card
  (§0 borrowed read-only turn, §1 duplicate names, §2 anchor + exclude list,
  §3 save-proof from logscan, §4 result shape, §5 forbidden) is traceable
  to a section in `spec.md`, the test plan covers both offline fixtures and
  one live round, and the card is moved to `done`.
- **M2 done when:** the `scan` command matches the spec's contract, reuses
  `studio-save-guard`'s `lib/logscan.js`/`lib/tailreader.js` without copying
  or modifying them, the exclude lists (`data/exclude-names.json`,
  `data/anchor-exclude.json`) are editable config rather than hardcoded, the
  offline suite (`test-plan.md` §A–G) exists and passes without a live
  Studio, and Souta hands the card to Rin for M3.
- **M3 done when:** Rin has checked the M2 build against every rule in
  `spec.md §5` (forbidden list) and every test in `test-plan.md`, witnessed
  the live read-only round (§H) on `136109169657302` with results
  consistent with the 2026-09-21 audit/fix baseline, and either clears the
  card (moving `wmubpmesom` to done and unblocking M4) or returns specific
  findings to Souta with citations to the spec section each one violates.
- **M4 done when:** the command is live under `app/plugins/`, reload
  confirmed, Hook Integrity Watchdog still reports `ok:true`, and one more
  live read-only scan against `136109169657302` has run post-deploy as
  proof with no property writes.

## Out of scope for all milestones

Play, Save, Publish, daemon restart, any edit to
`app/plugins/studio-save-guard/*` (imported/reused, not modified), git
commits. See `spec.md §5` for how each is enforced as an implementation
constraint rather than just a policy statement.
