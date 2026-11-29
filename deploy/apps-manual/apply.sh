#!/usr/bin/env bash
# Apply one of the manual Applications WITHOUT auto-sync and trigger a single sync.
# The manifests here carry `automated: {prune, selfHeal}` because that is their final form (when they move to deploy/apps/);
# while staging we want a deliberate, one-shot sync instead.
#
#   deploy/apps-manual/apply.sh dispatcher
#   deploy/apps-manual/apply.sh component-agents      # edit the `agents:` list in the manifest first (git), then re-run
#
# Prints nothing secret. Run only after the calm checks agreed for each stage; it changes the live cluster.
set -euo pipefail
app="${1:?usage: $0 <dispatcher|component-agents>}"
dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
file="${dir}/${app}.yaml"
[ -f "$file" ] || { echo "no such manifest: $file" >&2; exit 2; }
ctx="${KUBE_CONTEXT:-kind-occitan}"
python3 -I - "$file" <<'PY' | kubectl --context "$ctx" apply -f - 
import re, sys
s = open(sys.argv[1]).read()
print(re.sub(r"    automated:\n      prune: true\n      selfHeal: true\n", "", s))
PY
kubectl --context "$ctx" -n argocd annotate app "$app" argocd.argoproj.io/refresh=hard --overwrite >/dev/null
sleep 5
kubectl --context "$ctx" -n argocd patch app "$app" --type merge \
  -p '{"operation":{"sync":{"syncOptions":["CreateNamespace=true"]}}}' >/dev/null
echo "applied ${app} (no auto-sync) and triggered one sync; watch: kubectl --context ${ctx} -n argocd get app ${app}"
