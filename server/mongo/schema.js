"use strict";
// Collections, JSON-schema validators and indexes. ensureSchema() is idempotent:
// it creates what is missing and updates validators and indexes in place. It
// never drops a collection or deletes data.
const COLLECTIONS = [
  "counters",
  "admin_users",
  "admin_sessions",
  "admin_mfa_challenges",
  "admin_auth_throttles",
  "skills",
  "subscription_plans",
  "mobile_users",
  "mobile_otp_challenges",
  "mobile_sessions",
  "workers",
  "businesses",
  "purchases",
  "subscriptions",
  "contact_events",
  "payment_events",
  "refunds",
  "billing_audit_logs",
  "plan_versions",
  "notifications",
  "account_deletions",
  "media_assets",
  "migration_runs",
];
const AUDIT_COLLECTION = "admin_audit_events";

const str = { bsonType: "string" };
const date = { bsonType: "date" };
const nullable = (t) => ({ bsonType: [t.bsonType, "null"].flat() });
const bool = { bsonType: "bool" };
const int = { bsonType: ["int", "long"] };
const num = { bsonType: ["int", "long", "double"] };
const oneOf = (...values) => ({ bsonType: "string", enum: values });
const phone = { bsonType: "string", pattern: "^\\+91[0-9]{10}$" };
const ROLES = oneOf("worker", "business");
const LANGS = oneOf("en", "hi", "kn", "ta", "te");
const hash64 = { bsonType: "string", pattern: "^[0-9a-f]{64}$" };

function schema(required, properties) {
  return {
    $jsonSchema: { bsonType: "object", required: ["_id", ...required], properties },
  };
}

