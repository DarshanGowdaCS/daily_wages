"use strict";

const { test } = require("node:test");
const assert = require("node:assert/strict");
const crypto = require("node:crypto");
const { createServer } = require("../server");
const { createAdminApi } = require("./api");
const { openTestDatabase, testUri } = require("../mongo/test-support");
const {
  encryptMfaSecret,
  hashPassword,
  newMfaSecret,
  totp,
} = require("./security");


test(
  "MongoDB admin auth, MFA, permissions, skills CRUD, audit and legacy mobile catalog",
  { skip: !testUri },
  async (t) => {
    const keyHex = process.env.ZLUDO_TEST_ENCRYPTION_KEY;
    assert.match(
      keyHex ?? "",
      /^[a-f\d]{64}$/i,
      "set ZLUDO_TEST_ENCRYPTION_KEY to a 32-byte hex value",
    );
    const env = {
      NODE_ENV: "test",
      ADMIN_ORIGIN: "http://127.0.0.1:4210",
      ADMIN_ENCRYPTION_KEY: keyHex,
    };
    const database = await openTestDatabase();
    const { client, db, media } = database;
    const secret = newMfaSecret();
    const adminId = crypto.randomUUID();
    const email = `admin-${adminId}@example.test`;
    const stamp = new Date();
    await db.collection("admin_users").insertOne({
      _id: adminId,
      email,
      display_name: "Operations Test",
      role: "operations_admin",
      permissions: ["skills.read", "skills.write", "audit.read"],
      password_hash: await hashPassword("A-long-test-password-93"),
      mfa_secret_encrypted: encryptMfaSecret(secret, Buffer.from(keyHex, "hex")),
      is_active: true,
      failed_login_count: 0,
      locked_until: null,
      last_login_at: null,
      created_at: stamp,
      updated_at: stamp,
    });

    const adminApi = createAdminApi({ client, db, media, env });
    const { server } = createServer({ adminApi });
    await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
    const base = `http://127.0.0.1:${server.address().port}`;
    const origin = env.ADMIN_ORIGIN;
    const request = (path, options = {}) =>
      fetch(`${base}${path}`, {
        ...options,
        headers: {
          Origin: origin,
          ...(options.body ? { "Content-Type": "application/json" } : {}),
          ...options.headers,
        },
      });

    t.after(async () => {
      await new Promise((resolve) => server.close(resolve));
      await db
        .collection("admin_sessions")
        .updateMany({ admin_id: adminId }, { $set: { revoked_at: new Date() } });
      await db
        .collection("admin_users")
        .updateOne({ _id: adminId }, { $set: { is_active: false } });
      await database.close();
    });

    const unauthorized = await request("/api/admin/v1/auth/session");
    assert.equal(unauthorized.status, 401);

    const login = await request("/api/admin/v1/auth/login", {
      method: "POST",
      body: JSON.stringify({ email, password: "A-long-test-password-93" }),
    });
    assert.equal(login.status, 200);
    const challenge = await login.json();
    assert.equal(challenge.mfaRequired, true);

    const badCode = await request("/api/admin/v1/auth/mfa/verify", {
      method: "POST",
      body: JSON.stringify({
        challengeId: challenge.challengeId,
        code: "invalid",
      }),
    });
    assert.equal(badCode.status, 401);

    const verified = await request("/api/admin/v1/auth/mfa/verify", {
      method: "POST",
      body: JSON.stringify({
        challengeId: challenge.challengeId,
        code: totp(secret),
      }),
    });
    assert.equal(verified.status, 200);
    const session = await verified.json();
    assert.equal(session.admin.role, "operations_admin");
    assert.ok(session.admin.permissions.includes("skills.write"));
    const setCookies = verified.headers.getSetCookie();
    const sessionCookie = setCookies
      .find((cookie) => cookie.startsWith("zludo_admin="))
      ?.split(";")[0];
    const csrfCookie = setCookies
      .find((cookie) => cookie.startsWith("zludo_csrf="))
      ?.split(";")[0];
    assert.ok(sessionCookie);
    assert.ok(csrfCookie);
    const csrf = csrfCookie.slice("zludo_csrf=".length);
    const authHeaders = {
      Cookie: `${sessionCookie}; ${csrfCookie}`,
      "X-CSRF-Token": csrf,
    };

    const csrfDenied = await request("/api/admin/v1/skills", {
      method: "POST",
      headers: { Cookie: `${sessionCookie}; ${csrfCookie}` },
      body: JSON.stringify({
        id: "nonceskill",
        names: { en: "New", hi: "नया", kn: "ಹೊಸ", ta: "புதிய", te: "కొత్త" },
        category: "trades",
        displayOrder: 500,
      }),
    });
    assert.equal(csrfDenied.status, 403);

    const newId = `testNew${crypto.randomBytes(3).toString("hex")}`;
    const created = await request("/api/admin/v1/skills", {
      method: "POST",
      headers: authHeaders,
      body: JSON.stringify({
        id: newId,
        names: {
          en: "Test Skill",
          hi: "परीक्षण",
          kn: "ಪರೀಕ್ಷೆ",
          ta: "சோதனை",
          te: "పరీక్ష",
        },
        category: "trades",
        displayOrder: 500,
      }),
    });
    assert.equal(created.status, 201);
    const skill = await created.json();
    assert.equal(skill.mobileSupported, false);
    assert.equal(skill.isActive, true);

    const update = await request(`/api/admin/v1/skills/${newId}`, {
      method: "PATCH",
      headers: authHeaders,
      body: JSON.stringify({ isActive: false }),
    });
    assert.equal(update.status, 200);
    assert.equal((await update.json()).isActive, false);

    const imagePath = `/api/admin/v1/skills/${newId}/image`;
    const png = Buffer.concat([
      Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
      crypto.randomBytes(64),
    ]);
    const putImage = (body, headers = authHeaders) =>
      request(imagePath, {
        method: "PUT",
        headers: { ...headers, "Content-Type": "image/png" },
        body,
      });
    assert.equal((await putImage(png, { Cookie: authHeaders.Cookie })).status, 403);
    assert.equal((await putImage(Buffer.from("<svg></svg>"))).status, 400);
    assert.equal((await putImage(Buffer.alloc(512 * 1024 + 1, 0xff))).status, 413);
    assert.equal((await putImage(png)).status, 200);
    const served = await request(imagePath, { headers: { Cookie: authHeaders.Cookie } });
    assert.equal(served.status, 200);
    assert.equal(served.headers.get("content-type"), "image/png");
    assert.deepEqual(Buffer.from(await served.arrayBuffer()), png);
    const listed = await request(`/api/admin/v1/skills?search=${newId}`, {
      headers: { Cookie: authHeaders.Cookie },
    });
    assert.equal((await listed.json()).items[0].hasImage, true);
    assert.equal(
      (await request(imagePath, { method: "DELETE", headers: authHeaders })).status,
      200,
    );
    assert.equal(
      (await request(imagePath, { headers: { Cookie: authHeaders.Cookie } })).status,
      404,
    );
    assert.equal((await putImage(png)).status, 200);

    const logs = await request(
      `/api/admin/v1/audit-logs?targetType=skill&search=${newId}`,
      { headers: { Cookie: authHeaders.Cookie } },
    );
    assert.equal(logs.status, 200);
    const events = await logs.json();
    assert.ok(
      events.items.some(
        (event) => event.action === "skill.created" && event.targetId === newId,
      ),
    );
    assert.ok(
      events.items.some(
        (event) => event.action === "skill.updated" && event.targetId === newId,
      ),
    );
    // The application's database role cannot rewrite or delete audit events.
    await assert.rejects(
      db
        .collection("admin_audit_events")
        .updateMany({ target_id: newId }, { $set: { action: "tampered" } }),
      /not authorized|unauthorized|Unauthorized/i,
    );
    await assert.rejects(
      db.collection("admin_audit_events").deleteMany({ target_id: newId }),
      /not authorized|unauthorized|Unauthorized/i,
    );

    const legacy = await request("/skills", {
      headers: { Authorization: "Bearer business:test" },
    });
    assert.equal(legacy.status, 200);
    const catalog = await legacy.json();
    assert.ok(Array.isArray(catalog.skillIds));
    assert.ok(catalog.skillIds.includes("electrician"));
    assert.ok(!catalog.skillIds.includes(newId));
    assert.equal(
      catalog.skills.find((item) => item.id === "electrician").names.kn,
      "ಎಲೆಕ್ಟ್ರಿಷಿಯನ್",
    );

    const logout = await request("/api/admin/v1/auth/logout", {
      method: "POST",
      headers: authHeaders,
      body: "{}",
    });
    assert.equal(logout.status, 200);
    const expired = await request("/api/admin/v1/auth/session", {
      headers: { Cookie: authHeaders.Cookie },
    });
    assert.equal(expired.status, 401);
  },
);
