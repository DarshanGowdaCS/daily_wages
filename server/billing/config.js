"use strict";
// Reads billing configuration from the environment. Nothing here has a default
// that could move real money: a live gateway key is ignored until the payment
// policy classification has been explicitly confirmed.
const { createRazorpayProvider, createReferenceProvider } = require("./providers");
const fs = require("node:fs");
const { createGooglePlayVerifier } = require("../mobile/google-play");
const { createAppStoreVerifier } = require("../mobile/app-store");
const { createDisabledStoreBilling, combineStoreBilling } = require("../mobile/store-billing");

const PLATFORMS = ["android", "ios", "web", "unknown"];

function loadBillingConfig(env = process.env, { fetch } = {}) {
  const production = env.NODE_ENV === "production";
  const providers = [];
  const warnings = [];

  const { RAZORPAY_KEY_ID: keyId, RAZORPAY_KEY_SECRET: keySecret, RAZORPAY_WEBHOOK_SECRET: hook } = env;
  if (keyId && keySecret && hook) {
    if (keyId.startsWith("rzp_live_") && env.PAYMENT_POLICY_VERIFIED !== "true") {
      warnings.push(
        "Razorpay live keys are ignored: set PAYMENT_POLICY_VERIFIED=true only after the store payment-policy classification is confirmed.",
      );
    } else {
      providers.push(
        createRazorpayProvider({
          keyId,
          keySecret,
          webhookSecret: hook,
          fetch,
          callbackUrl: env.RAZORPAY_CALLBACK_URL || null,
        }),
      );
    }
  } else if (keyId || keySecret || hook) {
    warnings.push("Razorpay is not enabled: RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET and RAZORPAY_WEBHOOK_SECRET are all required.");
  }

  if (!production) {
    providers.push(
      createReferenceProvider({
        webhookSecret: env.PAYMENT_WEBHOOK_SECRET,
        checkoutUrl: (purchase) => `https://pay.example.invalid/checkout/${purchase.id}`,
      }),
    );
  }

  const listed = (env.EXTERNAL_PAYMENT_PLATFORMS ?? "")
    .split(",")
    .map((s) => s.trim())
    .filter((s) => PLATFORMS.includes(s));
  const externalPlatforms = listed.length ? listed : production ? ["web"] : PLATFORMS;

  if (production && !providers.length) {
    warnings.push("No payment provider is configured: purchases are unavailable.");
  }

  // Store billing stays disabled for a store unless it is fully configured.
  const stores = [];
  const packageName = env.GOOGLE_PLAY_PACKAGE_NAME;
  const saJson = env.GOOGLE_PLAY_SERVICE_ACCOUNT_JSON;
  const saFile = env.GOOGLE_PLAY_SERVICE_ACCOUNT_FILE;
  if (packageName || saJson || saFile) {
    try {
      const raw = saJson || (saFile ? fs.readFileSync(saFile, "utf8") : null);
      if (!packageName || !raw) throw new Error("GOOGLE_PLAY_PACKAGE_NAME and a service account (JSON or FILE) are both required");
      stores.push(
        createGooglePlayVerifier({
          packageName,
          serviceAccount: JSON.parse(raw),
          notificationToken: env.GOOGLE_PLAY_RTDN_TOKEN || null,
          fetch,
        }),
      );
      if (!env.GOOGLE_PLAY_RTDN_TOKEN) {
        warnings.push("Google Play refunds are not seen automatically: set GOOGLE_PLAY_RTDN_TOKEN and point a Pub/Sub push at /webhooks/google-play?token=...");
      }
    } catch (error) {
      warnings.push(`Google Play billing is not enabled: ${error.message}`);
    }
  }

  const apple = {
    bundleId: env.APP_STORE_BUNDLE_ID,
    issuerId: env.APP_STORE_ISSUER_ID,
    keyId: env.APP_STORE_KEY_ID,
    key: env.APP_STORE_PRIVATE_KEY,
    keyFile: env.APP_STORE_PRIVATE_KEY_FILE,
    rootFiles: env.APP_STORE_ROOT_CA_FILES,
    rootPem: env.APP_STORE_ROOT_CA_PEM,
  };
  if (Object.values(apple).some(Boolean)) {
    try {
      const privateKey = apple.key ? apple.key.replace(/\\n/g, "\n") : apple.keyFile ? fs.readFileSync(apple.keyFile, "utf8") : null;
      const roots = (apple.rootFiles ?? "").split(",").map((s) => s.trim()).filter(Boolean).map((f) => fs.readFileSync(f));
      if (apple.rootPem) roots.push(Buffer.from(apple.rootPem.replace(/\\n/g, "\n")));
      stores.push(
        createAppStoreVerifier({
          bundleId: apple.bundleId,
          issuerId: apple.issuerId,
          keyId: apple.keyId,
          privateKey,
          rootCertificates: roots,
          environment: env.APP_STORE_ENVIRONMENT || "production",
          fetch,
        }),
      );
    } catch (error) {
      warnings.push(`App Store billing is not enabled: ${error.message}`);
    }
  }
  const storeBilling = stores.length ? combineStoreBilling(stores) : createDisabledStoreBilling();
  return { production, providers, externalPlatforms, storeBilling, warnings };
}

module.exports = { loadBillingConfig, PLATFORMS };
