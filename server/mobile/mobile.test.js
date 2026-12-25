"use strict";
// Runs only when ZLUDO_TEST_MONGODB_URI points at a throwaway MongoDB database.
const { test } = require("node:test");
const assert = require("node:assert/strict");
const crypto = require("node:crypto");
const { createServer } = require("../server");
const { openTestDatabase, testUri } = require("../mongo/test-support");
const { createMongoStore } = require("./store-mongo");
const { createMobileAuth } = require("./auth");

const SECRET = "test-webhook-secret";

test(
  "MongoDB mobile API: sign-in, worker profile, search, subscription and contact limits",
  { skip: !testUri },
  async (t) => {
    const database = await openTestDatabase();
    const { client, db } = database;
    const clock = { t: Date.now() };
    const now = () => clock.t;
    const codes = new Map();
    const otpProvider = {
      name: "test",
      send: async (phone, code) => codes.set(phone, code),
    };
    const store = createMongoStore({ client, db, now });
    const mobileAuth = createMobileAuth({
      client,
      db,
      otpProvider,
      secret: crypto.randomBytes(32),
      now,
    });
    const { server } = createServer({
      store,
      mobileAuth,
      now,
      allowDevTokens: false,
      paymentWebhookSecret: SECRET,
    });
    await new Promise((r) => server.listen(0, "127.0.0.1", r));
    const base = `http://127.0.0.1:${server.address().port}`;
    const planId = `t${crypto.randomBytes(4).toString("hex")}`;
    t.after(async () => {
      await db.collection("subscription_plans").updateOne({ _id: planId }, { $set: { is_active: false } });
      await new Promise((r) => server.close(r));
      await database.close();
    });

    const call = async (method, path, { token, body, headers = {}, raw } = {}) => {
      const res = await fetch(base + path, {
        method,
        headers: { ...(token ? { Authorization: `Bearer ${token}` } : {}), ...headers },
        body: raw ?? (body === undefined ? undefined : JSON.stringify(body)),
      });
      const text = await res.text();
      return { status: res.status, body: text ? JSON.parse(text) : undefined };
    };
    const phone = () => `9${String(crypto.randomInt(0, 1e9)).padStart(9, "0")}`;
    const signIn = async (number, role, name = "Test User") => {
      const req = await call("POST", "/auth/otp/request", { body: { phone: number, role } });
      assert.equal(req.status, 200);
      clock.t += 60_000; // past the resend gap for the next request
      const verify = await call("POST", "/auth/otp/verify", {
        body: { challengeId: req.body.challengeId, code: codes.get(`+91${number}`), name },
      });
      return { req, verify };
    };
    const webhook = (event) => {
      const raw = JSON.stringify(event);
      const signature = crypto.createHmac("sha256", SECRET).update(raw).digest("hex");
      return call("POST", "/webhooks/payment", { raw, headers: { "x-signature": signature } });
    };

    // Plans are database rows; this one allows a single worker contact.
    await db.collection("subscription_plans").insertOne({
      _id: planId,
      name: "Test one",
      price_inr: 49,
      duration_days: 30,
      contact_limit: 1,
      benefits: [],
      recommended: false,
      is_active: true,
      display_order: 0,
      created_at: new Date(),
      updated_at: new Date(),
    });

    // --- one-time code rules ---
    const wrongPhone = phone();
    const first = await call("POST", "/auth/otp/request", { body: { phone: wrongPhone, role: "worker" } });
    assert.equal(first.status, 200);
    assert.equal(first.body.code, undefined);
    assert.equal(
      (await call("POST", "/auth/otp/request", { body: { phone: wrongPhone, role: "worker" } })).status,
      429,
      "a second code inside the resend gap is refused",
    );
    assert.equal(
      (await call("POST", "/auth/otp/request", { body: { phone: "12345", role: "worker" } })).status,
      400,
    );
    const real = codes.get(`+91${wrongPhone}`);
    const wrong = real === "111111" ? "222222" : "111111";
    for (let i = 0; i < 5; i += 1) {
      const bad = await call("POST", "/auth/otp/verify", {
        body: { challengeId: first.body.challengeId, code: wrong },
      });
      assert.equal(bad.status, 400);
    }
    const locked = await call("POST", "/auth/otp/verify", {
      body: { challengeId: first.body.challengeId, code: real },
    });
    assert.equal(locked.status, 400, "five wrong guesses lock the challenge");

    // --- workers sign up and publish themselves around a private spot ---
    const lat = 20 + Math.random() * 10;
    const lng = 70 + Math.random() * 10;
    const workerPhones = [phone(), phone(), phone()];
    const workers = [];
    for (const [i, number] of workerPhones.entries()) {
      const { verify } = await signIn(number, "worker", `Worker ${i + 1}`);
      assert.equal(verify.status, 200);
      assert.equal(verify.body.user.role, "worker");
      assert.equal(typeof verify.body.user.workerId, "number");
      workers.push({ token: verify.body.accessToken, id: verify.body.user.workerId, verify });
      const token = verify.body.accessToken;
      if (i === 0) {
        const fresh = await call("GET", "/workers/me", { token });
        assert.equal(fresh.body.allowContact, false, "contact sharing is opt-in");
      }
      assert.equal(
        (await call("PUT", "/workers/me/profile", { token, body: { latitude: lat + i * 0.001, longitude: lng, allowContact: true } })).status,
        200,
      );
      assert.equal(
        (await call("PUT", "/workers/me/skills", { token, body: { skillIds: ["electrician"] } })).status,
        200,
      );
    }
    assert.equal(
      (await call("PUT", "/workers/me/skills", { token: workers[0].token, body: { skillIds: ["nonsense"] } })).status,
      400,
    );
    assert.equal(
      (await call("PUT", "/workers/me/profile", { token: workers[0].token, body: { latitude: 120, longitude: 0 } })).status,
      400,
    );
    const mine = await call("GET", "/workers/me", { token: workers[0].token });
    assert.equal(mine.body.available, false, "a new worker is not listed until they say so");
    assert.deepEqual(mine.body.skillIds, ["electrician"]);
    for (const w of workers) {
      assert.equal(
        (await call("POST", "/workers/me/availability", { token: w.token, body: { available: true } })).body.available,
        true,
      );
    }

    // --- a business finds them ---
    const bizPhone = phone();
    const { verify: biz } = await signIn(bizPhone, "business", "Test Builders");
    assert.equal(biz.status, 200);
    const search = (token = biz.body.accessToken, extra = {}) =>
      call("POST", "/workers/search", {
        token,
        body: { skillIds: ["electrician"], latitude: lat, longitude: lng, radiusKm: 5, ...extra },
      });
    const found = await search();
    assert.equal(found.status, 200);
    assert.deepEqual(
      found.body.workers.map((w) => w.id),
      workers.map((w) => w.id),
      "nearest first",
    );
    assert.equal(JSON.stringify(found.body).includes("+91"), false, "search never exposes phone numbers");
    assert.equal((await search(biz.body.accessToken, { skillIds: ["plumber"] })).body.workers.length, 0);
    const paged = await search(biz.body.accessToken, { pageSize: 2 });
    assert.equal(paged.body.workers.length, 2);
    assert.equal(paged.body.nextCursor, "2");
    assert.equal((await search(workers[0].token)).status, 403, "workers cannot search");

    await call("POST", "/workers/me/availability", { token: workers[2].token, body: { available: false } });
    assert.equal((await search()).body.workers.length, 2, "unavailable workers are hidden");
    await call("POST", "/workers/me/availability", { token: workers[2].token, body: { available: true } });

    // --- subscription gating and limits ---
    assert.equal(
      (await call("POST", `/workers/${workers[0].id}/contact`, { token: biz.body.accessToken })).status,
      402,
    );
    const buy = await call("POST", "/subscription/purchases", {
      token: biz.body.accessToken,
      body: { planId },
      headers: { "Idempotency-Key": "pg-key-123456" },
    });
    assert.equal(buy.status, 201);
    const again = await call("POST", "/subscription/purchases", {
      token: biz.body.accessToken,
      body: { planId },
      headers: { "Idempotency-Key": "pg-key-123456" },
    });
    assert.equal(again.status, 200);
    assert.equal(again.body.orderId, buy.body.orderId);
    assert.equal(
      (await call("GET", `/subscription/purchases/${buy.body.orderId}`, { token: workers[0].token })).status,
      404,
    );
    assert.equal((await webhook({ orderId: buy.body.orderId, status: "paid", amountInr: 1 })).status, 400);
    assert.equal(
      (await call("GET", "/subscription", { token: biz.body.accessToken })).body.state,
      "paymentPending",
    );
    assert.equal((await webhook({ orderId: buy.body.orderId, status: "paid", amountInr: 49 })).status, 200);
    assert.equal((await webhook({ orderId: buy.body.orderId, status: "paid", amountInr: 49 })).status, 200);
    const state = await call("GET", "/subscription", { token: biz.body.accessToken });
    assert.equal(state.body.state, "active");
    assert.equal(state.body.contactsRemaining, 1);
    assert.equal(state.body.expiresAt, new Date(clock.t + 30 * 86_400_000).toISOString());

    const unlocked = await call("POST", `/workers/${workers[0].id}/contact`, { token: biz.body.accessToken });
    assert.equal(unlocked.status, 200);
    assert.equal(unlocked.body.phoneNumber, `+91${workerPhones[0]}`);
    assert.equal(
      (await call("POST", `/workers/${workers[0].id}/contact`, { token: biz.body.accessToken })).status,
      200,
      "repeat contact is free",
    );
    const over = await call("POST", `/workers/${workers[1].id}/contact`, { token: biz.body.accessToken });
    assert.equal(over.status, 402);
    assert.equal(over.body.error, "limit_reached");

    // Concurrent requests cannot exceed the limit.
    const { verify: biz2 } = await signIn(phone(), "business", "Second Builders");
    const order = await call("POST", "/subscription/purchases", {
      token: biz2.body.accessToken,
      body: { planId },
      headers: { "Idempotency-Key": "pg-key-654321" },
    });
    await webhook({ orderId: order.body.orderId, status: "paid", amountInr: 49 });
    const race = await Promise.all(
      [workers[1], workers[2]].map((w) =>
        call("POST", `/workers/${w.id}/contact`, { token: biz2.body.accessToken }),
      ),
    );
    assert.deepEqual(race.map((r) => r.status).sort(), [200, 402]);

    // Renewing while active extends from the current end and restores the contact allowance.
    const before = (await call("GET", "/subscription", { token: biz2.body.accessToken })).body.expiresAt;
    const renew = await call("POST", "/subscription/purchases", {
      token: biz2.body.accessToken,
      body: { planId },
      headers: { "Idempotency-Key": "pg-key-777777" },
    });
    await webhook({ orderId: renew.body.orderId, status: "paid", amountInr: 49 });
    const renewed = (await call("GET", "/subscription", { token: biz2.body.accessToken })).body;
    assert.equal(renewed.expiresAt, new Date(Date.parse(before) + 30 * 86_400_000).toISOString());
    assert.equal(renewed.contactsRemaining, 1);

    // A store transaction id can settle only one purchase.
    const txId = `GPA.${crypto.randomBytes(6).toString("hex")}`;
    const storeOrders = [];
    for (const key of ["pg-key-store-01", "pg-key-store-02"]) {
      const o = await call("POST", "/subscription/purchases", {
        token: biz2.body.accessToken,
        body: { planId },
        headers: { "Idempotency-Key": key },
      });
      storeOrders.push(o.body.orderId);
    }
    assert.ok(await store.activatePurchase(storeOrders[0], { storeTransactionId: txId }));
    assert.equal(await store.activatePurchase(storeOrders[1], { storeTransactionId: txId }), null);
    assert.equal(
      (await call("GET", `/subscription/purchases/${storeOrders[1]}`, { token: biz2.body.accessToken })).body.status,
      "pending",
      "the refused purchase stays unpaid",
    );

    // --- session handling ---
    const rotated = await call("POST", "/auth/refresh", { body: { refreshToken: workers[0].verify.body.refreshToken } });
    assert.equal(rotated.status, 200, "a refresh token younger than 30 days works");
    assert.equal((await call("GET", "/workers/me", { token: rotated.body.accessToken })).status, 200);
    const replay = await call("POST", "/auth/refresh", { body: { refreshToken: workers[0].verify.body.refreshToken } });
    assert.equal(replay.status, 401, "a rotated refresh token is refused");
    assert.equal(
      (await call("GET", "/workers/me", { token: rotated.body.accessToken })).status,
      401,
      "replaying a rotated token ends the session",
    );

    const { verify: fresh } = await signIn(workerPhones[1], "worker");
    assert.equal(fresh.status, 200);
    assert.equal(fresh.body.user.workerId, workers[1].id, "signing in again finds the same worker");
    assert.equal((await call("POST", "/auth/logout", { token: fresh.body.accessToken })).status, 204);
    assert.equal((await call("GET", "/workers/me", { token: fresh.body.accessToken })).status, 401);

    // A phone number belongs to one role, and blocked accounts cannot sign in.
    const conflict = await signIn(workerPhones[2], "business");
    assert.equal(conflict.verify.status, 409);
    await db.collection("mobile_users").updateOne({ phone: `+91${workerPhones[2]}` }, { $set: { status: "blocked" } });
    const blocked = await signIn(workerPhones[2], "worker");
    assert.equal(blocked.verify.status, 403);
    assert.equal(
      (await call("GET", "/workers/me", { token: workers[2].token })).status,
      401,
      "blocking ends existing sessions",
    );

    // Access tokens last an hour.
    clock.t += 2 * 60 * 60 * 1000;
    assert.equal((await call("GET", "/subscription", { token: biz.body.accessToken })).status, 401);
  },
);
