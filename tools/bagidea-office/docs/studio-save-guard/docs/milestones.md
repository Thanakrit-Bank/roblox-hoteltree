# Studio Save Guard — milestones

Staffed by Shino, 2026-09-21 (notes.md line 137). Judgment call recorded
there: **Rin leads spec + acceptance and does not touch code** (house rule —
no script edits, see card `wmuaa5ga81a`); **Souta builds** (shipped
studio-lease 0.1.6/0.1.7 through its own M3/M4). CEO can override any of
this. Across all four milestones: **no commit, no Publish, no Play, no
daemon restart.**

| # | card | owner | due | scope |
|---|---|---|---|---|
| M1 | `wmubd5gzt6` | Rin | 2026-09-22 | This folder: `README.md`, `docs/spec.md`, `docs/test-plan.md`, `docs/milestones.md`. Docs only, no code. |
| M2 | `wmubd5h6y7` | Souta | 2026-09-23 | Build the plugin **in this project folder** (`workspace/projects/Studio Save Guard _plugin_/`, not yet under the office's `plugins/`) + the offline/mock acceptance tests from `test-plan.md` §A–G. No live Studio required for M2 itself. |
| M3 | `wmubd61jl8` | Rin | 2026-09-23 | Acceptance review: M2's build checked against `spec.md` line by line, offline test suite run and read, **plus the live dry-run witness** (`test-plan.md` §H) — Rin observes/confirms it, does not drive Studio herself beyond what read-only witnessing requires. Rin does not edit Souta's code to fix findings; findings go back to Souta. |
| M4 | `wmubd61xc9` | Souta | 2026-09-24 | Deploy: move the plugin into `app/plugins/studio-save-guard/`, `POST /plugins/reload`, and the full live proof run on Team Create place `136109169657302` (`test-plan.md` §H, non-dry-run). **Blocked on M3 passing** — do not start M4 until Rin's acceptance review clears. |

## Dependencies

```
M1 (Rin, docs) ──▶ M2 (Souta, build) ──▶ M3 (Rin, acceptance) ──▶ M4 (Souta, deploy)
```

M2 cannot meaningfully start without this spec; M3 cannot start without a
build to review; M4 is explicitly gated on M3 passing (see the card for M4:
"รอ M3 ผ่าน").

## Definition of done, per milestone

- **M1 done when:** all four files listed above exist in this project
  folder, the spec's five numbered requirements from the assigning card are
  each traceable to a section (`save` command incl. lease gate + UIA
  targeting + log proof; `status`/`history`; broadcast + Ship Board
  auto-call; the forbidden list; the two-tier acceptance test shape), and
  the card is moved to `done`.
- **M2 done when:** the plugin folder matches the spec's command surface,
  the offline test suite (`test-plan.md` §A–G) exists and passes without a
  live Studio, and Souta hands the card to Rin for M3.
- **M3 done when:** Rin has checked the M2 build against every row in
  `spec.md §4` (forbidden list) and every test in `test-plan.md`, witnessed
  the live dry-run (§H step 5), and either clears the card (moving `wmubd61jl8`
  to done and unblocking M4) or returns specific findings to Souta with
  citations to the spec section each one violates.
- **M4 done when:** the plugin is live under `app/plugins/`, reload
  confirmed, and the one non-dry-run live save against
  `136109169657302` from `test-plan.md §H` has run with the log-verified
  proof line captured and a Ship Board `saved` ledger entry to show for it.

## Out of scope for all four milestones

Publish, Play, daemon restart, changes to office core files, git commits.
See `spec.md §4` for how each of these is enforced as an implementation
constraint rather than just a policy statement.
