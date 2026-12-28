"use strict";
// In-memory store: local development and fast tests. Nothing survives a restart.
const crypto = require("node:crypto");
const { pickEntitlement, contiguousChain } = require("../billing/entitlement");

const DAY_MS = 24 * 60 * 60 * 1000;
const OPEN = ["created", "pending", "processing"];
// A late, provider-confirmed payment may still settle a purchase that was timed out.
const SETTLEABLE = [...OPEN, "cancelled", "failed"];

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
  const subs = [];
  const purchases = new Map();
  const purchaseKeys = new Map();
  const usedStoreTransactions = new Set();
  const usedProviderPayments = new Set();
  const events = new Map();
  const refunds = new Map();
  const auditLog = [];
  const notifications = [];
  let subSeq = 0;

  const record = (s) => ({
    id: s.id,
    planId: s.planId,
    planName: s.planName,
    startsAt: s.startsAt,
    expiresAt: s.expiresAt,
    limit: s.limit,
    contacted: s.contacted.size,
    cancelledAt: s.cancelledAt,
    cancelReason: s.cancelReason,
  });
  const forBusiness = (businessId) => subs.filter((s) => s.businessId === businessId);

  const writeAudit = (entry) =>
    auditLog.push({ id: crypto.randomUUID(), at: now(), detail: null, ...entry });

  // Applies a status change and records it; returns the updated purchase.
  function move(p, to, { reason = null, actor = "system" } = {}) {
    const from = p.status;
    p.status = to;
    p.statusHistory.push({ status: to, at: now(), reason });
    if (!["created", "pending", "processing"].includes(to)) p.settledAt = now();
    writeAudit({
      actor,
      action: `payment.${to}`,
      purchaseId: p.id,
      businessId: p.businessId,
      fromStatus: from,
      toStatus: to,
      detail: reason ? { reason } : null,
    });
    return p;
  }

  const revoke = (purchaseId, reason) => {
    for (const s of subs) {
      if (s.purchaseId === purchaseId && s.cancelledAt == null) {
        s.cancelledAt = now();
        s.cancelReason = reason;
      }
    }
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
    refunds,
    paymentEvents: events,
    billingAudit: auditLog,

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
      return pickEntitlement(forBusiness(businessId).map(record), now());
    },

    async listSubscriptions(businessId) {
      return forBusiness(businessId)
        .map((s) => ({ ...record(s), purchaseId: s.purchaseId, priceInr: s.priceInr }))
        .sort((a, b) => b.id - a.id);
    },

    async findPurchaseByKey(businessId, key) {
      return purchaseKeys.get(`${businessId}:${key}`) ?? null;
    },

    async createPurchase({ businessId, plan, key, provider = null, platform = null }) {
      const purchase = {
        id: crypto.randomUUID(),
        businessId,
        planId: plan.id,
        planName: plan.name,
        planVersion: plan.version ?? 1,
        durationDays: plan.durationDays,
        contactLimit: plan.contactLimit ?? null,
        amountInr: plan.priceInr,
        currency: "INR",
        status: "created",
        provider,
        providerRef: null,
        providerPaymentId: null,
        checkoutUrl: null,
        platform,
        refundedAmountInr: 0,
        storeTransactionId: null,
        createdAt: now(),
        settledAt: null,
        statusHistory: [{ status: "created", at: now(), reason: null }],
      };
      purchases.set(purchase.id, purchase);
      purchaseKeys.set(`${businessId}:${key}`, purchase);
      writeAudit({
        actor: `user:${businessId}`,
        action: "payment.created",
        purchaseId: purchase.id,
        businessId,
        toStatus: "created",
        detail: { planId: plan.id, planVersion: purchase.planVersion },
      });
      return { purchase, created: true };
    },

    async getPurchase(id) {
      return purchases.get(id) ?? null;
    },

    async findPurchaseByProviderRef(provider, ref) {
      return [...purchases.values()].find((p) => p.provider === provider && p.providerRef === ref) ?? null;
    },

    async findPurchaseByProviderPayment(provider, paymentId) {
      return (
        [...purchases.values()].find(
          (p) => p.provider === provider && p.providerPaymentId === paymentId,
        ) ?? null
      );
    },

    async findPurchaseByStoreTransaction(transactionId) {
      return [...purchases.values()].find((p) => p.storeTransactionId === transactionId) ?? null;
    },

    async revokeSubscription(id, { reason, actor = "system", note = null }) {
      const s = subs.find((x) => x.id === id);
      if (!s || s.cancelledAt != null) return false;
      s.cancelledAt = now();
      s.cancelReason = reason;
      writeAudit({
        actor,
        action: "subscription.revoked",
        purchaseId: s.purchaseId,
        subscriptionId: id,
        businessId: s.businessId,
        detail: { reason, note },
      });
      return { businessId: s.businessId, planName: s.planName };
    },

    async listPurchases(businessId, { limit = 50 } = {}) {
      return [...purchases.values()]
        .filter((p) => p.businessId === businessId)
        .sort((a, b) => b.createdAt - a.createdAt)
        .slice(0, limit);
    },

    async hasPendingPurchase(businessId) {
      return [...purchases.values()].some(
        (p) => p.businessId === businessId && OPEN.includes(p.status),
      );
    },

    async expirePending(cutoffMs) {
      for (const p of purchases.values()) {
        if (["created", "pending"].includes(p.status) && p.createdAt <= cutoffMs) {
          move(p, "cancelled", { reason: "expired" });
        }
      }
    },

    // Atomic conditional change of a purchase's status (and optional extra fields).
    async transitionPurchase(id, { from, to, reason = null, actor = "system", set = {} }) {
      const p = purchases.get(id);
      if (!p || !from.includes(p.status)) return null;
      Object.assign(p, set);
      return move(p, to, { reason, actor });
    },

    async attachProvider(id, { providerRef = null, checkoutUrl = null }) {
      const p = purchases.get(id);
      if (!p) return null;
      if (providerRef) p.providerRef = providerRef;
      if (checkoutUrl) p.checkoutUrl = checkoutUrl;
      if (p.status === "created") move(p, "pending", { reason: "checkout_issued" });
      return p;
    },

    // Only a verified payment may call this. The new period is queued after any
    // running one. A store transaction or gateway payment id settles one purchase.
    async activatePurchase(
      id,
      { storeTransactionId = null, providerPaymentId = null, actor = "system" } = {},
    ) {
      const p = purchases.get(id);
      if (!p || !SETTLEABLE.includes(p.status)) return null;
      if (storeTransactionId && usedStoreTransactions.has(storeTransactionId)) return null;
      const paymentKey = providerPaymentId && `${p.provider}:${providerPaymentId}`;
      if (paymentKey && usedProviderPayments.has(paymentKey)) return null;
      if (storeTransactionId) usedStoreTransactions.add(storeTransactionId);
      if (storeTransactionId) p.storeTransactionId = storeTransactionId;
      if (paymentKey) {
        usedProviderPayments.add(paymentKey);
        p.providerPaymentId = providerPaymentId;
      }
      const mine = forBusiness(p.businessId).filter((s) => s.cancelledAt == null);
      const t = now();
      const prevEnd = Math.max(0, ...mine.map((s) => s.expiresAt));
      const from = prevEnd > t ? prevEnd : t;
      const next = {
        id: ++subSeq,
        businessId: p.businessId,
        purchaseId: p.id,
        planId: p.planId,
        planName: p.planName,
        priceInr: p.amountInr,
        startsAt: from,
        expiresAt: from + p.durationDays * DAY_MS,
        limit: p.contactLimit ?? null,
        contacted: new Set(),
        unlocked: new Set(),
        cancelledAt: null,
        cancelReason: null,
      };
      subs.push(next);
      move(p, "paid", { actor });
      writeAudit({
        actor,
        action: "subscription.activated",
        purchaseId: p.id,
        subscriptionId: next.id,
        businessId: p.businessId,
        detail: { expiresAt: next.expiresAt },
      });
      return pickEntitlement(forBusiness(p.businessId).map(record), now());
    },

    // Creates a refund request, refusing amounts that exceed what is left to refund.
    async createRefund({ purchaseId, amountInr, reason = null, requestedBy = null }) {
      const p = purchases.get(purchaseId);
      if (!p || !["paid", "partially_refunded"].includes(p.status)) {
        return { error: "not_refundable" };
      }
      const outstanding = [...refunds.values()]
        .filter((r) => r.purchaseId === purchaseId && ["requested", "processing"].includes(r.status))
        .reduce((sum, r) => sum + r.amountInr, 0);
      const left = p.amountInr - p.refundedAmountInr - outstanding;
      const amount = amountInr ?? left;
      if (!Number.isInteger(amount) || amount < 1 || amount > left) {
        return { error: "amount" };
      }
      const refund = {
        id: crypto.randomUUID(),
        purchaseId,
        businessId: p.businessId,
        amountInr: amount,
        currency: p.currency,
        status: "requested",
        reason,
        providerRefundId: null,
        requestedBy,
        requestedAt: now(),
        processedAt: null,
      };
      refunds.set(refund.id, refund);
      writeAudit({
        actor: requestedBy ? `admin:${requestedBy}` : "system",
        action: "refund.requested",
        purchaseId,
        businessId: p.businessId,
        detail: { amountInr: amount, reason },
      });
      return { refund };
    },

    async updateRefund(id, { status, providerRefundId = null }) {
      const r = refunds.get(id);
      if (!r) return null;
      r.status = status;
      if (providerRefundId) r.providerRefundId = providerRefundId;
      return r;
    },

    async listRefunds(purchaseId) {
      return [...refunds.values()].filter((r) => r.purchaseId === purchaseId);
    },

    // Records a refund the provider has completed. Safe to repeat: one provider
    // refund id counts once. A full refund revokes the subscription it paid for.
    async settleRefund({ purchaseId, providerRefundId, amountInr, refundId = null, actor = "system" }) {
      const p = purchases.get(purchaseId);
      if (!p || !["paid", "partially_refunded", "refunded"].includes(p.status)) return null;
      let r =
        (refundId && refunds.get(refundId)) ||
        [...refunds.values()].find((x) => x.providerRefundId === providerRefundId);
      if (r?.status === "processed") return { purchase: p, refund: r, revoked: false, duplicate: true };
      if (!r) {
        r = {
          id: crypto.randomUUID(),
          purchaseId,
          businessId: p.businessId,
          currency: p.currency,
          reason: null,
          requestedBy: null,
          requestedAt: now(),
        };
        refunds.set(r.id, r);
      }
      Object.assign(r, { amountInr, providerRefundId, status: "processed", processedAt: now() });
      const total = [...refunds.values()]
        .filter((x) => x.purchaseId === purchaseId && x.status === "processed")
        .reduce((sum, x) => sum + x.amountInr, 0);
      p.refundedAmountInr = Math.min(total, p.amountInr);
      const full = p.refundedAmountInr >= p.amountInr;
      move(p, full ? "refunded" : "partially_refunded", { actor, reason: "refund_processed" });
      if (full) revoke(p.id, "refunded");
      return { purchase: p, refund: r, revoked: full, duplicate: false };
    },

    async beginPaymentEvent({ provider, eventId, type, purchaseId = null }) {
      const key = `${provider}:${eventId}`;
      const seen = events.get(key);
      if (seen && !["deferred", "error"].includes(seen.outcome)) return { state: "duplicate" };
      if (seen) {
        seen.attempts += 1;
        return { state: "retry" };
      }
      events.set(key, { provider, eventId, type, purchaseId, outcome: "received", attempts: 1, receivedAt: now() });
      return { state: "new" };
    },

    async finishPaymentEvent({ provider, eventId, outcome, detail = null, purchaseId = null }) {
      const e = events.get(`${provider}:${eventId}`);
      if (!e) return;
      Object.assign(e, { outcome, detail, processedAt: now() });
      if (purchaseId) e.purchaseId = purchaseId;
    },

    async writeAudit(entry) {
      writeAudit(entry);
    },

    // A notification with a dedupe key is stored once per business.
    async addNotification({ businessId, kind, dedupeKey = null, data = {} }) {
      if (dedupeKey && notifications.some((n) => n.businessId === businessId && n.dedupeKey === dedupeKey)) {
        return null;
      }
      const n = { id: crypto.randomUUID(), businessId, kind, dedupeKey, data, createdAt: now(), readAt: null };
      notifications.push(n);
      return n;
    },

    async listNotifications(businessId, { limit = 50 } = {}) {
      return notifications
        .filter((n) => n.businessId === businessId)
        .sort((a, b) => b.createdAt - a.createdAt)
        .slice(0, limit)
        .map(({ dedupeKey, ...n }) => n);
    },

    async markNotificationsRead(businessId, ids = null) {
      let changed = 0;
      for (const n of notifications) {
        if (n.businessId !== businessId || n.readAt != null) continue;
        if (ids && !ids.includes(n.id)) continue;
        n.readAt = now();
        changed += 1;
      }
      return changed;
    },

    // Dev shortcut behind the `business:<id>:subscribed` token.
    async devSubscribe(businessId) {
      if (forBusiness(businessId).length) return;
      subs.push({
        id: ++subSeq,
        businessId,
        purchaseId: null,
        planId: "dev",
        planName: "Dev plan",
        priceInr: 0,
        startsAt: now(),
        expiresAt: now() + 30 * DAY_MS,
        limit: null,
        contacted: new Set(),
        unlocked: new Set(),
        cancelledAt: null,
        cancelReason: null,
      });
    },

    // Counts a worker once per unbroken subscription run; the limit is checked
    // before anything is added, so a refused call changes nothing.
    async recordContact(subscriptionId, workerId) {
      const s = subs.find((x) => x.id === subscriptionId);
      if (!s) return false;
      const chain = contiguousChain(forBusiness(s.businessId).map(record), record(s));
      if (subs.some((x) => chain.includes(x.id) && x.unlocked.has(workerId))) return true;
      if (s.limit != null && s.contacted.size >= s.limit) return false;
      s.contacted.add(workerId);
      s.unlocked.add(workerId);
      return true;
    },
  };
}

module.exports = { createMemoryStore, DAY_MS };
