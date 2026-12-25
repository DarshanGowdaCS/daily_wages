"use strict";
// Runs only when both a legacy PostgreSQL URL and a throwaway MongoDB URI are
// given. The PostgreSQL data lives in a temporary schema that the test drops;
// the MongoDB database name must end in "_test" and is emptied first.
const { test } = require("node:test");
const assert = require("node:assert/strict");
const crypto = require("node:crypto");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { Pool } = require("pg");
const { migrate } = require("../legacy-pg/migrate");
const { connectMongo } = require("../mongo/db");
const { ensureSchema } = require("../mongo/schema");
const { createDiskStorage } = require("../mongo/media-storage");
const { createMongoStore } = require("../mobile/store-mongo");
const { copy, validate } = require("./pg-to-mongo");

const pgUrl = process.env.ZLUDO_TEST_LEGACY_DATABASE_URL;
const mongoUri = process.env.ZLUDO_TEST_MIGRATION_MONGODB_URI;
const mongoDb = process.env.ZLUDO_TEST_MIGRATION_MONGODB_DB ?? "zludo_migration_test";

const haversineKm = (lat1, lng1, lat2, lng2) => {
  const rad = (d) => (d * Math.PI) / 180;
  const a =
    Math.sin(rad(lat2 - lat1) / 2) ** 2 +
    Math.cos(rad(lat1)) * Math.cos(rad(lat2)) * Math.sin(rad(lng2 - lng1) / 2) ** 2;
  return 6371 * 2 * Math.asin(Math.sqrt(Math.min(1, a)));
};

