"use strict";
// In-memory store: local development and fast tests. Nothing survives a restart.
const crypto = require("node:crypto");

const DAY_MS = 24 * 60 * 60 * 1000;

function distanceKm(a, b) {
  const rad = (d) => (d * Math.PI) / 180;
  const h =
    Math.sin(rad(b.lat - a.lat) / 2) ** 2 +
    Math.cos(rad(a.lat)) *
      Math.cos(rad(b.lat)) *
      Math.sin(rad(b.lng - a.lng) / 2) ** 2;
  return 6371 * 2 * Math.asin(Math.sqrt(h));
}

function createMemoryStore({ workers = [], plans, skillIds, now = Date.now }) {
  const workerMap = new Map(
    workers.map((w) => [
      w.id,
      { available: true, allowContact: true, listed: true, ...w },
    ]),
  );
  const subs = new Map();
  const purchases = new Map();
  const purchaseKeys = new Map();
  const usedStoreTransactions = new Set();
  let subSeq = 0;

  const subView = (s) =>
    s && {
      id: s.id,
      planId: s.planId,
      planName: s.planName,
      expiresAt: s.expiresAt,
      limit: s.limit,
      cancelled: s.cancelled,
      contacted: s.contacted.size,
    };

  const workerView = (w) =>
    w && {
      id: w.id,
      name: w.name,
      phone: w.phone,
      skills: [...w.skills],
      available: w.available,
      allowContact: w.allowContact,
      listed: w.listed,
      lat: w.lat ?? null,
      lng: w.lng ?? null,
      photoUrl: w.photoUrl ?? null,
    };

  return {
    kind: "memory",
    // Exposed so tests and the dev server can inspect or adjust state.
    workers: workerMap,
    subscriptions: subs,
    purchases,

    async activeSkillIds() {
      return skillIds;
    },

    async getWorker(id) {
      return workerView(workerMap.get(id));
    },

    async searchWorkers({ skillIds: wanted, origin, radiusKm, offset, limit }) {
      const hits = [...workerMap.values()]
        .filter(
          (w) =>
            w.listed &&
            w.available &&
            w.lat != null &&
            w.skills.some((s) => wanted.includes(s)),
        )
        .map((w) => ({ w, distance: distanceKm(origin, w) }))
        .filter(({ distance }) => distance <= radiusKm)
        .sort((a, c) => a.distance - c.distance || a.w.id - c.w.id);
      return {
        total: hits.length,
        workers: hits
          .slice(offset, offset + limit)
          .map(({ w, distance }) => ({ ...workerView(w), distance })),
      };
    },

    async setAvailability(workerId, available) {
      const w = workerMap.get(workerId);
      if (!w) return null;
      w.available = available;
      return available;
    },

    async setWorkerSkills(workerId, ids) {
      const w = workerMap.get(workerId);
      if (!w) return false;
      w.skills = [...new Set(ids)];
      return true;
    },

    async updateWorkerProfile(workerId, patch) {
      const w = workerMap.get(workerId);
      if (!w) return null;
      if (patch.name !== undefined) w.name = patch.name;
      if (patch.allowContact !== undefined) w.allowContact = patch.allowContact;
      if (patch.lat !== undefined) {
        w.lat = patch.lat;
        w.lng = patch.lng;
      }
      return workerView(w);
    },

    async listPlans() {
      return plans;
    },

    async getPlan(id) {
      return plans.find((p) => p.id === id) ?? null;
    },

    async currentSubscription(businessId) {
      return subView(subs.get(businessId)) ?? null;
    },

    async findPurchaseByKey(businessId, key) {
      return purchaseKeys.get(`${businessId}:${key}`) ?? null;
    },

    async createPurchase({ businessId, plan, key }) {
      const purchase = {
        id: crypto.randomUUID(),
        businessId,
        planId: plan.id,
        amountInr: plan.priceInr,
        status: "pending",
        createdAt: now(),
      };
      purchases.set(purchase.id, purchase);
      purchaseKeys.set(`${businessId}:${key}`, purchase);
      return { purchase, created: true };
    },

    async getPurchase(id) {
      return purchases.get(id) ?? null;
    },

    async hasPendingPurchase(businessId) {
      return [...purchases.values()].some(
        (p) => p.businessId === businessId && p.status === "pending",
      );
    },

    async expirePending(cutoffMs) {
      for (const p of purchases.values()) {
        if (p.status === "pending" && p.createdAt <= cutoffMs)
          p.status = "cancelled";
      }
    },

    async setPurchaseStatus(id, status) {
      const p = purchases.get(id);
      if (!p || p.status !== "pending") return false;
      p.status = status;
      return true;
    },

    // Only a verified payment may call this; extends from the current end.
    // A store transaction id can settle only one purchase.
    async activatePurchase(id, { storeTransactionId = null } = {}) {
      const p = purchases.get(id);
      if (!p || p.status !== "pending") return null;
      if (storeTransactionId) {
        if (usedStoreTransactions.has(storeTransactionId)) return null;
        usedStoreTransactions.add(storeTransactionId);
      }
      const plan = plans.find((x) => x.id === p.planId);
      const prev = subs.get(p.businessId);
      const t = now();
      const from = prev && !prev.cancelled && prev.expiresAt > t ? prev.expiresAt : t;
      const next = {
        id: ++subSeq,
        planId: plan.id,
        planName: plan.name,
        expiresAt: from + plan.durationDays * DAY_MS,
        limit: plan.contactLimit ?? null,
        contacted: new Set(),
        cancelled: false,
      };
      subs.set(p.businessId, next);
      p.status = "paid";
      return subView(next);
    },

    // Dev shortcut behind the `business:<id>:subscribed` token.
    async devSubscribe(businessId) {
      if (subs.has(businessId)) return;
      subs.set(businessId, {
        id: ++subSeq,
        planId: "dev",
        planName: "Dev plan",
        expiresAt: now() + 30 * DAY_MS,
        limit: null,
        contacted: new Set(),
        cancelled: false,
      });
    },

    async recordContact(subscriptionId, workerId) {
      for (const s of subs.values()) {
        if (s.id !== subscriptionId) continue;
        if (s.contacted.has(workerId)) return true;
        if (s.limit != null && s.contacted.size >= s.limit) return false;
        s.contacted.add(workerId);
        return true;
      }
      return false;
    },
  };
}

module.exports = { createMemoryStore, DAY_MS };
