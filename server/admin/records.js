"use strict";
// Administrator views and actions over the mobile data: workers, businesses,
// subscriptions, payments and the plan catalogue. Every write is audited, and
// lists never include full phone numbers or exact locations.
const { can } = require("./permissions");
const { withTransaction, isDuplicateKey } = require("../mongo/db");

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const PLAN_ID = /^[a-z][a-z0-9_]{1,39}$/;
const PRODUCT_ID = /^[A-Za-z0-9._-]{1,120}$/;
const PLAN_PROVIDERS = ["default", "razorpay", "google_play", "app_store"];
const PAYMENT_STATUSES = [
  "created", "pending", "processing", "paid", "failed", "cancelled", "refunded", "partially_refunded",
];
// Statuses whose money was actually collected (refunds are subtracted separately).
const COLLECTED = ["paid", "partially_refunded", "refunded"];
const escapeRegex = (value) => value.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
const maskPhone = (phone) => (phone ? `+91 ******${phone.slice(-4)}` : null);

function textFilter(url, key, max = 100) {
  return (url.searchParams.get(key) ?? "").trim().slice(0, max);
}

function oneOf(url, key, allowed) {
  const value = url.searchParams.get(key);
  return allowed.includes(value) ? value : null;
}

function validBenefits(value) {
  return (
    Array.isArray(value) &&
    value.length <= 10 &&
    value.every((v) => typeof v === "string" && v.trim().length > 0 && v.length <= 120)
  );
}

function planProblem(p, { partial }) {
  const has = (k) => p[k] !== undefined;
  if (!partial || has("name")) {
    if (typeof p.name !== "string" || p.name.trim().length < 1 || p.name.length > 80) return "name";
  }
  if (!partial || has("priceInr")) {
    if (!Number.isInteger(p.priceInr) || p.priceInr < 0 || p.priceInr > 1_000_000) return "priceInr";
  }
  if (!partial || has("durationDays")) {
    if (!Number.isInteger(p.durationDays) || p.durationDays < 1 || p.durationDays > 3660)
      return "durationDays";
  }
  if (has("contactLimit") && p.contactLimit !== null) {
    if (!Number.isInteger(p.contactLimit) || p.contactLimit < 1 || p.contactLimit > 100000)
      return "contactLimit";
  }
  if (has("benefits") && !validBenefits(p.benefits)) return "benefits";
  if (has("recommended") && typeof p.recommended !== "boolean") return "recommended";
  if (has("isActive") && typeof p.isActive !== "boolean") return "isActive";
  if (has("displayOrder")) {
    if (!Number.isInteger(p.displayOrder) || p.displayOrder < 0 || p.displayOrder > 9999)
      return "displayOrder";
  }
  if (has("description") && p.description !== null) {
    if (typeof p.description !== "string" || p.description.length > 300) return "description";
  }
  if (has("billingProvider") && !PLAN_PROVIDERS.includes(p.billingProvider)) return "billingProvider";
  for (const key of ["googleProductId", "appleProductId"]) {
    if (has(key) && p[key] !== null && !(typeof p[key] === "string" && PRODUCT_ID.test(p[key])))
      return key;
  }
  return null;
}

function productProblem(p) {
  if (p.billingProvider === "google_play" && !p.googleProductId) return "googleProductId";
  if (p.billingProvider === "app_store" && !p.appleProductId) return "appleProductId";
  return null;
}

