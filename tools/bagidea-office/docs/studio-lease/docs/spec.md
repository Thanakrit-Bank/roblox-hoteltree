# Studio Lease — Spec + Test Plan

**Author:** Meguro Rin (Analyst) · **Code lead:** Oribe Souta · **Status:** M1 already deployed at `app/plugins/studio-lease` (v0.1.0) — this spec documents the contract Souta implemented, aligned so nobody has to rename fields later.

## TL;DR

Two agent turns hitting the same Roblox Studio window at once fail *silently* — no error, no exception, just a black frame or a dropped keystroke, because a capture or an input event lands mid-way through someone else's camera move or Play toggle. We've now caught this exact failure twice on real jobs (§1). Studio Lease is a TTL-based lease registry: an agent calls `acquire` before touching Studio, gets a `leaseId` or a `409` naming who's holding it, and the lease auto-expires (or auto-releases on turn end) so nobody has to remember to unlock the door. Section 4 splits every `mcp__Roblox_Studio__*` tool into "needs a lease" vs "read-only, skip the queue."

---

## 1. Evidence — this already happened, twice, on real jobs

### 1a. `before.png` came back blank — root cause was a second turn, not the camera

QA report `projects/Save Preview Gate _BagIdea plugin_/docs/qa-m3-20260919.md` (lines 30–51, my own M3 round):

> **before.png (10,824 bytes)** — เปิดดูแล้วพบว่า เป็นภาพจอมืด/ว่างจริง ไม่เห็นโมเดล SPG_Test เลย เห็นแค่ view-cube gizmo ("Front") มุมขวาบนเท่านั้น

I initially logged this as an open framing question ("ต้องตรวจว่าขั้นตอนจัดกล้อง... ก่อนกด before แตกต่างจากตอนกด after อย่างไร"). `notes.md` (Souta, 2026-09-19) closed it:

> "(2) before.png ว่าง ไม่ใช่บั๊ก framing แต่เป็นเทิร์นของ meguro-rin แทรกเข้ามาใช้ Studio เดียวกันระหว่างตั้งกล้องกับกดชัตเตอร์ (ห่างกัน 2.5 วิ)"

`projects/StudioShot/docs/turntable-green-20260919.md` documents the same failure class from the fix side — StudioShot 0.1.8's changelog (§1 of that doc) added exactly this guard:

> `lib/job.js` — เพิ่มคำสั่งใน prompt: ถ้า callback โดน 409 `is interrupted` ให้ทำ restore แล้ว **หยุด** ห้ามเปิด job ใหม่ (เคส 2026-09-17 ที่ job ซ้อนกันสามตัวแย่ง Studio เดียว)

Three jobs racing one Studio on 2026-09-17 is the same disease Studio Lease is the cure for — StudioShot's fix is a local, single-plugin patch; Studio Lease makes the guard office-wide.

### 1b. Kaede's HotelSuite screenshot — chased the camera for an hour, bug was one layer down

Meeting transcript `workspace/meetings/g1789833307664.md` (2026-09-19, Kaede/Rin/Souta):

> **Kaede:** "...สั่ง capture ภาพมาดูผลงาน ปรากฏว่าได้ภาพ**ดำสนิท**กลับมา...ขยับ CFrame ใหม่ ถอยกล้องออก เงยขึ้น ก้มลง เปลี่ยน FOV เพิ่มไฟในห้อง...ไล่ทำอยู่หลายรอบ...สุดท้ายสาเหตุคือ...มีสอง turn แย่ง Studio ตัวเดียวกันอยู่ครับ 😑 ไม่เกี่ยวกับกล้องสักนิด"
>
> **Rin (me):** "...ทุกอาการมันชี้ไปทางกล้องหมด...เพราะสมองเราถูก train ให้ debug ภาพด้วยภาพ แต่จริงๆ ต้นตอมันอยู่**คนละชั้น**เลยคือ resource contention ไม่ใช่ rendering"

