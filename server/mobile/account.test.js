"use strict";
// Runs only when KAAMNOW_TEST_DATABASE_URL points at a throwaway PostgreSQL database.
const { test } = require("node:test");
const assert = require("node:assert/strict");
const crypto = require("node:crypto");
const { createServer } = require("../server");
const { createAdminPool } = require("../admin/database");
const { migrate } = require("../admin/migrate");
const { createPostgresStore } = require("./store-pg");
const { createMobileAuth } = require("./auth");
const { createMobileAccount } = require("./account");

const databaseUrl = process.env.KAAMNOW_TEST_DATABASE_URL;

test(
  "PostgreSQL account lifecycle: profile, phone change and deletion",
  { skip: !databaseUrl },
  async (t) => {
    const pool = createAdminPool({ DATABASE_URL: databaseUrl, DATABASE_POOL_SIZE: "4" });
    await migrate(pool);
    const clock = { t: Date.now() };
    const now = () => clock.t;
    const codes = new Map();
    const sent = [];
    const otpProvider = {
      name: "test",
      send: async (phone, code) => {
        codes.set(phone, code);
        sent.push(phone);
      },
    };
    const store = createPostgresStore({ pool, now });
    const mobileAuth = createMobileAuth({ pool, otpProvider, secret: crypto.randomBytes(32), now });
    const mobileAccount = createMobileAccount({ pool, auth: mobileAuth });
    const { server } = createServer({
      store,
      mobileAuth,
      mobileAccount,
      now,
      allowDevTokens: false,
    });
    await new Promise((r) => server.listen(0, "127.0.0.1", r));
    const base = `http://127.0.0.1:${server.address().port}`;
    t.after(async () => {
      await new Promise((r) => server.close(r));
      await pool.end();
    });

    const call = async (method, path, { token, body } = {}) => {
      const res = await fetch(base + path, {
        method,
        headers: token ? { Authorization: `Bearer ${token}` } : {},
        body: body === undefined ? undefined : JSON.stringify(body),
      });
      const text = await res.text();
      return { status: res.status, body: text ? JSON.parse(text) : undefined };
    };
    const phone = () => `9${String(crypto.randomInt(0, 1e9)).padStart(9, "0")}`;
    const signIn = async (number, role, name = "Test User") => {
      const req = await call("POST", "/auth/otp/request", { body: { phone: number, role } });
      assert.equal(req.status, 200);
      clock.t += 60_000;
      const verify = await call("POST", "/auth/otp/verify", {
        body: { challengeId: req.body.challengeId, code: codes.get(`+91${number}`), name },
      });
      assert.equal(verify.status, 200);
      return verify.body;
    };
    const codeFor = (number) => codes.get(`+91${number}`);

    // --- profile ---
    const oldNumber = phone();
    const newNumber = phone();
    const a = await signIn(oldNumber, "worker", "Asha");
    const aOther = await signIn(oldNumber, "worker"); // a second device
    assert.equal((await call("GET", "/me", { token: a.accessToken })).body.name, "Asha");
    const patched = await call("PATCH", "/me", { token: a.accessToken, body: { name: "Asha K", language: "hi" } });
    assert.equal(patched.status, 200);
    assert.equal(patched.body.name, "Asha K");
    assert.equal(patched.body.language, "hi");
    assert.equal((await call("PATCH", "/me", { token: a.accessToken, body: { language: "xx" } })).status, 400);
    assert.equal((await call("PATCH", "/me", { token: a.accessToken, body: { name: "  " } })).status, 400);
    assert.equal((await call("GET", "/me")).status, 401);

    // --- phone change needs a code at the old number, then one at the new ---
    assert.equal((await call("POST", "/account/phone-change", { token: a.accessToken, body: { newPhone: "12345" } })).status, 400);
    assert.equal((await call("POST", "/account/phone-change", { token: a.accessToken, body: { newPhone: oldNumber } })).status, 400);
    const begin = await call("POST", "/account/phone-change", { token: a.accessToken, body: { newPhone: newNumber } });
    assert.equal(begin.status, 200);
    assert.equal(begin.body.stage, "currentNumber");
    assert.equal(sent.at(-1), `+91${oldNumber}`, "the first code goes to the current number");
    clock.t += 60_000;

    const wrong = codeFor(oldNumber) === "111111" ? "222222" : "111111";
    assert.equal(
      (await call("POST", "/account/phone-change/verify", { token: a.accessToken, body: { challengeId: begin.body.challengeId, code: wrong } })).status,
      400,
    );
    // Another signed-in user cannot use this challenge.
    const intruder = await signIn(phone(), "business");
    assert.equal(
      (await call("POST", "/account/phone-change/verify", { token: intruder.accessToken, body: { challengeId: begin.body.challengeId, code: codeFor(oldNumber) } })).status,
      400,
    );
    // A sign-in code is not a deletion or phone-change code.
    const loginChallenge = await call("POST", "/auth/otp/request", { body: { phone: oldNumber, role: "worker" } });
    assert.equal(loginChallenge.status, 200);
    clock.t += 60_000;
    assert.equal(
      (await call("POST", "/account/phone-change/verify", { token: a.accessToken, body: { challengeId: loginChallenge.body.challengeId, code: codeFor(oldNumber) } })).status,
      400,
    );

    // Start again with a fresh challenge and the right code.
    const begin2 = await call("POST", "/account/phone-change", { token: a.accessToken, body: { newPhone: newNumber } });
    assert.equal(begin2.status, 200);
    const verifyCurrent = await call("POST", "/account/phone-change/verify", {
      token: a.accessToken,
      body: { challengeId: begin2.body.challengeId, code: codeFor(oldNumber) },
    });
    assert.equal(verifyCurrent.status, 200);
    assert.equal(verifyCurrent.body.stage, "newNumber");
    assert.equal(sent.at(-1), `+91${newNumber}`, "the second code goes to the new number");
    clock.t += 60_000;
    // The first code cannot be reused for the second step.
    assert.equal(
      (await call("POST", "/account/phone-change/verify", { token: a.accessToken, body: { challengeId: begin2.body.challengeId, code: codeFor(oldNumber) } })).status,
      400,
    );
    const done = await call("POST", "/account/phone-change/verify", {
      token: a.accessToken,
      body: { challengeId: verifyCurrent.body.challengeId, code: codeFor(newNumber) },
    });
    assert.equal(done.status, 200);
    assert.equal(done.body.phone, `+91${newNumber}`);
    assert.equal((await call("GET", "/me", { token: a.accessToken })).body.phone, `+91${newNumber}`);
    assert.equal((await call("GET", "/me", { token: aOther.accessToken })).status, 401, "other devices are signed out");
    const again = await signIn(newNumber, "worker");
    assert.equal(again.user.id, a.user.id, "the new number signs in to the same account");

    // A number already in use cannot be taken.
    const occupied = await signIn(phone(), "worker");
    const clash = await call("POST", "/account/phone-change", { token: again.accessToken, body: { newPhone: occupied.user.phone.slice(3) } });
    assert.equal(clash.status, 200, "starting does not reveal whether the number is registered");
    clock.t += 60_000;
    const c1 = await call("POST", "/account/phone-change/verify", {
      token: again.accessToken,
      body: { challengeId: clash.body.challengeId, code: codeFor(newNumber) },
    });
    assert.equal(c1.status, 200);
    clock.t += 60_000;
    const c2 = await call("POST", "/account/phone-change/verify", {
      token: again.accessToken,
      body: { challengeId: c1.body.challengeId, code: codeFor(occupied.user.phone.slice(3)) },
    });
    assert.equal(c2.status, 409);

    // --- profile picture: type is judged by content, links rotate, deletion erases ---
    const jpeg = Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), crypto.randomBytes(64)]);
    const putPhoto = (token, body) =>
      fetch(base + "/me/photo", {
        method: "PUT",
        headers: { Authorization: `Bearer ${token}`, "Content-Type": "image/jpeg" },
        body,
      });
    assert.equal((await putPhoto("bad", jpeg)).status, 401);
    assert.equal((await putPhoto(again.accessToken, Buffer.from("<script>alert(1)</script>"))).status, 400);
    assert.equal((await putPhoto(again.accessToken, Buffer.alloc(2 * 1024 * 1024 + 1, 0xff))).status, 413);
    const up1 = await putPhoto(again.accessToken, jpeg);
    assert.equal(up1.status, 200);
    const url1 = (await up1.json()).url;
    assert.match(url1, /^\/photos\/[0-9a-f-]{36}$/);
    const served = await fetch(base + url1);
    assert.equal(served.status, 200);
    assert.equal(served.headers.get("content-type"), "image/jpeg");
    assert.equal(served.headers.get("x-content-type-options"), "nosniff");
    assert.deepEqual(Buffer.from(await served.arrayBuffer()), jpeg);
    const url2 = (await (await putPhoto(again.accessToken, jpeg)).json()).url;
    assert.notEqual(url1, url2);
    assert.equal((await call("GET", "/me", { token: again.accessToken })).body.photoUrl, url2);
    assert.equal((await call("GET", "/workers/me", { token: again.accessToken })).body.photoUrl, url2);
    assert.equal((await fetch(base + url1)).status, 404, "a replaced link stops working");
    assert.equal((await fetch(base + "/photos/not-an-id")).status, 404);
    assert.equal((await call("DELETE", "/me/photo", { token: again.accessToken })).status, 204);
    assert.equal((await fetch(base + url2)).status, 404);
    assert.equal((await call("GET", "/me", { token: again.accessToken })).body.photoUrl, undefined);
    const url3 = (await (await putPhoto(again.accessToken, jpeg)).json()).url;

    // --- deletion needs a fresh code and a one-time proof ---
    await call("PUT", "/workers/me/profile", {
      token: again.accessToken,
      body: { latitude: 21.5, longitude: 71.5, allowContact: true },
    });
    await call("PUT", "/workers/me/skills", { token: again.accessToken, body: { skillIds: ["electrician"] } });
    await call("POST", "/workers/me/availability", { token: again.accessToken, body: { available: true } });

    assert.equal((await call("POST", "/account/deletion", { token: again.accessToken, body: {} })).status, 403);
    assert.equal(
      (await call("POST", "/account/deletion", { token: again.accessToken, body: { reauthToken: "x".repeat(40) } })).status,
      403,
    );
    clock.t += 60_000;
    const del = await call("POST", "/account/deletion/otp", { token: again.accessToken });
    assert.equal(del.status, 200);
    assert.equal(sent.at(-1), `+91${newNumber}`);
    assert.equal(
      (await call("POST", "/account/deletion/verify", { token: again.accessToken, body: { challengeId: del.body.challengeId, code: wrong === codeFor(newNumber) ? "333333" : wrong } })).status,
      400,
    );
    const proof = await call("POST", "/account/deletion/verify", {
      token: again.accessToken,
      body: { challengeId: del.body.challengeId, code: codeFor(newNumber) },
    });
    assert.equal(proof.status, 200);
    assert.equal(typeof proof.body.reauthToken, "string");

    const gone = await call("POST", "/account/deletion", {
      token: again.accessToken,
      body: { reauthToken: proof.body.reauthToken },
    });
    assert.equal(gone.status, 200);
    assert.equal(gone.body.status, "completed");
    assert.equal((await fetch(base + url3)).status, 404, "deletion erases the picture");
    assert.equal(
      (await call("POST", "/account/deletion", { token: again.accessToken, body: { reauthToken: proof.body.reauthToken } })).status,
      401,
      "the session is gone",
    );
    assert.equal((await call("GET", "/me", { token: again.accessToken })).status, 401);

    const row = (await pool.query("SELECT * FROM mobile_users WHERE id = $1", [again.user.id])).rows[0];
    assert.equal(row.status, "deleted");
    assert.equal(row.phone, null);
    assert.equal(row.display_name, "");
    const worker = (await pool.query("SELECT * FROM workers WHERE user_id = $1", [again.user.id])).rows[0];
    assert.equal(worker.listed, false);
    assert.equal(worker.latitude, null);
    assert.equal(
      (await pool.query("SELECT count(*)::int AS n FROM worker_skills WHERE worker_id = $1", [worker.id])).rows[0].n,
      0,
    );
    const record = (await pool.query("SELECT * FROM account_deletions WHERE user_id = $1", [again.user.id])).rows[0];
    assert.equal(record.id, gone.body.reference);
    assert.ok(record.completed_at);

    // The number is free again and starts a brand-new account.
    clock.t += 60_000;
    const fresh = await signIn(newNumber, "business");
    assert.notEqual(fresh.user.id, again.user.id);
    assert.equal(fresh.user.role, "business");
  },
);
