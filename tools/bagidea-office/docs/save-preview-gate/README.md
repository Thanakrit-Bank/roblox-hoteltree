# Save Preview Gate — BagIdea Office plugin

**What:** a panel on the Roblox session page that shows a before/after card every time an agent finishes editing a model in Roblox Studio, with a one-line summary ("15 parts changed · Bedroom + Lighting") and a browsable history of every preview round.

**Why:** the owner wants to *see* the work clearly before deciding. The real "Save to Roblox" stays a human hand on Ctrl+S. **No auto-save, ever.** The plugin never calls Save/Publish and never writes to the place.

**Success criterion:** after one delegated model edit, the panel shows one before/after pair with a correct changed-part summary, with zero Save/Publish calls made by the plugin.

Proposed by: oribe-souta (lead), meguro-rin (QA), zoukei-kaede (UX review). Approved by the CEO on 2026-09-19.

## Rules
- Plugin only. Never touch daemon / godot / shell / cli. Spec: `app/docs/guide/plugins.md`.
- Start from the template: github.com/bagidea/bagidea-office-template.
- Work only inside this folder. Deploy to `app/plugins/save-preview-gate/` is a separate, later step (after QA).
- Reuse what exists: StudioShot (`/plugin/studioshot/cmd`) for the shot, Lightbox's `pairs` idea for the compare slider, `inspect_instance` output for the part diff.

## Design (v0.1)
- Plugin id: `save-preview-gate`
- Commands: `before target=<path>` · `after target=<path>` · `diff id=<round>` · `history [limit=N]` · `status`
- `before` captures image + part snapshot (name, class, CFrame, size, color, material) → `data/rounds/<id>/before.json + before.png`
- `after` does the same, then computes the diff (added / removed / changed parts, grouped by top-level model) and writes `summary.txt`
- `history` returns rounds newest first, for the panel
- Panel: side-by-side cards (before left, after right), summary line, history strip below, no Save button of any kind
- Trigger: agents call `before` / `after` explicitly first (milestone 1). Auto-trigger via `onEvent` on delegation done comes in milestone 3, if it proves reliable.

## Layout (M1 + M2)

```
plugin.json            manifest — id save-preview-gate, the 5 commands, panel.html
index.js               onCommand (before/after/diff/history/status) + routes
panel.html             the panel — before/after cards, summary line, history strip (GET-only)
lib/args.js            key=value parsing for the 5 commands
lib/diff.js            the diff engine + summary line — pure, no fs/ctx/network
lib/rounds.js          the round store: data/rounds/<id>/, atomic writes
lib/job.js             the Luau chunk + agent prompt, behind the read-only gate
lib/studioshot.js      drives 📸 StudioShot through its own /cmd endpoint
luau/snapshot.lua      the read-only tree walk that runs in Studio
tests/smoke.js         node tests/smoke.js — 39 assertions, no daemon, no Studio
tests/panel-view.js    node tests/panel-view.js — 24 layout assertions in a real Chromium at real viewports
tests/before.json      fixture: 18 parts (Lobby, Bedroom, Lighting)
tests/after.json       fixture: 20 parts after an edit → "15 parts changed · Bedroom + Lighting"
tests/proof/*.png      what the panel actually looked like at 1100px and at 420px
data/rounds/<id>/      round.json · before.json · after.json · before.png · after.png · diff.json · summary.txt
```

## Snapshot source — the decision

**One read-only `execute_luau` walk per phase, handed to a Studio agent through
`ctx.runClaude`** (`luau/snapshot.lua` + `lib/job.js`). It returns every `BasePart`
under the target as `{path, name, class, group, cframe[12], size[3], color[3], material}`.

Why not the alternatives:

| candidate | why not |
|---|---|
| `inspect_instance` per part | N MCP round-trips for one model; a suite with 300 parts is 300 calls |
| a plugin-side MCP client | a plugin has no MCP client at all — StudioShot hit exactly this wall (`docs/tech-spike.md`) |
| reading the `.rbxl` off disk | the file on disk is the *last save*, which is precisely the thing we are not allowed to create |

So: one call, whole tree, read-only. The chunk assigns no property, creates and
destroys nothing, and **refuses to run at all while Studio is in Play** (`RunService:IsRunning()`)
— a playing place is a moving target, and `execute_luau` in Play is what hung an earlier job.

