# 🔑 Studio Lease

One Roblox Studio, one turn at a time.

Two agent turns driving the same Studio is the failure that produced the blank `before.png`
(`projects/StudioShot/docs/turntable-green-20260919.md`) and Kaede's HotelSuite screenshot
hunt: Studio answers one turn and silently drops the other. This plugin is the missing
answer to *"is anyone using it right now?"* — a TTL lease registry with an honest 409.

It never touches Roblox Studio itself.

## Files

| file | what |
|---|---|
| `plugin.json` | manifest + the four agent commands |
| `index.js` | the registry: acquire / release / renew / status, TTL, auto-release on turn end |
| `panel.html` | live panel — who holds what, seconds left, recent history, a release button |
| `docs/spec.md` | Rin — evidence, user stories, tool inventory, test plan |
| `docs/design.md` | architecture, decisions, and the **M2 PreToolUse hook plan** (not installed) |
| `docs/ux-copy-th-en.md` | Kaede — TH/EN copy |
| `docs/proof-m1.md` | the live curl proof of M1 |
| `docs/proof-m1-feed.md` | the renew ⏱ / expire 💀 feed lines, proved off the live WebSocket |
| `docs/proof-m21.md` | M2.1 — why a closed card no longer releases somebody else's live lease |
| `tests/proof.sh` | that proof, re-runnable: `bash tests/proof.sh` |
| `tests/feed-proof.js` | the feed-line proof, re-runnable: `node tests/feed-proof.js` |
| `tests/event-scope-proof.js` | M2.1 — which event may release which lease: `node tests/event-scope-proof.js` |
| `tests/hook-proof.js` | the PreToolUse hook, re-runnable: `node tests/hook-proof.js` |

The previously deployed version is kept next to the live one, not here:
`app/plugins/studio-lease/backup/<version>-<date>/` (v0.1.1 is there from the 0.1.2 deploy).
A `backup/` subfolder in the plugin dir is inert — `/plugins/reload` still reports
`loaded: 5` with it in place.

## Deploy

The office only runs plugins from `app/plugins/<id>/`:

```bash
D=../../../plugins/studio-lease
mkdir -p $D/backup/0.1.3-20260920 && cp $D/{plugin.json,index.js,panel.html} $D/backup/0.1.3-20260920/
cp plugin.json index.js panel.html $D/                              # never copy over data/
node --check $D/index.js
curl -s -X POST http://127.0.0.1:8787/plugins/reload -H "x-bagidea-ui: 1"
curl -s http://127.0.0.1:8787/plugins        # must show studio-lease at the new version
```

## Use it

```bash
B=http://127.0.0.1:8787/plugin/studio-lease
# take the Studio for your turn
curl -s -X POST $B/acquire -H "content-type: application/json" \
  -d '{"agent":"oribe-souta","studioId":"bdcf1e98","ttlSec":900,"reason":"tween pass"}'
# someone else asking now gets 409 with holder + remainingSec
# give it back when the turn ends (or let task.completed do it for you)
curl -s -X POST $B/release -H "content-type: application/json" -d '{"agent":"oribe-souta"}'
# who has what
curl -s "$B/status"
```

### Want closing a card to free the Studio? Bind the lease to the card

Since **v0.1.4**, closing a task card (`work.done`) releases **only** the lease that names
that card — so pass the card id as the `reason`:

```bash
curl -s -X POST $B/acquire -H "content-type: application/json" \
  -d '{"agent":"oribe-souta","studioId":"bdcf1e98","ttlSec":900,"reason":"wmu8r5aaf1c"}'
# → moving card wmu8r5aaf1c to done now frees exactly this lease, and nothing else
```

Any other `reason` means the card board cannot touch your lease: it ends when you `release`
it, when the TTL runs out, or when your **turn** ends (`task.completed`, which still drops
every lease that agent holds). That asymmetry is deliberate — v0.1.3 let a closed card
release every lease of the card's owner, and on 2026-09-20 closing one card took the Studio
away from a *different* live session of the same agent 19 s after it renewed for 900 s
(`docs/proof-m21.md`).

All four also work as agent commands through `POST /plugin/studio-lease/cmd`
(`{"cmd":"acquire","args":"agent=… studioId=… ttlSec=900 reason=\"…\""}`); `/cmd` always
replies 200, so the real code is in `body.status`.

**Status:** M1 complete (v0.1.2 — the renew/expire feed copy was the last gap; see
`docs/proof-m1-feed.md`). M2 — the PreToolUse hook that blocks `mcp__Roblox_Studio__*` —
is live for every agent in the office (v0.1.3, `docs/proof-m2.md`). v0.1.4 is M2.1: a
closed card no longer releases a lease that another live turn is holding
(`docs/proof-m21.md`).
