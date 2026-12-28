"use strict";
// Verification of in-app purchases made through Google Play or the App Store.
//
// A provider has `enabled` and `verify({ platform, productId, token })`, which
// resolves to `{ ok: true, transactionId }` only when the store itself confirms
// the purchase (Google Play Developer API / App Store Server API, using the
// business's own credentials). Anything else is `{ ok: false, reason }`.
//
// A verifier may also have `parseNotification(raw, ctx)` for the store's server
// notifications. It returns `{ kind: "ignore" }` or
// `{ kind: "refund", eventId, transactionId }` (the store took the purchase
// back), and throws StoreNotificationError for a message it cannot trust.
//
// The default verifier is disabled: it never confirms anything, so nothing can
// grant a subscription through this path until the deployment configures a store.

function createDisabledStoreBilling() {
  return {
    name: "disabled",
    enabled: false,
    async verify() {
      return { ok: false, reason: "not_configured" };
    },
  };
}

class StoreNotificationError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

// Several stores at once, each answering for its own platform.
function combineStoreBilling(verifiers) {
  const list = verifiers.filter(Boolean);
  if (list.length === 1) return list[0];
  const forPlatform = (platform) => list.find((v) => v.enabled && (!v.supports || v.supports(platform))) ?? null;
  return {
    name: list.map((v) => v.name).join("+"),
    enabled: list.some((v) => v.enabled),
    supports: (platform) => Boolean(forPlatform(platform)),
    for: forPlatform,
    async verify(input) {
      const v = forPlatform(input.platform);
      return v ? v.verify(input) : { ok: false, reason: "not_configured" };
    },
  };
}

const PLATFORMS = ["google_play", "app_store"];

module.exports = { createDisabledStoreBilling, combineStoreBilling, StoreNotificationError, PLATFORMS };
