"use strict";
// One-off, repeatable copy of the legacy PostgreSQL data into MongoDB.
//
// Safety properties (see docs/MONGODB_MIGRATION.md):
//  - PostgreSQL is only read. Nothing in it is changed or deleted.
//  - MongoDB writes are "insert if missing" (a duplicate _id is skipped), so running the
//    script again never overwrites a document that already exists in MongoDB
//    (for example data created after cutover).
//  - Identifiers are preserved: uuids, numeric worker / subscription / audit
//    ids, and photo ids (so existing /photos/<id> links keep working).
//  - Images move out of the database into object storage; MongoDB keeps a
//    reference (media_assets).
//  - Short-lived rows (sign-in codes, MFA challenges, admin lockout counters,
//    expired or revoked sessions) are intentionally not copied.
//
// Usage (inside the api container, where both databases are reachable):
//   node migration/pg-to-mongo.js --dry-run     read PostgreSQL, report, write nothing
//   node migration/pg-to-mongo.js               copy, then validate
//   node migration/pg-to-mongo.js --validate    validate only
//   add --report /path/report.json to save the report
const fs = require("node:fs");
const crypto = require("node:crypto");
const { raiseCounter } = require("../mongo/db");

const BATCH = 500;
const num = (value) => (value == null ? value : Number(value));
const date = (value) => (value == null ? null : new Date(value));
// Same input, same id: re-running the migration never creates a second asset.
function stableUuid(seed) {
  const h = crypto.createHash("sha256").update(seed).digest("hex");
  return `${h.slice(0, 8)}-${h.slice(8, 12)}-4${h.slice(13, 16)}-a${h.slice(17, 20)}-${h.slice(20, 32)}`;
}
const without = (doc) => {
  // Optional fields are omitted rather than stored as null where the target
  // schema treats "absent" as meaningful (partial unique indexes).
  for (const key of Object.keys(doc)) if (doc[key] === undefined) delete doc[key];
  return doc;
};

