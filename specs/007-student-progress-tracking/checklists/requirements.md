# Specification Quality Checklist: F-007 Enhanced Student Progress Tracking

**Purpose**: Validate specification completeness and quality before planning

**Created**: 2026-09-26

**Feature**: [spec.md](../spec.md)

## Content Quality

- [X] No implementation details in requirements
- [X] Focused on user value and business needs
- [X] Written for non-technical stakeholders
- [X] All mandatory sections completed

## Requirement Completeness

- [ ] No clarification markers remain
- [ ] Requirements are fully unambiguous
- [X] Success criteria are measurable and technology-agnostic
- [X] Acceptance scenarios and edge cases are defined
- [X] Scope is bounded; dependencies and assumptions identified

## Feature Readiness

- [ ] Attendance-rate and seven-session flag semantics are approved with F-006
- [ ] Plan reconciles the older F-007 design with current F-003 persistence
- [ ] Feature is ready for implementation

## Notes

- `FEATURES.md` defines attended as `present`, while the older F-007 design includes `late` in an attendance view. F-006 must settle the classification and denominator before metrics are planned.
- The older design's proposed `surah_id`, `updated_at`, unique queue-entry progress record, nullable five-grade scale, and completion write already exist in migration `000017` and F-003. Do not generate duplicate migrations.
- The OpenAPI file already advertises the seven F-007 progress read endpoints, but the current backend router has no matching routes. Reconcile contract behavior with the approved spec before treating those declarations as delivered.

## Superseding clarification note — 2026-12-19

The earlier denominator and attention-flag notes above are historical. The 2026-12-19 spec clarifications define the attendance denominator, excuse decision and notification responsibilities, and attention-count transitions; they also constrain automatic former-teacher access. See [progress.md](progress.md) for the current pre-plan review and remaining gaps. The old unchecked readiness items are preserved as historical checklist state and are not a current readiness determination. F-003 persistence and existing OpenAPI declarations still require reconciliation during planning; endpoint declarations alone are not delivery evidence.
