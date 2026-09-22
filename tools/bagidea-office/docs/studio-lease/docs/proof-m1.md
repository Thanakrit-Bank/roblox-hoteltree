# Studio Lease M1 — proof

Everything below is **real output from the running office**, not a transcript written by
hand. Script: [`tests/proof.sh`](../tests/proof.sh) · raw run:
[`tests/proof-run.txt`](../tests/proof-run.txt) (the `history` arrays are trimmed here for
reading; nothing else is edited).

* **When:** 2026-09-19, 16:15:20–16:15:26 UTC (23:15 Bangkok)
* **Against:** `app/plugins/studio-lease` **v0.1.1**, deployed and reloaded
* **Studio touched:** none. This plugin never talks to Roblox Studio.

---

## Deployed and loaded

```
$ curl -s -X POST http://127.0.0.1:8787/plugins/reload -H "x-bagidea-ui: 1"
{"ok":true,"loaded":5}

$ curl -s http://127.0.0.1:8787/plugins   # studio-lease row
studio-lease → {"id":"studio-lease","name":"🔑 Studio Lease","version":"0.1.1",
                "hooks":{"onEvent":true,"memory":false,"triggers":[],"nodes":[]},
                "commands":["acquire","release","renew","status"]}

$ tail daemon/daemon.log | grep "[plugin]"
[plugin] loaded agent-health-board v0.2.0
[plugin] loaded lightbox v0.1.0
[plugin] loaded save-preview-gate v0.2.0
[plugin] loaded studio-lease v0.1.1
[plugin] loaded studioshot v0.1.9
```

No `load fail` / `syntax fail` line anywhere in the reload, and `hooks.onEvent: true` — the
auto-release hook is registered with the daemon.

---

## Case 1 — acquire succeeds

```
$ curl -s -X POST .../acquire -d '{"agent":"oribe-souta","studioId":"bdcf1e98","ttlSec":900,"reason":"tween pass on HotelSuite_BagIdea"}'
{"ok":true,"renewed":false,"leaseId":"l_446cccc02606","agent":"oribe-souta","agentName":"Oribe Souta",
 "studioId":"bdcf1e98","reason":"tween pass on HotelSuite_BagIdea","ttlSec":900,
 "acquiredAt":1789834520348,"expiresAt":1789835420348,"remainingSec":900,"remainingMin":15,"renewals":0}
[HTTP 200]
```

Baseline immediately before it was `{"ok":true,"now":1789834520300,"count":0,"leases":[]}`.

## Case 2 — a second agent is refused with 409, and told who and how long

```
$ curl -s -X POST .../acquire -d '{"agent":"meguro-rin","studioId":"bdcf1e98","ttlSec":300,"reason":"screen capture"}'
{"ok":false,
 "msg":"Access denied: Oribe Souta is currently holding Studio bdcf1e98 for tween pass on HotelSuite_BagIdea. It will be available in 15 minutes.",
 "holder":"oribe-souta","holderName":"Oribe Souta","reason":"tween pass on HotelSuite_BagIdea",
 "remainingSec":900,"remainingMin":15,"studioId":"bdcf1e98",
 "leaseId":"l_446cccc02606","expiresAt":1789835420348}
[HTTP 409]
```

`holder` + `reason` + `remainingSec` as the card requires; `msg` is Kaede's Deny copy
(docs/ux-copy-th-en.md) with Shino's minute/second rule applied.

The same fact in the shape the **M2 hook** will read:

```
$ curl -s ".../status?agent=meguro-rin&studioId=bdcf1e98"
{"ok":true,"now":1789834520544,"count":1,
 "leases":[{"leaseId":"l_446cccc02606","agent":"oribe-souta","agentName":"Oribe Souta","studioId":"bdcf1e98",
            "reason":"tween pass on HotelSuite_BagIdea","ttlSec":900,"acquiredAt":1789834520348,
            "expiresAt":1789835420348,"remainingSec":900,"remainingMin":15,"renewals":0}],
 "history":[…],
 "agent":"meguro-rin","holds":[],
 "blockedBy":{"leaseId":"l_446cccc02606","agent":"oribe-souta","agentName":"Oribe Souta","studioId":"bdcf1e98","remainingSec":900,…},
 "allowed":false,
 "message":"Access denied: Oribe Souta is currently holding Studio bdcf1e98 for tween pass on HotelSuite_BagIdea. It will be available in 15 minutes."}
[HTTP 200]
```

## Case 3 — release, and the Studio is free again

```
$ curl -s -X POST .../release -d '{"leaseId":"l_446cccc02606"}'
{"ok":true,"released":[{"leaseId":"l_446cccc02606","agent":"oribe-souta","agentName":"Oribe Souta",
 "studioId":"bdcf1e98","reason":"tween pass on HotelSuite_BagIdea","ttlSec":900,
 "acquiredAt":1789834520348,"expiresAt":1789835420348,"remainingSec":900,"remainingMin":15,"renewals":0}],"count":1}
[HTTP 200]

$ curl -s ".../status?studioId=bdcf1e98"
{"ok":true,"now":1789834520651,"count":0,"leases":[],"history":[…]}
[HTTP 200]
```

## Case 4 — TTL expiry releases a dead turn's lease by itself

Kaede takes the Studio for 3 s and never comes back (the watchdog/crash case):

