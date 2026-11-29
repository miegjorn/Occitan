#!/usr/bin/env bash
# Create the bootstrap k8s secrets the stack needs BEFORE the first sync.
# Values come from the environment; nothing is stored in this repository, and no secret value is ever
# put on a command line (manifests are generated in-process and piped to `kubectl apply -f -`).
#
#   GHCR_PAT           (required) a DEDICATED fine-grained/classic PAT with ONLY read:packages: the ghcr.io/miegjorn/*
#                      images are private. Do not reuse `gh auth token` (a broad token); it ends up in a cluster Secret.
#   GHCR_USER          (default: bedardpl)
#   ANTHROPIC_API_KEY  (optional) creates secret 'anthropic' key api-key
#   ANTHROPIC_OAUTH_TOKEN (optional) adds key oauth-token (a `claude setup-token` token; Guilhem prefers it)
#
# corrier-as-tokens (Synapse's init container reads it in occitan-system, the Corrièr gateways in agents) must
# exist in BOTH namespaces with the SAME values, else pods hit CreateContainerConfigError. Generated locally,
# never printed, and only created if absent so re-runs keep the values.
# OpenBao init/seeding stays in Caissa: scripts/init-openbao.sh, scripts/seed-secret.sh.
set -euo pipefail
: "${GHCR_PAT:?GHCR_PAT must be set (token with read:packages)}"
export GHCR_USER="${GHCR_USER:-bedardpl}"

# Server-side apply: unlike client-side `kubectl apply`, it does not copy the manifest (secret data included) into
# the kubectl.kubernetes.io/last-applied-configuration annotation.
apply_secret() { kubectl apply --server-side --force-conflicts -f - >/dev/null; }

# emit <namespace> <name> <type> <key=ENVVAR>... : secret manifest on stdout, values read from the environment
emit() {
  python3 -I - "$@" <<'PY'
import base64, json, os, sys
ns, name, typ, *pairs = sys.argv[1:]
data = {}
for p in pairs:
    k, var = p.split("=", 1)
    data[k] = base64.b64encode(os.environ[var].encode()).decode()
print(json.dumps({"apiVersion": "v1", "kind": "Secret", "type": typ,
                  "metadata": {"name": name, "namespace": ns}, "data": data}))
PY
}

CREATED=()
for ns in occitan-system agents; do
  kubectl create namespace "$ns" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
  DOCKERCFG="$(python3 -I -c 'import base64,json,os;u,p=os.environ["GHCR_USER"],os.environ["GHCR_PAT"];print(json.dumps({"auths":{"ghcr.io":{"username":u,"password":p,"auth":base64.b64encode(f"{u}:{p}".encode()).decode()}}}))')" \
    emit "$ns" ghcr-creds kubernetes.io/dockerconfigjson .dockerconfigjson=DOCKERCFG | apply_secret
  echo "ghcr-creds in $ns"
done
CREATED+=(ghcr-creds)

if [ -n "${ANTHROPIC_API_KEY:-}${ANTHROPIC_OAUTH_TOKEN:-}" ]; then
  : "${ANTHROPIC_API_KEY:=${ANTHROPIC_OAUTH_TOKEN}}" # guilhem's api-key env is required, keep the key present
  export ANTHROPIC_API_KEY
  for ns in occitan-system agents; do
    if [ -n "${ANTHROPIC_OAUTH_TOKEN:-}" ]; then
      emit "$ns" anthropic Opaque api-key=ANTHROPIC_API_KEY oauth-token=ANTHROPIC_OAUTH_TOKEN | apply_secret
    else
      emit "$ns" anthropic Opaque api-key=ANTHROPIC_API_KEY | apply_secret
    fi
    echo "anthropic in $ns"
  done
  CREATED+=(anthropic)
else
  echo "SKIPPED anthropic: neither ANTHROPIC_API_KEY nor ANTHROPIC_OAUTH_TOKEN is set (Guilhem cannot answer without it)"
fi

if ! kubectl -n occitan-system get secret corrier-as-tokens >/dev/null 2>&1; then
  export CORRIER_AS="$(head -c 32 /dev/urandom | base64 | tr -d '/+=\n')" CORRIER_HS="$(head -c 32 /dev/urandom | base64 | tr -d '/+=\n')"
  for ns in occitan-system agents; do
    emit "$ns" corrier-as-tokens Opaque as_token=CORRIER_AS hs_token=CORRIER_HS | apply_secret
    echo "corrier-as-tokens in $ns"
  done
else
  kubectl -n occitan-system get secret corrier-as-tokens -o json \
    | python3 -I -c "import sys,json;d=json.load(sys.stdin);d['metadata']={'name':'corrier-as-tokens','namespace':'agents'};print(json.dumps(d))" \
    | apply_secret
  echo "corrier-as-tokens copied to agents"
fi
CREATED+=(corrier-as-tokens)
echo "✓ created/updated: ${CREATED[*]}. Next: Caissa/scripts/init-openbao.sh once openbao is up."
