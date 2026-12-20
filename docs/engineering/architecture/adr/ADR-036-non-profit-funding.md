# ADR-036: Non-Profit Project, No Paid Tiers

**Status:** Accepted by Karim (2026-12-20)
**Date:** 2026-12-20
**Decider:** Karim (product owner)
**Amends:** [ADR-005](ADR-005-feature-flags.md) (per-tier logic), decisions PRD-1, PRD-2, and PRD-5

## Context

The product documents planned a free tier, a paid Premium/Pro tier, annual institution contracts, and a revenue target. Karim decided that Halaqaty is charitable work with no profit and no investor.

## Decision

1. Halaqaty makes no profit and takes no investor. There are no paid tiers, subscriptions, or advertisements.
2. The first version is free, on the simplest infrastructure that serves it.
3. If it grows, donations may cover running costs only.
4. The starting limits stay at 10 circles per user and 30 students per circle. They protect running costs and are not a reason to sell an upgrade.
5. No feature is reserved for people who pay. The per-tier logic in ADR-005 is withdrawn; flags switch a capability on or off.

## Not decided

- Whether the first version is open to everyone or to a limited number of users.
- How donations are collected, and by which organization.
- Whether a large organization that needs much more capacity makes a symbolic contribution towards its cost. This is an early idea.
- How video or recording is introduced. Each needs its own decision on cost and privacy.

## Consequences

- No billing or tier code is needed. None exists today.
- Running cost becomes a design limit: prefer the cheaper option that meets the requirement.
- Ask Tanzil before taking donations or contributions, because its site describes its resources as non-commercial. Details: [source review, section 11](../../audits/QURAN-HADITH-SOURCES-REVIEW-2026-12-20.md).
