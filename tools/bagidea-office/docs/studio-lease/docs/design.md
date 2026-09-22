# Studio Lease — design (M1 shipped, M2 proposed)

**Plugin id:** `studio-lease` · **version:** 0.1.1 · **lead:** Oribe Souta
**Companion docs:** [`spec.md`](spec.md) (Rin — evidence, user stories, tool inventory, test plan) ·
[`ux-copy-th-en.md`](ux-copy-th-en.md) (Kaede — TH/EN copy) · [`proof-m1.md`](proof-m1.md) (live curl proof)

---

## 1. What it is for

Two agent turns drive the **same** Roblox Studio at the same time. Studio answers one of
them and quietly drops the other, so the losing turn reports success over a black frame or
a command that never ran (`before.png` empty in
`projects/StudioShot/docs/turntable-green-20260919.md`; Kaede's HotelSuite screenshot hunt).
Nothing in the office told either turn that the Studio was already busy.

Studio Lease is that missing answer: **one holder per Studio, for a bounded time**.
It does not touch Roblox Studio at all — it only records who owns it and for how long,
and hands that fact to whoever asks.

## 2. Shape of the thing

```
app/plugins/studio-lease/
  plugin.json        manifest + the four agent commands
  index.js           the whole registry (no lib/ on purpose — see §5)
  panel.html         live status: who holds what, seconds left, history
  data/leases.json   state (created at runtime, private to the plugin)
```

`data/leases.json`:

```json
{
  "version": 1,
  "leases": {
    "<studioId>": { "leaseId": "l_<hex12>", "agent": "oribe-souta", "studioId": "bdcf1e98",
                    "reason": "tween pass", "ttlSec": 900, "acquiredAt": 0, "expiresAt": 0, "renewals": 0 }
  },
  "history": [ { "at": 0, "kind": "acquired|released|renewed|expired", "leaseId": "…",
                 "agent": "…", "studioId": "…", "by": "request|command|event:work.done", "heldSec": 0 } ]
}
```

* **The key is `studioId`** — one lease per Studio instance, so two agents in two different
  Studios never block each other. `studioId` defaults to `"default"` for the common
  single-Studio office; in practice it is the id from `list_roblox_studios`
  (e.g. `bdcf1e98`), which is read-only and therefore *not* itself lease-gated (spec.md §4).
* **`history` is capped at 120 entries** and is what the panel and `status` show.
* Every write is **atomic** (`tmp` + `rename`), so a crash mid-write can never leave half a
  lease — the same pattern Scar Board uses in the plugin guide.

## 3. Rules

| rule | why |
|---|---|
| **TTL is enforced lazily** — every read *and* every write sweeps expired leases first | a dead turn (watchdog, rate limit, crash) can never wedge the Studio, and the guarantee does not depend on a timer having fired. A 30 s `setInterval` (unref'd, cleared on reload) only exists so an open panel updates itself. |
| **Re-acquiring your own lease extends it** (`renewed: true`, same `leaseId`) | a turn that calls `acquire` twice must not deadlock against itself. |
| **Only the holder may `renew`** | otherwise a blocked agent could read a `leaseId` out of `status` and extend someone else's hold. |
| **`release` by `agent` drops every lease that agent holds** | the turn-end path has no `leaseId` to work with. |
| **TTL is clamped to 1 – 3600 s, default 900 s** | 900 s is ~80 % headroom over the heaviest routine job we have numbers for (turntable job `mu8fuk51td9k` = 502 s end to end — spec.md §5). The 1 s floor is what makes the TTL-expiry proof runnable. |
| **It is a lease, not a mutex** | nothing here can *physically* stop an MCP call today. M1 is the registry + the honest answer; M2 is the enforcement point. |

## 4. Auto-release when a turn ends

The failure mode we actually fear is not a conflict — it is a lease nobody gives back.
Two office events look like "that agent's turn is over"; both were read off the running
daemon, not guessed — but only one of them really means it:

| event | emitted by | shape | what we release (v0.1.4) |
|---|---|---|---|
| `task.completed` | `daemon/server.js:2739` (and 2528, 4103) | `{ type, agent, task, session, model, usage }` | **every** lease held by `evt.agent` — the turn itself ended |
| `work.done` | `daemon/tasks.js:146` → `emit(type, item, {from, by})` → `broadcast({type, item: pub(t), from, by})` | `{ type, item: {…, id, owner}, from, by }` | **only** leases whose `reason === evt.item.id` — the card that closed |

`task.completed` carries no `studioId`, so it releases every lease that agent holds.

`work.done` does **not** get that power, and v0.1.3 giving it that power was the M2.1 bug:
a card being closed is not a turn ending. The card's owner can have a second session mid-work
on another card, and anybody — the CEO, a teammate — can close a card from outside the turn.
On 2026-09-20 the CEO closed Souta's M2 card and the office released the *economy* session's
lease (`released by:event:work.done, heldSec 454`) 19 s after that session had renewed it for
900 s. So a closed card now only releases the lease **explicitly bound to that card**:

```
acquire { agent, studioId, ttlSec, reason: "<cardId>" }   # ← bound: closing the card frees it
acquire { agent, studioId, ttlSec, reason: "tween pass" } # ← unbound: only TTL / release / task.completed
```

No live lease carries that card id as its `reason` → **nothing is released**. A `work.done`
with no `item.id` → nothing is released. The binding is by `reason` alone, not by holder:
a lease that says "I am holding this Studio for card X" is finished when card X is.

Plugins receive this through `onEvent(type, evt)` (`daemon/plugins.js:245`), and a throw
inside one plugin's `onEvent` never reaches another — so the worst case of a bug here is a
lease that falls back to the TTL.

Proof it fires on a real event, not a mock: proof-m1.md case 5 (superseded by proof-m21.md
for the `work.done` half). Scope proof, all eight cases plus a replay of the v0.1.3
behaviour: `node tests/event-scope-proof.js`.

## 5. Choices worth arguing about

* **One file, no `lib/`.** `/plugins/reload` only evicts the plugin's own `index.js` from
  `require.cache`; a `lib/` would keep serving its first-load copy unless the plugin evicts
  it by hand (StudioShot and Save Preview Gate both carry that workaround). At ~330 lines
  this file does not need splitting, so the whole class of stale-module bug is simply absent.
* **`/cmd` answers 200 with the real code in `body.status`.** The office's `/cmd` path
  always writes 200 (`daemon/plugins.js`), so an agent driving the plugin through `/cmd`
  reads `status: 409` in the body. The HTTP routes return the honest status code.
* **`status?agent=<id>` returns `allowed`, `holds`, `blockedBy`, `message`.** M2's hook then
  needs no lease logic of its own — one GET, one boolean, one sentence to print.
* **Feed lines follow Kaede's copy**, with Shino's note 1 applied: under a minute the
  message says seconds ("available in 45 seconds"), not "0 minutes".
* **Still missing copy:** `renewed` ⏱ and `expired` 💀 have no TH/EN line yet
  (ux-copy-th-en.md note 5) — the panel shows them in English only. Kaede's call.

---

## 6. M2 — the PreToolUse hook (**installed 2026-09-20, v0.1.3**)

> `workspace/.claude/settings.json` is shared by every agent in the office. The CEO
> approved this section on 2026-09-20 — fail-open, and no lease = allow — and it was
> installed exactly as written below. The proof of all five cases against the live
> daemon is in [proof-m2.md](proof-m2.md); the pre-edit settings file is kept as
> `workspace/.claude/settings.json.bak-20260920-m2`. The text below is left in the
> future tense as the record of what was approved.

### 6.1 How the current hook knows who is calling

`app/daemon/perm.js` (55 lines, read-only for this task) is the office's PreToolUse hook,
wired in `workspace/.claude/settings.json` with **no `matcher`**, so it runs for every tool:

| line | what it establishes |
|---|---|
| `perm.js:14` | the tool name arrives on **stdin as JSON**: `{ tool_name, tool_input, … }` |
| `perm.js:17` | `Read` / `Glob` / `Grep` exit 0 immediately — "no opinion, fall through to normal permissions" |
| **`perm.js:20`** | **the agent identity is `process.env.OFFICE_AGENT`** (falling back to `"claude"`) — the office sets it per session; the hook does *not* infer it from the prompt or the cwd |
| `perm.js:30-31` | the answer is `{ hookSpecificOutput: { hookEventName: "PreToolUse", permissionDecision: "allow"\|"deny", permissionDecisionReason } }` on stdout, always exit 0 |
| `perm.js:38-40` | it long-polls `POST /perm/request` on the daemon for up to 55 s (the Security Center overlay) |
| `perm.js:51-52` | on error or timeout it **fails closed** (`deny`) |

So the two facts M2 needs are already there: **`OFFICE_AGENT` is the caller**, and
**stdout JSON decides**. Our hook needs neither the registry nor a session lookup.

### 6.2 What our hook would do

`plugins/studio-lease/hook/pretooluse.js` (new file, inside the plugin — the daemon stays
untouched):

1. Read stdin → `tool_name`.
2. If it does not match `^mcp__Roblox_Studio__` → `exit 0` (no opinion).
3. If it is one of the **read-only** Studio tools (spec.md §4: `list_roblox_studios`,
   `get_studio_state`, `script_read`, `script_grep`, `search_game_tree`, …) → `exit 0`.
   A lease that blocked `list_roblox_studios` would make it impossible to *find out*
   which `studioId` to lease.
4. Otherwise `GET /plugin/studio-lease/status?agent=$OFFICE_AGENT` (with a ~2 s timeout):
   * `allowed: true` → `exit 0`.
   * `allowed: false` → emit
     `permissionDecision: "deny"` with `permissionDecisionReason` = the route's own
     `message`, i.e. Kaede's Deny copy:
     `Access denied: Zoukei Kaede is currently holding Studio bdcf1e98 for HotelSuite bed tween. It will be available in 12 minutes.`
5. **Fail-open** if the daemon or the plugin does not answer (unlike `perm.js`, which fails
   closed): a lease is advisory scheduling, and a plugin that is down must not brick the
   owner's own Studio work. The hook logs the failure into the plugin's data dir.

Two behaviours to agree on with the CEO:
* **Fail-open vs fail-closed** (above) — I recommend fail-open.
* **No lease at all** → allow, or deny with "take a lease first"? I recommend **allow for
  now** (M2 is advisory; an office where every Studio call needs a prior `acquire` should be
  M3, once the agents' habits have caught up).

### 6.3 The exact settings.json change (for approval — **not applied**)

The existing entry has no `matcher`, so it keeps running for everything; ours is a **second,
narrower entry**. When several PreToolUse hooks run, a `deny` from any of them wins, so the
Security Center's behaviour is unchanged for every non-Studio tool.

```diff
   "hooks": {
     "PreToolUse": [
       {
         "hooks": [
           { "type": "command",
             "command": "node \"C:\\\\…\\\\app\\\\daemon\\\\perm.js\"",
             "timeout": 60 }
         ]
+      },
+      {
+        "matcher": "mcp__Roblox_Studio__.*",
+        "hooks": [
+          { "type": "command",
+            "command": "node \"C:\\\\…\\\\app\\\\plugins\\\\studio-lease\\\\hook\\\\pretooluse.js\"",
+            "timeout": 10 }
+        ]
       }
     ]
   }
```

Risks to state plainly before touching that file:

* It is **shared by every agent**; a broken hook file blocks work office-wide. Mitigation:
  the hook exits 0 on any internal error, and we test it by piping a fake stdin payload
  before the settings edit.
* A 10 s timeout keeps it well inside `perm.js`'s 55 s long poll; the two hooks run
  independently.
* Nothing about M2 changes the plugin's API — M1 is already the whole server side.

### 6.4 After M2

* `studioId` auto-detection (`list_roblox_studios`) so an agent cannot lease the wrong Studio.
* A waiting list: 409 could return "you are #2, ~7 min" instead of a flat refusal.
* Lease-aware StudioShot / Save Preview Gate: those two plugins already queue Studio turns
  and would be the first real clients.
