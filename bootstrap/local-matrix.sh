#!/usr/bin/env bash
# Local Matrix test helper for the kind cluster (see docs/local-matrix-test.md).
#
#   bootstrap/local-matrix.sh users     create @tester and @admin with random passwords (printed once, not stored)
#   bootstrap/local-matrix.sh forward   port-forward Synapse -> localhost:8008 and Element Web -> localhost:8081
set -euo pipefail
NS=occitan-system
case "${1:-}" in
  users)
    for u in tester admin; do
      pw="$(head -c 18 /dev/urandom | base64 | tr -d '/+=' | head -c 20)"
      flag=--no-admin; [ "$u" = admin ] && flag=--admin
      kubectl -n "$NS" exec deploy/synapse -- register_new_matrix_user \
        -c /config/homeserver.yaml -u "$u" -p "$pw" "$flag" http://localhost:8008 >/dev/null
      echo "@$u:occitane.guilhem  password: $pw"
    done ;;
  forward)
    kubectl -n "$NS" port-forward --address 127.0.0.1 svc/synapse 8008:8008 &
    kubectl -n "$NS" port-forward --address 127.0.0.1 svc/element 8081:80 &
    echo "Synapse http://localhost:8008   Element Web http://localhost:8081  (Ctrl-C to stop)"
    wait ;;
  *) echo "usage: $0 users|forward" >&2; exit 2 ;;
esac
