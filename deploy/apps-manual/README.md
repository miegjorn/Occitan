# Applications that are NOT deployed by the root

The root (`deploy/app-of-apps.yaml`) watches `deploy/apps/` only (non-recursive). The manifests here are kept ready
but deliberately **not** synced: they are the agent tier (the dispatcher and the eight component agents), never run on
the local cluster before, on a host with little free RAM. Tracking: Occitan#63 (staging), #49.

## Staged rollout (each cluster step is announced and preceded by a calm check)

1. **Dispatcher** (`deploy/apps-manual/apply.sh dispatcher`): SA/Role/RoleBinding + Deployment + Service in `agents`.
   It dispatches no Jobs until an agent asks. Verify: pod Ready on `/health`, nothing else restarted.
2. **Scoped OpenBao tokens** (Caissa's runbook, planned BEFORE any agent): see the risk below.
3. **One component agent** (`cor`, the manifest's current `agents:` list): chat through Corrièr (invite `@_corrier_cor:occitane.guilhem`),
   then trigger `kubectl -n agents create job --from=cronjob/cor-ingest ingest-now-cor` by hand as the Farga write-token proof
   (read `/auth/status` before and after).
4. **The other seven**, in two batches (edit the `agents:` list in git, re-run `apply.sh component-agents`).
5. **Only when all are proven**: move both manifests into `deploy/apps/` (they keep `automated`): the live Applications are
   adopted, not recreated. Farga's `enforce` mode is a separate step after that.

`apply.sh` applies a manifest with its `automated` block stripped and triggers ONE sync, because the manifests carry
`automated: {prune, selfHeal}` as their final form. Do not `kubectl apply` them directly.

## What the values here change versus the Caissa chart defaults (verified with `helm template`)
- `anthropic.credentialType: oauth` (both charts): the credential is a Claude OAuth token (`anthropic` key `oauth-token`),
  read as `CLAUDE_CODE_OAUTH_TOKEN`; the default `api-key` would present it as `x-api-key` (401). `ANTHROPIC_API_KEY` becomes optional.
- dispatcher `agentImage`: not overridden any more (the chart's pin job keeps it current since Caissa#154).
- component-agents `cronjobs.issueSync.suspend: true`: the GitHub/GitLab credentials are placeholders, so the daily issue-sync CronJobs are suspended locally (Caissa#153 knob); scan and ingest stay enabled.
- component-agents `agents: [{name: cor}]`: one agent for stage 1 (the chart renders Deployment + Service + ConfigMap + 3 CronJobs per entry).

## Known risks (recorded on purpose)
- **OpenBao root token.** With `openbaoTokenPerComponent: false` (chart default) every agent and every dispatched Job reads the
  ROOT token from Secret `openbao`. The scoped-token wave (`openbaoTokenPerComponent: true` + `openbaoJobsTokenSecret`) is meant to
  run before step 3; if it is skipped, the cluster runs agents with a root token. Acceptable only for a throwaway local cluster.
- **CronJobs.** Per agent: `issue-sync` daily 06:00 UTC (suspended here: placeholder GitHub/GitLab credentials), `scan` Sundays 02:00,
  `ingest` Sundays 03:00 (claude + Farga writes). Caissa#153 staggers the schedules by 5 minutes per agent index and removed the runtime `apt-get`.
- **Memory.** Each agent has a 768 MiB limit (Caissa#153); Guilhem peaked at 386 MiB in a turn (its own limit is 2 GiB). The 722 MB sandbox image
  is cached on one worker only, so the first agent landing on the other worker does a cold pull.
- **Placeholder credentials** (`occitan/gitlab`, `github-app-*`): GitHub/GitLab features fail, Matrix and Farga paths do not.
