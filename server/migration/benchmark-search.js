"use strict";
// Measures worker-search latency on a throwaway MongoDB database (name must end
// in _test). It loads synthetic workers, runs the real store query, and prints
// percentiles plus the winning query plan. Nothing here touches real data.
//
//   ZLUDO_BENCH_MONGODB_URI=... node migration/benchmark-search.js [workers=50000] [queries=300]
const crypto = require("node:crypto");
const { connectMongo } = require("../mongo/db");
const { ensureSchema } = require("../mongo/schema");
const { seedReferenceData } = require("../mongo/seed");
const { createMongoStore } = require("../mobile/store-mongo");

async function main() {
  const uri = process.env.ZLUDO_BENCH_MONGODB_URI;
  const dbName = process.env.ZLUDO_BENCH_MONGODB_DB ?? "zludo_migration_test";
  if (!uri || !dbName.endsWith("_test")) throw new Error("Set ZLUDO_BENCH_MONGODB_URI and use a *_test database.");
  const total = Number(process.argv[2] ?? 50000);
  const queries = Number(process.argv[3] ?? 300);
  const { client, db, close } = await connectMongo({ uri, dbName, appName: "zludo-bench" });
  try {
    await db.dropDatabase();
    await ensureSchema(db);
    await seedReferenceData(db);
    const skills = (await db.collection("skills").find().toArray()).map((s) => s._id);
    const now = new Date();
    const users = [];
    const workers = [];
    for (let i = 1; i <= total; i += 1) {
      const id = crypto.randomUUID();
      // Spread over roughly southern India so density is realistic, not one point.
      const lat = 8 + Math.random() * 12;
      const lng = 74 + Math.random() * 8;
      users.push({
        _id: id, phone: `+91${String(9_000_000_000 + i)}`, role: "worker", display_name: `W${i}`,
        language: "en", status: "active", created_at: now, updated_at: now,
      });
      workers.push({
        _id: i, user_id: id, available: Math.random() < 0.7, allow_contact: true, listed: true,
        location: { type: "Point", coordinates: [lng, lat] },
        skills: [skills[i % skills.length], skills[(i * 7) % skills.length]], updated_at: now,
      });
    }
    for (let i = 0; i < total; i += 5000) {
      await db.collection("mobile_users").insertMany(users.slice(i, i + 5000));
      await db.collection("workers").insertMany(workers.slice(i, i + 5000));
    }
    const store = createMongoStore({ client, db });
    const times = [];
    let results = 0;
    for (let q = 0; q < queries; q += 1) {
      const origin = { lat: 8 + Math.random() * 12, lng: 74 + Math.random() * 8 };
      const started = process.hrtime.bigint();
      const found = await store.searchWorkers({ skillIds: [skills[q % skills.length]], origin, radiusKm: 25, offset: 0, limit: 20 });
      times.push(Number(process.hrtime.bigint() - started) / 1e6);
      results += found.workers.length;
    }
    times.sort((a, b) => a - b);
    const pct = (p) => times[Math.min(times.length - 1, Math.floor((p / 100) * times.length))].toFixed(1);
    const plan = await db.collection("workers").find({ location: { $nearSphere: { $geometry: { type: "Point", coordinates: [77, 13] }, $maxDistance: 25000 } }, listed: true, available: true }).explain("executionStats");
    const stages = JSON.stringify(plan.queryPlanner.winningPlan);
    console.log(JSON.stringify({
      workers: total, queries, avgResultsPerQuery: +(results / queries).toFixed(1),
      ms: { p50: pct(50), p95: pct(95), p99: pct(99), max: times.at(-1).toFixed(1) },
      usesGeoIndex: /GEO_NEAR_2DSPHERE|2dsphere/.test(stages),
      docsExamined: plan.executionStats.totalDocsExamined, keysExamined: plan.executionStats.totalKeysExamined,
    }, null, 2));
  } finally {
    await close();
  }
}

main().catch((error) => {
  console.error(error.message);
  process.exitCode = 1;
});
