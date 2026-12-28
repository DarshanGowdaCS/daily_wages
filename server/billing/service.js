"use strict";
// Billing rules in one place: choosing how a purchase is paid, turning verified
// provider events into state changes, refunds, and what the app and the admin
// console are shown. It owns no storage; both stores expose the same primitives.
//
// Purchase (payment) lifecycle:
//   created -> pending -> processing -> paid -> partially_refunded -> refunded
//                  \-> failed / cancelled   (a verified late payment still settles them)
// Subscription lifecycle is separate: a paid purchase creates a subscription that
// is pending (queued), active, expired, cancelled, revoked or refunded.
const { ProviderError } = require("./providers");
const { StoreNotificationError } = require("../mobile/store-billing");

const OPEN = ["created", "pending", "processing"];
const PAID = ["paid", "partially_refunded", "refunded"];
const STORE_PROVIDERS = ["google_play", "app_store"];

function createBillingService({
  store,
  providers = [],
  storeBilling = null,
  now = Date.now,
  log = () => {},
  externalPlatforms = ["android", "ios", "web", "unknown"],
  production = false,
  pendingPaymentMs = 30 * 60 * 1000,
  reconcileEveryMs = 5000,
}) {
  const byName = new Map(providers.map((p) => [p.name, p]));
  const checked = new Map();
  const event = (name, data) => log(JSON.stringify({ event: name, ...data }));

  // A failed notification must never undo or block a payment decision.
  async function notify(businessId, kind, data, dedupeKey = null) {
    try {
      await store.addNotification?.({ businessId, kind, data, dedupeKey });
    } catch (error) {
      event("notify_failed", { kind, reason: error.message });
    }
  }

  const notifyPaid = (purchase) =>
    notify(
      purchase.businessId,
      "payment_succeeded",
      { planName: purchase.planName, amountInr: purchase.amountInr },
      `paid:${purchase.id}`,
    );

  const expire = () => store.expirePending(now() - pendingPaymentMs);

  // True when the store billing in use can verify purchases for this store.
  const storeReady = (name) =>
    Boolean(storeBilling?.enabled) && (storeBilling.supports ? storeBilling.supports(name) : true);

  // ---- choosing how to pay -------------------------------------------------

  function route(plan, platform) {
    const wanted = plan.billingProvider ?? "default";
    if (STORE_PROVIDERS.includes(wanted)) {
      if (!storeReady(wanted)) return { error: [501, "store_billing_unavailable"] };
      return { store: wanted };
    }
    const gateway = byName.get(wanted === "default" ? defaultGateway() : wanted);
    if (!gateway) return { error: [503, "payments_unavailable"] };
    const area = platform ?? "unknown";
    if (!externalPlatforms.includes(area)) {
      // Selling digital access outside the store on this platform is not allowed
      // by configuration; the only remaining path is the platform's own store.
      const productId = area === "ios" ? plan.appleProductId : plan.googleProductId;
      if (productId && storeReady(area === "ios" ? "app_store" : "google_play")) {
        return { store: area === "ios" ? "app_store" : "google_play" };
      }
      return { error: [409, "payment_method_unavailable"] };
    }
    return { gateway };
  }

  function defaultGateway() {
    return (byName.get("razorpay") ?? [...byName.values()].find((p) => p.name !== "razorpay"))?.name;
  }

  // ---- views ---------------------------------------------------------------

  const iso = (ms) => (ms == null ? null : new Date(ms).toISOString());

  function orderView(p) {
    return {
      orderId: p.id,
      status: p.status,
      provider: p.provider,
      planId: p.planId,
      planName: p.planName,
      amountInr: p.amountInr,
      currency: p.currency,
      checkoutUrl: OPEN.includes(p.status) ? p.checkoutUrl : null,
    };
  }

  // A repeated start request for a store order still says which product to buy.
  async function replayView(p) {
    const view = orderView(p);
    if (!STORE_PROVIDERS.includes(p.provider)) return view;
    const plan = await store.getPlan(p.planId);
    const productId = p.provider === "app_store" ? plan?.appleProductId : plan?.googleProductId;
    return productId ? { ...view, productId } : view;
  }

  function paymentView(p) {
    return {
      id: p.id,
      planId: p.planId,
      planName: p.planName,
      planVersion: p.planVersion,
      amountInr: p.amountInr,
      currency: p.currency,
      status: p.status,
      provider: p.provider,
      refundedAmountInr: p.refundedAmountInr,
      createdAt: iso(p.createdAt),
      settledAt: iso(p.settledAt),
    };
  }

  function subscriptionStatus(s) {
    const t = now();
    if (s.cancelledAt != null) {
      if (s.cancelReason === "refunded") return "refunded";
      return s.cancelReason === "revoked" ? "revoked" : "cancelled";
    }
    if (s.expiresAt <= t) return "expired";
    return s.startsAt > t ? "pending" : "active";
  }

  function isActive(sub) {
    return Boolean(sub) && !sub.cancelled && sub.expiresAt > now();
  }

  async function subscriptionView(businessId) {
    await expire();
    const sub = await store.currentSubscription(businessId);
    const waiting = await store.hasPendingPurchase(businessId);
    let state = "notSubscribed";
    if (isActive(sub)) state = "active";
    else if (waiting) state = "paymentPending";
    else if (sub?.cancelled) state = "cancelled";
    else if (sub) state = "expired";
    const out = { state, autoRenew: false };
    if (sub) {
      out.planId = sub.planId;
      out.planName = sub.planName;
      out.startsAt = iso(sub.startsAt);
      out.expiresAt = iso(sub.expiresAt);
      out.contactsUsed = sub.contacted;
      out.contactsLimit = sub.limit;
      if (state === "active") {
        out.daysRemaining = Math.max(0, Math.ceil((sub.expiresAt - now()) / 86_400_000));
        if (sub.limit != null) out.contactsRemaining = Math.max(0, sub.limit - sub.contacted);
      }
      if (sub.cancelled && sub.cancelReason) out.endReason = sub.cancelReason;
    }
    if (state === "paymentPending") {
      const open = (await store.listPurchases(businessId, { limit: 10 })).find((p) => OPEN.includes(p.status));
      if (open) out.pendingOrderId = open.id;
    }
    return out;
  }

  async function history(businessId) {
    await expire();
    const [purchases, subscriptions] = await Promise.all([
      store.listPurchases(businessId, { limit: 50 }),
      store.listSubscriptions(businessId),
    ]);
    return {
      payments: purchases.map(paymentView),
      subscriptions: subscriptions.map((s) => ({
        id: s.id,
        planName: s.planName,
        status: subscriptionStatus(s),
        startsAt: iso(s.startsAt),
        expiresAt: iso(s.expiresAt),
        contactsUsed: s.contacted,
        contactsLimit: s.limit,
        endReason: s.cancelReason,
      })),
    };
  }

  // ---- starting a purchase -------------------------------------------------

  async function start({ businessId, plan, key, platform }) {
    const chosen = route(plan, platform);
    if (chosen.error) return { status: chosen.error[0], body: { error: chosen.error[1] } };
    const providerName = chosen.store ?? chosen.gateway.name;
    const { purchase, created } = await store.createPurchase({
      businessId,
      plan,
      key,
      provider: providerName,
      platform,
    });
    if (!created) return { status: 200, body: await replayView(purchase) };
    if (chosen.store) {
      const pending = await store.attachProvider(purchase.id, {});
      return {
        status: 201,
        body: {
          ...orderView(pending),
          productId: chosen.store === "app_store" ? plan.appleProductId : plan.googleProductId,
        },
      };
    }
    try {
      const checkout = await chosen.gateway.createCheckout(purchase);
      const pending = await store.attachProvider(purchase.id, checkout);
      return { status: 201, body: orderView(pending) };
    } catch (error) {
      event("checkout_failed", { provider: providerName, reason: error.message });
      await store.transitionPurchase(purchase.id, {
        from: ["created"],
        to: "failed",
        reason: "checkout_failed",
      });
      return { status: 502, body: { error: "payment_unavailable" } };
    }
  }

  // Asks the provider, at most every few seconds per order, for an order whose
  // webhook has not arrived yet.
  async function reconcile(purchase) {
    const provider = byName.get(purchase.provider);
    if (!provider?.fetchStatus || !purchase.providerRef || !OPEN.includes(purchase.status)) {
      return purchase;
    }
    const last = checked.get(purchase.id) ?? 0;
    if (now() - last < reconcileEveryMs) return purchase;
    checked.set(purchase.id, now());
    try {
      const remote = await provider.fetchStatus(purchase);
      if (remote.status === "paid") {
        if (remote.amountInr === purchase.amountInr) {
          const sub = await store.activatePurchase(purchase.id, {
            providerPaymentId: remote.paymentId ?? null,
            actor: "reconcile",
          });
          if (sub) await notifyPaid(purchase);
        } else {
          await store.writeAudit({
            actor: "reconcile",
            action: "payment.amount_mismatch",
            purchaseId: purchase.id,
            businessId: purchase.businessId,
            detail: { expected: purchase.amountInr, got: remote.amountInr ?? null },
          });
        }
      } else if (remote.status === "cancelled") {
        await store.transitionPurchase(purchase.id, {
          from: ["created", "pending"],
          to: "cancelled",
          reason: "provider_expired",
          actor: "reconcile",
        });
      }
    } catch (error) {
      event("reconcile_failed", { provider: provider.name, reason: error.message });
    }
    return (await store.getPurchase(purchase.id)) ?? purchase;
  }

  async function cancelPending(purchase) {
    return store.transitionPurchase(purchase.id, {
      from: ["created", "pending"],
      to: "cancelled",
      reason: "user_cancelled",
      actor: `user:${purchase.businessId}`,
    });
  }

  // ---- provider events -----------------------------------------------------

  async function findPurchase(provider, ev) {
    let purchase = ev.purchaseId ? await store.getPurchase(ev.purchaseId) : null;
    if (!purchase && ev.providerRef) purchase = await store.findPurchaseByProviderRef(provider.name, ev.providerRef);
    if (!purchase && ev.providerPaymentId) {
      purchase = await store.findPurchaseByProviderPayment(provider.name, ev.providerPaymentId);
    }
    if (purchase?.provider && purchase.provider !== provider.name) return null;
    return purchase;
  }

  async function applyPayment(provider, ev, purchase) {
    const actor = `webhook:${provider.name}`;
    if (ev.providerRef && purchase.providerRef && ev.providerRef !== purchase.providerRef) {
      return { outcome: "rejected", status: 400, body: { error: "order mismatch" }, detail: "provider_ref" };
    }
    if (ev.status === "paid") {
      if (PAID.includes(purchase.status)) return { outcome: "ignored", status: 200, body: { ok: true } };
      if ((ev.currency ?? "INR") !== purchase.currency || ev.amountInr !== purchase.amountInr) {
        await store.writeAudit({
          actor,
          action: "payment.amount_mismatch",
          purchaseId: purchase.id,
          businessId: purchase.businessId,
          detail: { expected: purchase.amountInr, got: ev.amountInr ?? null },
        });
        return { outcome: "rejected", status: 400, body: { error: "amount" }, detail: "amount" };
      }
      // Only a verified, correctly priced payment event reaches this point. A
      // confirmed payment settles even an order that timed out locally.
      const sub = await store.activatePurchase(purchase.id, {
        providerPaymentId: ev.providerPaymentId ?? null,
        actor,
      });
      if (!sub) {
        const again = await store.getPurchase(purchase.id);
        if (again && PAID.includes(again.status)) return { outcome: "ignored", status: 200, body: { ok: true } };
        return { outcome: "rejected", status: 409, body: { error: "payment_reused" }, detail: "payment_reused" };
      }
      event("subscription", { business: purchase.businessId, plan: purchase.planId, via: provider.name });
      await notifyPaid(purchase);
      return { outcome: "applied", status: 200, body: { ok: true } };
    }
    if (ev.status === "attempt_failed") {
      // The customer can retry on the same checkout page, so the order stays open.
      if (!OPEN.includes(purchase.status)) return { outcome: "ignored", status: 200, body: { ok: true } };
      await store.writeAudit({
        actor,
        action: "payment.attempt_failed",
        purchaseId: purchase.id,
        businessId: purchase.businessId,
        detail: { paymentId: ev.providerPaymentId ?? null, reason: ev.reason ?? null },
      });
      await notify(
        purchase.businessId,
        "payment_failed",
        { planName: purchase.planName, amountInr: purchase.amountInr, retry: true },
        `attempt:${purchase.id}:${ev.providerPaymentId ?? ev.eventId}`,
      );
      return { outcome: "applied", status: 200, body: { ok: true } };
    }
    if (ev.status === "failed" || ev.status === "cancelled") {
      const moved = await store.transitionPurchase(purchase.id, {
        from: OPEN,
        to: ev.status,
        reason: "provider_event",
        actor,
      });
      if (moved && ev.status === "failed") {
        await notify(
          purchase.businessId,
          "payment_failed",
          { planName: purchase.planName, amountInr: purchase.amountInr, retry: false },
          `failed:${purchase.id}`,
        );
      }
      return { outcome: moved ? "applied" : "ignored", status: 200, body: { ok: true } };
    }
    if (ev.status === "processing") {
      const moved = await store.transitionPurchase(purchase.id, {
        from: ["created", "pending"],
        to: "processing",
        reason: "provider_event",
        actor,
      });
      return { outcome: moved ? "applied" : "ignored", status: 200, body: { ok: true } };
    }
    return { outcome: "rejected", status: 400, body: { error: "status" }, detail: "status" };
  }

  async function applyRefund(provider, ev, purchase) {
    const actor = `webhook:${provider.name}`;
    // A refund can arrive before the payment it refunds; ask the provider to retry.
    if (!PAID.includes(purchase.status)) {
      return { outcome: "deferred", status: 409, body: { error: "out_of_order" }, detail: "payment_not_settled" };
    }
    const amount = ev.refund?.amountInr;
    if (!Number.isInteger(amount) || amount < 1 || amount > purchase.amountInr - purchase.refundedAmountInr) {
      const known = (await store.listRefunds(purchase.id)).find((r) => r.providerRefundId === ev.refund?.id);
      if (!known) return { outcome: "rejected", status: 400, body: { error: "amount" }, detail: "refund_amount" };
    }
    const done = await store.settleRefund({
      purchaseId: purchase.id,
      providerRefundId: ev.refund?.id ?? ev.eventId,
      amountInr: amount,
      actor,
    });
    if (!done) return { outcome: "rejected", status: 409, body: { error: "refund_rejected" }, detail: "refund" };
    if (done.revoked) event("subscription_revoked", { business: purchase.businessId, reason: "refunded" });
    if (!done.duplicate) {
      await notify(
        purchase.businessId,
        "payment_refunded",
        { planName: purchase.planName, amountInr: amount, ended: Boolean(done.revoked) },
        `refund:${ev.refund?.id ?? ev.eventId}`,
      );
    }
    return { outcome: done.duplicate ? "ignored" : "applied", status: 200, body: { ok: true } };
  }

  // The provider could not complete a refund: mark it failed so an administrator
  // sees it in the refunds list, and keep the payment as it was.
  async function applyRefundFailed(provider, ev, purchase) {
    const actor = `webhook:${provider.name}`;
    const known = (await store.listRefunds(purchase.id)).find((r) => r.providerRefundId === ev.refund?.id);
    if (known && known.status !== "processed") await store.updateRefund(known.id, { status: "failed" });
    await store.writeAudit({
      actor,
      action: "refund.failed",
      purchaseId: purchase.id,
      businessId: purchase.businessId,
      detail: { providerRefundId: ev.refund?.id ?? null, amountInr: ev.refund?.amountInr ?? null, tracked: Boolean(known) },
    });
    event("refund_failed", { purchase: purchase.id });
    return { outcome: "applied", status: 200, body: { ok: true } };
  }

  async function handleWebhook(providerName, raw, headers) {
    const provider = byName.get(providerName);
    if (!provider) return { status: 404, body: { error: "not found" } };
    if (!provider.verifyWebhook(raw, headers)) return { status: 401, body: { error: "bad signature" } };
    let ev;
    try {
      ev = provider.parseEvent(raw, headers);
    } catch (error) {
      if (error instanceof ProviderError) return { status: 400, body: { error: error.message } };
      throw error;
    }
    if (ev.kind === "ignore") return { status: 200, body: { ok: true, ignored: true } };
    const begun = await store.beginPaymentEvent({
      provider: provider.name,
      eventId: ev.eventId,
      type: `${ev.kind}${ev.status ? `.${ev.status}` : ""}`,
      purchaseId: ev.purchaseId ?? null,
    });
    if (begun.state === "duplicate") return { status: 200, body: { ok: true, duplicate: true } };
    let result;
    try {
      await expire();
      const purchase = await findPurchase(provider, ev);
      if (!purchase) {
        result = { outcome: "rejected", status: 404, body: { error: "not found" }, detail: "unknown_order" };
      } else {
        result =
          ev.kind === "refund"
            ? await applyRefund(provider, ev, purchase)
            : ev.kind === "refund_failed"
              ? await applyRefundFailed(provider, ev, purchase)
              : await applyPayment(provider, ev, purchase);
        result.purchaseId = purchase.id;
      }
    } catch (error) {
      event("webhook_error", { provider: provider.name, reason: error.message });
      await store
        .finishPaymentEvent({ provider: provider.name, eventId: ev.eventId, outcome: "error", detail: error.message })
        .catch(() => {});
      return { status: 500, body: { error: "retry" } };
    }
    await store.finishPaymentEvent({
      provider: provider.name,
      eventId: ev.eventId,
      outcome: result.outcome,
      detail: result.detail ?? null,
      purchaseId: result.purchaseId ?? null,
    });
    return { status: result.status, body: result.body };
  }

  // ---- store notifications (a store takes a purchase back) ------------------

  const storeFor = (platform) =>
    storeBilling?.enabled ? (storeBilling.for ? storeBilling.for(platform) : storeBilling.supports?.(platform) === false ? null : storeBilling) : null;

  // The store, not the user, decided to refund or revoke: end the plan it paid for.
  async function handleStoreNotification(platform, raw, ctx = {}) {
    const verifier = storeFor(platform);
    if (!verifier?.parseNotification) return { status: 404, body: { error: "not found" } };
    let ev;
    try {
      ev = await verifier.parseNotification(raw, ctx);
    } catch (error) {
      if (error instanceof StoreNotificationError) return { status: error.status, body: { error: error.message } };
      throw error;
    }
    if (ev.kind !== "refund") return { status: 200, body: { ok: true, ignored: true } };
    const begun = await store.beginPaymentEvent({
      provider: platform,
      eventId: ev.eventId,
      type: "store.refund",
      purchaseId: null,
    });
    if (begun.state === "duplicate") return { status: 200, body: { ok: true, duplicate: true } };
    let result;
    try {
      const purchase = await store.findPurchaseByStoreTransaction(ev.transactionId);
      if (!purchase || purchase.provider !== platform) {
        // Not a purchase made through Zludo, or one never confirmed: nothing to take back.
        result = { outcome: "ignored", status: 200, body: { ok: true }, detail: "unknown_transaction" };
      } else if (purchase.amountInr - purchase.refundedAmountInr <= 0) {
        result = { outcome: "ignored", status: 200, body: { ok: true }, purchaseId: purchase.id };
      } else {
        result = await applyRefund(
          { name: platform },
          {
            eventId: ev.eventId,
            refund: { id: `store:${ev.transactionId}`, amountInr: purchase.amountInr - purchase.refundedAmountInr },
          },
          purchase,
        );
        result.purchaseId = purchase.id;
      }
    } catch (error) {
      event("webhook_error", { provider: platform, reason: error.message });
      await store
        .finishPaymentEvent({ provider: platform, eventId: ev.eventId, outcome: "error", detail: error.message })
        .catch(() => {});
      return { status: 500, body: { error: "retry" } };
    }
    await store.finishPaymentEvent({
      provider: platform,
      eventId: ev.eventId,
      outcome: result.outcome,
      detail: result.detail ?? null,
      purchaseId: result.purchaseId ?? null,
    });
    return { status: result.status, body: result.body };
  }

  // ---- refunds and revocation (administrators) -----------------------------

  async function requestRefund({ purchaseId, amountInr = null, reason = null, adminId }) {
    const purchase = await store.getPurchase(purchaseId);
    if (!purchase) return { status: 404, body: { error: "not_found" } };
    const made = await store.createRefund({ purchaseId, amountInr, reason, requestedBy: adminId });
    if (made.error === "not_refundable") return { status: 409, body: { error: "not_refundable" } };
    if (made.error) return { status: 400, body: { error: made.error } };
    const refund = made.refund;
    const provider = byName.get(purchase.provider);
    if (!provider?.refund || !purchase.providerPaymentId) {
      // No automatic refund path (store purchase or unknown payment id): the refund is
      // recorded and must be completed in the provider's console.
      return { status: 202, body: { refund, manual: true } };
    }
    try {
      const out = await provider.refund(purchase, refund);
      await store.updateRefund(refund.id, { status: "processing", providerRefundId: out.providerRefundId });
      if (out.status === "processed") {
        await store.settleRefund({
          purchaseId,
          providerRefundId: out.providerRefundId,
          amountInr: refund.amountInr,
          refundId: refund.id,
          actor: `admin:${adminId}`,
        });
      }
      return { status: 202, body: { refund: { ...refund, status: out.status, providerRefundId: out.providerRefundId } } };
    } catch (error) {
      await store.updateRefund(refund.id, { status: "failed" });
      await store.writeAudit({
        actor: `admin:${adminId}`,
        action: "refund.failed",
        purchaseId,
        businessId: purchase.businessId,
        detail: { reason: error.message },
      });
      return { status: 502, body: { error: "provider_failed" } };
    }
  }

  async function revokeSubscription({ subscriptionId, reason, adminId }) {
    const done = await store.revokeSubscription(subscriptionId, { reason: "revoked", actor: `admin:${adminId}`, note: reason });
    if (done) await notify(done.businessId, "subscription_revoked", { planName: done.planName }, `revoked:${subscriptionId}`);
    return done ? { status: 200, body: { ok: true } } : { status: 404, body: { error: "not_found" } };
  }

  // ---- restoring a store purchase -----------------------------------------

  async function restore({ businessId, platform, productId, token }) {
    if (!storeReady(platform)) return { status: 501, body: { error: "store_billing_unavailable" } };
    let verdict;
    try {
      verdict = await storeBilling.verify({ platform, productId, token });
    } catch {
      return { status: 502, body: { error: "store_unavailable" } };
    }
    if (verdict?.ok !== true || typeof verdict.transactionId !== "string" || !verdict.transactionId) {
      return { status: 402, body: { error: "receipt_invalid" } };
    }
    const known = await store.findPurchaseByStoreTransaction(verdict.transactionId);
    if (known) {
      if (known.businessId !== businessId) return { status: 409, body: { error: "belongs_to_another_account" } };
      return { status: 200, body: { restored: false, subscription: await subscriptionView(businessId) } };
    }
    await expire();
    let target = null;
    for (const p of await store.listPurchases(businessId, { limit: 20 })) {
      if (p.provider !== platform || !OPEN.includes(p.status)) continue;
      const plan = await store.getPlan(p.planId);
      const id = platform === "app_store" ? plan?.appleProductId : plan?.googleProductId;
      if (id === productId) {
        target = p;
        break;
      }
    }
    if (!target) return { status: 404, body: { error: "nothing_to_restore" } };
    const sub = await store.activatePurchase(target.id, {
      storeTransactionId: verdict.transactionId,
      actor: `restore:${platform}`,
    });
    if (!sub) return { status: 409, body: { error: "already_used" } };
    event("subscription", { business: businessId, plan: target.planId, via: platform });
    await notifyPaid(target);
    return { status: 200, body: { restored: true, subscription: await subscriptionView(businessId) } };
  }

  // ---- in-app notifications --------------------------------------------------

  const REMIND_DAYS = 3;
  const EXPIRED_WINDOW_DAYS = 14;
  const DAY = 24 * 60 * 60 * 1000;

  // Reminders are created when the inbox is read, once per subscription. Nothing is
  // pushed to the device: the app learns of them the next time it opens.
  async function remind(businessId) {
    const t = now();
    const current = await store.currentSubscription(businessId);
    if (current && isActive(current)) {
      const left = current.expiresAt - t;
      if (left <= REMIND_DAYS * DAY) {
        await notify(
          businessId,
          "subscription_expiring",
          { planName: current.planName, expiresAt: iso(current.expiresAt) },
          `expiring:${current.id}`,
        );
      }
      return;
    }
    const last = (await store.listSubscriptions(businessId)).find((s) => s.cancelledAt == null);
    if (!last) return;
    const over = t - last.expiresAt;
    if (over >= 0 && over <= EXPIRED_WINDOW_DAYS * DAY) {
      await notify(
        businessId,
        "subscription_expired",
        { planName: last.planName, expiresAt: iso(last.expiresAt) },
        `expired:${last.id}`,
      );
    }
  }

  async function inbox(businessId) {
    await remind(businessId);
    const rows = await store.listNotifications(businessId, { limit: 50 });
    return {
      unread: rows.filter((n) => n.readAt == null).length,
      notifications: rows.map((n) => ({
        id: n.id,
        kind: n.kind,
        data: n.data,
        createdAt: new Date(n.createdAt).toISOString(),
        read: n.readAt != null,
      })),
    };
  }

  const markRead = (businessId, ids) => store.markNotificationsRead(businessId, ids);

  return {
    providers: byName,
    isActive,
    notifyPaid,
    inbox,
    markRead,
    expire,
    start,
    reconcile,
    cancelPending,
    orderView,
    replayView,
    paymentView,
    subscriptionStatus,
    subscriptionView,
    history,
    handleWebhook,
    handleStoreNotification,
    requestRefund,
    revokeSubscription,
    restore,
  };
}

module.exports = { createBillingService, OPEN, PAID };
