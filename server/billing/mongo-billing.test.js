"use strict";
// Runs only when ZLUDO_TEST_MONGODB_URI points at a throwaway MongoDB database.
const { test } = require("node:test");
const assert = require("node:assert/strict");
const crypto = require("node:crypto");
const { createMongoStore } = require("../mobile/store-mongo");
const { createBillingService } = require("./service");
const { createRazorpayProvider } = require("./providers");
const { openTestDatabase, testUri } = require("../mongo/test-support");

test(
  "mongo billing: notifications, failed attempts and failed refunds",
  { skip: !testUri },
  async (t) => {
    const database = await openTestDatabase();
    const { client, db } = database;
    const tag = crypto.randomBytes(4).toString("hex");
    const biz = `biz-${tag}`;
    const other = `biz-other-${tag}`;
    let clock = Date.now();
    const store = createMongoStore({ client, db, now: () => clock });
    const provider = createRazorpayProvider({
      keyId: "rzp_test_k",
      keySecret: "s",
      webhookSecret: "whsec",
      fetch: async () => ({ ok: true, json: async () => ({ id: `plink_${tag}`, short_url: "https://rzp.io/i/x" }) }),
    });
    const billing = createBillingService({ store, providers: [provider], now: () => clock });
    t.after(async () => {
      const subs = await db.collection("subscriptions").find({ business_id: { $in: [biz, other] } }).toArray();
      await db.collection("contact_events").deleteMany({ subscription_id: { $in: subs.map((x) => x._id) } });
      for (const name of ["subscriptions", "purchases", "refunds", "notifications", "billing_audit_logs"]) {
        await db.collection(name).deleteMany({ business_id: { $in: [biz, other] } }).catch(() => {});
      }
      await db.collection("payment_events").deleteMany({ event_id: new RegExp(`${tag}$`) });
      await database.close();
    });

    // Dedupe key: stored once per business, but separately for another business.
    const add = (businessId, dedupeKey) =>
      store.addNotification({ businessId, kind: "subscription_expiring", dedupeKey, data: { planName: "X" } });
    assert.ok(await add(biz, `k-${tag}`));
    assert.equal(await add(biz, `k-${tag}`), null);
    assert.ok(await add(other, `k-${tag}`));
    assert.ok(await store.addNotification({ businessId: biz, kind: "payment_failed", data: {} }));
    assert.ok(await store.addNotification({ businessId: biz, kind: "payment_failed", data: {} }));
    assert.equal((await store.listNotifications(biz)).length, 3);
    assert.equal((await store.listNotifications(other)).length, 1);

    const first = (await store.listNotifications(biz))[0];
    assert.equal(await store.markNotificationsRead(biz, [first.id]), 1);
    assert.equal(await store.markNotificationsRead(other, [first.id]), 0, "another business cannot read it");
    assert.equal(await store.markNotificationsRead(biz, null), 2);
    assert.equal((await billing.inbox(biz)).unread, 0);

    // A real purchase: a failed attempt keeps it open, the payment activates it.
    const plan = { id: `plan-${tag}`, name: "Monthly", priceInr: 199, durationDays: 30, contactLimit: null, version: 1 };
    const { purchase } = await store.createPurchase({ businessId: biz, plan, key: `key-${tag}-12345`, provider: "razorpay" });
    const sign = (raw) => crypto.createHmac("sha256", "whsec").update(raw).digest("hex");
    const hook = (event, id) => {
      const raw = Buffer.from(JSON.stringify(event));
      return billing.handleWebhook("razorpay", raw, {
        "x-razorpay-signature": sign(raw),
        "x-razorpay-event-id": `${id}-${tag}`,
      });
    };
    const failedAttempt = {
      event: "payment.failed",
      payload: { payment: { entity: { id: `pay_${tag}`, notes: { purchase_id: purchase.id }, error_code: "E" } } },
    };
    assert.equal((await hook(failedAttempt, "f1")).status, 200);
    assert.equal((await store.getPurchase(purchase.id)).status, "created");

    const paid = {
      event: "payment_link.paid",
      payload: {
        payment_link: { entity: { id: `plink_${tag}`, reference_id: purchase.id, amount_paid: 19900, currency: "INR" } },
        payment: { entity: { id: `pay_${tag}`, amount: 19900 } },
      },
    };
    assert.equal((await hook(paid, "p1")).status, 200);
    assert.equal((await store.getPurchase(purchase.id)).status, "paid");
    const kinds = (await store.listNotifications(biz)).map((n) => n.kind);
    assert.ok(kinds.includes("payment_succeeded"));
    assert.equal(kinds.filter((k) => k === "payment_failed").length, 3, "2 manual + 1 attempt");

    // Expiry reminder is created once per subscription.
    clock += 28 * 86_400_000;
    await billing.inbox(biz);
    await billing.inbox(biz);
    const reminders = (await store.listNotifications(biz)).filter((n) => n.kind === "subscription_expiring");
    assert.equal(reminders.length, 2, "the manual one plus one reminder");

    // A failed refund is marked failed; the payment and access are untouched.
    const made = await store.createRefund({ purchaseId: purchase.id, amountInr: 100, requestedBy: "admin-1" });
    await store.updateRefund(made.refund.id, { status: "processing", providerRefundId: `rfnd_${tag}` });
    const refundFailed = {
      event: "refund.failed",
      payload: { refund: { entity: { id: `rfnd_${tag}`, payment_id: `pay_${tag}`, amount: 10000 } } },
    };
    assert.equal((await hook(refundFailed, "r1")).status, 200);
    assert.equal((await hook(refundFailed, "r1")).body.duplicate, true);
    assert.equal((await store.listRefunds(purchase.id))[0].status, "failed");
    assert.equal((await store.getPurchase(purchase.id)).status, "paid");
    const audit = await db.collection("billing_audit_logs").find({ purchase_id: purchase.id, action: "refund.failed" }).toArray();
    assert.equal(audit.length, 1);
  },
);
