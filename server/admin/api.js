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
const { withTransaction, nextId, isDuplicateKey } = require("../mongo/db");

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
  "carcleaner",
  "all",
]);
const LOCALES = ["en", "hi", "kn", "ta", "te"];
const MAX_SKILL_IMAGE_BYTES = 512 * 1024;

// The type comes from the file's first bytes, never from the client's header.
function imageMime(b) {
  if (b.length > 3 && b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff) return "image/jpeg";
  if (b.length > 8 && b[0] === 0x89 && b[1] === 0x50 && b[2] === 0x4e && b[3] === 0x47)
    return "image/png";
  if (
    b.length > 12 &&
    b.toString("latin1", 0, 4) === "RIFF" &&
    b.toString("latin1", 8, 12) === "WEBP"
  )
    return "image/webp";
  return null;
}

const escapeRegex = (value) => value.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");

function createAdminApi({ client, db, media, billing = null, now = Date.now, env = process.env }) {
  if (!client || !db) throw new TypeError("A MongoDB connection is required.");
  if (!media) throw new TypeError("A media store is required.");
  const c = (name) => db.collection(name);
  const secureCookies = env.NODE_ENV === "production";
  const origins = (env.ADMIN_ORIGIN ?? "")
    .split(",")
    .map((value) => value.trim())
    .filter(Boolean);
  const adminEncryptionKey = encryptionKey(env);
  const sessionCookie = secureCookies
    ? "__Host-zludo_admin"
    : "zludo_admin";
  const csrfCookie = secureCookies ? "__Host-zludo_csrf" : "zludo_csrf";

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
    return (
      (await c("admin_auth_throttles").countDocuments(
        { _id: { $in: keys }, locked_until: { $gt: new Date(now()) } },
        { limit: 1 },
      )) > 0
    );
  }

  async function recordFailures(keys) {
    const t = new Date(now());
    const windowStart = new Date(t.getTime() - AUTH_WINDOW_MS);
    for (let attempt = 0; ; attempt += 1) {
      try {
        await withTransaction(client, async (session) => {
          for (const key of keys) {
            const row = await c("admin_auth_throttles").findOne({ _id: key }, { session });
            let next;
            if (!row || row.window_started_at < windowStart) {
              next = { failed_attempts: 1, window_started_at: t, locked_until: null };
            } else {
              const failed = row.failed_attempts + 1;
              next = {
                failed_attempts: failed,
                window_started_at: row.window_started_at,
                locked_until:
                  failed >= MAX_ATTEMPTS ? new Date(t.getTime() + AUTH_WINDOW_MS) : (row.locked_until ?? null),
              };
            }
            await c("admin_auth_throttles").replaceOne(
              { _id: key },
              { ...next, updated_at: t },
              { upsert: true, session },
            );
          }
        });
        return;
      } catch (error) {
        // Two first failures for one key can race on the insert; try once more.
        if (!isDuplicateKey(error) || attempt >= 2) throw error;
      }
    }
  }

  async function clearThrottle(session, keys) {
    await c("admin_auth_throttles").deleteMany({ _id: { $in: keys } }, { session });
  }

  function adminView(row) {
    const role = row.role;
    const stored = Array.isArray(row.permissions) ? row.permissions : [];
    return {
      id: row.id ?? row._id,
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
    const s = await c("admin_sessions").findOne({
      _id: hashToken(sessionToken),
      revoked_at: null,
      expires_at: { $gt: new Date(now()) },
    });
    if (!s) return null;
    const a = await c("admin_users").findOne({ _id: s.admin_id, is_active: true });
    if (!a) return null;
    return {
      ...adminView(a),
      sessionHash: s._id,
      csrfHash: s.csrf_hash,
      expiresAt: s.expires_at,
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

  async function writeAudit(session, user, id, action, targetType, targetId, changes = {}) {
    await c("admin_audit_events").insertOne(
      {
        _id: await nextId(db, "admin_audit_events"),
        admin_id: user?.id ?? null,
        actor_email: user?.email ?? "system",
        action,
        target_type: targetType,
        target_id: String(targetId),
        changes,
        correlation_id: id,
        occurred_at: new Date(now()),
      },
      { session },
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
    const filter = {};
    if (search) {
      const rx = new RegExp(escapeRegex(search), "i");
      filter.$or = [{ _id: rx }, { "names.en": rx }];
    }
    if (category) filter.category = category;
    if (active === "true" || active === "false") filter.is_active = active === "true";
    const total = await c("skills").countDocuments(filter);
    const rows = await c("skills")
      .find(filter)
      .sort({ display_order: 1, _id: 1 })
      .skip(offset)
      .limit(limit)
      .toArray();
    const result = {
      rowCount: rows.length,
      rows: rows.map((r) => ({
        id: r._id,
        names: r.names,
        category: r.category,
        displayOrder: r.display_order,
        isActive: r.is_active,
        mobileSupported: r.mobile_supported,
        createdAt: r.created_at,
        updatedAt: r.updated_at,
        hasImage: Boolean(r.image_asset_id),
        imageVersion: r.image_updated_at ? String(r.image_updated_at.getTime()) : null,
      })),
    };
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
    try {
      const created = await withTransaction(client, async (session) => {
        const t = new Date(now());
        await c("skills").insertOne(
          {
            _id: skillId,
            names: body.names,
            category: body.category,
            display_order: body.displayOrder,
            is_active: true,
            mobile_supported: mobileSupported,
            image_asset_id: null,
            image_updated_at: null,
            created_at: t,
            updated_at: t,
          },
          { session },
        );
        await writeAudit(session, user, id, "skill.created", "skill", skillId, {
          after: {
            names: body.names,
            category: body.category,
            displayOrder: body.displayOrder,
            isActive: true,
            mobileSupported,
          },
        });
        return {
          id: skillId,
          names: body.names,
          category: body.category,
          displayOrder: body.displayOrder,
          isActive: true,
          mobileSupported,
        };
      });
      return reply(res, 201, created, id);
    } catch (error) {
      if (isDuplicateKey(error))
        return fail(res, 409, "already_exists", "A skill with this ID already exists.", id);
      if (error.code === 121)
        return fail(res, 400, "validation", "The skill values are invalid.", id);
      throw error;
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
    const result = await withTransaction(client, async (session) => {
      const before = await c("skills").findOne({ _id: skillId }, { session });
      if (!before) return null;
      const names = body.names ?? before.names;
      const category = body.category ?? before.category;
      const displayOrder = body.displayOrder ?? before.display_order;
      const isActive = body.isActive ?? before.is_active;
      await c("skills").updateOne(
        { _id: skillId },
        {
          $set: {
            names,
            category,
            display_order: displayOrder,
            is_active: isActive,
            updated_at: new Date(now()),
          },
        },
        { session },
      );
      await writeAudit(session, user, id, "skill.updated", "skill", skillId, {
        before: {
          names: before.names,
          category: before.category,
          displayOrder: before.display_order,
          isActive: before.is_active,
        },
        after: { names, category, displayOrder, isActive },
      });
      return {
        id: skillId,
        names,
        category,
        displayOrder,
        isActive,
        mobileSupported: before.mobile_supported,
      };
    });
    if (!result) return fail(res, 404, "not_found", "Skill not found.", id);
    return reply(res, 200, result, id);
  }

  async function readRaw(req, limit) {
    const chunks = [];
    let length = 0;
    for await (const chunk of req) {
      length += chunk.length;
      if (length > limit) {
        const error = new Error("too large");
        error.status = 413;
        throw error;
      }
      chunks.push(chunk);
    }
    return Buffer.concat(chunks);
  }

  async function putSkillImage(skillId, req, res, user, id) {
    if (!can(user, "skills.write"))
      return fail(res, 403, "forbidden", "You do not have permission to modify skills.", id);
    const bytes = await readRaw(req, MAX_SKILL_IMAGE_BYTES);
    const mime = imageMime(bytes);
    if (!mime)
      return fail(res, 400, "validation", "Upload a JPEG, PNG or WebP image up to 512 KB.", id);
    if (!(await c("skills").findOne({ _id: skillId }, { projection: { _id: 1 } })))
      return fail(res, 404, "not_found", "Skill not found.", id);
    await media.replace("skill_image", skillId, { mime, bytes }, async (session, assetId) => {
      const t = new Date(now());
      await c("skills").updateOne(
        { _id: skillId },
        { $set: { image_asset_id: assetId, image_updated_at: t } },
        { session },
      );
      await writeAudit(session, user, id, "skill.image_updated", "skill", skillId, {
        after: { mime, bytes: bytes.length },
      });
    });
    return reply(res, 200, { skillId, hasImage: true, mime, size: bytes.length }, id);
  }

  async function deleteSkillImage(skillId, res, user, id) {
    if (!can(user, "skills.write"))
      return fail(res, 403, "forbidden", "You do not have permission to modify skills.", id);
    let removed = null;
    await withTransaction(client, async (session) => {
      removed = await media.removeFor("skill_image", skillId, { session });
      if (removed) {
        await c("skills").updateOne(
          { _id: skillId },
          { $set: { image_asset_id: null, image_updated_at: null } },
          { session },
        );
        await writeAudit(session, user, id, "skill.image_removed", "skill", skillId);
      }
    });
    await media.discard(removed);
    return reply(res, 200, { skillId, hasImage: false }, id);
  }

  async function getSkillImage(skillId, res, user, id) {
    if (!can(user, "skills.read"))
      return fail(res, 403, "forbidden", "You do not have permission to view skills.", id);
    const skill = await c("skills").findOne({ _id: skillId }, { projection: { image_asset_id: 1 } });
    const image = skill?.image_asset_id ? await media.read("skill_image", skill.image_asset_id) : null;
    if (!image) return fail(res, 404, "not_found", "This skill has no image.", id);
    const { mime, bytes } = image;
    res.writeHead(200, {
      "Content-Type": mime,
      "Content-Length": bytes.length,
      "Cache-Control": "private, max-age=300",
      "X-Content-Type-Options": "nosniff",
      "Content-Security-Policy": "default-src 'none'",
      "X-Correlation-Id": id,
    });
    return res.end(bytes);
  }

  async function publicSkills() {
    const rows = await c("skills")
      .find({ is_active: true, mobile_supported: true })
      .sort({ display_order: 1, _id: 1 })
      .toArray();
    const skills = rows.map((r) => ({
      id: r._id,
      names: r.names,
      category: r.category,
      displayOrder: r.display_order,
      imageUrl: r.image_asset_id
        ? `/skill-images/${r._id}/${r.image_updated_at ? r.image_updated_at.getTime() : 0}`
        : null,
    }));
    return { skillIds: skills.map((r) => r.id), skills };
  }

  async function publicSkillImage(skillId) {
    if (!/^[A-Za-z][A-Za-z0-9_]{1,39}$/.test(skillId)) return null;
    const skill = await c("skills").findOne(
      { _id: skillId, is_active: true, mobile_supported: true },
      { projection: { image_asset_id: 1 } },
    );
    return skill?.image_asset_id ? media.read("skill_image", skill.image_asset_id) : null;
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
    const search = (url.searchParams.get("search") ?? "").trim().slice(0, 100);
    const filter = targetType ? { target_type: targetType } : {};
    if (search) {
      const rx = new RegExp(search.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"), "i");
      filter.$or = [{ action: rx }, { actor_email: rx }, { target_id: rx }];
    }
    const total = await c("admin_audit_events").countDocuments(filter);
    const rows = await c("admin_audit_events")
      .find(filter)
      .sort({ _id: -1 })
      .skip(offset)
      .limit(limit)
      .toArray();
    const result = {
      rowCount: rows.length,
      rows: rows.map((r) => ({
        id: String(r._id),
        adminId: r.admin_id,
        adminEmail: r.actor_email,
        action: r.action,
        targetType: r.target_type,
        targetId: r.target_id,
        changes: r.changes,
        correlationId: r.correlation_id,
        occurredAt: r.occurred_at,
      })),
    };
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
    const inRange = { occurred_at: { $gte: from, $lte: to } };
    const row = {
      skillsActive: await c("skills").countDocuments({ is_active: true }),
      skillsInactive: await c("skills").countDocuments({ is_active: false }),
      admins: await c("admin_users").countDocuments({ is_active: true }),
      auditEvents: await c("admin_audit_events").countDocuments(inRange),
    };
    const recent = {
      rows: (
        await c("admin_audit_events").find(inRange).sort({ _id: -1 }).limit(8).toArray()
      ).map((r) => ({
        id: String(r._id),
        action: r.action,
        actor: r.actor_email,
        target: `${r.target_type}:${r.target_id ?? ""}`,
        at: r.occurred_at,
      })),
    };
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

  const records = createAdminRecords({ client, db, now, billing });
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
        const row = await c("admin_users").findOne({ email });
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
        await c("admin_mfa_challenges").insertOne({
          _id: hashToken(challenge),
          admin_id: row._id,
          failed_attempts: 0,
          created_at: new Date(now()),
          expires_at: new Date(now() + CHALLENGE_MS),
          consumed_at: null,
        });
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
        const challengeRow = await c("admin_mfa_challenges").findOne({
          _id: hashToken(body.challengeId),
          consumed_at: null,
          expires_at: { $gt: new Date(now()) },
        });
        const admin = challengeRow
          ? await c("admin_users").findOne({ _id: challengeRow.admin_id, is_active: true })
          : null;
        const row = challengeRow && admin ? { ...admin, id: admin._id, challenge_hash: challengeRow._id, admin_id: admin._id, failed_attempts: challengeRow.failed_attempts } : null;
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
          const stored = row.mfa_secret_encrypted;
          const secret = decryptMfaSecret(
            Buffer.isBuffer(stored) ? stored : Buffer.from(stored.buffer, 0, stored.length()),
            adminEncryptionKey,
          );
          valid = verifyTotp(secret, body.code, now());
        } catch {
          valid = false;
        }
        if (!valid) {
          await c("admin_mfa_challenges").updateOne({ _id: row.challenge_hash }, [
            {
              $set: {
                failed_attempts: { $add: ["$failed_attempts", 1] },
                consumed_at: {
                  $cond: [
                    { $gte: [{ $add: ["$failed_attempts", 1] }, MAX_ATTEMPTS] },
                    new Date(now()),
                    "$consumed_at",
                  ],
                },
              },
            },
          ]);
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
        const completed = await withTransaction(client, async (session) => {
          const consumed = await c("admin_mfa_challenges").updateOne(
            { _id: row.challenge_hash, consumed_at: null, expires_at: { $gt: new Date(now()) } },
            { $set: { consumed_at: new Date(now()) } },
            { session },
          );
          if (!consumed.modifiedCount) return false;
          await c("admin_sessions").insertOne(
            {
              _id: hashToken(sessionToken),
              csrf_hash: hashToken(csrfToken),
              admin_id: row.admin_id,
              created_at: new Date(now()),
              expires_at: expiresAt,
              revoked_at: null,
            },
            { session },
          );
          await c("admin_users").updateOne(
            { _id: row.admin_id },
            { $set: { failed_login_count: 0, locked_until: null, last_login_at: new Date(now()) } },
            { session },
          );
          await clearThrottle(session, throttleKeys(row.email, clientAddress(req)));
          await writeAudit(
            session,
            { id: row.admin_id, email: row.email },
            id,
            "admin.login",
            "admin",
            row.admin_id,
          );
          return true;
        });
        if (!completed)
          return fail(
            res,
            401,
            "invalid_challenge",
            "The verification request has expired or is invalid.",
            id,
          );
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
        await withTransaction(client, async (session) => {
          await c("admin_sessions").updateOne(
            { _id: user.sessionHash, revoked_at: null },
            { $set: { revoked_at: new Date(now()) } },
            { session },
          );
          await writeAudit(session, user, id, "admin.logout", "admin", user.id);
        });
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
      const imageMatch = url.pathname.match(
        /^\/api\/admin\/v1\/skills\/([A-Za-z][A-Za-z0-9_]{1,39})\/image$/,
      );
      if (imageMatch) {
        if (req.method === "GET") return getSkillImage(imageMatch[1], res, user, id);
        if (req.method === "PUT") return await putSkillImage(imageMatch[1], req, res, user, id);
        if (req.method === "DELETE") return deleteSkillImage(imageMatch[1], res, user, id);
      }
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

  return { handle, publicSkills, publicSkillImage };
}

module.exports = { createAdminApi, MOBILE_SKILLS, PREFIX };
