// One-shot setup run by the mongo-init service with the root account.
// It is safe to run repeatedly: it initiates the replica set once, and it
// creates or refreshes the least-privilege application role and user.
//
// The API never uses the root account. Its role can read and write every
// collection, but cannot update or delete audit events (they are append-only).
const appUser = process.env.MONGO_APP_USER;
const appPassword = process.env.MONGO_APP_PASSWORD;
const databases = (process.env.MONGO_DATABASES || "zludo").split(",");
if (!appUser || !appPassword) throw new Error("MONGO_APP_USER and MONGO_APP_PASSWORD are required");

try {
  rs.status();
} catch (e) {
  rs.initiate({ _id: "rs0", members: [{ _id: 0, host: "mongo:27017" }] });
}
for (let i = 0; i < 60; i++) {
  if (db.hello().isWritablePrimary) break;
  sleep(1000);
}

// Keep in sync with COLLECTIONS in server/mongo/schema.js (a test compares them).
const collections = [
  "counters", "admin_users", "admin_sessions", "admin_mfa_challenges", "admin_auth_throttles",
  "skills", "subscription_plans", "mobile_users", "mobile_otp_challenges", "mobile_sessions",
  "workers", "businesses", "purchases", "subscriptions", "contact_events", "account_deletions",
  "media_assets", "migration_runs", "payment_events", "refunds", "plan_versions", "notifications",
];
const auditCollections = ["admin_audit_events", "billing_audit_logs"];
const dataActions = ["find", "insert", "update", "remove"];
const schemaActions = [
  "createCollection", "createIndex", "dropIndex", "collMod", "listIndexes", "listCollections",
];

const privileges = [];
for (const name of databases) {
  for (const collection of collections) {
    privileges.push({
      resource: { db: name, collection },
      actions: [...dataActions, ...schemaActions],
    });
  }
  // Database level: needed to list collections (to create or update the missing ones).
  privileges.push({ resource: { db: name, collection: "" }, actions: ["listCollections"] });
  for (const auditCollection of auditCollections) {
    privileges.push({
      resource: { db: name, collection: auditCollection },
      actions: ["find", "insert", ...schemaActions],
    });
  }
  if (name.endsWith("_test")) {
    privileges.push({
      resource: { db: name, collection: "" },
      actions: ["dropDatabase", "dropCollection"],
    });
  }
}

const admin = db.getSiblingDB("admin");
if (admin.getRole("zludoApp")) admin.updateRole("zludoApp", { privileges, roles: [] });
else admin.createRole({ role: "zludoApp", privileges, roles: [] });
if (admin.getUser(appUser)) {
  admin.updateUser(appUser, { pwd: appPassword, roles: [{ role: "zludoApp", db: "admin" }] });
} else {
  admin.createUser({ user: appUser, pwd: appPassword, roles: [{ role: "zludoApp", db: "admin" }] });
}
print("mongo-init: replica set ready, role and user ensured for " + databases.join(", "));
