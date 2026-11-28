# Bootstrap

Two scripts that take a machine from zero to a running ArgoCD-managed Occitan cluster.

## Order of operations

```
kind-up.sh          # 1. KinD cluster + local registry
argocd-bootstrap.sh # 2. ArgoCD + app-of-apps → GitOps takes over
```

## Prerequisites

| Tool | Version | Install |
|---|---|---|
| Docker | 20.10+ | https://docs.docker.com/get-docker/ |
| KinD | 0.20+ | https://kind.sigs.k8s.io |
| kubectl | 1.28+ | https://kubernetes.io/docs/tasks/tools/ |
| Helm | 3.12+ | https://helm.sh |
| ArgoCD CLI | 2.9+ | https://argo-cd.readthedocs.io/en/stable/cli_installation/ |

## Environment variables

| Variable | Required | Default | Description |
|---|---|---|---|
| `CLUSTER_NAME` | no | `occitan` | KinD cluster name |
| `REGISTRY_NAME` | no | `occitan-registry` | Local registry container name |
| `REGISTRY_PORT` | no | `5001` | Host port for local registry |
| `KIND_VERSION` | no | `v1.29.2` | Kubernetes node image tag |
| `ARGOCD_NAMESPACE` | no | `argocd` | Namespace for ArgoCD installation |
| `ARGOCD_VERSION` | no | `v2.10.0` | ArgoCD install manifest version |
| `ARGOCD_REPO_URL` | no | `https://github.com/miegjorn/Occitan` | Git source for the root app |
| `ARGOCD_REVISION` | no | `HEAD` | Revision the root app tracks (use a branch to test a PR) |
| `GHCR_PAT` | for `create-secrets.sh` | — | PAT with `read:packages` for the private ghcr images |

`MATRIX_DOMAIN` is no longer used: the homeserver name lives in Caissa's chart values (`synapse.serverName`).

## What you get

`argocd-bootstrap.sh` installs ArgoCD, registers the Application health check (required for
sync waves between child apps), applies `deploy/project.yaml` (AppProject `occitan`) and
`deploy/app-of-apps.yaml` (`occitan-stack`). That root syncs `deploy/apps/` in wave order:

| Wave | App | Source | Namespace |
|---|---|---|---|
| 0 | nervi (NATS JetStream + MCP) | nervi `helm/nervi` | `nervi` |
| 1 | minio, fondament | Caissa charts | `occitan-system` |
| 2 | occitan (postgres, openbao, gardian, farga, synapse, element, charradissa, ...) | Caissa `charts/occitan` | `occitan-system` |
| 3 | dispatcher | Caissa chart | `agents` |
| 4 | component-agents, guilhem | Caissa charts | `agents` |

A wave only starts when the previous one is **Healthy**, so a wave-0 failure (for example a
missing `ghcr-creds`) holds everything back by design.

Ordering *inside* the `occitan` chart (postgres/openbao before gardian/farga before charradissa)
is not controlled from here; it needs `argocd.argoproj.io/sync-wave` annotations on the Caissa
chart's templates (not done; Caissa-side change). Pods retry until their dependencies exist.

## Repo access

All repos (Occitan, Caissa, nervi) are public, so every Application uses plain `https://`
with no credentials. Caissa's own `deploy/argocd/root-app.yaml` uses an ssh URL that needs a
deploy key; **do not apply it alongside this root**: same Application names would collide.
If a repo goes private: `argocd repo add https://github.com/miegjorn/<repo> --username <u> --password <token>`.

## Secrets

Never committed. `./bootstrap/create-secrets.sh` creates `ghcr-creds` in `nervi`, `occitan-system`
and `agents` (and `anthropic` if `ANTHROPIC_API_KEY` is set). OpenBao init and seeding stay in
Caissa (`scripts/init-openbao.sh`, `scripts/seed-secret.sh`, see `Caissa/docs/install.md` step 4).
