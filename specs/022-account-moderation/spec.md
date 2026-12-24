# Feature Specification: F-022 Reports Review, Warnings and Account Closure

**Feature Branch**: `022-account-moderation`
**Created**: 2026-12-24
**Status**: Approved by Karim 2026-12-24 (OQ-080)
**Input**: "We review the report, warn the person, and close the account if it happens again. It is recorded in the database, and nobody can be marked by anyone. Make it a closed cycle, simple, for the first version."

## Clarifications

### Session 2026-12-24

- Who reviews reports? Karim, and the people he makes responsible for the app ("app staff"). They review in the app, not on the server.
- Does a report punish anyone by itself? No. App staff decide every case.
- How long does a warning count? 90 days. It then stays in the record and no longer counts.
- Is a warning shown to other people? No. Only the person and app staff see it. Users are 13 and over, and a report can be wrong.
- How strong is a teacher's report? It is marked in the list and is enough for a warning after review. Closing still needs a repeat after a warning, or a serious reason.
- What happens to circles of a closed account? They are archived, and another current teacher or supervisor may take one over at once.
- Can the same email register again after the data is erased? Not for one year. A fingerprint of the email is kept for that. A different email cannot be stopped.
- What did Karim not decide, and what was chosen? Serious reasons are sexual content, threats, and harm to children. App staff can remove the reported message with any decision that confirms a breach. A closed person can ask in the app for their data to be deleted.

## User Scenarios & Testing

### User Story 1 - App staff review a report (Priority: P1)

A report arrives. App staff get a notice, open it, and see who reported whom, the reason, the reported message or picture, and the person's earlier cases. They dismiss it, warn, or close the account.

**Independent Test**: Send a report as a student, open it as app staff, and dismiss it.

**Acceptance Scenarios**:

1. **Given** a new report, **When** it is stored, **Then** every app staff account gets one notice that names nobody.
2. **Given** an open report, **When** app staff open it, **Then** they see the reporter and whether the reporter is a teacher or supervisor in a circle both share, the reported person, the message or file, and the earlier warnings and closures.
3. **Given** two app staff open the same report, **When** both decide, **Then** the first decision stands and the second is told that it was reviewed.
4. **Given** a person who is not app staff, **When** they call any staff route, **Then** they are refused and the app shows no entry to the page.
5. **Given** a report about an app staff account, **When** that person opens the list, **Then** the report is not there for them.

### User Story 2 - A person is warned (Priority: P1)

The person gets a notice, reads what they did, and learns what happens if it is repeated.

**Independent Test**: Warn a student and read the warning in their app.

**Acceptance Scenarios**:

1. **Given** a warning, **When** the person opens the app or the notice, **Then** they see the reason, the explanation, the date it stops counting, and that a repeat closes the account.
2. **Given** the person owns active circles, **When** they read the warning, **Then** it also says these circles would be archived.
3. **Given** a warning was read, **When** the person confirms, **Then** the time is stored and the page does not open by itself again.
4. **Given** 90 days passed or the warning was withdrawn, **When** a new report is confirmed, **Then** that warning does not count.

### User Story 3 - An account is closed and stays closed (Priority: P1)

App staff close the account after a repeat or for a serious reason. The person cannot come back by signing in.

**Independent Test**: Close a warned account, then try to sign in, restore and register with it.

**Acceptance Scenarios**:

1. **Given** no counting warning and a reason that is not serious, **When** app staff try to close, **Then** it is refused.
2. **Given** a warning, **When** the report is about something that happened before the warning, **Then** it does not count as a repeat.
3. **Given** a closure, **When** it is stored, **Then** every device is signed out, nothing more is delivered to open connections, and the person leaves any live session within a minute.
4. **Given** a closed account, **When** the person signs in, restores or registers, **Then** they are refused and see the reason and how to object.
5. **Given** the person owns active circles, **When** the account is closed, **Then** the circles are archived, their live sessions end, members are told, and a current teacher or supervisor may take one over.
6. **Given** the closing step, **When** app staff press close, **Then** the app asks once more and names the person.

