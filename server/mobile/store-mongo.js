"use strict";
// MongoDB store for the mobile API. Money, plans, subscriptions and contact
// usage live here so they survive restarts and can be audited. Document and
// field names follow the original PostgreSQL tables so the migration is 1:1.
const crypto = require("node:crypto");
const { withTransaction, nextId, isDuplicateKey } = require("../mongo/db");
const { createBillingMethods } = require("./store-mongo-billing");

// MongoDB measures sphere distances with a 6378.1 km Earth. The mobile API has
// always reported kilometres on a 6371 km Earth, so distances are rescaled to
// keep results identical to before.
const MONGO_EARTH_M = 6378.1 * 1000;
const API_EARTH_KM = 6371;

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

    ...createBillingMethods({ client, db, now }),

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
