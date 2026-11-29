#!/usr/bin/env bash
# Local Matrix test helper for the kind cluster (see docs/local-matrix-test.md).
#
#   bootstrap/local-matrix.sh users     create @tester and @admin (idempotent); passwords only in
#                                       ~/.occitan-local/matrix-users.env (0600), never printed, never truncated
#   bootstrap/local-matrix.sh forward   port-forward Synapse -> 127.0.0.1:${SYNAPSE_PORT:-8008} and Element Web -> 127.0.0.1:${ELEMENT_PORT:-8081}
#                                       (127.0.0.1 only, never 0.0.0.0; override with SYNAPSE_PORT / ELEMENT_PORT)
#
# Note: register_new_matrix_user takes the password via -p, so it is visible in the synapse pod's process list
# while the command runs. Acceptable for a throwaway local cluster only.
set -euo pipefail
NS=occitan-system
HS=occitane.guilhem
SYNAPSE_PORT="${SYNAPSE_PORT:-8008}"
ELEMENT_PORT="${ELEMENT_PORT:-8081}"
case "${1:-}" in
  users)
    umask 077; mkdir -p ~/.occitan-local; out=~/.occitan-local/matrix-users.env; touch "$out"; chmod 600 "$out"
    for u in tester admin; do
      if grep -q "^@${u}:${HS}=" "$out"; then echo "skip @$u: already recorded in $out"; continue; fi
      pw="$(head -c 18 /dev/urandom | base64 | tr -d '/+=\n' | head -c 20)"
      flag=--no-admin; [ "$u" = admin ] && flag=--admin
      if kubectl -n "$NS" exec deploy/synapse -c synapse -- register_new_matrix_user \
           -c /config/homeserver.yaml -u "$u" -p "$pw" "$flag" http://localhost:8008 >/dev/null 2>&1; then
        printf '@%s:%s=%s\n' "$u" "$HS" "$pw" >> "$out"; echo "created @$u (password in $out)"
      else
        echo "could not create @$u (it probably exists but its password is not in $out; reset it through the Synapse admin API)" >&2
      fi
    done ;;
  forward)
    pids=()
    trap 'kill "${pids[@]}" 2>/dev/null || true' EXIT INT TERM
    kubectl -n "$NS" port-forward --address 127.0.0.1 svc/synapse "${SYNAPSE_PORT}:8008" & pids+=($!)
    kubectl -n "$NS" port-forward --address 127.0.0.1 svc/element "${ELEMENT_PORT}:80" & pids+=($!)
    echo "Synapse http://localhost:${SYNAPSE_PORT}   Element Web http://localhost:${ELEMENT_PORT}  (Ctrl-C to stop)"
    wait ;;
  *) echo "usage: $0 users|forward" >&2; exit 2 ;;
esac
