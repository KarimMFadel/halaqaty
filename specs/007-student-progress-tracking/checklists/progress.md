# Progress Requirements Quality Checklist: F-007

**Purpose**: Pre-plan requirements review for Product Manager and Tech Lead
**Created**: 2026-12-19
**Feature**: [spec.md](../spec.md)

## Scope and clarity

- [X] CHK001 Are attendance numerator, denominator, corrections, and empty denominator specified? [Clarity, Spec FR-007]
- [X] CHK002 Are private excuse submission, decisions, precedence, and notifications attributed to their owning features? [Completeness, Spec Assumptions]
- [X] CHK003 Are attention count transitions, threshold, explanation, and corrections specified? [Clarity, Spec FR-009]
- [X] CHK004 Are overlapping streams and repeated passes preserved without inflating unique coverage? [Consistency, Spec US1 scenario 6, Edge Cases]
- [X] CHK005 Are student period practice-rate numerator, denominator, empty state, and recited-Ayah volume rules explicit? Teacher 30-day circle formula is specified. [Gap, Spec FR-007]

## Authorization and boundaries

- [X] CHK006 Is former teacher and supervisor access bounded by own circle and departure time, read-only, with later updates, other circles, and excuse reasons excluded? [Clarity, Spec FR-008]
- [X] CHK007 Are active teacher cross-circle permissions and other-circle attendance and excuse exclusions for simultaneous active and former circles distinguished? [Consistency, Spec US4 scenario 5, FR-008]
- [X] CHK008 Are the authoritative evidence and boundary rules for verifiable teaching periods specified, given fail-closed handling of missing or uncertain history? [Gap, Spec Assumptions]
- [x] CHK009 Are former-teacher permissions reconciled with updated AC-014/AC-016, the ADR and contracts for full versus historical access? [Conflict, Spec Assumptions]

## Dependencies and acceptance

- [X] CHK010 Are F-003 persistence, F-006 effective classifications and excuse ownership, and F-008 notification ownership identified? [Dependency, Spec Assumptions]
- [X] CHK011 Are approved status categories, applicable update ordering and weak-grade frequency calculation defined or traceable to frozen decisions? [Gap, Spec FR-004, FR-005, FR-010]
- [X] CHK012 Are separate pass, coverage, authorization and attention threshold outcomes objectively expressed? [Measurability, Spec SC-001, SC-002, SC-004, SC-005]



- [X] CHK013 Are correction ordering, ties and precedence for applicable status updates defined? [Gap, Spec FR-005]
- [x] CHK014 Are OpenAPI statistics and attendance denominator definitions reconciled with the clarified spec? [Conflict, docs/contracts/openapi.yaml:4642-4678,4692-4695; Spec FR-007]
- [x] CHK015 Are F-006 code and contracts reconciled with supervisor attendance correction and excuse decisions, and are F-008 private notification integration requirements reconciled? [Dependency, Spec Assumptions]
- [x] CHK016 Is assessment visibility defined, and are the ADR, F-007-SPEC status rules and OpenAPI status descriptions reconciled with teacher-controlled memorization? [Gap, Conflict, Spec FR-004, FR-005, Assumptions]

CHK009 and CHK014–CHK016 closed on 2026-12-20:

- CHK009: AC-014, AC-016, ADR-029, and `openapi.yaml` give former staff the same circle-only access, up to the day they left.
- CHK014: the `Rate` schema in `openapi.yaml` states the numerator and denominator of FR-007.
- CHK015: `openapi.yaml` lets current teachers and supervisors correct attendance and decide excuses, never their own. Excuse notifications carry no reason.
- CHK016: only a current teacher's assessment sets memorized or needs revision, in FEATURES.md, ADR-029, and `openapi.yaml`.

Unchecked items identify requirements or governing-contract reconciliation for planning; they do not establish implementation failure or authorize a new product decision.
