import {setGlobalOptions} from "firebase-functions";
import {onCall, HttpsError} from "firebase-functions/v2/https";
import {initializeApp} from "firebase-admin/app";
import * as logger from "firebase-functions/logger";
import {getAuth, UserRecord} from "firebase-admin/auth";
import {FieldValue, getFirestore} from "firebase-admin/firestore";

initializeApp();
setGlobalOptions({maxInstances: 10});

const REGION = "asia-southeast2";
const ALLOWED_ROLES = new Set(["admin", "operator", "viewer"]);

type CallableData = Record<string, unknown>;

/**
 * Reads and normalizes an optional or required string from callable data.
 *
 * @param {CallableData} data Callable request fields.
 * @param {string} key Field name to read.
 * @param {boolean} required Whether an empty or missing value is rejected.
 * @return {string|undefined} The trimmed string, or undefined when optional.
 */
function readString(
  data: CallableData,
  key: string,
  required = false,
): string | undefined {
  const value = data[key];
  if (typeof value !== "string") {
    if (required) {
      throw new HttpsError(
        "invalid-argument",
        key + " wajib diisi.",
      );
    }
    return undefined;
  }
  const normalized = value.trim();
  if (required && normalized.length === 0) {
    throw new HttpsError("invalid-argument", key + " wajib diisi.");
  }
  return normalized.length > 0 ? normalized : undefined;
}

/**
 * Validates a requested account role against the supported role set.
 *
 * @param {unknown} value Requested role value.
 * @return {string} A validated role name.
 */
function readRole(value: unknown): string {
  if (typeof value !== "string" || !ALLOWED_ROLES.has(value)) {
    throw new HttpsError(
      "invalid-argument",
      "Role harus admin, operator, atau viewer.",
    );
  }
  return value;
}

/**
 * Ensures the caller has an active administrator role.
 *
 * @param {string} uid Firebase Auth UID of the caller.
 */
async function requireAdmin(uid: string): Promise<void> {
  const [snapshot, authUser] = await Promise.all([
    getFirestore().collection("users").doc(uid).get(),
    getAuth().getUser(uid),
  ]);
  const roleData = snapshot.data();
  const firestoreDisabled = roleData?.disabled;
  const hasInvalidDisabledValue =
    firestoreDisabled !== undefined && typeof firestoreDisabled !== "boolean";

  if (
    !snapshot.exists ||
    roleData?.role !== "admin" ||
    firestoreDisabled === true ||
    hasInvalidDisabledValue ||
    authUser.disabled
  ) {
    throw new HttpsError(
      "permission-denied",
      "Hanya administrator aktif yang dapat mengelola pengguna.",
    );
  }
}

/**
 * Writes an immutable activity entry for a completed administrator action.
 *
 * @param {string} uid Firebase Auth UID of the actor.
 * @param {string|undefined} email Email address of the actor.
 * @param {string} action Stable action identifier.
 * @param {string} description Human-readable action description.
 * @param {Record<string, unknown>} metadata Structured action context.
 * @return {Promise<void>} Resolves after Firestore accepts the log entry.
 */
async function audit(
  uid: string,
  email: string | undefined,
  action: string,
  description: string,
  metadata: Record<string, unknown> = {},
): Promise<void> {
  await getFirestore().collection("activity_logs").add({
    actorUid: uid,
    actorEmail: email ?? null,
    actorRole: "admin",
    action,
    description,
    metadata,
    createdAt: FieldValue.serverTimestamp(),
  });
}

/**
 * Writes audit information without undoing an already-completed account action.
 *
 * @param {string} uid Firebase Auth UID of the actor.
 * @param {string|undefined} email Email address of the actor.
 * @param {string} action Stable action identifier.
 * @param {string} description Human-readable action description.
 * @param {Record<string, unknown>} metadata Structured action context.
 * @return {Promise<void>} Resolves after logging or recording the failure.
 */
async function auditSafely(
  uid: string,
  email: string | undefined,
  action: string,
  description: string,
  metadata: Record<string, unknown> = {},
): Promise<void> {
  try {
    await audit(uid, email, action, description, metadata);
  } catch (error) {
    // Account changes have already completed. Preserve their success response
    // while making audit-write failures visible in Cloud Logging.
    logger.error("Could not write activity audit record.", error);
  }
}

/**
 * Prevents removing or disabling the last active administrator account.
 *
 * @param {object} db Firestore instance used for administrator checks.
 * @param {string} targetUid UID of the account being changed.
 */
async function requireAnotherAdmin(
  db: ReturnType<typeof getFirestore>,
  targetUid: string,
): Promise<void> {
  const target = await db.collection("users").doc(targetUid).get();
  if (target.data()?.role !== "admin") return;

  const admins = await db
    .collection("users")
    .where("role", "==", "admin")
    .get();

  const otherCandidates = admins.docs.filter((document) => {
    if (document.id === targetUid) return false;
    const data = document.data();
    const disabled = data.disabled;
    return disabled === undefined || disabled === false;
  });

  // Firestore role state and Firebase Authentication state must both indicate
  // an enabled account before it can count as the remaining active admin.
  const activeChecks = await Promise.all(
    otherCandidates.map(async (document) => {
      try {
        const authUser = await getAuth().getUser(document.id);
        return !authUser.disabled;
      } catch {
        // An orphaned/deleted Auth account cannot preserve administrator access.
        return false;
      }
    }),
  );

  if (!activeChecks.some(Boolean)) {
    throw new HttpsError(
      "failed-precondition",
      "Aksi ditolak karena sistem harus memiliki setidaknya satu " +
        "akun admin aktif.",
    );
  }
}

