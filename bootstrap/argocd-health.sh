#!/usr/bin/env bash
# Register the ArgoCD custom health checks this stack needs (idempotent; also used by argocd-bootstrap.sh):
#   argoproj.io_Application  child Applications report their health, so sync waves in deploy/apps/ wait for them
#   Service                  core-group Service: a LoadBalancer Service is Healthy (kind has no external IP) - Services ONLY
# Lua lives in bootstrap/argocd-health/<name>.lua, where <name> is the argocd-cm key suffix: `<group>_<Kind>` for
# named groups, and just `<Kind>` for the core group (ArgoCD rejects a leading underscore: `_Service` never matches).
set -euo pipefail
ARGOCD_NAMESPACE="${ARGOCD_NAMESPACE:-argocd}"
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/argocd-health" && pwd)"
python3 -I - "$DIR" <<'PY' | kubectl patch configmap argocd-cm -n "${ARGOCD_NAMESPACE}" --type merge --patch-file /dev/stdin
import glob, json, os, sys
data = {}
for f in sorted(glob.glob(os.path.join(sys.argv[1], "*.lua"))):
    data["resource.customizations.health." + os.path.basename(f)[:-4]] = open(f).read()
# remove the key an earlier revision of this script wrote (it never matched anything)
data["resource.customizations.health._Service"] = None
print(json.dumps({"data": data}))
PY
echo "✓ ArgoCD health checks registered: $(ls "$DIR" | sed 's/\.lua$//' | tr '\n' ' ')"
