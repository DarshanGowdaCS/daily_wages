"use strict";
// Runs only when KAAMNOW_TEST_DATABASE_URL points at a throwaway PostgreSQL database.
const { test } = require("node:test");
const assert = require("node:assert/strict");
const crypto = require("node:crypto");
const { createServer } = require("../server");
const { createAdminApi } = require("./api");
const { migrate } = require("./migrate");
const { createAdminPool } = require("./database");
const { encryptMfaSecret, hashPassword, newMfaSecret, totp } = require("./security");

const databaseUrl = process.env.KAAMNOW_TEST_DATABASE_URL;

test(
  "admin records: workers, businesses, subscriptions, payments, plans, blocking, audit",
  { skip: !databaseUrl },
  async (t) => {
    const keyHex = process.env.KAAMNOW_TEST_ENCRYPTION_KEY;
    assert.match(keyHex ?? "", /^[a-f\d]{64}$/i);
    const env = { NODE_ENV: "test", ADMIN_ORIGIN: "http://127.0.0.1:4210", ADMIN_ENCRYPTION_KEY: keyHex };
    const pool = createAdminPool({ DATABASE_URL: databaseUrl, DATABASE_POOL_SIZE: "4" });
    await migrate(pool);
    const secret = newMfaSecret();
    const adminId = crypto.randomUUID();
    const email = `records-${adminId}@example.test`;
    const password = "A-long-test-password-93";
    const makeAdmin = async (id, mail, role) =>
      pool.query(
        `INSERT INTO admin_users(id,email,display_name,role,permissions,password_hash,mfa_secret_encrypted)
         VALUES($1,$2,'Records Test',$3,'{}',$4,$5)`,
        [id, mail, role, await hashPassword(password), encryptMfaSecret(secret, Buffer.from(keyHex, "hex"))],
      );
    await makeAdmin(adminId, email, "super_admin");
    const supportId = crypto.randomUUID();
    const supportEmail = `support-${supportId}@example.test`;
    await makeAdmin(supportId, supportEmail, "support_admin");

    const { server } = createServer({ adminApi: createAdminApi({ pool, env }) });
    await new Promise((r) => server.listen(0, "127.0.0.1", r));
    const base = `http://127.0.0.1:${server.address().port}`;
    const tag = crypto.randomBytes(3).toString("hex");
    const created = { users: [], plans: [] };
    t.after(async () => {
      await new Promise((r) => server.close(r));
      await pool.query("UPDATE admin_sessions SET revoked_at = now() WHERE admin_id = ANY($1)", [[adminId, supportId]]);
      await pool.query("UPDATE admin_users SET is_active = false WHERE id = ANY($1)", [[adminId, supportId]]);
      await pool.query("DELETE FROM contact_events WHERE subscription_id IN (SELECT id FROM subscriptions WHERE business_id = ANY($1))", [created.users]);
      await pool.query("DELETE FROM subscriptions WHERE business_id = ANY($1)", [created.users]);
      await pool.query("DELETE FROM purchases WHERE business_id = ANY($1)", [created.users]);
      await pool.query("DELETE FROM mobile_users WHERE id = ANY($1)", [created.users]);
      await pool.query("DELETE FROM subscription_plans WHERE id = ANY($1)", [created.plans]);
      await pool.end();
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
      const csrf = cookies.find((c) => c.startsWith("kaamnow_csrf=")).slice("kaamnow_csrf=".length);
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
    await pool.query("INSERT INTO mobile_users(id, phone, role, display_name) VALUES($1,$2,'worker',$3)", [workerUser, workerPhone, `Zed${tag}`]);
    const w = await pool.query("INSERT INTO workers(user_id, available, latitude, longitude) VALUES($1,true,12.97161,77.59461) RETURNING id", [workerUser]);
    await pool.query("INSERT INTO worker_skills(worker_id, skill_id) SELECT $1, id FROM skills ORDER BY display_order LIMIT 1", [w.rows[0].id]);
    await pool.query("INSERT INTO mobile_users(id, phone, role, display_name) VALUES($1,$2,'business',$3)", [bizUser, phone(), `Biz${tag}`]);
    await pool.query("INSERT INTO businesses(user_id, business_name) VALUES($1,$2)", [bizUser, `Acme ${tag}`]);
    const purchase = crypto.randomUUID();
    const ts = new Date();
    await pool.query(
      `INSERT INTO purchases(id,business_id,plan_id,plan_name,duration_days,amount_inr,status,idempotency_key,created_at,settled_at)
       VALUES($1,$2,'monthly','Monthly',30,199,'paid','key-${tag}-1',$3,$3)`,
      [purchase, bizUser, ts],
    );
    await pool.query(
      `INSERT INTO subscriptions(business_id,purchase_id,plan_id,plan_name,price_inr,duration_days,starts_at,expires_at)
       VALUES($1,$2,'monthly','Monthly',199,30,$3,$3::timestamptz + interval '30 days')`,
      [bizUser, purchase, ts],
    );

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

    // Block: revokes sessions, audited; unblock restores. Bad input rejected.
    await pool.query(
      "INSERT INTO mobile_sessions(id,user_id,access_hash,refresh_hash,access_expires_at,refresh_expires_at) VALUES($1,$2,$3,$4,now()+interval '1 hour',now()+interval '1 day')",
      [crypto.randomUUID(), workerUser, crypto.randomBytes(32).toString("hex"), crypto.randomBytes(32).toString("hex")],
    );
    assert.equal((await admin("PATCH", `/workers/${workerUser}/status`, { status: "deleted" })).status, 400);
    assert.equal((await admin("PATCH", `/businesses/${workerUser}/status`, { status: "blocked" })).status, 404);
    assert.equal((await admin("PATCH", `/workers/${workerUser}/status`, { status: "blocked", reason: "abuse report" })).status, 200);
    assert.equal((await admin("GET", `/workers?search=Zed${tag}&accountStatus=blocked`)).body.total, 1);
    const live = await pool.query("SELECT count(*)::int AS n FROM mobile_sessions WHERE user_id = $1 AND revoked_at IS NULL", [workerUser]);
    assert.equal(live.rows[0].n, 0);
    assert.equal((await admin("PATCH", `/workers/${workerUser}/status`, { status: "active" })).status, 200);
    const audits = await pool.query("SELECT action FROM admin_audit_events WHERE target_id = $1 ORDER BY id", [workerUser]);
    assert.deepEqual(audits.rows.map((r) => r.action), ["worker.blocked", "worker.unblocked"]);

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
    // existing purchases keep their original terms
    assert.equal((await pool.query("SELECT amount_inr FROM purchases WHERE id = $1", [purchase])).rows[0].amount_inr, 199);
    const planAudit = await pool.query("SELECT action FROM admin_audit_events WHERE target_id = $1 ORDER BY id", [planId]);
    assert.deepEqual(planAudit.rows.map((r) => r.action), ["plan.created", "plan.updated"]);
    // restore the seeded recommendation
    await admin("PATCH", "/plans/quarterly", { recommended: true });

    // Dashboard carries mobile figures.
    const dash = await admin("GET", "/dashboard/summary");
    assert.equal(dash.status, 200);
    const keys = dash.body.metrics.map((m) => m.key);
    for (const key of ["workers_active", "businesses_active", "subscriptions_active", "revenue_period"])
      assert.ok(keys.includes(key), key);

    // Least privilege: support cannot see payments or change plans.
    const support = await login(supportEmail);
    assert.equal((await support("GET", "/payments")).status, 403);
    assert.equal((await support("POST", "/plans", { id: "nope_plan", name: "x", priceInr: 1, durationDays: 1 })).status, 403);
  },
);
