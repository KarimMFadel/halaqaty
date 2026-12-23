# Specification Quality Checklist: Next Assignment

**Purpose**: Check the specification before planning and before Karim's approval
**Created**: 2026-12-23
**Feature**: [spec.md](../spec.md)

## Content Quality

- [x] No implementation details (languages, frameworks, APIs)
- [x] Focused on user value and business needs
- [x] Written for non-technical stakeholders
- [x] All mandatory sections completed

## Requirement Completeness

- [ ] No open clarification remains. **Fails:** Q1 to Q8 wait for Karim
- [x] Requirements are testable and unambiguous, given the recommendations
- [x] Success criteria are measurable
- [x] Success criteria are technology-agnostic
- [x] All acceptance scenarios are defined
- [x] Edge cases are identified
- [x] Scope is clearly bounded
- [x] Dependencies and assumptions identified

## Feature Readiness

- [x] All functional requirements have clear acceptance criteria
- [x] User scenarios cover primary flows
- [x] Feature meets measurable outcomes defined in Success Criteria
- [x] No implementation details leak into specification

## Privacy, roles and failure (reviewer depth)

- [x] CHK001 Is every role named as allowed or refused, including former staff and staff of other circles? [Completeness, Spec §FR-012]
- [x] CHK002 Is the fate of an assignment defined for leaving, removal, role change, archiving, deactivation, and erasure? [Coverage, Spec §Edge Cases, §FR-014]
- [x] CHK003 Is "recited" defined, including turns of another type, another circle, and before the part was set? [Clarity, Spec §FR-006]
- [x] CHK004 Is "the rest" defined for a recitation at the start, the middle, the end, and in several turns? [Clarity, Spec §Scope, §Edge Cases]
- [x] CHK005 Do the rounds stay unchanged across all stories, as Karim settled? [Consistency, Spec §Clarifications, §FR-009]
- [x] CHK006 Is the behaviour stated when the assignment cannot be loaded or saved? [Exception Flow, Spec §US3, §US4]
- [x] CHK007 Is a round without grades covered both on the turn and for the notification? [Coverage, Spec §US3, §Q2]
- [x] CHK008 Is simultaneous editing by two members of staff specified? [Coverage, Spec §Edge Cases]
- [x] CHK009 Is it stated that an assignment never counts in progress? [Completeness, Spec §FR-013]
- [ ] CHK010 Are all behaviours approved by the product owner? [Assumption] **Fails:** Q1 to Q8
- [x] CHK011 Is it defined from when an assignment applies: during a turn, before the first turn, a second round, and a restarted session? [Clarity, Spec §FR-006, §Edge Cases]
- [x] CHK012 Is "changed part" defined, including the same range set again? [Clarity, Spec §FR-003]
- [x] CHK013 Are conflicts with approved F-020 and journey text listed with what each needs? [Conflict, Spec §Q3, §Q7]

## Notes

- The two failing items close when Karim answers. `/speckit.implement` must not start before that.
- Clarify coverage: scope, roles, data, lifecycle, privacy, failure, and terms are clear. Date, notification, step placement, "Repeat", round names, next session or next turn, confirming the range without grades, and what is ready after "Not now" are outstanding.
