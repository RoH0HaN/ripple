#!/usr/bin/env bash
# Create a Ripple promo code.
#
#   ./scripts/new-code.sh CODE DAYS MAX_USES EXPIRES
#   ./scripts/new-code.sh CSE2026 30 60 2027-03-31
#
# CODE: 4-32 letters/digits/dashes. Leave it as "random" for a random one.
# DAYS: Premium days each person gets. MAX_USES: how many people can use it.
# EXPIRES: last day the code works (YYYY-MM-DD, India time).
#
# Needs your admin token in ~/.ripple-admin-token (one line, never commit it).
set -euo pipefail

WORKER="https://ripple-worker.rohan-debnath.workers.dev"
TOKEN_FILE="$HOME/.ripple-admin-token"

if [ $# -ne 4 ]; then
  sed -n '2,12p' "$0"; exit 1
fi
[ -f "$TOKEN_FILE" ] || { echo "Missing $TOKEN_FILE"; exit 1; }

CODE="$1"
if [ "$CODE" = "random" ]; then
  CODE="RIPPLE-$(head -c 32 /dev/urandom | tr -dc 'A-HJ-NP-Z2-9' | head -c 6)"
fi

curl -sS -X POST "$WORKER/admin/codes" \
  -H "Authorization: Bearer $(cat "$TOKEN_FILE")" \
  -H "Content-Type: application/json" \
  -d "{\"code\":\"$CODE\",\"days\":$2,\"maxUses\":$3,\"expires\":\"$4\"}"
echo
