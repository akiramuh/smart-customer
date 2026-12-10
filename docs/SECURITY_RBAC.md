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
  field remain enabled for a backward-compatible rollout.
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
Firestore Rules; protect its credential outside Git and grant only required IAM permissions.

## Provisioning accounts

1. Create the account in Firebase Authentication (Email/Password) using the
   Firebase Console or a trusted administrative process. Public self-registration
   is intentionally not implemented.
2. Copy the account UID from Authentication.
3. Provision `users/{UID}` using the script below, or create the profile in
   Firestore Console.
4. Admin role changes and account activation/deactivation are performed by an
   administrator. Client rules prevent users from editing their own access.
5. To disable an account, set `active=false`. Also disable the corresponding
   Firebase Authentication account in the Console if login itself must be
   blocked, not merely Firestore access.

### First administrator bootstrap

The first administrator must be bootstrapped through a trusted administrative
process: create the Authentication account, then create its `users/{UID}`
profile with `role=admin` and `active=true`. Firestore Rules cannot safely
bootstrap the first administrator from an untrusted client.

From the repository root, install the Admin SDK and authenticate with Google ADC:

```powershell
py -m pip install firebase-admin
gcloud auth application-default login
```

The Google account used for ADC must have permission to write Firestore data in
`smart-customer-ecc66`. Do not share credentials or service-account keys in chat
or commit them to Git.

Preview the profile first:

```powershell
py scripts/provision_user.py --uid "AUTH_UID" --email "admin@example.com" --name "Administrator" --role admin
```

After checking the preview, add `--confirm` to write it:

```powershell
py scripts/provision_user.py --uid "AUTH_UID" --email "admin@example.com" --name "Administrator" --role admin --confirm
```

For an operator, assign the exact camera document ID used by the application:

```powershell
py scripts/provision_user.py --uid "OPERATOR_UID" --email "operator@example.com" --name "Operator" --role operator --device-id "minimarket-main" --confirm
```

For a viewer:

```powershell
py scripts/provision_user.py --uid "VIEWER_UID" --email "viewer@example.com" --name "Viewer" --role viewer --confirm
```

The script updates existing profiles without replacing `createdAt`. It does not
create Authentication accounts or change Authentication passwords. The script
uses Application Default Credentials; no service-account JSON is stored in Git.

## Rollout and verification checklist

Before deploying rules:

- Confirm at least one working administrator profile exists.
- Confirm every existing profile has a valid role. Existing profiles without
  `active` remain enabled during migration.
- Add `allowedDeviceIds: ["minimarket-main"]` to each operator who should
  control the current camera. Without this assignment, operator command writes
  are denied by design.
- Confirm profile document IDs equal Authentication UIDs.
- Confirm the command document ID matches the assigned device ID.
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

## Deploy Firestore Rules

Committing `firestore.rules` to GitHub does **not** deploy the rules to Firebase.
After reviewing the migration checklist and ensuring the admin profile exists:

```powershell
firebase login
firebase use smart-customer-ecc66
firebase deploy --only firestore:rules --project smart-customer-ecc66
```

The current project uses the Firebase Spark plan. This RBAC design does not add
Cloud Functions or require a billing-plan change.
