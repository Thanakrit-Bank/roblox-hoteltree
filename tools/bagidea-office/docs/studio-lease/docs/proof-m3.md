# M3 proof — a lease is owned by a RUN, not by an agent id

**Plugin:** studio-lease **v0.1.5** (live on :8787, loaded 2026-09-20 23:01)
**Ran by:** oribe-souta, run `t115`, session `s1789919633293`
**Touched:** `index.js`, `plugin.json`, `panel.html`, `tests/event-scope-proof.js`. **Not touched:** `daemon/*`, `hook/pretooluse.js`, `plugins/studio-lease/data/`.

---

## 1. The bug, from the registry's own history

`plugins/studio-lease/data/leases.json` still holds the incident the card names — read back live at 23:02:

```json
{"at":1789918312018,"kind":"acquired","leaseId":"l_13dc1b817cc5","agent":"oribe-souta",
 "studioId":"075c68a6-16a2-4461-9b7b-83f35cc1d07a","reason":"full3-guard"}
{"at":1789918415099,"kind":"released","leaseId":"l_13dc1b817cc5","agent":"oribe-souta",
 "studioId":"075c68a6-16a2-4461-9b7b-83f35cc1d07a","reason":"full3-guard",
 "by":"event:task.completed","heldSec":103}
```

Nobody called `release`. A **second** `oribe-souta` run finished its turn, the daemon broadcast
`task.completed{agent:"oribe-souta"}`, and v0.1.4's `onEvent` swept **every** lease that agent id
held. 103 seconds into a Play round.

Three earlier rows in the same file show the same shape (`l_886022622519` heldSec 32,
`l_4331fa3f6264` heldSec 24, `l_fc28e55de95f` heldSec 457 — all `by:event:task.completed`).

---

## 2. Where the owner id comes from — and the one deviation from the card

The card asked for `sessionId`. **There is no env var that carries the office session key.**
Verified, not assumed — from this very run:

```
$ env | grep OFFICE
OFFICE_ADAPTER=1
OFFICE_AGENT=oribe-souta
OFFICE_TASK=t115
```

and what the daemon broadcast for the same run (`daemon/daemon.log:6055`):

```json
{"type":"task.started","agent":"oribe-souta","task":"t115","session":"s1789919633293", …}
```

* `session` = `entry.key` (`"s"+Date.now()`, server.js:2191). It is on the **event**
  (server.js:2740) but is written into **no** env var.
* `task` = `"t"+(++taskCounter)` (server.js:2180). It is on the **same event**, *and* the office
  hands it to every agent/hook process as `OFFICE_TASK` — the identical line that sets
  `OFFICE_AGENT` (server.js:2380; read back by `daemon/perm.js:20-21`).

So the smallest option that needs **zero daemon change** is to key the lease on the **run
(`task`) id**, with `session` accepted as a second key for any caller that does know it. Both are
recorded, and a release needs **either** to line up.

Scoping by run is **strictly tighter** than scoping by session, not looser: a session's
`task.completed` fires at the end of *every one* of its turns, so a run-scoped lease is freed at
exactly the same moment a session-scoped one would be — it just can never be freed by a **sibling
run**, which is the whole bug. I took this rather than stopping, because it satisfies (a)–(e)
without touching `daemon/server.js`. **If the CEO wants the literal `session` key to be the
primary owner, the only missing piece is one env var** — `OFFICE_SESSION: entry.key` added next to
`OFFICE_AGENT` on server.js:2380 — and the plugin already reads and matches it today, no further
plugin change needed.

---

## 3. What changed in `index.js`

| Spec | Change |
|---|---|
| (a) acquire/renew record the holder's run | `scopeOf(input)` reads `turn=`/`task=` and `session=`/`sessionId=`; `acquire` stores both on the lease, `renew` fills them in only if blank. History rows carry them too. |
| (b) `task.completed` releases only agent **and** run match | `onEvent` now passes `match: (l) => scopeMatches(l, evt)` into `release`. A lease with **no** scope at all (pre-0.1.5, or a caller that sends neither field) keeps the **old** behaviour — agent match alone frees it, so nothing that used to be cleaned up is now leaked. |
| (c) `work.done` unchanged | Still `reason === cardId` only (M2.1). Proved again below, in the M3 table. |
| (d) `status` shows the holder's run | Every lease now answers `turn`, `session`, `owner` (`"oribe-souta/turn t115 · session s1789919633293"`) and `scoped`. The 409 body adds `holderTurn`/`holderSession`. The panel prints the run next to the name. |
| (e) TTL echoed plainly | `acquire`/`renew` answer `ttlSec` (**effective**) + `ttlSecRequested`, `ttlClamped`, `ttlSecDefault: 900`, `ttlSecMax: 3600`, `expiresInSec`. The **900 s default and the 1–3600 clamp are unchanged** (spec.md §5). |

