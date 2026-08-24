#!/usr/bin/env bash
# drip-airdrop.sh — top up a Solana devnet address by dripping small airdrops
# on a slow, jittered schedule that plays nice with faucet rate limits.

set -euo pipefail

DEFAULT_AMOUNT=2
RPC_URL=${RPC_URL:-devnet}
MIN_SLEEP=${MIN_SLEEP:-300}      # 5 minutes
MAX_SLEEP=${MAX_SLEEP:-900}      # 15 minutes
BACKOFF_CAP=${BACKOFF_CAP:-3600} # ceiling on any single wait

usage() {
  cat <<EOF
Usage: ${0##*/} <RECIPIENT_ADDRESS> <TARGET_SOL> [AMOUNT_PER_REQUEST]

Loops 'solana airdrop' until the balance of RECIPIENT_ADDRESS reaches
TARGET_SOL, waiting ${MIN_SLEEP}-${MAX_SLEEP}s (uniform jitter) between attempts and
backing off exponentially while the faucet keeps refusing.

Arguments:
  RECIPIENT_ADDRESS   base58 address to fund (try: \$(solana address))
  TARGET_SOL          stop once 'solana balance' reaches this many SOL
  AMOUNT_PER_REQUEST  SOL to request per airdrop (default: ${DEFAULT_AMOUNT})

Environment overrides:
  RPC_URL      cluster URL or moniker passed to --url (default: devnet)
  MIN_SLEEP    minimum seconds between attempts (default: 300)
  MAX_SLEEP    maximum seconds between attempts, pre-backoff (default: 900)
  BACKOFF_CAP  hard ceiling in seconds on any single wait (default: 3600)

Example — fund your configured wallet up to 10 SOL, 2 SOL at a time:
  ${0##*/} "\$(solana address)" 10
EOF
}

log() { printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"; }

case ${1:-} in
  -h|--help) usage; exit 0 ;;
esac

if (( $# < 2 || $# > 3 )); then
  usage >&2
  exit 1
fi

ADDRESS=$1
TARGET_SOL=$2
AMOUNT=${3:-$DEFAULT_AMOUNT}

command -v solana >/dev/null || { log "error: 'solana' CLI not found in PATH"; exit 1; }

[[ $ADDRESS =~ ^[1-9A-HJ-NP-Za-km-z]{32,44}$ ]] ||
  { log "error: '${ADDRESS}' does not look like a base58 Solana address"; exit 1; }

is_positive_number() {
  [[ $1 =~ ^([0-9]+(\.[0-9]*)?|\.[0-9]+)$ ]] && awk -v n="$1" 'BEGIN { exit !(n > 0) }'
}
is_positive_number "$TARGET_SOL" ||
  { log "error: TARGET_SOL must be a positive number, got '${TARGET_SOL}'"; exit 1; }
is_positive_number "$AMOUNT" ||
  { log "error: AMOUNT_PER_REQUEST must be a positive number, got '${AMOUNT}'"; exit 1; }
for v in MIN_SLEEP MAX_SLEEP BACKOFF_CAP; do
  [[ ${!v} =~ ^[0-9]+$ ]] ||
    { log "error: ${v} must be a whole number of seconds, got '${!v}'"; exit 1; }
done

get_balance() {
  local out
  out=$(solana balance "$ADDRESS" --url "$RPC_URL" 2>/dev/null) || return 1
  printf '%s' "${out%% *}"
}

reached_target() {
  awk -v bal="$1" -v tgt="$TARGET_SOL" 'BEGIN { exit !(bal + 0 >= tgt + 0) }'
}

next_wait() {
  # Uniform jitter in [MIN_SLEEP, MAX_SLEEP], doubled per consecutive failure
  # (capped at 8x), never exceeding BACKOFF_CAP.
  local streak=$1 span base mult wait
  span=$(( MAX_SLEEP - MIN_SLEEP + 1 ))
  (( span < 1 )) && span=1
  base=$(( MIN_SLEEP + (RANDOM * 32768 + RANDOM) % span ))
  mult=$(( 1 << (streak > 3 ? 3 : streak) ))
  wait=$(( base * mult ))
  (( wait > BACKOFF_CAP )) && wait=$BACKOFF_CAP
  printf '%s' "$wait"
}

trap 'echo; log "interrupted"; exit 130' INT TERM

attempt=0
fail_streak=0

log "dripping ${AMOUNT}-SOL airdrops to ${ADDRESS} (cluster: ${RPC_URL}) until balance >= ${TARGET_SOL} SOL"

while :; do
  if balance=$(get_balance); then
    if reached_target "$balance"; then
      log "target reached: ${balance} SOL >= ${TARGET_SOL} SOL"
      exit 0
    fi
  else
    log "warning: could not fetch balance (RPC unreachable?); retrying in 30s"
    sleep 30
    continue
  fi

  attempt=$(( attempt + 1 ))
  log "attempt ${attempt}: balance ${balance} SOL; requesting ${AMOUNT} SOL"

  if output=$(solana airdrop "$AMOUNT" "$ADDRESS" --url "$RPC_URL" 2>&1) &&
     [[ $output == *Signature:* ]]; then
    fail_streak=0
    log "airdrop confirmed"
    if balance=$(get_balance) && reached_target "$balance"; then
      log "target reached: ${balance} SOL >= ${TARGET_SOL} SOL"
      exit 0
    fi
  else
    fail_streak=$(( fail_streak + 1 ))
    lower=${output,,}
    last_line=${output##*$'\n'}
    case "$lower" in
      *"rate limit"*|*rate-limit*|*ratelimit*|*429*|*"too many requests"*|*"airdrop request failed"*|*"limit reached"*)
        log "faucet rate-limited (${fail_streak} in a row): ${last_line}" ;;
      *)
        log "airdrop failed (${fail_streak} in a row): ${last_line}" ;;
    esac
  fi

  wait=$(next_wait "$fail_streak")
  log "next attempt in ${wait}s (~$(( (wait + 30) / 60 )) min)"
  sleep "$wait"
done
