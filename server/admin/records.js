"use strict";
// Administrator views and actions over the mobile data: workers, businesses,
// subscriptions, payments and the plan catalogue. Every write is audited, and
// lists never include full phone numbers or exact locations.
const { can } = require("./permissions");
const { withTransaction, isDuplicateKey } = require("../mongo/db");

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const PLAN_ID = /^[a-z][a-z0-9_]{1,39}$/;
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
  return null;
}

function createAdminRecords({ client, db, now = Date.now }) {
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
    const status = oneOf(url, "status", ["active", "expired", "cancelled"]);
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
                "cancelled",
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
        businessName: r.name,
        planName: r.plan_name,
        status: r.status,
        startsAt: r.starts_at,
        expiresAt: r.expires_at,
        contactsRemaining:
          r.contact_limit == null ? "unlimited" : Math.max(0, r.contact_limit - r.contacted_count),
      }),
    );
  }

  async function listPayments(url, res, user, id, h) {
    if (!can(user, "payments.read")) return deny(h, res, id, "view payments");
    const status = oneOf(url, "status", ["pending", "paid", "failed", "cancelled"]);
    const search = textFilter(url, "search");
    const rx = search ? textRegex(search) : null;
    return page(
      res,
      id,
      h,
      "purchases",
      [
        ...(status ? [{ $match: { status } }] : []),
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
        status: r.status,
        createdAt: r.created_at,
      }),
    );
  }

  // --- plan catalogue ---

  const planView = (p) => ({
    id: p._id,
    name: p.name,
    priceInr: p.price_inr,
    durationDays: p.duration_days,
    contactLimit: p.contact_limit ?? null,
    benefits: p.benefits,
    recommended: p.recommended,
    isActive: p.is_active,
    displayOrder: p.display_order,
    updatedAt: p.updated_at,
  });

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
    ];
    const problem = planProblem(body, { partial: false });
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
          created_at: t,
          updated_at: t,
        };
        await c("subscription_plans").insertOne(doc, { session });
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
      };
      if (next.recommended && !next.isActive) return { status: 400 };
      if (next.recommended && !before.recommended) {
        await c("subscription_plans").updateMany(
          { _id: { $ne: planId } },
          { $set: { recommended: false } },
          { session },
        );
      }
      const t = new Date(now());
      await c("subscription_plans").updateOne(
        { _id: planId },
        {
          $set: {
            name: next.name,
            price_inr: next.priceInr,
            duration_days: next.durationDays,
            contact_limit: next.contactLimit,
            benefits: next.benefits,
            recommended: next.recommended,
            is_active: next.isActive,
            display_order: next.displayOrder,
            updated_at: t,
          },
        },
        { session },
      );
      const { updatedAt: _a, id: _b, ...beforeFields } = before;
      await h.writeAudit(session, user, id, "plan.updated", "plan", planId, {
        before: beforeFields,
        after: next,
      });
      return { status: 200, body: { ...next, id: planId, updatedAt: t } };
    });
    if (outcome.status === 404) return h.fail(res, 404, "not_found", "Plan not found.", id);
    if (outcome.status === 400)
      return h.fail(res, 400, "validation", "An inactive plan cannot be recommended.", id);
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
      const paid = { status: "paid", settled_at: { $gte: from, $lte: to } };
      const sum = await c("purchases")
        .aggregate([{ $match: paid }, { $group: { _id: null, total: { $sum: "$amount_inr" } } }])
        .toArray();
      metrics.push({
        key: "revenue_period",
        label: "Revenue in period (INR)",
        value: sum[0]?.total ?? 0,
      });
      revenue = (
        await c("purchases")
          .aggregate([
            { $match: paid },
            { $group: { _id: day("$settled_at"), amountInr: { $sum: "$amount_inr" } } },
            { $sort: { _id: 1 } },
          ])
          .toArray()
      ).map((r) => ({ period: r._id, amountInr: r.amountInr }));
    }
    return {
      metrics,
      workerGrowth: growth.map((r) => ({ period: r._id, count: r.count })),
      subscriptionRevenue: revenue,
    };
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
      if (path === "/plans") return listPlans(url, res, user, id, h);
    }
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
