# M2.1 — a closed card must not release somebody else's live lease

**Card:** `wmu8r5aaf1c` · **Deployed:** v0.1.4, hot reload 2026-09-20 02:09 (+07), no daemon restart
**Files changed:** `index.js`, `plugin.json` (+ docs, tests) · **Studio:** never touched — Rin was playing throughout

---

## 1. The bug, in the registry's own history

`plugins/studio-lease/data/leases.json`, recorded before the fix:

```json
{"at":1789843270794,"kind":"acquired","leaseId":"l_4ba5e1e012d3","agent":"oribe-souta",
 "studioId":"bdcf1e98-366c-45fb-9b9f-893a7ec05b4b","reason":"economy-chunk12"}      ← 01:41:10
{"at":1789843706546,"kind":"renewed", "leaseId":"l_4ba5e1e012d3", … "via":"renew"}  ← 01:48:26  (ttl 900)
{"at":1789843725055,"kind":"released","leaseId":"l_4ba5e1e012d3", …
 "by":"event:work.done","heldSec":454}                                              ← 01:48:45
```

A session renewed its lease for 900 s and lost it **19 seconds later** — not to the TTL, not to a
`release` call, but to `work.done`: the CEO closed that agent's *other* card (the M2 one) on the
task board, and the economy session's Studio was taken out from under it mid-work.

**Cause** — v0.1.3 `index.js:378-388, 409-415`:

```js
if (type === "work.done") {
  const owner = evt.item && evt.item.owner;
  if (owner && owner !== "you") ids.add(String(owner));   // ← the card's OWNER
  if (evt.by && evt.by !== "you") ids.add(String(evt.by));
}
…
for (const agent of ids) release({ agent }, { by: `event:${type}` });   // ← ALL of that agent's leases
```

`release({agent})` is documented to drop every lease that agent holds (design.md §3). That is right
for `task.completed`, which really is "this turn ended". It is wrong for `work.done`: a card closing
is not a turn ending. One agent can have two sessions on two cards, and anyone — the CEO, a
teammate, a dependency unblocking — can close a card from outside the turn that holds the Studio.

## 2. The fix — v0.1.4 (`index.js:372-392, 410-422`)

`work.done` may only release the lease **explicitly bound to the card that closed**, i.e. acquired
with `reason=<cardId>`:

```js
function leasesForCard(cardId) {
  return (status({}).body.leases || []).filter((l) => l.reason === cardId);
}
…
onEvent(type, evt) {
  if (!evt) return;
  if (type === "task.completed") {                       // a real turn ending — unchanged
    const agent = String(evt.agent || "").trim();
    if (agent) release({ agent }, { by: `event:${type}` });
    return;
  }
  if (type !== "work.done") return;
  const cardId = String((evt.item && evt.item.id) || "").trim();
  if (!cardId) return;                                   // no card id → release nothing
  for (const l of leasesForCard(cardId)) release({ leaseId: l.leaseId }, { by: `event:${type}` });
}
```

No live lease names that card → **nothing is released**. The binding is by `reason` only, not by
holder: a lease that says "I hold this Studio for card X" is finished when card X is, whoever took
it. `task.completed` keeps its old power, because the turn that held the lease is genuinely gone.

**New contract, for everyone who uses the plugin** (README, plugin.json `acquire` help, spec.md §3,
design.md §4): *want closing the card to free the Studio? pass the card id as the reason.*

```bash
curl -s -X POST $B/acquire -H "content-type: application/json" \
  -d '{"agent":"oribe-souta","studioId":"bdcf1e98","ttlSec":900,"reason":"wmu8r5aaf1c"}'
```

## 3. Test — `node tests/event-scope-proof.js` (new)

In-process against a throwaway dataDir: no daemon, no Studio, no card board. Every case runs twice —
once against `index.js` as it stands, once against a build with the v0.1.3 `work.done` branch patched
back in — so the suite proves it can still *see* the bug instead of passing on both.

```
=== v0.1.4 (index.js as it stands) ===
  PASS  work.done: owner's OTHER live lease survives (the 2026-09-20 bug)
  PASS  work.done: the lease BOUND to that card (reason=<cardId>) is released
  PASS  work.done: bound lease goes, the same agent's unbound one stays
  PASS  work.done: a lease with no reason at all is never released by a card
  PASS  work.done: reason=<cardId> wins even when another agent holds it
  PASS  work.done: the closer (by=) no longer loses their own unrelated lease
  PASS  work.done with no item.id releases nothing
  PASS  task.completed still releases every lease that agent holds (unchanged)

=== v0.1.3 behaviour, replayed (regression witness) ===
  PASS  work.done: owner's OTHER live lease survives (the 2026-09-20 bug)
        → v0.1.3 left []                                   ← the lease the old code ate
  …
  PASS  task.completed still releases every lease that agent holds (unchanged)
        → v0.1.3 left ["kaede-rin@rin-studio:play test"]

=== bookkeeping ===
  PASS  the bound release is written to history as by:event:work.done
  PASS  it still posts the 🔓 feed line
  PASS  case 1 separates v0.1.4 from v0.1.3 (the test has teeth)

all 19 assertions passed
```

