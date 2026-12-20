# ADR-032: Defer the Feature Flag Mechanism

**Status:** Accepted by Karim (2026-12-20)
**Date:** 2026-12-20
**Decider:** Karim (product owner)
**Amends:** [ADR-005](ADR-005-feature-flags.md)

## Context

ADR-005 and the constitution describe environment flags and a `GET /config/features` endpoint. Neither was built, because no shipped feature needs a flag. The documents read as if they exist.

## Decision

1. The flag variables, the endpoint, and the Flutter `featuresProvider` are deferred until the first feature that needs them, such as video or recording. That feature builds them following ADR-005.
2. Until then, gated capabilities are absent from the product. An absent flag means the capability is off.
3. The recording prohibition and its privacy-framework gate are unchanged.

The constitution becomes version 1.4.0.

## Consequences

- No code is added now. `openapi.yaml` keeps the endpoint design and marks it as not implemented.
- The first gated feature includes the flag mechanism in its Spec-Kit scope.

## Alternatives Considered

| Alternative | Why rejected |
|---|---|
| Build the endpoint now | It would return only `false` values that nothing reads. |
| Remove the design | The first gated feature would have to decide it again. |
