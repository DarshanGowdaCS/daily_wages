"use strict";
// Reads billing configuration from the environment. Nothing here has a default
// that could move real money: a live gateway key is ignored until the payment
// policy classification has been explicitly confirmed.
const { createRazorpayProvider, createReferenceProvider } = require("./providers");
const fs = require("node:fs");
const { createGooglePlayVerifier } = require("../mobile/google-play");
const { createDisabledStoreBilling } = require("../mobile/store-billing");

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

  // Store billing stays disabled unless Google Play is fully configured. The App
  // Store has no verifier yet, so iOS store purchases are never confirmed.
  let storeBilling = createDisabledStoreBilling();
  const packageName = env.GOOGLE_PLAY_PACKAGE_NAME;
  const saJson = env.GOOGLE_PLAY_SERVICE_ACCOUNT_JSON;
  const saFile = env.GOOGLE_PLAY_SERVICE_ACCOUNT_FILE;
  if (packageName || saJson || saFile) {
    try {
      const raw = saJson || (saFile ? fs.readFileSync(saFile, "utf8") : null);
      if (!packageName || !raw) throw new Error("GOOGLE_PLAY_PACKAGE_NAME and a service account (JSON or FILE) are both required");
      storeBilling = createGooglePlayVerifier({ packageName, serviceAccount: JSON.parse(raw), fetch });
    } catch (error) {
      warnings.push(`Google Play billing is not enabled: ${error.message}`);
    }
  }
  return { production, providers, externalPlatforms, storeBilling, warnings };
}

module.exports = { loadBillingConfig, PLATFORMS };
