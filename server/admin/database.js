"use strict";
// Opens the primary database (MongoDB) and the media store from the environment.
// Returns null when MONGODB_URI is not set, which selects the in-memory mode.
const { connectMongo } = require("../mongo/db");
const { ensureSchema } = require("../mongo/schema");
const { seedReferenceData } = require("../mongo/seed");
const { createDiskStorage } = require("../mongo/media-storage");
const { createMedia } = require("../mongo/media");

async function openDatabase(env = process.env, { now } = {}) {
  if (!env.MONGODB_URI) return null;
  const production = env.NODE_ENV === "production";
  if (production && !env.ADMIN_ENCRYPTION_KEY) {
    throw new Error("ADMIN_ENCRYPTION_KEY is required in production.");
  }
  if (production && !env.MEDIA_DIR) {
    throw new Error("MEDIA_DIR (object storage) is required in production.");
  }
  const connection = await connectMongo({
    uri: env.MONGODB_URI,
    dbName: env.MONGODB_DB ?? "zludo",
  });
  const storage = createDiskStorage(env.MEDIA_DIR ?? "./data/media");
  const media = createMedia({ ...connection, storage, now });
  return { ...connection, media, storage };
}

// Creates collections, validators and indexes, and the reference data. Safe to repeat.
async function prepareDatabase(db) {
  await ensureSchema(db);
  await seedReferenceData(db);
}

module.exports = { openDatabase, prepareDatabase };