Full output: `tests/event-scope-proof-run.txt`.

## 4. Deploy — v0.1.3 → v0.1.4, live, with Rin holding the Studio

Per `deploy-office-plugin-update`. Rin held `default` when the reload went out, so the lease state
was the thing to watch: it lives on disk (`data/leases.json`), and `/plugins/reload` re-runs the
factory without touching `data/`.

| step | result |
|---|---|
| diff source ↔ installed, file by file | `index.js` and `plugin.json` differ (both intended), `panel.html` byte-identical |
| `node --check` | syntax OK |
| backup of the whole installed folder | `workspace/out/studio-lease-0.1.3-deployed-backup.bak-20260920-m21/` (+ `plugins/studio-lease/backup/0.1.3-20260920/`) |
| copy | only `index.js` + `plugin.json`; `data/` never touched |
| `POST /plugins/reload` | `{"ok":true,"loaded":5}` |
| `GET /plugins` | `studio-lease` **0.1.4**, `hooks.onEvent: true` |

Rin's lease across the reload — same `leaseId`, same `acquiredAt`/`expiresAt`, only the clock moved:

```
BEFORE  l_66d89e9a3848  meguro-rin  default  reason wmu8r5a9x1b  expiresAt 1789845475947  remainingSec 509
AFTER   l_66d89e9a3848  meguro-rin  default  reason wmu8r5a9x1b  expiresAt 1789845475947  remainingSec 503
```

No restart needed. (No `lib/` in this plugin, so the stale-require trap in the deploy skill's step 5
does not apply — design.md §5.)

## 5. The same thing proved on the live daemon — `bash tests/proof.sh` case 6

Case 6 was rewritten for the new contract: hold **two** leases, close the card, see which one the
office can reach. Real card `wmu8rhvsv1f`, created and deleted by the script.

```
--- lease A: bound to the card (reason=wmu8rhvsv1f) ---
  l_f12a22b2fe46  oribe-souta  bdcf1e98-m21bound  reason "wmu8rhvsv1f"                  ttl 900
--- lease B: same agent, another turn, another card ---
  l_cf09c7645750  oribe-souta  bdcf1e98-m21other  reason "another card still in progress" ttl 900
--- move the card to done → work.done fires ---
--- A is gone without anyone calling release; B is untouched (the M2.1 fix) ---
  {"at":1789844993899,"kind":"released","leaseId":"l_f12a22b2fe46","agent":"oribe-souta",
   "studioId":"bdcf1e98-m21bound","reason":"wmu8rhvsv1f","by":"event:work.done","heldSec":0}
  status?agent=oribe-souta → holds [bdcf1e98, bdcf1e98-m21other]     ← B survived
  meguro-rin@default still held, remainingSec 481                    ← Rin never noticed
```

Under v0.1.3 that same event would have released A **and** B — and in the incident it did exactly
that to a session that was still working. Full transcript: `tests/proof-run-m21.txt`.

`docs/proof-m1.md` case 5 is superseded for the `work.done` half; its `task.completed` and
TTL/conflict/renew cases still describe v0.1.4 behaviour unchanged.

## 6. Nothing else regressed (all run against the deployed v0.1.4)

| suite | result |
|---|---|
| `node tests/event-scope-proof.js` | all 19 assertions passed |
| `bash tests/proof.sh` (M1, live) | cases 0-8 as documented; board left clean, only Rin's real lease remains |
| `node tests/feed-proof.js` | all assertions passed (🔑 / ⏱ ×3 / 💀 copy verbatim off the live socket) |
| `node tests/hook-proof.js` | 12 passed, 0 failed — including the live deny line quoting Rin's lease |

## 7. Rollback

```bash
cd C:/Users/Administrator/AppData/Local/BagIdeaOffice/app
cp workspace/out/studio-lease-0.1.3-deployed-backup.bak-20260920-m21/index.js    plugins/studio-lease/
cp workspace/out/studio-lease-0.1.3-deployed-backup.bak-20260920-m21/plugin.json plugins/studio-lease/
curl -s -X POST http://127.0.0.1:8787/plugins/reload -H "x-bagidea-ui: 1"
```

Copy **only those two files** — the backup also contains a snapshot of `data/leases.json` from
02:0x, and restoring that would resurrect dead leases.

## 8. One thing for the CEO to know

Rin's current lease is already bound to a card (`reason: "wmu8r5a9x1b"`). Under v0.1.4 that is the
intended shape — but it also means **closing card `wmu8r5a9x1b` while Rin is still playing will
release her lease**. That is now the only way the board can touch a lease, and it is deliberate; if
a card has to be closed early while its Studio work continues, the holder should re-`acquire` with a
non-card `reason` first.
