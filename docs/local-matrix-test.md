# Local Matrix test (kind cluster + Windows client)

Goal: use Element on Windows against the Synapse running in the local `kind-occitan` cluster (WSL2).

> **Status (2026-11-28, kind-occitan):** verified from WSL: Synapse answers on `localhost:8008`, Element Web on
> `localhost:8081`, and `@tester` can log in (password login API). Charradissa runs and registers with Synapse.
> Not yet verified: the Windows Element client itself, agent replies in rooms.

## 1. Prerequisites (once)

```bash
export GHCR_PAT=<PAT with read:packages>
./bootstrap/create-secrets.sh        # ghcr-creds in nervi/occitan-system/agents
```
Synapse also needs three local secrets (random values, never committed): `synapse-registration-secret`
(`registration-shared-secret`), `charradissa` (`as-token`) and `corrier-as-tokens` (`as_token`, `hs_token`), all in
`occitan-system` (and `corrier-as-tokens` ALSO in `agents`, with the SAME values: Synapse's init container reads it from
`occitan-system`, the Corrièr gateways from `agents`; `bootstrap/create-secrets.sh` creates both); Charradissa also needs `anthropic` (`api-key`) from your own key. See `Caissa/docs/install.md`, step 4. Wait for `occitan` to be Healthy:
`kubectl -n argocd get applications`.

## 2. Users and port-forward (WSL)

```bash
./bootstrap/local-matrix.sh users     # creates @tester / @admin; passwords only in ~/.occitan-local/matrix-users.env (0600)
./bootstrap/local-matrix.sh forward   # Synapse localhost:8008, Element Web localhost:8081 (keep open)
```
The homeserver name is `occitane.guilhem` (Caissa `synapse.serverName`), so users are
`@tester:occitane.guilhem`. Registration is also open (`enableRegistration: true`, local dev only).

## 3. Windows side

```powershell
winget install Element.Element
```
Open Element Desktop → **Sign in** → **Edit** homeserver → `http://localhost:8008` → Continue →
sign in as `tester` with the printed password. Or just browse to `http://localhost:8081`
(Element Web from the cluster; its default homeserver is `http://occitane.guilhem:8008`, so choose
*Edit* and enter `http://localhost:8008`, since `disable_custom_urls` is false).

If Windows cannot reach `localhost:8008`: WSL2 forwards localhost by default; if it was disabled,
set `localhostForwarding=true` under `[wsl2]` in `%UserProfile%\.wslconfig` and run `wsl --shutdown`.
Fallback: forward on all interfaces (`kubectl port-forward --address 0.0.0.0 svc/synapse 8008:8008`)
and use the WSL IP (`hostname -I`) as the homeserver.

## 4. Talking to an agent (Corrièr path)

Agents never hold a Matrix credential: Matrix -> Corrièr read gateway -> Nervi -> `caissa listen` (Guilhem) and back
through the write gateway. Per room, as `@tester`:

1. Create a private room.
2. Invite the component's virtual user, e.g. `@_corrier_guilhem:occitane.guilhem` (NOT `@guilhem`).
   The read gateway auto-provisions it when the inviter is listed in `readGateway.allowedInviters` (set to
   `@tester:occitane.guilhem` in `deploy/apps/corrier.yaml`; Corrier#14). The log shows
   `audit: provisioned guilhem into <room> (invited by @tester:occitane.guilhem)`.
   Without that setting, call `POST /provision` once by hand:
   `kubectl -n agents port-forward svc/corrier-read-gateway 8081:8080` then
   `curl -X POST localhost:8081/provision -H 'content-type: application/json' -d '{"room_id":"!room:occitane.guilhem","components":["guilhem"]}'`
   (provision ONE component per room: each call replaces the room's routes).
3. Write in the room; Guilhem receives the turn.

Verified 2026-11-28: steps 1-4 deliver the message to Guilhem (a chat turn starts). The reply requires a valid
Anthropic key in secret `anthropic`; the key used on this cluster was rejected by api.anthropic.com (HTTP 401), so no
reply was produced yet. Charradissa's 8 DM rooms (one per agent) exist but are not part of this path.
