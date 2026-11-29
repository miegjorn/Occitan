# Applications that are NOT deployed by the root

The root (`deploy/app-of-apps.yaml`) watches `deploy/apps/` only (non-recursive). The manifests here are kept ready
but deliberately **not** synced: they are agent-tier workloads that have never been exercised on the local cluster,
and the host has little free RAM. Deploy them on purpose, one at a time, after Guilhem is verified:

```bash
kubectl apply -f deploy/apps-manual/dispatcher.yaml        # then watch: kubectl -n argocd get app dispatcher
kubectl apply -f deploy/apps-manual/component-agents.yaml
```

Once they have been verified, move them back to `deploy/apps/` so the root owns them (tracking: Occitan#49).
