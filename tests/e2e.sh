#!/bin/sh
# End-to-end test: the real server and client, with two simulated MiSTers
# (A and B) sharing one user ID. Destroys /media/fat, so run it ONLY inside a
# throwaway container, never on a MiSTer. From the repository root:
#
#   docker run --rm -v "$PWD:/src:ro" -v mcs-target:/target -e CARGO_TARGET_DIR=/target \
#     -w /src rust:1-bookworm sh -c 'cargo build --release --locked --features server && sh tests/e2e.sh'
#
# BIN_DIR overrides where the two release binaries are (default /target/release).
set -u
B=${BIN_DIR:-/target/release}
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "PASS  $*"; }
bad() { fail=$((fail+1)); echo "FAIL  $*"; }
check() { if eval "$2"; then ok "$1"; else bad "$1"; fi; }

# --- server -----------------------------------------------------------------
mkdir -p /srv/user_saves && cd /srv
ROCKET_ADDRESS=127.0.0.1 ROCKET_PORT=8000 ROCKET_LIMITS='{ json = "25 MiB" }' ROCKET_LOG_LEVEL=critical \
  "$B/mister_save_server" > /srv/server.log 2>&1 &
for i in $(seq 1 50); do curl -s -o /dev/null http://127.0.0.1:8000/health && break; sleep 0.2; done
S=http://127.0.0.1:8000
check "server health" '[ "$(curl -s -o /dev/null -w %{http_code} $S/health)" = 200 ]'
U=$(curl -s $S/generate_user_id)
check "user id generated" 'echo "$U" | grep -Eq "^[0-9a-f-]{36}$"'

# --- path validation ----------------------------------------------------------
code=$(curl -s -o /dev/null -w %{http_code} -H 'Content-Type: application/json' -d "{\"name\":\"x.sav\",\"save_type\":\"GameSave\",\"core\":\"..\",\"hash\":1,\"modified_index\":0,\"user_id\":\"$U\",\"data\":[1]}" $S/upload_save/$U)
check "upload with core '..' refused (400)" '[ "$code" = 400 ]'
code=$(curl -s -o /dev/null -w %{http_code} -H 'Content-Type: application/json' -d "{\"user_id\":\"$U\",\"core\":\"SNES\",\"name\":\"../../../etc/passwd\",\"save_type\":\"GameSave\",\"modified_index\":0}" $S/fetch_save)
check "fetch with '../' name refused (404)" '[ "$code" = 404 ]'
code=$(curl -s -o /dev/null -w %{http_code} $S/fetch_user_data/not-a-uuid)
check "fetch_user_data with bad id refused (404)" '[ "$code" = 404 ]'

# --- two MiSTers ----------------------------------------------------------------
# /media/fat is a symlink switched between /devA and /devB.
for d in A B; do
  mkdir -p /dev$d/saves /dev$d/savestates /dev$d/config/nvram /dev$d/cloud_saves
  printf '[User]\nuser_id = %s\n\n[Server]\nserver_url = %s\n' "$U" "$S" > /dev$d/cloud_saves.ini
done
mkdir -p /media; use() { rm -f /media/fat; ln -s /dev$1 /media/fat; }
sync_dev() { use "$1"; echo "${2:-A}" | timeout 60 "$B/mister_save_client" --one-shot > /tmp/sync_$1.log 2>&1; }
remote_idx() { curl -s $S/fetch_user_data/$U | grep -o "\"modified_index\":[0-9]*" | head -1 | cut -d: -f2; }

mkdir -p /devA/saves/SNES; printf 'v1-from-A' > /devA/saves/SNES/Game.sav
sync_dev A
check "A uploads a new save" 'curl -s $S/fetch_user_data/$U | grep -q "SNES/Game.sav\|\"name\":\"Game.sav\""'

sync_dev B
check "B downloads it" '[ "$(cat /devB/saves/SNES/Game.sav 2>/dev/null)" = v1-from-A ]'

# A changes the save and syncs: change counter goes up on the server.
# (The interactive one-shot asks about every difference; A keeps its own.)
printf 'v2-from-A' > /devA/saves/SNES/Game.sav
sync_dev A LALL
check "A's change reaches the server (index 1)" '[ "$(remote_idx)" = 1 ]'

# B changed the same save without syncing first -> conflict; choose the server copy (R).
printf 'vB-local-progress' > /devB/saves/SNES/Game.sav
sync_dev B R
check "B gets A's newer version" '[ "$(cat /devB/saves/SNES/Game.sav)" = v2-from-A ]'
copy=$(ls /devB/cloud_saves/conflicts/saves/SNES/Game.sav.* 2>/dev/null | head -1)
check "B's own version kept as a conflict copy" '[ -n "$copy" ] && [ "$(cat "$copy")" = vB-local-progress ]'

# --- stale uploads (on a probe save no device uses) --------------------------------
up() { curl -s -o /dev/null -w %{http_code} -H 'Content-Type: application/json' -d "{\"name\":\"Probe.sav\",\"save_type\":\"GameSave\",\"core\":\"TEST\",\"hash\":$2,\"modified_index\":$1,\"user_id\":\"$U\",\"data\":[1,2,3]}" $S/upload_save/$U; }
check "first upload accepted (200)"                  '[ "$(up 1 5)" = 200 ]'
check "older upload refused (409)"                   '[ "$(up 0 6)" = 409 ]'
check "same index, different content refused (409)" '[ "$(up 1 6)" = 409 ]'
check "identical re-upload accepted (200)"           '[ "$(up 1 5)" = 200 ]'
check "newer upload accepted (200)"                  '[ "$(up 2 6)" = 200 ]'
check "savestate with the same name is not 'stale'"  '[ "$(curl -s -o /dev/null -w %{http_code} -H "Content-Type: application/json" -d "{\"name\":\"Probe.sav\",\"save_type\":\"SaveState\",\"core\":\"TEST\",\"hash\":9,\"modified_index\":0,\"user_id\":\"$U\",\"data\":[1]}" $S/upload_save/$U)" = 200 ]'

# --- conflict copy limit --------------------------------------------------------------
use B; mkdir -p /devB/cloud_saves/conflicts/saves/SNES
for t in 1 2 3 4 5 6 7; do printf old > "/devB/cloud_saves/conflicts/saves/SNES/Other.sav.$t"; done
printf 'server-version' > /devA/saves/SNES/Other.sav; sync_dev A LALL
printf 'b-version' > /devB/saves/SNES/Other.sav
sync_dev B RALL
check "B got the server's Other.sav" '[ "$(cat /devB/saves/SNES/Other.sav)" = server-version ]'
n=$(ls /devB/cloud_saves/conflicts/saves/SNES/Other.sav.* | wc -l)
check "at most 5 conflict copies kept (have $n)" '[ "$n" -le 5 ]'

echo; echo "== client log (B, last sync)"; tail -5 /tmp/sync_B.log
echo "== server log"; tail -5 /srv/server.log
echo; echo "RESULT: $pass passed, $fail failed"
[ "$fail" = 0 ]
