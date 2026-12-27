#!/usr/bin/env bash
# Manage Ripple promo codes and Premium, and tidy up.
#
#   ./scripts/codes.sh new CODE DAYS MAX_USES EXPIRES   create a code
#        e.g. ./scripts/codes.sh new random 30 1 2027-06-30   (one person, random code)
#   ./scripts/codes.sh list                              show all codes and their uses
#   ./scripts/codes.sh delete CODE                       delete one code
#   ./scripts/codes.sh delete --all                      delete every code
#   ./scripts/codes.sh revoke UID                        end someone's Premium now
#   ./scripts/codes.sh clean                             delete expired invites and old Jams now
#                                                        (it also happens by itself every hour)
#
# Deleting a code stops new redemptions; Premium already given keeps running
# until it ends (use "revoke" to end it early).
# Needs your admin token in ~/.ripple-admin-token (never commit it).
set -euo pipefail

WORKER="https://ripple-worker.rohan-debnath.workers.dev"
TOKEN_FILE="$HOME/.ripple-admin-token"
[ -f "$TOKEN_FILE" ] || { echo "Missing $TOKEN_FILE"; exit 1; }

call() { # path, json body
  curl -sS -X POST "$WORKER$1" \
    -H "Authorization: Bearer $(cat "$TOKEN_FILE")" \
    -H "Content-Type: application/json" -d "$2"
  echo
}
usage() { sed -n '4,12p' "$0"; exit 1; }

case "${1:-}" in
  new)
    [ $# -eq 5 ] || usage
    CODE="$2"
    if [ "$CODE" = "random" ]; then
      CODE="RIPPLE-$(head -c 64 /dev/urandom | tr -dc 'A-HJ-NP-Z2-9' | head -c 6)"
    fi
    call /admin/codes "{\"code\":\"$CODE\",\"days\":$3,\"maxUses\":$4,\"expires\":\"$5\"}" ;;
  list)
    call /admin/codes/list '{}' ;;
  delete)
    [ $# -eq 2 ] || usage
    if [ "$2" = "--all" ]; then
      read -r -p "Delete EVERY promo code? [y/N] " OK
      [ "$OK" = "y" ] || exit 1
      call /admin/codes/delete '{"all":true}'
    else
      call /admin/codes/delete "{\"code\":\"$2\"}"
    fi ;;
  revoke)
    [ $# -eq 2 ] || usage
    call /admin/premium/revoke "{\"uid\":\"$2\"}" ;;
  clean)
    call /admin/cleanup '{}' ;;
  *) usage ;;
esac