## How the hard rule is enforced

1. No save/publish call exists in the source.
2. Every string that can reach Studio — the chunk *and* the agent prompt — goes through
   `assertReadOnly()` in `lib/job.js` first, which throws on `SavePlace` / `PublishPlace` /
   `SaveToRoblox` / `:Save(` / `DataModel:Save` and friends.
3. `tests/smoke.js` scans all 7 source files — `panel.html` included — for those tokens on
   every run, and checks the gate really does refuse a chunk containing one.
4. The panel gets the rule twice over: `tests/smoke.js` scans every control the file can
   produce (including the ones built inside JS template strings) for a
   Save / Publish / Apply / Sync label, asserts there is no `<form>`, no
   POST/PUT/PATCH/DELETE and no call to `/cmd`, and asserts the panel reaches exactly two
   routes — `state` and `image`. `tests/panel-view.js` repeats the control scan on the
   **rendered DOM** at 1100px and at 420px.
5. `status` reports `savesPerformed: 0` — structurally, not as a counter.

## Milestones
- [x] M1 · Backend: plugin.json + index.js with the 5 commands, node smoke test proving before → after → diff on a fixture (Souta) — 2026-09-19
- [x] M2 · Panel: before/after cards + summary + history strip, per Kaede's UX notes; screenshot proof at 1100×760 and at 420px width (Souta builds, Kaede reviews from the screenshot only) — 2026-09-19
- [x] M3 · QA: Rin runs the command set against a real Studio edit, read-only, confirms zero Save/Publish and the diff count is correct — 2026-09-19, PASS with notes (`docs/qa-m3-20260919.md`)
- [x] M4 · Deploy to `app/plugins/save-preview-gate/` with backup + reload check (deploy-office-plugin-upd) — 2026-09-19, v0.2.0 (Souta)
  - Backup of the installed v0.1.0: `workspace/out/save-preview-gate-0.1.0-deployed-backup`.
    Roll back by copying that folder over `app/plugins/save-preview-gate/` — `data/` was never touched by the deploy.
  - Shipped with M4: the blank-frame guard that closes QA finding 1 (see below).

### M4 build decisions (Souta) — the blank-frame guard

QA finding 1 was "the `before` camera doesn't frame the model". It isn't a framing bug.
`capture()` runs the identical code for both phases, and the daemon log for round
`mu8eyyaio7uq` shows why the before shot came back empty: a second agent turn
(`meguro-rin` t75) was driving the same Studio inside the 2.5 s between StudioShot
pointing the camera (`execute_luau`, 13:23:41.620Z) and taking the shot
(`screen_capture`, 13:23:44.096Z). The `after` shot at 13:28 had the Studio to itself and
framed correctly. One Studio, two turns — the same class of fault StudioShot documents in
`docs/turntable-stall.md`.

We cannot stop another agent from touching the Studio, so the plugin now refuses to accept
the frame that proves it happened:

- `lib/frame.js` measures compressed bytes per pixel from the PNG IHDR — no dependency, one
  file read. Over all 61 frames in `workspace/gallery` the blank `before.png` sits at
  **0.00711 B/px** and the cheapest genuine frame at **0.89478 B/px**; the floor is 0.05.
- A blank frame is re-shot **once** (`BLANK_RESHOOTS`). `before` is the cheap phase to retry —
  the owner has not edited yet.
- If the retry is blank too the round keeps it, flags `image.blank`, and records a
  `blank-frame` warning that `before`/`after`/`history`/`status` all carry out through `brief()`.
  A marked-empty frame the panel can warn about beats a silent one.
- `tests/smoke.js` section 7 covers it, using the real byte counts from the QA round. Set
  `BLANK_DENSITY` to 0 and two of its checks fail.

QA finding 2 (the ~3 min between the after-snapshot and the after image) was **not** a
hideGui problem either: hideGui itself took 9.5 s. See the StudioShot report for the
breakdown — the time is the agent turn emitting the ~19 KB resolve chunk verbatim.

## Decisions
- 2026-09-19 · Explicit before/after commands first, auto-hook later. Reason: the office cannot see MCP tool calls, so "edit finished" is only knowable from the agent or a delegation-done event.
- 2026-09-19 · Kaede contributes UX text and screenshot review only, no file deliverables.

