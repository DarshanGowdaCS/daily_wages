"use strict";
// Plans, purchases (the payment ledger), subscriptions, refunds, provider events
// and the billing audit trail, on MongoDB. Every change of money state runs in a
// transaction together with its audit row, so the trail cannot disagree with the
// data.
const crypto = require("node:crypto");
const { withTransaction, nextId, isDuplicateKey } = require("../mongo/db");
const { pickEntitlement, contiguousChain } = require("../billing/entitlement");

const DAY_MS = 24 * 60 * 60 * 1000;
const OPEN = ["created", "pending", "processing"];
// A late, provider-confirmed payment may still settle a purchase that was timed out.
const SETTLEABLE = [...OPEN, "cancelled", "failed"];

const toPurchase = (p) =>
  p && {
    id: p._id,
    businessId: p.business_id,
    planId: p.plan_id,
    planName: p.plan_name,
    planVersion: p.plan_version ?? 1,
    durationDays: p.duration_days,
    contactLimit: p.contact_limit ?? null,
    amountInr: p.amount_inr,
    currency: p.currency ?? "INR",
    status: p.status,
    provider: p.provider ?? null,
    providerRef: p.provider_ref ?? null,
    providerPaymentId: p.provider_payment_id ?? null,
    checkoutUrl: p.checkout_url ?? null,
    platform: p.platform ?? null,
    refundedAmountInr: p.refunded_amount_inr ?? 0,
    createdAt: p.created_at.getTime(),
    settledAt: p.settled_at ? p.settled_at.getTime() : null,
    statusHistory: (p.status_history ?? []).map((h) => ({
      status: h.status,
      at: h.at.getTime(),
      reason: h.reason ?? null,
    })),
  };

const toRefund = (r) =>
  r && {
    id: r._id,
    purchaseId: r.purchase_id,
    businessId: r.business_id,
    amountInr: r.amount_inr,
    currency: r.currency,
    status: r.status,
    reason: r.reason ?? null,
    providerRefundId: r.provider_refund_id ?? null,
    requestedBy: r.requested_by ?? null,
    requestedAt: r.requested_at.getTime(),
    processedAt: r.processed_at ? r.processed_at.getTime() : null,
  };

const toPlan = (p) =>
  p && {
    id: p._id,
    name: p.name,
    description: p.description ?? null,
    priceInr: p.price_inr,
    currency: p.currency ?? "INR",
    durationDays: p.duration_days,
    contactLimit: p.contact_limit ?? null,
    benefits: p.benefits,
    recommended: p.recommended,
    version: p.version ?? 1,
    billingProvider: p.billing_provider ?? "default",
    googleProductId: p.google_product_id ?? null,
    appleProductId: p.apple_product_id ?? null,
  };

const toRecord = (s) => ({
  id: s._id,
  planId: s.plan_id,
  planName: s.plan_name,
  startsAt: s.starts_at.getTime(),
  expiresAt: s.expires_at.getTime(),
  limit: s.contact_limit ?? null,
  contacted: s.contacted_count,
  cancelledAt: s.cancelled_at ? s.cancelled_at.getTime() : null,
  cancelReason: s.cancel_reason ?? null,
});

// Camel-case fields a caller may set while changing a purchase's status.
const SETTABLE = {
  providerRef: "provider_ref",
  providerPaymentId: "provider_payment_id",
  storeTransactionId: "store_transaction_id",
  checkoutUrl: "checkout_url",
};

