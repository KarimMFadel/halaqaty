# Data Model: Google Sign-In and Confirmed Email

No migration. No new table or column.

| Data | Where | Change |
|---|---|---|
| Email confirmed | `email_verified` in the verified Firebase token | Read at registration and session start, not stored: an opened session proves it |
| Connected ways (`password`, `google.com`) | Firebase | Read by the apps to choose the confirmation step. Not sent to the server |
| `users.firebase_uid`, `users.email` | PostgreSQL | Unchanged. Linking should keep the same ID; T003 proves it |
| `user_sessions`, `device_tokens` | PostgreSQL | "Sign out of all devices" revokes and deletes with the existing queries |

| Unfinished registration | On the device | The ID of the identity, so that the same step opens after a restart. Removed when the account opens or the person leaves. No email |

## State of a sign-in

```mermaid
stateDiagram-v2
    [*] --> NotConfirmed: email and password, new
    [*] --> Confirmed: Google, or confirmed email
    NotConfirmed --> Confirmed: link opened
    NotConfirmed --> [*]: another email (signed out here)
    Confirmed --> NameStep: no Halaqaty account
    NameStep --> Open: Create account
    NameStep --> [*]: another account (signed out here)
    [*] --> NeedsPassword: Google, address already has a password
    NeedsPassword --> Confirmed: right password
    Confirmed --> Open: account exists
    Confirmed --> Held: closed or waiting for deletion (existing screens)
```

Each state holds the ID of the identity it is about, and every action checks it first. Another tab
may have changed the sign-in.

## Release step

Only needed if accounts exist before this feature is released. A written deployment step, not a migration:

1. Stop the old server, so that it opens no more sessions.
2. Revoke every row of `user_sessions` that is not revoked, and delete all of `device_tokens`.
3. List the accounts whose email Firebase does not show as confirmed. Remove test accounts; the others confirm at their next sign-in.
4. Start the new server.
