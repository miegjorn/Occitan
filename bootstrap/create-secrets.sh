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

for ns in occitan-system agents; do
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
# corrier-as-tokens (appservice tokens shared by Synapse's init container in occitan-system and the Corrièr
# gateways in agents) must exist in BOTH namespaces with the SAME values, else pods hit CreateContainerConfigError.
# Generated locally, never printed; created only if absent so re-runs keep the values.
if ! kubectl -n occitan-system get secret corrier-as-tokens >/dev/null 2>&1; then
  A="$(head -c 32 /dev/urandom | base64 | tr -d '/+=\n')"; H="$(head -c 32 /dev/urandom | base64 | tr -d '/+=\n')"
  for ns in occitan-system agents; do
    kubectl -n "$ns" create secret generic corrier-as-tokens --from-literal=as_token="$A" --from-literal=hs_token="$H"
  done
else
  kubectl -n occitan-system get secret corrier-as-tokens -o json \
    | python3 -c "import sys,json;d=json.load(sys.stdin);d['metadata']={'name':'corrier-as-tokens','namespace':'agents'};print(json.dumps(d))" \
    | kubectl apply -f - >/dev/null
fi
echo "✓ secrets created. Next: Caissa/scripts/init-openbao.sh once openbao is up."
