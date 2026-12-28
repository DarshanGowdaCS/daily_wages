"use strict";
// App Store purchase verification and server notifications, using the App Store
// Server API with the business's own API key (App Store Connect > Users and
// Access > Integrations > In-App Purchase).
//
//   verify -> GET /inApps/v1/transactions/{transactionId}
//   notifications -> POST /webhooks/app-store  ({ signedPayload }, App Store Server Notifications V2)
//
// Apple signs every transaction and notification as a JWS whose header carries a
// certificate chain. A JWS is trusted only when that chain ends at a root
// certificate the deployment supplied (Apple Root CA - G3), the leaf is Apple's
// receipt-signing certificate, and the ES256 signature checks out. Without a
// configured root nothing is trusted, so the verifier is not created.
//
// `fetch` and `now` are injectable; no network call is made unless verify() runs.
const crypto = require("node:crypto");
const { StoreNotificationError } = require("./store-billing");

const HOSTS = {
  production: "https://api.storekit.itunes.apple.com",
  sandbox: "https://api.storekit-sandbox.itunes.apple.com",
};
const ENVIRONMENT_NAME = { production: "Production", sandbox: "Sandbox" };

// OIDs Apple puts on the certificates in a signing chain (DER-encoded).
// 1.2.840.113635.100.6.11.1 (receipt signing) and 1.2.840.113635.100.6.2.1 (WWDR intermediate).
const OID_RECEIPT_SIGNING = Buffer.from("060a2a864886f76364060b01", "hex");
const OID_WWDR_INTERMEDIATE = Buffer.from("060a2a864886f76364060201", "hex");

const b64url = (input) => Buffer.from(input).toString("base64url");
const decodeJson = (part) => JSON.parse(Buffer.from(part, "base64url").toString("utf8"));

// Returns the payload of a JWS signed through an Apple certificate chain, or null.
function openAppleJws(jws, roots, nowMs) {
  try {
    if (typeof jws !== "string") return null;
    const parts = jws.split(".");
    if (parts.length !== 3) return null;
    const header = decodeJson(parts[0]);
    if (header.alg !== "ES256" || !Array.isArray(header.x5c) || header.x5c.length !== 3) return null;
    const [leaf, mid, top] = header.x5c.map((c) => new crypto.X509Certificate(Buffer.from(c, "base64")));
    const at = new Date(nowMs);
    for (const cert of [leaf, mid, top]) {
      if (at < new Date(cert.validFrom) || at > new Date(cert.validTo)) return null;
    }
    if (!leaf.raw.includes(OID_RECEIPT_SIGNING) || !mid.raw.includes(OID_WWDR_INTERMEDIATE)) return null;
    if (!leaf.verify(mid.publicKey) || !mid.verify(top.publicKey)) return null;
    // The chain's own top must be one of the roots we were given, and be self-signed by it.
    const anchored = roots.some((r) => r.fingerprint256 === top.fingerprint256 && top.verify(r.publicKey));
    if (!anchored) return null;
    const ok = crypto.verify(
      "sha256",
      Buffer.from(`${parts[0]}.${parts[1]}`),
      { key: leaf.publicKey, dsaEncoding: "ieee-p1363" },
      Buffer.from(parts[2], "base64url"),
    );
    return ok ? decodeJson(parts[1]) : null;
  } catch {
    return null;
  }
}

function createAppStoreVerifier({
  bundleId,
  issuerId,
  keyId,
  privateKey,
  rootCertificates,
  environment = "production",
  fetch = globalThis.fetch,
  now = Date.now,
}) {
  if (!bundleId || !issuerId || !keyId || !privateKey || !rootCertificates?.length) {
    throw new Error("The App Store needs a bundle id, issuer id, key id, private key and at least one root certificate.");
  }
  if (!HOSTS[environment]) throw new Error("App Store environment must be production or sandbox.");
  const roots = rootCertificates.map((c) => new crypto.X509Certificate(c));
  const expected = ENVIRONMENT_NAME[environment];

  function bearer() {
    const iat = Math.floor(now() / 1000);
    const head = b64url(JSON.stringify({ alg: "ES256", kid: keyId, typ: "JWT" }));
    const claims = b64url(
      JSON.stringify({ iss: issuerId, iat, exp: iat + 1200, aud: "appstoreconnect-v1", bid: bundleId }),
    );
    const signature = crypto
      .sign("sha256", Buffer.from(`${head}.${claims}`), { key: privateKey, dsaEncoding: "ieee-p1363" })
      .toString("base64url");
    return `${head}.${claims}.${signature}`;
  }

  // A transaction is acceptable only for this app, in this environment.
  const transaction = (jws) => {
    const t = openAppleJws(jws, roots, now());
    return t && t.bundleId === bundleId && t.environment === expected ? t : null;
  };

  return {
    name: "app_store",
    enabled: true,
    supports: (platform) => platform === "app_store",
    async verify({ platform, productId, token }) {
      if (platform !== "app_store") return { ok: false, reason: "not_configured" };
      const res = await fetch(`${HOSTS[environment]}/inApps/v1/transactions/${encodeURIComponent(token)}`, {
        headers: { authorization: `Bearer ${bearer()}` },
        signal: AbortSignal.timeout(10_000),
      });
      // 400 and 404: Apple does not know this transaction here. Anything else
      // (401 bad key, 429, 5xx) is our problem or an outage, not an invalid receipt.
      if (res.status === 400 || res.status === 404) return { ok: false, reason: "unknown_token" };
      const body = await res.json().catch(() => ({}));
      if (!res.ok) throw new Error(`apple ${res.status}`);
      const t = transaction(body.signedTransactionInfo);
      if (!t) throw new Error("apple returned an unverifiable transaction");
      if (t.transactionId !== token) return { ok: false, reason: "transaction_mismatch" };
      if (t.productId !== productId) return { ok: false, reason: "product_mismatch" };
      if (t.revocationDate) return { ok: false, reason: "revoked" };
      return { ok: true, transactionId: t.transactionId };
    },
    async parseNotification(raw) {
      let signed;
      try {
        signed = JSON.parse(raw.toString("utf8")).signedPayload;
      } catch {
        throw new StoreNotificationError(400, "bad message");
      }
      const note = openAppleJws(signed, roots, now());
      if (!note) throw new StoreNotificationError(401, "bad signature");
      const data = note.data ?? {};
      if (data.bundleId !== bundleId || data.environment !== expected) return { kind: "ignore" };
      if (note.notificationType !== "REFUND" && note.notificationType !== "REVOKE") return { kind: "ignore" };
      const t = transaction(data.signedTransactionInfo);
      if (!t || typeof note.notificationUUID !== "string" || typeof t.transactionId !== "string") {
        throw new StoreNotificationError(400, "bad transaction");
      }
      return { kind: "refund", eventId: note.notificationUUID, transactionId: t.transactionId };
    },
  };
}

module.exports = { createAppStoreVerifier, openAppleJws };
