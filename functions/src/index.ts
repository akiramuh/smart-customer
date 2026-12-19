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
 * Read a trimmed string from callable data.
 * @param {CallableData} data Callable request payload.
 * @param {string} key Property name to read.
 * @param {boolean} required Whether an empty or missing value is rejected.
 * @return {string|undefined} Trimmed value, or undefined when optional
 * and absent.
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
    throw new HttpsError(
      "invalid-argument",
      key + " wajib diisi.",
    );
  }
  return normalized.length > 0 ? normalized : undefined;
}

/**
 * Validate a role supplied by an administrator.
 * @param {unknown} value Untrusted role value from the callable payload.
 * @return {string} One of the supported application roles.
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
 * Ensure the caller is an active administrator.
 * @param {string} uid Firebase Authentication UID for the caller.
 * @return {Promise<void>} Resolves when the administrator is verified.
 */
async function requireAdmin(uid: string): Promise<void> {
  const [snapshot, authUser] = await Promise.all([
    getFirestore().collection("users").doc(uid).get(),
    getAuth().getUser(uid),
  ]);
  const roleData = snapshot.data();
  if (
    roleData?.role !== "admin" ||
    roleData.disabled === true ||
    authUser.disabled
  ) {
    throw new HttpsError(
      "permission-denied",
      "Hanya administrator aktif yang dapat mengelola pengguna.",
    );
  }
}

/**
 * Append a trusted administrative activity record.
 * @param {string} uid UID of the administrator who performed the action.
 * @param {string|undefined} email Acting administrator email, if available.
 * @param {string} action Stable action identifier.
 * @param {string} description Human-readable activity description.
 * @param {Record<string, unknown>} metadata Additional non-secret information.
 * @return {Promise<void>} Resolves after the activity record is written.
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
 * Record an audit event without rolling back a completed account change.
 * @param {string} uid UID of the administrator who performed the action.
 * @param {string|undefined} email Acting administrator email, if available.
 * @param {string} action Stable action identifier.
 * @param {string} description Human-readable activity description.
 * @param {Record<string, unknown>} metadata Additional non-secret information.
 * @return {Promise<void>} Resolves even if the audit event cannot be written.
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
 * Prevent removing the final active administrator account.
 * @param {Object} db Firestore instance used for role lookups.
 * @param {string} targetUid UID of the user being changed or removed.
 * @return {Promise<void>} Resolves when another active admin exists.
 */
async function requireAnotherAdmin(
  db: ReturnType<typeof getFirestore>,
  targetUid: string,
): Promise<void> {
  const target = await db.collection("users").doc(targetUid).get();
  if (target.data()?.role !== "admin") return;

  const admins = await db.collection("users")
    .where("role", "==", "admin")
    .get();
  const otherActiveAdmins = admins.docs.filter((document) =>
    document.id !== targetUid && document.data().disabled !== true,
  );
  if (otherActiveAdmins.length === 0) {
    throw new HttpsError(
      "failed-precondition",
      "Aksi ditolak karena sistem harus memiliki setidaknya satu " +
        "akun admin aktif.",
    );
  }
}

/**
 * Build the safe user representation returned to the admin client.
 * @param {UserRecord} user Firebase Authentication user record.
 * @param {Record<string, unknown>|undefined} roleData Application role data.
 * @return {Object} User fields that are safe to expose to an administrator.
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
    role: typeof roleData?.role === "string" ?
      roleData.role : "belum_diatur",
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
    const page = await auth.listUsers(1000);
    const roleSnapshots = await db.getAll(
      ...page.users.map((user) => db.collection("users").doc(user.uid)),
    );
    const roleByUid = new Map<string, Record<string, unknown>>();
    for (let i = 0; i < page.users.length; i += 1) {
      roleByUid.set(page.users[i].uid, roleSnapshots[i].data() ?? {});
    }

    const users = page.users
      .map((user) => userPayload(user, roleByUid.get(user.uid)))
      .sort((a, b) => a.email.localeCompare(b.email));

    return {users, truncated: Boolean(page.pageToken)};
  }

  if (action === "create") {
    const email = readString(data, "email", true)!;
    const passwordValue = data.password;
    if (typeof passwordValue !== "string" || passwordValue.length < 8) {
      throw new HttpsError(
        "invalid-argument",
        "Password minimal 8 karakter.",
      );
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

    await auditSafely(
      actorUid,
      request.auth.token.email,
      "user.created",
      "Akun pengguna baru dibuat.",
      {targetUid: user.uid, email, role},
    );
    return {success: true, uid: user.uid};
  }

  const targetUid = readString(data, "uid", true)!;
  if (targetUid === actorUid && ["delete", "setDisabled"].includes(action)) {
    throw new HttpsError(
      "failed-precondition",
      "Administrator tidak dapat menonaktifkan atau menghapus akunnya sendiri.",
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
      throw new HttpsError(
        "invalid-argument",
        "Tidak ada perubahan pengguna.",
      );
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
    await auditSafely(
      actorUid,
      request.auth.token.email,
      "user.updated",
      "Data atau role pengguna diperbarui.",
      {targetUid, role: role ?? null},
    );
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
    await auditSafely(
      actorUid,
      request.auth.token.email,
      data.disabled ? "user.disabled" : "user.enabled",
      data.disabled ?
        "Akun pengguna dinonaktifkan." :
        "Akun pengguna diaktifkan kembali.",
      {targetUid},
    );
    return {success: true};
  }

  if (action === "delete") {
    await requireAnotherAdmin(db, targetUid);
    await auth.deleteUser(targetUid);
    await targetRef.delete();
    await auditSafely(
      actorUid,
      request.auth.token.email,
      "user.deleted",
      "Akun pengguna dihapus.",
      {targetUid},
    );
    return {success: true};
  }

  throw new HttpsError(
    "invalid-argument",
    "Aksi pengelolaan pengguna tidak dikenal.",
  );
});
