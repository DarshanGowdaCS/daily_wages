"use strict";
// Applies the MongoDB schema (collections, validators, indexes) and reference
// data. Idempotent; it never drops or rewrites existing documents.
const { openDatabase, prepareDatabase } = require("./database");

if (require.main === module) {
  (async () => {
    const database = await openDatabase();
    if (!database) throw new Error("MONGODB_URI is required.");
    try {
      await prepareDatabase(database.db);
      console.log("Zludo MongoDB schema and indexes are up to date.");
    } finally {
      await database.close();
    }
  })().catch((error) => {
    console.error("Database setup failed:", error.message);
    process.exitCode = 1;
  });
}

module.exports = { prepareDatabase };
