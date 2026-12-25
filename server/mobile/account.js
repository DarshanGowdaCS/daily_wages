"use strict";
// Account lifecycle for signed-in mobile users: profile, phone change and
// deletion. Every step that changes who owns an account is confirmed with a
// one-time code sent by the server.
const crypto = require("node:crypto");
const { normalizePhone } = require("./auth");

const LANGUAGES = ["en", "hi", "kn", "ta", "te"];
const REAUTH_TTL_MS = 10 * 60 * 1000;
const bad = (error, status = 400) => ({ status, body: { error } });

function createMobileAccount({ pool, auth, log = () => {} }) {
  const { createChallenge, consumeChallenge, inTransaction, at, now, newToken, sha256 } =
    auth.internals;

  async function currentUser(userId) {
    const { rows } = await pool.query(
      `SELECT u.*, w.id AS worker_id,
              (SELECT p.photo_id FROM mobile_photos p WHERE p.user_id = u.id) AS photo_id
       FROM mobile_users u
       LEFT JOIN workers w ON w.user_id = u.id WHERE u.id = $1 AND u.status = 'active'`,
      [userId],
    );
    return rows[0] ?? null;
  }

  async function me(session) {
    const user = await currentUser(session.userId);
    return user ? { status: 200, body: auth.userView(user) } : bad("unauthorized", 401);
  }

  async function updateMe(session, body) {
    const patch = {};
    if (body.name !== undefined) {
      const name = typeof body.name === "string" ? body.name.trim() : "";
      if (name.length < 1 || name.length > 120) return bad("name");
      patch.name = name;
    }
    if (body.language !== undefined) {
      if (!LANGUAGES.includes(body.language)) return bad("invalid_language");
      patch.language = body.language;
    }
    return inTransaction(async (c) => {
      const t = at(now());
      const { rows } = await c.query(
        `UPDATE mobile_users SET display_name = COALESCE($2, display_name),
                language = COALESCE($3, language), updated_at = $4
         WHERE id = $1 AND status = 'active' RETURNING *`,
        [session.userId, patch.name ?? null, patch.language ?? null, t],
      );
      if (!rows[0]) return bad("unauthorized", 401);
      let workerId = null;
      if (rows[0].role === "business" && patch.name) {
        await c.query(
          "UPDATE businesses SET business_name = $2, updated_at = $3 WHERE user_id = $1",
          [session.userId, patch.name, t],
        );
      }
      if (rows[0].role === "worker") {
        const w = await c.query("SELECT id FROM workers WHERE user_id = $1", [session.userId]);
        workerId = w.rows[0]?.id ?? null;
      }
      const photo = await c.query("SELECT photo_id FROM mobile_photos WHERE user_id = $1", [
        session.userId,
      ]);
      return {
        status: 200,
        body: auth.userView({
          ...rows[0],
          worker_id: workerId,
          photo_id: photo.rows[0]?.photo_id,
        }),
      };
    });
  }

  // --- phone change: a code to the current number, then one to the new one ---

  async function beginPhoneChange(session, body) {
    const next = normalizePhone(body.newPhone);
    if (!next) return bad("invalid_phone");
    const user = await currentUser(session.userId);
    if (!user) return bad("unauthorized", 401);
    if (user.phone === next) return bad("same_phone");
    const out = await createChallenge(user.phone, user.role, {
      purpose: "phone_current",
      userId: user.id,
      targetPhone: next,
    });
    return out.status === 200 ? { status: 200, body: { stage: "currentNumber", ...out.body } } : out;
  }

  async function ownChallenge(session, id) {
    if (typeof id !== "string") return null;
    const { rows } = await pool.query(
      `SELECT * FROM mobile_otp_challenges
       WHERE id::text = $1 AND user_id = $2 AND purpose <> 'login'`,
      [id, session.userId],
    );
    return rows[0] ?? null;
  }

  async function verifyPhoneChange(session, body) {
    const found = await ownChallenge(session, body.challengeId);
    if (!found || !["phone_current", "phone_new"].includes(found.purpose))
      return bad("invalid_code");

    if (found.purpose === "phone_current") {
      const ch = await inTransaction((c) =>
        consumeChallenge(c, {
          id: body.challengeId,
          code: body.code,
          purpose: "phone_current",
          userId: session.userId,
        }),
      );
      if (!ch) return bad("invalid_code");
      const out = await createChallenge(ch.target_phone, found.role, {
        purpose: "phone_new",
        userId: session.userId,
        targetPhone: ch.target_phone,
      });
      return out.status === 200 ? { status: 200, body: { stage: "newNumber", ...out.body } } : out;
    }

    try {
      return await inTransaction(async (c) => {
        const ch = await consumeChallenge(c, {
          id: body.challengeId,
          code: body.code,
          purpose: "phone_new",
          userId: session.userId,
        });
        if (!ch) return bad("invalid_code");
        const owner = await c.query(
          "SELECT id FROM mobile_users WHERE phone = $1 AND id <> $2",
          [ch.phone, session.userId],
        );
        // Only someone who just proved they own this number learns it is taken.
        if (owner.rows[0]) return bad("phone_in_use", 409);
        await c.query("UPDATE mobile_users SET phone = $2, updated_at = $3 WHERE id = $1", [
          session.userId,
          ch.phone,
          at(now()),
        ]);
        // Other devices must sign in again with the new number.
        await c.query(
          "UPDATE mobile_sessions SET revoked_at = $3 WHERE user_id = $1 AND id <> $2 AND revoked_at IS NULL",
          [session.userId, session.sessionId, at(now())],
        );
        return { status: 200, body: { phone: ch.phone } };
      });
    } catch (error) {
      if (error.code === "23505") return bad("phone_in_use", 409);
      throw error;
    }
  }

  async function resend(session, body) {
    const old = await ownChallenge(session, body.challengeId);
    if (!old || old.consumed_at) return bad("invalid_code");
    const out = await createChallenge(old.phone, old.role, {
      purpose: old.purpose,
      userId: session.userId,
      targetPhone: old.target_phone,
    });
    if (out.status !== 200) return out;
    await pool.query("UPDATE mobile_otp_challenges SET consumed_at = $2 WHERE id = $1", [
      old.id,
      at(now()),
    ]);
    return out;
  }

  // --- deletion: code to the registered number, then a short-lived token ---

  async function startDeletion(session) {
    const user = await currentUser(session.userId);
    if (!user) return bad("unauthorized", 401);
    return createChallenge(user.phone, user.role, { purpose: "delete", userId: user.id });
  }

  async function verifyDeletion(session, body) {
    return inTransaction(async (c) => {
      const ch = await consumeChallenge(c, {
        id: body.challengeId,
        code: body.code,
        purpose: "delete",
        userId: session.userId,
      });
      if (!ch) return bad("invalid_code");
      const token = newToken();
      await c.query(
        "UPDATE mobile_otp_challenges SET reauth_hash = $2, reauth_expires_at = $3 WHERE id = $1",
        [ch.id, sha256(token), at(now() + REAUTH_TTL_MS)],
      );
      return { status: 200, body: { reauthToken: token, expiresInSeconds: REAUTH_TTL_MS / 1000 } };
    });
  }

  async function deleteAccount(session, body) {
    if (typeof body.reauthToken !== "string" || body.reauthToken.length > 200)
      return bad("reauth_required", 403);
    return inTransaction(async (c) => {
      const t = at(now());
      const proof = await c.query(
        `SELECT id FROM mobile_otp_challenges
         WHERE reauth_hash = $1 AND user_id = $2 AND purpose = 'delete'
           AND reauth_used_at IS NULL AND reauth_expires_at > $3 FOR UPDATE`,
        [sha256(body.reauthToken), session.userId, t],
      );
      if (!proof.rows[0]) return bad("reauth_required", 403);
      await c.query("UPDATE mobile_otp_challenges SET reauth_used_at = $2 WHERE id = $1", [
        proof.rows[0].id,
        t,
      ]);

      const locked = await c.query(
        "SELECT id, role FROM mobile_users WHERE id = $1 AND status = 'active' FOR UPDATE",
        [session.userId],
      );
      const user = locked.rows[0];
      if (!user) return bad("unauthorized", 401);

      const reference = crypto.randomUUID();
      await c.query(
        `INSERT INTO account_deletions(id, user_id, role, requested_at, completed_at)
         VALUES ($1, $2, $3, $4, $4)`,
        [reference, user.id, user.role, t],
      );
      // The number is released so it can sign up again later. Purchases and
      // subscriptions stay: they are payment records the business must keep.
      await c.query(
        `UPDATE mobile_users SET phone = NULL, display_name = '', status = 'deleted',
                deleted_at = $2, updated_at = $2 WHERE id = $1`,
        [user.id, t],
      );
      const w = await c.query(
        `UPDATE workers SET listed = false, available = false, allow_contact = false,
                latitude = NULL, longitude = NULL, updated_at = $2
         WHERE user_id = $1 RETURNING id`,
        [user.id, t],
      );
      if (w.rows[0]) await c.query("DELETE FROM worker_skills WHERE worker_id = $1", [w.rows[0].id]);
      await c.query("DELETE FROM mobile_photos WHERE user_id = $1", [user.id]);
      await c.query(
        "UPDATE businesses SET business_name = '', address = '', updated_at = $2 WHERE user_id = $1",
        [user.id, t],
      );
      await c.query(
        "UPDATE mobile_sessions SET revoked_at = $2 WHERE user_id = $1 AND revoked_at IS NULL",
        [user.id, t],
      );
      log(JSON.stringify({ event: "account_deleted", reference }));
      return { status: 200, body: { status: "completed", reference } };
    });
  }

  // --- profile picture ---

  const MAX_PHOTO_BYTES = 2 * 1024 * 1024;

  // The file type comes from the first bytes, never from the client's header.
  function imageMime(b) {
    if (b.length > 3 && b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff) return "image/jpeg";
    if (b.length > 8 && b[0] === 0x89 && b[1] === 0x50 && b[2] === 0x4e && b[3] === 0x47)
      return "image/png";
    return null;
  }

  async function putPhoto(session, bytes) {
    const mime = Buffer.isBuffer(bytes) ? imageMime(bytes) : null;
    if (!mime || bytes.length > MAX_PHOTO_BYTES) return bad("invalid_photo");
    const photoId = crypto.randomUUID();
    const { rowCount } = await pool.query(
      `INSERT INTO mobile_photos(user_id, photo_id, mime, bytes, updated_at)
       SELECT u.id, $2, $3, $4, $5 FROM mobile_users u WHERE u.id = $1 AND u.status = 'active'
       ON CONFLICT (user_id) DO UPDATE SET photo_id = EXCLUDED.photo_id, mime = EXCLUDED.mime,
         bytes = EXCLUDED.bytes, updated_at = EXCLUDED.updated_at`,
      [session.userId, photoId, mime, bytes, at(now())],
    );
    if (!rowCount) return bad("unauthorized", 401);
    return { status: 200, body: { url: `/photos/${photoId}` } };
  }

  async function removePhoto(session) {
    await pool.query("DELETE FROM mobile_photos WHERE user_id = $1", [session.userId]);
    return { status: 204 };
  }

  async function readPhoto(photoId) {
    if (!/^[0-9a-f-]{36}$/i.test(photoId)) return null;
    const { rows } = await pool.query(
      "SELECT mime, bytes FROM mobile_photos WHERE photo_id = $1",
      [photoId],
    );
    return rows[0] ?? null;
  }

  return {
    putPhoto,
    removePhoto,
    readPhoto,
    me,
    updateMe,
    beginPhoneChange,
    verifyPhoneChange,
    resend,
    startDeletion,
    verifyDeletion,
    deleteAccount,
  };
}

module.exports = { createMobileAccount };
