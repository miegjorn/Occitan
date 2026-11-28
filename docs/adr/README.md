# Architecture Decision Records

ADRs track significant architectural decisions for the Occitan stack.

Format: `YYYYMMDD-title.md` with frontmatter: `status: proposed|accepted|superseded`, `date`, `deciders`.

## Index

### Nèrvi (async subscription fabric)

- [ADR-N-001: Triager Rule Schema](20260629-adr-n-001-triager-rule-schema.md) — qualifier vocabulary extensibility; ordered match→qualifier rules as a Fondament-registered artifact, vocabulary downstream of Farga node types.
- [ADR-N-002: Subscriber Weight Factorization and Reversal Recognition](20260629-adr-n-002-subscriber-weight-reversal-recognition.md) — two-stage reversal detector (threshold gate + selective LLM judge), biased toward recall.
- [ADR-N-003: Endorsement Protocol](20260629-adr-n-003-endorsement-protocol.md) — endorsement as first-class Nèrvi signals; class-tiered optimistic/pessimistic activation, blocking-free detection.
- [ADR-N-004: Scope Authority Layers](20260629-adr-n-004-scope-authority-layers.md) — Fondament / topic manifest / moderator compose by containment; deny-overrides, grant requires unanimity; fail-closed verification.
- [ADR-N-005: Aporia Contribution Signal](20260701-adr-n-005-aporia-contribution-signal.md) — `nervi.contribution.aporia` signal kind carrying one agent's own resolved aporia output; gated on that call actually running `+aporia`; consumed by re-applying aporia decomposition across received contributions, never pre-summarized.

### Cross-component and Charradissa (ADRs live in Fondament)

These ADRs are authored and stored in **Fondament** (`docs/adrs/`, merged in [Fondament#41](https://github.com/miegjorn/Fondament/pull/41)). They are indexed here, not copied; Fondament is the source of truth.

- [ADR-O-002: Multi-Provider Endpoint-Field Canvas Participant Pattern](https://github.com/miegjorn/Fondament/blob/main/docs/adrs/ADR-O-002.md) — closes [#39](https://github.com/miegjorn/Occitan/issues/39). `participant.endpoint` / `ModelSpec.endpoint` routes non-Anthropic providers (Grok/xAI) around Amassada `dispatch()` via `POST {endpoint}/turn`; the Grok shim is intentionally non-agentic. Its SSRF section is the policy for [#40](https://github.com/miegjorn/Occitan/issues/40).
- [ADR-C-001: Independent-Agent Matrix Registration Model](https://github.com/miegjorn/Fondament/blob/main/docs/adrs/ADR-C-001.md) — closes [#42](https://github.com/miegjorn/Occitan/issues/42). The 9 independently-run agents own their Matrix sessions; Charradissa's appservice scope is workspace provisioning only and it never relays their rooms. Implementation design: [per-agent Matrix independence](../superpowers/specs/2026-07-01-per-agent-matrix-independence-design.md).

Note: ADR-O-002 was merged while SSRF remediation was still open and says so. It has since landed (Amassada#30, Caissa#65, both merged 2026-11-28); the ADR text should be refreshed to say "enforced, literal-host only" (see [SSRF follow-ups](../gitops-roots.md#ssrf-40-follow-ups)).

Other decisions to date are in commit history and component docs.

## Known-stale component docs

`docs/components/*.md` are harvested by Cartulari from each component's README and carry a "do not edit manually" header, so hand edits are overwritten on the next run. Fix these in the source READMEs:

| Doc | Stale statement | Reality |
|---|---|---|
| `components/amassada.md` | Describes `amassada-server` (REST/WebSocket, port 7700) as the deployed service | Server retired 2026-07-04; `amassada-core` survives as a library and an agent skill. Its README retirement note is not yet harvested. |
| `components/charradissa.md` | Routes room messages to component agents; lines ~365/472 dispatch via `amassada:7700/sessions/{id}/message` | Per ADR-C-001 it does not relay for the 9 independent agents; project-routed Amassada dispatch has no replacement yet (Caissa `values.yaml`). |
| `components/amassada.md` | No mention of endpoint validation | `endpoint_guard` (Amassada#30) rejects private/cluster hosts; `AMASSADA_ENDPOINT_ALLOWLIST` env needed for stdlib canvases. |
| `docs/README.md` index | Lists 7 of the 10 repos | Nervi, Corrier, and Farga-adjacent docs absent; Caissa's chart now ships nervi, dispatcher, guilhem, minio. |
