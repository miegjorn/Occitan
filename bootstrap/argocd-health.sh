#!/usr/bin/env bash
# Register the ArgoCD custom health checks this stack needs (idempotent; also used by argocd-bootstrap.sh):
#   argoproj.io_Application  child Applications report their health, so sync waves in deploy/apps/ wait for them
#   _Service                 core-group Service: a LoadBalancer Service is Healthy (kind has no external IP) - Services ONLY
# Lua lives in bootstrap/argocd-health/<group>_<Kind>.lua (core group = empty group, hence the leading underscore).
set -euo pipefail
ARGOCD_NAMESPACE="${ARGOCD_NAMESPACE:-argocd}"
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/argocd-health" && pwd)"
python3 -I - "$DIR" <<'PY' | kubectl patch configmap argocd-cm -n "${ARGOCD_NAMESPACE}" --type merge --patch-file /dev/stdin
import glob, json, os, sys
data = {}
for f in sorted(glob.glob(os.path.join(sys.argv[1], "*.lua"))):
    data["resource.customizations.health." + os.path.basename(f)[:-4]] = open(f).read()
print(json.dumps({"data": data}))
PY
echo "✓ ArgoCD health checks registered: $(ls "$DIR" | sed 's/\.lua$//' | tr '\n' ' ')"
