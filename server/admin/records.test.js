"use strict";
// Runs only when ZLUDO_TEST_MONGODB_URI points at a throwaway MongoDB database.
const { test } = require("node:test");
const assert = require("node:assert/strict");
const crypto = require("node:crypto");
const { createServer } = require("../server");
const { createAdminApi } = require("./api");
const { createMongoStore } = require("../mobile/store-mongo");
const { createBillingService } = require("../billing/service");
const { openTestDatabase, testUri } = require("../mongo/test-support");
const { nextId } = require("../mongo/db");
const { encryptMfaSecret, hashPassword, newMfaSecret, totp } = require("./security");


test(
  "admin records: workers, businesses, subscriptions, payments, plans, blocking, audit",
  { skip: !testUri },
  async (t) => {
    const keyHex = process.env.ZLUDO_TEST_ENCRYPTION_KEY;
    assert.match(keyHex ?? "", /^[a-f\d]{64}$/i);
    const env = { NODE_ENV: "test", ADMIN_ORIGIN: "http://127.0.0.1:4210", ADMIN_ENCRYPTION_KEY: keyHex };
    const database = await openTestDatabase();
    const { client, db, media } = database;
    const days = (n) => n * 86_400_000;
    const secret = newMfaSecret();
    const adminId = crypto.randomUUID();
    const email = `records-${adminId}@example.test`;
    const password = "A-long-test-password-93";
    const makeAdmin = async (id, mail, role) => {
      const stamp = new Date();
      return db.collection("admin_users").insertOne({
        _id: id,
        email: mail,
        display_name: "Records Test",
        role,
        permissions: [],
        password_hash: await hashPassword(password),
        mfa_secret_encrypted: encryptMfaSecret(secret, Buffer.from(keyHex, "hex")),
        is_active: true,
        failed_login_count: 0,
        locked_until: null,
        last_login_at: null,
        created_at: stamp,
        updated_at: stamp,
      });
    };
    await makeAdmin(adminId, email, "super_admin");
    const supportId = crypto.randomUUID();
    const supportEmail = `support-${supportId}@example.test`;
    await makeAdmin(supportId, supportEmail, "support_admin");

    // Refunds go through a provider that accepts them at once.
    const refundCalls = [];
    const gateway = {
      name: "razorpay",
      async refund(p, r) {
        refundCalls.push({ payment: p.providerPaymentId, amount: r.amountInr });
        return { providerRefundId: `rfnd_${tag}_${refundCalls.length}`, status: "processed" };
      },
    };
    const billing = createBillingService({ store: createMongoStore({ client, db }), providers: [gateway] });
    const { server } = createServer({ adminApi: createAdminApi({ client, db, media, env, billing }) });
    await new Promise((r) => server.listen(0, "127.0.0.1", r));
    const base = `http://127.0.0.1:${server.address().port}`;
    const tag = crypto.randomBytes(3).toString("hex");
    const created = { users: [], plans: [] };
    t.after(async () => {
      await new Promise((r) => server.close(r));
      await db.collection("admin_sessions").updateMany({ admin_id: { $in: [adminId, supportId] } }, { $set: { revoked_at: new Date() } });
      await db.collection("admin_users").updateMany({ _id: { $in: [adminId, supportId] } }, { $set: { is_active: false } });
      const subs = await db.collection("subscriptions").find({ business_id: { $in: created.users } }).toArray();
      await db.collection("contact_events").deleteMany({ subscription_id: { $in: subs.map((x) => x._id) } });
      await db.collection("subscriptions").deleteMany({ business_id: { $in: created.users } });
      await db.collection("purchases").deleteMany({ business_id: { $in: created.users } });
      await db.collection("workers").deleteMany({ user_id: { $in: created.users } });
      await db.collection("businesses").deleteMany({ user_id: { $in: created.users } });
      await db.collection("mobile_sessions").deleteMany({ user_id: { $in: created.users } });
      await db.collection("mobile_users").deleteMany({ _id: { $in: created.users } });
      await db.collection("subscription_plans").deleteMany({ _id: { $in: created.plans } });
      await db.collection("plan_versions").deleteMany({ plan_id: { $in: created.plans } });
      await db.collection("refunds").deleteMany({ business_id: { $in: created.users } });
      await db.collection("billing_audit_logs").deleteMany({ business_id: { $in: created.users } }).catch(() => {});
      await database.close();
    });

    const login = async (mail) => {
      const l = await (
        await fetch(`${base}/api/admin/v1/auth/login`, {
          method: "POST",
          headers: { Origin: env.ADMIN_ORIGIN, "Content-Type": "application/json" },
          body: JSON.stringify({ email: mail, password }),
        })
      ).json();
      const v = await fetch(`${base}/api/admin/v1/auth/mfa/verify`, {
        method: "POST",
        headers: { Origin: env.ADMIN_ORIGIN, "Content-Type": "application/json" },
        body: JSON.stringify({ challengeId: l.challengeId, code: totp(secret) }),
      });
      assert.equal(v.status, 200);
      const cookies = v.headers.getSetCookie().map((c) => c.split(";")[0]);
      const csrf = cookies.find((c) => c.startsWith("zludo_csrf=")).slice("zludo_csrf=".length);
      return async (method, path, body) => {
        const res = await fetch(base + "/api/admin/v1" + path, {
          method,
          headers: {
            Origin: env.ADMIN_ORIGIN,
            Cookie: cookies.join("; "),
            "X-CSRF-Token": csrf,
            ...(body ? { "Content-Type": "application/json" } : {}),
          },
          body: body ? JSON.stringify(body) : undefined,
        });
        return { status: res.status, body: await res.json() };
      };
    };
    const admin = await login(email);

    // Seed: one worker with a skill, one business with a paid subscription.
    const phone = () => `+919${String(crypto.randomInt(0, 1e9)).padStart(9, "0")}`;
    const workerUser = crypto.randomUUID();
    const bizUser = crypto.randomUUID();
    created.users.push(workerUser, bizUser);
    const workerPhone = phone();
    const ts = new Date();
    const user = (id, number, role, name) => ({ _id: id, phone: number, role, display_name: name, language: "en", status: "active", created_at: ts, updated_at: ts });
    await db.collection("mobile_users").insertMany([
      user(workerUser, workerPhone, "worker", `Zed${tag}`),
      user(bizUser, phone(), "business", `Biz${tag}`),
    ]);
    const firstSkill = await db.collection("skills").find().sort({ display_order: 1 }).limit(1).next();
    const workerId = await nextId(db, "workers");
    await db.collection("workers").insertOne({
      _id: workerId,
      user_id: workerUser,
      available: true,
      listed: true,
      allow_contact: false,
      location: { type: "Point", coordinates: [77.59461, 12.97161] },
      skills: [firstSkill._id],
      created_at: ts,
      updated_at: ts,
    });
    await db.collection("businesses").insertOne({ _id: bizUser, user_id: bizUser, business_name: `Acme ${tag}`, address: "", created_at: ts, updated_at: ts });
    const purchase = crypto.randomUUID();
    await db.collection("purchases").insertOne({
      _id: purchase,
      business_id: bizUser,
      plan_id: "monthly",
      plan_name: "Monthly",
      duration_days: 30,
      amount_inr: 199,
      status: "paid",
      idempotency_key: `key-${tag}-1`,
      created_at: ts,
      settled_at: ts,
    });
    await db.collection("subscriptions").insertOne({
      _id: await nextId(db, "subscriptions"),
      business_id: bizUser,
      purchase_id: purchase,
      plan_id: "monthly",
      plan_name: "Monthly",
      price_inr: 199,
      duration_days: 30,
      contact_limit: null,
      contacted_count: 0,
      starts_at: ts,
      expires_at: new Date(ts.getTime() + days(30)),
      created_at: ts,
    });

    // Workers: masked phone, coarse region, search, filters.
    const workers = await admin("GET", `/workers?search=Zed${tag}`);
    assert.equal(workers.status, 200);
    assert.equal(workers.body.total, 1);
    const item = workers.body.items[0];
    assert.equal(item.phone, `+91 ******${workerPhone.slice(-4)}`);
    assert.equal(item.region, "12.97, 77.59");
    assert.equal(item.availabilityStatus, "available");
    assert.equal(item.skillNames.length, 1);
    assert.equal(JSON.stringify(workers.body).includes(workerPhone), false);
    assert.equal((await admin("GET", `/workers?search=Zed${tag}&availability=unavailable`)).body.total, 0);
    assert.equal((await admin("GET", `/workers?search=${workerPhone.slice(-6)}`)).body.items.some((i) => i.id === workerUser), true);

    // Businesses, subscriptions, payments.
    const biz = (await admin("GET", `/businesses?search=Acme ${tag}`)).body;
    assert.equal(biz.total, 1);
    assert.equal(biz.items[0].subscriptionStatus, "active");
    assert.equal((await admin("GET", `/businesses?search=Acme ${tag}&subscriptionStatus=expired`)).body.total, 0);
    const subs = (await admin("GET", "/subscriptions?status=active&limit=100")).body.items.filter((s) => s.businessName === `Acme ${tag}`);
    assert.equal(subs.length, 1);
    assert.equal(subs[0].contactsRemaining, "unlimited");
    const pays = (await admin("GET", "/payments?status=paid&limit=100")).body.items.filter((p) => p.reference === purchase);
    assert.equal(pays.length, 1);
    assert.equal(pays[0].amountInr, 199);
    assert.equal((await admin("GET", `/subscriptions?search=Acme ${tag}`)).body.total, 1);
    assert.equal((await admin("GET", `/subscriptions?search=nomatch-${tag}`)).body.total, 0);
    assert.equal((await admin("GET", `/payments?search=Acme ${tag}`)).body.total, 1);
    assert.equal((await admin("GET", `/payments?search=nomatch-${tag}`)).body.total, 0);

    // Block: revokes sessions, audited; unblock restores. Bad input rejected.
    await db.collection("mobile_sessions").insertOne({
      _id: crypto.randomUUID(),
      user_id: workerUser,
      access_hash: crypto.randomBytes(32).toString("hex"),
      refresh_hash: crypto.randomBytes(32).toString("hex"),
      created_at: new Date(),
      access_expires_at: new Date(Date.now() + 3_600_000),
      refresh_expires_at: new Date(Date.now() + days(1)),
      revoked_at: null,
    });
    assert.equal((await admin("PATCH", `/workers/${workerUser}/status`, { status: "deleted" })).status, 400);
    assert.equal((await admin("PATCH", `/businesses/${workerUser}/status`, { status: "blocked" })).status, 404);
    assert.equal((await admin("PATCH", `/workers/${workerUser}/status`, { status: "blocked", reason: "abuse report" })).status, 200);
    assert.equal((await admin("GET", `/workers?search=Zed${tag}&accountStatus=blocked`)).body.total, 1);
    assert.equal(await db.collection("mobile_sessions").countDocuments({ user_id: workerUser, revoked_at: null }), 0);
    assert.equal((await admin("PATCH", `/workers/${workerUser}/status`, { status: "active" })).status, 200);
    const audits = await db.collection("admin_audit_events").find({ target_id: workerUser }).sort({ _id: 1 }).toArray();
    assert.deepEqual(audits.map((r) => r.action), ["worker.blocked", "worker.unblocked"]);

    // Plans: create, validate, update, single recommended plan, audited.
    const planId = `test_${tag}`;
    created.plans.push(planId);
    assert.equal((await admin("POST", "/plans", { id: planId, name: "Bad", priceInr: -5, durationDays: 10 })).status, 400);
    const plan = await admin("POST", "/plans", { id: planId, name: "Test plan", priceInr: 99, durationDays: 7, benefits: ["One"], recommended: true });
    assert.equal(plan.status, 201);
    assert.equal((await admin("POST", "/plans", { id: planId, name: "Dup", priceInr: 1, durationDays: 1 })).status, 409);
    const upd = await admin("PATCH", `/plans/${planId}`, { priceInr: 149, contactLimit: 20 });
    assert.equal(upd.status, 200);
    assert.equal(upd.body.priceInr, 149);
    assert.equal(upd.body.contactLimit, 20);
    assert.equal((await admin("PATCH", `/plans/${planId}`, { isActive: false })).status, 400);
    assert.equal((await admin("PATCH", "/plans/missing_plan", { priceInr: 5 })).status, 404);
    const planList = (await admin("GET", "/plans?limit=100")).body.items;
    assert.equal(planList.filter((p) => p.recommended).length, 1);
    const searchedPlans = (await admin("GET", `/plans?search=${planId.toUpperCase()}&status=active`)).body;
    assert.deepEqual(searchedPlans.items.map((p) => p.id), [planId]);
    assert.equal(searchedPlans.total, 1);
    const inactivePlans = (await admin("GET", `/plans?search=${planId}&status=inactive`)).body;
    assert.equal(inactivePlans.total, 0);
    const literalWildcard = (await admin("GET", "/plans?search=%25")).body;
    assert.equal(literalWildcard.total, 0);
    // existing purchases keep their original terms
    assert.equal((await db.collection("purchases").findOne({ _id: purchase })).amount_inr, 199);
    const planAudit = await db.collection("admin_audit_events").find({ target_id: planId }).sort({ _id: 1 }).toArray();
    assert.deepEqual(planAudit.map((r) => r.action), ["plan.created", "plan.updated"]);
    // restore the seeded recommendation
    await admin("PATCH", "/plans/quarterly", { recommended: true });

    // Plan versioning: a change to commercial terms starts a new version and keeps the old one.
    assert.equal(upd.body.version, 2);
    const versions = (await admin("GET", `/plans/${planId}/versions`)).body.items;
    assert.deepEqual(versions.map((v) => [v.version, v.priceInr, v.current]), [[2, 149, true], [1, 99, false]]);
    const sameVersion = await admin("PATCH", `/plans/${planId}`, { displayOrder: 7 });
    assert.equal(sameVersion.body.version, 2);
    const storeWarn = await admin("PATCH", `/plans/${planId}`, { googleProductId: `prod_${tag}`, priceInr: 159 });
    assert.equal(storeWarn.body.version, 3);
    assert.equal(storeWarn.body.warnings?.length, 1);
    assert.equal((await admin("PATCH", `/plans/${planId}`, { billingProvider: "app_store" })).status, 400);
    assert.equal((await admin("PATCH", `/plans/${planId}`, { renewalType: "recurring" })).status, 400);
    assert.equal((await admin("PATCH", `/plans/${planId}`, { billingProvider: "google_play" })).status, 200);
    assert.equal((await admin("GET", "/plans?limit=100")).body.items.find((p) => p.id === planId).renewalType, "prepaid");

    // Payments: every status is filterable; refunds are partial then full and revoke access.
    const paid2 = crypto.randomUUID();
    await db.collection("purchases").insertOne({
      _id: paid2,
      business_id: bizUser,
      plan_id: "monthly",
      plan_name: "Monthly",
      duration_days: 30,
      amount_inr: 500,
      status: "paid",
      idempotency_key: `key-${tag}-2`,
      provider: "razorpay",
      provider_ref: `plink_${tag}`,
      provider_payment_id: `pay_${tag}`,
      currency: "INR",
      refunded_amount_inr: 0,
      status_history: [{ status: "paid", at: ts, reason: null }],
      created_at: ts,
      settled_at: ts,
    });
    const sub2 = await nextId(db, "subscriptions");
    await db.collection("subscriptions").insertOne({
      _id: sub2,
      business_id: bizUser,
      purchase_id: paid2,
      plan_id: "monthly",
      plan_name: "Monthly",
      price_inr: 500,
      duration_days: 30,
      contact_limit: 5,
      contacted_count: 0,
      starts_at: ts,
      expires_at: new Date(ts.getTime() + days(30)),
      cancelled_at: null,
      cancel_reason: null,
      created_at: ts,
    });
    assert.equal((await admin("GET", "/payments?status=bogus")).body.total >= 2, true, "unknown status is ignored");
    assert.equal((await admin("GET", `/payments?status=partially_refunded&search=Acme ${tag}`)).body.total, 0);
    const detail0 = await admin("GET", `/payments/${paid2}`);
    assert.equal(detail0.status, 200);
    assert.equal(detail0.body.provider, "razorpay");
    assert.equal((await admin("GET", `/payments/${crypto.randomUUID()}`)).status, 404);
    assert.equal((await admin("POST", `/payments/${paid2}/refund`, { amountInr: 100 })).status, 400, "reason required");
    assert.equal((await admin("POST", `/payments/${paid2}/refund`, { amountInr: 900, reason: "too much" })).status, 400);
    const part = await admin("POST", `/payments/${paid2}/refund`, { amountInr: 100, reason: "goodwill" });
    assert.equal(part.status, 202);
    assert.equal((await admin("GET", `/payments?status=partially_refunded&search=Acme ${tag}`)).body.items[0].refundedAmountInr, 100);
    assert.equal((await db.collection("subscriptions").findOne({ _id: sub2 })).cancelled_at, null);
    const rest = await admin("POST", `/payments/${paid2}/refund`, { reason: "customer left" });
    assert.equal(rest.status, 202);
    assert.deepEqual(refundCalls.map((r) => r.amount), [100, 400]);
    assert.equal((await admin("POST", `/payments/${paid2}/refund`, { reason: "again" })).status, 409);
    const done = (await admin("GET", `/payments/${paid2}`)).body;
    assert.equal(done.status, "refunded");
    assert.equal(done.refundedAmountInr, 500);
    assert.equal(done.refunds.length, 2);
    assert.equal(done.subscription.cancelReason, "refunded");
    assert.ok(done.audit.some((a) => a.action === "subscription.revoked"));
    assert.equal((await admin("GET", "/refunds?status=processed&limit=100")).body.items.filter((r) => r.purchaseId === paid2).length, 2);
    assert.equal((await admin("GET", `/subscriptions?status=refunded&search=Acme ${tag}`)).body.total, 1);

    // Revoking a subscription by hand needs a reason and is audited.
    assert.equal((await admin("POST", `/subscriptions/${sub2}/revoke`, {})).status, 400);
    const subs1 = (await admin("GET", `/subscriptions?status=active&search=Acme ${tag}`)).body.items[0];
    assert.equal((await admin("POST", `/subscriptions/${subs1.id}/revoke`, { reason: "fraud check" })).status, 200);
    assert.equal((await admin("GET", `/subscriptions?status=revoked&search=Acme ${tag}`)).body.total, 1);
    assert.equal((await admin("POST", "/subscriptions/99999999/revoke", { reason: "nothing here" })).status, 404);
    const refundAudit = await db.collection("admin_audit_events").find({ target_id: paid2 }).toArray();
    assert.equal(refundAudit.filter((r) => r.action === "refund.requested").length >= 2, true);

    // Revenue is collected money minus processed refunds.
    const revenue = (await admin("GET", "/revenue")).body;
    assert.ok(revenue.totals.grossInr >= 699);
    assert.ok(revenue.totals.refundedInr >= 500);
    assert.equal(revenue.totals.netInr, revenue.totals.grossInr - revenue.totals.refundedInr);
    assert.ok(revenue.byPlan.some((r) => r.planId === "monthly"));
    assert.ok(revenue.monthly.length >= 1 && revenue.daily.length >= 1);
    assert.equal((await admin("GET", "/revenue?from=2020-01-01&to=2026-01-01")).status, 400);

    // Dashboard carries mobile figures.
    const dash = await admin("GET", "/dashboard/summary");
    assert.equal(dash.status, 200);
    const keys = dash.body.metrics.map((m) => m.key);
    for (const key of ["workers_active", "businesses_active", "subscriptions_active", "revenue_period"])
      assert.ok(keys.includes(key), key);

    // Least privilege: support cannot see payments or change plans.
    const support = await login(supportEmail);
    assert.equal((await support("GET", "/payments")).status, 403);
    assert.equal((await support("GET", "/revenue")).status, 403);
    assert.equal((await support("POST", `/payments/${paid2}/refund`, { reason: "nope" })).status, 403);
    assert.equal((await support("POST", `/subscriptions/${sub2}/revoke`, { reason: "nope" })).status, 403);
    assert.equal((await support("GET", "/subscriptions")).status, 200);
    assert.equal((await support("POST", "/plans", { id: "nope_plan", name: "x", priceInr: 1, durationDays: 1 })).status, 403);
  },
);
