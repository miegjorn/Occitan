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
| `ETCD_TMPFS` | no | `1` | Keep etcd on tmpfs (`/dev/shm/<cluster>-etcd`); `0` to use the node disk |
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
| 0 | nervi (NATS JetStream + MCP), nervi-alias | nervi `helm/nervi`; `deploy/extras/nervi` | `occitan-system` |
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

Never committed. `./bootstrap/create-secrets.sh` creates `ghcr-creds` in `occitan-system`
and `agents` (and `anthropic` if `ANTHROPIC_API_KEY` is set). OpenBao init and seeding stay in
Caissa (`scripts/init-openbao.sh`, `scripts/seed-secret.sh`, see `Caissa/docs/install.md` step 4).

## nervi notes

- Release name must be `nervi` (the chart hard-codes the NATS service `nervi-nats`). Namespace is `occitan-system`
  because consumers hard-code it; ignore the `nervi` namespace in nervi's README/values header.
- Values set here: `stream.discard: new`. The chart default (`old` + `discardNewPerSubject`) is rejected by JetStream
  and fails the stream Job; this is a nervi-side defect awaiting a decision.
- `deploy/extras/nervi` adds the `nervi` Service alias (consumers call `nervi:8080/mcp`, the chart serves `nervi-mcp`).
- The stream Job is a PostSync hook and can wait ~5 minutes for the Service on a fresh cluster; a slow wave 0 is expected.
- Pull secret `ghcr-creds` must exist; the optional issue-sync needs Secret `nervi-github-readonly` (key `token`).
- Storage: `helm/nervi` defaults to a 1Gi PVC while the old `deploy/` chart used 10Gi. StatefulSet claim size is
  immutable: match the live size before repointing a real cluster. Any size is fine on a fresh kind cluster.
- The NATS subchart (2.14.2) comes from https://nats-io.github.io/k8s/helm/charts/ (allowed in the AppProject).

## etcd on tmpfs (WSL2)

`kind-up.sh` mounts a tmpfs directory at `/var/lib/etcd` on the control-plane node because the WSL2 disk can
stall etcd's fdatasync (leader-election timeouts, restarting controllers). **Trade-off:** etcd state (all
Kubernetes objects) is lost when WSL restarts or `/dev/shm` is cleared, so recreate the cluster
(`kind delete cluster --name occitan`, then both bootstrap scripts; they are idempotent and GitOps restores the rest).
PVC data (OpenBao, Postgres, ...) stays on the node's disk.

## ghcr pull secret (local cluster only)

The `ghcr.io/miegjorn/*` images are private. With a token that has `read:packages`
(`gh auth refresh -h github.com -s read:packages`), `create-secrets.sh` can build `ghcr-creds` from `gh`:
`GHCR_PAT="$(gh auth token)" ./bootstrap/create-secrets.sh` (the token is never printed or written to a file).
