"use strict";
// MongoDB store for the mobile API. Money, plans, subscriptions and contact
// usage live here so they survive restarts and can be audited. Document and
// field names follow the original PostgreSQL tables so the migration is 1:1.
const crypto = require("node:crypto");
const { withTransaction, nextId, isDuplicateKey } = require("../mongo/db");

// MongoDB measures sphere distances with a 6378.1 km Earth. The mobile API has
// always reported kilometres on a 6371 km Earth, so distances are rescaled to
// keep results identical to before.
const MONGO_EARTH_M = 6378.1 * 1000;
const API_EARTH_KM = 6371;

const toPurchase = (p) =>
  p && {
    id: p._id,
    businessId: p.business_id,
    planId: p.plan_id,
    amountInr: p.amount_inr,
    status: p.status,
    createdAt: p.created_at.getTime(),
  };

const toPlan = (p) =>
  p && {
    id: p._id,
    name: p.name,
    priceInr: p.price_inr,
    durationDays: p.duration_days,
    contactLimit: p.contact_limit ?? null,
    benefits: p.benefits,
    recommended: p.recommended,
  };

function toWorker(w, user, photo) {
  if (!w || !user) return null;
  const [lng, lat] = w.location?.coordinates ?? [null, null];
  return {
    id: w._id,
    name: user.display_name,
    phone: user.phone ?? null,
    available: w.available,
    allowContact: w.allow_contact,
    listed: w.listed,
    lat,
    lng,
    photoUrl: photo ? `/photos/${photo._id}` : null,
    skills: [...w.skills].sort(),
  };
}