// Each table: how to read it, how to turn a row into a document, and where it goes.
// Order matters only for the progress log; there are no cross-collection writes
// that depend on another collection being present first.
function plan({ pool, storage }) {
  async function* rows(sql, params = []) {
    for (let offset = 0; ; offset += BATCH) {
      const result = await pool.query(`${sql} LIMIT ${BATCH} OFFSET ${offset}`, params);
      if (!result.rows.length) return;
      yield* result.rows;
      if (result.rows.length < BATCH) return;
    }
  }

  const contactCounts = new Map();
  const workerSkills = new Map();
  async function preload() {
    const counts = await pool.query(
      "SELECT subscription_id, count(*)::int AS n FROM contact_events GROUP BY subscription_id",
    );
    for (const r of counts.rows) contactCounts.set(String(r.subscription_id), r.n);
    const skills = await pool.query(
      "SELECT worker_id, skill_id FROM worker_skills ORDER BY worker_id, skill_id",
    );
    for (const r of skills.rows) {
      const key = String(r.worker_id);
      if (!workerSkills.has(key)) workerSkills.set(key, []);
      workerSkills.get(key).push(r.skill_id);
    }
  }

  const tables = [
    {
      name: "admin_users",
      read: () => rows("SELECT * FROM admin_users ORDER BY id"),
      map: (r) => ({
        _id: r.id,
        email: r.email,
        display_name: r.display_name,
        role: r.role,
        permissions: r.permissions,
        password_hash: r.password_hash,
        mfa_secret_encrypted: r.mfa_secret_encrypted,
        is_active: r.is_active,
        failed_login_count: r.failed_login_count,
        locked_until: date(r.locked_until),
        last_login_at: date(r.last_login_at),
        created_at: date(r.created_at),
        updated_at: date(r.updated_at),
      }),
    },
    {
      name: "admin_sessions",
      read: () =>
        rows("SELECT * FROM admin_sessions WHERE revoked_at IS NULL AND expires_at > now() ORDER BY token_hash"),
      map: (r) => ({
        _id: r.token_hash.trim(),
        csrf_hash: r.csrf_hash.trim(),
        admin_id: r.admin_id,
        created_at: date(r.created_at),
        expires_at: date(r.expires_at),
        revoked_at: null,
      }),
    },
    {
      name: "skills",
      read: () =>
        rows(
          `SELECT s.*, i.mime AS image_mime, i.bytes AS image_bytes, i.updated_at AS image_updated_at
             FROM skills s LEFT JOIN skill_images i ON i.skill_id = s.id ORDER BY s.id`,
        ),
      map: async (r, ctx) => {
        let imageAssetId = null;
        if (r.image_bytes) {
          imageAssetId = stableUuid(`skill_image:${r.id}`);
          ctx.assets.push({
            _id: imageAssetId,
            owner_type: "skill_image",
            owner_id: r.id,
            mime: r.image_mime,
            size: r.image_bytes.length,
            storage_key: imageAssetId,
            created_at: date(r.image_updated_at),
            bytes: r.image_bytes,
          });
        }
        return {
          _id: r.id,
          names: r.names,
          category: r.category,
          display_order: r.display_order,
          is_active: r.is_active,
          mobile_supported: r.mobile_supported,
          image_asset_id: imageAssetId,
          image_updated_at: imageAssetId ? date(r.image_updated_at) : null,
          created_at: date(r.created_at),
          updated_at: date(r.updated_at),
        };
      },
    },
    {
      name: "subscription_plans",
      read: () => rows("SELECT * FROM subscription_plans ORDER BY id"),
      map: (r) => ({
        _id: r.id,
        name: r.name,
        price_inr: r.price_inr,
        duration_days: r.duration_days,
        contact_limit: r.contact_limit,
        benefits: r.benefits,
        recommended: r.recommended,
        is_active: r.is_active,
        display_order: r.display_order,
        created_at: date(r.created_at),
        updated_at: date(r.updated_at),
      }),
    },
    {
      name: "mobile_users",
      read: () => rows("SELECT * FROM mobile_users ORDER BY id"),
      map: (r) =>
        without({
          _id: r.id,
          phone: r.phone ?? undefined,
          role: r.role,
          display_name: r.display_name,
          language: r.language,
          status: r.status,
          created_at: date(r.created_at),
          updated_at: date(r.updated_at),
          last_login_at: date(r.last_login_at),
          deleted_at: date(r.deleted_at),
        }),
    },
    {
      name: "mobile_sessions",
      read: () =>
        rows(
          "SELECT * FROM mobile_sessions WHERE revoked_at IS NULL AND refresh_expires_at > now() ORDER BY id",
        ),
      map: (r) =>
        without({
          _id: r.id,
          user_id: r.user_id,
          access_hash: r.access_hash.trim(),
          refresh_hash: r.refresh_hash.trim(),
          previous_refresh_hash: r.previous_refresh_hash?.trim() ?? null,
          created_at: date(r.created_at),
          access_expires_at: date(r.access_expires_at),
          refresh_expires_at: date(r.refresh_expires_at),
          revoked_at: null,
        }),
    },
    {
      name: "workers",
      read: () => rows("SELECT * FROM workers ORDER BY id"),
      map: (r) =>
        without({
          _id: num(r.id),
          user_id: r.user_id,
          available: r.available,
          allow_contact: r.allow_contact,
          listed: r.listed,
          location:
            r.latitude != null && r.longitude != null
              ? { type: "Point", coordinates: [r.longitude, r.latitude] }
              : undefined,
          skills: workerSkills.get(String(r.id)) ?? [],
          updated_at: date(r.updated_at),
        }),
    },
    {
      name: "businesses",
      read: () => rows("SELECT * FROM businesses ORDER BY user_id"),
      map: (r) => ({
        _id: r.user_id,
        business_name: r.business_name,
        address: r.address,
        updated_at: date(r.updated_at),
      }),
    },
    {
      name: "purchases",
      read: () => rows("SELECT * FROM purchases ORDER BY id"),
      map: (r) =>
        without({
          _id: r.id,
          business_id: r.business_id,
          plan_id: r.plan_id,
          plan_name: r.plan_name,
          duration_days: r.duration_days,
          contact_limit: r.contact_limit,
          amount_inr: r.amount_inr,
          status: r.status,
          idempotency_key: r.idempotency_key,
          store_transaction_id: r.store_transaction_id ?? undefined,
          created_at: date(r.created_at),
          settled_at: date(r.settled_at),
        }),
    },
    {
      name: "subscriptions",
      read: () => rows("SELECT * FROM subscriptions ORDER BY id"),
      map: (r) =>
        without({
          _id: num(r.id),
          business_id: r.business_id,
          purchase_id: r.purchase_id ?? undefined,
          plan_id: r.plan_id,
          plan_name: r.plan_name,
          price_inr: r.price_inr,
          duration_days: r.duration_days,
          contact_limit: r.contact_limit,
          // The legacy store counted contact rows; the new one keeps the count.
          contacted_count: contactCounts.get(String(r.id)) ?? 0,
          starts_at: date(r.starts_at),
          expires_at: date(r.expires_at),
          cancelled_at: date(r.cancelled_at),
          created_at: date(r.created_at),
        }),
    },
    {
      name: "contact_events",
      read: () => rows("SELECT * FROM contact_events ORDER BY subscription_id, worker_id"),
      map: (r) => ({
        _id: `${r.subscription_id}:${r.worker_id}`,
        subscription_id: num(r.subscription_id),
        worker_id: num(r.worker_id),
        first_contacted_at: date(r.first_contacted_at),
      }),
    },
    {
      name: "account_deletions",
      read: () => rows("SELECT * FROM account_deletions ORDER BY id"),
      map: (r) => ({
        _id: r.id,
        user_id: r.user_id,
        role: r.role,
        requested_at: date(r.requested_at),
        completed_at: date(r.completed_at),
      }),
    },
    {
      // Profile photos keep their public id, so existing links stay valid.
      name: "media_assets",
      read: () => rows("SELECT * FROM mobile_photos ORDER BY user_id"),
      map: (r, ctx) => {
        ctx.assets.push({
          _id: r.photo_id,
          owner_type: "user_photo",
          owner_id: r.user_id,
          mime: r.mime,
          size: r.bytes.length,
          storage_key: r.photo_id,
          created_at: date(r.updated_at),
          bytes: r.bytes,
        });
        return null; // the reference is written through the asset path
      },
    },
    {
      name: "admin_audit_events",
      read: () => rows("SELECT * FROM admin_audit_events ORDER BY id"),
      map: (r) => ({
        _id: num(r.id),
        admin_id: r.admin_id ?? null,
        actor_email: r.actor_email,
        action: r.action,
        target_type: r.target_type,
        target_id: r.target_id,
        changes: r.changes,
        correlation_id: r.correlation_id,
        occurred_at: date(r.occurred_at),
      }),
    },
  ];
  return { tables, preload };
}

