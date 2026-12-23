import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { after, before, beforeEach, test } from "node:test";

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
const rules = await readFile(
  new URL("../firestore.rules", import.meta.url),
  "utf8",
);

let testEnvironment;

before(async () => {
  testEnvironment = await initializeTestEnvironment({
    projectId,
    firestore: {
      host: "127.0.0.1",
      port: 8080,
      rules,
    },
  });
});

after(async () => {
  await testEnvironment?.cleanup();
});

beforeEach(async () => {
  await testEnvironment.clearFirestore();
  await testEnvironment.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    await Promise.all([
      setDoc(doc(db, "users/admin-1"), {
        role: "admin",
        disabled: false,
      }),
      setDoc(doc(db, "users/operator-1"), {
        role: "operator",
        disabled: false,
      }),
      setDoc(doc(db, "users/viewer-1"), {
        role: "viewer",
        disabled: false,
      }),
      setDoc(doc(db, "users/disabled-admin"), {
        role: "admin",
        disabled: true,
      }),
      setDoc(doc(db, "visitor_activity/current_minimarket-main"), {
        cameraId: "minimarket-main",
        jumlahDiDalam: 4,
        timestamp: new Date(),
      }),
      setDoc(doc(db, "visitor_state/minimarket-main"), {
        cameraId: "minimarket-main",
        jumlahDiDalam: 4,
      }),
    ]);
  });
});

test("users can read only their own role document", async () => {
  const adminDb = testEnvironment.authenticatedContext("admin-1").firestore();

  await assertSucceeds(getDoc(doc(adminDb, "users/admin-1")));
  await assertFails(getDoc(doc(adminDb, "users/operator-1")));
  await assertFails(getDocs(collection(adminDb, "users")));
  await assertFails(
    setDoc(doc(adminDb, "users/admin-1"), { role: "viewer" }),
  );
});

test("approved roles can read visitor statistics but cannot write them", async () => {
  for (const uid of ["admin-1", "operator-1", "viewer-1"]) {
    const db = testEnvironment.authenticatedContext(uid).firestore();

    await assertSucceeds(
      getDoc(doc(db, "visitor_activity/current_minimarket-main")),
    );
    await assertSucceeds(
      getDoc(doc(db, "visitor_state/minimarket-main")),
    );
    await assertFails(
      setDoc(doc(db, "visitor_activity/forged"), {
        jumlahDiDalam: 999,
      }),
    );
    await assertFails(
      setDoc(doc(db, "visitor_state/minimarket-main"), {
        jumlahDiDalam: 999,
      }),
    );
  }
});

test("disabled accounts cannot read protected visitor data", async () => {
  const disabledDb = testEnvironment
    .authenticatedContext("disabled-admin")
    .firestore();

  await assertFails(
    getDoc(doc(disabledDb, "visitor_activity/current_minimarket-main")),
  );
});

test("admin and operator can send valid camera commands", async () => {
  for (const uid of ["admin-1", "operator-1"]) {
    const db = testEnvironment.authenticatedContext(uid).firestore();

    await assertSucceeds(
      setDoc(doc(db, "visitor_commands/minimarket-main"), {
        cameraEnabled: false,
        maxCapacity: 50,
        updatedAt: serverTimestamp(),
      }, { merge: true }),
    );
  }
});

test("admin can request a full daily statistics reset and cannot forge its acknowledgement", async () => {
  const adminDb = testEnvironment.authenticatedContext("admin-1").firestore();
  const commandRef = doc(adminDb, "visitor_commands/minimarket-main");

  await assertSucceeds(
    setDoc(commandRef, {
      resetStatisticsAt: Date.now(),
      resetStatisticsRequestId: "reset-request-1",
      updatedAt: serverTimestamp(),
    }, { merge: true }),
  );

  // Simulate the trusted Python process acknowledging a completed reset.
  await testEnvironment.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), "visitor_commands/minimarket-main"), {
      resetStatisticsAckId: "reset-request-1",
      resetStatisticsAckAt: Date.now(),
    }, { merge: true });
  });

  // A later reset request remains writable even when trusted acknowledgement
  // fields already exist on the command document.
  await assertSucceeds(
    setDoc(commandRef, {
      resetStatisticsAt: Date.now(),
      resetStatisticsRequestId: "reset-request-2",
      updatedAt: serverTimestamp(),
    }, { merge: true }),
  );

  await assertFails(
    setDoc(commandRef, {
      resetStatisticsAckId: "forged-acknowledgement",
      updatedAt: serverTimestamp(),
    }, { merge: true }),
  );
});

