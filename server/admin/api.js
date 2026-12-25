"use strict";

const crypto = require("node:crypto");
const {
  cookieMap,
  decryptMfaSecret,
  encryptionKey,
  hashPassword,
  hashToken,
  safeEqual,
  token,
  verifyPassword,
  verifyTotp,
} = require("./security");
const { can, permissionsFor } = require("./permissions");
const { createAdminRecords } = require("./records");

const PREFIX = "/api/admin/v1";
const SESSION_MS = 8 * 60 * 60 * 1000;
const CHALLENGE_MS = 5 * 60 * 1000;
const AUTH_WINDOW_MS = 15 * 60 * 1000;
const MAX_ATTEMPTS = 5;
const PAGE_SIZE_MAX = 100;
const MOBILE_SKILLS = new Set([
  "electrician",
  "plumber",
  "painter",
  "carpenter",
  "mason",
  "constructionWorker",
  "welder",
  "driver",
  "cleaning",
  "gardener",
  "helper",
  "loading",
  "mechanic",
  "farm",
]);
const LOCALES = ["en", "hi", "kn", "ta", "te"];

function createAdminApi({ pool, now = Date.now, env = process.env }) {
  if (!pool) throw new TypeError("A PostgreSQL pool is required.");
  const secureCookies = env.NODE_ENV === "production";
  const origins = (env.ADMIN_ORIGIN ?? "")
    .split(",")
    .map((value) => value.trim())
    .filter(Boolean);
  const adminEncryptionKey = encryptionKey(env);
  const sessionCookie = secureCookies
    ? "__Host-kaamnow_admin"
    : "kaamnow_admin";
  const csrfCookie = secureCookies ? "__Host-kaamnow_csrf" : "kaamnow_csrf";

  function correlationId(req) {
    const supplied = req.headers["x-correlation-id"];
    return typeof supplied === "string" && /^[0-9a-f-]{36}$/i.test(supplied)
      ? supplied
      : crypto.randomUUID();
  }

  function reply(res, status, body, id) {
    res.writeHead(status, {
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": "no-store",
      "X-Content-Type-Options": "nosniff",
      "X-Frame-Options": "DENY",
      "Referrer-Policy": "no-referrer",
      "X-Correlation-Id": id,
    });
    res.end(JSON.stringify(body));
  }

  function fail(res, status, code, message, id) {
    return reply(
      res,
      status,
      { error: { code, message, correlationId: id } },
      id,
    );
  }

  async function readBody(req) {
    if (
      !String(req.headers["content-type"] ?? "")
        .toLowerCase()
        .startsWith("application/json")
    ) {
      const error = new Error("content type");
      error.status = 415;
      throw error;
    }
    const chunks = [];
    let length = 0;
    for await (const chunk of req) {
      length += chunk.length;
      if (length > 16 * 1024) {
        const error = new Error("too large");
        error.status = 413;
        throw error;
      }
      chunks.push(chunk);
    }
    if (length === 0) return {};
    try {
      const body = JSON.parse(Buffer.concat(chunks).toString("utf8"));
      if (!body || typeof body !== "object" || Array.isArray(body))
        throw new Error("bad shape");
      return body;
    } catch {
      const error = new Error("bad json");
      error.status = 400;
      throw error;
    }
  }

  function sameOrigin(req) {
    const requestOrigin = req.headers.origin;
    const expected = origins.length
      ? origins
      : !secureCookies && req.headers.host
        ? [`http://${req.headers.host}`]
        : [];
    return (
      typeof requestOrigin === "string" &&
      expected.some((value) => safeEqual(requestOrigin, value))
    );
  }

  function cookies(value) {
    const secure = secureCookies ? "; Secure" : "";
    return [
      `${sessionCookie}=${value.session}; Path=/; HttpOnly; SameSite=Strict${secure}; Max-Age=${Math.floor(SESSION_MS / 1000)}`,
      `${csrfCookie}=${value.csrf}; Path=/; SameSite=Strict${secure}; Max-Age=${Math.floor(SESSION_MS / 1000)}`,
    ];
  }

  function clearCookies() {
    const secure = secureCookies ? "; Secure" : "";
    return [
      `${sessionCookie}=; Path=/; HttpOnly; SameSite=Strict${secure}; Max-Age=0`,
      `${csrfCookie}=; Path=/; SameSite=Strict${secure}; Max-Age=0`,
    ];
  }

  function addCookies(res, values) {
    const previous = res.getHeader("Set-Cookie");
    res.setHeader("Set-Cookie", [
      ...(Array.isArray(previous) ? previous : previous ? [previous] : []),
      ...values,
    ]);
  }

  function validEmail(value) {
    return (
      typeof value === "string" &&
      value.length <= 254 &&
      /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(value)
    );
  }

  function clientAddress(req) {
    return req.socket?.remoteAddress ?? "unknown";
  }

  function throttleKeys(email, ip) {
    return [hashToken(`email:${email}`), hashToken(`ip:${ip}`)];
  }

  async function isThrottled(keys) {
    const result = await pool.query(
      "SELECT 1 FROM admin_auth_throttles WHERE key_hash = ANY($1::char(64)[]) AND locked_until > $2 LIMIT 1",
      [keys, new Date(now())],
    );
    return result.rowCount > 0;
  }

  async function recordFailures(keys) {
    const client = await pool.connect();
    try {
      await client.query("BEGIN");
      for (const key of keys) {
        await client.query(
          `
          INSERT INTO admin_auth_throttles(key_hash, failed_attempts, window_started_at, locked_until, updated_at)
          VALUES ($1, 1, $2, NULL, $2)
          ON CONFLICT (key_hash) DO UPDATE SET
            failed_attempts = CASE WHEN admin_auth_throttles.window_started_at < $2 - interval '15 minutes'
              THEN 1 ELSE admin_auth_throttles.failed_attempts + 1 END,
            window_started_at = CASE WHEN admin_auth_throttles.window_started_at < $2 - interval '15 minutes'
              THEN $2 ELSE admin_auth_throttles.window_started_at END,
            locked_until = CASE
              WHEN admin_auth_throttles.window_started_at < $2 - interval '15 minutes' THEN NULL
              WHEN admin_auth_throttles.failed_attempts + 1 >= $3 THEN $2 + interval '15 minutes'
              ELSE admin_auth_throttles.locked_until END,
            updated_at = $2`,
          [key, new Date(now()), MAX_ATTEMPTS],
        );
      }
      await client.query("COMMIT");
    } catch (error) {
      await client.query("ROLLBACK");
      throw error;
    } finally {
      client.release();
    }
  }

  async function clearThrottle(client, keys) {
    await client.query(
      "DELETE FROM admin_auth_throttles WHERE key_hash = ANY($1::char(64)[])",
      [keys],
    );
  }

  function adminView(row) {
    const role = row.role;
    let stored = [];
    try {
      stored = Array.isArray(row.permissions) ? row.permissions : [];
    } catch {
      stored = [];
    }
    return {
      id: row.id,
      email: row.email,
      displayName: row.display_name,
      role,
      permissions: permissionsFor(role, stored),
    };
  }

  async function authenticate(req) {
    const jar = cookieMap(req.headers.cookie);
    const sessionToken = jar.get(sessionCookie);
    if (!sessionToken || sessionToken.length > 200) return null;
    const result = await pool.query(
      `
      SELECT s.token_hash, s.csrf_hash, s.expires_at, a.id, a.email, a.display_name, a.role, a.permissions
      FROM admin_sessions s JOIN admin_users a ON a.id = s.admin_id
      WHERE s.token_hash = $1 AND s.revoked_at IS NULL AND s.expires_at > $2 AND a.is_active = true`,
      [hashToken(sessionToken), new Date(now())],
    );
    if (!result.rowCount) return null;
    return {
      ...adminView(result.rows[0]),
      sessionHash: result.rows[0].token_hash,
      csrfHash: result.rows[0].csrf_hash,
      expiresAt: result.rows[0].expires_at,
    };
  }

  function validCsrf(req, user) {
    if (!sameOrigin(req)) return false;
    const jar = cookieMap(req.headers.cookie);
    const cookieValue = jar.get(csrfCookie) ?? "";
    const headerValue = req.headers["x-csrf-token"] ?? "";
    if (typeof headerValue !== "string" || !safeEqual(cookieValue, headerValue))
      return false;
    return safeEqual(hashToken(cookieValue), user.csrfHash);
  }

  async function writeAudit(
    client,
    user,
    id,
    action,
    targetType,
    targetId,
    changes = {},
  ) {
    await client.query(
      `
      INSERT INTO admin_audit_events(admin_id, actor_email, action, target_type, target_id, changes, correlation_id)
      VALUES ($1, $2, $3, $4, $5, $6::jsonb, $7)`,
      [
        user?.id ?? null,
        user?.email ?? "system",
        action,
        targetType,
        String(targetId),
        JSON.stringify(changes),
        id,
      ],
    );
  }

  function pageArgs(url) {
    const limitRaw = Number(url.searchParams.get("limit") ?? 25);
    const limit = Number.isInteger(limitRaw)
      ? Math.max(1, Math.min(PAGE_SIZE_MAX, limitRaw))
      : 25;
    const offsetRaw = Number(url.searchParams.get("cursor") ?? 0);
    const offset =
      Number.isSafeInteger(offsetRaw) && offsetRaw >= 0 ? offsetRaw : 0;
    return { limit, offset };
  }

  async function listSkills(url, res, user, id) {
    if (!can(user, "skills.read"))
      return fail(
        res,
        403,
        "forbidden",
        "You do not have permission to view skills.",
        id,
      );
    const { limit, offset } = pageArgs(url);
    const search = (url.searchParams.get("search") ?? "").slice(0, 100);
    const category = url.searchParams.get("category");
    const active = url.searchParams.get("active");
    const values = [
      search,
      category,
      active === "true" || active === "false" ? active === "true" : null,
    ];
    const count = await pool.query(
      `
      SELECT count(*)::int AS total FROM skills
      WHERE ($1 = '' OR id ILIKE '%' || $1 || '%' OR names->>'en' ILIKE '%' || $1 || '%')
        AND ($2::text IS NULL OR category = $2)
        AND ($3::boolean IS NULL OR is_active = $3)`,
      values,
    );
    const result = await pool.query(
      `
      SELECT id, names, category, display_order AS "displayOrder", is_active AS "isActive",
        mobile_supported AS "mobileSupported", created_at AS "createdAt", updated_at AS "updatedAt"
      FROM skills
      WHERE ($1 = '' OR id ILIKE '%' || $1 || '%' OR names->>'en' ILIKE '%' || $1 || '%')
        AND ($2::text IS NULL OR category = $2)
        AND ($3::boolean IS NULL OR is_active = $3)
      ORDER BY display_order, id LIMIT $4 OFFSET $5`,
      [...values, limit, offset],
    );
    const total = count.rows[0].total;
    const nextCursor =
      offset + result.rowCount < total
        ? String(offset + result.rowCount)
        : null;
    return reply(res, 200, { items: result.rows, nextCursor, total }, id);
  }

  function validNames(names) {
    return (
      names &&
      typeof names === "object" &&
      !Array.isArray(names) &&
      LOCALES.every(
        (locale) =>
          typeof names[locale] === "string" &&
          names[locale].trim().length > 0 &&
          names[locale].trim().length <= 80,
      ) &&
      Object.keys(names).every((locale) => LOCALES.includes(locale))
    );
  }

  async function createSkill(body, res, user, id) {
    if (!can(user, "skills.write"))
      return fail(
        res,
        403,
        "forbidden",
        "You do not have permission to modify skills.",
        id,
      );
    const skillId = body.id;
    const allowed = ["id", "names", "category", "displayOrder"];
    if (
      Object.keys(body).some((key) => !allowed.includes(key)) ||
      typeof skillId !== "string" ||
      !/^[A-Za-z][A-Za-z0-9_]{1,39}$/.test(skillId) ||
      !validNames(body.names) ||
      typeof body.category !== "string" ||
      !/^[a-z][a-z0-9_]{1,39}$/.test(body.category) ||
      !Number.isInteger(body.displayOrder) ||
      body.displayOrder < 0 ||
      body.displayOrder > 9999
    ) {
      return fail(
        res,
        400,
        "validation",
        "Provide a valid skill ID, English/Hindi/Kannada/Tamil/Telugu names, category, and display order.",
        id,
      );
    }
    const mobileSupported = MOBILE_SKILLS.has(skillId);
    const client = await pool.connect();
    try {
      await client.query("BEGIN");
      const created = await client.query(
        `
        INSERT INTO skills(id, names, category, display_order, is_active, mobile_supported)
        VALUES ($1, $2::jsonb, $3, $4, true, $5)
        RETURNING id, names, category, display_order AS "displayOrder", is_active AS "isActive", mobile_supported AS "mobileSupported"`,
        [
          skillId,
          JSON.stringify(body.names),
          body.category,
          body.displayOrder,
          mobileSupported,
        ],
      );
      await writeAudit(client, user, id, "skill.created", "skill", skillId, {
        after: {
          names: body.names,
          category: body.category,
          displayOrder: body.displayOrder,
          isActive: true,
          mobileSupported,
        },
      });
      await client.query("COMMIT");
      return reply(res, 201, created.rows[0], id);
    } catch (error) {
      await client.query("ROLLBACK");
      if (error.code === "23505")
        return fail(
          res,
          409,
          "already_exists",
          "A skill with this ID already exists.",
          id,
        );
      if (error.code === "23514")
        return fail(
          res,
          400,
          "validation",
          "The skill values are invalid.",
          id,
        );
      throw error;
    } finally {
      client.release();
    }
  }

  async function updateSkill(skillId, body, res, user, id) {
    if (!can(user, "skills.write"))
      return fail(
        res,
        403,
        "forbidden",
        "You do not have permission to modify skills.",
        id,
      );
    if (!/^[A-Za-z][A-Za-z0-9_]{1,39}$/.test(skillId))
      return fail(res, 400, "validation", "The skill ID is invalid.", id);
    const allowed = ["names", "category", "displayOrder", "isActive"];
    if (
      Object.keys(body).length === 0 ||
      Object.keys(body).some((key) => !allowed.includes(key)) ||
      ("names" in body && !validNames(body.names)) ||
      ("category" in body &&
        (typeof body.category !== "string" ||
          !/^[a-z][a-z0-9_]{1,39}$/.test(body.category))) ||
      ("displayOrder" in body &&
        (!Number.isInteger(body.displayOrder) ||
          body.displayOrder < 0 ||
          body.displayOrder > 9999)) ||
      ("isActive" in body && typeof body.isActive !== "boolean")
    ) {
      return fail(res, 400, "validation", "The skill update is invalid.", id);
    }
    const client = await pool.connect();
    try {
      await client.query("BEGIN");
      const selected = await client.query(
        "SELECT id, names, category, display_order, is_active, mobile_supported FROM skills WHERE id = $1 FOR UPDATE",
        [skillId],
      );
      if (!selected.rowCount) {
        await client.query("ROLLBACK");
        return fail(res, 404, "not_found", "Skill not found.", id);
      }
      const before = selected.rows[0];
      const names = body.names ?? before.names;
      const category = body.category ?? before.category;
      const displayOrder = body.displayOrder ?? before.display_order;
      const isActive = body.isActive ?? before.is_active;
      const changed = await client.query(
        `
        UPDATE skills SET names = $2::jsonb, category = $3, display_order = $4, is_active = $5, updated_at = $6
        WHERE id = $1
        RETURNING id, names, category, display_order AS "displayOrder", is_active AS "isActive", mobile_supported AS "mobileSupported"`,
        [
          skillId,
          JSON.stringify(names),
          category,
          displayOrder,
          isActive,
          new Date(now()),
        ],
      );
      await writeAudit(client, user, id, "skill.updated", "skill", skillId, {
        before: {
          names: before.names,
          category: before.category,
          displayOrder: before.display_order,
          isActive: before.is_active,
        },
        after: { names, category, displayOrder, isActive },
      });
      await client.query("COMMIT");
      return reply(res, 200, changed.rows[0], id);
    } catch (error) {
      await client.query("ROLLBACK");
      throw error;
    } finally {
      client.release();
    }
  }

  async function publicSkills() {
    const result = await pool.query(`
      SELECT id, names, category, display_order AS "displayOrder"
      FROM skills WHERE is_active = true AND mobile_supported = true ORDER BY display_order, id`);
    return {
      skillIds: result.rows.map((row) => row.id),
      skills: result.rows,
    };
  }

  async function listAudit(url, res, user, id) {
    if (!can(user, "audit.read"))
      return fail(
        res,
        403,
        "forbidden",
        "You do not have permission to view audit logs.",
        id,
      );
    const { limit, offset } = pageArgs(url);
    const targetType = (url.searchParams.get("targetType") ?? "").slice(0, 80);
    const count = await pool.query(
      "SELECT count(*)::int AS total FROM admin_audit_events WHERE ($1 = '' OR target_type = $1)",
      [targetType],
    );
    const result = await pool.query(
      `
      SELECT id::text, admin_id AS "adminId", actor_email AS "adminEmail", action,
        target_type AS "targetType", target_id AS "targetId", changes,
        correlation_id AS "correlationId", occurred_at AS "occurredAt"
      FROM admin_audit_events WHERE ($1 = '' OR target_type = $1)
      ORDER BY admin_audit_events.id DESC LIMIT $2 OFFSET $3`,
      [targetType, limit, offset],
    );
    const total = count.rows[0].total;
    return reply(
      res,
      200,
      {
        items: result.rows,
        nextCursor:
          offset + result.rowCount < total
            ? String(offset + result.rowCount)
            : null,
        total,
      },
      id,
    );
  }

  async function dashboardSummary(url, res, user, id) {
    if (!can(user, "dashboard.read"))
      return fail(
        res,
        403,
        "forbidden",
        "You do not have permission to view the dashboard.",
        id,
      );
    const to = new Date(url.searchParams.get("to") ?? Date.now());
    const from = new Date(url.searchParams.get("from") ?? to.getTime() - 30 * 86400000);
    if (Number.isNaN(from.getTime()) || Number.isNaN(to.getTime()) || from > to)
      return fail(res, 400, "validation", "A valid date range is required.", id);
    const counts = await pool.query(
      `SELECT
         (SELECT count(*)::int FROM skills WHERE is_active) AS "skillsActive",
         (SELECT count(*)::int FROM skills WHERE NOT is_active) AS "skillsInactive",
         (SELECT count(*)::int FROM admin_users WHERE is_active) AS "admins",
         (SELECT count(*)::int FROM admin_audit_events WHERE occurred_at BETWEEN $1 AND $2) AS "auditEvents"`,
      [from, to],
    );
    const recent = await pool.query(
      `SELECT id::text, action, actor_email AS actor, target_type || ':' || COALESCE(target_id, '') AS target, occurred_at AS at
       FROM admin_audit_events WHERE occurred_at BETWEEN $1 AND $2 ORDER BY admin_audit_events.id DESC LIMIT 8`,
      [from, to],
    );
    const row = counts.rows[0];
    const mobile = await records.dashboardMobile(from, to, user);
    return reply(
      res,
      200,
      {
        metrics: [
          ...mobile.metrics,
          { key: "skills_active", label: "Active skills", value: row.skillsActive },
          { key: "skills_inactive", label: "Inactive skills", value: row.skillsInactive },
          { key: "admins_active", label: "Active administrators", value: row.admins },
          { key: "audit_events", label: "Audit events in period", value: row.auditEvents },
        ],
        workerGrowth: mobile.workerGrowth,
        subscriptionRevenue: mobile.subscriptionRevenue,
        recentActivities: recent.rows,
      },
      id,
    );
  }

  const records = createAdminRecords({ pool, now });
  const helpers = { reply, fail, readBody, writeAudit, pageArgs };

  async function handle(req, res, url) {
    const id = correlationId(req);
    if (url.pathname !== PREFIX && !url.pathname.startsWith(`${PREFIX}/`))
      return false;
    res.setHeader("X-Correlation-Id", id);
    if (
      url.pathname === `${PREFIX}/auth/login` ||
      url.pathname === `${PREFIX}/auth/mfa/verify` ||
      url.pathname === `${PREFIX}/auth/password-reset`
    ) {
      if (!sameOrigin(req))
        return fail(res, 403, "origin", "Request origin is not allowed.", id);
    }
    try {
      if (req.method === "POST" && url.pathname === `${PREFIX}/auth/login`) {
        const body = await readBody(req);
        const email =
          typeof body.email === "string" ? body.email.trim().toLowerCase() : "";
        const address = clientAddress(req);
        const keys = throttleKeys(email, address);
        if (!validEmail(email))
          return fail(
            res,
            400,
            "validation",
            "Enter a valid administrator email and password.",
            id,
          );
        if (await isThrottled(keys))
          return fail(
            res,
            429,
            "rate_limited",
            "Sign-in is temporarily locked. Try again later.",
            id,
          );
        const result = await pool.query(
          "SELECT id, email, password_hash, is_active, locked_until FROM admin_users WHERE email = $1",
          [email],
        );
        const row = result.rows[0];
        const passwordOk = row
          ? await verifyPassword(body.password, row.password_hash)
          : await verifyPassword(
              typeof body.password === "string" ? body.password : "",
              await hashPassword("not-a-valid-placeholder-password"),
            );
        if (
          !row ||
          !row.is_active ||
          (row.locked_until && new Date(row.locked_until).getTime() > now()) ||
          !passwordOk
        ) {
          await recordFailures(keys);
          return fail(
            res,
            401,
            "invalid_credentials",
            "Email or password is incorrect.",
            id,
          );
        }
        const challenge = token(32);
        await pool.query(
          `
          INSERT INTO admin_mfa_challenges(challenge_hash, admin_id, created_at, expires_at)
          VALUES ($1, $2, $3, $4)`,
          [
            hashToken(challenge),
            row.id,
            new Date(now()),
            new Date(now() + CHALLENGE_MS),
          ],
        );
        return reply(
          res,
          200,
          { mfaRequired: true, challengeId: challenge },
          id,
        );
      }

      if (
        req.method === "POST" &&
        url.pathname === `${PREFIX}/auth/mfa/verify`
      ) {
        const body = await readBody(req);
        if (
          typeof body.challengeId !== "string" ||
          body.challengeId.length > 200 ||
          typeof body.code !== "string"
        ) {
          return fail(
            res,
            400,
            "validation",
            "The verification request is invalid.",
            id,
          );
        }
        const selected = await pool.query(
          `
          SELECT c.challenge_hash, c.admin_id, c.failed_attempts, a.email, a.display_name, a.role, a.permissions, a.mfa_secret_encrypted
          FROM admin_mfa_challenges c JOIN admin_users a ON a.id = c.admin_id
          WHERE c.challenge_hash = $1 AND c.consumed_at IS NULL AND c.expires_at > $2 AND a.is_active = true`,
          [hashToken(body.challengeId), new Date(now())],
        );
        const row = selected.rows[0];
        if (!row || row.failed_attempts >= MAX_ATTEMPTS)
          return fail(
            res,
            401,
            "invalid_challenge",
            "The verification request has expired or is invalid.",
            id,
          );
        let valid = false;
        try {
          const secret = decryptMfaSecret(
            row.mfa_secret_encrypted,
            adminEncryptionKey,
          );
          valid = verifyTotp(secret, body.code, now());
        } catch {
          valid = false;
        }
        if (!valid) {
          await pool.query(
            `UPDATE admin_mfa_challenges SET failed_attempts = failed_attempts + 1,
            consumed_at = CASE WHEN failed_attempts + 1 >= $2 THEN $3 ELSE consumed_at END
            WHERE challenge_hash = $1`,
            [row.challenge_hash, MAX_ATTEMPTS, new Date(now())],
          );
          await recordFailures(throttleKeys(row.email, clientAddress(req)));
          return fail(
            res,
            401,
            "invalid_code",
            "The verification code is incorrect.",
            id,
          );
        }
        const sessionToken = token(32);
        const csrfToken = token(32);
        const expiresAt = new Date(now() + SESSION_MS);
        const client = await pool.connect();
        try {
          await client.query("BEGIN");
          const consumed = await client.query(
            "UPDATE admin_mfa_challenges SET consumed_at = $2 WHERE challenge_hash = $1 AND consumed_at IS NULL AND expires_at > $2 RETURNING challenge_hash",
            [row.challenge_hash, new Date(now())],
          );
          if (!consumed.rowCount) {
            await client.query("ROLLBACK");
            return fail(
              res,
              401,
              "invalid_challenge",
              "The verification request has expired or is invalid.",
              id,
            );
          }
          await client.query(
            "INSERT INTO admin_sessions(token_hash, csrf_hash, admin_id, created_at, expires_at) VALUES ($1,$2,$3,$4,$5)",
            [
              hashToken(sessionToken),
              hashToken(csrfToken),
              row.admin_id,
              new Date(now()),
              expiresAt,
            ],
          );
          await client.query(
            "UPDATE admin_users SET failed_login_count = 0, locked_until = NULL, last_login_at = $2 WHERE id = $1",
            [row.admin_id, new Date(now())],
          );
          await clearThrottle(
            client,
            throttleKeys(row.email, clientAddress(req)),
          );
          await writeAudit(
            client,
            { id: row.admin_id, email: row.email },
            id,
            "admin.login",
            "admin",
            row.admin_id,
          );
          await client.query("COMMIT");
        } catch (error) {
          await client.query("ROLLBACK");
          throw error;
        } finally {
          client.release();
        }
        addCookies(res, cookies({ session: sessionToken, csrf: csrfToken }));
        return reply(
          res,
          200,
          { admin: adminView(row), expiresAt: expiresAt.toISOString() },
          id,
        );
      }

      if (
        req.method === "POST" &&
        url.pathname === `${PREFIX}/auth/password-reset`
      ) {
        await readBody(req);
        return fail(
          res,
          503,
          "temporarily_unavailable",
          "Password recovery has not been configured for this environment.",
          id,
        );
      }

      const user = await authenticate(req);
      if (req.method === "GET" && url.pathname === `${PREFIX}/auth/session`) {
        if (!user)
          return fail(
            res,
            401,
            "unauthenticated",
            "Administrator session is required.",
            id,
          );
        return reply(
          res,
          200,
          { admin: user, expiresAt: user.expiresAt.toISOString() },
          id,
        );
      }
      if (!user)
        return fail(
          res,
          401,
          "unauthenticated",
          "Administrator session is required.",
          id,
        );
      if (req.method !== "GET" && !validCsrf(req, user))
        return fail(
          res,
          403,
          "csrf",
          "Request verification failed. Refresh the page and try again.",
          id,
        );

      if (req.method === "POST" && url.pathname === `${PREFIX}/auth/logout`) {
        const client = await pool.connect();
        try {
          await client.query("BEGIN");
          await client.query(
            "UPDATE admin_sessions SET revoked_at = $2 WHERE token_hash = $1 AND revoked_at IS NULL",
            [user.sessionHash, new Date(now())],
          );
          await writeAudit(client, user, id, "admin.logout", "admin", user.id);
          await client.query("COMMIT");
        } catch (error) {
          await client.query("ROLLBACK");
          throw error;
        } finally {
          client.release();
        }
        addCookies(res, clearCookies());
        return reply(res, 200, {}, id);
      }
      if (req.method === "GET" && url.pathname === `${PREFIX}/skills`)
        return listSkills(url, res, user, id);
      if (req.method === "POST" && url.pathname === `${PREFIX}/skills`)
        return createSkill(await readBody(req), res, user, id);
      const skillMatch = url.pathname.match(
        /^\/api\/admin\/v1\/skills\/([A-Za-z][A-Za-z0-9_]{1,39})$/,
      );
      if (req.method === "PATCH" && skillMatch)
        return updateSkill(skillMatch[1], await readBody(req), res, user, id);
      if (req.method === "GET" && url.pathname === `${PREFIX}/audit-logs`)
        return listAudit(url, res, user, id);
      if (req.method === "GET" && url.pathname === `${PREFIX}/dashboard/summary`)
        return dashboardSummary(url, res, user, id);
      const handled = records.route(req, url, res, user, id, helpers, PREFIX);
      if (handled) return handled;
      return fail(
        res,
        404,
        "not_found",
        "Administrator API route not found.",
        id,
      );
    } catch (error) {
      if (error.status)
        return fail(
          res,
          error.status,
          "request_invalid",
          "The request could not be accepted.",
          id,
        );
      return fail(
        res,
        500,
        "internal_error",
        "The request could not be completed.",
        id,
      );
    }
  }

  return { handle, publicSkills };
}

module.exports = { createAdminApi, MOBILE_SKILLS, PREFIX };
