# Studio Lease M1 — the last gap: renew ⏱ / expire 💀 feed copy

Closes the one M1 item left open after [`proof-m1.md`](proof-m1.md): Kaede's rows
**Feed-Renew** and **Feed-Expire** ([`ux-copy-th-en.md`](ux-copy-th-en.md)) had copy but no
code. `acquire` and `release` posted a feed line; `renewed` and `expired` posted nothing —
they only wrote history and broadcast a `plugin.event`.

Output below is a real run against the running office, not a hand-written transcript.
Script: [`../tests/feed-proof.js`](../tests/feed-proof.js) · raw run:
[`../tests/feed-proof-run.txt`](../tests/feed-proof-run.txt) · rerun any time with
`node tests/feed-proof.js`.

* **When:** 2026-09-20, 01:15–01:17 Bangkok (18:15–18:17 UTC 2026-09-19)
* **Against:** `app/plugins/studio-lease` **v0.1.2**, deployed and reloaded
* **Studio touched:** none — this plugin never talks to Roblox Studio. The proof leases a
  throwaway `studioId` (`bdcf1e98-feedproof`) so it can never collide with a real turn on
  `bdcf1e98`.

---

## What changed

Three call sites, one pair of helpers (`renewLine` / `expireLine`):

| Event | Where it fires | Line |
| :--- | :--- | :--- |
| `renewed` | `renew()` | `⏱ {agentName} renewed the lease for {min} min (Studio {studioId})` |
| `renewed` | re-entrant branch of `acquire()` — same agent asking again | same line |
| `expired` | the `dropped` loop in `withState()` | `💀 {agentName} lease expired without release (Studio {studioId})` |

Version bumped `0.1.1 → 0.1.2`; the live 0.1.1 files are kept in
`backup/deployed-0.1.1-20260920/`.

```
$ node --check plugins/studio-lease/index.js      # OK
$ curl -s -X POST http://127.0.0.1:8787/plugins/reload -H "x-bagidea-ui: 1"
{"ok":true,"loaded":5}

$ curl -s http://127.0.0.1:8787/plugins   # studio-lease row
studio-lease","name":"🔑 Studio Lease","version":"0.1.2", …
```

Five plugins loaded, same as M1 — no `load fail` / `syntax fail` line in the reload.

---

## Why the proof needs a WebSocket

`ctx.feed` is a broadcast, not a record: `daemon/server.js` turns it into a
`chat.message` frame and nothing else. These two lines never reach `leases.json`, `/state`
or any log, so there is nothing to `cat` afterwards — proving them from `history` would only
re-prove the `note()` rows, which already existed before this change. The run therefore
opens `ws://127.0.0.1:8787/ws` **before** the first acquire and holds it past the expiry.

One trap, and it bit once: the office **replays recent history** to every socket that
connects, tagged `replay: true`. The first re-run of this script counted those replayed
frames and reported 6 renew lines and 2 expire lines for a cycle that emitted 3 and 1.
Nothing was wrong with the plugin — `history` showed exactly 5 rows for that lease. The
script now keeps only live frames, so a second run says the same thing as the first.

---

## The run

```
ws open — socket is listening BEFORE the first acquire

$ acquire ttlSec=120
  → HTTP 200 {"ok":true,"renewed":false,"leaseId":"l_75b2beca9d1e","agent":"oribe-souta",
              "agentName":"Oribe Souta","studioId":"bdcf1e98-feedproof","ttlSec":120,…}
$ renew ttlSec=180
  → HTTP 200 {"ok":true,"leaseId":"l_75b2beca9d1e","ttlSec":180,…}
$ acquire ttlSec=90 (same agent — re-entrant renew)
  → HTTP 200 {"ok":true,"renewed":true,"leaseId":"l_75b2beca9d1e","ttlSec":90,…}
$ renew ttlSec=3
  → HTTP 200 {"ok":true,"leaseId":"l_75b2beca9d1e","ttlSec":3,…}

… nobody calls release; waiting out the 3 s TTL
$ status → count 0, leases []
```

Live `chat.message` frames captured on the socket — what the office actually showed:

```
🔑 Oribe Souta has acquired Studio bdcf1e98-feedproof.
⏱ Oribe Souta renewed the lease for 3 min (Studio bdcf1e98-feedproof)
⏱ Oribe Souta renewed the lease for 2 min (Studio bdcf1e98-feedproof)
⏱ Oribe Souta renewed the lease for 3s (Studio bdcf1e98-feedproof)
💀 Oribe Souta lease expired without release (Studio bdcf1e98-feedproof)
```

```
=== assertions ===
  PASS  3 renew lines, one per renew path
  PASS  renew line 1 is exactly the copy
  PASS  renew line 2 is exactly the copy
  PASS  renew line 3 is exactly the copy
  PASS  exactly one expire line (fires once per lease)
  PASS  expire line is exactly the copy
  PASS  the lease is really gone

all assertions passed
```

Reading the four lines in order: the lease was taken, renewed down **both** renew paths
(`renew()` at 180 s → "3 min", then `acquire()` by the same agent at 90 s → "2 min"), renewed
once more for 3 s, and then died without anybody calling release — which is the case the
whole plugin exists for, and the first time the office says so out loud.

`3s` rather than `1 min` on the third renew is the one deliberate departure from the copy
table (note 8 in `ux-copy-th-en.md`): `Math.ceil(3/60)` is 1, and "renewed the lease for
1 min" would have been false. At or above a minute — every real turn — Kaede's row is
rendered literally.

The expire line fires **once**, not once per reader, because `sweep()` deletes the lease
before the feed loop runs: the 30 s sweeper and every later `status` call find nothing to
drop. The `status` call in the run is what forced it immediately instead of up to 30 s later.

Final state: `{"count":0,"leases":[]}` — nothing left leased, no process left running.

---

## Not in this change

* `workspace/.claude/settings.json` — untouched. M2's `PreToolUse` hook still waits on the
  CEO's approval to edit the shared settings file.
* The daemon was not restarted and nothing was pushed; `/plugins/reload` is the plugin
  deploy path and is local.
* TH strings are filed in the copy table but not wired: the feed is EN in one voice
  (note 6/7). A TH/EN toggle would touch all four feed lines, not these two.