This is the "debug ผิดชั้น" case: every symptom (black frame, bad angle, no light) pointed at rendering, because that's the layer the tool call surfaces. The actual fault was one layer down — Studio access itself — with zero error signal to say so. Souta's framing of the same incident, one line down in `notes.md`: *"ตัวร้ายจริงๆ ไม่ใช่ 'ไม่มี error' แต่เป็น failure ที่มีรูปร่างเหมือน success"* — the capture *is* a valid PNG, so nothing downstream ever complains.

### 1c. `daemon.log` — two agents inside `mcp__Roblox_Studio__*` in the same instant

Extracted every `task.progress`/`perm.approved` line naming an `mcp__Roblox_Studio__*` tool from `app/daemon/daemon.log`, sorted by `ts`, and looked for agent switches inside a tight window. Three real examples (all `place 136109169657302`, same day):

| Time (UTC) | Agent | Tool | Gap to next |
|---|---|---|---|
| 2026-09-19 13:23:44.096Z | oribe-souta | `screen_capture` | **1ms** |
| 2026-09-19 13:23:44.097Z | meguro-rin | `inspect_instance` | |
| 2026-09-19 09:40:12.752Z | oribe-souta | `script_read` | 136ms |
| 2026-09-19 09:40:12.888Z | meguro-rin | `execute_luau` | 130ms |
| 2026-09-19 09:40:13.018Z | oribe-souta | `script_read` | 139ms |
| 2026-09-19 09:40:13.157Z | meguro-rin | `execute_luau` | |
| 2026-09-19 08:36:20.190Z | meguro-rin | `script_read` | 39ms |
| 2026-09-19 08:36:20.229Z | oribe-souta | `script_read` | 179ms |
| 2026-09-19 08:36:20.408Z | meguro-rin | `script_read` | 37ms |
| 2026-09-19 08:36:20.445Z | oribe-souta | `script_read` | |

The 13:23:44 pair — `screen_capture` and `inspect_instance` **1ms apart from two different agents** — is the exact shape of the §1a/§1b failure: a capture landing while another agent's call is mid-flight against the same Studio, with both calls individually succeeding (200 OK, valid response) and no signal that they collided. Most of these overlaps were harmless (read-only script tools), which is precisely why §4 doesn't gate everything — but `screen_capture` colliding with anything is the one that produces silent bad output.

---

## 2. User stories

1. **As an agent, I request the Studio before driving it**, so my `execute_luau` / `screen_capture` / `start_stop_play` calls land on a Studio nobody else is mid-action on.
   → `acquire` returns `200 {ok:true, leaseId, expiresAt, ...}`.

2. **As an agent, when I'm denied, I know who holds it and for how long**, so I don't poll blindly or assume a bug on my end (the §1b trap).
   → `acquire` returns `409 {ok:false, holder, holderName, reason, remainingSec, ...}`.

3. **As the office, an abandoned lease releases itself**, so a crashed/killed turn (watchdog kill, MCP disconnect — see `notes.md` 2026-09-18 "Roblox Studio MCP หลุดการเชื่อมต่อกลางคัน") never permanently locks Studio out for everyone after it.
   → TTL enforced lazily on every read/write; expired leases are treated as free.

4. **As the Director, I can see who holds what right now**, so I can decide whether to wait, reassign, or ask someone to wrap up.
   → `status` returns every live lease + recent history; `status?agent=` also says `allowed`/`blockedBy` for a specific agent (the exact shape the M2 PreToolUse hook reads).

5. **As an agent, my lease releases itself when my turn ends normally** — I shouldn't have to remember a manual `release` call as the last line of every script.
   → `onEvent` auto-releases on `task.completed` (every lease held by `evt.agent`) and on `work.done` (only leases acquired with `reason=<cardId>` for the card that closed — v0.1.4, see design.md §4).

---

## 3. API contract (as implemented in M1 — `app/plugins/studio-lease/index.js`)

Routes: `POST /plugin/studio-lease/{acquire,release,renew}` and `GET /plugin/studio-lease/status` (all four also reachable via the standard `/plugin/studio-lease/cmd` dispatcher).

### `acquire`

```
POST /plugin/studio-lease/acquire
{ "agent": "meguro-rin", "studioId": "default", "ttlSec": 900, "reason": "turntable capture" }
```

