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
| 0 | nervi (NATS JetStream + MCP) | nervi `helm/nervi` | `occitan-system` |
| 1 | minio, fondament | Caissa charts | `occitan-system` |
| 2 | occitan (postgres, openbao, gardian, farga, synapse, element, charradissa, ...) | Caissa `charts/occitan` | `occitan-system` |
| 3 | corrier (read/write gateways) | Corrièr `deploy/charts/corrier` | `agents` |
| 4 | guilhem | Caissa chart | `agents` |

`dispatcher` and `component-agents` are intentionally NOT deployed by the root: see `deploy/apps-manual/README.md`.

`bootstrap/argocd-health.sh` registers two ArgoCD health checks in `argocd-cm` (also run by `argocd-bootstrap.sh`; keys `argoproj.io_Application` and `Service`): child `Application`s report their own health (so waves wait), and core `Service`s (ONLY Services) are treated as Healthy even when `type: LoadBalancer` has no external IP, which is always the case on kind; without it `occitan` stays Progressing on the `synapse`/`element` Services and blocks waves 3 and 4 (Occitan#54).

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

Never committed. `./bootstrap/create-secrets.sh` creates, without ever putting a value on a command line or
printing it: `ghcr-creds` in `occitan-system` and `agents` (from `GHCR_PAT`: a dedicated token with ONLY `read:packages`,
not `gh auth token`), `anthropic` if
`ANTHROPIC_API_KEY` and/or `ANTHROPIC_OAUTH_TOKEN` is set (an OAuth token from `claude setup-token` goes in
key `oauth-token`, which Guilhem's `CLAUDE_CODE_OAUTH_TOKEN` reads; it is not a console API key and fails if sent as
`x-api-key`), and `corrier-as-tokens` (random, in BOTH namespaces with the same values). OpenBao init and
seeding stay in Caissa (`scripts/init-openbao.sh`, `scripts/seed-secret.sh`, see `Caissa/docs/install.md` step 4).
Other secrets needed for the Matrix test (`synapse-registration-secret`, `charradissa`) are in
`docs/local-matrix-test.md`.

## nervi notes

- Release name must be `nervi` (the chart hard-codes the NATS service `nervi-nats`). Namespace is `occitan-system`
  because consumers hard-code it; ignore the `nervi` namespace in nervi's README/values header.
- The chart now ships the `nervi` Service alias and JetStream-valid stream defaults (nervi#37, #38), so no overrides are set here.
- The stream Job is a PostSync hook and can wait ~5 minutes for the Service on a fresh cluster; a slow wave 0 is expected.
- Pull secret `ghcr-creds` must exist; the optional issue-sync needs Secret `nervi-github-readonly` (key `token`).
- Storage: `helm/nervi` now defaults to a 10Gi PVC (nervi#44), same as the old `deploy/` chart. A StatefulSet's claim size is
  immutable: a PVC created at 1Gi must be recreated (delete the StatefulSet and its PVC, then sync) to grow.
- The NATS subchart (2.14.2) comes from https://nats-io.github.io/k8s/helm/charts/ (allowed in the AppProject).

## Host prerequisite: inotify limit (Linux / WSL2)

kind nodes run as root and share uid 0's inotify pool with the host. With the common default
`fs.inotify.max_user_instances=128` the kubelet cannot create the fsnotify watcher a pod-log follow needs: every
`follow=true` request returns HTTP 200 with `failed to create fsnotify watcher: too many open files` and closes at once.
Anything that follows logs then reconnects in a tight loop (nervi's `sre-watcher` made about 10 `pods/log` requests per
second, Occitan#58/#59), and the kubelet itself may hit the same limit. kind documents 512. `kind-up.sh` warns when the
value is below 512 (it does not change it; that needs root):

```bash
sudo sysctl fs.inotify.max_user_instances=512                                       # now
echo 'fs.inotify.max_user_instances=512' | sudo tee /etc/sysctl.d/99-kind-inotify.conf   # persistent (needs systemd on WSL2)
```

## etcd on tmpfs (WSL2)

`kind-up.sh` mounts a tmpfs directory at `/var/lib/etcd` on the control-plane node because the WSL2 disk can
stall etcd's fdatasync (leader-election timeouts, restarting controllers). **Trade-off, read before you rebuild:**
etcd holds every Kubernetes object. When WSL restarts or `/dev/shm` is cleared, the cluster state is gone and the cluster
must be recreated (`kind delete cluster --name occitan`, then both bootstrap scripts). That restores only what is in git
(the Applications and charts). It does **not** restore:

- hand-made Secrets: `ghcr-creds`, `anthropic`, `corrier-as-tokens`, `synapse-registration-secret`, `charradissa`, and the
  `openbao` Secret (root token + unseal key), plus `farga-write-token` (minter-written);
- OpenBao's contents and every other PVC (Postgres, Synapse media, Farga data, NATS): the PV/PVC objects live in etcd, so
  after a rebuild new volumes are provisioned and the old data directories on the node are orphaned. Treat a rebuild as
  starting from scratch.

Keep your own copies of what you cannot regenerate: `~/.occitan-local/` (OpenBao unseal key and root token, test-user
passwords) and the credentials you export for `create-secrets.sh`. After a rebuild, OpenBao must be re-initialised and
re-seeded (`Caissa/scripts/init-openbao.sh`, `seed-secret.sh`) and every secret re-created.
Set `ETCD_TMPFS=0` to keep etcd on the node's disk instead (more durable across WSL restarts, but prone to the stalls).

## ghcr pull secret (local cluster only)

The `ghcr.io/miegjorn/*` images are private. Create a **dedicated** token with only `read:packages` (do not use
`gh auth token`: it is a broad token and the pull secret stores it in the cluster), then:
`GHCR_PAT=<that token> ./bootstrap/create-secrets.sh` (nothing is printed, written to a file, or put on a command line).
