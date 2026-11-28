#!/usr/bin/env bash
# Occitan Stack — ArgoCD bootstrapper
#
# Installs ArgoCD into the cluster, then applies the app-of-apps manifest
# that hands GitOps control to this repository.
#
# Environment variables (export before running):
#   ARGOCD_NAMESPACE   Namespace to install ArgoCD in      (default: argocd)
#   ARGOCD_VERSION     ArgoCD install manifest version      (default: v2.10.0)
#   ARGOCD_REPO_URL    Git URL for the app-of-apps source   (default: https://github.com/miegjorn/Occitan)
#   ARGOCD_REVISION    Git revision the root app tracks     (default: HEAD)
#
# Usage:
#   ./bootstrap/argocd-bootstrap.sh
#
set -euo pipefail

ARGOCD_NAMESPACE="${ARGOCD_NAMESPACE:-argocd}"
ARGOCD_VERSION="${ARGOCD_VERSION:-v2.10.0}"
ARGOCD_REPO_URL="${ARGOCD_REPO_URL:-https://github.com/miegjorn/Occitan}"
ARGOCD_REVISION="${ARGOCD_REVISION:-HEAD}"

# ── ArgoCD install ───────────────────────────────────────────────────────────

echo "▶ Installing ArgoCD ${ARGOCD_VERSION} → namespace '${ARGOCD_NAMESPACE}'..."
kubectl create namespace "${ARGOCD_NAMESPACE}" --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -n "${ARGOCD_NAMESPACE}" \
  -f "https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION}/manifests/install.yaml"

echo "▶ Waiting for ArgoCD server (up to 3 min)..."
kubectl rollout status deployment/argocd-server \
  -n "${ARGOCD_NAMESPACE}" --timeout=180s

# ── Application health (needed for sync waves) ──────────────────────────────
# Since Argo CD 1.8 the app-of-apps parent does not wait for child Applications
# to be Healthy unless this health check is registered; without it the
# sync-wave ordering in deploy/apps/ only orders creation, not readiness.

echo "▶ Registering Application health check (sync-wave ordering)..."
kubectl patch configmap argocd-cm -n "${ARGOCD_NAMESPACE}" --type merge -p '{"data":{"resource.customizations.health.argoproj.io_Application":"hs = {}\nhs.status = \"Progressing\"\nhs.message = \"\"\nif obj.status ~= nil then\n  if obj.status.health ~= nil then\n    hs.status = obj.status.health.status\n    if obj.status.health.message ~= nil then\n      hs.message = obj.status.health.message\n    end\n  end\nend\nreturn hs\n"}}'

# ── Project + root app ───────────────────────────────────────────────────────
# The root app lives in the 'occitan' project, so the project is applied first.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "▶ Applying AppProject 'occitan'..."
kubectl apply -f "${REPO_ROOT}/deploy/project.yaml"

echo "▶ Applying root app → ${ARGOCD_REPO_URL}@${ARGOCD_REVISION} / deploy/apps..."
sed -e "s#repoURL: https://github.com/miegjorn/Occitan#repoURL: ${ARGOCD_REPO_URL}#" \
    -e "s#targetRevision: HEAD#targetRevision: ${ARGOCD_REVISION}#" \
    "${REPO_ROOT}/deploy/app-of-apps.yaml" | kubectl apply -f -

# ── Credentials hint ─────────────────────────────────────────────────────────

ARGOCD_PASSWORD=$(
  kubectl get secret argocd-initial-admin-secret \
    -n "${ARGOCD_NAMESPACE}" \
    -o jsonpath="{.data.password}" | base64 -d
)

echo ""
echo "✓ ArgoCD is running. App-of-apps applied."
echo ""
echo "  Admin password : ${ARGOCD_PASSWORD}"
echo "  UI (port-fwd)  : kubectl port-forward svc/argocd-server -n ${ARGOCD_NAMESPACE} 8080:443"
echo "  CLI login      : argocd login localhost:8080 --username admin --password '${ARGOCD_PASSWORD}' --insecure"
echo ""
echo "  Next: create bootstrap secrets (anthropic, ghcr-creds, ...) and run"
echo "  Caissa/scripts/init-openbao.sh — see bootstrap/README.md and Caissa/docs/install.md."
echo "  The homeserver name and images come from Caissa's chart values, not from this script."