- `studioId` defaults to `"default"` (single-Studio office) · `ttlSec` defaults to **900**, clamped 1–3600.
- Same agent re-acquiring the same `studioId` **extends** the existing lease instead of deadlocking on itself (`renewed:true`).

200 (free, or already yours):
```json
{ "ok": true, "leaseId": "…", "agent": "meguro-rin", "agentName": "Meguro Rin",
  "studioId": "default", "reason": "turntable capture", "ttlSec": 900,
  "acquiredAt": 1789824224096, "expiresAt": 1789825124096,
  "remainingSec": 900, "renewals": 0, "renewed": false }
```

409 (held by someone else):
```json
{ "ok": false, "msg": "...", "holder": "oribe-souta", "holderName": "Oribe Souta",
  "reason": "RollPrompt patch", "remainingSec": 214, "studioId": "default", "leaseId": "…", "expiresAt": … }
```

### `release`

```
POST /plugin/studio-lease/release
{ "leaseId": "…" }            // or: { "agent": "meguro-rin", "studioId": "default" }
```
`{ agent }` alone drops **every** lease that agent holds. → `{ ok:true, released:[…], count }` or `404`.

### `renew`

```
POST /plugin/studio-lease/renew
{ "leaseId": "…", "ttlSec": 900 }   // or { "agent": "meguro-rin", "ttlSec": 900 }
```
Only the holder can renew. → `200` (updated lease) · `404` ("acquire again") · `409` (not yours).

### `status`

```
GET /plugin/studio-lease/status?studioId=default&agent=meguro-rin
```
→ `{ ok:true, now, count, leases:[…], history:[…] }`, plus — only when `agent=` is passed —
`{ allowed, holds, blockedBy, message }`, the shape M2's PreToolUse hook reads to gate a tool call.

**Auto-release triggers** (no explicit `release` needed): TTL expiry (checked lazily on every read/write — no background timer), `task.completed` (every lease held by `evt.agent`), `work.done` (**only** leases whose `reason` equals the closed card's `evt.item.id` — bind a lease to a card with `reason=<cardId>` at `acquire` time, otherwise closing a card releases nothing; v0.1.4).

---

## 4. `mcp__Roblox_Studio__*` tool inventory — who needs a lease

28 tools registered in this office. Split by whether the call can corrupt or race another turn's Studio state (§1's failure mode) if run without holding the lease.

### 🔒 Needs a lease first

| Tool | Why |
|---|---|
| `execute_luau` | Runs arbitrary code against the live DataModel — the highest-blast-radius call there is. |
| `multi_edit` | Writes multiple instance properties at once. |
| `start_stop_play` | Toggles Play/Edit for the *whole* Studio window — blocks every other tool for anyone else mid-toggle. |
| `screen_capture` | Depends on the camera/viewport being undisturbed for the capture window — the exact call that produced §1a and §1b's black frames. |
| `character_navigation` | Moves the player character in Play mode — shared game state. |
| `user_keyboard_input` / `user_mouse_input` | Synthetic input into the live viewport/game — collides with anyone else's input or camera move. |
| `insert_asset` | Inserts a new instance into the place. |
| `generate_material` / `generate_mesh` / `generate_procedural_model` / `generate_texture` | Async generation jobs that attach their result into the DataModel/viewport — same class as `insert_asset`. |
| `segment_mesh` | Mutates/analyzes a specific mesh instance in-place. |

### 📖 Read-only — skip the queue

| Tool | Why |
|---|---|
| `list_roblox_studios` | Lists open Studio windows office-wide — not scoped to one Studio's state. |
| `get_studio_state` | Snapshot read (Edit/Play, place, selection) — no mutation. |
| `get_console_output` | Reads the console buffer. |
| `search_game_tree` / `inspect_instance` / `script_read` / `script_grep` / `script_search` | Read the DataModel/source tree — this is most of the "two turns overlapped and it was fine" rows in §1c's table. |
| `search_asset` | Queries the asset catalog, not the open place. |
| `http_get` | Generic network fetch, unrelated to Studio state. |
| `wait_job_finished` | Polls an async job's status — the job itself (if it's one of the 🔒 tools above) should hold its own lease. |
| `store_image` / `upload_image` | Office-side image storage, not a Studio call. |
| `skill` / `subagent` | Meta/orchestration — no direct Studio I/O. |

