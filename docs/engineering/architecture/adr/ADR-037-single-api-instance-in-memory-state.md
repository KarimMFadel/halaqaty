# ADR-037: One API Instance Holds Realtime Tickets and Rate Limits in Memory

**Status:** Accepted (records what is built; 2026-12-22)
**Date:** 2026-12-22
**Decider:** Karim (product owner), through the plan-vs-code audit (E-07)

## Context

Realtime connection tickets (`backend/internal/realtime/ticket_service.go`), the realtime hub's per-user connection and message counters (`realtime/hub.go`) and the HTTP rate-limit counters (`middleware/rate_limit_middleware.go`) are kept in the memory of the API process. This works with one API instance, which is how the pilot runs. No ADR said so.

## Decision

1. The first version runs exactly one API instance.
2. Tickets and rate-limit counters stay in process memory. A restart drops them: clients ask for a new ticket and reconnect, and limits start again from zero.
3. Before a second API instance runs, tickets and counters move to shared storage, decided in a new ADR. Starting a second instance without that change is not allowed.

## Consequences

- No extra service is needed for the pilot.
- Scaling out needs work first; the deployment runbook must keep one replica.
