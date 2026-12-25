"use strict";
// Verification of in-app purchases made through Google Play or the App Store.
//
// A provider has `enabled` and `verify({ platform, productId, token })`, which
// resolves to `{ ok: true, transactionId }` only when the store itself confirms
// the purchase (Google Play Developer API / App Store Server API, using the
// business's own credentials). Anything else is `{ ok: false, reason }`.
//
// No real provider is included yet. The default one is disabled: it never
// confirms anything, so nothing can grant a subscription through this path
// until a verified provider is supplied by the deployment.

function createDisabledStoreBilling() {
  return {
    name: "disabled",
    enabled: false,
    async verify() {
      return { ok: false, reason: "not_configured" };
    },
  };
}

const PLATFORMS = ["google_play", "app_store"];

module.exports = { createDisabledStoreBilling, PLATFORMS };
