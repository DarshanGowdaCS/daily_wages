"use strict";
// Mobile sign-in: phone number + one-time code, then rotating session tokens.
// Codes and tokens are stored only as hashes. Responses never reveal whether a
// phone number already has an account until the code has been proven.
const crypto = require("node:crypto");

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

function createMobileAuth({ pool, otpProvider, secret, now = Date.now, log = () => {} }) {
  const at = (ms) => new Date(ms);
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

  async function issueSession(client, userId) {
    const access = newToken();
    const refresh = newToken();
    const t = now();
    await client.query(
      `INSERT INTO mobile_sessions(id, user_id, access_hash, refresh_hash, created_at,
                                   access_expires_at, refresh_expires_at)
       VALUES ($1, $2, $3, $4, $5, $6, $7)`,
      [
        crypto.randomUUID(),
        userId,
        sha256(access),
        sha256(refresh),
        at(t),
        at(t + ACCESS_TTL_MS),
        at(t + REFRESH_TTL_MS),
      ],
    );
    return {
      accessToken: access,
      refreshToken: refresh,
      expiresInSeconds: ACCESS_TTL_MS / 1000,
    };
  }

  async function inTransaction(work) {
    const client = await pool.connect();
    try {
      await client.query("BEGIN");
      const out = await work(client);
      await client.query("COMMIT");
      return out;
    } catch (error) {
      await client.query("ROLLBACK").catch(() => {});
      throw error;
    } finally {
      client.release();
    }
  }

  async function authenticate(token) {
    if (!token || token.includes(":") || token.length < 32 || token.length > 200)
      return null;
    const { rows } = await pool.query(
      `SELECT s.id AS session_id, u.id AS user_id, u.role, w.id AS worker_id
       FROM mobile_sessions s
       JOIN mobile_users u ON u.id = s.user_id
       LEFT JOIN workers w ON w.user_id = u.id
       WHERE s.access_hash = $1 AND s.revoked_at IS NULL
         AND s.access_expires_at > $2 AND u.status = 'active'`,
      [sha256(token), at(now())],
    );
    const r = rows[0];
    if (!r) return null;
    return {
      role: r.role,
      id: r.role === "worker" ? Number(r.worker_id) : r.user_id,
      userId: r.user_id,
      sessionId: r.session_id,
    };
  }

  async function createChallenge(
    phone,
    role,
    { purpose = "login", userId = null, targetPhone = null } = {},
  ) {
    const t = now();
    // Codes and the numbers they were sent to are not kept beyond a day.
    await pool.query("DELETE FROM mobile_otp_challenges WHERE created_at < $1", [
      at(t - 24 * 60 * 60 * 1000),
    ]);
    const recent = await pool.query(
      `SELECT count(*)::int AS n,
              max((extract(epoch FROM created_at) * 1000)::bigint) AS last
       FROM mobile_otp_challenges WHERE phone = $1 AND created_at > $2`,
      [phone, at(t - 60 * 60 * 1000)],
    );
    const { n, last } = recent.rows[0];
    if (n >= HOURLY_CHALLENGES || (last != null && t - Number(last) < RESEND_GAP_MS)) {
      return { status: 429, body: { error: "rate_limited" } };
    }

    const id = crypto.randomUUID();
    const code = String(crypto.randomInt(100000, 1000000));
    await pool.query(
      `INSERT INTO mobile_otp_challenges(id, phone, role, code_hash, created_at, expires_at,
                                         purpose, user_id, target_phone)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)`,
      [id, phone, role, codeHash(id, phone, code), at(t), at(t + OTP_TTL_MS), purpose, userId, targetPhone],
    );
    try {
      await otpProvider.send(phone, code);
    } catch (error) {
      await pool.query("DELETE FROM mobile_otp_challenges WHERE id = $1", [id]);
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
  // callers must return (not throw) on null. Returns the consumed row or null.
  async function consumeChallenge(c, { id, code, purpose, userId = null }) {
    if (typeof id !== "string" || !UUID.test(id)) return null;
    if (typeof code !== "string" || !/^\d{6}$/.test(code)) return null;
    const t = now();
    const found = await c.query(
      "SELECT * FROM mobile_otp_challenges WHERE id = $1 FOR UPDATE",
      [id],
    );
    const ch = found.rows[0];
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
    const given = Buffer.from(codeHash(ch.id, ch.phone, code), "hex");
    const wanted = Buffer.from(ch.code_hash.trim(), "hex");
    if (!crypto.timingSafeEqual(given, wanted)) {
      await c.query(
        "UPDATE mobile_otp_challenges SET failed_attempts = failed_attempts + 1 WHERE id = $1",
        [ch.id],
      );
      return null;
    }
    await c.query("UPDATE mobile_otp_challenges SET consumed_at = $2 WHERE id = $1", [
      ch.id,
      at(t),
    ]);
    return ch;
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

    return inTransaction(async (c) => {
      const t = now();
      const ch = await consumeChallenge(c, {
        id: body.challengeId,
        code: body.code,
        purpose: "login",
      });
      if (!ch) return { status: 400, body: { error: "invalid_code" } };

      let user = (
        await c.query(
          `SELECT u.*, w.id AS worker_id,
                  (SELECT p.photo_id FROM mobile_photos p WHERE p.user_id = u.id) AS photo_id
           FROM mobile_users u
           LEFT JOIN workers w ON w.user_id = u.id WHERE u.phone = $1 FOR UPDATE OF u`,
          [ch.phone],
        )
      ).rows[0];
      if (user) {
        if (user.status !== "active")
          return { status: 403, body: { error: "account_unavailable" } };
        if (user.role !== ch.role)
          return { status: 409, body: { error: "role_conflict", role: user.role } };
        await c.query("UPDATE mobile_users SET last_login_at = $2 WHERE id = $1", [
          user.id,
          at(t),
        ]);
      } else {
        const id = crypto.randomUUID();
        await c.query(
          `INSERT INTO mobile_users(id, phone, role, display_name, language, created_at,
                                    updated_at, last_login_at)
           VALUES ($1, $2, $3, $4, $5, $6, $6, $6)`,
          [id, ch.phone, ch.role, name, language, at(t)],
        );
        let workerId = null;
        if (ch.role === "worker") {
          const w = await c.query(
            "INSERT INTO workers(user_id, allow_contact, updated_at) VALUES ($1, false, $2) RETURNING id",
            [id, at(t)],
          );
          workerId = w.rows[0].id;
        } else {
          await c.query("INSERT INTO businesses(user_id, business_name) VALUES ($1, $2)", [
            id,
            name,
          ]);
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
      const tokens = await issueSession(c, user.id);
      return { status: 200, body: { ...tokens, user: userView(user) } };
    });
  }

  async function refresh(body) {
    if (typeof body.refreshToken !== "string" || body.refreshToken.length > 200)
      return { status: 401, body: { error: "unauthorized" } };
    const hash = sha256(body.refreshToken);
    return inTransaction(async (c) => {
      const t = now();
      const cur = await c.query(
        "SELECT * FROM mobile_sessions WHERE refresh_hash = $1 FOR UPDATE",
        [hash],
      );
      const s = cur.rows[0];
      if (!s) {
        // An already-rotated token coming back means it leaked: end that session.
        await c.query(
          "UPDATE mobile_sessions SET revoked_at = $2 WHERE previous_refresh_hash = $1 AND revoked_at IS NULL",
          [hash, at(t)],
        );
        return { status: 401, body: { error: "unauthorized" } };
      }
      const owner = await c.query(
        `SELECT u.*, w.id AS worker_id,
                (SELECT p.photo_id FROM mobile_photos p WHERE p.user_id = u.id) AS photo_id
         FROM mobile_users u
         LEFT JOIN workers w ON w.user_id = u.id WHERE u.id = $1`,
        [s.user_id],
      );
      if (
        s.revoked_at ||
        s.refresh_expires_at.getTime() <= t ||
        owner.rows[0]?.status !== "active"
      ) {
        return { status: 401, body: { error: "unauthorized" } };
      }
      const access = newToken();
      const next = newToken();
      await c.query(
        `UPDATE mobile_sessions SET access_hash = $2, refresh_hash = $3,
           previous_refresh_hash = $4, access_expires_at = $5, refresh_expires_at = $6
         WHERE id = $1`,
        [s.id, sha256(access), sha256(next), hash, at(t + ACCESS_TTL_MS), at(t + REFRESH_TTL_MS)],
      );
      return {
        status: 200,
        body: {
          accessToken: access,
          refreshToken: next,
          expiresInSeconds: ACCESS_TTL_MS / 1000,
          user: userView(owner.rows[0]),
        },
      };
    });
  }

  async function logout(user) {
    await pool.query("UPDATE mobile_sessions SET revoked_at = $2 WHERE id = $1", [
      user.sessionId,
      at(now()),
    ]);
  }

  return {
    authenticate,
    requestCode,
    verifyCode,
    refresh,
    logout,
    userView,
    // For the account module (phone change, deletion).
    internals: { createChallenge, consumeChallenge, inTransaction, at, now, newToken, sha256 },
  };
}

module.exports = { createMobileAuth, normalizePhone };