/**
 * Builds the safe account fields returned by the user-management endpoint.
 *
 * @param {UserRecord} user Firebase Auth user record.
 * @param {Record<string, unknown>|undefined} roleData User role document data.
 * @return {object} A sanitized user payload for the administrator client.
 */
function userPayload(
  user: UserRecord,
  roleData: Record<string, unknown> | undefined,
) {
  return {
    uid: user.uid,
    email: user.email ?? "",
    displayName: user.displayName ?? "",
    disabled: user.disabled,
    role: typeof roleData?.role === "string" ? roleData.role : "belum_diatur",
    lastSignInTime: user.metadata.lastSignInTime ?? null,
    creationTime: user.metadata.creationTime ?? null,
  };
}

export const manageUsers = onCall({region: REGION}, async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Silakan login terlebih dahulu.");
  }

  const actorUid = request.auth.uid;
  await requireAdmin(actorUid);

  const data = (request.data ?? {}) as CallableData;
  const action = readString(data, "action", true)!;
  const db = getFirestore();
  const auth = getAuth();

  if (action === "list") {
    // Keep each administrator response to 100 accounts. Reuse its opaque
    // cursor so the administrator client can request the next page safely.
    const pageToken = readString(data, "pageToken");
    const page = await auth.listUsers(100, pageToken);
    const roleSnapshots = await db.getAll(
      ...page.users.map((user) => db.collection("users").doc(user.uid)),
    );
    const roleByUid = new Map<string, Record<string, unknown>>();
    for (let i = 0; i < page.users.length; i += 1) {
      roleByUid.set(page.users[i].uid, roleSnapshots[i].data() ?? {});
    }

    const users = page.users.map((user) =>
      userPayload(user, roleByUid.get(user.uid)),
    );

    return {
      users,
      // Keep "truncated" for compatibility with any existing callers.
      truncated: Boolean(page.pageToken),
      nextPageToken: page.pageToken ?? null,
    };
  }

  if (action === "create") {
    const email = readString(data, "email", true)!;
    const passwordValue = data.password;
    if (typeof passwordValue !== "string" || passwordValue.length < 8) {
      throw new HttpsError("invalid-argument", "Password minimal 8 karakter.");
    }
    const password = passwordValue;
    const displayName = readString(data, "displayName") ?? "";
    const role = readRole(data.role);

    const user = await auth.createUser({
      email,
      password,
      displayName,
      disabled: false,
    });
    try {
      await db.collection("users").doc(user.uid).set({
        email,
        displayName,
        role,
        disabled: false,
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
        createdBy: actorUid,
      });
    } catch (error) {
      await auth.deleteUser(user.uid);
      throw error;
    }

    await auditSafely(actorUid, request.auth.token.email, "user.created",
      "Akun pengguna baru dibuat.", {targetUid: user.uid, email, role});
    return {success: true, uid: user.uid};
  }

  const targetUid = readString(data, "uid", true)!;
  if (targetUid === actorUid && ["delete", "setDisabled"].includes(action)) {
    throw new HttpsError(
      "failed-precondition",
      "Administrator tidak dapat menonaktifkan atau menghapus akunnya " +
        "sendiri.",
    );
  }

  const targetRef = db.collection("users").doc(targetUid);

  if (action === "update") {
    const patch: {email?: string; displayName?: string} = {};
    const email = readString(data, "email");
    const displayName = readString(data, "displayName");
    const role = data.role === undefined ? undefined : readRole(data.role);
    if (targetUid === actorUid && role !== undefined && role !== "admin") {
      throw new HttpsError(
        "failed-precondition",
        "Role admin pada akun yang sedang digunakan tidak dapat " +
          "diturunkan dari sesi ini.",
      );
    }
    if (email !== undefined) patch.email = email;
    if (displayName !== undefined) patch.displayName = displayName;
    if (Object.keys(patch).length === 0 && role === undefined) {
      throw new HttpsError("invalid-argument", "Tidak ada perubahan pengguna.");
    }
    if (role !== undefined && role !== "admin") {
      await requireAnotherAdmin(db, targetUid);
    }
    if (Object.keys(patch).length > 0) {
      await auth.updateUser(targetUid, patch);
    }
    const updates: Record<string, unknown> = {
      ...patch,
      updatedAt: FieldValue.serverTimestamp(),
    };
    if (role !== undefined) updates.role = role;
    await targetRef.set(updates, {merge: true});
    await auditSafely(actorUid, request.auth.token.email, "user.updated",
      "Data atau role pengguna diperbarui.", {targetUid, role: role ?? null});
    return {success: true};
  }

  if (action === "setDisabled") {
    if (typeof data.disabled !== "boolean") {
      throw new HttpsError(
        "invalid-argument",
        "Status disabled harus boolean.",
      );
    }
    if (data.disabled) {
      await requireAnotherAdmin(db, targetUid);
    }
    await auth.updateUser(targetUid, {disabled: data.disabled});
    await targetRef.set({
      disabled: data.disabled,
      updatedAt: FieldValue.serverTimestamp(),
    }, {merge: true});
    await auditSafely(actorUid, request.auth.token.email,
      data.disabled ? "user.disabled" : "user.enabled",
      data.disabled ? "Akun pengguna dinonaktifkan." :
        "Akun pengguna diaktifkan kembali.",
      {targetUid});
    return {success: true};
  }

  if (action === "delete") {
    await requireAnotherAdmin(db, targetUid);
    await auth.deleteUser(targetUid);
    await targetRef.delete();
    await auditSafely(actorUid, request.auth.token.email, "user.deleted",
      "Akun pengguna dihapus.", {targetUid});
    return {success: true};
  }

  throw new HttpsError(
    "invalid-argument",
    "Aksi pengelolaan pengguna tidak dikenal.",
  );
});
