# Local Matrix test (kind cluster + Windows client)

Goal: use Element on Windows against the Synapse running in the local `kind-occitan` cluster (WSL2), and talk to Guilhem.

> **Status (2026-11-28, kind-occitan):** verified from WSL: Synapse answers on `localhost:8008`, Element Web on
> `localhost:8081`, `@tester` can log in through the API, and a message from `@tester` in a room with
> `@_corrier_guilhem` got the reply "pong" in 6 s. **Not verified:** the Windows Element client itself.

## 1. Prerequisites, in this order

The `occitan` app has `gardian.adminSecrets` enabled, so Gardian will not become healthy until OpenBao is initialised and
its admin secrets are seeded. Do not wait for `occitan` to be Healthy before step (c).

a. Cluster and GitOps: `bootstrap/kind-up.sh`, then `bootstrap/argocd-bootstrap.sh`.
b. Pull secret and credentials (a **dedicated** PAT with only `read:packages`, not `gh auth token`; nothing is printed):
   ```bash
   export GHCR_PAT=<dedicated read:packages PAT>
   export ANTHROPIC_OAUTH_TOKEN=<token from `claude setup-token`>   # or ANTHROPIC_API_KEY for a console key
   ./bootstrap/create-secrets.sh   # ghcr-creds + anthropic in occitan-system and agents; corrier-as-tokens in BOTH namespaces
   ```
   Then the Synapse/Charradissa secrets, random and never printed (in `occitan-system`):
   ```bash
   head -c 32 /dev/urandom | base64 | tr -d '/+=\n' | kubectl -n occitan-system create secret generic synapse-registration-secret --from-file=registration-shared-secret=/dev/stdin
   head -c 32 /dev/urandom | base64 | tr -d '/+=\n' | kubectl -n occitan-system create secret generic charradissa --from-file=as-token=/dev/stdin
   ```
c. Once the OpenBao pod is Running: `Caissa/scripts/init-openbao.sh` (use a version that does not print key prefixes, Caissa#93),
   then seed `occitan/gardian-root-token` and `occitan/gardian-api-key` (`Caissa/docs/runbooks/gardian-admin-secrets.md`; values via stdin,
   never `--field`). Guilhem additionally needs `occitan/matrix/guilhem-password`, `occitan/synapse-admin-token` (field `token`), and
   `occitan/gitlab`, `occitan/github-app-id`, `occitan/github-app-installation-id`, `occitan/github-app-private-key`
   (placeholders are acceptable for a local test; Occitan#41).
d. Now wait for the apps: `kubectl -n argocd get applications`.

## 2. Users and port-forward (WSL)

```bash
./bootstrap/local-matrix.sh users     # idempotent: creates @tester / @admin; passwords only in ~/.occitan-local/matrix-users.env (0600)
./bootstrap/local-matrix.sh forward   # Synapse 127.0.0.1:8008, Element Web 127.0.0.1:8081 (keep open; Ctrl-C stops both)
```
The homeserver name is `occitane.guilhem` (Caissa `synapse.serverName`), so users are `@tester:occitane.guilhem`.
Open registration is enabled in the chart (`enableRegistration: true`): local dev only, do not expose Synapse beyond 127.0.0.1.
Ports 8008 and 8081 are used by this script; use `SYNAPSE_PORT` / `ELEMENT_PORT` to change them.

## 3. Windows side

```powershell
winget install Element.Element
```
Open Element Desktop -> **Sign in** -> **Edit** homeserver -> `http://localhost:8008` -> Continue -> sign in as `tester`.
The password is in `~/.occitan-local/matrix-users.env` (it is never printed; read it in your own terminal).
Or browse to `http://localhost:8081` (Element Web from the cluster). It is preconfigured with `http://localhost:8008`
(`element.homeserverBaseUrl` in `deploy/apps/occitan.yaml`). Synapse's own `public_baseurl` is also set to
`http://localhost:8008` (`synapse.publicBaseurl`): Synapse advertises it as `base_url` in `/.well-known/matrix/client`
and in the login response, and Element switches to that URL after login, so a name Windows cannot resolve
(the chart default `http://occitane.guilhem:8008`) makes login hang. `server_name` stays `occitane.guilhem`.
After changing either value the Synapse and Element pods need one restart each (Caissa#140: no config checksum yet).

If Windows cannot reach `localhost:8008`: WSL2 forwards localhost by default; if it was disabled, set
`localhostForwarding=true` under `[wsl2]` in `%UserProfile%\.wslconfig` and run `wsl --shutdown`. Do **not** bind the
port-forward to `0.0.0.0` (that would expose an open-registration homeserver to your LAN). If localhost forwarding still
fails, WSL's mirrored networking mode (`networkingMode=mirrored`) may help; this is untested here.

## 4. Talking to an agent (Corrièr path)

Agents never hold a Matrix credential: Matrix -> Corrièr read gateway -> Nervi -> `caissa listen` (Guilhem) and back
through the write gateway. Per room, as `@tester`:

1. Create a private room.
2. Invite the component's virtual user, e.g. `@_corrier_guilhem:occitane.guilhem` (NOT `@guilhem`).
   The read gateway auto-provisions it when the inviter is listed in `readGateway.allowedInviters` (set to
   `@tester:occitane.guilhem` in `deploy/apps/corrier.yaml`; Corrier#14). The log shows
   `audit: provisioned guilhem into <room> (invited by @tester:occitane.guilhem)`.
   Without that setting, call `POST /provision` once by hand (port 18081 to avoid the Element Web forward on 8081):
   `kubectl -n agents port-forward --address 127.0.0.1 svc/corrier-read-gateway 18081:8080` then
   `curl -X POST localhost:18081/provision -H 'content-type: application/json' -d '{"room_id":"!room:occitane.guilhem","components":["guilhem"]}'`
   (provision ONE component per room: each call replaces the room's routes).
3. Write in the room; Guilhem replies.

Guilhem needs a working Anthropic credential in secret `anthropic`: an OAuth token (from `claude setup-token`) goes in key
`oauth-token` (read as `CLAUDE_CODE_OAUTH_TOKEN`), a console API key in `api-key`. An OAuth token sent as `x-api-key` is
rejected with 401, so a 401 from `api.anthropic.com` does not by itself mean the token is invalid. Guilhem's graph extraction
still logs a 401 (it sends the key as `x-api-key`); that is non-fatal. Charradissa's 8 DM rooms (one per agent) exist but
are not part of this path.
