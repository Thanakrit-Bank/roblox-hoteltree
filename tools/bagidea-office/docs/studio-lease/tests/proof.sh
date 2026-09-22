#!/usr/bin/env bash
# M1 proof — the four cases the card asks for, against the RUNNING office.
# Run: bash tests/proof.sh   (output is pasted verbatim into docs/proof-m1.md)
B=http://127.0.0.1:8787/plugin/studio-lease
J='content-type: application/json'
say() { printf '\n=== %s ===\n' "$*"; }
post() { curl -s -w '\n[HTTP %{http_code}]\n' -X POST "$B/$1" -H "$J" -d "$2"; }
get()  { curl -s -w '\n[HTTP %{http_code}]\n' "$B/$1"; }
# blocking sleep (the shell's own sleep is not available here)
nap()  { node -e "const b=new Int32Array(new SharedArrayBuffer(4));Atomics.wait(b,0,0,$1*1000)"; }

say "0. baseline — nobody holds anything"
get "status"

say "1. acquire — oribe-souta takes Studio bdcf1e98 for 900s"
OUT=$(curl -s -X POST "$B/acquire" -H "$J" -d '{"agent":"oribe-souta","studioId":"bdcf1e98","ttlSec":900,"reason":"tween pass on HotelSuite_BagIdea"}')
echo "$OUT"
LEASE=$(node -e "process.stdout.write(JSON.parse(process.argv[1]).leaseId||'')" "$OUT")
echo "[leaseId] $LEASE"

say "2. conflict — meguro-rin asks for the same Studio → 409 with holder + remainingSec"
post "acquire" '{"agent":"meguro-rin","studioId":"bdcf1e98","ttlSec":300,"reason":"screen capture"}'

say "2b. status?agent=meguro-rin — the shape the M2 hook will read"
get "status?agent=meguro-rin&studioId=bdcf1e98"

say "3. release — the holder gives it back, then the Studio is free"
post "release" "{\"leaseId\":\"$LEASE\"}"
get "status?studioId=bdcf1e98"

say "4. TTL expiry — a turn that dies holding a 3s lease frees the Studio by itself"
post "acquire" '{"agent":"zoukei-kaede","studioId":"bdcf1e98","ttlSec":3,"reason":"turn that will die"}'
echo "--- immediately: souta is refused ---"
post "acquire" '{"agent":"oribe-souta","studioId":"bdcf1e98","ttlSec":60,"reason":"waiting for kaede"}'
echo "--- 4s later, nobody released it: souta gets it ---"
nap 4
post "acquire" '{"agent":"oribe-souta","studioId":"bdcf1e98","ttlSec":60,"reason":"after the dead turn expired"}'

say "5. renew — only the holder may extend"
post "renew" '{"agent":"oribe-souta","studioId":"bdcf1e98","ttlSec":120}'
post "renew" '{"agent":"meguro-rin","studioId":"bdcf1e98","ttlSec":120}'

# Since v0.1.4 a closed card releases ONLY the lease bound to it with reason=<cardId>.
# So this case holds two leases at once and proves the card can reach exactly one of them.
say "6. auto-release on a real work.done event off the office task board (v0.1.4 scope)"
CARD=$(curl -s -X POST http://127.0.0.1:8787/tasks -H "$J" \
  -d '{"title":"studio-lease M1 proof card (auto-release)","owner":"oribe-souta","priority":3,"project":"Studio Lease"}')
echo "$CARD"
CID=$(node -e "const j=JSON.parse(process.argv[1]);process.stdout.write((j.item&&j.item.id)||j.id||'')" "$CARD")
echo "[card] $CID"
echo "--- lease A: bound to the card (reason=$CID) ---"
post "acquire" "{\"agent\":\"oribe-souta\",\"studioId\":\"bdcf1e98-m21bound\",\"ttlSec\":900,\"reason\":\"$CID\"}"
echo "--- lease B: same agent, another turn, another card ---"
post "acquire" '{"agent":"oribe-souta","studioId":"bdcf1e98-m21other","ttlSec":900,"reason":"another card still in progress"}'
get "status?agent=oribe-souta"
echo "--- move the card to done → work.done fires ---"
curl -s -X POST http://127.0.0.1:8787/tasks/move -H "$J" -d "{\"id\":\"$CID\",\"status\":\"done\"}" > /dev/null
nap 1
echo "--- A is gone without anyone calling release; B is untouched (the M2.1 fix) ---"
get "status?agent=oribe-souta"
post "release" '{"agent":"oribe-souta","studioId":"bdcf1e98-m21other"}'

say "7. agent path — the same four commands through /cmd"
curl -s -X POST "$B/cmd" -H "$J" -d '{"cmd":"acquire","args":"agent=oribe-souta studioId=bdcf1e98 ttlSec=30 reason=\"cmd path\""}'; echo
curl -s -X POST "$B/cmd" -H "$J" -d '{"cmd":"acquire","args":"agent=zoukei-kaede studioId=bdcf1e98 ttlSec=30"}'; echo
curl -s -X POST "$B/cmd" -H "$J" -d '{"cmd":"status","args":""}'; echo
curl -s -X POST "$B/cmd" -H "$J" -d '{"cmd":"release","args":"agent=oribe-souta"}'; echo

say "8. clean — nothing left leased, and the proof card is off the board"
get "status"
curl -s -X POST http://127.0.0.1:8787/tasks/delete -H "$J" -H "x-bagidea-ui: 1" -d "{\"id\":\"$CID\"}"; echo