function createBillingMethods({ client, db, now = Date.now }) {
  const at = (ms) => new Date(ms ?? now());
  const c = (name) => db.collection(name);

  function writeAudit(entry, session) {
    return c("billing_audit_logs").insertOne(
      {
        _id: crypto.randomUUID(),
        actor: entry.actor ?? "system",
        action: entry.action,
        purchase_id: entry.purchaseId ?? null,
        subscription_id: entry.subscriptionId ?? null,
        business_id: entry.businessId,
        from_status: entry.fromStatus ?? null,
        to_status: entry.toStatus ?? null,
        detail: entry.detail ?? null,
        at: at(),
      },
      { session },
    );
  }

  // Conditional status change with history and audit; null if the purchase is not
  // in one of the `from` states. Must run inside the given session.
  async function move(session, id, { from, to, reason = null, actor = "system", set = {} }) {
    const fields = {};
    for (const [key, column] of Object.entries(SETTABLE)) {
      if (set[key] != null) fields[column] = set[key];
    }
    if (!OPEN.includes(to)) fields.settled_at = at();
    const before = await c("purchases").findOneAndUpdate(
      { _id: id, status: { $in: from } },
      {
        $set: { ...fields, status: to },
        $push: { status_history: { status: to, at: at(), reason } },
      },
      { returnDocument: "before", session },
    );
    if (!before) return null;
    await writeAudit(
      {
        actor,
        action: `payment.${to}`,
        purchaseId: id,
        businessId: before.business_id,
        fromStatus: before.status,
        toStatus: to,
        detail: reason ? { reason } : null,
      },
      session,
    );
    return toPurchase(await c("purchases").findOne({ _id: id }, { session }));
  }

  const recordsFor = (businessId, session) =>
    c("subscriptions").find({ business_id: businessId }, { session }).toArray();

  return {
    async listPlans() {
      const rows = await c("subscription_plans")
        .find({
          is_active: true,
          $or: [{ effective_from: null }, { effective_from: { $lte: at() } }],
        })
        .sort({ display_order: 1, _id: 1 })
        .toArray();
      return rows.map(toPlan);
    },

    async getPlan(id) {
      return (
        toPlan(
          await c("subscription_plans").findOne({
            _id: id,
            is_active: true,
            $or: [{ effective_from: null }, { effective_from: { $lte: at() } }],
          }),
        ) ?? null
      );
    },

    async currentSubscription(businessId) {
      return pickEntitlement((await recordsFor(businessId)).map(toRecord), now());
    },

    async listSubscriptions(businessId) {
      const rows = await recordsFor(businessId);
      return rows
        .map((s) => ({ ...toRecord(s), purchaseId: s.purchase_id ?? null, priceInr: s.price_inr }))
        .sort((a, b) => b.id - a.id);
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
    async createPurchase({ businessId, plan, key, provider = null, platform = null }) {
      const t = at();
      const doc = {
        _id: crypto.randomUUID(),
        business_id: businessId,
        plan_id: plan.id,
        plan_name: plan.name,
        plan_version: plan.version ?? 1,
        duration_days: plan.durationDays,
        contact_limit: plan.contactLimit ?? null,
        amount_inr: plan.priceInr,
        currency: "INR",
        status: "created",
        idempotency_key: key,
        store_transaction_id: null,
        provider,
        provider_ref: null,
        provider_payment_id: null,
        checkout_url: null,
        platform,
        refunded_amount_inr: 0,
        status_history: [{ status: "created", at: t, reason: null }],
        created_at: t,
        settled_at: null,
      };
      try {
        await withTransaction(client, async (session) => {
          await c("purchases").insertOne(doc, { session });
          await writeAudit(
            {
              actor: `user:${businessId}`,
              action: "payment.created",
              purchaseId: doc._id,
              businessId,
              toStatus: "created",
              detail: { planId: plan.id, planVersion: doc.plan_version },
            },
            session,
          );
        });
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

    async findPurchaseByProviderRef(provider, ref) {
      return toPurchase(await c("purchases").findOne({ provider, provider_ref: ref })) ?? null;
    },

    async findPurchaseByProviderPayment(provider, paymentId) {
      return (
        toPurchase(await c("purchases").findOne({ provider, provider_payment_id: paymentId })) ?? null
      );
    },

    async findPurchaseByStoreTransaction(transactionId) {
      return toPurchase(await c("purchases").findOne({ store_transaction_id: transactionId })) ?? null;
    },

    async revokeSubscription(id, { reason, actor = "system", note = null }) {
      return withTransaction(client, async (session) => {
        const s = await c("subscriptions").findOneAndUpdate(
          { _id: id, cancelled_at: null },
          { $set: { cancelled_at: at(), cancel_reason: reason } },
          { session },
        );
        if (!s) return false;
        await writeAudit(
          {
            actor,
            action: "subscription.revoked",
            purchaseId: s.purchase_id ?? null,
            subscriptionId: id,
            businessId: s.business_id,
            detail: { reason, note },
          },
          session,
        );
        return { businessId: s.business_id, planName: s.plan_name };
      });
    },

    async listPurchases(businessId, { limit = 50 } = {}) {
      const rows = await c("purchases")
        .find({ business_id: businessId })
        .sort({ created_at: -1 })
        .limit(limit)
        .toArray();
      return rows.map(toPurchase);
    },

    async hasPendingPurchase(businessId) {
      return (
        (await c("purchases").countDocuments(
          { business_id: businessId, status: { $in: OPEN } },
          { limit: 1 },
        )) > 0
      );
    },

    async expirePending(cutoffMs) {
      const stale = await c("purchases")
        .find({ status: { $in: ["created", "pending"] }, created_at: { $lte: at(cutoffMs) } })
        .project({ _id: 1 })
        .limit(200)
        .toArray();
      for (const { _id } of stale) {
        await withTransaction(client, (session) =>
          move(session, _id, { from: ["created", "pending"], to: "cancelled", reason: "expired" }),
        );
      }
    },

    // Atomic conditional change of a purchase's status (and optional extra fields).
    async transitionPurchase(id, { from, to, reason = null, actor = "system", set = {} }) {
      return withTransaction(client, (session) => move(session, id, { from, to, reason, actor, set }));
    },

    async attachProvider(id, { providerRef = null, checkoutUrl = null }) {
      return withTransaction(client, async (session) => {
        const fields = {};
        if (providerRef) fields.provider_ref = providerRef;
        if (checkoutUrl) fields.checkout_url = checkoutUrl;
        if (Object.keys(fields).length) {
          await c("purchases").updateOne({ _id: id }, { $set: fields }, { session });
        }
        const moved = await move(session, id, {
          from: ["created"],
          to: "pending",
          reason: "checkout_issued",
        });
        return moved ?? toPurchase(await c("purchases").findOne({ _id: id }, { session }));
      });
    },

    // Marks the purchase paid and creates the subscription in one transaction.
    // A store transaction or gateway payment id can settle only one purchase.
    async activatePurchase(
      id,
      { storeTransactionId = null, providerPaymentId = null, actor = "system" } = {},
    ) {
      const open = await c("purchases").findOne({ _id: id, status: { $in: SETTLEABLE } });
      if (!open) return null;
      const subscriptionId = await nextId(db, "subscriptions");
      try {
        return await withTransaction(client, async (session) => {
          const paid = await move(session, id, {
            from: SETTLEABLE,
            to: "paid",
            actor,
            set: { storeTransactionId, providerPaymentId },
          });
          if (!paid) return null;
          // Two purchases for one business serialize here: both write this
          // document, so one waits and re-reads the other's subscription.
          await c("counters").updateOne(
            { _id: `subscription_lock:${paid.businessId}` },
            { $inc: { seq: 1 } },
            { upsert: true, session },
          );
          const prev = await c("subscriptions")
            .find({ business_id: paid.businessId, cancelled_at: null }, { session })
            .sort({ expires_at: -1 })
            .limit(1)
            .next();
          const t = now();
          const prevEnd = prev ? prev.expires_at.getTime() : 0;
          const from = prevEnd > t ? prevEnd : t;
          const expires = from + paid.durationDays * DAY_MS;
          await c("subscriptions").insertOne(
            {
              _id: subscriptionId,
              business_id: paid.businessId,
              purchase_id: id,
              plan_id: paid.planId,
              plan_name: paid.planName,
              price_inr: paid.amountInr,
              duration_days: paid.durationDays,
              contact_limit: paid.contactLimit,
              contacted_count: 0,
              starts_at: at(from),
              expires_at: at(expires),
              cancelled_at: null,
              cancel_reason: null,
              created_at: at(),
            },
            { session },
          );
          await writeAudit(
            {
              actor,
              action: "subscription.activated",
              purchaseId: id,
              subscriptionId,
              businessId: paid.businessId,
              detail: { expiresAt: new Date(expires).toISOString() },
            },
            session,
          );
          return pickEntitlement((await recordsFor(paid.businessId, session)).map(toRecord), now());
        });
      } catch (error) {
        if (isDuplicateKey(error)) return null;
        throw error;
      }
    },

    // Creates a refund request, refusing amounts that exceed what is left to refund.
    async createRefund({ purchaseId, amountInr, reason = null, requestedBy = null }) {
      return withTransaction(client, async (session) => {
        // Serializes concurrent requests for the same purchase.
        const p = await c("purchases").findOneAndUpdate(
          { _id: purchaseId, status: { $in: ["paid", "partially_refunded"] } },
          { $inc: { refund_requests: 1 } },
          { returnDocument: "after", session },
        );
        if (!p) return { error: "not_refundable" };
        const [{ total = 0 } = {}] = await c("refunds")
          .aggregate(
            [
              { $match: { purchase_id: purchaseId, status: { $in: ["requested", "processing"] } } },
              { $group: { _id: null, total: { $sum: "$amount_inr" } } },
            ],
            { session },
          )
          .toArray();
        const left = p.amount_inr - (p.refunded_amount_inr ?? 0) - total;
        const amount = amountInr ?? left;
        if (!Number.isInteger(amount) || amount < 1 || amount > left) return { error: "amount" };
        const doc = {
          _id: crypto.randomUUID(),
          purchase_id: purchaseId,
          business_id: p.business_id,
          amount_inr: amount,
          currency: p.currency ?? "INR",
          status: "requested",
          reason,
          provider_refund_id: null,
          requested_by: requestedBy,
          requested_at: at(),
          processed_at: null,
        };
        await c("refunds").insertOne(doc, { session });
        await writeAudit(
          {
            actor: requestedBy ? `admin:${requestedBy}` : "system",
            action: "refund.requested",
            purchaseId,
            businessId: p.business_id,
            detail: { amountInr: amount, reason },
          },
          session,
        );
        return { refund: toRefund(doc) };
      });
    },

    async updateRefund(id, { status, providerRefundId = null }) {
      const set = { status };
      if (providerRefundId) set.provider_refund_id = providerRefundId;
      const r = await c("refunds").findOneAndUpdate(
        { _id: id },
        { $set: set },
        { returnDocument: "after" },
      );
      return toRefund(r) ?? null;
    },

    async listRefunds(purchaseId) {
      const rows = await c("refunds").find({ purchase_id: purchaseId }).sort({ requested_at: 1 }).toArray();
      return rows.map(toRefund);
    },

    // Records a refund the provider has completed. Safe to repeat: one provider
    // refund id counts once. A full refund revokes the subscription it paid for.
    async settleRefund({ purchaseId, providerRefundId, amountInr, refundId = null, actor = "system" }) {
      try {
        return await withTransaction(client, async (session) => {
          const p = await c("purchases").findOne(
            { _id: purchaseId, status: { $in: ["paid", "partially_refunded", "refunded"] } },
            { session },
          );
          if (!p) return null;
          let r =
            (refundId && (await c("refunds").findOne({ _id: refundId }, { session }))) ||
            (providerRefundId &&
              (await c("refunds").findOne({ provider_refund_id: providerRefundId }, { session })));
          if (r?.status === "processed") {
            return {
              purchase: toPurchase(p),
              refund: toRefund(r),
              revoked: false,
              duplicate: true,
            };
          }
          const t = at();
          if (r) {
            await c("refunds").updateOne(
              { _id: r._id },
              {
                $set: {
                  amount_inr: amountInr,
                  provider_refund_id: providerRefundId,
                  status: "processed",
                  processed_at: t,
                },
              },
              { session },
            );
          } else {
            r = {
              _id: crypto.randomUUID(),
              purchase_id: purchaseId,
              business_id: p.business_id,
              currency: p.currency ?? "INR",
              reason: null,
              requested_by: null,
              requested_at: t,
            };
            await c("refunds").insertOne(
              {
                ...r,
                amount_inr: amountInr,
                provider_refund_id: providerRefundId,
                status: "processed",
                processed_at: t,
              },
              { session },
            );
          }
          const [{ total = 0 } = {}] = await c("refunds")
            .aggregate(
              [
                { $match: { purchase_id: purchaseId, status: "processed" } },
                { $group: { _id: null, total: { $sum: "$amount_inr" } } },
              ],
              { session },
            )
            .toArray();
          const refunded = Math.min(total, p.amount_inr);
          const full = refunded >= p.amount_inr;
          await c("purchases").updateOne(
            { _id: purchaseId },
            { $set: { refunded_amount_inr: refunded } },
            { session },
          );
          const moved = await move(session, purchaseId, {
            from: ["paid", "partially_refunded", "refunded"],
            to: full ? "refunded" : "partially_refunded",
            actor,
            reason: "refund_processed",
          });
          if (full) {
            const revoked = await c("subscriptions").updateMany(
              { purchase_id: purchaseId, cancelled_at: null },
              { $set: { cancelled_at: t, cancel_reason: "refunded" } },
              { session },
            );
            if (revoked.modifiedCount) {
              await writeAudit(
                {
                  actor,
                  action: "subscription.revoked",
                  purchaseId,
                  businessId: p.business_id,
                  detail: { reason: "refunded" },
                },
                session,
              );
            }
          }
          return {
            purchase: moved,
            refund: toRefund(await c("refunds").findOne({ provider_refund_id: providerRefundId }, { session })),
            revoked: full,
            duplicate: false,
          };
        });
      } catch (error) {
        if (isDuplicateKey(error)) return null;
        throw error;
      }
    },

    // Provider events are recorded by id. A redelivered or concurrent event is a
    // duplicate; one that previously failed or was deferred may be tried again.
    async beginPaymentEvent({ provider, eventId, type, purchaseId = null }) {
      const _id = `${provider}:${eventId}`;
      try {
        await c("payment_events").insertOne({
          _id,
          provider,
          event_id: eventId,
          event_type: type,
          purchase_id: purchaseId,
          outcome: "received",
          detail: null,
          attempts: 1,
          received_at: at(),
          processed_at: null,
        });
        return { state: "new" };
      } catch (error) {
        if (!isDuplicateKey(error)) throw error;
      }
      const retry = await c("payment_events").updateOne(
        { _id, outcome: { $in: ["deferred", "error"] } },
        { $set: { outcome: "received", processed_at: null }, $inc: { attempts: 1 } },
      );
      return { state: retry.modifiedCount ? "retry" : "duplicate" };
    },

    async finishPaymentEvent({ provider, eventId, outcome, detail = null, purchaseId = null }) {
      const set = { outcome, detail: detail && detail.slice(0, 200), processed_at: at() };
      if (purchaseId) set.purchase_id = purchaseId;
      await c("payment_events").updateOne({ _id: `${provider}:${eventId}` }, { $set: set });
    },

    async writeAudit(entry) {
      await writeAudit(entry);
    },

    async addNotification({ businessId, kind, dedupeKey = null, data = {} }) {
      const doc = {
        _id: crypto.randomUUID(),
        business_id: businessId,
        kind,
        data,
        dedupe_key: dedupeKey,
        created_at: at(),
        read_at: null,
      };
      try {
        await c("notifications").insertOne(doc);
      } catch (error) {
        if (isDuplicateKey(error)) return null;
        throw error;
      }
      return { id: doc._id, businessId, kind, data, createdAt: doc.created_at.getTime(), readAt: null };
    },

    async listNotifications(businessId, { limit = 50 } = {}) {
      const rows = await c("notifications")
        .find({ business_id: businessId })
        .sort({ created_at: -1 })
        .limit(limit)
        .toArray();
      return rows.map((r) => ({
        id: r._id,
        businessId: r.business_id,
        kind: r.kind,
        data: r.data,
        createdAt: r.created_at.getTime(),
        readAt: r.read_at ? r.read_at.getTime() : null,
      }));
    },

    async markNotificationsRead(businessId, ids = null) {
      const filter = { business_id: businessId, read_at: null, ...(ids ? { _id: { $in: ids } } : {}) };
      const out = await c("notifications").updateMany(filter, { $set: { read_at: at() } });
      return out.modifiedCount;
    },

    // Counts a worker once per unbroken subscription run. The limit check and the
    // counter increment are one atomic update, so concurrent calls cannot exceed it.
    async recordContact(subscriptionId, workerId) {
      return withTransaction(client, async (session) => {
        const eventId = `${subscriptionId}:${workerId}`;
        if (await c("contact_events").findOne({ _id: eventId }, { session })) return true;
        const target = await c("subscriptions").findOne({ _id: subscriptionId }, { session });
        if (!target) return false;
        const chain = contiguousChain(
          (await recordsFor(target.business_id, session)).map(toRecord),
          toRecord(target),
        );
        if (
          chain.length > 1 &&
          (await c("contact_events").findOne(
            { worker_id: workerId, subscription_id: { $in: chain } },
            { session },
          ))
        ) {
          return true;
        }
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
            business_id: target.business_id,
            first_contacted_at: at(),
          },
          { session },
        );
        return true;
      });
    },
  };
}

module.exports = { createBillingMethods, toPurchase, toRefund, toPlan };