### M1 build decisions (Souta) — what changed from the v0.1 design above

- **`before` / `after` answer synchronously, StudioShot's job does not.** StudioShot's
  `/cmd` returns a *job* and the PNG lands minutes later. Our commands instead `await` the
  Studio turn and reply with the finished round (and, for `after`, the summary), because an
  agent calling `after` needs the number in the same breath. The **image** keeps the async
  nature: capped at 5 min, then recorded as `pending` / `skipped` / `failed` with the
  StudioShot job id. **A round's diff never depends on its image** — no picture, still a
  correct summary.
- **Snapshot first, image second, never in parallel.** Both need the Studio MCP through an
  agent turn; two turns racing for one Studio is how a capture ends up half-done. Running
  the snapshot first also means a Play-mode Studio fails fast, before we queue a StudioShot
  job that could only fail too.
- **Part identity is the full instance path.** A part that is moved, resized, recoloured or
  re-materialled is `changed`; a part that is **renamed or reparented reads as removed + added**.
  That is deliberate — the plugin cannot know a renamed part is the same one, and guessing
  would produce a confident wrong summary.
- **"15 parts changed" = added + removed + changed**, which is what a human means by
  "how much moved this round". Groups are listed busiest-first, at most 3, then `+N more`.
  Zero → `no parts changed`; one → `1 part changed`.
- **Float slop: 1e-4 studs** (`EPS` in `lib/diff.js`). A CFrame round-tripped through JSON
  can read back a few ulps off; 0.0001 studs is far below anything a human calls "moved".
- **`PART_LIMIT = 4000`.** Someone pointing `before` at `Workspace` must not push a 50 MB
  blob through an agent turn. Past the cap the snapshot still reports the true `count` and
  sets `truncated: true`, so the round says so instead of silently diffing half a place.
- **`target=selection` is refused.** A round has to name the same path twice; a selection
  that moved between `before` and `after` would diff two different things.
- **One round open per target at a time.** A second `before` on the same target is refused
  with the open round's id rather than silently starting over.

### M2 build decisions (Souta) — the panel

- **The panel is GET-only, by construction.** It reads `state` and `image?id=&phase=` and
  nothing else: no `<form>`, no POST, no `/cmd`. Note 6 of the UX notes ("no Save / Publish /
  Apply / Sync button") is therefore not a promise about labels — there is no code path in the
  panel that could mutate anything whatever a control were named.
- **The 420px check is a real viewport, not a crop.** `tests/panel-view.js` drives Chromium
  through Playwright with `viewport: {width: 420}` and measures the live boxes: the build
  note's `scrollWidth <= 420`, Before's bottom above After's top, equal card heights, each
  card's own `overflow-y`, the pinned summary (still at y=0 after a card is scrolled) and a
  history strip that really does overflow its own scroller. Proof PNGs land in `tests/proof/`
  and are the one thing `.gitignore` un-ignores from its `*.png` rule.
- **The page never scrolls — the cards do.** Header / cards / strip is a 100vh flex column, so
  "summary pinned at top" (note 5) and "strip at the very bottom" (note 3) hold at every width
  without `position: fixed`, and the pop-out window resizes cleanly.
- **The stack breakpoint is 560px, not 420px.** 420 is the width Kaede named to *verify*, not a
  threshold — two 200px-wide cards are already unreadable well before that, so the switch to
  the vertical stack happens earlier and 420 lands comfortably inside it.
- **At 420px the frame is capped at 140px tall.** A full 16:10 shot eats the whole card at that
  width and pushes every number below the fold; capped, each card reads as half picture, half
  facts, and still scrolls for the rest.
- **The tally chips (+added / −removed / ~modified) ride on the After card**, not the summary
  line: note 2 asks for exactly two things in that line, the bold count and the muted group
  names, and the After card is where the eye lands next.
- **A missing image degrades to a word, not a broken-image glyph.** `image?id=&phase=` answers
  404 until StudioShot's frame is adopted, so the `<img>` swaps itself for "no frame for this
  phase" — the panel is readable for a round whose picture never arrived, which the diff never
  needed anyway.
- **Live without polling hard:** a `plugin.event` on the office WebSocket refreshes the panel
  the moment an agent's `before` / `after` lands; a 20s poll is only the fallback.
