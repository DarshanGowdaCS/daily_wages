"use strict";

const { test } = require("node:test");
const assert = require("node:assert/strict");
const crypto = require("node:crypto");
const { createServer } = require("../server");
const { createAdminApi } = require("./api");
const { migrate } = require("./migrate");
const { createAdminPool } = require("./database");
const {
  encryptMfaSecret,
  hashPassword,
  newMfaSecret,
  totp,
} = require("./security");

const databaseUrl = process.env.KAAMNOW_TEST_DATABASE_URL;

test(
  "PostgreSQL admin auth, MFA, permissions, skills CRUD, audit and legacy mobile catalog",
  { skip: !databaseUrl },
  async (t) => {
    const keyHex = process.env.KAAMNOW_TEST_ENCRYPTION_KEY;
    assert.match(
      keyHex ?? "",
      /^[a-f\d]{64}$/i,
      "set KAAMNOW_TEST_ENCRYPTION_KEY to a 32-byte hex value",
    );
    const env = {
      NODE_ENV: "test",
      ADMIN_ORIGIN: "http://127.0.0.1:4210",
      ADMIN_ENCRYPTION_KEY: keyHex,
    };
    const pool = createAdminPool({
      DATABASE_URL: databaseUrl,
      DATABASE_POOL_SIZE: "1",
    });
    await migrate(pool);
    const secret = newMfaSecret();
    const adminId = crypto.randomUUID();
    const email = `admin-${adminId}@example.test`;
    await pool.query(
      `INSERT INTO admin_users(id,email,display_name,role,permissions,password_hash,mfa_secret_encrypted)
    VALUES($1,$2,'Operations Test','operations_admin',$3,$4,$5)`,
      [
        adminId,
        email,
        ["skills.read", "skills.write", "audit.read"],
        await hashPassword("A-long-test-password-93"),
        encryptMfaSecret(secret, Buffer.from(keyHex, "hex")),
      ],
    );

    const adminApi = createAdminApi({ pool, env });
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
      await pool.query(
        "UPDATE admin_sessions SET revoked_at = now() WHERE admin_id = $1",
        [adminId],
      );
      await pool.query(
        "UPDATE admin_users SET is_active = false WHERE id = $1",
        [adminId],
      );
      await pool.end();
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
      .find((cookie) => cookie.startsWith("kaamnow_admin="))
      ?.split(";")[0];
    const csrfCookie = setCookies
      .find((cookie) => cookie.startsWith("kaamnow_csrf="))
      ?.split(";")[0];
    assert.ok(sessionCookie);
    assert.ok(csrfCookie);
    const csrf = csrfCookie.slice("kaamnow_csrf=".length);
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
    await assert.rejects(
      pool.query(
        "UPDATE admin_audit_events SET action = 'tampered' WHERE target_id = $1",
        [newId],
      ),
      /append-only/,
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