test("legacy command documents remain updatable after reset support is added", async () => {
  await testEnvironment.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), "visitor_commands/minimarket-main"), {
      resetStatisticsAt: Date.now(),
      updatedAt: new Date(),
    });
  });

  const adminDb = testEnvironment.authenticatedContext("admin-1").firestore();
  await assertSucceeds(
    setDoc(doc(adminDb, "visitor_commands/minimarket-main"), {
      maxCapacity: 55,
      updatedAt: serverTimestamp(),
    }, { merge: true }),
  );
});

test("viewer and malformed camera commands are rejected", async () => {
  const viewerDb = testEnvironment
    .authenticatedContext("viewer-1")
    .firestore();
  const adminDb = testEnvironment
    .authenticatedContext("admin-1")
    .firestore();

  await assertFails(
    setDoc(doc(viewerDb, "visitor_commands/minimarket-main"), {
      cameraEnabled: false,
      updatedAt: serverTimestamp(),
    }, { merge: true }),
  );

  await assertFails(
    setDoc(doc(adminDb, "visitor_commands/minimarket-main"), {
      cameraEnabled: false,
      privilegedField: true,
      updatedAt: serverTimestamp(),
    }, { merge: true }),
  );

  await assertFails(
    setDoc(doc(adminDb, "visitor_commands/other-camera"), {
      cameraEnabled: false,
      updatedAt: serverTimestamp(),
    }),
  );
});

test("operator can append valid activity logs but cannot read them", async () => {
  const operatorDb = testEnvironment
    .authenticatedContext("operator-1")
    .firestore();
  const adminDb = testEnvironment
    .authenticatedContext("admin-1")
    .firestore();

  await assertSucceeds(
    setDoc(doc(operatorDb, "activity_logs/operator-entry"), {
      actorUid: "operator-1",
      action: "camera.command.updated",
      description: "Kamera dimatikan dari aplikasi.",
      metadata: {
        cameraId: "minimarket-main",
        cameraEnabled: false,
      },
      createdAt: serverTimestamp(),
    }),
  );

  await assertSucceeds(
    setDoc(doc(operatorDb, "activity_logs/statistics-reset"), {
      actorUid: "operator-1",
      action: "visitor.statistics.reset",
      description: "Admin meminta reset statistik pengunjung hari ini.",
      metadata: { cameraId: "minimarket-main" },
      createdAt: serverTimestamp(),
    }),
  );

  await assertFails(
    getDoc(doc(operatorDb, "activity_logs/operator-entry")),
  );
  await assertSucceeds(
    getDoc(doc(adminDb, "activity_logs/operator-entry")),
  );
});

test("activity log writes with forged actor or unsupported actions fail", async () => {
  const operatorDb = testEnvironment
    .authenticatedContext("operator-1")
    .firestore();

  await assertFails(
    setDoc(doc(operatorDb, "activity_logs/forged-actor"), {
      actorUid: "admin-1",
      action: "camera.command.updated",
      description: "Forged actor.",
      metadata: {},
      createdAt: serverTimestamp(),
    }),
  );

  await assertFails(
    setDoc(doc(operatorDb, "activity_logs/unsupported-action"), {
      actorUid: "operator-1",
      action: "user.deleted",
      description: "Unsupported client action.",
      metadata: {},
      createdAt: serverTimestamp(),
    }),
  );
});

test("unknown collections remain denied by default", async () => {
  const adminDb = testEnvironment.authenticatedContext("admin-1").firestore();

  await assertFails(
    getDoc(doc(adminDb, "unlisted_collection/document")),
  );
  await assertFails(
    setDoc(doc(adminDb, "unlisted_collection/document"), { value: true }),
  );
});
