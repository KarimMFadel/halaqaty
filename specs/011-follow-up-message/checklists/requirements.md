# Specification Quality Checklist: Session Summary and Follow-up Message

**Purpose**: Check the specification before planning and before Karim's approval
**Created**: 2026-12-25
**Feature**: [spec.md](../spec.md)

## Content Quality

- [x] No implementation details (languages, frameworks, APIs)
- [x] Focused on user value and business needs
- [x] Written for non-technical stakeholders
- [x] All mandatory sections completed

## Requirement Completeness

- [ ] No open clarification remains. K2 to K4 wait for Karim; each has a marked assumption
- [x] Requirements are testable and unambiguous, given the assumptions for K2 to K4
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

## Privacy, wording and failure (reviewer depth)

- [x] CHK001 Is every role named as allowed or refused, including former staff and students? [Completeness, Spec §FR-005]
- [x] CHK002 Is it listed what may never be in the text? [Completeness, Spec §FR-017]
- [x] CHK003 Is the text defined for each attendance status, with and without a recitation? [Coverage, contracts/message-text.md]
- [x] CHK004 Are several turns, rounds without grades, and test rounds covered? [Coverage, Spec §US1, §Edge Cases]
- [x] CHK005 Is it defined what happens to a note, and to a mark, afterwards? [Clarity, Spec §FR-016]
- [x] CHK006 Is a correction after sharing covered without promising to change what was shared? [Clarity, Spec §Edge Cases]
- [x] CHK007 Is a failed load kept apart from "did not recite" and from "no assignment"? [Exception Flow, Spec §Edge Cases]
- [x] CHK008 Is the notice to students tied to the same version as the message? [Dependency, Spec §FR-019]
- [x] CHK009 Is a student who left, changed role, or closed the account covered? [Coverage, Spec §FR-006]
- [ ] CHK010 Are all behaviours and texts approved by the product owner? [Assumption] Waiting for Karim

## Notes

- Clarify coverage: K1 is decided; K2 to K4 are outstanding. Everything else was settled from approved decisions and the code, and is written in the edge cases.
- Two items stay open on purpose until T001.
