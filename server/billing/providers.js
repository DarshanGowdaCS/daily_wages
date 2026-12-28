"use strict";
// Payment providers. A provider turns a purchase into a hosted checkout, verifies
// the signature of the webhooks it sends, and translates them into one neutral
// event shape, so the billing service never contains provider-specific rules.
//
//   createCheckout(purchase)      -> { providerRef, checkoutUrl }
//   verifyWebhook(raw, headers)   -> boolean (signature check, constant time)
//   parseEvent(raw, headers)      -> neutral event (see below), or throws
//   fetchStatus(purchase)         -> { status, paymentId?, amountInr? }   (optional)
//   refund(purchase, refund)      -> { providerRefundId, status }          (optional)
//
// Neutral event:
//   { eventId, kind: "payment"|"refund"|"ignore", purchaseId?, providerRef?,
//     status?, amountInr?, currency?, providerPaymentId?,
//     refund?: { id, paymentId?, amountInr } }
const crypto = require("node:crypto");

const hmacHex = (secret, raw) => crypto.createHmac("sha256", secret).update(raw).digest("hex");

function sameHex(given, expected) {
  if (typeof given !== "string" || !/^[0-9a-f]+$/i.test(given)) return false;
  const a = Buffer.from(given, "hex");
  const b = Buffer.from(expected, "hex");
  return a.length === b.length && crypto.timingSafeEqual(a, b);
}

const hash = (raw) => crypto.createHash("sha256").update(raw).digest("hex");
const text = (v, max = 200) => (typeof v === "string" && v.length > 0 && v.length <= max ? v : null);
const money = (v) => (Number.isInteger(v) && v >= 0 ? v : null);

class ProviderError extends Error {
  constructor(message, { retryable = true } = {}) {
    super(message);
    this.retryable = retryable;
  }
}

// Reference provider: a minimal signed-JSON contract used for development, tests
// and any gateway that can be configured to post this shape. The signature is an
// HMAC-SHA256 of the raw body in the `x-signature` header.
function createReferenceProvider({ webhookSecret, checkoutUrl }) {
  return {
    name: "reference",
    enabled: true,
    async createCheckout(purchase) {
      return { providerRef: null, checkoutUrl: checkoutUrl(purchase) };
    },
    verifyWebhook(raw, headers) {
      return Boolean(webhookSecret) && sameHex(headers["x-signature"], hmacHex(webhookSecret, raw));
    },
    parseEvent(raw) {
      let body;
      try {
        body = JSON.parse(raw.toString("utf8"));
      } catch {
        throw new ProviderError("bad json", { retryable: false });
      }
      const purchaseId = text(body.orderId, 64);
      const eventId = text(body.eventId, 100) ?? hash(raw);
      const status = body.status;
      if (["paid", "failed", "cancelled", "processing", "attempt_failed"].includes(status)) {
        return {
          eventId,
          kind: "payment",
          purchaseId,
          status,
          amountInr: money(body.amountInr),
          currency: "INR",
          providerPaymentId: text(body.paymentId),
        };
      }
      if (status === "refunded") {
        const amountInr = money(body.refundAmountInr ?? body.amountInr);
        return {
          eventId,
          kind: "refund",
          purchaseId,
          refund: { id: text(body.refundId) ?? `refund-${eventId}`, amountInr },
        };
      }
      throw new ProviderError("status", { retryable: false });
    },
  };
}

