import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {after, before, beforeEach, test} from "node:test";

import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from "@firebase/rules-unit-testing";
import {
  collection,
  doc,
  getDoc,
  getDocs,
  serverTimestamp,
  setDoc,
} from "firebase/firestore";

const projectId = "demo-smart-customer";
const rules = readFileSync("../firestore.rules", "utf8");

let testEnv;

before(async () => {
  testEnv = await initializeTestEnvironment({
    projectId,
    firestore: {rules},
  });
});

after(async () => {
  await testEnv.cleanup();
});

beforeEach(async () => {
  await testEnv.clearFirestore();
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    await Promise.all([
      setDoc(doc(db, "users", "admin-user"), {
        role: "admin",
        disabled: false,
      }),
      setDoc(doc(db, "users", "operator-user"), {
        role: "operator",
        disabled: false,
      }),
      setDoc(doc(db, "users", "viewer-user"), {
        role: "viewer",
        disabled: false,
      }),
      setDoc(doc(db, "users", "unknown-user"), {
        role: "guest",
        disabled: false,
      }),
      setDoc(doc(db, "visitor_activity", "snapshot-1"), {
        cameraId: "minimarket-main",
        jumlahDiDalam: 4,
        totalMasuk: 10,
        totalKeluar: 6,
        timestamp: new Date(),
        isSnapshot: true,
      }),
      setDoc(doc(db, "visitor_state", "minimarket-main"), {
        cameraId: "minimarket-main",
        jumlahDiDalam: 4,
        totalMasuk: 10,
        totalKeluar: 6,
      }),
      setDoc(doc(db, "activity_logs", "existing-log"), {
        actorUid: "admin-user",
        action: "camera.command.updated",
        description: "Perintah kamera diperbarui.",
        metadata: {cameraId: "minimarket-main"},
        createdAt: new Date(),
      }),
    ]);
  });
});

test("approved roles can read visitor activity and state", async () => {
  for (const uid of ["admin-user", "operator-user", "viewer-user"]) {
    const db = testEnv.authenticatedContext(uid).firestore();
    await assertSucceeds(
      getDoc(doc(db, "visitor_activity", "snapshot-1")),
    );
    await assertSucceeds(
      getDoc(doc(db, "visitor_state", "minimarket-main")),
    );
  }
});

test("anonymous and unknown-role users cannot read visitor data", async () => {
  const anonymousDb = testEnv.unauthenticatedContext().firestore();
  const unknownDb = testEnv.authenticatedContext("unknown-user").firestore();

  await assertFails(
    getDoc(doc(anonymousDb, "visitor_activity", "snapshot-1")),
  );
  await assertFails(
    getDoc(doc(unknownDb, "visitor_state", "minimarket-main")),
  );
});

test("users can read only their own role document", async () => {
  const adminDb = testEnv.authenticatedContext("admin-user").firestore();

  await assertSucceeds(getDoc(doc(adminDb, "users", "admin-user")));
  await assertFails(getDoc(doc(adminDb, "users", "operator-user")));
  await assertFails(getDocs(collection(adminDb, "users")));
});

test("client users cannot write visitor statistics, even as admin", async () => {
  const adminDb = testEnv.authenticatedContext("admin-user").firestore();

  await assertFails(
    setDoc(doc(adminDb, "visitor_activity", "forged"), {
      jumlahDiDalam: 999,
      timestamp: serverTimestamp(),
    }),
  );
  await assertFails(
    setDoc(doc(adminDb, "visitor_state", "minimarket-main"), {
      jumlahDiDalam: 999,
    }),
  );
});

test("only administrators can read activity logs", async () => {
  const adminDb = testEnv.authenticatedContext("admin-user").firestore();
  const operatorDb = testEnv.authenticatedContext("operator-user").firestore();
  const viewerDb = testEnv.authenticatedContext("viewer-user").firestore();

  await assertSucceeds(getDocs(collection(adminDb, "activity_logs")));
  await assertFails(getDocs(collection(operatorDb, "activity_logs")));
  await assertFails(getDocs(collection(viewerDb, "activity_logs")));
});

test("admin and operator can append valid activity logs", async () => {
  for (const uid of ["admin-user", "operator-user"]) {
    const db = testEnv.authenticatedContext(uid).firestore();
    await assertSucceeds(
      setDoc(doc(db, "activity_logs", `log-${uid}`), {
        actorUid: uid,
        actorEmail: `${uid}@example.com`,
        action: "camera.command.updated",
        description: "Status kamera diperbarui.",
        metadata: {
          cameraId: "minimarket-main",
          cameraEnabled: true,
        },
        createdAt: serverTimestamp(),
      }),
    );
  }
});

test("activity log validation rejects spoofed actors and extra fields", async () => {
  const operatorDb = testEnv.authenticatedContext("operator-user").firestore();

  await assertFails(
    setDoc(doc(operatorDb, "activity_logs", "spoofed"), {
      actorUid: "admin-user",
      action: "camera.command.updated",
      description: "Spoofed actor.",
      metadata: {},
      createdAt: serverTimestamp(),
    }),
  );
  await assertFails(
    setDoc(doc(operatorDb, "activity_logs", "extra-field"), {
      actorUid: "operator-user",
      action: "camera.command.updated",
      description: "Unexpected field.",
      metadata: {cameraId: "minimarket-main"},
      createdAt: serverTimestamp(),
      privileged: true,
    }),
  );
});

test("only admin and operator can write valid camera commands", async () => {
  for (const uid of ["admin-user", "operator-user"]) {
    const db = testEnv.authenticatedContext(uid).firestore();
    await assertSucceeds(
      setDoc(doc(db, "visitor_commands", "minimarket-main"), {
        cameraEnabled: true,
        maxCapacity: 40,
        updatedAt: serverTimestamp(),
      }),
    );
  }

  const viewerDb = testEnv.authenticatedContext("viewer-user").firestore();
  await assertFails(
    setDoc(doc(viewerDb, "visitor_commands", "minimarket-main"), {
      cameraEnabled: false,
      updatedAt: serverTimestamp(),
    }),
  );
});

test("camera command validation rejects invalid fields and camera IDs", async () => {
  const adminDb = testEnv.authenticatedContext("admin-user").firestore();

  await assertFails(
    setDoc(doc(adminDb, "visitor_commands", "minimarket-main"), {
      maxCapacity: 0,
      updatedAt: serverTimestamp(),
    }),
  );
  await assertFails(
    setDoc(doc(adminDb, "visitor_commands", "another-camera"), {
      cameraEnabled: false,
      updatedAt: serverTimestamp(),
    }),
  );
  await assertFails(
    setDoc(doc(adminDb, "visitor_commands", "minimarket-main"), {
      cameraEnabled: true,
      serviceAccountKey: "not-allowed",
      updatedAt: serverTimestamp(),
    }),
  );
});