### User Story 4 - A wrong decision is undone (Priority: P2)

The person objects by email within 30 days. App staff reverse the closure or the warning.

**Independent Test**: Reverse a closure, then sign in as that person.

**Acceptance Scenarios**:

1. **Given** a closed account, **When** app staff reverse it with a note, **Then** the person can sign in, and circles that the closure archived and that they still own are open again.
2. **Given** another person took a circle over, **When** the closure is reversed, **Then** the circle stays with its new owner.
3. **Given** the person had asked for deletion, **When** the closure is reversed, **Then** the deletion date stays and they may cancel it as usual.

### User Story 5 - A closed person has their data deleted (Priority: P2)

**Independent Test**: Ask for deletion from the closed page and check the date.

**Acceptance Scenarios**:

1. **Given** a closed account, **When** the person asks for deletion, **Then** the ordinary 30 days start and the account stays closed.
2. **Given** the data was erased, **When** someone registers with that email within a year, **Then** they are refused.
3. **Given** a year passed, **When** the hourly job runs, **Then** the fingerprint is deleted.

### Edge Cases

- The person deactivated or asked for deletion before the decision: the closure still applies and an earlier deletion date does not change.
- The person was erased meanwhile: the report is gone, so the decision is refused.
- Several open reports about a closed person are marked reviewed together.
- A sign-in that races the closure is refused.
- App staff cannot act on their own account or on another app staff account. That role is removed on the server first.
- The reported message was deleted by its sender: app staff still see the kept text until erasure.

## Requirements

### Functional Requirements

- **FR-001**: The system MUST let only accounts marked as app staff on the server read or decide reports. No route may grant the mark.
- **FR-002**: The system MUST notify every app staff account of a new report, except an app staff account it is about, without names or content in the notice.
- **FR-003**: The system MUST show app staff the report, reporter, reporter's role in a shared circle, reported person, message and file, and earlier warnings and closures.
- **FR-004**: The system MUST record each decision with who made it, when, the reason, and an explanation of 10 to 500 characters for a warning or closure.
- **FR-005**: The system MUST accept one decision for each report.
- **FR-006**: A warning MUST count for 90 days and MUST be shown to the warned person only.
- **FR-007**: A closure MUST need a serious reason (`sexual_content`, `threats`, `child_safety`), or a counting warning older than the reported event.
- **FR-008**: A closure MUST end all backend sessions and pending requests, and take the person out of live sessions.
- **FR-009**: A closed person MUST NOT sign in, restore the account, or register again with that identity.
- **FR-010**: A refused closed person MUST see the reason, the explanation and how to object.
- **FR-011**: A closure MUST archive the circles the person owns and offer them for takeover.
- **FR-012**: App staff MUST be able to reverse a warning or closure with a note, until the data is erased. A person who had asked for deletion or paused the account is back in that state, and the circles then stay archived.
- **FR-013**: A closed person MUST be able to start the 30-day deletion without opening the account.
- **FR-014**: Erasure of an account closed by staff MUST keep only a keyed fingerprint of its email, for one year.
- **FR-015**: App staff MUST be able to remove the reported message with a warning or closure, or alone when the account is already closed or the report is already decided.
- **FR-016**: Reading a report, each decision and each reversal MUST write an audit line that holds IDs only.
- **FR-017**: All screens MUST work in Arabic and English, in both directions.

### Key Entities

- **Account action**: a warning or a closure, its report, reason, explanation, author, dates and reversal.
- **Closed email fingerprint**: a keyed value that recognises an email without storing it.

## Success Criteria

- **SC-001**: App staff can go from the notice to a recorded decision without leaving the app.
- **SC-002**: In tests, no sign-in, restore or registration opens an account closed by staff.
- **SC-003**: Every decision can be traced to a person, a time and a report.
- **SC-004**: Every closure can be reversed until erasure, with the person's data unchanged.

## Out of Scope

- Temporary suspension, automatic detection, and a web admin panel.
- A public mark on a person.
- Stopping a person who registers with a different email.
- Objecting inside the app. It is by email.
