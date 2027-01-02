# Data Model: Google Sign-In and Confirmed Email

No migration. No new table or column.

| Data | Where | Change |
|---|---|---|
| Email confirmed | `email_verified` in the verified Firebase token | Read at registration and session start, not stored: an opened session proves it |
| Connected ways (`password`, `google.com`) | Firebase | Read by the apps to choose the confirmation step. Not sent to the server |
| `users.firebase_uid`, `users.email` | PostgreSQL | Unchanged. Linking keeps the same ID; T003 proves it |
| `user_sessions`, `device_tokens` | PostgreSQL | "Sign out of all devices" revokes and deletes with the existing queries |

## State of a sign-in

```mermaid
stateDiagram-v2
    [*] --> NotConfirmed: email and password, new
    [*] --> Confirmed: Google, or confirmed email
    NotConfirmed --> Confirmed: link opened
    NotConfirmed --> [*]: another email (identity deleted)
    Confirmed --> NameStep: no Halaqaty account
    NameStep --> Open: Create account
    NameStep --> [*]: another account (new identity deleted)
    Confirmed --> Open: account exists
    Confirmed --> Held: closed or waiting for deletion (existing screens)
```

## Release step

Sessions opened before this feature did not need a confirmed email. They are revoked once, in the
same deployment as the server part: `UPDATE user_sessions SET revoked_at = NOW() WHERE revoked_at IS NULL`.
It is a written deployment step, not a migration, and has no effect on a new server.