// Counts the rows that will be migrated (some tables are filtered).
const SOURCE_COUNT_SQL = {
  admin_users: "SELECT count(*)::int AS n FROM admin_users",
  admin_sessions: "SELECT count(*)::int AS n FROM admin_sessions WHERE revoked_at IS NULL AND expires_at > now()",
  skills: "SELECT count(*)::int AS n FROM skills",
  subscription_plans: "SELECT count(*)::int AS n FROM subscription_plans",
  mobile_users: "SELECT count(*)::int AS n FROM mobile_users",
  mobile_sessions:
    "SELECT count(*)::int AS n FROM mobile_sessions WHERE revoked_at IS NULL AND refresh_expires_at > now()",
  workers: "SELECT count(*)::int AS n FROM workers",
  businesses: "SELECT count(*)::int AS n FROM businesses",
  purchases: "SELECT count(*)::int AS n FROM purchases",
  subscriptions: "SELECT count(*)::int AS n FROM subscriptions",
  contact_events: "SELECT count(*)::int AS n FROM contact_events",
  account_deletions: "SELECT count(*)::int AS n FROM account_deletions",
  media_assets: "SELECT count(*)::int AS n FROM mobile_photos",
  admin_audit_events: "SELECT count(*)::int AS n FROM admin_audit_events",
};

