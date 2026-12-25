"use strict";
// Administrator views and actions over the mobile data: workers, businesses,
// subscriptions, payments and the plan catalogue. Every write is audited, and
// lists never include full phone numbers or exact locations.
const { can } = require("./permissions");

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const PLAN_ID = /^[a-z][a-z0-9_]{1,39}$/;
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

function createAdminRecords({ pool, now = Date.now }) {
  async function page(res, id, h, sql, params, countSql, countParams, url, map = (r) => r) {
    const { limit, offset } = h.pageArgs(url);
    const total = (await pool.query(countSql, countParams)).rows[0].total;
    const rows = (
      await pool.query(`${sql} LIMIT $${params.length + 1} OFFSET $${params.length + 2}`, [
        ...params,
        limit,
        offset,
      ])
    ).rows.map(map);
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

  const deny = (h, res, id, what) =>
    h.fail(res, 403, "forbidden", `You do not have permission to ${what}.`, id);

  async function listWorkers(url, res, user, id, h) {
    if (!can(user, "workers.read")) return deny(h, res, id, "view workers");
    const params = [
      textFilter(url, "search"),
      /^[A-Za-z][A-Za-z0-9_]{1,39}$/.test(url.searchParams.get("skillId") ?? "")
        ? url.searchParams.get("skillId")
        : null,
      { available: true, unavailable: false }[url.searchParams.get("availability")] ?? null,
      oneOf(url, "accountStatus", ["active", "blocked"]),
    ];
    const where = `
      u.role = 'worker' AND u.status <> 'deleted'
      AND ($1 = '' OR position(lower($1) in lower(u.display_name)) > 0
           OR ($1 ~ '^[0-9]{4,10}$' AND right(u.phone, length($1)) = $1))
      AND ($2::text IS NULL OR EXISTS (SELECT 1 FROM worker_skills x WHERE x.worker_id = w.id AND x.skill_id = $2))
      AND ($3::boolean IS NULL OR w.available = $3)
      AND ($4::text IS NULL OR u.status = $4)`;
    return page(
      res,
      id,
      h,
      `SELECT u.id, u.display_name AS "displayName", u.phone, u.status AS "accountStatus",
              u.created_at AS "registeredAt", w.available, w.latitude, w.longitude,
              COALESCE((SELECT array_agg(COALESCE(s.names->>'en', s.id) ORDER BY s.display_order, s.id)
                        FROM worker_skills ws JOIN skills s ON s.id = ws.skill_id
                        WHERE ws.worker_id = w.id), '{}') AS "skillNames"
       FROM mobile_users u JOIN workers w ON w.user_id = u.id
       WHERE ${where} ORDER BY u.created_at DESC, u.id`,
      params,
      `SELECT count(*)::int AS total FROM mobile_users u JOIN workers w ON w.user_id = u.id WHERE ${where}`,
      params,
      url,
      (r) => ({
        id: r.id,
        displayName: r.displayName || "(no name)",
        phone: maskPhone(r.phone),
        skillNames: r.skillNames,
        // Rounded to about a kilometre; exact positions are never shown.
        region:
          r.latitude == null ? null : `${r.latitude.toFixed(2)}, ${r.longitude.toFixed(2)}`,
        availabilityStatus: r.available ? "available" : "unavailable",
        accountStatus: r.accountStatus,
        registeredAt: r.registeredAt,
      }),
    );
  }

  const SUBSCRIPTION_STATE = `
    CASE WHEN EXISTS (SELECT 1 FROM subscriptions s WHERE s.business_id = u.id AND s.cancelled_at IS NULL
                      AND s.starts_at <= $1 AND s.expires_at > $1) THEN 'active'
         WHEN EXISTS (SELECT 1 FROM subscriptions s WHERE s.business_id = u.id) THEN 'expired'
         ELSE 'not_subscribed' END`;

  async function listBusinesses(url, res, user, id, h) {
    if (!can(user, "businesses.read")) return deny(h, res, id, "view business users");
    const params = [
      new Date(now()),
      textFilter(url, "search"),
      oneOf(url, "subscriptionStatus", ["active", "expired", "not_subscribed"]),
      oneOf(url, "accountStatus", ["active", "blocked"]),
    ];
    const base = `
      WITH b AS (
        SELECT u.id, COALESCE(NULLIF(bz.business_name, ''), NULLIF(u.display_name, ''), '(no name)') AS name,
               u.phone, u.status, u.created_at, (${SUBSCRIPTION_STATE}) AS subscription
        FROM mobile_users u JOIN businesses bz ON bz.user_id = u.id
        WHERE u.role = 'business' AND u.status <> 'deleted')
      SELECT * FROM b
      WHERE ($2 = '' OR position(lower($2) in lower(name)) > 0
             OR ($2 ~ '^[0-9]{4,10}$' AND right(phone, length($2)) = $2))
        AND ($3::text IS NULL OR subscription = $3) AND ($4::text IS NULL OR status = $4)`;
    return page(
      res,
      id,
      h,
      `${base} ORDER BY created_at DESC, id`,
      params,
      `SELECT count(*)::int AS total FROM (${base}) q`,
      params,
      url,
      (r) => ({
        id: r.id,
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
      (body.reason !== undefined &&
        (typeof body.reason !== "string" || body.reason.length > 200))
    ) {
      return h.fail(res, 400, "validation", "Provide a valid status and optional reason.", id);
    }
    const client = await pool.connect();
    try {
      await client.query("BEGIN");
      const found = await client.query(
        "SELECT status FROM mobile_users WHERE id = $1 AND role = $2 FOR UPDATE",
        [userId, role],
      );
      const before = found.rows[0]?.status;
      if (!before || before === "deleted") {
        await client.query("ROLLBACK");
        return h.fail(res, 404, "not_found", "Account not found.", id);
      }
      const t = new Date(now());
      await client.query("UPDATE mobile_users SET status = $2, updated_at = $3 WHERE id = $1", [
        userId,
        body.status,
        t,
      ]);
      if (body.status === "blocked") {
        await client.query(
          "UPDATE mobile_sessions SET revoked_at = $2 WHERE user_id = $1 AND revoked_at IS NULL",
          [userId, t],
        );
      }
      await h.writeAudit(
        client,
        user,
        id,
        `${role}.${body.status === "blocked" ? "blocked" : "unblocked"}`,
        role,
        userId,
        { before: { status: before }, after: { status: body.status }, reason: body.reason ?? null },
      );
      await client.query("COMMIT");
      return h.reply(res, 200, { id: userId, accountStatus: body.status }, id);
    } catch (error) {
      await client.query("ROLLBACK").catch(() => {});
      throw error;
    } finally {
      client.release();
    }
  }

  async function listSubscriptions(url, res, user, id, h) {
    if (!can(user, "subscriptions.read")) return deny(h, res, id, "view subscriptions");
    const params = [new Date(now()), oneOf(url, "status", ["active", "expired", "cancelled"])];
    const base = `
      WITH s AS (
        SELECT sub.id, COALESCE(NULLIF(bz.business_name, ''), NULLIF(u.display_name, ''), '(no name)') AS name,
               sub.plan_name, sub.starts_at, sub.expires_at, sub.contact_limit,
               CASE WHEN sub.cancelled_at IS NOT NULL THEN 'cancelled'
                    WHEN sub.starts_at <= $1 AND sub.expires_at > $1 THEN 'active'
                    ELSE 'expired' END AS status,
               (SELECT count(*)::int FROM contact_events e WHERE e.subscription_id = sub.id) AS used
        FROM subscriptions sub
        JOIN mobile_users u ON u.id = sub.business_id
        LEFT JOIN businesses bz ON bz.user_id = u.id)
      SELECT * FROM s WHERE $2::text IS NULL OR status = $2`;
    return page(
      res,
      id,
      h,
      `${base} ORDER BY id DESC`,
      params,
      `SELECT count(*)::int AS total FROM (${base}) q`,
      params,
      url,
      (r) => ({
        id: String(r.id),
        businessName: r.name,
        planName: r.plan_name,
        status: r.status,
        startsAt: r.starts_at,
        expiresAt: r.expires_at,
        contactsRemaining: r.contact_limit == null ? "unlimited" : Math.max(0, r.contact_limit - r.used),
      }),
    );
  }

  async function listPayments(url, res, user, id, h) {
    if (!can(user, "payments.read")) return deny(h, res, id, "view payments");
    const params = [oneOf(url, "status", ["pending", "paid", "failed", "cancelled"])];
    const from = `FROM purchases p JOIN mobile_users u ON u.id = p.business_id
                  LEFT JOIN businesses bz ON bz.user_id = u.id
                  WHERE ($1::text IS NULL OR p.status = $1)`;
    return page(
      res,
      id,
      h,
      `SELECT p.id, COALESCE(NULLIF(bz.business_name, ''), NULLIF(u.display_name, ''), '(no name)') AS name,
              p.plan_name, p.amount_inr, p.status, p.created_at ${from} ORDER BY p.created_at DESC, p.id`,
      params,
      `SELECT count(*)::int AS total ${from}`,
      params,
      url,
      (r) => ({
        reference: r.id,
        businessName: r.name,
        planName: r.plan_name,
        amountInr: r.amount_inr,
        status: r.status,
        createdAt: r.created_at,
      }),
    );
  }

  // --- plan catalogue ---

  const PLAN_COLUMNS = `id, name, price_inr AS "priceInr", duration_days AS "durationDays",
    contact_limit AS "contactLimit", benefits, recommended, is_active AS "isActive",
    display_order AS "displayOrder", updated_at AS "updatedAt"`;

  async function listPlans(url, res, user, id, h) {
    if (!can(user, "subscriptions.read")) return deny(h, res, id, "view plans");
    return page(
      res,
      id,
      h,
      `SELECT ${PLAN_COLUMNS} FROM subscription_plans ORDER BY display_order, id`,
      [],
      "SELECT count(*)::int AS total FROM subscription_plans",
      [],
      url,
    );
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
    const client = await pool.connect();
    try {
      await client.query("BEGIN");
      if (plan.recommended) await client.query("UPDATE subscription_plans SET recommended = false");
      const created = await client.query(
        `INSERT INTO subscription_plans(id, name, price_inr, duration_days, contact_limit, benefits,
                                        recommended, display_order, created_at, updated_at)
         VALUES ($1, $2, $3, $4, $5, $6::jsonb, $7, $8, $9, $9) RETURNING ${PLAN_COLUMNS}`,
        [
          plan.id, plan.name, plan.priceInr, plan.durationDays, plan.contactLimit,
          JSON.stringify(plan.benefits), plan.recommended, plan.displayOrder, new Date(now()),
        ],
      );
      await h.writeAudit(client, user, id, "plan.created", "plan", plan.id, { after: plan });
      await client.query("COMMIT");
      return h.reply(res, 201, created.rows[0], id);
    } catch (error) {
      await client.query("ROLLBACK").catch(() => {});
      if (error.code === "23505")
        return h.fail(res, 409, "already_exists", "A plan with this ID already exists.", id);
      throw error;
    } finally {
      client.release();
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
    const client = await pool.connect();
    try {
      await client.query("BEGIN");
      const found = await client.query(
        `SELECT ${PLAN_COLUMNS} FROM subscription_plans WHERE id = $1 FOR UPDATE`,
        [planId],
      );
      const before = found.rows[0];
      if (!before) {
        await client.query("ROLLBACK");
        return h.fail(res, 404, "not_found", "Plan not found.", id);
      }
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
      if (next.recommended && !next.isActive) {
        await client.query("ROLLBACK");
        return h.fail(res, 400, "validation", "An inactive plan cannot be recommended.", id);
      }
      if (next.recommended && !before.recommended)
        await client.query("UPDATE subscription_plans SET recommended = false WHERE id <> $1", [planId]);
      const changed = await client.query(
        `UPDATE subscription_plans SET name = $2, price_inr = $3, duration_days = $4, contact_limit = $5,
                benefits = $6::jsonb, recommended = $7, is_active = $8, display_order = $9, updated_at = $10
         WHERE id = $1 RETURNING ${PLAN_COLUMNS}`,
        [
          planId, next.name, next.priceInr, next.durationDays, next.contactLimit,
          JSON.stringify(next.benefits), next.recommended, next.isActive, next.displayOrder, new Date(now()),
        ],
      );
      const { updatedAt: _a, id: _b, ...beforeFields } = before;
      await h.writeAudit(client, user, id, "plan.updated", "plan", planId, {
        before: beforeFields,
        after: next,
      });
      await client.query("COMMIT");
      return h.reply(res, 200, changed.rows[0], id);
    } catch (error) {
      await client.query("ROLLBACK").catch(() => {});
      throw error;
    } finally {
      client.release();
    }
  }

  // --- dashboard figures for the mobile data ---

  async function dashboardMobile(from, to, user) {
    const t = new Date(now());
    const counts = (
      await pool.query(
        `SELECT
           (SELECT count(*)::int FROM mobile_users WHERE role = 'worker' AND status = 'active') AS workers,
           (SELECT count(*)::int FROM mobile_users u JOIN workers w ON w.user_id = u.id
             WHERE u.status = 'active' AND w.available AND w.listed) AS "workersAvailable",
           (SELECT count(*)::int FROM mobile_users WHERE role = 'business' AND status = 'active') AS businesses,
           (SELECT count(DISTINCT business_id)::int FROM subscriptions
             WHERE cancelled_at IS NULL AND starts_at <= $1 AND expires_at > $1) AS "activeSubscriptions"`,
        [t],
      )
    ).rows[0];
    const metrics = [
      { key: "workers_active", label: "Active workers", value: counts.workers },
      { key: "workers_available", label: "Workers available now", value: counts.workersAvailable },
      { key: "businesses_active", label: "Active business users", value: counts.businesses },
      { key: "subscriptions_active", label: "Active subscriptions", value: counts.activeSubscriptions },
    ];
    const growth = await pool.query(
      `SELECT to_char(date_trunc('day', created_at), 'YYYY-MM-DD') AS period, count(*)::int AS count
       FROM mobile_users WHERE role = 'worker' AND created_at BETWEEN $1 AND $2
       GROUP BY 1 ORDER BY 1`,
      [from, to],
    );
    let revenue = [];
    if (can(user, "payments.read")) {
      const sum = await pool.query(
        `SELECT COALESCE(sum(amount_inr), 0)::int AS total FROM purchases
         WHERE status = 'paid' AND settled_at BETWEEN $1 AND $2`,
        [from, to],
      );
      metrics.push({ key: "revenue_period", label: "Revenue in period (INR)", value: sum.rows[0].total });
      revenue = (
        await pool.query(
          `SELECT to_char(date_trunc('day', settled_at), 'YYYY-MM-DD') AS period,
                  sum(amount_inr)::int AS "amountInr"
           FROM purchases WHERE status = 'paid' AND settled_at BETWEEN $1 AND $2
           GROUP BY 1 ORDER BY 1`,
          [from, to],
        )
      ).rows;
    }
    return { metrics, workerGrowth: growth.rows, subscriptionRevenue: revenue };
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
