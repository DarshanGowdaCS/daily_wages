"use strict";
// PostgreSQL store for the mobile API. Money, plans, subscriptions and contact
// usage live here so they survive restarts and can be audited.
const crypto = require("node:crypto");

const WORKER_COLUMNS = `
  w.id, u.display_name AS name, u.phone, w.available,
  w.allow_contact AS "allowContact", w.listed,
  w.latitude AS lat, w.longitude AS lng,
  (SELECT '/photos/' || p.photo_id FROM mobile_photos p WHERE p.user_id = w.user_id) AS "photoUrl",
  array(SELECT ws.skill_id FROM worker_skills ws WHERE ws.worker_id = w.id ORDER BY ws.skill_id) AS skills`;

const PURCHASE_COLUMNS = `
  id, business_id AS "businessId", plan_id AS "planId", amount_inr AS "amountInr",
  status, (extract(epoch FROM created_at) * 1000)::bigint AS "createdAt"`;

const toPurchase = (r) => r && { ...r, createdAt: Number(r.createdAt) };

function toWorker(r) {
  return r && { ...r, id: Number(r.id) };
}

function createPostgresStore({ pool, now = Date.now }) {
  const at = (ms) => new Date(ms ?? now());

  async function inTransaction(work) {
    const client = await pool.connect();
    try {
      await client.query("BEGIN");
      const result = await work(client);
      await client.query("COMMIT");
      return result;
    } catch (error) {
      await client.query("ROLLBACK").catch(() => {});
      throw error;
    } finally {
      client.release();
    }
  }

  return {
    kind: "postgres",
    pool,

    async ping() {
      await pool.query("SELECT 1");
    },

    async activeSkillIds() {
      const { rows } = await pool.query(
        "SELECT id FROM skills WHERE is_active AND mobile_supported ORDER BY display_order, id",
      );
      return rows.map((r) => r.id);
    },

    async getWorker(id) {
      const { rows } = await pool.query(
        `SELECT ${WORKER_COLUMNS}
         FROM workers w JOIN mobile_users u ON u.id = w.user_id
         WHERE w.id = $1 AND u.status = 'active'`,
        [id],
      );
      return toWorker(rows[0]) ?? null;
    },

    async searchWorkers({ skillIds, origin, radiusKm, offset, limit }) {
      const { rows } = await pool.query(
        `SELECT ${WORKER_COLUMNS}, d.km AS distance, count(*) OVER()::int AS total
         FROM workers w
         JOIN mobile_users u ON u.id = w.user_id AND u.status = 'active'
         CROSS JOIN LATERAL (SELECT 6371 * 2 * asin(sqrt(least(1,
             power(sin(radians(w.latitude - $2::float8) / 2), 2) +
             cos(radians($2::float8)) * cos(radians(w.latitude)) *
             power(sin(radians(w.longitude - $3::float8) / 2), 2)))) AS km) d
         WHERE w.listed AND w.available
           AND w.latitude IS NOT NULL AND w.longitude IS NOT NULL
           AND w.latitude BETWEEN $2::float8 - $4::float8 / 111.0 AND $2::float8 + $4::float8 / 111.0
           AND d.km <= $4::float8
           AND EXISTS (SELECT 1 FROM worker_skills s
                       WHERE s.worker_id = w.id AND s.skill_id = ANY($1::text[]))
         ORDER BY d.km, w.id
         LIMIT $5 OFFSET $6`,
        [skillIds, origin.lat, origin.lng, radiusKm, limit, offset],
      );
      return {
        total: rows[0]?.total ?? 0,
        workers: rows.map(({ total, ...w }) => toWorker(w)),
      };
    },

    async setAvailability(workerId, available) {
      const { rowCount } = await pool.query(
        "UPDATE workers SET available = $2, updated_at = $3 WHERE id = $1",
        [workerId, available, at()],
      );
      return rowCount ? available : null;
    },

    async setWorkerSkills(workerId, ids) {
      return inTransaction(async (c) => {
        const found = await c.query(
          "SELECT 1 FROM workers WHERE id = $1 FOR UPDATE",
          [workerId],
        );
        if (!found.rowCount) return false;
        await c.query("DELETE FROM worker_skills WHERE worker_id = $1", [
          workerId,
        ]);
        await c.query(
          `INSERT INTO worker_skills(worker_id, skill_id)
           SELECT $1, s FROM unnest($2::text[]) AS s ON CONFLICT DO NOTHING`,
          [workerId, ids],
        );
        await c.query("UPDATE workers SET updated_at = $2 WHERE id = $1", [
          workerId,
          at(),
        ]);
        return true;
      });
    },

    async updateWorkerProfile(workerId, patch) {
      return inTransaction(async (c) => {
        const found = await c.query(
          "SELECT user_id FROM workers WHERE id = $1 FOR UPDATE",
          [workerId],
        );
        if (!found.rowCount) return null;
        if (patch.name !== undefined) {
          await c.query(
            "UPDATE mobile_users SET display_name = $2, updated_at = $3 WHERE id = $1",
            [found.rows[0].user_id, patch.name, at()],
          );
        }
        await c.query(
          `UPDATE workers SET
             allow_contact = COALESCE($2, allow_contact),
             latitude = CASE WHEN $3::float8 IS NULL THEN latitude ELSE $3::float8 END,
             longitude = CASE WHEN $4::float8 IS NULL THEN longitude ELSE $4::float8 END,
             updated_at = $5
           WHERE id = $1`,
          [
            workerId,
            patch.allowContact ?? null,
            patch.lat ?? null,
            patch.lng ?? null,
            at(),
          ],
        );
        const { rows } = await c.query(
          `SELECT ${WORKER_COLUMNS} FROM workers w
           JOIN mobile_users u ON u.id = w.user_id WHERE w.id = $1`,
          [workerId],
        );
        return toWorker(rows[0]);
      });
    },

    async listPlans() {
      const { rows } = await pool.query(
        `SELECT id, name, price_inr AS "priceInr", duration_days AS "durationDays",
                contact_limit AS "contactLimit", benefits, recommended
         FROM subscription_plans WHERE is_active ORDER BY display_order, id`,
      );
      return rows;
    },

    async getPlan(id) {
      const { rows } = await pool.query(
        `SELECT id, name, price_inr AS "priceInr", duration_days AS "durationDays",
                contact_limit AS "contactLimit", benefits, recommended
         FROM subscription_plans WHERE is_active AND id = $1`,
        [id],
      );
      return rows[0] ?? null;
    },

    async currentSubscription(businessId) {
      const { rows } = await pool.query(
        `SELECT s.id, s.plan_id AS "planId", s.plan_name AS "planName",
                (extract(epoch FROM s.expires_at) * 1000)::bigint AS "expiresAt",
                s.contact_limit AS "limit", (s.cancelled_at IS NOT NULL) AS cancelled,
                (SELECT count(*)::int FROM contact_events c WHERE c.subscription_id = s.id) AS contacted
         FROM subscriptions s WHERE s.business_id = $1 ORDER BY s.id DESC LIMIT 1`,
        [businessId],
      );
      const r = rows[0];
      return r ? { ...r, id: Number(r.id), expiresAt: Number(r.expiresAt) } : null;
    },

    async findPurchaseByKey(businessId, key) {
      const { rows } = await pool.query(
        `SELECT ${PURCHASE_COLUMNS} FROM purchases
         WHERE business_id = $1 AND idempotency_key = $2`,
        [businessId, key],
      );
      return toPurchase(rows[0]) ?? null;
    },

    // The plan terms are copied onto the purchase: what was shown at checkout is
    // what is delivered, even if an administrator edits the plan later.
    async createPurchase({ businessId, plan, key }) {
      const id = crypto.randomUUID();
      const { rows } = await pool.query(
        `INSERT INTO purchases(id, business_id, plan_id, plan_name, duration_days,
                               contact_limit, amount_inr, idempotency_key, created_at)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)
         ON CONFLICT (business_id, idempotency_key) DO NOTHING
         RETURNING ${PURCHASE_COLUMNS}`,
        [
          id,
          businessId,
          plan.id,
          plan.name,
          plan.durationDays,
          plan.contactLimit ?? null,
          plan.priceInr,
          key,
          at(),
        ],
      );
      if (rows[0]) return { purchase: toPurchase(rows[0]), created: true };
      return { purchase: await this.findPurchaseByKey(businessId, key), created: false };
    },

    async getPurchase(id) {
      if (!/^[0-9a-f-]{36}$/i.test(id)) return null;
      const { rows } = await pool.query(
        `SELECT ${PURCHASE_COLUMNS} FROM purchases WHERE id = $1`,
        [id],
      );
      return toPurchase(rows[0]) ?? null;
    },

    async hasPendingPurchase(businessId) {
      const { rowCount } = await pool.query(
        "SELECT 1 FROM purchases WHERE business_id = $1 AND status = 'pending' LIMIT 1",
        [businessId],
      );
      return rowCount > 0;
    },

    async expirePending(cutoffMs) {
      await pool.query(
        `UPDATE purchases SET status = 'cancelled', settled_at = $2
         WHERE status = 'pending' AND created_at <= $1`,
        [at(cutoffMs), at()],
      );
    },

    async setPurchaseStatus(id, status) {
      const { rowCount } = await pool.query(
        "UPDATE purchases SET status = $2, settled_at = $3 WHERE id = $1 AND status = 'pending'",
        [id, status, at()],
      );
      return rowCount > 0;
    },

    // Marks the purchase paid and creates the subscription in one transaction.
    // A store transaction id can settle only one purchase; reuse returns null.
    async activatePurchase(id, { storeTransactionId = null } = {}) {
      return inTransaction(async (c) => {
        const paid = await c.query(
          `UPDATE purchases SET status = 'paid', settled_at = $2, store_transaction_id = $3
           WHERE id = $1 AND status = 'pending'
           RETURNING business_id, plan_id, plan_name, duration_days, contact_limit, amount_inr`,
          [id, at(), storeTransactionId],
        ).catch((e) => {
          if (e.code === "23505") return { rowCount: 0 };
          throw e;
        });
        if (!paid.rowCount) return null;
        const p = paid.rows[0];
        await c.query("SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", [
          p.business_id,
        ]);
        const prev = await c.query(
          `SELECT expires_at FROM subscriptions
           WHERE business_id = $1 AND cancelled_at IS NULL ORDER BY id DESC LIMIT 1`,
          [p.business_id],
        );
        const t = now();
        const prevEnd = prev.rows[0] ? prev.rows[0].expires_at.getTime() : 0;
        const from = prevEnd > t ? prevEnd : t;
        const expires = from + p.duration_days * 24 * 60 * 60 * 1000;
        const inserted = await c.query(
          `INSERT INTO subscriptions(business_id, purchase_id, plan_id, plan_name, price_inr,
                                     duration_days, contact_limit, starts_at, expires_at)
           VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)
           RETURNING id`,
          [
            p.business_id,
            id,
            p.plan_id,
            p.plan_name,
            p.amount_inr,
            p.duration_days,
            p.contact_limit,
            at(from),
            at(expires),
          ],
        );
        return {
          id: Number(inserted.rows[0].id),
          planId: p.plan_id,
          planName: p.plan_name,
          expiresAt: expires,
          limit: p.contact_limit,
          cancelled: false,
          contacted: 0,
        };
      });
    },

    // Locks the subscription row so concurrent calls cannot exceed the limit.
    async recordContact(subscriptionId, workerId) {
      return inTransaction(async (c) => {
        const sub = await c.query(
          "SELECT contact_limit FROM subscriptions WHERE id = $1 FOR UPDATE",
          [subscriptionId],
        );
        if (!sub.rowCount) return false;
        const seen = await c.query(
          "SELECT 1 FROM contact_events WHERE subscription_id = $1 AND worker_id = $2",
          [subscriptionId, workerId],
        );
        if (seen.rowCount) return true;
        const limit = sub.rows[0].contact_limit;
        if (limit != null) {
          const used = await c.query(
            "SELECT count(*)::int AS n FROM contact_events WHERE subscription_id = $1",
            [subscriptionId],
          );
          if (used.rows[0].n >= limit) return false;
        }
        await c.query(
          `INSERT INTO contact_events(subscription_id, worker_id, first_contacted_at)
           VALUES ($1, $2, $3)`,
          [subscriptionId, workerId, at()],
        );
        return true;
      });
    },

    // Development fixtures only; never called unless SEED_DEV_WORKERS is set.
    async seedDevWorkers(fixtures) {
      for (const f of fixtures) {
        await inTransaction(async (c) => {
          const user = await c.query(
            `INSERT INTO mobile_users(id, phone, role, display_name)
             VALUES ($1, $2, 'worker', $3) ON CONFLICT (phone) DO NOTHING RETURNING id`,
            [crypto.randomUUID(), f.phone, f.name],
          );
          if (!user.rowCount) return;
          const worker = await c.query(
            `INSERT INTO workers(user_id, available, allow_contact, latitude, longitude)
             VALUES ($1, $2, $3, $4, $5) RETURNING id`,
            [
              user.rows[0].id,
              f.available ?? true,
              f.allowContact ?? true,
              f.lat,
              f.lng,
            ],
          );
          await c.query(
            `INSERT INTO worker_skills(worker_id, skill_id)
             SELECT $1, s FROM unnest($2::text[]) AS s ON CONFLICT DO NOTHING`,
            [worker.rows[0].id, f.skills],
          );
        });
      }
    },
  };
}

module.exports = { createPostgresStore };
