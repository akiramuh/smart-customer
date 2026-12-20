import assert from "node:assert/strict";
import { after, before, test } from "node:test";

import { initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore } from "firebase-admin/firestore";

const projectId = "demo-smart-customer";
const authHost = "127.0.0.1:9099";
const functionsHost = "127.0.0.1:5001";
const authBaseUrl = `http://${authHost}`;
const callableUrl =
  `http://${functionsHost}/${projectId}/asia-southeast2/manageUsers`;
const password = "Integration-Test-Password-24!";
const unique = `${Date.now()}-${process.pid}`;

process.env.GCLOUD_PROJECT = projectId;
process.env.GCP_PROJECT = projectId;
process.env.FIREBASE_AUTH_EMULATOR_HOST = authHost;
process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";

let app;
let auth;
let db;
let adminUser;
let adminToken;
let operatorToken;
let createdUser;

async function signIn(email, userPassword = password) {
  const response = await fetch(
    `${authBaseUrl}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=fake-api-key`,
    {
      method: "POST",
      headers: {"Content-Type": "application/json"},
      body: JSON.stringify({
        email,
        password: userPassword,
        returnSecureToken: true,
      }),
    },
  );
  const payload = await response.json();
  assert.equal(
    response.ok,
    true,
    `Auth Emulator sign-in failed: ${JSON.stringify(payload)}`,
  );
  assert.equal(typeof payload.idToken, "string");
  return payload.idToken;
}

async function createFixtureUser({email, role, disabled = false}) {
  const user = await auth.createUser({
    email,
    password,
    displayName: role,
    disabled,
  });
  await db.collection("users").doc(user.uid).set({
    email,
    displayName: role,
    role,
    disabled,
  });
  return user;
}

async function callManageUsers(data, token) {
  const headers = {"Content-Type": "application/json"};
  if (token) headers.Authorization = `Bearer ${token}`;

  const response = await fetch(callableUrl, {
    method: "POST",
    headers,
    body: JSON.stringify({data}),
  });
  const payload = await response.json();

  if (!response.ok || payload.error) {
    const error = new Error(
      payload.error?.message ??
        `Callable request failed with HTTP ${response.status}`,
    );
    error.code = payload.error?.status ?? `HTTP_${response.status}`;
    error.details = payload.error?.details;
    throw error;
  }

  return payload.result;
}

function hasCallableCode(code) {
  return (error) => error?.code === code;
}

before(async () => {
  app = initializeApp(
    {projectId},
    `manage-users-integration-${process.pid}`,
  );
  auth = getAuth(app);
  db = getFirestore(app);

  adminUser = await createFixtureUser({
    email: `admin-${unique}@example.com`,
    role: "admin",
  });
  const operatorUser = await createFixtureUser({
    email: `operator-${unique}@example.com`,
    role: "operator",
  });

  adminToken = await signIn(adminUser.email);
  operatorToken = await signIn(operatorUser.email);
});

after(async () => {
  await app?.delete();
});

