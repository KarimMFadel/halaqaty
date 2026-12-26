# Specification Quality Checklist: Session Summary and Follow-up Report

**Purpose**: Check the specification before planning and before Karim's approval
**Created**: 2026-12-25
**Feature**: [spec.md](../spec.md)

## Content Quality

- [x] No implementation details (languages, frameworks, APIs)
- [x] Focused on user value and business needs
- [x] Written for non-technical stakeholders
- [x] All mandatory sections completed

## Requirement Completeness

- [x] No open clarification remains. K1 is decided; K2 to K4 are settled as recommended
- [x] Requirements are testable and unambiguous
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
- [x] CHK002 Is it listed what may never be in the report or its file name? [Completeness, Spec §FR-017]
- [x] CHK003 Is the content defined for each attendance status, with and without a recitation? [Coverage, contracts/report-content.md]
- [x] CHK004 Are several turns, rounds without grades, and test rounds covered? [Coverage, Spec §US1, §Edge Cases]
- [x] CHK005 Is it defined what happens to a note, and to a mark, afterwards? [Clarity, Spec §FR-016]
- [x] CHK006 Is a correction after sharing covered without promising to change what was shared? [Clarity, Spec §Edge Cases]
- [x] CHK007 Is a failed load kept apart from "did not recite" and from "no assignment"? [Exception Flow, Spec §Edge Cases]
- [x] CHK008 Is the notice to students tied to the same version as the report? [Dependency, Spec §FR-019]
- [x] CHK009 Is a student who left, changed role, or closed the account covered? [Coverage, Spec §FR-006]
- [x] CHK010 Is it recorded which behaviours the product owner decided, and which he let stand? [Assumption, Spec §Clarifications]
- [x] CHK011 Is it stated honestly where the picture is written, and when it is deleted? [Clarity, Spec §FR-016]
- [x] CHK012 Is the picture defined for long names, many turns, and long notes? [Coverage, Spec §FR-012]
- [x] CHK013 Can a person who cannot see the picture read the same content? [Accessibility, Spec §FR-021]

## Notes

- Rewritten on 2026-12-26 for the picture. Everything not asked of Karim was settled from approved decisions and the code, and is written in the edge cases.
