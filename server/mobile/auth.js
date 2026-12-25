"use strict";
// Mobile sign-in: phone number + one-time code, then rotating session tokens.
// Codes and tokens are stored only as hashes. Responses never reveal whether a
// phone number already has an account until the code has been proven.
const crypto = require("node:crypto");
const { withTransaction, nextId } = require("../mongo/db");

const OTP_TTL_MS = 5 * 60 * 1000;
const RESEND_GAP_MS = 30 * 1000;
const HOURLY_CHALLENGES = 5;
const MAX_ATTEMPTS = 5;
const ACCESS_TTL_MS = 60 * 60 * 1000;
const REFRESH_TTL_MS = 30 * 24 * 60 * 60 * 1000;
const LANGUAGES = ["en", "hi", "kn", "ta", "te"];
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

const sha256 = (v) => crypto.createHash("sha256").update(v).digest("hex");
const newToken = () => crypto.randomBytes(32).toString("base64url");

function normalizePhone(value) {
  if (typeof value !== "string") return null;
  const digits = value.replace(/[\s-]/g, "");
  const m = digits.match(/^(?:\+91|91)?([6-9]\d{9})$/);
  return m ? `+91${m[1]}` : null;
}

function createMobileAuth({ client, db, otpProvider, secret, now = Date.now, log = () => {} }) {
  const at = (ms) => new Date(ms);
  const c = (name) => db.collection(name);
  const codeHash = (id, phone, code) =>
    crypto.createHmac("sha256", secret).update(`${id}:${phone}:${code}`).digest("hex");

  function userView(row) {
    const out = {
      id: row.id,
      role: row.role,
      phone: row.phone,
      name: row.display_name,
      language: row.language,
    };
    if (row.worker_id != null) out.workerId = Number(row.worker_id);
    if (row.photo_id) out.photoUrl = `/photos/${row.photo_id}`;
    return out;
  }

  // Adds the worker id and photo reference to a mobile_users document and
  // returns the flat shape userView() expects.
  async function hydrate(user, session) {
    if (!user) return null;
    const worker =
      user.role === "worker"
        ? await c("workers").findOne({ user_id: user._id }, { session, projection: { _id: 1 } })
        : null;
    const photo = await c("media_assets").findOne(
      { owner_type: "user_photo", owner_id: user._id },
      { session, projection: { _id: 1 } },
    );
    return {
      ...user,
      id: user._id,
      phone: user.phone ?? null,
      worker_id: worker?._id ?? null,
      photo_id: photo?._id ?? null,
    };
  }

  async function issueSession(session, userId) {
    const access = newToken();
    const refresh = newToken();
    const t = now();
    await c("mobile_sessions").insertOne(
      {
        _id: crypto.randomUUID(),
        user_id: userId,
        access_hash: sha256(access),
        refresh_hash: sha256(refresh),
        previous_refresh_hash: null,
        created_at: at(t),
        access_expires_at: at(t + ACCESS_TTL_MS),
        refresh_expires_at: at(t + REFRESH_TTL_MS),
        revoked_at: null,
      },
      { session },
    );
    return {
      accessToken: access,
      refreshToken: refresh,
      expiresInSeconds: ACCESS_TTL_MS / 1000,
    };
  }

  const inTransaction = (work) => withTransaction(client, work);

  async function authenticate(token) {
    if (!token || token.includes(":") || token.length < 32 || token.length > 200)
      return null;
    const s = await c("mobile_sessions").findOne({
      access_hash: sha256(token),
      revoked_at: null,
      access_expires_at: { $gt: at(now()) },
    });
    if (!s) return null;
    const u = await c("mobile_users").findOne({ _id: s.user_id, status: "active" });
    if (!u) return null;
    const w =
      u.role === "worker"
        ? await c("workers").findOne({ user_id: u._id }, { projection: { _id: 1 } })
        : null;
    return {
      role: u.role,
      id: u.role === "worker" ? Number(w?._id) : u._id,
      userId: u._id,
      sessionId: s._id,
    };
  }

  async function createChallenge(
    phone,
    role,
    { purpose = "login", userId = null, targetPhone = null } = {},
  ) {
    const t = now();
    const challenges = c("mobile_otp_challenges");
    // Codes and the numbers they were sent to are not kept beyond a day.
    await challenges.deleteMany({ created_at: { $lt: at(t - 24 * 60 * 60 * 1000) } });
    const since = { phone, created_at: { $gt: at(t - 60 * 60 * 1000) } };
    const n = await challenges.countDocuments(since);
    const lastDoc = await challenges.find(since).sort({ created_at: -1 }).limit(1).next();
    const last = lastDoc ? lastDoc.created_at.getTime() : null;
    if (n >= HOURLY_CHALLENGES || (last != null && t - last < RESEND_GAP_MS)) {
      return { status: 429, body: { error: "rate_limited" } };
    }

    const id = crypto.randomUUID();
    const code = String(crypto.randomInt(100000, 1000000));
    await challenges.insertOne({
      _id: id,
      phone,
      role,
      code_hash: codeHash(id, phone, code),
      failed_attempts: 0,
      created_at: at(t),
      expires_at: at(t + OTP_TTL_MS),
      consumed_at: null,
      purpose,
      user_id: userId,
      target_phone: targetPhone,
      reauth_hash: null,
      reauth_expires_at: null,
      reauth_used_at: null,
    });
    try {
      await otpProvider.send(phone, code);
    } catch (error) {
      await challenges.deleteOne({ _id: id });
      log(JSON.stringify({ event: "otp_send_failed", provider: otpProvider.name }));
      return { status: 502, body: { error: "sms_unavailable" } };
    }
    log(JSON.stringify({ event: "otp_sent", provider: otpProvider.name, purpose }));
    return {
      status: 200,
      body: {
        challengeId: id,
        maskedDestination: `+91 ******${phone.slice(-4)}`,
        expiresInSeconds: OTP_TTL_MS / 1000,
        resendAfterSeconds: RESEND_GAP_MS / 1000,
      },
    };
  }

  // Checks a code inside a transaction. Wrong guesses are counted and kept, so
  // callers must return (not throw) on null. Returns the consumed document or null.
  async function consumeChallenge(session, { id, code, purpose, userId = null }) {
    if (typeof id !== "string" || !UUID.test(id)) return null;
    if (typeof code !== "string" || !/^\d{6}$/.test(code)) return null;
    const t = now();
    const challenges = c("mobile_otp_challenges");
    const ch = await challenges.findOne({ _id: id }, { session });
    if (
      !ch ||
      ch.purpose !== purpose ||
      (userId !== null && ch.user_id !== userId) ||
      ch.consumed_at ||
      ch.expires_at.getTime() <= t ||
      ch.failed_attempts >= MAX_ATTEMPTS
    ) {
      return null;
    }
    const given = Buffer.from(codeHash(ch._id, ch.phone, code), "hex");
    const wanted = Buffer.from(ch.code_hash.trim(), "hex");
    if (!crypto.timingSafeEqual(given, wanted)) {
      await challenges.updateOne({ _id: ch._id }, { $inc: { failed_attempts: 1 } }, { session });
      return null;
    }
    await challenges.updateOne({ _id: ch._id }, { $set: { consumed_at: at(t) } }, { session });
    return { ...ch, id: ch._id };
  }

  async function requestCode(body) {
    const phone = normalizePhone(body.phone);
    if (!phone) return { status: 400, body: { error: "invalid_phone" } };
    if (body.role !== "worker" && body.role !== "business")
      return { status: 400, body: { error: "invalid_role" } };
    return createChallenge(phone, body.role);
  }

  async function verifyCode(body) {
    const name = typeof body.name === "string" ? body.name.trim() : "";
    if (name.length > 120) return { status: 400, body: { error: "invalid_name" } };
    const language = body.language ?? "en";
    if (!LANGUAGES.includes(language))
      return { status: 400, body: { error: "invalid_language" } };

    return inTransaction(async (session) => {
      const t = now();
      const ch = await consumeChallenge(session, {
        id: body.challengeId,
        code: body.code,
        purpose: "login",
      });
      if (!ch) return { status: 400, body: { error: "invalid_code" } };

      const existing = await c("mobile_users").findOne({ phone: ch.phone }, { session });
      let user;
      if (existing) {
        if (existing.status !== "active")
          return { status: 403, body: { error: "account_unavailable" } };
        if (existing.role !== ch.role)
          return { status: 409, body: { error: "role_conflict", role: existing.role } };
        await c("mobile_users").updateOne(
          { _id: existing._id },
          { $set: { last_login_at: at(t) } },
          { session },
        );
        user = await hydrate(existing, session);
      } else {
        const id = crypto.randomUUID();
        await c("mobile_users").insertOne(
          {
            _id: id,
            phone: ch.phone,
            role: ch.role,
            display_name: name,
            language,
            status: "active",
            created_at: at(t),
            updated_at: at(t),
            last_login_at: at(t),
            deleted_at: null,
          },
          { session },
        );
        let workerId = null;
        if (ch.role === "worker") {
          workerId = await nextId(db, "workers");
          await c("workers").insertOne(
            {
              _id: workerId,
              user_id: id,
              available: false,
              allow_contact: false,
              listed: true,
              skills: [],
              updated_at: at(t),
            },
            { session },
          );
        } else {
          await c("businesses").insertOne(
            { _id: id, business_name: name, address: "", updated_at: at(t) },
            { session },
          );
        }
        user = {
          id,
          phone: ch.phone,
          role: ch.role,
          display_name: name,
          language,
          worker_id: workerId,
        };
      }
      const tokens = await issueSession(session, user.id);
      return { status: 200, body: { ...tokens, user: userView(user) } };
    });
  }

  async function refresh(body) {
    if (typeof body.refreshToken !== "string" || body.refreshToken.length > 200)
      return { status: 401, body: { error: "unauthorized" } };
    const hash = sha256(body.refreshToken);
    return inTransaction(async (session) => {
      const t = now();
      const sessions = c("mobile_sessions");
      const s = await sessions.findOne({ refresh_hash: hash }, { session });
      if (!s) {
        // An already-rotated token coming back means it leaked: end that session.
        await sessions.updateMany(
          { previous_refresh_hash: hash, revoked_at: null },
          { $set: { revoked_at: at(t) } },
          { session },
        );
        return { status: 401, body: { error: "unauthorized" } };
      }
      const owner = await c("mobile_users").findOne({ _id: s.user_id }, { session });
      if (s.revoked_at || s.refresh_expires_at.getTime() <= t || owner?.status !== "active") {
        return { status: 401, body: { error: "unauthorized" } };
      }
      const access = newToken();
      const next = newToken();
      await sessions.updateOne(
        { _id: s._id },
        {
          $set: {
            access_hash: sha256(access),
            refresh_hash: sha256(next),
            previous_refresh_hash: hash,
            access_expires_at: at(t + ACCESS_TTL_MS),
            refresh_expires_at: at(t + REFRESH_TTL_MS),
          },
        },
        { session },
      );
      return {
        status: 200,
        body: {
          accessToken: access,
          refreshToken: next,
          expiresInSeconds: ACCESS_TTL_MS / 1000,
          user: userView(await hydrate(owner, session)),
        },
      };
    });
  }

  async function logout(user) {
    await c("mobile_sessions").updateOne(
      { _id: user.sessionId },
      { $set: { revoked_at: at(now()) } },
    );
  }

  return {
    authenticate,
    requestCode,
    verifyCode,
    refresh,
    logout,
    userView,
    // For the account module (phone change, deletion).
    internals: {
      createChallenge,
      consumeChallenge,
      inTransaction,
      hydrate,
      at,
      now,
      newToken,
      sha256,
    },
  };
}

module.exports = { createMobileAuth, normalizePhone };
