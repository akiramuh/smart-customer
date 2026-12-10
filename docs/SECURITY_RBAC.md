# Role-Based Access Control (RBAC) — Smart Customer

This document records the agreed **admin-managed role** model for Firebase project
`smart-customer-ecc66`. The implementation is designed for the existing
`users/{uid}` profiles and existing collections; it does not create a new
Firebase project or require Cloud Functions.

## Roles

| Role | Intended access |
| --- | --- |
| `admin` | Read monitoring data, manage other user profiles, and issue commands to every camera. |
| `operator` | Read monitoring data and issue commands only to assigned camera IDs. |
| `viewer` | Read monitoring data and command state; cannot write commands or manage users. |

## User profile document

Document ID must equal the Firebase Authentication UID:

```json
{
  "uid": "FIREBASE_AUTH_UID",
  "email": "person@example.com",
  "name": "Person Name",
  "role": "operator",
  "active": true,
  "allowedDeviceIds": ["minimarket-main"],
  "createdAt": "Firestore Timestamp",
  "updatedAt": "Firestore Timestamp"
}
```

- `role` is one of `admin`, `operator`, or `viewer`.
- `active=false` revokes client access. Existing profiles without an `active`
  field remain enabled for a backward-compatible rollout; set the field to
  `true` explicitly when migrating them.
- `allowedDeviceIds` is required for an operator to issue commands. Admins
  can operate all camera IDs. Viewers cannot issue commands.
- Never let a user write their own role, active flag, or device assignments.

## Collections and permissions

| Collection | Admin | Operator | Viewer | Trusted Python Admin SDK |
| --- | --- | --- | --- | --- |
| `users` | Read/list; create/update other users | Read own profile | Read own profile | Not needed |
| `visitor_activity` | Read | Read | Read | Write |
| `visitor_state` | Read | Read | Read | Write |
| `visitor_commands` | Read/write all camera docs | Read; write assigned camera docs | Read | Read |

All other documents are denied by default. Client writes to visitor counters and
statistics remain prohibited. Python uses Firebase Admin SDK, which bypasses
Firestore Rules; protect its service-account credential outside Git and grant
only the required Google Cloud IAM permissions.

## Account provisioning (Alternative A)

1. Create the account in Firebase Authentication (Email/Password) using the
   Firebase Console or a trusted administrative process. Public self-registration
   is intentionally not implemented.
2. Copy the account UID from Authentication.
3. Create `users/{UID}` in Firestore with `uid`, `email`, `name`, `role`,
   `active=true`, and `allowedDeviceIds` (empty for viewers; assign camera IDs
   for operators).
4. Admin role changes and account activation/deactivation are performed by an
   administrator. The client rules prevent users from editing their own access.
5. To disable an account, set `active=false`. Also disable the corresponding
   Firebase Authentication account in the Console if login itself must be
   blocked, not merely Firestore access.

The first administrator must be bootstrapped manually in Firebase Console:
create the Authentication account, then create its `users/{UID}` document
with `role=admin` and `active=true`. Firestore Rules cannot safely bootstrap
the first administrator from an untrusted client.

## Rollout and verification checklist

Before deploying rules:

- Confirm at least one working administrator profile exists.
- Confirm every existing profile has a valid role. Existing profiles without
  `active` are treated as enabled during migration.
- Add `allowedDeviceIds: ["minimarket-main"]` to each operator who should
  control the current camera. Without this assignment, operator command writes
  are denied by design.
- Confirm profile document IDs equal Authentication UIDs.
- Deploy only after reviewing the rules against the live database.

Test matrix:

- Unauthenticated user: denied on every collection.
- Authenticated user without a profile or with an invalid role: denied.
- Disabled user: denied.
- Viewer: can read monitoring data; cannot write any command or profile.
- Operator: can read monitoring data; can write only the assigned camera command.
- Admin: can read monitoring data and manage other users; cannot modify own role
  or delete profiles through the client.
- Any client: cannot write `visitor_activity` or `visitor_state`.
- Unknown collection: denied.

## Important deployment note

Committing `firestore.rules` to GitHub does **not** deploy the rules to Firebase.
Deploy separately after reviewing the migration checklist:

```powershell
firebase login
firebase use smart-customer-ecc66
firebase deploy --only firestore:rules --project smart-customer-ecc66
```

The current project uses the Firebase Spark plan. This RBAC design does not add
Cloud Functions or require a billing-plan change.