// Insert only what is missing. Plain inserts (not upserts) so the append-only
// audit collection, which the application role cannot update, works too; a
// duplicate _id means "already migrated" and is skipped, never overwritten.
async function flush(collection, docs) {
  if (!docs.length) return 0;
  try {
    const result = await collection.insertMany(docs, { ordered: false });
    return result.insertedCount;
  } catch (error) {
    const errors = [error.writeErrors ?? []].flat();
    if (error.name === "MongoBulkWriteError" && errors.length && errors.every((e) => e.code === 11000)) {
      return error.insertedCount ?? docs.length - errors.length;
    }
    throw error;
  }
}

async function copy({ pool, db, storage, log = () => {} }) {
  const { tables, preload } = plan({ pool, storage });
  await preload();
  const summary = {};
  for (const table of tables) {
    const ctx = { assets: [] };
    const target = db.collection(table.name);
    let read = 0;
    let inserted = 0;
    let pending = [];
    const drainAssets = async () => {
      // Skill images and photos: bytes to storage first, then the reference.
      const assetDocs = [];
      for (const asset of ctx.assets) {
        const { bytes, ...doc } = asset;
        if (!bytes || !doc._id) continue;
        if (!(await storage.get(doc.storage_key))) await storage.put(doc.storage_key, bytes);
        assetDocs.push(doc);
      }
      ctx.assets = [];
      return assetDocs;
    };
    for await (const row of table.read()) {
      read += 1;
      const doc = await table.map(row, ctx);
      if (doc) pending.push(doc);
      if (pending.length >= BATCH || ctx.assets.length >= 50) {
        const assetDocs = await drainAssets();
        // Skills may point at a new asset id; only reference it if the asset
        // row is written, so write assets first.
        inserted += await flush(db.collection("media_assets"), assetDocs).then((n) =>
          table.name === "media_assets" ? n : 0,
        );
        inserted += await flush(target, pending);
        pending = [];
      }
    }
    const assetDocs = await drainAssets();
    inserted += await flush(db.collection("media_assets"), assetDocs).then((n) =>
      table.name === "media_assets" ? n : 0,
    );
    inserted += await flush(target, pending);
    summary[table.name] = { read, inserted, alreadyPresent: read - inserted };
    log(`${table.name}: read ${read}, inserted ${inserted}, already present ${read - inserted}`);
  }

  // Counters must be at least the largest imported id so new ids never repeat.
  for (const [counter, sql] of [
    ["workers", "SELECT COALESCE(max(id), 0) AS m FROM workers"],
    ["subscriptions", "SELECT COALESCE(max(id), 0) AS m FROM subscriptions"],
    ["admin_audit_events", "SELECT COALESCE(max(id), 0) AS m FROM admin_audit_events"],
  ]) {
    const max = Number((await pool.query(sql)).rows[0].m);
    await raiseCounter(db, counter, max);
  }
  return summary;
}