test("manageUsers callable enforces authorization and completes account lifecycle", async (t) => {
  await t.test("rejects unauthenticated callers", async () => {
    await assert.rejects(
      callManageUsers({action: "list"}),
      hasCallableCode("UNAUTHENTICATED"),
    );
  });

  await t.test("rejects callers without the admin role", async () => {
    await assert.rejects(
      callManageUsers({action: "list"}, operatorToken),
      hasCallableCode("PERMISSION_DENIED"),
    );
  });

  await t.test("rejects an admin disabled in Firestore", async () => {
    const adminRef = db.collection("users").doc(adminUser.uid);
    await adminRef.update({disabled: true});
    await assert.rejects(
      callManageUsers({action: "list"}, adminToken),
      hasCallableCode("PERMISSION_DENIED"),
    );
    await adminRef.update({disabled: false});
  });

  await t.test("rejects an admin disabled in Firebase Authentication", async () => {
    await auth.updateUser(adminUser.uid, {disabled: true});
    await assert.rejects(
      callManageUsers({action: "list"}, adminToken),
      hasCallableCode("PERMISSION_DENIED"),
    );
    await auth.updateUser(adminUser.uid, {disabled: false});
  });

  await t.test("creates an Auth user and matching Firestore role document", async () => {
    const email = `created-${unique}@example.com`;
    const result = await callManageUsers({
      action: "create",
      email,
      password,
      displayName: "Created by integration test",
      role: "operator",
    }, adminToken);

    assert.equal(result.success, true);
    assert.equal(typeof result.uid, "string");
    createdUser = await auth.getUser(result.uid);
    assert.equal(createdUser.email, email);
    assert.equal(createdUser.displayName, "Created by integration test");
    assert.equal(createdUser.disabled, false);

    const roleSnapshot = await db.collection("users").doc(result.uid).get();
    assert.equal(roleSnapshot.exists, true);
    assert.equal(roleSnapshot.data().role, "operator");
    assert.equal(roleSnapshot.data().disabled, false);
    assert.equal(roleSnapshot.data().createdBy, adminUser.uid);
  });

  await t.test("lists users with a safe page response", async () => {
    const result = await callManageUsers({action: "list"}, adminToken);
    assert.ok(Array.isArray(result.users));
    assert.ok(result.users.some((user) => user.uid === createdUser.uid));
    assert.equal(result.truncated, false);
    assert.equal(result.nextPageToken, null);
  });

  await t.test("updates Authentication fields and the Firestore role", async () => {
    const updatedEmail = `updated-${unique}@example.com`;
    const result = await callManageUsers({
      action: "update",
      uid: createdUser.uid,
      email: updatedEmail,
      displayName: "Updated by integration test",
      role: "viewer",
    }, adminToken);

    assert.equal(result.success, true);
    const authUser = await auth.getUser(createdUser.uid);
    assert.equal(authUser.email, updatedEmail);
    assert.equal(authUser.displayName, "Updated by integration test");

    const roleSnapshot = await db.collection("users").doc(createdUser.uid).get();
    assert.equal(roleSnapshot.data().email, updatedEmail);
    assert.equal(roleSnapshot.data().displayName, "Updated by integration test");
    assert.equal(roleSnapshot.data().role, "viewer");
  });

  await t.test("disables and re-enables accounts in both services", async () => {
    const disabled = await callManageUsers({
      action: "setDisabled",
      uid: createdUser.uid,
      disabled: true,
    }, adminToken);
    assert.equal(disabled.success, true);
    assert.equal((await auth.getUser(createdUser.uid)).disabled, true);
    assert.equal(
      (await db.collection("users").doc(createdUser.uid).get()).data().disabled,
      true,
    );

    const enabled = await callManageUsers({
      action: "setDisabled",
      uid: createdUser.uid,
      disabled: false,
    }, adminToken);
    assert.equal(enabled.success, true);
    assert.equal((await auth.getUser(createdUser.uid)).disabled, false);
    assert.equal(
      (await db.collection("users").doc(createdUser.uid).get()).data().disabled,
      false,
    );
  });

  await t.test("prevents self-disable, self-delete, and self-demotion", async () => {
    await assert.rejects(
      callManageUsers({
        action: "setDisabled",
        uid: adminUser.uid,
        disabled: true,
      }, adminToken),
      hasCallableCode("FAILED_PRECONDITION"),
    );

    await assert.rejects(
      callManageUsers({
        action: "delete",
        uid: adminUser.uid,
      }, adminToken),
      hasCallableCode("FAILED_PRECONDITION"),
    );

    await assert.rejects(
      callManageUsers({
        action: "update",
        uid: adminUser.uid,
        role: "operator",
      }, adminToken),
      hasCallableCode("FAILED_PRECONDITION"),
    );
  });

  await t.test("rejects invalid create payloads without creating accounts", async () => {
    const shortPasswordEmail = `short-password-${unique}@example.com`;
    await assert.rejects(
      callManageUsers({
        action: "create",
        email: shortPasswordEmail,
        password: "short",
        role: "viewer",
      }, adminToken),
      hasCallableCode("INVALID_ARGUMENT"),
    );
    await assert.rejects(
      callManageUsers({
        action: "create",
        email: `invalid-role-${unique}@example.com`,
        password,
        role: "owner",
      }, adminToken),
      hasCallableCode("INVALID_ARGUMENT"),
    );
    await assert.rejects(auth.getUserByEmail(shortPasswordEmail));
  });

  await t.test("deletes both the Authentication account and role document", async () => {
    const uid = createdUser.uid;
    const result = await callManageUsers({
      action: "delete",
      uid,
    }, adminToken);

    assert.equal(result.success, true);
    await assert.rejects(
      auth.getUser(uid),
      (error) => error?.code === "auth/user-not-found",
    );
    const roleSnapshot = await db.collection("users").doc(uid).get();
    assert.equal(roleSnapshot.exists, false);
  });

  await t.test("writes audit records for successful account actions", async () => {
    const snapshot = await db.collection("activity_logs")
      .where("actorUid", "==", adminUser.uid)
      .get();
    const actions = snapshot.docs.map((document) => document.data().action);

    for (const action of [
      "user.created",
      "user.updated",
      "user.disabled",
      "user.enabled",
      "user.deleted",
    ]) {
      assert.ok(actions.includes(action), `Missing audit action: ${action}`);
    }
  });
});