function createMongoStore({ client, db, now = Date.now }) {
  const at = (ms) => new Date(ms ?? now());
  const c = (name) => db.collection(name);

  async function viewWorker(w, session) {
    if (!w) return null;
    const user = await c("mobile_users").findOne({ _id: w.user_id }, { session });
    const photo = await c("media_assets").findOne(
      { owner_type: "user_photo", owner_id: w.user_id },
      { session, projection: { _id: 1 } },
    );
    return toWorker(w, user, photo);
  }

  return {
    kind: "mongodb",
    client,
    db,

    async ping() {
      await db.command({ ping: 1 });
    },

    async activeSkillIds() {
      const rows = await c("skills")
        .find({ is_active: true, mobile_supported: true })
        .sort({ display_order: 1, _id: 1 })
        .project({ _id: 1 })
        .toArray();
      return rows.map((r) => r._id);
    },

    async getWorker(id) {
      const w = await c("workers").findOne({ _id: id });
      if (!w) return null;
      const user = await c("mobile_users").findOne({ _id: w.user_id, status: "active" });
      if (!user) return null;
      return viewWorker(w);
    },

    async searchWorkers({ skillIds, origin, radiusKm, offset, limit }) {
      const [row] = await c("workers")
        .aggregate([
          {
            $geoNear: {
              near: { type: "Point", coordinates: [origin.lng, origin.lat] },
              key: "location",
              spherical: true,
              distanceField: "distance",
              distanceMultiplier: API_EARTH_KM / MONGO_EARTH_M,
              maxDistance: (radiusKm / API_EARTH_KM) * MONGO_EARTH_M,
              query: { listed: true, available: true, skills: { $in: skillIds } },
            },
          },
          {
            $lookup: {
              from: "mobile_users",
              localField: "user_id",
              foreignField: "_id",
              as: "user",
            },
          },
          { $match: { "user.status": "active" } },
          { $sort: { distance: 1, _id: 1 } },
          {
            $facet: {
              total: [{ $count: "n" }],
              page: [
                { $skip: offset },
                { $limit: limit },
                {
                  $lookup: {
                    from: "media_assets",
                    let: { uid: "$user_id" },
                    pipeline: [
                      {
                        $match: {
                          $expr: {
                            $and: [
                              { $eq: ["$owner_id", "$$uid"] },
                              { $eq: ["$owner_type", "user_photo"] },
                            ],
                          },
                        },
                      },
                      { $project: { _id: 1 } },
                    ],
                    as: "photo",
                  },
                },
              ],
            },
          },
        ])
        .toArray();
      return {
        total: row.total[0]?.n ?? 0,
        workers: row.page.map((w) => ({
          ...toWorker(w, w.user[0], w.photo[0]),
          distance: w.distance,
        })),
      };
    },

    async setAvailability(workerId, available) {
      const r = await c("workers").updateOne(
        { _id: workerId },
        { $set: { available, updated_at: at() } },
      );
      return r.matchedCount ? available : null;
    },

    async setWorkerSkills(workerId, ids) {
      const r = await c("workers").updateOne(
        { _id: workerId },
        { $set: { skills: [...new Set(ids)], updated_at: at() } },
      );
      return r.matchedCount > 0;
    },

    async updateWorkerProfile(workerId, patch) {
      return withTransaction(client, async (session) => {
        const w = await c("workers").findOne({ _id: workerId }, { session });
        if (!w) return null;
        const t = at();
        if (patch.name !== undefined) {
          await c("mobile_users").updateOne(
            { _id: w.user_id },
            { $set: { display_name: patch.name, updated_at: t } },
            { session },
          );
        }
        const set = { updated_at: t };
        if (patch.allowContact !== undefined && patch.allowContact !== null) {
          set.allow_contact = patch.allowContact;
        }
        const [curLng, curLat] = w.location?.coordinates ?? [null, null];
        const lat = patch.lat ?? curLat;
        const lng = patch.lng ?? curLng;
        if ((patch.lat != null || patch.lng != null) && lat != null && lng != null) {
          set.location = { type: "Point", coordinates: [lng, lat] };
        }
        const updated = await c("workers").findOneAndUpdate(
          { _id: workerId },
          { $set: set },
          { returnDocument: "after", session },
        );
        return viewWorker(updated, session);
      });
    },

    async listPlans() {
      const rows = await c("subscription_plans")
        .find({ is_active: true })
        .sort({ display_order: 1, _id: 1 })
        .toArray();
      return rows.map(toPlan);
    },

    async getPlan(id) {
      return toPlan(await c("subscription_plans").findOne({ _id: id, is_active: true })) ?? null;
    },

    async currentSubscription(businessId) {
      const s = await c("subscriptions")
        .find({ business_id: businessId })
        .sort({ _id: -1 })
        .limit(1)
        .next();
      return s
        ? {
            id: s._id,
            planId: s.plan_id,
            planName: s.plan_name,
            expiresAt: s.expires_at.getTime(),
            limit: s.contact_limit ?? null,
            cancelled: s.cancelled_at != null,
            contacted: s.contacted_count,
          }
        : null;
    },

    async findPurchaseByKey(businessId, key) {
      return (
        toPurchase(
          await c("purchases").findOne({ business_id: businessId, idempotency_key: key }),
        ) ?? null
      );
    },

    // The plan terms are copied onto the purchase: what was shown at checkout is
    // what is delivered, even if an administrator edits the plan later.
    async createPurchase({ businessId, plan, key }) {
      const doc = {
        _id: crypto.randomUUID(),
        business_id: businessId,
        plan_id: plan.id,
        plan_name: plan.name,
        duration_days: plan.durationDays,
        contact_limit: plan.contactLimit ?? null,
        amount_inr: plan.priceInr,
        status: "pending",
        idempotency_key: key,
        store_transaction_id: null,
        created_at: at(),
        settled_at: null,
      };
      try {
        await c("purchases").insertOne(doc);
        return { purchase: toPurchase(doc), created: true };
      } catch (error) {
        if (!isDuplicateKey(error)) throw error;
        return { purchase: await this.findPurchaseByKey(businessId, key), created: false };
      }
    },

    async getPurchase(id) {
      if (!/^[0-9a-f-]{36}$/i.test(id)) return null;
      return toPurchase(await c("purchases").findOne({ _id: id })) ?? null;
    },

    async hasPendingPurchase(businessId) {
      return (await c("purchases").countDocuments({ business_id: businessId, status: "pending" }, { limit: 1 })) > 0;
    },

    async expirePending(cutoffMs) {
      await c("purchases").updateMany(
        { status: "pending", created_at: { $lte: at(cutoffMs) } },
        { $set: { status: "cancelled", settled_at: at() } },
      );
    },

    async setPurchaseStatus(id, status) {
      const r = await c("purchases").updateOne(
        { _id: id, status: "pending" },
        { $set: { status, settled_at: at() } },
      );
      return r.modifiedCount > 0;
    },

    // Marks the purchase paid and creates the subscription in one transaction.
    // A store transaction id can settle only one purchase; reuse returns null.
    async activatePurchase(id, { storeTransactionId = null } = {}) {
      const pending = await c("purchases").findOne({ _id: id, status: "pending" });
      if (!pending) return null;
      const subscriptionId = await nextId(db, "subscriptions");
      try {
        return await withTransaction(client, async (session) => {
          const p = await c("purchases").findOneAndUpdate(
            { _id: id, status: "pending" },
            { $set: { status: "paid", settled_at: at(), store_transaction_id: storeTransactionId } },
            { returnDocument: "after", session },
          );
          if (!p) return null;
          // Two purchases for one business serialize here: both write this
          // document, so one waits and re-reads the other's subscription.
          await c("counters").updateOne(
            { _id: `subscription_lock:${p.business_id}` },
            { $inc: { seq: 1 } },
            { upsert: true, session },
          );
          const prev = await c("subscriptions")
            .find({ business_id: p.business_id, cancelled_at: null }, { session })
            .sort({ _id: -1 })
            .limit(1)
            .next();
          const t = now();
          const prevEnd = prev ? prev.expires_at.getTime() : 0;
          const from = prevEnd > t ? prevEnd : t;
          const expires = from + p.duration_days * 24 * 60 * 60 * 1000;
          await c("subscriptions").insertOne(
            {
              _id: subscriptionId,
              business_id: p.business_id,
              purchase_id: id,
              plan_id: p.plan_id,
              plan_name: p.plan_name,
              price_inr: p.amount_inr,
              duration_days: p.duration_days,
              contact_limit: p.contact_limit ?? null,
              contacted_count: 0,
              starts_at: at(from),
              expires_at: at(expires),
              cancelled_at: null,
              created_at: at(),
            },
            { session },
          );
          return {
            id: subscriptionId,
            planId: p.plan_id,
            planName: p.plan_name,
            expiresAt: expires,
            limit: p.contact_limit ?? null,
            cancelled: false,
            contacted: 0,
          };
        });
      } catch (error) {
        if (isDuplicateKey(error)) return null;
        throw error;
      }
    },

    // The limit check and the counter increment are one atomic update, so
    // concurrent calls cannot exceed the limit.
    async recordContact(subscriptionId, workerId) {
      return withTransaction(client, async (session) => {
        const eventId = `${subscriptionId}:${workerId}`;
        if (await c("contact_events").findOne({ _id: eventId }, { session })) return true;
        const sub = await c("subscriptions").findOneAndUpdate(
          {
            _id: subscriptionId,
            $or: [
              { contact_limit: null },
              { $expr: { $lt: ["$contacted_count", "$contact_limit"] } },
            ],
          },
          { $inc: { contacted_count: 1 } },
          { session },
        );
        if (!sub) return false;
        await c("contact_events").insertOne(
          {
            _id: eventId,
            subscription_id: subscriptionId,
            worker_id: workerId,
            first_contacted_at: at(),
          },
          { session },
        );
        return true;
      });
    },

    // Development fixtures only; never called unless SEED_DEV_WORKERS is set.
    async seedDevWorkers(fixtures) {
      for (const f of fixtures) {
        if (await c("mobile_users").findOne({ phone: f.phone }, { projection: { _id: 1 } })) continue;
        const workerId = await nextId(db, "workers");
        const userId = crypto.randomUUID();
        const t = at();
        try {
          await withTransaction(client, async (session) => {
            await c("mobile_users").insertOne(
              {
                _id: userId,
                phone: f.phone,
                role: "worker",
                display_name: f.name,
                language: "en",
                status: "active",
                created_at: t,
                updated_at: t,
                last_login_at: null,
                deleted_at: null,
              },
              { session },
            );
            await c("workers").insertOne(
              {
                _id: workerId,
                user_id: userId,
                available: f.available ?? true,
                allow_contact: f.allowContact ?? true,
                listed: true,
                location: { type: "Point", coordinates: [f.lng, f.lat] },
                skills: [...new Set(f.skills)],
                updated_at: t,
              },
              { session },
            );
          });
        } catch (error) {
          if (!isDuplicateKey(error)) throw error;
        }
      }
    },
  };
}

module.exports = { createMongoStore };