const DEFINITIONS = {
  counters: {
    validator: schema(["seq"], { _id: str, seq: num }),
    indexes: [],
  },
  admin_users: {
    validator: schema(
      [
        "email",
        "display_name",
        "role",
        "permissions",
        "password_hash",
        "mfa_secret_encrypted",
        "is_active",
        "failed_login_count",
        "created_at",
        "updated_at",
      ],
      {
        _id: str,
        email: { bsonType: "string", pattern: "^[^A-Z]+$" },
        display_name: { bsonType: "string", minLength: 1, maxLength: 120 },
        role: oneOf("super_admin", "operations_admin", "finance_admin", "support_admin"),
        permissions: { bsonType: "array", items: str },
        password_hash: str,
        mfa_secret_encrypted: { bsonType: "binData" },
        is_active: bool,
        failed_login_count: { bsonType: ["int", "long"], minimum: 0 },
        locked_until: nullable(date),
        last_login_at: nullable(date),
        created_at: date,
        updated_at: date,
      },
    ),
    indexes: [{ key: { email: 1 }, unique: true, name: "email_unique" }],
  },
  admin_sessions: {
    validator: schema(["csrf_hash", "admin_id", "created_at", "expires_at"], {
      _id: hash64,
      csrf_hash: hash64,
      admin_id: str,
      created_at: date,
      expires_at: date,
      revoked_at: nullable(date),
    }),
    indexes: [
      { key: { admin_id: 1 }, name: "admin_id" },
      { key: { expires_at: 1 }, name: "expiry" },
    ],
  },
  admin_mfa_challenges: {
    validator: schema(["admin_id", "failed_attempts", "created_at", "expires_at"], {
      _id: hash64,
      admin_id: str,
      failed_attempts: { bsonType: ["int", "long"], minimum: 0, maximum: 5 },
      created_at: date,
      expires_at: date,
      consumed_at: nullable(date),
    }),
    indexes: [{ key: { expires_at: 1 }, name: "expiry" }],
  },
  admin_auth_throttles: {
    validator: schema(["failed_attempts", "window_started_at"], {
      _id: hash64,
      failed_attempts: { bsonType: ["int", "long"], minimum: 0 },
      window_started_at: date,
      locked_until: nullable(date),
      updated_at: date,
    }),
    indexes: [],
  },
  skills: {
    validator: schema(
      ["names", "category", "display_order", "is_active", "mobile_supported", "created_at", "updated_at"],
      {
        _id: { bsonType: "string", pattern: "^[A-Za-z][A-Za-z0-9_]{1,39}$" },
        names: { bsonType: "object" },
        category: { bsonType: "string", pattern: "^[a-z][a-z0-9_]{1,39}$" },
        display_order: { bsonType: ["int", "long"], minimum: 0, maximum: 9999 },
        is_active: bool,
        mobile_supported: bool,
        // Reference to the image in media_assets; the bytes are in object storage.
        image_asset_id: nullable(str),
        image_updated_at: nullable(date),
        created_at: date,
        updated_at: date,
      },
    ),
    indexes: [
      {
        key: { is_active: 1, mobile_supported: 1, display_order: 1, _id: 1 },
        name: "catalog",
      },
    ],
  },
  [AUDIT_COLLECTION]: {
    validator: schema(
      ["actor_email", "action", "target_type", "target_id", "changes", "correlation_id", "occurred_at"],
      {
        _id: int,
        admin_id: nullable(str),
        actor_email: str,
        action: { bsonType: "string", minLength: 1, maxLength: 120 },
        target_type: { bsonType: "string", minLength: 1, maxLength: 80 },
        target_id: { bsonType: "string", minLength: 1, maxLength: 120 },
        changes: { bsonType: "object" },
        correlation_id: str,
        occurred_at: date,
      },
    ),
    indexes: [
      { key: { occurred_at: -1, _id: -1 }, name: "time" },
      { key: { target_type: 1, target_id: 1, occurred_at: -1 }, name: "target" },
    ],
  },
  subscription_plans: {
    validator: schema(
      ["name", "price_inr", "duration_days", "benefits", "recommended", "is_active", "display_order", "created_at", "updated_at"],
      {
        _id: { bsonType: "string", pattern: "^[a-z][a-z0-9_]{1,39}$" },
        name: { bsonType: "string", minLength: 1, maxLength: 80 },
        price_inr: { bsonType: ["int", "long"], minimum: 0 },
        duration_days: { bsonType: ["int", "long"], minimum: 1 },
        contact_limit: { bsonType: ["int", "long", "null"], minimum: 1 },
        benefits: { bsonType: "array" },
        recommended: bool,
        is_active: bool,
        display_order: { bsonType: ["int", "long"] },
        // Commercial terms are versioned: every change to price, duration, allowance,
        // benefits or description bumps `version` and snapshots it in plan_versions.
        description: { bsonType: ["string", "null"], maxLength: 300 },
        currency: oneOf("INR"),
        version: { bsonType: ["int", "long"], minimum: 1 },
        effective_from: nullable(date),
        billing_provider: oneOf("default", "razorpay", "google_play", "app_store"),
        google_product_id: { bsonType: ["string", "null"], maxLength: 120 },
        apple_product_id: { bsonType: ["string", "null"], maxLength: 120 },
        renewal_type: oneOf("prepaid", "recurring"),
        created_at: date,
        updated_at: date,
      },
    ),
    indexes: [{ key: { is_active: 1, display_order: 1, _id: 1 }, name: "catalog" }],
  },
  plan_versions: {
    validator: schema(["plan_id", "version", "snapshot", "created_at"], {
      _id: str,
      plan_id: str,
      version: { bsonType: ["int", "long"], minimum: 1 },
      snapshot: { bsonType: "object" },
      created_by: nullable(str),
      created_at: date,
    }),
    indexes: [{ key: { plan_id: 1, version: -1 }, unique: true, name: "plan_version_unique" }],
  },
  mobile_users: {
    validator: schema(["role", "display_name", "language", "status", "created_at", "updated_at"], {
      _id: str,
      // Absent once the account is deleted, so the number can sign up again.
      phone,
      role: ROLES,
      display_name: { bsonType: "string", maxLength: 120 },
      language: LANGS,
      status: oneOf("active", "blocked", "deleted"),
      created_at: date,
      updated_at: date,
      last_login_at: nullable(date),
      deleted_at: nullable(date),
    }),
    indexes: [
      {
        key: { phone: 1 },
        unique: true,
        name: "phone_unique",
        partialFilterExpression: { phone: { $type: "string" } },
      },
      { key: { role: 1, status: 1 }, name: "role_status" },
    ],
  },
  mobile_otp_challenges: {
    validator: schema(
      ["phone", "role", "code_hash", "failed_attempts", "created_at", "expires_at", "purpose"],
      {
        _id: str,
        phone,
        role: ROLES,
        code_hash: hash64,
        failed_attempts: { bsonType: ["int", "long"], minimum: 0, maximum: 5 },
        created_at: date,
        expires_at: date,
        consumed_at: nullable(date),
        purpose: oneOf("login", "phone_current", "phone_new", "delete"),
        user_id: nullable(str),
        target_phone: { bsonType: ["string", "null"], pattern: "^\\+91[0-9]{10}$" },
        reauth_hash: nullable(hash64),
        reauth_expires_at: nullable(date),
        reauth_used_at: nullable(date),
      },
    ),
    indexes: [
      { key: { phone: 1, created_at: -1 }, name: "phone_recent" },
      { key: { created_at: 1 }, name: "created" },
      {
        key: { reauth_hash: 1 },
        unique: true,
        name: "reauth_unique",
        partialFilterExpression: { reauth_hash: { $type: "string" } },
      },
    ],
  },
  mobile_sessions: {
    validator: schema(
      ["user_id", "access_hash", "refresh_hash", "created_at", "access_expires_at", "refresh_expires_at"],
      {
        _id: str,
        user_id: str,
        access_hash: hash64,
        refresh_hash: hash64,
        previous_refresh_hash: nullable(hash64),
        created_at: date,
        access_expires_at: date,
        refresh_expires_at: date,
        revoked_at: nullable(date),
      },
    ),
    indexes: [
      { key: { access_hash: 1 }, unique: true, name: "access_unique" },
      { key: { refresh_hash: 1 }, unique: true, name: "refresh_unique" },
      { key: { user_id: 1 }, name: "user" },
      {
        key: { previous_refresh_hash: 1 },
        name: "previous_refresh",
        partialFilterExpression: { previous_refresh_hash: { $type: "string" } },
      },
    ],
  },
  workers: {
    validator: schema(["user_id", "available", "allow_contact", "listed", "skills", "updated_at"], {
      _id: int,
      user_id: str,
      available: bool,
      allow_contact: bool,
      listed: bool,
      // GeoJSON point, [longitude, latitude]. Absent when no location is set.
      location: {
        bsonType: "object",
        required: ["type", "coordinates"],
        properties: {
          type: { enum: ["Point"] },
          coordinates: { bsonType: "array", minItems: 2, maxItems: 2, items: num },
        },
      },
      skills: { bsonType: "array", items: str },
      updated_at: date,
    }),
    indexes: [
      { key: { user_id: 1 }, unique: true, name: "user_unique" },
      { key: { location: "2dsphere" }, name: "location_2dsphere" },
      { key: { skills: 1 }, name: "skills" },
    ],
  },
  businesses: {
    validator: schema(["business_name", "address", "updated_at"], {
      _id: str,
      business_name: { bsonType: "string", maxLength: 160 },
      address: { bsonType: "string", maxLength: 300 },
      updated_at: date,
    }),
    indexes: [],
  },
  purchases: {
    validator: schema(
      ["business_id", "plan_id", "plan_name", "duration_days", "amount_inr", "status", "idempotency_key", "created_at"],
      {
        _id: str,
        business_id: str,
        plan_id: str,
        plan_name: str,
        duration_days: { bsonType: ["int", "long"], minimum: 1 },
        contact_limit: { bsonType: ["int", "long", "null"], minimum: 1 },
        amount_inr: { bsonType: ["int", "long"], minimum: 0 },
        status: oneOf(
          "created",
          "pending",
          "processing",
          "paid",
          "failed",
          "cancelled",
          "refunded",
          "partially_refunded",
        ),
        idempotency_key: { bsonType: "string", minLength: 8, maxLength: 100 },
        store_transaction_id: nullable(str),
        // Gateway data. The purchase is the payment ledger row; its terms are copied
        // from the plan at checkout so later plan edits never change what was bought.
        provider: { bsonType: ["string", "null"], maxLength: 40 },
        provider_ref: nullable(str),
        provider_payment_id: nullable(str),
        checkout_url: { bsonType: ["string", "null"], maxLength: 500 },
        currency: oneOf("INR"),
        plan_version: { bsonType: ["int", "long"], minimum: 1 },
        platform: { bsonType: ["string", "null"], maxLength: 20 },
        refunded_amount_inr: { bsonType: ["int", "long"], minimum: 0 },
        status_history: { bsonType: "array" },
        created_at: date,
        settled_at: nullable(date),
      },
    ),
    indexes: [
      { key: { business_id: 1, idempotency_key: 1 }, unique: true, name: "idempotency_unique" },
      { key: { business_id: 1, created_at: -1 }, name: "business_recent" },
      { key: { status: 1, settled_at: -1 }, name: "status_settled" },
      {
        key: { store_transaction_id: 1 },
        unique: true,
        name: "store_transaction_unique",
        partialFilterExpression: { store_transaction_id: { $type: "string" } },
      },
      {
        key: { provider: 1, provider_ref: 1 },
        unique: true,
        name: "provider_ref_unique",
        partialFilterExpression: { provider_ref: { $type: "string" } },
      },
      {
        key: { provider: 1, provider_payment_id: 1 },
        unique: true,
        name: "provider_payment_unique",
        partialFilterExpression: { provider_payment_id: { $type: "string" } },
      },
      {
        key: { created_at: 1 },
        name: "open_purchases",
        partialFilterExpression: { status: { $in: ["created", "pending"] } },
      },
    ],
    retireIndexes: ["pending"],
  },
  payment_events: {
    // One row per provider event id: a redelivered or concurrent event is recognised
    // and never processed twice. Payloads are not kept, only what was decided.
    validator: schema(["provider", "event_id", "event_type", "received_at", "outcome"], {
      _id: str,
      provider: str,
      event_id: str,
      event_type: str,
      purchase_id: nullable(str),
      outcome: oneOf("received", "applied", "ignored", "rejected", "deferred", "error"),
      detail: { bsonType: ["string", "null"], maxLength: 200 },
      attempts: { bsonType: ["int", "long"], minimum: 1 },
      received_at: date,
      processed_at: nullable(date),
    }),
    indexes: [
      { key: { purchase_id: 1, received_at: -1 }, name: "purchase" },
      { key: { received_at: -1 }, name: "recent" },
    ],
  },
  notifications: {
    // In-app inbox for a business. Content is a kind plus data; the app writes the text.
    validator: schema(["business_id", "kind", "created_at"], {
      _id: str,
      business_id: str,
      kind: str,
      data: { bsonType: "object" },
      dedupe_key: nullable(str),
      created_at: date,
      read_at: nullable(date),
    }),
    indexes: [
      { key: { business_id: 1, created_at: -1 }, name: "inbox" },
      {
        key: { business_id: 1, dedupe_key: 1 },
        unique: true,
        name: "dedupe_unique",
        partialFilterExpression: { dedupe_key: { $type: "string" } },
      },
    ],
  },
  refunds: {
    validator: schema(
      ["purchase_id", "business_id", "amount_inr", "currency", "status", "requested_at"],
      {
        _id: str,
        purchase_id: str,
        business_id: str,
        amount_inr: { bsonType: ["int", "long"], minimum: 1 },
        currency: oneOf("INR"),
        status: oneOf("requested", "processing", "processed", "failed"),
        reason: { bsonType: ["string", "null"], maxLength: 200 },
        provider_refund_id: nullable(str),
        requested_by: nullable(str),
        requested_at: date,
        processed_at: nullable(date),
      },
    ),
    indexes: [
      { key: { purchase_id: 1, requested_at: -1 }, name: "purchase" },
      { key: { status: 1, requested_at: -1 }, name: "status" },
      {
        key: { provider_refund_id: 1 },
        unique: true,
        name: "provider_refund_unique",
        partialFilterExpression: { provider_refund_id: { $type: "string" } },
      },
    ],
  },
  billing_audit_logs: {
    // Append-only trail of every payment and entitlement decision.
    validator: schema(["actor", "action", "business_id", "at"], {
      _id: str,
      actor: { bsonType: "string", maxLength: 80 },
      action: { bsonType: "string", minLength: 1, maxLength: 80 },
      purchase_id: nullable(str),
      subscription_id: { bsonType: ["int", "long", "null"] },
      business_id: str,
      from_status: { bsonType: ["string", "null"] },
      to_status: { bsonType: ["string", "null"] },
      detail: { bsonType: ["object", "null"] },
      at: date,
    }),
    indexes: [
      { key: { purchase_id: 1, at: 1 }, name: "purchase" },
      { key: { business_id: 1, at: -1 }, name: "business" },
    ],
  },
  subscriptions: {
    validator: schema(
      ["business_id", "plan_id", "plan_name", "price_inr", "duration_days", "starts_at", "expires_at", "contacted_count", "created_at"],
      {
        _id: int,
        business_id: str,
        purchase_id: nullable(str),
        plan_id: str,
        plan_name: str,
        price_inr: { bsonType: ["int", "long"], minimum: 0 },
        duration_days: { bsonType: ["int", "long"], minimum: 1 },
        contact_limit: { bsonType: ["int", "long", "null"], minimum: 1 },
        // Counted atomically with each new contact so the limit cannot be exceeded.
        contacted_count: { bsonType: ["int", "long"], minimum: 0 },
        starts_at: date,
        expires_at: date,
        cancelled_at: nullable(date),
        cancel_reason: { bsonType: ["string", "null"], maxLength: 40 },
        created_at: date,
      },
    ),
    indexes: [
      { key: { business_id: 1, _id: -1 }, name: "business" },
      {
        key: { purchase_id: 1 },
        unique: true,
        name: "purchase_unique",
        partialFilterExpression: { purchase_id: { $type: "string" } },
      },
    ],
  },
  contact_events: {
    validator: schema(["subscription_id", "worker_id", "first_contacted_at"], {
      _id: str,
      subscription_id: int,
      worker_id: int,
      business_id: nullable(str),
      first_contacted_at: date,
    }),
    indexes: [
      { key: { subscription_id: 1, worker_id: 1 }, unique: true, name: "contact_unique" },
      { key: { worker_id: 1 }, name: "worker" },
    ],
  },
  account_deletions: {
    validator: schema(["user_id", "role", "requested_at"], {
      _id: str,
      user_id: str,
      role: ROLES,
      requested_at: date,
      completed_at: nullable(date),
    }),
    indexes: [{ key: { user_id: 1 }, name: "user" }],
  },
  media_assets: {
    validator: schema(["owner_type", "owner_id", "mime", "size", "storage_key", "created_at"], {
      _id: str,
      owner_type: oneOf("user_photo", "skill_image"),
      owner_id: str,
      mime: oneOf("image/jpeg", "image/png", "image/webp"),
      size: { bsonType: ["int", "long"], minimum: 1, maximum: 2097152 },
      storage_key: str,
      created_at: date,
    }),
    indexes: [{ key: { owner_type: 1, owner_id: 1 }, unique: true, name: "owner_unique" }],
  },
  migration_runs: {
    validator: schema(["started_at"], { _id: str, started_at: date }),
    indexes: [],
  },
};

async function ensureSchema(db) {
  const existing = new Set((await db.listCollections({}, { nameOnly: true }).toArray()).map((c) => c.name));
  for (const [name, def] of Object.entries(DEFINITIONS)) {
    const options = { validator: def.validator, validationLevel: "strict", validationAction: "error" };
    let created = false;
    if (!existing.has(name)) {
      try {
        await db.createCollection(name, options);
        created = true;
      } catch (error) {
        // Another instance created it a moment ago (code 48): just update it below.
        if (error.code !== 48) throw error;
      }
    }
    if (!created) await db.command({ collMod: name, ...options });
    for (const indexName of def.retireIndexes ?? []) {
      try {
        await db.collection(name).dropIndex(indexName);
      } catch (error) {
        if (error.code !== 27 && error.code !== 26) throw error; // already gone
      }
    }
    if (def.indexes.length) await db.collection(name).createIndexes(def.indexes);
  }
}

module.exports = { COLLECTIONS, AUDIT_COLLECTION, DEFINITIONS, ensureSchema };