// Compares the source with MongoDB: row counts, every migrated document field
// by field, relationships, and image bytes. Returns { ok, checks[] }.
async function validate({ pool, db, storage }) {
  const checks = [];
  const add = (name, ok, detail = "") => checks.push({ name, ok, detail });
  const { tables, preload } = plan({ pool, storage });
  await preload();

  for (const table of tables) {
    const sourceCount = (await pool.query(SOURCE_COUNT_SQL[table.name])).rows[0].n;
    const targetCollection = db.collection(table.name);
    const ids = [];
    let mismatched = 0;
    let missing = 0;
    const ctx = { assets: [] };
    const examples = [];
    for await (const row of table.read()) {
      let expected = await table.map(row, ctx);
      if (table.name === "media_assets") {
        expected = (({ bytes, ...rest }) => rest)(ctx.assets.pop());
      }
      ctx.assets = [];
      if (!expected) continue;
      ids.push(expected._id);
      const actual = await targetCollection.findOne({ _id: expected._id });
      if (!actual) {
        missing += 1;
        if (examples.length < 3) examples.push(`missing ${expected._id}`);
        continue;
      }
      for (const [key, value] of Object.entries(expected)) {
        if (!sameValue(value, actual[key])) {
          mismatched += 1;
          if (examples.length < 3) examples.push(`${expected._id}.${key}`);
          break;
        }
      }
    }
    add(
      `${table.name}: every source row present with identical values`,
      missing === 0 && mismatched === 0,
      `source ${sourceCount}, missing ${missing}, different ${mismatched}${examples.length ? ` (${examples.join(", ")})` : ""}`,
    );
    const inTarget = await targetCollection.countDocuments({ _id: { $in: ids } });
    add(`${table.name}: count match`, inTarget === sourceCount, `source ${sourceCount}, mongo ${inTarget}`);
  }

  // Relationships.
  const orphan = async (collection, field, parent, label) => {
    const result = await db
      .collection(collection)
      .aggregate([
        { $lookup: { from: parent, localField: field, foreignField: "_id", as: "p" } },
        { $match: { p: { $size: 0 } } },
        { $count: "n" },
      ])
      .toArray();
    const n = result[0]?.n ?? 0;
    add(`relationship: ${label}`, n === 0, `${n} orphan(s)`);
  };
  await orphan("workers", "user_id", "mobile_users", "workers.user_id -> mobile_users");
  await orphan("businesses", "_id", "mobile_users", "businesses -> mobile_users");
  await orphan("purchases", "business_id", "mobile_users", "purchases.business_id -> mobile_users");
  await orphan("subscriptions", "business_id", "mobile_users", "subscriptions.business_id -> mobile_users");
  await orphan("contact_events", "subscription_id", "subscriptions", "contact_events.subscription_id -> subscriptions");
  await orphan("contact_events", "worker_id", "workers", "contact_events.worker_id -> workers");
  await orphan("mobile_sessions", "user_id", "mobile_users", "mobile_sessions.user_id -> mobile_users");
  await orphan("admin_sessions", "admin_id", "admin_users", "admin_sessions.admin_id -> admin_users");
  const skillIds = new Set((await db.collection("skills").find({}, { projection: { _id: 1 } }).toArray()).map((s) => s._id));
  const badSkills = await db.collection("workers").find({ skills: { $elemMatch: { $nin: [...skillIds] } } }).limit(1).toArray();
  add("relationship: worker skills exist in skills", badSkills.length === 0);

  // Images: every referenced asset exists in storage with the same bytes.
  let imageProblems = 0;
  let imageCount = 0;
  const photoRows = await pool.query("SELECT photo_id, bytes FROM mobile_photos");
  for (const r of photoRows.rows) {
    imageCount += 1;
    const stored = await storage.get(r.photo_id);
    if (!stored || !stored.equals(r.bytes)) imageProblems += 1;
  }
  const skillImages = await pool.query("SELECT skill_id, bytes FROM skill_images");
  for (const r of skillImages.rows) {
    imageCount += 1;
    const skill = await db.collection("skills").findOne({ _id: r.skill_id });
    const asset = skill?.image_asset_id ? await db.collection("media_assets").findOne({ _id: skill.image_asset_id }) : null;
    const stored = asset ? await storage.get(asset.storage_key) : null;
    if (!stored || !stored.equals(r.bytes)) imageProblems += 1;
  }
  add("images: bytes in object storage equal the source", imageProblems === 0, `${imageCount} image(s), ${imageProblems} problem(s)`);

  // Counters.
  for (const [counter, sql] of [
    ["workers", "SELECT COALESCE(max(id), 0) AS m FROM workers"],
    ["subscriptions", "SELECT COALESCE(max(id), 0) AS m FROM subscriptions"],
    ["admin_audit_events", "SELECT COALESCE(max(id), 0) AS m FROM admin_audit_events"],
  ]) {
    const max = Number((await pool.query(sql)).rows[0].m);
    const c = await db.collection("counters").findOne({ _id: counter });
    add(`counter ${counter} >= max source id`, (c?.seq ?? 0) >= max, `max ${max}, counter ${c?.seq ?? 0}`);
  }

  return { ok: checks.every((c) => c.ok), checks };
}

