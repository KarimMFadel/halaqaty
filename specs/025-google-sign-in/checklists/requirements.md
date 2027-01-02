# Specification Quality Checklist: Google Sign-In and Confirmed Email

**Created**: 2027-01-02 | **Feature**: [spec.md](../spec.md)

- [x] Written for non-technical readers; provider names appear because the choice of provider is the subject
- [x] All mandatory sections completed
- [x] No open clarification remains: Karim answered Q1 to Q3 on 2027-01-02
- [x] Requirements are testable, and success criteria measurable
- [x] Scope, edge cases, assumptions and dependencies identified
- [x] CHK001 Is every order of the two ways covered? [Coverage, Spec §US3]
- [x] CHK002 Is the phone without Google services covered? [Coverage, Spec §US1]
- [x] CHK003 Are a closed, a waiting and a staff-closed account covered for both ways? [Coverage, Spec §Edge Cases]
- [x] CHK004 Is the same behaviour required of the phone and the web? [Consistency, Spec §Scope]
- [x] CHK005 Does no message reveal how an email signs in? [Security, Spec §FR-023]
- [x] CHK007 Are idle, busy, offline, refused and done defined for every screen? [Coverage, Spec §FR-008]
- [x] CHK008 Is a child on a parent's phone covered without asking teachers to check? [Coverage, Spec §US1]
- [x] CHK006 Is a failure in the middle of signing out everywhere defined? [Exception Flow, Spec §FR-032]
