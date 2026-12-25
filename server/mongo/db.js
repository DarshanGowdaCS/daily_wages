"use strict";
// MongoDB connection, transactions and numeric id counters. The connection
// string comes from the environment only; it never reaches Flutter or Angular.
const { MongoClient } = require("mongodb");

async function connectMongo({ uri, dbName, appName = "zludo-api" }) {
  if (!uri) throw new Error("MONGODB_URI is required.");
  const client = new MongoClient(uri, {
    appName,
    maxPoolSize: Number(process.env.MONGODB_POOL_SIZE ?? 20),
    serverSelectionTimeoutMS: 10_000,
    retryWrites: true,
  });
  await client.connect();
  const db = client.db(dbName);
  return { client, db, close: () => client.close() };
}

// Runs work(session) in a transaction. The callback may run more than once when
// MongoDB reports a transient conflict, so it must not have side effects
// outside the database (send no SMS, write no files from inside it).
async function withTransaction(client, work) {
  const session = client.startSession();
  try {
    let result;
    await session.withTransaction(
      async () => {
        result = await work(session);
      },
      {
        readConcern: { level: "snapshot" },
        writeConcern: { w: "majority" },
        readPreference: "primary",
      },
    );
    return result;
  } finally {
    await session.endSession();
  }
}

// Numeric ids that the mobile API already exposes (worker id, subscription id)
// come from an atomic counter, so they stay integers and never repeat.
async function nextId(db, name) {
  const doc = await db
    .collection("counters")
    .findOneAndUpdate(
      { _id: name },
      { $inc: { seq: 1 } },
      { upsert: true, returnDocument: "after" },
    );
  return doc.seq;
}

// Moves a counter forward only (used after importing rows that carry ids).
async function raiseCounter(db, name, atLeast) {
  await db
    .collection("counters")
    .updateOne({ _id: name }, { $max: { seq: atLeast } }, { upsert: true });
}

const isDuplicateKey = (error) => error?.code === 11000;

module.exports = { connectMongo, withTransaction, nextId, raiseCounter, isDuplicateKey };
