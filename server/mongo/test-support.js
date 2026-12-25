"use strict";
// Shared by the database-backed tests. They run only when
// ZLUDO_TEST_MONGODB_URI points at a MongoDB whose database name ends in
// "_test", so a test can never touch real data.
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { connectMongo } = require("./db");
const { ensureSchema } = require("./schema");
const { seedReferenceData } = require("./seed");
const { createDiskStorage } = require("./media-storage");
const { createMedia } = require("./media");

const testUri = process.env.ZLUDO_TEST_MONGODB_URI;
const testDbName = process.env.ZLUDO_TEST_MONGODB_DB ?? "zludo_test";

async function openTestDatabase({ now } = {}) {
  if (!testUri) return null;
  if (!testDbName.endsWith("_test")) {
    throw new Error("The test database name must end in _test.");
  }
  const connection = await connectMongo({ uri: testUri, dbName: testDbName, appName: "zludo-test" });
  await ensureSchema(connection.db);
  await seedReferenceData(connection.db);
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "zludo-media-"));
  const storage = createDiskStorage(dir);
  const media = createMedia({ ...connection, storage, now });
  return {
    ...connection,
    media,
    storage,
    mediaDir: dir,
    async close() {
      fs.rmSync(dir, { recursive: true, force: true });
      await connection.close();
    },
  };
}

module.exports = { openTestDatabase, testUri };