function sameValue(a, b) {
  if (a instanceof Date) return b instanceof Date && a.getTime() === b.getTime();
  if (Buffer.isBuffer(a)) {
    const other = b?.buffer ? Buffer.from(b.buffer, 0, b.length()) : b;
    return Buffer.isBuffer(other) && a.equals(other);
  }
  if (a && typeof a === "object") return JSON.stringify(a) === JSON.stringify(b);
  return a === b;
}

async function dryRun({ pool }) {
  const counts = {};
  for (const [name, sql] of Object.entries(SOURCE_COUNT_SQL)) counts[name] = (await pool.query(sql)).rows[0].n;
  return counts;
}

async function main(argv = process.argv.slice(2), env = process.env) {
  const { Pool } = require("pg");
  const { connectMongo } = require("../mongo/db");
  const { ensureSchema } = require("../mongo/schema");
  const { seedReferenceData } = require("../mongo/seed");
  const { createDiskStorage } = require("../mongo/media-storage");
  const flag = (name) => argv.includes(name);
  const valueOf = (name) => (argv.includes(name) ? argv[argv.indexOf(name) + 1] : null);
  if (!env.LEGACY_DATABASE_URL) throw new Error("LEGACY_DATABASE_URL is required.");
  if (!env.MONGODB_URI) throw new Error("MONGODB_URI is required.");

  const pool = new Pool({ connectionString: env.LEGACY_DATABASE_URL, max: 2 });
  // The legacy connection is read-only by intent: every statement is a SELECT.
  const report = { startedAt: new Date().toISOString(), mode: flag("--dry-run") ? "dry-run" : flag("--validate") ? "validate" : "copy" };
  const mongo = flag("--dry-run") ? null : await connectMongo({ uri: env.MONGODB_URI, dbName: env.MONGODB_DB ?? "zludo", appName: "zludo-migration" });
  try {
    if (flag("--dry-run")) {
      report.sourceCounts = await dryRun({ pool });
      console.log("Source row counts (nothing written):", JSON.stringify(report.sourceCounts));
    } else {
      const storage = createDiskStorage(env.MEDIA_DIR ?? "./data/media");
      const { db } = mongo;
      await ensureSchema(db);
      if (!flag("--validate")) {
        report.copy = await copy({ pool, db, storage, log: (line) => console.log(line) });
        await seedReferenceData(db);
      }
      report.validation = await validate({ pool, db, storage });
      for (const c of report.validation.checks) console.log(`${c.ok ? "PASS" : "FAIL"}  ${c.name}${c.detail ? `  [${c.detail}]` : ""}`);
      await db.collection("migration_runs").insertOne({
        _id: crypto.randomUUID(),
        started_at: new Date(report.startedAt),
        mode: report.mode,
        ok: report.validation.ok,
        summary: report.copy ?? null,
        finished_at: new Date(),
      });
      process.exitCode = report.validation.ok ? 0 : 1;
    }
    report.finishedAt = new Date().toISOString();
    const out = valueOf("--report");
    if (out) fs.writeFileSync(out, JSON.stringify(report, null, 2));
  } finally {
    await pool.end();
    await mongo?.close();
  }
}

if (require.main === module) {
  main().catch((error) => {
    console.error("Migration failed:", error.message);
    process.exitCode = 1;
  });
}

module.exports = { copy, validate, dryRun, plan, main };
