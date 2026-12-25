"use strict";
// Account lifecycle for signed-in mobile users: profile, phone change and
// deletion. Every step that changes who owns an account is confirmed with a
// one-time code sent by the server.
const crypto = require("node:crypto");
const { normalizePhone } = require("./auth");
const { isDuplicateKey } = require("../mongo/db");

const LANGUAGES = ["en", "hi", "kn", "ta", "te"];
const REAUTH_TTL_MS = 10 * 60 * 1000;
const bad = (error, status = 400) => ({ status, body: { error } });

function createMobileAccount({ db, auth, media, log = () => {} }) {
  const { createChallenge, consumeChallenge, inTransaction, hydrate, at, now, newToken, sha256 } =
    auth.internals;
  const c = (name) => db.collection(name);

  async function currentUser(userId) {
    return hydrate(await c("mobile_users").findOne({ _id: userId, status: "active" }));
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
    return inTransaction(async (s) => {
      const t = at(now());
      const set = { updated_at: t };
      if (patch.name !== undefined) set.display_name = patch.name;
      if (patch.language !== undefined) set.language = patch.language;
      const user = await c("mobile_users").findOneAndUpdate(
        { _id: session.userId, status: "active" },
        { $set: set },
        { returnDocument: "after", session: s },
      );
      if (!user) return bad("unauthorized", 401);
      if (user.role === "business" && patch.name) {
        await c("businesses").updateOne(
          { _id: session.userId },
          { $set: { business_name: patch.name, updated_at: t } },
          { session: s },
        );
      }
      return { status: 200, body: auth.userView(await hydrate(user, s)) };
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
    return c("mobile_otp_challenges").findOne({
      _id: id,
      user_id: session.userId,
      purpose: { $ne: "login" },
    });
  }

  async function verifyPhoneChange(session, body) {
    const found = await ownChallenge(session, body.challengeId);
    if (!found || !["phone_current", "phone_new"].includes(found.purpose))
      return bad("invalid_code");

    if (found.purpose === "phone_current") {
      const ch = await inTransaction((s) =>
        consumeChallenge(s, {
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
      return await inTransaction(async (s) => {
        const ch = await consumeChallenge(s, {
          id: body.challengeId,
          code: body.code,
          purpose: "phone_new",
          userId: session.userId,
        });
        if (!ch) return bad("invalid_code");
        const owner = await c("mobile_users").findOne(
          { phone: ch.phone, _id: { $ne: session.userId } },
          { session: s, projection: { _id: 1 } },
        );
        // Only someone who just proved they own this number learns it is taken.
        if (owner) return bad("phone_in_use", 409);
        await c("mobile_users").updateOne(
          { _id: session.userId },
          { $set: { phone: ch.phone, updated_at: at(now()) } },
          { session: s },
        );
        // Other devices must sign in again with the new number.
        await c("mobile_sessions").updateMany(
          { user_id: session.userId, _id: { $ne: session.sessionId }, revoked_at: null },
          { $set: { revoked_at: at(now()) } },
          { session: s },
        );
        return { status: 200, body: { phone: ch.phone } };
      });
    } catch (error) {
      if (isDuplicateKey(error)) return bad("phone_in_use", 409);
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
    await c("mobile_otp_challenges").updateOne(
      { _id: old._id },
      { $set: { consumed_at: at(now()) } },
    );
    return out;
  }

  // --- deletion: code to the registered number, then a short-lived token ---

  async function startDeletion(session) {
    const user = await currentUser(session.userId);
    if (!user) return bad("unauthorized", 401);
    return createChallenge(user.phone, user.role, { purpose: "delete", userId: user.id });
  }

  async function verifyDeletion(session, body) {
    return inTransaction(async (s) => {
      const ch = await consumeChallenge(s, {
        id: body.challengeId,
        code: body.code,
        purpose: "delete",
        userId: session.userId,
      });
      if (!ch) return bad("invalid_code");
      const token = newToken();
      await c("mobile_otp_challenges").updateOne(
        { _id: ch._id },
        { $set: { reauth_hash: sha256(token), reauth_expires_at: at(now() + REAUTH_TTL_MS) } },
        { session: s },
      );
      return { status: 200, body: { reauthToken: token, expiresInSeconds: REAUTH_TTL_MS / 1000 } };
    });
  }

  async function deleteAccount(session, body) {
    if (typeof body.reauthToken !== "string" || body.reauthToken.length > 200)
      return bad("reauth_required", 403);
    let removedPhoto = null;
    const result = await inTransaction(async (s) => {
      removedPhoto = null;
      const t = at(now());
      // The token can be spent once: this update is the check and the spend.
      const proof = await c("mobile_otp_challenges").findOneAndUpdate(
        {
          reauth_hash: sha256(body.reauthToken),
          user_id: session.userId,
          purpose: "delete",
          reauth_used_at: null,
          reauth_expires_at: { $gt: t },
        },
        { $set: { reauth_used_at: t } },
        { session: s },
      );
      if (!proof) return bad("reauth_required", 403);

      const user = await c("mobile_users").findOne(
        { _id: session.userId, status: "active" },
        { session: s },
      );
      if (!user) return bad("unauthorized", 401);

      const reference = crypto.randomUUID();
      await c("account_deletions").insertOne(
        {
          _id: reference,
          user_id: user._id,
          role: user.role,
          requested_at: t,
          completed_at: t,
        },
        { session: s },
      );
      // The number is released so it can sign up again later. Purchases and
      // subscriptions stay: they are payment records the business must keep.
      await c("mobile_users").updateOne(
        { _id: user._id },
        {
          $set: { display_name: "", status: "deleted", deleted_at: t, updated_at: t },
          $unset: { phone: "" },
        },
        { session: s },
      );
      await c("workers").updateOne(
        { user_id: user._id },
        {
          $set: {
            listed: false,
            available: false,
            allow_contact: false,
            skills: [],
            updated_at: t,
          },
          $unset: { location: "" },
        },
        { session: s },
      );
      removedPhoto = await media.removeFor("user_photo", user._id, { session: s });
      await c("businesses").updateOne(
        { _id: user._id },
        { $set: { business_name: "", address: "", updated_at: t } },
        { session: s },
      );
      await c("mobile_sessions").updateMany(
        { user_id: user._id, revoked_at: null },
        { $set: { revoked_at: t } },
        { session: s },
      );
      log(JSON.stringify({ event: "account_deleted", reference }));
      return { status: 200, body: { status: "completed", reference } };
    });
    // The stored file goes only after the database change has committed.
    if (result.status === 200) await media.discard(removedPhoto);
    return result;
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
    const active = await c("mobile_users").findOne(
      { _id: session.userId, status: "active" },
      { projection: { _id: 1 } },
    );
    if (!active) return bad("unauthorized", 401);
    const photoId = await media.replace("user_photo", session.userId, { mime, bytes });
    return { status: 200, body: { url: `/photos/${photoId}` } };
  }

  async function removePhoto(session) {
    const gone = await media.removeFor("user_photo", session.userId);
    await media.discard(gone);
    return { status: 204 };
  }

  async function readPhoto(photoId) {
    if (!/^[0-9a-f-]{36}$/i.test(photoId)) return null;
    return media.read("user_photo", photoId);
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
