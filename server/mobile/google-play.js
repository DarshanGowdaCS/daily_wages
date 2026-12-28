"use strict";
// Google Play purchase verification for one-time in-app products, using the
// Google Play Developer API (androidpublisher v3) with a service account.
//
//   verify -> GET  .../purchases/products/{productId}/tokens/{token}
//   ack    -> POST .../purchases/products/{productId}/tokens/{token}:acknowledge
//
// A purchase counts only when Google reports it as purchased (purchaseState 0)
// for the requested product. An unacknowledged purchase is acknowledged here so
// Google does not refund it after three days. The app consumes it afterwards so
// the same plan can be bought again.
//
// Real-time developer notifications arrive as a Pub/Sub push to
// /webhooks/google-play?token=<GOOGLE_PLAY_RTDN_TOKEN>. Only a voided purchase
// (refund, chargeback) matters here; everything else is ignored. The message is
// trusted only through the shared token in the push URL.
//
// No network call is made unless verify() is invoked; `fetch` is injectable.
const crypto = require("node:crypto");
const { StoreNotificationError } = require("./store-billing");

const TOKEN_URL = "https://oauth2.googleapis.com/token";
const API = "https://androidpublisher.googleapis.com/androidpublisher/v3/applications";
const SCOPE = "https://www.googleapis.com/auth/androidpublisher";

const b64url = (input) => Buffer.from(input).toString("base64url");

const sameSecret = (a, b) => {
  const x = crypto.createHash("sha256").update(String(a)).digest();
  const y = crypto.createHash("sha256").update(String(b)).digest();
  return crypto.timingSafeEqual(x, y);
};

function createGooglePlayVerifier({
  packageName,
  serviceAccount,
  notificationToken = null,
  fetch = globalThis.fetch,
  now = Date.now,
}) {
  if (!packageName || !serviceAccount?.client_email || !serviceAccount?.private_key) {
    throw new Error("Google Play needs a package name and a service account with client_email and private_key.");
  }
  let cached = null;

  function assertion() {
    const iat = Math.floor(now() / 1000);
    const head = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
    const claims = b64url(
      JSON.stringify({
        iss: serviceAccount.client_email,
        scope: SCOPE,
        aud: TOKEN_URL,
        iat,
        exp: iat + 3600,
      }),
    );
    const signature = crypto
      .createSign("RSA-SHA256")
      .update(`${head}.${claims}`)
      .sign(serviceAccount.private_key)
      .toString("base64url");
    return `${head}.${claims}.${signature}`;
  }

  async function accessToken() {
    if (cached && cached.expiresAt - 60_000 > now()) return cached.token;
    const res = await fetch(TOKEN_URL, {
      method: "POST",
      headers: { "content-type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({
        grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
        assertion: assertion(),
      }).toString(),
      signal: AbortSignal.timeout(10_000),
    });
    const body = await res.json().catch(() => ({}));
    if (!res.ok || typeof body.access_token !== "string") throw new Error(`google token ${res.status}`);
    cached = { token: body.access_token, expiresAt: now() + (Number(body.expires_in) || 3600) * 1000 };
    return cached.token;
  }

  const url = (productId, token) =>
    `${API}/${encodeURIComponent(packageName)}/purchases/products/${encodeURIComponent(productId)}/tokens/${encodeURIComponent(token)}`;

  async function call(method, target, body) {
    const res = await fetch(target, {
      method,
      headers: {
        authorization: `Bearer ${await accessToken()}`,
        ...(body ? { "content-type": "application/json" } : {}),
      },
      body: body ? JSON.stringify(body) : undefined,
      signal: AbortSignal.timeout(10_000),
    });
    const json = await res.json().catch(() => ({}));
    return { ok: res.ok, status: res.status, json };
  }

  return {
    name: "google_play",
    enabled: true,
    supports: (platform) => platform === "google_play",
    async verify({ platform, productId, token }) {
      if (platform !== "google_play") return { ok: false, reason: "not_configured" };
      const got = await call("GET", url(productId, token));
      // 400/404/410: Google does not know this token. Anything else is an outage
      // and must not be mistaken for an invalid receipt.
      if ([400, 404, 410].includes(got.status)) return { ok: false, reason: "unknown_token" };
      if (!got.ok) throw new Error(`google ${got.status}`);
      const p = got.json;
      if (p.purchaseState !== 0) return { ok: false, reason: p.purchaseState === 2 ? "pending" : "not_purchased" };
      if (p.productId && p.productId !== productId) return { ok: false, reason: "product_mismatch" };
      if (typeof p.orderId !== "string" || !p.orderId) return { ok: false, reason: "no_order" };
      if (p.acknowledgementState === 0) {
        // The purchase is real even if this fails; the app's own consume acknowledges it too.
        await call("POST", `${url(productId, token)}:acknowledge`, {}).catch(() => {});
      }
      return { ok: true, transactionId: p.orderId };
    },
    async parseNotification(raw, { query = {} } = {}) {
      if (!notificationToken) throw new StoreNotificationError(503, "notifications not configured");
      if (typeof query.token !== "string" || !sameSecret(query.token, notificationToken)) {
        throw new StoreNotificationError(401, "bad token");
      }
      let message;
      let body;
      try {
        message = JSON.parse(raw.toString("utf8")).message;
        body = JSON.parse(Buffer.from(message.data, "base64").toString("utf8"));
      } catch {
        throw new StoreNotificationError(400, "bad message");
      }
      if (typeof message.messageId !== "string" || !message.messageId) {
        throw new StoreNotificationError(400, "bad message");
      }
      if (body.packageName !== packageName) return { kind: "ignore" };
      const voided = body.voidedPurchaseNotification;
      // productType 1 is a subscription, 2 a one-time product; only the latter is sold here.
      if (!voided || voided.productType !== 2 || typeof voided.orderId !== "string" || !voided.orderId) {
        return { kind: "ignore" };
      }
      return { kind: "refund", eventId: message.messageId, transactionId: voided.orderId };
    },
  };
}

module.exports = { createGooglePlayVerifier };