One extra, in the same spirit: a **sibling run re-acquiring** a lease its agent id already holds
still gets `200` (re-entrancy must never deadlock), but the lease **keeps the original run's
scope** and the reply says `sameAgentOtherTurn: true`. Before, the second run would have silently
inherited a Studio it did not take.

---

## 4. `node tests/event-scope-proof.js` — 42/42

Full output: `tests/event-scope-proof-run-m3.txt`. The suite boots `index.js` in-process on a
random temp `dataDir` (no daemon, no Studio, no card board) and runs every table **twice**: once
against `index.js`, once against a build with the old line patched back in — so a green table
means the test can still *see* the bug, not that it stopped looking.

**The three cases the card asked for:**

| Case | v0.1.5 | v0.1.4 replayed |
|---|---|---|
| Run A holds; `task.completed{agent:oribe-souta, task:tB, session:sB}` (**sibling run**) | lease **survives** — `oribe-souta/tA@default` | **gone** ← the 22:33:35 bug |
| Run A holds; `task.completed{agent:oribe-souta, task:tA, session:sA}` (**its own run**) | **released** | released |
| Two leases, one `reason=<cardId>`; `work.done{item.id=cardId}` | only the bound one goes, `oribe-souta/tB@economy` stays | same (M2.1 untouched) |

Plus: session-key match alone releases it · an **unscoped** lease still follows the old rule · one
run ending frees only its own of the agent's two leases · another agent is never touched · a
`task.completed` carrying no `task`/`session` frees only the unscoped lease.

**Bookkeeping assertions (10/10):** history records the owning run · `status` answers
`turn`+`session`+`owner` · `acquire` with no `ttlSec` → `900`, `ttlSecRequested:null` ·
`ttlSec=99999` → `3600`, `ttlClamped:true` · `renew ttlSec=120` → the granted `120` · a sibling
re-acquire is flagged and does not take ownership · both "the test has teeth" witnesses.

---

## 5. `node tests/hook-proof.js` — 12/12, unchanged

`tests/hook-proof-run-m3.txt`. The 4 LIVE cases only run when a real lease exists on :8787, so
this was run while holding `l_697d39d6afe0`. `hook/pretooluse.js` was **not modified**.

```
[LIVE :8787] real lease right now: Oribe Souta → default (894s left)
  ✅ case 1 · LIVE holder "oribe-souta" → allow
  ✅ case 2 · LIVE someone else holds, "zoukei-kaede" asks → deny + who/how long
  ✅ extra · LIVE read-only tool (script_read) while blocked → allow (spec §4)
  ✅ extra · non-Studio tool (Bash) → no opinion
  … harness 3 · fail-open 3 · wiring 2
✅ 12 passed, 0 failed
```

`tests/proof.sh` was **not** run: its step 8 does `release agent=oribe-souta` (agent-wide, no
studioId), which would have torn down the live lease this session is holding, and step 6 creates a
real card on the CEO's board. The HTTP paths it covers were smoke-tested directly instead (§6).

---

## 6. Live smoke on :8787 (v0.1.5, throwaway `studioId=m3-smoke`)

```
acquire turn=tX session=sX ttlSec=99999
  → 200 ttlSec:3600  ttlSecRequested:99999  ttlClamped:true  ttlSecDefault:900  ttlSecMax:3600
        owner:"oribe-souta/turn tX · session sX"  scoped:true
acquire as meguro-rin
  → 409 holder:oribe-souta  holderTurn:"tX"  holderSession:"sX"  remainingSec:3600
renew ttlSec=120
  → 200 ttlSec:120  ttlSecRequested:120  ttlClamped:false  expiresInSec:120
release by leaseId
  → 200 count:1
status?agent=oribe-souta
  → count 1 — l_697d39d6afe0 still held, untouched
```

---

## 7. Deploy

```
$ cp index.js plugin.json panel.html  →  app/plugins/studio-lease/     (data/ untouched)
$ curl -X POST :8787/plugins/reload -H "x-bagidea-ui: 1"
{"ok":true,"loaded":7}
$ curl :8787/plugins | … studio-lease
{"id":"studio-lease","version":"0.1.5", …}
```

`daemon.log` after the reload — **no load failure**:

```
[plugin] loaded studio-lease v0.1.5
[hook-integrity-watchdog] boot: ok (2/2) — perm.js, studio-lease pretooluse อยู่ครบ
```

---

## 8. How to take the lease from now on

```bash
curl -s -X POST http://127.0.0.1:8787/plugin/studio-lease/acquire \
  -H "content-type: application/json" \
  -d "{\"agent\":\"$OFFICE_AGENT\",\"turn\":\"$OFFICE_TASK\",\"ttlSec\":900,\"reason\":\"<cardId>\"}"
```

`turn=$OFFICE_TASK` is the whole fix. Leave it out and the lease is **unscoped** — which is still
legal, and still behaves exactly like v0.1.4 did.