function createAdminRecords({ client, db, now = Date.now, billing = null }) {
  const c = (name) => db.collection(name);
  const textRegex = (value) => new RegExp(escapeRegex(value), "i");

  // Runs an aggregation, then returns one page plus the total, in the shape
  // every administrator list uses. `after` runs only on the page's rows.
  async function page(res, id, h, collection, base, sort, url, map = (r) => r, after = []) {
    const { limit, offset } = h.pageArgs(url);
    const [out] = await c(collection)
      .aggregate([
        ...base,
        {
          $facet: {
            total: [{ $count: "n" }],
            items: [{ $sort: sort }, { $skip: offset }, { $limit: limit }, ...after],
          },
        },
      ])
      .toArray();
    const total = out.total[0]?.n ?? 0;
    const rows = out.items.map(map);
    return h.reply(
      res,
      200,
      {
        items: rows,
        nextCursor: offset + rows.length < total ? String(offset + rows.length) : null,
        total,
      },
      id,
    );
  }

  // Name or the last 4-10 digits of the phone number.
  const searchMatch = (search, nameField, phoneField) => {
    if (!search) return [];
    const or = [{ [nameField]: textRegex(search) }];
    if (/^[0-9]{4,10}$/.test(search)) or.push({ [phoneField]: new RegExp(`${search}$`) });
    return [{ $match: { $or: or } }];
  };

  const deny = (h, res, id, what) =>
    h.fail(res, 403, "forbidden", `You do not have permission to ${what}.`, id);

  async function listWorkers(url, res, user, id, h) {
    if (!can(user, "workers.read")) return deny(h, res, id, "view workers");
    const search = textFilter(url, "search");
    const skillId = /^[A-Za-z][A-Za-z0-9_]{1,39}$/.test(url.searchParams.get("skillId") ?? "")
      ? url.searchParams.get("skillId")
      : null;
    const available = { available: true, unavailable: false }[url.searchParams.get("availability")] ?? null;
    const accountStatus = oneOf(url, "accountStatus", ["active", "blocked"]);
    const match = {};
    if (skillId) match.skills = skillId;
    if (available !== null) match.available = available;
    const userMatch = { "user.role": "worker", "user.status": accountStatus ?? { $ne: "deleted" } };
    return page(
      res,
      id,
      h,
      "workers",
      [
        { $match: match },
        { $lookup: { from: "mobile_users", localField: "user_id", foreignField: "_id", as: "user" } },
        { $unwind: "$user" },
        { $match: userMatch },
        ...searchMatch(search, "user.display_name", "user.phone"),
      ],
      { "user.created_at": -1, "user._id": 1 },
      url,
      (r) => {
        const [lng, lat] = r.location?.coordinates ?? [null, null];
        const names = new Map(r.skillDocs.map((s) => [s._id, s]));
        const skillNames = [...r.skills]
          .map((sid) => names.get(sid) ?? { _id: sid, display_order: 0, names: {} })
          .sort((a, b) => a.display_order - b.display_order || (a._id < b._id ? -1 : 1))
          .map((s) => s.names?.en ?? s._id);
        return {
          id: r.user._id,
          displayName: r.user.display_name || "(no name)",
          phone: maskPhone(r.user.phone),
          skillNames,
          // Rounded to about a kilometre; exact positions are never shown.
          region: lat == null ? null : `${lat.toFixed(2)}, ${lng.toFixed(2)}`,
          availabilityStatus: r.available ? "available" : "unavailable",
          accountStatus: r.user.status,
          registeredAt: r.user.created_at,
        };
      },
      [{ $lookup: { from: "skills", localField: "skills", foreignField: "_id", as: "skillDocs" } }],
    );
  }

  const nameOf = {
    $cond: [
      { $gt: [{ $strLenCP: { $ifNull: ["$bz.business_name", ""] } }, 0] },
      "$bz.business_name",
      {
        $cond: [
          { $gt: [{ $strLenCP: { $ifNull: ["$user.display_name", ""] } }, 0] },
          "$user.display_name",
          "(no name)",
        ],
      },
    ],
  };

  async function listBusinesses(url, res, user, id, h) {
    if (!can(user, "businesses.read")) return deny(h, res, id, "view business users");
    const t = new Date(now());
    const search = textFilter(url, "search");
    const subscriptionStatus = oneOf(url, "subscriptionStatus", ["active", "expired", "not_subscribed"]);
    const accountStatus = oneOf(url, "accountStatus", ["active", "blocked"]);
    const activeSubs = {
      $size: {
        $filter: {
          input: "$subs",
          as: "s",
          cond: {
            $and: [
              { $eq: [{ $ifNull: ["$$s.cancelled_at", null] }, null] },
              { $lte: ["$$s.starts_at", t] },
              { $gt: ["$$s.expires_at", t] },
            ],
          },
        },
      },
    };
    return page(
      res,
      id,
      h,
      "mobile_users",
      [
        { $match: { role: "business", status: accountStatus ?? { $ne: "deleted" } } },
        { $lookup: { from: "businesses", localField: "_id", foreignField: "_id", as: "bz" } },
        { $unwind: "$bz" },
        {
          $lookup: {
            from: "subscriptions",
            localField: "_id",
            foreignField: "business_id",
            as: "subs",
          },
        },
        {
          $addFields: {
            user: { display_name: "$display_name" },
            subscription: {
              $cond: [
                { $gt: [activeSubs, 0] },
                "active",
                { $cond: [{ $gt: [{ $size: "$subs" }, 0] }, "expired", "not_subscribed"] },
              ],
            },
          },
        },
        { $addFields: { name: nameOf } },
        ...searchMatch(search, "name", "phone"),
        ...(subscriptionStatus ? [{ $match: { subscription: subscriptionStatus } }] : []),
      ],
      { created_at: -1, _id: 1 },
      url,
      (r) => ({
        id: r._id,
        businessName: r.name,
        phone: maskPhone(r.phone),
        subscriptionStatus: r.subscription,
        accountStatus: r.status,
        registeredAt: r.created_at,
      }),
    );
  }

  async function setAccountStatus(role, userId, body, res, user, id, h) {
    const permission = role === "worker" ? "workers.write" : "businesses.write";
    if (!can(user, permission)) return deny(h, res, id, "change account status");
    const keys = Object.keys(body);
    if (
      !UUID.test(userId) ||
      !["active", "blocked"].includes(body.status) ||
      keys.some((k) => !["status", "reason"].includes(k)) ||
      (body.reason !== undefined && (typeof body.reason !== "string" || body.reason.length > 200))
    ) {
      return h.fail(res, 400, "validation", "Provide a valid status and optional reason.", id);
    }
    const found = await withTransaction(client, async (session) => {
      const row = await c("mobile_users").findOne({ _id: userId, role }, { session });
      const before = row?.status;
      if (!before || before === "deleted") return false;
      const t = new Date(now());
      await c("mobile_users").updateOne(
        { _id: userId },
        { $set: { status: body.status, updated_at: t } },
        { session },
      );
      if (body.status === "blocked") {
        await c("mobile_sessions").updateMany(
          { user_id: userId, revoked_at: null },
          { $set: { revoked_at: t } },
          { session },
        );
      }
      await h.writeAudit(
        session,
        user,
        id,
        `${role}.${body.status === "blocked" ? "blocked" : "unblocked"}`,
        role,
        userId,
        { before: { status: before }, after: { status: body.status }, reason: body.reason ?? null },
      );
      return true;
    });
    if (!found) return h.fail(res, 404, "not_found", "Account not found.", id);
    return h.reply(res, 200, { id: userId, accountStatus: body.status }, id);
  }

  async function listSubscriptions(url, res, user, id, h) {
    if (!can(user, "subscriptions.read")) return deny(h, res, id, "view subscriptions");
    const t = new Date(now());
    const status = oneOf(url, "status", ["active", "expired", "cancelled", "revoked", "refunded"]);
    const search = textFilter(url, "search");
    const rx = search ? textRegex(search) : null;
    return page(
      res,
      id,
      h,
      "subscriptions",
      [
        { $lookup: { from: "mobile_users", localField: "business_id", foreignField: "_id", as: "user" } },
        { $unwind: "$user" },
        { $lookup: { from: "businesses", localField: "business_id", foreignField: "_id", as: "bz" } },
        { $unwind: { path: "$bz", preserveNullAndEmptyArrays: true } },
        {
          $addFields: {
            name: nameOf,
            status: {
              $cond: [
                { $ne: [{ $ifNull: ["$cancelled_at", null] }, null] },
                { $cond: [{ $in: ["$cancel_reason", ["revoked", "refunded"]] }, "$cancel_reason", "cancelled"] },
                {
                  $cond: [
                    { $and: [{ $lte: ["$starts_at", t] }, { $gt: ["$expires_at", t] }] },
                    "active",
                    "expired",
                  ],
                },
              ],
            },
          },
        },
        ...(status ? [{ $match: { status } }] : []),
        ...(rx ? [{ $match: { $or: [{ name: rx }, { plan_name: rx }] } }] : []),
      ],
      { _id: -1 },
      url,
      (r) => ({
        id: String(r._id),
        purchaseId: r.purchase_id ?? null,
        businessName: r.name,
        planName: r.plan_name,
        status: r.status,
        startsAt: r.starts_at,
        expiresAt: r.expires_at,
        cancelledAt: r.cancelled_at ?? null,
        contactsRemaining:
          r.contact_limit == null ? "unlimited" : Math.max(0, r.contact_limit - r.contacted_count),
      }),
    );
  }

  async function listPayments(url, res, user, id, h) {
    if (!can(user, "payments.read")) return deny(h, res, id, "view payments");
    const status = oneOf(url, "status", PAYMENT_STATUSES);
    const provider = oneOf(url, "provider", ["razorpay", "google_play", "app_store", "reference"]);
    const search = textFilter(url, "search");
    const rx = search ? textRegex(search) : null;
    return page(
      res,
      id,
      h,
      "purchases",
      [
        ...(status || provider ? [{ $match: { ...(status ? { status } : {}), ...(provider ? { provider } : {}) } }] : []),
        { $lookup: { from: "mobile_users", localField: "business_id", foreignField: "_id", as: "user" } },
        { $unwind: "$user" },
        { $lookup: { from: "businesses", localField: "business_id", foreignField: "_id", as: "bz" } },
        { $unwind: { path: "$bz", preserveNullAndEmptyArrays: true } },
        { $addFields: { name: nameOf } },
        ...(rx ? [{ $match: { $or: [{ name: rx }, { plan_name: rx }, { _id: rx }] } }] : []),
      ],
      { created_at: -1, _id: 1 },
      url,
      (r) => ({
        reference: r._id,
        businessName: r.name,
        planName: r.plan_name,
        amountInr: r.amount_inr,
        currency: r.currency ?? "INR",
        status: r.status,
        provider: r.provider ?? null,
        platform: r.platform ?? null,
        refundedAmountInr: r.refunded_amount_inr ?? 0,
        createdAt: r.created_at,
        settledAt: r.settled_at ?? null,
      }),
    );
  }

  // One payment with everything needed to investigate it: status history, refunds,
  // provider events and the audit trail. Provider payloads are never stored.
  async function paymentDetail(ref, res, user, id, h) {
    if (!can(user, "payments.read")) return deny(h, res, id, "view payments");
    if (!UUID.test(ref)) return h.fail(res, 404, "not_found", "Payment not found.", id);
    const p = await c("purchases").findOne({ _id: ref });
    if (!p) return h.fail(res, 404, "not_found", "Payment not found.", id);
    const [bz, owner, refunds, events, audit, sub] = await Promise.all([
      c("businesses").findOne({ _id: p.business_id }),
      c("mobile_users").findOne({ _id: p.business_id }),
      c("refunds").find({ purchase_id: ref }).sort({ requested_at: -1 }).toArray(),
      c("payment_events").find({ purchase_id: ref }).sort({ received_at: 1 }).limit(100).toArray(),
      c("billing_audit_logs").find({ purchase_id: ref }).sort({ at: 1 }).limit(200).toArray(),
      c("subscriptions").findOne({ purchase_id: ref }),
    ]);
    return h.reply(
      res,
      200,
      {
        reference: p._id,
        businessId: p.business_id,
        businessName: bz?.business_name || owner?.display_name || "(no name)",
        planId: p.plan_id,
        planName: p.plan_name,
        planVersion: p.plan_version ?? 1,
        amountInr: p.amount_inr,
        currency: p.currency ?? "INR",
        status: p.status,
        provider: p.provider ?? null,
        providerRef: p.provider_ref ?? null,
        providerPaymentId: p.provider_payment_id ?? null,
        storeTransactionId: p.store_transaction_id ?? null,
        platform: p.platform ?? null,
        refundedAmountInr: p.refunded_amount_inr ?? 0,
        createdAt: p.created_at,
        settledAt: p.settled_at ?? null,
        statusHistory: (p.status_history ?? []).map((s) => ({ status: s.status, at: s.at, reason: s.reason ?? null })),
        subscription: sub
          ? {
              id: String(sub._id),
              startsAt: sub.starts_at,
              expiresAt: sub.expires_at,
              cancelledAt: sub.cancelled_at ?? null,
              cancelReason: sub.cancel_reason ?? null,
            }
          : null,
        refunds: refunds.map(refundView),
        events: events.map((e) => ({
          provider: e.provider,
          type: e.event_type,
          outcome: e.outcome,
          detail: e.detail ?? null,
          receivedAt: e.received_at,
        })),
        audit: audit.map((a) => ({ actor: a.actor, action: a.action, at: a.at, detail: a.detail ?? null })),
      },
      id,
    );
  }

  const refundView = (r) => ({
    id: r._id,
    purchaseId: r.purchase_id,
    amountInr: r.amount_inr,
    currency: r.currency ?? "INR",
    status: r.status,
    reason: r.reason ?? null,
    providerRefundId: r.provider_refund_id ?? null,
    requestedAt: r.requested_at,
    processedAt: r.processed_at ?? null,
  });

  async function listRefunds(url, res, user, id, h) {
    if (!can(user, "payments.read")) return deny(h, res, id, "view refunds");
    const status = oneOf(url, "status", ["requested", "processing", "processed", "failed"]);
    return page(
      res,
      id,
      h,
      "refunds",
      [
        ...(status ? [{ $match: { status } }] : []),
        { $lookup: { from: "mobile_users", localField: "business_id", foreignField: "_id", as: "user" } },
        { $unwind: "$user" },
        { $lookup: { from: "businesses", localField: "business_id", foreignField: "_id", as: "bz" } },
        { $unwind: { path: "$bz", preserveNullAndEmptyArrays: true } },
        { $addFields: { name: nameOf } },
      ],
      { requested_at: -1, _id: 1 },
      url,
      (r) => ({ ...refundView(r), businessName: r.name }),
    );
  }

  async function auditAdmin(user, id, h, action, targetType, targetId, changes) {
    await withTransaction(client, (session) =>
      h.writeAudit(session, user, id, action, targetType, targetId, changes),
    );
  }

  async function refundPayment(ref, body, res, user, id, h) {
    if (!can(user, "payments.refund")) return deny(h, res, id, "refund payments");
    const keys = Object.keys(body);
    if (
      !UUID.test(ref) ||
      keys.some((k) => !["amountInr", "reason"].includes(k)) ||
      typeof body.reason !== "string" ||
      body.reason.trim().length < 3 ||
      body.reason.length > 200 ||
      (body.amountInr !== undefined && (!Number.isInteger(body.amountInr) || body.amountInr < 1))
    ) {
      return h.fail(res, 400, "validation", "Provide a reason and, optionally, a whole-rupee amount.", id);
    }
    if (!billing) return h.fail(res, 503, "billing_unavailable", "Billing is not available.", id);
    const out = await billing.requestRefund({
      purchaseId: ref,
      amountInr: body.amountInr ?? null,
      reason: body.reason.trim(),
      adminId: user.id,
    });
    await auditAdmin(user, id, h, "refund.requested", "payment", ref, {
      amountInr: body.amountInr ?? "full",
      reason: body.reason.trim(),
      result: out.status,
    });
    if (out.status >= 400) {
      const code = out.body?.error ?? "refund_failed";
      return h.fail(res, out.status, code, `The refund could not be started (${code}).`, id);
    }
    return h.reply(res, out.status, out.body, id);
  }

  async function revokeSubscription(subId, body, res, user, id, h) {
    if (!can(user, "subscriptions.write")) return deny(h, res, id, "revoke subscriptions");
    if (
      !/^[0-9]{1,12}$/.test(subId) ||
      Object.keys(body).some((k) => k !== "reason") ||
      typeof body.reason !== "string" ||
      body.reason.trim().length < 3 ||
      body.reason.length > 200
    ) {
      return h.fail(res, 400, "validation", "Provide a reason for revoking.", id);
    }
    if (!billing) return h.fail(res, 503, "billing_unavailable", "Billing is not available.", id);
    const out = await billing.revokeSubscription({
      subscriptionId: Number(subId),
      reason: body.reason.trim(),
      adminId: user.id,
    });
    await auditAdmin(user, id, h, "subscription.revoked", "subscription", subId, {
      reason: body.reason.trim(),
      result: out.status,
    });
    if (out.status >= 400) return h.fail(res, out.status, out.body.error, "Subscription not found.", id);
    return h.reply(res, 200, out.body, id);
  }

  // --- plan catalogue ---

  const planView = (p) => ({
    id: p._id,
    name: p.name,
    description: p.description ?? null,
    priceInr: p.price_inr,
    currency: p.currency ?? "INR",
    durationDays: p.duration_days,
    contactLimit: p.contact_limit ?? null,
    benefits: p.benefits,
    recommended: p.recommended,
    isActive: p.is_active,
    displayOrder: p.display_order,
    version: p.version ?? 1,
    effectiveFrom: p.effective_from ?? p.created_at,
    billingProvider: p.billing_provider ?? "default",
    googleProductId: p.google_product_id ?? null,
    appleProductId: p.apple_product_id ?? null,
    renewalType: p.renewal_type ?? "prepaid",
    updatedAt: p.updated_at,
  });

  // The commercial terms a customer agrees to when buying.
  const terms = (p) => ({
    name: p.name,
    description: p.description ?? null,
    priceInr: p.price_inr,
    currency: p.currency ?? "INR",
    durationDays: p.duration_days,
    contactLimit: p.contact_limit ?? null,
    benefits: p.benefits,
  });

  async function snapshotVersion(session, plan, adminId) {
    await c("plan_versions").updateOne(
      { _id: `${plan._id}:${plan.version ?? 1}` },
      {
        $setOnInsert: {
          plan_id: plan._id,
          version: plan.version ?? 1,
          snapshot: terms(plan),
          created_by: adminId ?? null,
          created_at: plan.effective_from ?? plan.created_at,
        },
      },
      { upsert: true, session },
    );
  }

  async function listPlanVersions(planId, res, user, id, h) {
    if (!can(user, "subscriptions.read")) return deny(h, res, id, "view plans");
    const plan = await c("subscription_plans").findOne({ _id: planId });
    if (!plan) return h.fail(res, 404, "not_found", "Plan not found.", id);
    const rows = await c("plan_versions").find({ plan_id: planId }).sort({ version: -1 }).toArray();
    // Plans that were never edited have no stored snapshot yet; show the live terms.
    if (!rows.some((r) => r.version === (plan.version ?? 1))) {
      rows.unshift({
        version: plan.version ?? 1,
        snapshot: terms(plan),
        created_by: null,
        created_at: plan.effective_from ?? plan.created_at,
      });
    }
    return h.reply(
      res,
      200,
      {
        items: rows.map((r) => ({
          version: r.version,
          current: r.version === (plan.version ?? 1),
          effectiveFrom: r.created_at,
          createdBy: r.created_by ?? null,
          ...r.snapshot,
        })),
      },
      id,
    );
  }

  async function listPlans(url, res, user, id, h) {
    if (!can(user, "subscriptions.read")) return deny(h, res, id, "view plans");
    const search = textFilter(url, "search");
    const status = oneOf(url, "status", ["active", "inactive"]);
    const match = {};
    if (search) {
      const rx = textRegex(search);
      match.$or = [{ _id: rx }, { name: rx }];
    }
    if (status) match.is_active = status === "active";
    return page(res, id, h, "subscription_plans", [{ $match: match }], { display_order: 1, _id: 1 }, url, planView);
  }

  async function createPlan(body, res, user, id, h) {
    if (!can(user, "subscriptions.write")) return deny(h, res, id, "change plans");
    const allowed = [
      "id", "name", "priceInr", "durationDays", "contactLimit", "benefits", "recommended", "displayOrder",
      "description", "billingProvider", "googleProductId", "appleProductId",
    ];
    const problem = planProblem(body, { partial: false }) ?? productProblem(body, {});
    if (
      Object.keys(body).some((k) => !allowed.includes(k)) ||
      typeof body.id !== "string" ||
      !PLAN_ID.test(body.id) ||
      problem
    ) {
      return h.fail(res, 400, "validation", `The plan is invalid${problem ? `: ${problem}` : ""}.`, id);
    }
    const plan = {
      id: body.id,
      name: body.name.trim(),
      priceInr: body.priceInr,
      durationDays: body.durationDays,
      contactLimit: body.contactLimit ?? null,
      benefits: (body.benefits ?? []).map((b) => b.trim()),
      recommended: body.recommended === true,
      displayOrder: body.displayOrder ?? 0,
      description: body.description?.trim() || null,
      billingProvider: body.billingProvider ?? "default",
      googleProductId: body.googleProductId ?? null,
      appleProductId: body.appleProductId ?? null,
    };
    try {
      const created = await withTransaction(client, async (session) => {
        if (plan.recommended)
          await c("subscription_plans").updateMany({}, { $set: { recommended: false } }, { session });
        const t = new Date(now());
        const doc = {
          _id: plan.id,
          name: plan.name,
          price_inr: plan.priceInr,
          duration_days: plan.durationDays,
          contact_limit: plan.contactLimit,
          benefits: plan.benefits,
          recommended: plan.recommended,
          is_active: true,
          display_order: plan.displayOrder,
          description: plan.description,
          currency: "INR",
          version: 1,
          effective_from: t,
          billing_provider: plan.billingProvider,
          google_product_id: plan.googleProductId,
          apple_product_id: plan.appleProductId,
          renewal_type: "prepaid",
          created_at: t,
          updated_at: t,
        };
        await c("subscription_plans").insertOne(doc, { session });
        await snapshotVersion(session, doc, user.id);
        await h.writeAudit(session, user, id, "plan.created", "plan", plan.id, { after: plan });
        return doc;
      });
      return h.reply(res, 201, planView(created), id);
    } catch (error) {
      if (isDuplicateKey(error))
        return h.fail(res, 409, "already_exists", "A plan with this ID already exists.", id);
      throw error;
    }
  }

  async function updatePlan(planId, body, res, user, id, h) {
    if (!can(user, "subscriptions.write")) return deny(h, res, id, "change plans");
    const allowed = [
      "name", "priceInr", "durationDays", "contactLimit", "benefits", "recommended", "isActive", "displayOrder",
      "description", "billingProvider", "googleProductId", "appleProductId",
    ];
    const problem = planProblem(body, { partial: true });
    if (
      !PLAN_ID.test(planId) ||
      Object.keys(body).length === 0 ||
      Object.keys(body).some((k) => !allowed.includes(k)) ||
      problem
    ) {
      return h.fail(res, 400, "validation", `The plan update is invalid${problem ? `: ${problem}` : ""}.`, id);
    }
    const outcome = await withTransaction(client, async (session) => {
      const row = await c("subscription_plans").findOne({ _id: planId }, { session });
      if (!row) return { status: 404 };
      const before = planView(row);
      const next = {
        name: body.name?.trim() ?? before.name,
        priceInr: body.priceInr ?? before.priceInr,
        durationDays: body.durationDays ?? before.durationDays,
        contactLimit: body.contactLimit !== undefined ? body.contactLimit : before.contactLimit,
        benefits: body.benefits ? body.benefits.map((b) => b.trim()) : before.benefits,
        recommended: body.recommended ?? before.recommended,
        isActive: body.isActive ?? before.isActive,
        displayOrder: body.displayOrder ?? before.displayOrder,
        description: body.description !== undefined ? body.description?.trim() || null : before.description,
        billingProvider: body.billingProvider ?? before.billingProvider,
        googleProductId: body.googleProductId !== undefined ? body.googleProductId : before.googleProductId,
        appleProductId: body.appleProductId !== undefined ? body.appleProductId : before.appleProductId,
      };
      if (next.recommended && !next.isActive) return { status: 400 };
      const missing = productProblem(next, before);
      if (missing) return { status: 400, message: missing };
      if (next.recommended && !before.recommended) {
        await c("subscription_plans").updateMany(
          { _id: { $ne: planId } },
          { $set: { recommended: false } },
          { session },
        );
      }
      const t = new Date(now());
      // A change to what a customer pays for starts a new version. Purchases keep the
      // terms they were bought under, so older versions stay readable here.
      const commercial =
        next.priceInr !== before.priceInr ||
        next.durationDays !== before.durationDays ||
        next.contactLimit !== before.contactLimit ||
        next.description !== before.description ||
        JSON.stringify(next.benefits) !== JSON.stringify(before.benefits);
      const version = commercial ? before.version + 1 : before.version;
      const set = {
        name: next.name,
        price_inr: next.priceInr,
        duration_days: next.durationDays,
        contact_limit: next.contactLimit,
        benefits: next.benefits,
        recommended: next.recommended,
        is_active: next.isActive,
        display_order: next.displayOrder,
        description: next.description,
        billing_provider: next.billingProvider,
        google_product_id: next.googleProductId,
        apple_product_id: next.appleProductId,
        updated_at: t,
      };
      const warnings = [];
      if (commercial) {
        await snapshotVersion(session, row, user.id);
        set.version = version;
        set.effective_from = t;
        const after = { ...row, ...set };
        await c("plan_versions").insertOne(
          {
            _id: `${planId}:${version}`,
            plan_id: planId,
            version,
            snapshot: terms(after),
            created_by: user.id,
            created_at: t,
          },
          { session },
        );
        if (
          (next.priceInr !== before.priceInr || next.durationDays !== before.durationDays) &&
          (next.googleProductId || next.appleProductId)
        ) {
          warnings.push(
            "Store prices are set in Google Play Console and App Store Connect. Update the store product to match before releasing this change.",
          );
        }
      }
      await c("subscription_plans").updateOne({ _id: planId }, { $set: set }, { session });
      const { updatedAt: _a, id: _b, effectiveFrom: _c, ...beforeFields } = before;
      await h.writeAudit(session, user, id, "plan.updated", "plan", planId, {
        before: beforeFields,
        after: { ...next, version },
      });
      return {
        status: 200,
        body: { ...next, id: planId, version, updatedAt: t, ...(warnings.length ? { warnings } : {}) },
      };
    });
    if (outcome.status === 404) return h.fail(res, 404, "not_found", "Plan not found.", id);
    if (outcome.status === 400)
      return h.fail(
        res,
        400,
        "validation",
        outcome.message
          ? `A store plan needs its product id: ${outcome.message}.`
          : "An inactive plan cannot be recommended.",
        id,
      );
    return h.reply(res, 200, outcome.body, id);
  }

  // --- dashboard figures for the mobile data ---

  async function dashboardMobile(from, to, user) {
    const t = new Date(now());
    const countOf = async (collection, pipeline) =>
      (await c(collection).aggregate([...pipeline, { $count: "n" }]).toArray())[0]?.n ?? 0;
    const counts = {
      workers: await c("mobile_users").countDocuments({ role: "worker", status: "active" }),
      workersAvailable: await countOf("workers", [
        { $match: { available: true, listed: true } },
        { $lookup: { from: "mobile_users", localField: "user_id", foreignField: "_id", as: "u" } },
        { $match: { "u.status": "active" } },
      ]),
      businesses: await c("mobile_users").countDocuments({ role: "business", status: "active" }),
      activeSubscriptions: await countOf("subscriptions", [
        { $match: { cancelled_at: null, starts_at: { $lte: t }, expires_at: { $gt: t } } },
        { $group: { _id: "$business_id" } },
      ]),
    };
    const metrics = [
      { key: "workers_active", label: "Active workers", value: counts.workers },
      { key: "workers_available", label: "Workers available now", value: counts.workersAvailable },
      { key: "businesses_active", label: "Active business users", value: counts.businesses },
      { key: "subscriptions_active", label: "Active subscriptions", value: counts.activeSubscriptions },
    ];
    const day = (field) => ({ $dateToString: { format: "%Y-%m-%d", date: field, timezone: "UTC" } });
    const growth = await c("mobile_users")
      .aggregate([
        { $match: { role: "worker", created_at: { $gte: from, $lte: to } } },
        { $group: { _id: day("$created_at"), count: { $sum: 1 } } },
        { $sort: { _id: 1 } },
      ])
      .toArray();
    let revenue = [];
    if (can(user, "payments.read")) {
      const figures = await revenueFigures(from, to);
      metrics.push({
        key: "revenue_period",
        label: "Net revenue in period (INR)",
        value: figures.totals.netInr,
      });
      revenue = figures.daily.map((r) => ({ period: r.period, amountInr: r.netInr }));
    }
    return {
      metrics,
      workerGrowth: growth.map((r) => ({ period: r._id, count: r.count })),
      subscriptionRevenue: revenue,
    };
  }

  // Money collected (by settlement day) and money refunded (by refund day), from the
  // payment and refund ledgers. Net is collected minus refunded.
  async function revenueFigures(from, to) {
    const fmt = (f, field) => ({ $dateToString: { format: f, date: field, timezone: "UTC" } });
    const grossBy = (key) =>
      c("purchases")
        .aggregate([
          { $match: { status: { $in: COLLECTED }, settled_at: { $gte: from, $lte: to } } },
          { $group: { _id: key, name: { $last: "$plan_name" }, grossInr: { $sum: "$amount_inr" }, payments: { $sum: 1 } } },
        ])
        .toArray();
    const refundedBy = (key, extra = []) =>
      c("refunds")
        .aggregate([
          { $match: { status: "processed", processed_at: { $gte: from, $lte: to } } },
          ...extra,
          { $group: { _id: key, refundedInr: { $sum: "$amount_inr" }, refunds: { $sum: 1 } } },
        ])
        .toArray();
    const merge = (gross, refunded, label) => {
      const rows = new Map();
      for (const g of gross) {
        rows.set(g._id, { [label]: g._id, name: g.name, grossInr: g.grossInr, refundedInr: 0, payments: g.payments, refunds: 0 });
      }
      for (const r of refunded) {
        const row = rows.get(r._id) ?? { [label]: r._id, name: null, grossInr: 0, refundedInr: 0, payments: 0, refunds: 0 };
        row.refundedInr = r.refundedInr;
        row.refunds = r.refunds;
        rows.set(r._id, row);
      }
      return [...rows.values()]
        .map((r) => ({ ...r, netInr: r.grossInr - r.refundedInr }))
        .sort((a, b) => (a[label] < b[label] ? -1 : 1));
    };
    const daily = merge(
      await grossBy(fmt("%Y-%m-%d", "$settled_at")),
      await refundedBy(fmt("%Y-%m-%d", "$processed_at")),
      "period",
    ).map(({ name: _n, ...r }) => r);
    const monthly = merge(
      await grossBy(fmt("%Y-%m", "$settled_at")),
      await refundedBy(fmt("%Y-%m", "$processed_at")),
      "period",
    ).map(({ name: _n, ...r }) => r);
    const byPlan = merge(
      await grossBy("$plan_id"),
      await refundedBy("$p.plan_id", [
        { $lookup: { from: "purchases", localField: "purchase_id", foreignField: "_id", as: "p" } },
        { $unwind: "$p" },
      ]),
      "planId",
    ).map(({ name, ...r }) => ({ ...r, planName: name ?? r.planId }));
    const sum = (rows, key) => rows.reduce((n, r) => n + r[key], 0);
    return {
      from,
      to,
      totals: {
        grossInr: sum(daily, "grossInr"),
        refundedInr: sum(daily, "refundedInr"),
        netInr: sum(daily, "netInr"),
        successfulPayments: sum(daily, "payments"),
        refunds: sum(daily, "refunds"),
      },
      daily,
      monthly,
      byPlan,
    };
  }

  async function revenueReport(url, res, user, id, h) {
    if (!can(user, "reports.revenue")) return deny(h, res, id, "view revenue");
    const to = new Date(url.searchParams.get("to") ?? now());
    const from = new Date(url.searchParams.get("from") ?? to.getTime() - 30 * 86_400_000);
    if (Number.isNaN(from.getTime()) || Number.isNaN(to.getTime()) || from > to || to - from > 400 * 86_400_000)
      return h.fail(res, 400, "validation", "A valid date range of at most 400 days is required.", id);
    return h.reply(res, 200, await revenueFigures(from, to), id);
  }

  // Returns a promise when the route is one of ours, otherwise null.
  function route(req, url, res, user, id, h, prefix) {
    const path = url.pathname.slice(prefix.length);
    const method = req.method;
    if (method === "GET") {
      if (path === "/workers") return listWorkers(url, res, user, id, h);
      if (path === "/businesses") return listBusinesses(url, res, user, id, h);
      if (path === "/subscriptions") return listSubscriptions(url, res, user, id, h);
      if (path === "/payments") return listPayments(url, res, user, id, h);
      if (path === "/refunds") return listRefunds(url, res, user, id, h);
      if (path === "/revenue") return revenueReport(url, res, user, id, h);
      if (path === "/plans") return listPlans(url, res, user, id, h);
      const detail = path.match(/^\/payments\/([0-9a-fA-F-]{36})$/);
      if (detail) return paymentDetail(detail[1], res, user, id, h);
      const versions = path.match(/^\/plans\/([a-z][a-z0-9_]{1,39})\/versions$/);
      if (versions) return listPlanVersions(versions[1], res, user, id, h);
    }
    const refund = path.match(/^\/payments\/([0-9a-fA-F-]{36})\/refund$/);
    if (method === "POST" && refund)
      return h.readBody(req).then((body) => refundPayment(refund[1], body, res, user, id, h));
    const revoke = path.match(/^\/subscriptions\/([0-9]{1,12})\/revoke$/);
    if (method === "POST" && revoke)
      return h.readBody(req).then((body) => revokeSubscription(revoke[1], body, res, user, id, h));
    if (method === "POST" && path === "/plans")
      return h.readBody(req).then((body) => createPlan(body, res, user, id, h));
    const plan = path.match(/^\/plans\/([a-z][a-z0-9_]{1,39})$/);
    if (method === "PATCH" && plan)
      return h.readBody(req).then((body) => updatePlan(plan[1], body, res, user, id, h));
    const status = path.match(/^\/(workers|businesses)\/([0-9a-fA-F-]{36})\/status$/);
    if (method === "PATCH" && status) {
      const role = status[1] === "workers" ? "worker" : "business";
      return h
        .readBody(req)
        .then((body) => setAccountStatus(role, status[2], body, res, user, id, h));
    }
    return null;
  }

  return { route, dashboardMobile };
}

module.exports = { createAdminRecords };
