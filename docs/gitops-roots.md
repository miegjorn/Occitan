# ArgoCD roots: overlap and recommendation

Status: proposal (docs only). No manifest is changed by this document.

## The two roots

| | Occitan `deploy/app-of-apps.yaml` | Caissa `deploy/argocd/root-app.yaml` |
|---|---|---|
| Application | `occitan-stack` | `occitan-root` |
| AppProject | `default` | `occitan` |
| Repo URL | `https://github.com/miegjorn/Occitan` (https, anonymous) | `ssh://git@ssh.github.com:443/miegjorn/Caissa.git` (needs a repo credential) |
| Path | `deploy/apps` | `deploy/argocd/apps` |
| Children | amassada, charradissa, cor, farga, gardian, synapse, postgresql, `agents/guilhem` | fondament, occitan (umbrella chart), nervi, dispatcher, component-agents, guilhem, minio |
| Images | Mock echo-agent from `deploy/manifests/` ("reference only") | Real images from `deploy/charts/*` via `imageTag` bumped by service CI |
| Finalizer | none | `resources-finalizer.argocd.argoproj.io` |

## Overlap and conflicts

- Both define the same logical stack. If both roots are applied, `guilhem` exists twice (`deploy/apps/agents/guilhem.yaml` and `argocd/apps/guilhem.yaml`) and the same Application name collides in the `argocd` namespace; whichever root syncs last wins and the other reports drift/`SharedResourceWarning`.
- Occitan's root still deploys **`amassada`**, retired 2026-07-04 (`amassada-server` is gone, `amassada-core` is a library). It also runs a mock image on port 7700 that nothing should route to.
- Occitan's root uses project `default`, which allows any repo and destination. This bypasses the least-privilege boundary of the `occitan` AppProject.
- Occitan's manifests are labelled "reference only" in this repo's `CLAUDE.md`; Caissa's Helm charts are declared canonical. Two sources of truth contradict that.
- The two Caissa/Occitan repo URL schemes differ (ssh vs https), so one cluster needs an ssh deploy key for Caissa even if Occitan's root is dropped.

## Recommendation

**Caissa's `occitan-root` should own the root.** It is the only one that deploys real images, matches the CI flow (service CI commits `imageTag` into Caissa's `values.yaml`), uses a scoped AppProject, and has no retired components.

Proposed steps (each is a separate PR, not part of this one):

1. Mark `Occitan/deploy/app-of-apps.yaml` and `deploy/apps/` as the **public demo/mock path** in their headers, or remove them from clusters that run Caissa's root. Never apply both to the same cluster.
2. Delete `deploy/apps/amassada.yaml` (retired) and `deploy/manifests/amassada` from Occitan.
3. If a public, no-credentials install is still wanted, keep it as a clearly separate `examples/` path with a distinct Application name prefix (`demo-`) so names cannot collide.
4. Fix the AppProject gaps below in Caissa.

## AppProject gaps in Caissa (`deploy/argocd/project.yaml`)

- `sourceRepos` does **not** include `https://github.com/miegjorn/nervi`, yet `apps/nervi.yaml` uses it as `repoURL`. Argo CD will reject that Application (`application repo ... is not permitted in project 'occitan'`).
  Fix: add `https://github.com/miegjorn/nervi` (or switch `nervi.yaml` to the ssh URL, plus a credential).
- `destinations` allow `occitan-system`, `agents`, `argocd`; nervi's app targets `occitan-system`, which is covered. However nervi's README says namespace and release must both be `nervi` and documents `helm/nervi`, while the Caissa app points at the separate `deploy/` chart (which sets no namespace). Confirm which chart is canonical and whether a `nervi` destination is needed.
- `sourceRepos` also lists `git@github.com:miegjorn/Fondament.git`, a form that matches neither the ssh URL style used by the other apps nor the https one; check `apps/fondament.yaml` resolves under it.
- `clusterResourceWhitelist` has Namespace and ClusterRole(Binding) only; charts that ship CRDs (nervi/NATS, Synapse) will be refused.

## SSRF (#40) follow-ups

Draft status of the fix, for the closing comment on [#40](https://github.com/miegjorn/Occitan/issues/40):

- Amassada#30 (`endpoint_guard`): literal-host deny rules, enforced at session start, canvas hot-switch and `dispatch_to_endpoint` (redirects off).
- Caissa#65 (`sandbox/validate-endpoint.py`): https-only, allowlist, DNS-resolution check, `--max-redirs 0`; 76 offline test cases.
- Caveats: DNS rebinding is not caught by Amassada (needs an egress NetworkPolicy); Caissa's check has a re-resolve window; the Caissa chart does not yet set `AMASSADA_ENDPOINT_ALLOWLIST`, which stdlib canvases (org-session, dream-session targeting `guilhem.agents.svc.cluster.local:8080`) require; Caissa#65 CI does not yet run the test script; ADR-O-002 still says remediation is open.
