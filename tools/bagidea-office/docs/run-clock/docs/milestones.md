# Run Clock — milestones

Staffed by Shino, 2026-09-22. Rin leads spec + acceptance and does not touch
code (house rule — no script edits); Souta builds. CEO can override any of
this. Across all milestones: no commit, no Publish, no Play, no daemon
restart, no edits to `daemon/*`.

| # | card | owner | due | scope |
|---|---|---|---|---|
| M1 | `wmubpk90tj` | Rin | 2026-09-22 | This folder: `docs/spec.md`, `docs/test-plan.md`, `docs/milestones.md`. Docs only, no code. |
| M2 | TBD (Souta) | Souta | — | Build the plugin in this project folder first (`workspace/projects/_ Run Clock/`), then install: `plugins/run-clock/` + the new `PostToolUse` hook entry in `workspace/.claude/settings.json` (appended after the existing `PreToolUse` block — never edited/reordered). Offline test suite from `test-plan.md` §A–F. No live run required for M2 itself. |
| M3 | `wmubpmffkn` | Rin | 2026-09-24 | Acceptance review: M2's build checked against `spec.md` line by line, offline suite run and read by Rin herself, plus the live proof (`test-plan.md` §G) witnessed on any real office run past 15 minutes. Rin does not edit Souta's code to fix findings; findings go back to Souta via notes.md. |
| M4 | TBD (Souta) | Souta | — | Confirm `hook-integrity-watchdog check` stays `ok:true` in production after install, and the panel renders for at least one real run. Blocked on M3 passing. |

## Dependencies

```
M1 (Rin, docs) ──▶ M2 (Souta, build) ──▶ M3 (Rin, acceptance) ──▶ M4 (Souta, confirm live)
```

M2 cannot meaningfully start without this spec; M3 cannot start without a
build to review; M4 is gated on M3 passing.

## Definition of done, per milestone

- **M1 done when:** all three files listed above exist in this project
  folder, each of the spec's six required sections from the assigning card
  (§0 time source, §1 checkpoints, §2 Landing Checklist, §3 hook time
  budget, §4 commands, §5 forbidden) is traceable to a section in
  `spec.md`, and the card is moved to `done`.
- **M2 done when:** the plugin folder matches the spec's command surface,
  the new `PostToolUse` hook is registered without touching the existing
  `PreToolUse` entries, the offline test suite (`test-plan.md` §A–F) exists
  and passes without a live daemon, and Souta hands the card to Rin for M3.
- **M3 done when:** Rin has checked the M2 build against every rule in
  `spec.md §5` (forbidden list) and every test in `test-plan.md`, witnessed
  the live proof (§G), and either clears the card (moving `wmubpmffkn` to
  done and unblocking M4) or returns specific findings to Souta with
  citations to the spec section each one violates.
- **M4 done when:** `hook-integrity-watchdog check` reports `ok:true` in
  production with the new hook live, and at least one real run's checkpoint
  line has been observed in a session log.

## Out of scope for all milestones

Publish, Play, daemon restart, changes to `daemon/*`/`godot/*`/shell/cli
files, edits or reordering of the existing `PreToolUse` entries, git
commits. See `spec.md §5` for how each is enforced as an implementation
constraint rather than just a policy statement.
