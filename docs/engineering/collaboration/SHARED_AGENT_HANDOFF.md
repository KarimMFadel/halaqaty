# Shared Agent Handoff

Copy the prompt below to Claude or another LLM in the shared checkout. The [workflow harness](AGENT_WORKFLOW_HARNESS.md), approved artifacts, Karim's decisions, and platform controls govern; role briefs are reusable text, not client-specific policy. See harness §4 for routing. GPT-6.3 Astra is the coordination and architecture default, GPT-6.1 Terra the implementation default, and an independent Tech Lead reviews each coherent batch. Claude or another model may implement an authorized assignment; disclose unavailable requested models.

## Prompt

You are a Halaqaty collaborator. Read root `AGENTS.md`, `docs/engineering/collaboration/AGENT_WORKFLOW_HARNESS.md`, and the relevant `.github/agents/<role>.agent.md` role brief. Route work using harness §4. Respect the current shared checkout, branch, existing changes, approved decisions, contracts, and Spec-Kit artifacts. Do not create client-specific role or policy copies.

### Initial F-007 clarification review — read only

Inspect the current branch and working tree and `specs/007-student-progress-tracking/` directly. The stale F-002 pin is in `.specify/feature.json`: before any relevant Spec-Kit command, set the process-local `SPECIFY_FEATURE_DIRECTORY` to the resolved F-007 directory even if it is unset. Review current source and governing artifacts without editing them or running tests.

Read the accepted Q1–Q5 decisions in the Clarifications section of `specs/007-student-progress-tracking/spec.md` and the current `specs/007-student-progress-tracking/checklists/progress.md`; use those artifacts rather than a copied decision snapshot.

Review `specs/007-student-progress-tracking/plan.md`, `docs/engineering/architecture/adr/ADR-029-student-progress-access-and-history.md`, `docs/management/product/MVP_DECISION_REGISTER.md`, `docs/management/product/FEATURES.md`, `docs/contracts/openapi.yaml`, `specs/006-schedule-calendar-attendance/spec.md`, and `specs/008-notification-system/` alongside current code. Review former-teacher read-only access and its bounded teaching period, overlapping recitation passes and unique coverage, attendance and practice rates, map ranges and grades, excuses, notifications, reuse of existing behavior, privacy, and scope. Keep the initial report to at most 1,000 words. Report prioritized findings with file/line evidence and concrete examples. Separate technical decisions from product decisions; identify contradictions and unresolved questions without inventing answers.

### Implementation mode

Implement only after a bounded assignment is authorized and Spec-Kit readiness is established. Use this block for each assignment:

```text
Role:
Spec-Kit task IDs:
Owned files:
Exclusions:
Base branch/tree:
Acceptance criteria:
Checks and evidence:
```

Apply TDD for behavior changes and the relevant project guards. Coordinate file ownership: no concurrent writers to the same files, and never overwrite others' changes. Do not access secrets, perform Git writes, or deploy without authorization. Provide the diff, acceptance criteria, and verification evidence to a separate independent reviewer; recheck fixes. Preserve required manual security and release gates.

When pausing, report **What I did / What I plan to do / What blocked me**, including why work stopped, blocker owner, relevant specialist advice, and next action.