```
$ curl -s -X POST .../acquire -d '{"agent":"zoukei-kaede","studioId":"bdcf1e98","ttlSec":3,"reason":"turn that will die"}'
{"ok":true,"renewed":false,"leaseId":"l_c7a2dea92e34","agent":"zoukei-kaede","agentName":"Zoukei Kaede",
 "studioId":"bdcf1e98","ttlSec":3,"acquiredAt":1789834520702,"expiresAt":1789834523702,"remainingSec":3,…}
[HTTP 200]

# immediately — souta is refused
{"ok":false,"msg":"Access denied: Zoukei Kaede is currently holding Studio bdcf1e98 for turn that will die. It will be available in 3 seconds.",
 "holder":"zoukei-kaede","remainingSec":3,"studioId":"bdcf1e98","leaseId":"l_c7a2dea92e34",…}
[HTTP 409]

# 4 s later, with nobody calling release — souta simply gets it
{"ok":true,"renewed":false,"leaseId":"l_8a69935aad0f","agent":"oribe-souta","agentName":"Oribe Souta",
 "studioId":"bdcf1e98","reason":"after the dead turn expired","ttlSec":60,
 "acquiredAt":1789834524922,"expiresAt":1789834584922,"remainingSec":60,"remainingMin":1,"renewals":0}
[HTTP 200]
```

and the registry recorded the expiry itself:

```
{"at":1789834524922,"kind":"expired","leaseId":"l_c7a2dea92e34","agent":"zoukei-kaede","studioId":"bdcf1e98","reason":"turn that will die","heldSec":4}
```

---

## Case 5 (beyond the four) — auto-release on a real `work.done` event

Not simulated: a real card was created on the office board, the lease was held, the card was
moved to `done`, and the daemon's own `work.done` event released the lease.

```
$ curl -s -X POST http://127.0.0.1:8787/tasks -d '{"title":"studio-lease M1 proof card (auto-release)","owner":"oribe-souta","priority":3,"project":"Studio Lease"}'
{"id":"wmu8l9i9p11","title":"studio-lease M1 proof card (auto-release)","owner":"oribe-souta","status":"todo",…}

$ curl -s ".../status?agent=oribe-souta"        # before
… "allowed":true,"holds":[{"leaseId":"l_8a69935aad0f","studioId":"bdcf1e98","remainingSec":120,…}],"message":"✅ Oribe Souta holds bdcf1e98"

$ curl -s -X POST http://127.0.0.1:8787/tasks/move -d '{"id":"wmu8l9i9p11","status":"done"}'

$ curl -s .../status                            # after — nobody called release
{"ok":true,"now":1789834526451,"count":0,"leases":[],"history":[…]}
[HTTP 200]
```

History entry written by the event handler:

```
{"at":1789834525318,"kind":"released","leaseId":"l_8a69935aad0f","agent":"oribe-souta",
 "studioId":"bdcf1e98","by":"event:work.done","heldSec":0}
```

(The proof card was deleted from the board afterwards — case 8 in the script.)

## Case 6 — renew, and only by the holder

```
$ curl -s -X POST .../renew -d '{"agent":"oribe-souta","studioId":"bdcf1e98","ttlSec":120}'
{"ok":true,"leaseId":"l_8a69935aad0f","ttlSec":120,"expiresAt":1789834644992,"remainingSec":120,"renewals":1,…}
[HTTP 200]

$ curl -s -X POST .../renew -d '{"agent":"meguro-rin","studioId":"bdcf1e98","ttlSec":120}'
{"ok":false,"msg":"Meguro Rin holds no live lease; acquire again"}
[HTTP 404]

# renewing with a leaseId copied out of status, as the wrong agent (separate run):
{"ok":false,"msg":"lease l_de4423ca71d0 belongs to Oribe Souta","holder":"oribe-souta",
 "holderName":"Oribe Souta","reason":"holder check","remainingSec":59,"studioId":"bdcf1e98"}
[HTTP 409]
```

## Case 7 — the agent path (`/cmd`) gives the same answers

`/cmd` always replies HTTP 200 (the office's own plumbing), so the real code rides in
`body.status`:

```
$ curl -s -X POST .../cmd -d '{"cmd":"acquire","args":"agent=oribe-souta studioId=bdcf1e98 ttlSec=30 reason=\"cmd path\""}'
{"ok":true,"leaseId":"l_50abd5b5da8e","agent":"oribe-souta","studioId":"bdcf1e98","reason":"cmd path","remainingSec":30,…,"status":200}

$ curl -s -X POST .../cmd -d '{"cmd":"acquire","args":"agent=zoukei-kaede studioId=bdcf1e98 ttlSec=30"}'
{"ok":false,"msg":"Access denied: Oribe Souta is currently holding Studio bdcf1e98 for cmd path. It will be available in 30 seconds.",
 "holder":"oribe-souta","remainingSec":30,…,"status":409}

$ curl -s -X POST .../cmd -d '{"cmd":"release","args":"agent=oribe-souta"}'
{"ok":true,"released":[{"leaseId":"l_50abd5b5da8e",…}],"count":1,"status":200}
```

## Timeline of the whole run (from the registry's own history)

```
16:15:20.348Z  acquired  oribe-souta   bdcf1e98
16:15:20.593Z  released  oribe-souta   bdcf1e98   by=request        held 0s
16:15:20.702Z  acquired  zoukei-kaede  bdcf1e98
16:15:24.922Z  expired   zoukei-kaede  bdcf1e98                     held 4s   ← TTL, nobody released
16:15:24.922Z  acquired  oribe-souta   bdcf1e98
16:15:24.992Z  renewed   oribe-souta   bdcf1e98   via=renew
16:15:25.318Z  released  oribe-souta   bdcf1e98   by=event:work.done          ← turn ended
16:15:26.503Z  acquired  oribe-souta   bdcf1e98
16:15:26.675Z  released  oribe-souta   bdcf1e98   by=command
```

Final state: `{"ok":true,"count":0,"leases":[]}` — nothing left leased, nothing left running.
