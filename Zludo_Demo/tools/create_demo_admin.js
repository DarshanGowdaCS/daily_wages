"use strict";
// Creates the demo administrator in the demo database (non-interactive variant of
// admin/create-admin.js). Run inside the demo-api container with DEMO_ADMIN_* set.
const crypto = require("node:crypto");
const { openDatabase, prepareDatabase } = require(process.cwd() + "/admin/database");
const { encryptMfaSecret, encryptionKey, hashPassword, newMfaSecret } = require(process.cwd() + "/admin/security");
const { permissionsFor } = require(process.cwd() + "/admin/permissions");

(async () => {
  const database = await openDatabase();
  try {
    await prepareDatabase(database.db);
    const secret = newMfaSecret();
    const now = new Date();
    await database.db.collection("admin_users").insertOne({
      _id: crypto.randomUUID(),
      email: process.env.DEMO_ADMIN_EMAIL,
      display_name: "Demo Administrator",
      role: "super_admin",
      permissions: permissionsFor("super_admin"),
      password_hash: await hashPassword(process.env.DEMO_ADMIN_PASSWORD),
      mfa_secret_encrypted: encryptMfaSecret(secret, encryptionKey()),
      is_active: true,
      failed_login_count: 0,
      locked_until: null,
      last_login_at: null,
      created_at: now,
      updated_at: now,
    });
    console.log(`DEMO_ADMIN_MFA_SECRET=${secret}`);
  } finally {
    await database.close();
  }
})().catch((e) => {
  console.error(e.message);
  process.exitCode = 1;
});