// Razorpay Payment Links: the customer pays on Razorpay's hosted page, so card
// details never reach Zludo. Webhook signature: HMAC-SHA256 of the raw body with
// the webhook secret, in `X-Razorpay-Signature`.
function createRazorpayProvider({
  keyId,
  keySecret,
  webhookSecret,
  fetch: http = globalThis.fetch,
  baseUrl = "https://api.razorpay.com",
  callbackUrl = null,
  linkLifetimeMs = 30 * 60 * 1000,
  timeoutMs = 10_000,
  now = Date.now,
}) {
  const live = typeof keyId === "string" && keyId.startsWith("rzp_live_");
  const auth = `Basic ${Buffer.from(`${keyId}:${keySecret}`).toString("base64")}`;

  async function call(method, path, body, extraHeaders = {}) {
    let res;
    try {
      res = await http(`${baseUrl}${path}`, {
        method,
        headers: { authorization: auth, "content-type": "application/json", ...extraHeaders },
        body: body ? JSON.stringify(body) : undefined,
        signal: AbortSignal.timeout(timeoutMs),
      });
    } catch {
      throw new ProviderError("razorpay unreachable");
    }
    if (!res.ok) {
      // 4xx means our request is wrong and retrying will not help; 5xx may recover.
      throw new ProviderError(`razorpay ${res.status}`, { retryable: res.status >= 500 || res.status === 429 });
    }
    try {
      return await res.json();
    } catch {
      throw new ProviderError("razorpay bad response");
    }
  }

  return {
    name: "razorpay",
    enabled: true,
    live,
    async createCheckout(purchase) {
      const link = await call("POST", "/v1/payment_links", {
        amount: purchase.amountInr * 100,
        currency: "INR",
        accept_partial: false,
        reference_id: purchase.id,
        description: `Zludo ${purchase.planName}`.slice(0, 200),
        // Razorpay needs at least 15 minutes of life on a link.
        expire_by: Math.floor((now() + Math.max(linkLifetimeMs, 16 * 60 * 1000)) / 1000),
        notify: { sms: false, email: false },
        reminder_enable: false,
        notes: { purchase_id: purchase.id },
        ...(callbackUrl ? { callback_url: callbackUrl, callback_method: "get" } : {}),
      });
      if (!text(link?.id) || typeof link.short_url !== "string" || !link.short_url.startsWith("https://")) {
        throw new ProviderError("razorpay bad response");
      }
      return { providerRef: link.id, checkoutUrl: link.short_url };
    },
    verifyWebhook(raw, headers) {
      return Boolean(webhookSecret) && sameHex(headers["x-razorpay-signature"], hmacHex(webhookSecret, raw));
    },
    parseEvent(raw, headers) {
      let body;
      try {
        body = JSON.parse(raw.toString("utf8"));
      } catch {
        throw new ProviderError("bad json", { retryable: false });
      }
      const eventId = text(headers["x-razorpay-event-id"], 100) ?? hash(raw);
      const type = text(body?.event, 80);
      const link = body?.payload?.payment_link?.entity;
      const payment = body?.payload?.payment?.entity;
      const paise = (v) => (Number.isInteger(v) && v % 100 === 0 ? v / 100 : null);
      if (type === "payment_link.paid") {
        return {
          eventId,
          kind: "payment",
          status: "paid",
          purchaseId: text(link?.reference_id, 64),
          providerRef: text(link?.id),
          providerPaymentId: text(payment?.id),
          // The amount actually collected, not the amount asked for.
          amountInr: paise(link?.amount_paid ?? payment?.amount),
          currency: link?.currency ?? payment?.currency ?? "INR",
        };
      }
      if (type === "payment_link.expired" || type === "payment_link.cancelled") {
        return {
          eventId,
          kind: "payment",
          status: "cancelled",
          purchaseId: text(link?.reference_id, 64),
          providerRef: text(link?.id),
        };
      }
      if (type === "payment.failed") {
        // One failed attempt on a checkout that can still be retried or paid by
        // another method, so it never ends the order. The payment's notes carry
        // the purchase id the link was created with.
        return {
          eventId,
          kind: "payment",
          status: "attempt_failed",
          purchaseId: text(payment?.notes?.purchase_id, 64),
          providerPaymentId: text(payment?.id),
          reason: text(payment?.error_code, 80),
        };
      }
      if (type === "refund.processed" || type === "refund.failed") {
        const refund = body?.payload?.refund?.entity;
        return {
          eventId,
          kind: type === "refund.failed" ? "refund_failed" : "refund",
          providerPaymentId: text(refund?.payment_id) ?? text(payment?.id),
          refund: { id: text(refund?.id), paymentId: text(refund?.payment_id), amountInr: paise(refund?.amount) },
        };
      }
      return { eventId, kind: "ignore", detail: type ?? "unknown" };
    },
    async fetchStatus(purchase) {
      if (!purchase.providerRef) return { status: "pending" };
      const link = await call("GET", `/v1/payment_links/${encodeURIComponent(purchase.providerRef)}`);
      if (link.status === "paid") {
        const paid = Array.isArray(link.payments)
          ? link.payments.find((p) => p?.status === "captured") ?? link.payments[0]
          : null;
        return {
          status: "paid",
          paymentId: text(paid?.payment_id),
          amountInr: Number.isInteger(link.amount_paid) && link.amount_paid % 100 === 0 ? link.amount_paid / 100 : null,
        };
      }
      if (link.status === "expired" || link.status === "cancelled") return { status: "cancelled" };
      return { status: "pending" };
    },
    async refund(purchase, refund) {
      if (!purchase.providerPaymentId) throw new ProviderError("payment id unknown", { retryable: false });
      const out = await call(
        "POST",
        `/v1/payments/${encodeURIComponent(purchase.providerPaymentId)}/refund`,
        {
          amount: refund.amountInr * 100,
          speed: "normal",
          receipt: refund.id.slice(0, 40),
          notes: { refund_id: refund.id, purchase_id: purchase.id },
        },
        { "x-refund-idempotency": refund.id },
      );
      if (!text(out?.id)) throw new ProviderError("razorpay bad response");
      return { providerRefundId: out.id, status: out.status === "processed" ? "processed" : "processing" };
    },
  };
}

module.exports = {
  createReferenceProvider,
  createRazorpayProvider,
  ProviderError,
  hmacHex,
};
