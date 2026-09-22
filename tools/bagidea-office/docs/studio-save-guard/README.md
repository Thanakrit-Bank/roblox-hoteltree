# 🛡️ Studio Save Guard (plugin)

## What

A BagIdea Office plugin that lets an agent **save the currently-open Roblox
Studio place to Roblox Cloud safely** — through the real File ▸ **Save to
Roblox** menu item, driven by UI Automation (UIA), with proof read back from
Studio's own log instead of trusted blindly. It never touches Publish, never
sends `Ctrl+S`, and never runs unless the caller already holds the
[Studio Lease](../Studio%20Lease).

## Why

Two things bit this office before this plugin existed:

- **`Ctrl+S` via SendKeys closed the whole place** on 2026-09-20 02:53 on this
  machine — the Thai keyboard layout remaps `^s`, so a script sending it blind
  can destroy unsaved work instead of saving it. Save Guard never sends
  `Ctrl+S`; it invokes the File ▸ Save to Roblox menu item through UIA.
- **"No changes detected" is not proof of nothing** — Team Create places are
  practically never clean, so a save that silently no-ops must still be
  treated as a *failure to prove*, not a pass. Save Guard requires the
  specific `Saved new changes in "<place>" to Roblox.` line in the Studio log
  before it reports success.

Save Guard turns "I clicked Save, probably" into a command with a lease
check, a verifiable log-backed result, and a ledger entry on
[Ship Board](../Ship%20Board) — so two agents never fight over one Studio, and
nobody has to take an agent's word for whether a save actually happened.

## How to run

This plugin is **spec-only as of M1** — see [Milestones](docs/milestones.md).
Once Souta's M2 build lands in this folder, drive it like any other office
plugin:

```bash
curl -s -X POST http://127.0.0.1:8787/plugin/studio-save-guard/cmd \
  -H "content-type: application/json" \
  -d '{"cmd":"save","args":"agent=oribe-souta session=$OFFICE_SESSION place=136109169657302 dryRun=false"}'
```

```bash
curl -s -X POST http://127.0.0.1:8787/plugin/studio-save-guard/cmd \
  -H "content-type: application/json" -d '{"cmd":"status","args":""}'
```

```bash
curl -s -X POST http://127.0.0.1:8787/plugin/studio-save-guard/cmd \
  -H "content-type: application/json" -d '{"cmd":"history","args":"limit=20"}'
```

Full command contract: [`docs/spec.md`](docs/spec.md).
How M2 gets proven correct before M4 ships it live: [`docs/test-plan.md`](docs/test-plan.md).
Milestone breakdown and owners: [`docs/milestones.md`](docs/milestones.md).

## Forbidden, always

`save` never does any of the following, on any code path:

- **Publish** (the "Publish to Roblox" menu item) — this plugin saves only.
- **Play** — it does not start or stop play mode.
- **Restart the daemon.**
- **Change core office files** — it is a leaf plugin under `plugins/studio-save-guard/`.
- **`SendKeys "^s"`** — see *Why*, above.

## Status

M1 (this folder's docs) is done. M2 (build), M3 (acceptance review), M4
(deploy + live proof) are tracked on the task board — see
[`docs/milestones.md`](docs/milestones.md) for owners and dates. Nothing in
this project folder is committed to git yet; M1 is docs-only, no code.