test(
  "PostgreSQL to MongoDB migration: copy, validate, repeat safely, preserve ids and images",
  { skip: !pgUrl || !mongoUri },
  async (t) => {
    assert.ok(mongoDb.endsWith("_test"));
    const schema = `mig_${crypto.randomBytes(4).toString("hex")}`;
    const admin = new Pool({ connectionString: pgUrl, max: 1 });
    await admin.query(`CREATE SCHEMA ${schema}`);
    const pool = new Pool({ connectionString: pgUrl, max: 2, options: `-c search_path=${schema}` });
    const mongo = await connectMongo({ uri: mongoUri, dbName: mongoDb, appName: "zludo-migration-test" });
    const { client, db } = mongo;
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), "zludo-mig-"));
    const storage = createDiskStorage(dir);
    t.after(async () => {
      await pool.end();
      await admin.query(`DROP SCHEMA ${schema} CASCADE`);
      await admin.end();
      fs.rmSync(dir, { recursive: true, force: true });
      await mongo.close();
    });

    await migrate(pool);
    await db.dropDatabase();
    await ensureSchema(db);

    // --- source data ---
    const adminId = crypto.randomUUID();
    await pool.query(
      `INSERT INTO admin_users(id,email,display_name,role,permissions,password_hash,mfa_secret_encrypted)
       VALUES($1,$2,'Mig Admin','super_admin','{skills.read,skills.write}','hash',$3)`,
      [adminId, `mig-${adminId}@example.test`, Buffer.from([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32])],
    );
    await pool.query(
      "INSERT INTO admin_audit_events(admin_id,actor_email,action,target_type,target_id,changes,correlation_id) VALUES($1,'a@example.test','skill.updated','skill','electrician','{\"x\":1}',$2)",
      [adminId, crypto.randomUUID()],
    );
    const workerUser = crypto.randomUUID();
    const bizUser = crypto.randomUUID();
    const goneUser = crypto.randomUUID();
    const lat = 12.9716;
    const lng = 77.5946;
    await pool.query(
      `INSERT INTO mobile_users(id,phone,role,display_name,language) VALUES
        ($1,'+919000000001','worker','Mig Worker','kn'),
        ($2,'+919000000002','business','Mig Business','hi')`,
      [workerUser, bizUser],
    );
    await pool.query(
      "INSERT INTO mobile_users(id,phone,role,display_name,status,deleted_at) VALUES($1,NULL,'worker','','deleted',now())",
      [goneUser],
    );
    const w = await pool.query(
      "INSERT INTO workers(user_id,available,allow_contact,listed,latitude,longitude) VALUES($1,true,true,true,$2,$3) RETURNING id",
      [workerUser, lat, lng],
    );
    const w2 = await pool.query("INSERT INTO workers(user_id,available) VALUES($1,false) RETURNING id", [goneUser]);
    await pool.query("INSERT INTO worker_skills(worker_id,skill_id) VALUES($1,'electrician'),($1,'plumber')", [w.rows[0].id]);
    await pool.query("INSERT INTO businesses(user_id,business_name,address) VALUES($1,'Mig Builders','Street 1')", [bizUser]);
    const purchase = crypto.randomUUID();
    await pool.query(
      `INSERT INTO purchases(id,business_id,plan_id,plan_name,duration_days,contact_limit,amount_inr,status,idempotency_key,created_at,settled_at,store_transaction_id)
       VALUES($1,$2,'monthly','Monthly',30,5,199,'paid','mig-key-0001',now(),now(),'GPA.mig.1')`,
      [purchase, bizUser],
    );
    const sub = await pool.query(
      `INSERT INTO subscriptions(business_id,purchase_id,plan_id,plan_name,price_inr,duration_days,contact_limit,starts_at,expires_at)
       VALUES($1,$2,'monthly','Monthly',199,30,5,now(),now()+interval '30 days') RETURNING id`,
      [bizUser, purchase],
    );
    await pool.query("INSERT INTO contact_events(subscription_id,worker_id) VALUES($1,$2)", [sub.rows[0].id, w.rows[0].id]);
    await pool.query(
      `INSERT INTO mobile_sessions(id,user_id,access_hash,refresh_hash,access_expires_at,refresh_expires_at) VALUES
        ($1,$3,$4,$5,now()+interval '1 hour',now()+interval '30 days'),
        ($2,$3,$6,$7,now()-interval '2 hours',now()-interval '1 hour')`,
      [crypto.randomUUID(), crypto.randomUUID(), workerUser, crypto.randomBytes(32).toString("hex"), crypto.randomBytes(32).toString("hex"), crypto.randomBytes(32).toString("hex"), crypto.randomBytes(32).toString("hex")],
    );
    const photoId = crypto.randomUUID();
    const photo = Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), crypto.randomBytes(2048)]);
    await pool.query("INSERT INTO mobile_photos(user_id,photo_id,mime,bytes) VALUES($1,$2,'image/jpeg',$3)", [workerUser, photoId, photo]);
    const skillImage = Buffer.concat([Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]), crypto.randomBytes(512)]);
    await pool.query("INSERT INTO skill_images(skill_id,mime,bytes) VALUES('electrician','image/png',$1)", [skillImage]);
    await pool.query(
      "INSERT INTO account_deletions(id,user_id,role,requested_at,completed_at) VALUES($1,$2,'worker',now(),now())",
      [crypto.randomUUID(), goneUser],
    );

    // --- copy and validate ---
    const first = await copy({ pool, db, storage });
    assert.equal(first.mobile_users.inserted, 3);
    assert.equal(first.mobile_sessions.read, 1, "the expired session is not carried over");
    const report = await validate({ pool, db, storage });
    assert.deepEqual(
      report.checks.filter((c) => !c.ok),
      [],
      "every check passes",
    );

    // ids, images, counts
    const workerDoc = await db.collection("workers").findOne({ _id: Number(w.rows[0].id) });
    assert.deepEqual(workerDoc.skills, ["electrician", "plumber"]);
    assert.deepEqual(workerDoc.location.coordinates, [lng, lat]);
    assert.equal((await db.collection("workers").findOne({ _id: Number(w2.rows[0].id) })).location, undefined);
    assert.equal((await db.collection("mobile_users").findOne({ _id: goneUser })).phone, undefined);
    assert.equal((await db.collection("subscriptions").findOne({ _id: Number(sub.rows[0].id) })).contacted_count, 1);
    assert.ok(await db.collection("contact_events").findOne({ _id: `${sub.rows[0].id}:${w.rows[0].id}` }));
    assert.equal((await db.collection("media_assets").findOne({ _id: photoId })).owner_id, workerUser, "photo id preserved");
    assert.deepEqual(await storage.get(photoId), photo);
    const skill = await db.collection("skills").findOne({ _id: "electrician" });
    assert.ok(skill.image_asset_id);
    assert.deepEqual(await storage.get(skill.image_asset_id), skillImage);
    assert.ok((await db.collection("counters").findOne({ _id: "workers" })).seq >= Number(w2.rows[0].id));
    assert.equal(await db.collection("admin_audit_events").countDocuments({ target_id: "electrician" }), 1);

    // The source is untouched.
    assert.equal((await pool.query("SELECT count(*)::int AS n FROM mobile_photos")).rows[0].n, 1);

    // Search results in MongoDB match the original great-circle distances.
    const store = createMongoStore({ client, db });
    const origin = { lat: lat + 0.01, lng: lng + 0.02 };
    const found = await store.searchWorkers({ skillIds: ["electrician"], origin, radiusKm: 10, offset: 0, limit: 10 });
    assert.equal(found.workers.length, 1);
    const expected = haversineKm(origin.lat, origin.lng, lat, lng);
    assert.ok(Math.abs(found.workers[0].distance - expected) < 0.01, `distance ${found.workers[0].distance} vs ${expected}`);

    // --- running again changes nothing, and never overwrites MongoDB data ---
    await db.collection("workers").updateOne({ _id: Number(w.rows[0].id) }, { $set: { available: false } });
    const second = await copy({ pool, db, storage });
    for (const [name, result] of Object.entries(second)) {
      assert.equal(result.inserted, 0, `${name}: nothing new to insert`);
    }
    assert.equal((await db.collection("workers").findOne({ _id: Number(w.rows[0].id) })).available, false);
    assert.equal(await db.collection("media_assets").countDocuments({}), 2, "no duplicate image references");
  },
);
