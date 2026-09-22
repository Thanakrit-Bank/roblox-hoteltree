# Studio Lease — UX copy (TH / EN)

Source: Zoukei Kaede, delivered in chat 2026-09-19 (copy only, per role). Filed by Shino.
Owner for integration: Souta (plugin lead). Notes at the bottom are Shino's, not Kaede's.

| Key | TH | EN |
| :--- | :--- | :--- |
| Deny | ไม่สามารถจองได้ เนื่องจาก {holder} กำลังถือ Studio อยู่ (เหตุผล: {reason}) จะว่างในอีก {remainingMin} นาที | Access denied: {holder} is currently holding Studio for {reason}. It will be available in {remainingMin} minutes. |
| Status-Idle | ว่าง | Available |
| Status-Held | ถือโดย {holder} (เหลือ {remainingMin} นาที) | Held by {holder} ({remainingMin}m remaining) |
| Status-Expiring | ใกล้หมดเวลา | Almost expired |
| Status-Expired | หมดเวลาแล้ว | Expired |
| Color-Idle | #4CAF50 | #4CAF50 |
| Color-Held | #FF9800 | #FF9800 |
| Color-Expiring | #F44336 | #F44336 |
| Color-Expired | #9E9E9E | #9E9E9E |
| Feed-Acquire | {holder} ได้เริ่มใช้งาน Studio แล้ว | {holder} has acquired Studio. |
| Feed-Release | {holder} ได้ปล่อย Studio แล้ว | {holder} has released Studio. |
| Feed-Renew | ⏱ {agent} ต่อเวลาใช้งานอีก {min} นาที | ⏱ {agent} renewed the lease for {min} min |
| Feed-Expire | 💀 {agent} หมดเวลาใช้งานโดยไม่ได้กดปล่อย | 💀 {agent} lease expired without release |

## Integration notes (Shino, 2026-09-19)

1. **Unit mismatch.** index.js and the 409 body expose `remainingSec`, not `remainingMin`. Derive `remainingMin = Math.ceil(remainingSec / 60)` for display, and when remainingSec < 60 show seconds instead of "0 นาที / 0 minutes".
2. **Placeholder `{holder}`** should be `holderName` (display name), not the raw agent id. `{reason}` may be empty — drop the "(เหตุผล: …)" / "for …" clause when it is.
3. **Colors.** panel.html already has a palette (`--ok #5eea9c`, `--warn #ffb454`, `--dim #7f92b8`). Map Idle→`--ok`, Held→`--warn`, Expired→`--dim`, and add one `--danger` for Expiring. Do not paste the Material hex values in as-is; keep the panel's own theme.
4. **Expiring state** does not exist in the registry (events are acquired / released / renewed / expired). If you want it, it is a panel-side rule only (e.g. remainingSec ≤ 60), not a new lease state.
5. **Feed lines** map to the existing history icons: acquired 🔑, released 🔓, renewed ⏱, expired 💀. Renew/Expire copy delivered by Kaede 2026-09-20 (rows Feed-Renew / Feed-Expire above). Their placeholders are `{agent}` and `{min}`: use holderName for `{agent}` to match the other rows, and `{min}` = Math.ceil(ttlSec / 60) of the new TTL on renew.
6. Language: panel is `lang="en"` today. If the panel gets a TH/EN toggle, keep EN as default and keep the 409 `msg` field in EN (agents read it).

## Integration record — Feed-Renew / Feed-Expire (Souta, 2026-09-20, v0.1.2)

Both rows are live in `index.js` (`renewLine` / `expireLine`). Proof:
[`docs/proof-m1-feed.md`](proof-m1-feed.md) · rerun with `node tests/feed-proof.js`.

7. **What shipped, against Kaede's text.** Her sentences are verbatim; the studioId is
   appended in a trailing parenthetical, because the registry holds one lease *per*
   studioId and a feed line that does not say which Studio is ambiguous the moment two are
   leased. EN only, per note 6 — the 🔑/🔓 lines were already EN, and a feed that mixes
   languages line by line reads worse than one that picks a side. The TH column stays filed
   here for the day the panel gets a toggle; nothing in the code blocks it.
8. **One deviation, `ttlPhrase`.** `{min}` is `Math.ceil(ttlSec / 60)` as note 5 asks, but
   below 60 s the line says `3s` instead of `1 min`. Not Shino's note 1 (that rule is about
   *remaining* time) — the reason is narrower: sub-minute renews are exactly what the proof
   run does, and "renewed the lease for 1 min" after a 3 s renew states something that did
   not happen. Every real turn renews for ≥ 60 s and renders Kaede's row unchanged. One
   helper to revert if Kaede or Shino would rather have the literal text.
9. **Three call sites, not two.** `renew()`, the re-entrant branch of `acquire()` (the same
   agent asking again is recorded as `renewed`), and the `dropped` loop in `withState()` for
   expiry. The expire line fires exactly once per lease because `sweep()` deletes the lease
   before the loop runs, so the next reader has nothing to drop.
10. **`ctx.feed` does not persist.** It is a `chat.message` broadcast only. These two lines
   cannot be verified from `leases.json`, `/state` or any log after the fact — the only
   honest proof holds a WebSocket across the whole cycle. And that socket gets the office's
   recent history replayed to it tagged `replay: true`: count those and a second run
   "proves" every line twice. `tests/feed-proof.js` drops them.
