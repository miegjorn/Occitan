#!/usr/bin/env bash
# Create the bootstrap k8s secrets the stack needs BEFORE the first sync.
# Values come from the environment; nothing is stored in this repository.
#
#   GHCR_PAT           (required) GitHub PAT with read:packages — the
#                      ghcr.io/miegjorn/* images are private (anonymous pulls return 403)
#   GHCR_USER          (default: bedardpl)
#   ANTHROPIC_API_KEY  (optional) creates the 'anthropic' secret
#
# Run after argocd-bootstrap.sh (or before — namespaces are created here).
# OpenBao init/seeding stays in Caissa: scripts/init-openbao.sh, scripts/seed-secret.sh.
set -euo pipefail
: "${GHCR_PAT:?GHCR_PAT must be set (PAT with read:packages)}"
GHCR_USER="${GHCR_USER:-bedardpl}"

for ns in nervi occitan-system agents; do
  kubectl create namespace "$ns" --dry-run=client -o yaml | kubectl apply -f -
  kubectl -n "$ns" create secret docker-registry ghcr-creds \
    --docker-server=ghcr.io --docker-username="$GHCR_USER" --docker-password="$GHCR_PAT" \
    --dry-run=client -o yaml | kubectl apply -f -
done
if [ -n "${ANTHROPIC_API_KEY:-}" ]; then
  for ns in occitan-system agents; do
    kubectl -n "$ns" create secret generic anthropic --from-literal=api-key="$ANTHROPIC_API_KEY" \
      --dry-run=client -o yaml | kubectl apply -f -
  done
fi
echo "✓ secrets created. Next: Caissa/scripts/init-openbao.sh once openbao is up."
