# ADR-030: Align the Constitution With Approved Session and Progress Rules

**Status:** Accepted by Karim (2026-12-20)
**Date:** 2026-12-20
**Decider:** Karim (product owner)

## Context

The constitution outranks every other document, but two of its frozen business rules no longer matched later decisions:

- It kept a 30-minute idle timeout. Karim changed this to 5 minutes on 2026-12-19 (OQ-016).
- It said each queue entry creates a progress record. Only completed turns do (OQ-028; F-007 FR-001).

## Decision

1. A session that is empty for 5 minutes ends automatically. The 4-hour maximum is unchanged.
2. Each completed turn creates a new progress record. Skipped and opted-out turns create none. Multiple passes remain allowed and full history is kept.

The constitution becomes version 1.3.0. The OQ-021 wording in the decision register changes to match.

## Consequences

- No code, schema, or contract change is needed; they already follow both rules.

## Alternatives Considered

| Alternative | Why rejected |
|---|---|
| Leave the constitution unchanged | An agent following document precedence would restore the old timeout or record skipped turns. |
