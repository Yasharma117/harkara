#!/usr/bin/env bash
# The Mac's part of the nightly: War Council battle 2 on Inkling 2 Mini, on the Mac's GPU (free; GitHub's runner has no
# GPU and would take ~20 min a turn). Run by launchd at 01:30 IST (deploy/com.harkara.council.plist). If GitHub's nightly
# already fought battle 2 on Gemma (the Mac was asleep), this does nothing; if this posts first, GitHub skips battle 2.
#   bash deploy/mac-council.sh            (MODEL, REPO, PORT, WATCHES overridable)
set -uo pipefail
REPO=${REPO:-$HOME/otherfm/harkara-council} # its own clone: never touches the working copy
MODEL=${MODEL:-/Volumes/HOARDE/models/Inkling-2-Mini-GSQ-RCO-IQ2_S.gguf}
PORT=${PORT:-8091}
export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH" # ~/.local/bin first: its Node (26) runs .ts files; Homebrew's 22 can't
node -e 'process.exit(+process.versions.node.split(".")[0] >= 23 ? 0 : 1)' || { echo "need Node 23+ (have $(node --version))"; exit 1; }
[ -d "$REPO/.git" ] || git clone -q https://github.com/Yasharma117/harkara.git "$REPO" || exit 1
cd "$REPO" || exit 1
log() { echo "$(date '+%F %T') $*"; }
DATE=$(TZ=Asia/Kolkata date +%F)
ID="ladder-$DATE-2"

# on battery the Mac drops back to sleep between brief wakes and every turn times out (6 Dec: 6 h, nothing fought)
pmset -g batt | grep -q "AC Power" || { log "on battery: skipping; GitHub fights battle 2 on Gemma after 06:00"; exit 0; }
[ -s "$MODEL" ] || { log "model file missing ($MODEL): is the drive mounted?"; exit 1; }
git fetch -q origin main && git checkout -q -B main origin/main && git reset -q --hard origin/main || { log "couldn't update main"; exit 1; }
grep -q "\"id\":\"$ID\"" client/public/replay/index.json && { log "$ID already fought"; exit 0; }

log "starting Inkling on the GPU"
# one general at a time (-np 1): four at once overflow the 17 GB
llama-server -m "$MODEL" --host 127.0.0.1 --port "$PORT" -c 8192 -np 1 --jinja -ngl 99 > /tmp/harkara-inkling.log 2>&1 &
SERVER=$!
trap 'kill $SERVER 2>/dev/null' EXIT
for i in $(seq 1 600); do curl -fs "http://127.0.0.1:$PORT/health" >/dev/null && break; sleep 2; done
curl -fs "http://127.0.0.1:$PORT/health" >/dev/null || { log "Inkling didn't start"; tail -20 /tmp/harkara-inkling.log; exit 1; }

# 12 watches, not 30: the fanless 16 GB Air slows to ~3 min a turn and stalled after 4 h on 3 Dec
# battle 2 only, all four generals on Inkling; dealt tactics (the Mac doesn't read the visitor queue)
caffeinate -i env LOCAL_SERIAL=1 LOCAL_LLM_URL="http://127.0.0.1:$PORT/v1" LOCAL_MAX_TOKENS=3000 LOCAL_EXTRA='{"chat_template_kwargs":{"reasoning_effort":"low"}}' LADDER_MODELS=local,inkling LADDER_DIR="$(mktemp -d)" \
  node engine/ladder.ts --battles 2 --only 2 --date "$DATE" --watches "${WATCHES:-12}" || { log "battle failed"; exit 1; }
[ -f "client/public/replay/$ID/end.json" ] || { log "no result for $ID"; exit 1; }

# merges onto GitHub's latest battle lists if it pushed meanwhile (5 Dec: a plain rebase conflicted and the battle was lost)
node deploy/publish.mjs "council on Inkling 2 Mini (Mac GPU)" && { log "published $ID"; exit 0; }
log "couldn't push $ID"; exit 1
