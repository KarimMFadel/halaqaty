# Improvements after the first version

Improvements Karim chose to leave until after the first real trial (one teacher and at least five students). Each line names the decision that holds the detail. When one is picked up, it goes through Spec-Kit like any feature.

| Improvement | Why it waits | Decision |
|---|---|---|
| Circle settings before the first session, starting with the default for "grading required or optional" in each round. The circle already stores `grading_policy`; nothing uses it yet | The first version leaves grading optional by default and the teacher chooses per round | Register, 2026-12-22, F-003 circle grading default |
| Record of student membership: a former-students list, and the time away for a student who leaves and comes back | Rare with one teacher and five students. Needs an ADR | Register, 2026-12-22, F-002 student membership record |
| Profile picture upload, and checking pictures for inappropriate content (possibly automatic). Any picture is allowed, not only a real face | The first version shows the first letter of the name | Register, 2026-12-22, F-001 profile picture |
| Children under 13: a study first ([done 2026-12-23](../business/CHILDREN_UNDER_13_STUDY.md); store rules, consent, a parent-managed account, how a parent follows a session), then a decision on whether it becomes a feature | The first version is for 13 and over. Many circles are for children, so it matters after the trial | Register, OQ-069 and 2026-12-23 |
| Removed "student joined session" notice may return if teachers ask for it | The teacher already sees who is in the room | Register, 2026-12-22, F-008 student_joined_session |