---

## 5. Acceptance criteria + test plan

| # | Scenario | Acceptance criteria | Test plan |
|---|---|---|---|
| 1 | **Conflict** | Agent B `acquire`s a `studioId` Agent A already holds → `409` with `holder`, `holderName`, `reason`, `remainingSec` matching A's live lease exactly. | `acquire` as A (`ttlSec=60`), immediately `acquire` as B same `studioId` → assert `409` body fields against A's `acquire` response. |
| 2 | **TTL expiry** | A lease past `expiresAt` is treated as free on the *next read or write* — no background timer needed. | `acquire` with `ttlSec=1`, sleep 2s, `acquire` as a different agent → expect `200`, not `409`. Also hit `status` right after expiry and confirm the expired lease is absent from `leases[]`. |
| 3 | **Auto-release on turn end** | A `task.completed` for the holding agent frees every lease it holds immediately, before TTL would've expired. A `work.done` frees only the lease bound to that card (`reason=<cardId>`) and must leave every other lease — including the same agent's — untouched. | `acquire` with `ttlSec=900`. Emit `task.completed{agent}` via whatever the daemon uses to fire `onEvent`. Immediately `acquire` as another agent → expect `200`, not `409`. For `work.done`: hold two leases, one with `reason=<cardId>` and one with another reason, move that card to `done` → only the bound one is gone (`node tests/event-scope-proof.js`, `tests/proof.sh` case 6). |
| 4 | **Status** | `status` lists every live lease + history; `status?agent=` adds `allowed`/`holds`/`blockedBy`/`message` for that specific agent. | `acquire` as A, then `status` (no filter) → A's lease in `leases[]`. `status?agent=B` (B ≠ holder) → `allowed:false`, `blockedBy:"A"`. `status?agent=A` → `allowed:true`, `holds:true`. |
| 5 | **Renew** | Only the current holder can extend; a non-holder's `renew` is rejected without touching the lease. | `acquire` as A (`ttlSec=60`). `renew{agent:B}` on the same `studioId` → `409`. `renew{agent:A, ttlSec:900}` → `200`, `expiresAt` pushed out, `remainingSec` ≈ 900. |
| 6 | **Default TTL** | 900s (current M1 default) is the right office-wide default. | See below — backed by real job timing, not a guess. |

### Default TTL — sized from a real turn, not a guess

`turntable-green-20260919.md` job `mu8fuk51td9k` (12-frame turntable, same place as §1c): created **13:43:49.6Z**, `guiState.hide` at **13:46:47.5Z**, done at **13:52:11Z** → **502s (8m 22s) end-to-end** for one full Studio turn, with the pre-capture setup phase alone (spawn → framing chunk → `/resolve`) accounting for ~130s of that (mostly the model streaming a ~19KB Luau chunk token-by-token, per that doc's §3 breakdown). Per-frame gaps ran 18–31s, well under the plugin's own 120s `MULTI_FRAME_TIMEOUT_MS`.

**900s (the current default) covers this with ~80% headroom** and is the right default to keep — it's sized for the heaviest routine job we have real numbers for (multi-frame turntable), not the common case (a single `hero` shot or a quick `execute_luau` probe finishes in well under a minute and just returns the lease early via `release`). `renew` exists precisely for the outlier that runs long; no case in §1's evidence needed more than one renewal's worth of margin.

---

## Next steps

- [x] M1 (lease registry + routes) — deployed, `app/plugins/studio-lease` v0.1.0 (Souta)
- [ ] M2 — PreToolUse hook reads `status?agent=` and blocks/allows `mcp__Roblox_Studio__*` calls per §4's split (owner: Souta, per `notes.md` 2026-09-19: *"no PreToolUse hook until CEO OKs settings.json edit"* — blocked on that approval)
- [ ] Kaede — UX copy for the `409` denial message shown in-chat to a blocked agent (chat-only per the approved split, no panel.html edits)
- [ ] Run the §5 test plan against the live M1 deploy once M2's hook exists to exercise it end-to-end (I'll pick this up)
