'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const { createServer } = require('./server.js');

const SECRET = 'test-secret';
const workers = [
  { id: 1, name: 'Ravi', skills: ['electrician'], lat: 12.97, lng: 77.59, phone: '+910000000001' },
  { id: 2, name: 'Quiet', skills: ['electrician'], lat: 12.97, lng: 77.59, phone: '+910000000002', allowContact: false },
  { id: 3, name: 'Third', skills: ['electrician'], lat: 12.97, lng: 77.59, phone: '+910000000003' },
];

async function start(options = {}) {
  const clock = { t: Date.parse('2026-01-01T10:00:00Z') };
  const app = createServer({ workers, paymentWebhookSecret: SECRET, now: () => clock.t, ...options });
  await new Promise((r) => app.server.listen(0, '127.0.0.1', r));
  const base = `http://127.0.0.1:${app.server.address().port}`;
  const call = async (method, path, { token, body, headers = {}, raw } = {}) => {
    const res = await fetch(base + path, {
      method,
      headers: { ...(token ? { Authorization: `Bearer ${token}` } : {}), ...headers },
      body: raw ?? (body === undefined ? undefined : JSON.stringify(body)),
    });
    const text = await res.text();
    return { status: res.status, body: text ? JSON.parse(text) : undefined };
  };
  const webhook = (event, secret = SECRET) => {
    const raw = JSON.stringify(event);
    const signature = crypto.createHmac('sha256', secret).update(raw).digest('hex');
    return call('POST', '/webhooks/payment', { raw, headers: { 'x-signature': signature } });
  };
  const buy = (token, planId, key = `key-${Math.random()}-padding`) =>
    call('POST', '/subscription/purchases', { token, body: { planId }, headers: { 'Idempotency-Key': key } });
  return { app, clock, call, webhook, buy, close: () => app.server.close() };
}

test('dev tokens are refused when disabled, so nobody can self-grant a plan', async (t) => {
  const s = await start({ allowDevTokens: false });
  t.after(s.close);
  assert.equal((await s.call('GET', '/subscription', { token: 'business:b1:subscribed' })).status, 401);
  assert.equal((await s.call('POST', '/workers/1/contact', { token: 'business:b1:subscribed' })).status, 401);
});

test('plans are served to businesses only', async (t) => {
  const s = await start();
  t.after(s.close);
  const ok = await s.call('GET', '/subscription/plans', { token: 'business:b1' });
  assert.equal(ok.status, 200);
  assert.ok(ok.body.plans.length >= 1);
  assert.equal((await s.call('GET', '/subscription/plans', { token: 'worker:1' })).status, 403);
  assert.equal((await s.call('GET', '/subscription/plans')).status, 401);
});

test('a payment started in the app does not activate anything', async (t) => {
  const s = await start();
  t.after(s.close);
  const order = await s.buy('business:b1', 'monthly');
  assert.equal(order.status, 201);
  assert.match(order.body.checkoutUrl, /^https:/);

  const state = await s.call('GET', '/subscription', { token: 'business:b1' });
  assert.equal(state.body.state, 'paymentPending');
  const status = await s.call('GET', `/subscription/purchases/${order.body.orderId}`, { token: 'business:b1' });
  assert.equal(status.body.status, 'pending');
  const contact = await s.call('POST', '/workers/1/contact', { token: 'business:b1' });
  assert.equal(contact.status, 402);
});

test('webhooks need a valid signature', async (t) => {
  const s = await start();
  t.after(s.close);
  const order = await s.buy('business:b1', 'monthly');
  const event = { orderId: order.body.orderId, status: 'paid', amountInr: 199 };

  assert.equal((await s.call('POST', '/webhooks/payment', { body: event })).status, 401);
  assert.equal((await s.webhook(event, 'wrong-secret')).status, 401);
  assert.equal((await s.call('GET', '/subscription', { token: 'business:b1' })).body.state, 'paymentPending');
});

test('a webhook without a configured secret is refused', async (t) => {
  const s = await start({ paymentWebhookSecret: undefined });
  t.after(s.close);
  const res = await s.call('POST', '/webhooks/payment', { raw: '{}', headers: { 'x-signature': 'aa' } });
  assert.equal(res.status, 401);
});

test('a verified payment activates the plan and unlocks the number', async (t) => {
  const s = await start();
  t.after(s.close);
  const order = await s.buy('business:b1', 'monthly');
  const event = { orderId: order.body.orderId, status: 'paid', amountInr: 199 };
  assert.equal((await s.webhook(event)).status, 200);

  const state = await s.call('GET', '/subscription', { token: 'business:b1' });
  assert.equal(state.body.state, 'active');
  assert.equal(state.body.planName, 'Monthly');
  assert.equal(state.body.expiresAt, '2026-01-31T10:00:00.000Z');
  const status = await s.call('GET', `/subscription/purchases/${order.body.orderId}`, { token: 'business:b1' });
  assert.equal(status.body.status, 'paid');

  const contact = await s.call('POST', '/workers/1/contact', { token: 'business:b1' });
  assert.equal(contact.status, 200);
  assert.equal(contact.body.phoneNumber, '+910000000001');

  // Delivering the same event again changes nothing.
  assert.equal((await s.webhook(event)).status, 200);
  assert.equal((await s.call('GET', '/subscription', { token: 'business:b1' })).body.expiresAt,
    '2026-01-31T10:00:00.000Z');
});

test('a wrong amount is not accepted as payment', async (t) => {
  const s = await start();
  t.after(s.close);
  const order = await s.buy('business:b1', 'yearly');
  const res = await s.webhook({ orderId: order.body.orderId, status: 'paid', amountInr: 1 });
  assert.equal(res.status, 400);
  assert.equal((await s.call('GET', '/subscription', { token: 'business:b1' })).body.state, 'paymentPending');
});

test('failed and cancelled payments end the purchase without a plan', async (t) => {
  const s = await start();
  t.after(s.close);
  const a = await s.buy('business:b1', 'monthly');
  await s.webhook({ orderId: a.body.orderId, status: 'failed' });
  assert.equal(
    (await s.call('GET', `/subscription/purchases/${a.body.orderId}`, { token: 'business:b1' })).body.status,
    'failed',
  );
  assert.equal((await s.call('GET', '/subscription', { token: 'business:b1' })).body.state, 'notSubscribed');
});

test('purchases are private to their business and idempotent', async (t) => {
  const s = await start();
  t.after(s.close);
  const first = await s.buy('business:b1', 'monthly', 'same-key-12345');
  const again = await s.buy('business:b1', 'monthly', 'same-key-12345');
  assert.equal(again.body.orderId, first.body.orderId);
  assert.equal(
    (await s.call('GET', `/subscription/purchases/${first.body.orderId}`, { token: 'business:b2' })).status,
    404,
  );
  assert.equal((await s.buy('business:b1', 'gold')).status, 400);
  assert.equal(
    (await s.call('POST', '/subscription/purchases', { token: 'business:b1', body: { planId: 'monthly' } })).status,
    400,
  );
});

test('renewing while active extends from the current end', async (t) => {
  const s = await start();
  t.after(s.close);
  for (const [plan, amount] of [['monthly', 199], ['monthly', 199]]) {
    const order = await s.buy('business:b1', plan);
    await s.webhook({ orderId: order.body.orderId, status: 'paid', amountInr: amount });
  }
  const state = await s.call('GET', '/subscription', { token: 'business:b1' });
  assert.equal(state.body.expiresAt, '2026-03-02T10:00:00.000Z');
});

test('access ends at the expiry and renewing starts fresh', async (t) => {
  const s = await start();
  t.after(s.close);
  const order = await s.buy('business:b1', 'monthly');
  await s.webhook({ orderId: order.body.orderId, status: 'paid', amountInr: 199 });
  s.clock.t += 31 * 24 * 60 * 60 * 1000;

  assert.equal((await s.call('GET', '/subscription', { token: 'business:b1' })).body.state, 'expired');
  assert.equal((await s.call('POST', '/workers/1/contact', { token: 'business:b1' })).status, 402);

  const next = await s.buy('business:b1', 'monthly');
  await s.webhook({ orderId: next.body.orderId, status: 'paid', amountInr: 199 });
  assert.equal((await s.call('POST', '/workers/1/contact', { token: 'business:b1' })).status, 200);
});

test('subscription alone does not release a number the worker keeps private', async (t) => {
  const s = await start();
  t.after(s.close);
  const res = await s.call('POST', '/workers/2/contact', { token: 'business:b1:subscribed' });
  assert.equal(res.status, 403);
  assert.equal(res.body.phoneNumber, undefined);
});

test('without a plan, worker ids cannot be probed', async (t) => {
  const s = await start();
  t.after(s.close);
  const real = await s.call('POST', '/workers/1/contact', { token: 'business:b1' });
  const missing = await s.call('POST', '/workers/999/contact', { token: 'business:b1' });
  assert.equal(real.status, 402);
  assert.equal(missing.status, 402);
  assert.equal((await s.call('POST', '/workers/1/contact', { token: 'worker:1' })).status, 403);
});

test('a contact limit applies per plan and repeat contacts are free', async (t) => {
  const plans = [{ id: 'few', name: 'Few', priceInr: 99, durationDays: 30, contactLimit: 1, benefits: [] }];
  const s = await start({ plans });
  t.after(s.close);
  const order = await s.buy('business:b1', 'few');
  await s.webhook({ orderId: order.body.orderId, status: 'paid', amountInr: 99 });

  assert.equal((await s.call('GET', '/subscription', { token: 'business:b1' })).body.contactsRemaining, 1);
  assert.equal((await s.call('POST', '/workers/1/contact', { token: 'business:b1' })).status, 200);
  assert.equal((await s.call('POST', '/workers/1/contact', { token: 'business:b1' })).status, 200);
  const over = await s.call('POST', '/workers/3/contact', { token: 'business:b1' });
  assert.equal(over.status, 402);
  assert.equal(over.body.error, 'limit_reached');
  assert.equal((await s.call('GET', '/subscription', { token: 'business:b1' })).body.contactsRemaining, 0);
});

test('contact requests are rate limited and phones are never logged', async (t) => {
  const lines = [];
  const s = await start({ contactRateLimit: 2, log: (l) => lines.push(l) });
  t.after(s.close);
  const token = 'business:b1:subscribed';
  assert.equal((await s.call('POST', '/workers/1/contact', { token })).status, 200);
  assert.equal((await s.call('POST', '/workers/1/contact', { token })).status, 200);
  assert.equal((await s.call('POST', '/workers/1/contact', { token })).status, 429);
  assert.ok(lines.length > 0);
  assert.ok(lines.every((l) => !l.includes('+91')));
});

const receipt = { platform: 'google_play', productId: 'zludo_monthly', token: 'tok-123' };

test('store receipts are refused while no store billing is configured', async (t) => {
  const s = await start();
  t.after(s.close);
  const order = await s.buy('business:b1', 'monthly');
  const path = `/subscription/purchases/${order.body.orderId}/store-receipt`;
  const r = await s.call('POST', path, { token: 'business:b1', body: receipt });
  assert.equal(r.status, 501);
  assert.equal(r.body.error, 'store_billing_unavailable');
  assert.equal((await s.call('GET', '/subscription', { token: 'business:b1' })).body.state, 'paymentPending');
  assert.equal((await s.call('POST', path, { body: receipt })).status, 401);
  assert.equal((await s.call('POST', path, { token: 'worker:1', body: receipt })).status, 403);
});

test('a store receipt activates a plan only when the store confirms it, once', async (t) => {
  const seen = [];
  let verdict = { ok: true, transactionId: 'GPA.1' };
  const storeBilling = {
    enabled: true,
    async verify(input) {
      seen.push(input);
      if (verdict instanceof Error) throw verdict;
      return verdict;
    },
  };
  const s = await start({ storeBilling });
  t.after(s.close);
  const a = await s.buy('business:b1', 'monthly');
  const b = await s.buy('business:b2', 'monthly');
  const pathA = `/subscription/purchases/${a.body.orderId}/store-receipt`;
  const pathB = `/subscription/purchases/${b.body.orderId}/store-receipt`;

  assert.equal((await s.call('POST', pathA, { token: 'business:b1', body: { platform: 'x', productId: 'p', token: 't' } })).status, 400);
  assert.equal((await s.call('POST', pathA, { token: 'business:b2', body: receipt })).status, 404);

  verdict = { ok: false, reason: 'invalid' };
  assert.equal((await s.call('POST', pathA, { token: 'business:b1', body: receipt })).status, 402);
  verdict = { ok: true };
  assert.equal((await s.call('POST', pathA, { token: 'business:b1', body: receipt })).status, 402);
  verdict = new Error('store down');
  assert.equal((await s.call('POST', pathA, { token: 'business:b1', body: receipt })).status, 502);
  assert.equal((await s.call('GET', '/subscription', { token: 'business:b1' })).body.state, 'paymentPending');

  verdict = { ok: true, transactionId: 'GPA.1' };
  const ok = await s.call('POST', pathA, { token: 'business:b1', body: receipt });
  assert.equal(ok.status, 200);
  assert.equal(seen.at(-1).planId, 'monthly');
  assert.equal((await s.call('GET', '/subscription', { token: 'business:b1' })).body.state, 'active');
  // The same purchase cannot be settled twice.
  assert.equal((await s.call('POST', pathA, { token: 'business:b1', body: receipt })).status, 409);
  // The same store transaction cannot pay for another purchase.
  assert.equal((await s.call('POST', pathB, { token: 'business:b2', body: receipt })).status, 409);
  assert.equal((await s.call('GET', '/subscription', { token: 'business:b2' })).body.state, 'paymentPending');
});

// ---- payment lifecycle ---------------------------------------------------------------

const { createRazorpayProvider } = require('./billing/providers');
const pay = (s, token, planId, amount) =>
  s.buy(token, planId).then(async (order) => {
    await s.webhook({ orderId: order.body.orderId, status: 'paid', amountInr: amount, paymentId: `pay-${order.body.orderId}` });
    return order.body.orderId;
  });
const state = async (s, token) => (await s.call('GET', '/subscription', { token })).body;

test('a webhook delivered twice, or replayed with the same event id, is applied once', async (t) => {
  const s = await start();
  t.after(s.close);
  const order = await s.buy('business:b1', 'monthly');
  const event = { eventId: 'evt-1', orderId: order.body.orderId, status: 'paid', amountInr: 199 };
  assert.equal((await s.webhook(event)).body.duplicate, undefined);
  const again = await s.webhook(event);
  assert.equal(again.status, 200);
  assert.equal(again.body.duplicate, true);
  assert.equal((await state(s, 'business:b1')).expiresAt, '2026-01-31T10:00:00.000Z');
});

test('two different events for one order never pay it twice', async (t) => {
  const s = await start();
  t.after(s.close);
  const order = await s.buy('business:b1', 'monthly');
  const base = { orderId: order.body.orderId, status: 'paid', amountInr: 199 };
  await s.webhook({ ...base, eventId: 'a' });
  await s.webhook({ ...base, eventId: 'b' });
  assert.equal((await state(s, 'business:b1')).expiresAt, '2026-01-31T10:00:00.000Z');
  const history = await s.call('GET', '/subscription/history', { token: 'business:b1' });
  assert.equal(history.body.subscriptions.length, 1);
});

test('a payment confirmed after the order timed out still settles', async (t) => {
  const s = await start();
  t.after(s.close);
  const order = await s.buy('business:b1', 'monthly');
  s.clock.t += 3 * 60 * 60 * 1000;
  assert.equal((await state(s, 'business:b1')).state, 'notSubscribed');
  assert.equal((await s.webhook({ orderId: order.body.orderId, status: 'paid', amountInr: 199 })).status, 200);
  assert.equal((await state(s, 'business:b1')).state, 'active');
});

test('a payment confirmed after the customer cancelled still settles', async (t) => {
  const s = await start();
  t.after(s.close);
  const order = await s.buy('business:b1', 'monthly');
  const cancelled = await s.call('POST', `/subscription/purchases/${order.body.orderId}/cancel`, { token: 'business:b1' });
  assert.equal(cancelled.body.status, 'cancelled');
  assert.equal((await s.call('POST', `/subscription/purchases/${order.body.orderId}/cancel`, { token: 'business:b1' })).status, 409);
  await s.webhook({ orderId: order.body.orderId, status: 'paid', amountInr: 199 });
  assert.equal((await state(s, 'business:b1')).state, 'active');
});

test('a failure after payment cannot undo a paid order', async (t) => {
  const s = await start();
  t.after(s.close);
  const id = await pay(s, 'business:b1', 'monthly', 199);
  await s.webhook({ orderId: id, status: 'failed' });
  assert.equal((await state(s, 'business:b1')).state, 'active');
});

test('a webhook for an unknown order is not found', async (t) => {
  const s = await start();
  t.after(s.close);
  assert.equal((await s.webhook({ orderId: 'nope', status: 'paid', amountInr: 199 })).status, 404);
  assert.equal((await s.webhook({ orderId: 'nope', status: 'unknown-status' })).status, 400);
});

test('a full refund ends access and is shown in the history', async (t) => {
  const s = await start();
  t.after(s.close);
  const id = await pay(s, 'business:b1', 'monthly', 199);
  assert.equal((await s.webhook({ orderId: id, status: 'refunded', refundId: 'r1', refundAmountInr: 199 })).status, 200);

  assert.notEqual((await state(s, 'business:b1')).state, 'active');
  assert.equal((await s.call('POST', '/workers/1/contact', { token: 'business:b1' })).status, 402);
  const payments = await s.call('GET', '/payments/history', { token: 'business:b1' });
  assert.equal(payments.body.payments[0].status, 'refunded');
  assert.equal(payments.body.payments[0].refundedAmountInr, 199);
  const periods = await s.call('GET', '/subscription/history', { token: 'business:b1' });
  assert.equal(periods.body.subscriptions[0].status, 'refunded');
});

test('a partial refund keeps access and cannot exceed what was paid', async (t) => {
  const s = await start();
  t.after(s.close);
  const id = await pay(s, 'business:b1', 'monthly', 199);
  assert.equal((await s.webhook({ orderId: id, status: 'refunded', refundId: 'r1', refundAmountInr: 50 })).status, 200);
  assert.equal((await state(s, 'business:b1')).state, 'active');
  assert.equal((await s.call('GET', '/payments/history', { token: 'business:b1' })).body.payments[0].status, 'partially_refunded');

  assert.equal((await s.webhook({ orderId: id, status: 'refunded', refundId: 'r2', refundAmountInr: 500 })).status, 400);
  assert.equal((await s.webhook({ orderId: id, status: 'refunded', refundId: 'r3', refundAmountInr: 149 })).status, 200);
  assert.notEqual((await state(s, 'business:b1')).state, 'active');
});

test('a refund that arrives before its payment is asked to retry, then applies', async (t) => {
  const s = await start();
  t.after(s.close);
  const order = await s.buy('business:b1', 'monthly');
  const refund = { orderId: order.body.orderId, status: 'refunded', refundId: 'r1', refundAmountInr: 199, eventId: 'evt-r' };
  assert.equal((await s.webhook(refund)).status, 409);
  await s.webhook({ orderId: order.body.orderId, status: 'paid', amountInr: 199 });
  assert.equal((await s.webhook({ ...refund, eventId: 'evt-r2' })).status, 200);
  assert.notEqual((await state(s, 'business:b1')).state, 'active');
});

test('renewals queue after the current plan and a refund of one leaves the other', async (t) => {
  const s = await start();
  t.after(s.close);
  await pay(s, 'business:b1', 'monthly', 199);
  const second = await pay(s, 'business:b1', 'monthly', 199);
  assert.equal((await state(s, 'business:b1')).expiresAt, '2026-03-02T10:00:00.000Z');
  const periods = (await s.call('GET', '/subscription/history', { token: 'business:b1' })).body.subscriptions;
  assert.equal(periods.length, 2);

  await s.webhook({ orderId: second, status: 'refunded', refundId: 'r1', refundAmountInr: 199 });
  const after = await state(s, 'business:b1');
  assert.equal(after.state, 'active');
  assert.equal(after.expiresAt, '2026-01-31T10:00:00.000Z');
});

test('history is private to businesses and shows only their own records', async (t) => {
  const s = await start();
  t.after(s.close);
  await pay(s, 'business:b1', 'monthly', 199);
  assert.equal((await s.call('GET', '/payments/history')).status, 401);
  assert.equal((await s.call('GET', '/payments/history', { token: 'worker:1' })).status, 403);
  assert.equal((await s.call('GET', '/subscription/history', { token: 'worker:1' })).status, 403);
  assert.equal((await s.call('GET', '/payments/history', { token: 'business:b2' })).body.payments.length, 0);
  const mine = await s.call('GET', '/payments/history', { token: 'business:b1' });
  assert.equal(mine.body.payments.length, 1);
  assert.equal(mine.body.payments[0].status, 'paid');
  assert.equal(mine.body.payments[0].amountInr, 199);
  assert.equal(JSON.stringify(mine.body).includes('providerRef'), false);
});

test('the allowance is spent atomically under concurrent contacts', async (t) => {
  const plans = [{ id: 'one', name: 'One', priceInr: 99, durationDays: 30, contactLimit: 1, benefits: [] }];
  const s = await start({ plans, contactRateLimit: 100 });
  t.after(s.close);
  await pay(s, 'business:b1', 'one', 99);
  const results = await Promise.all(
    [1, 3, 1, 3, 1, 3].map((id) => s.call('POST', `/workers/${id}/contact`, { token: 'business:b1' })),
  );
  const unlocked = new Set(results.filter((r) => r.status === 200).map((r) => r.body.phoneNumber));
  assert.equal(unlocked.size, 1);
  assert.equal(results.filter((r) => r.status === 402).length >= 1, true);
  assert.equal((await state(s, 'business:b1')).contactsUsed, 1);
});

test('payment is refused on a platform that must use the store', async (t) => {
  const s = await start({ externalPlatforms: ['web'] });
  t.after(s.close);
  const body = { planId: 'monthly' };
  const android = await s.call('POST', '/subscription/purchases', {
    token: 'business:b1', body, headers: { 'Idempotency-Key': 'android-key-1', 'x-platform': 'android' },
  });
  assert.equal(android.status, 409);
  assert.equal(android.body.error, 'payment_method_unavailable');
  assert.equal((await state(s, 'business:b1')).state, 'notSubscribed');
  const web = await s.call('POST', '/subscription/purchases', {
    token: 'business:b1', body, headers: { 'Idempotency-Key': 'web-key-0001', 'x-platform': 'web' },
  });
  assert.equal(web.status, 201);
});

test('a store plan on a store platform asks for a store purchase, not a checkout link', async (t) => {
  const plans = [{
    id: 'gp', name: 'GP', priceInr: 99, durationDays: 30, contactLimit: null, benefits: [],
    billingProvider: 'google_play', googleProductId: 'zludo_gp',
  }];
  const noStore = await start({ plans });
  t.after(noStore.close);
  const off = await noStore.buy('business:b1', 'gp');
  assert.equal(off.status, 501);
  assert.equal(off.body.error, 'store_billing_unavailable');

  const storeBilling = { enabled: true, verify: async () => ({ ok: true, transactionId: 'GPA.9' }) };
  const withStore = await start({ plans, storeBilling });
  t.after(withStore.close);
  const on = await withStore.buy('business:b1', 'gp', 'store-key-12345');
  assert.equal(on.status, 201);
  assert.equal(on.body.productId, 'zludo_gp');
  assert.equal(on.body.checkoutUrl, null);
  // The same request sent again still says which product to buy.
  const again = await withStore.buy('business:b1', 'gp', 'store-key-12345');
  assert.equal(again.status, 200);
  assert.equal(again.body.orderId, on.body.orderId);
  assert.equal(again.body.productId, 'zludo_gp');
});

test('restoring a purchase needs the store to confirm it and works once', async (t) => {
  const plans = [{
    id: 'gp', name: 'GP', priceInr: 99, durationDays: 30, contactLimit: null, benefits: [],
    billingProvider: 'google_play', googleProductId: 'zludo_gp',
  }];
  let verdict = { ok: true, transactionId: 'GPA.1' };
  const storeBilling = { enabled: true, verify: async () => verdict };
  const s = await start({ plans, storeBilling });
  t.after(s.close);
  const restore = (token, body = { platform: 'google_play', productId: 'zludo_gp', token: 'tok' }) =>
    s.call('POST', '/subscription/restore', { token, body });

  assert.equal((await restore('worker:1')).status, 403);
  assert.equal((await restore('business:b1', { platform: 'x' })).status, 400);
  assert.equal((await restore('business:b1')).status, 404);
  await s.buy('business:b1', 'gp');
  verdict = { ok: false };
  assert.equal((await restore('business:b1')).status, 402);
  verdict = { ok: true, transactionId: 'GPA.1' };
  const done = await restore('business:b1');
  assert.equal(done.status, 200);
  assert.equal(done.body.restored, true);
  assert.equal(done.body.subscription.state, 'active');
  const again = await restore('business:b1');
  assert.equal(again.body.restored, false);
  await s.buy('business:b2', 'gp');
  assert.equal((await restore('business:b2')).status, 409);

  const off = await start({ plans });
  t.after(off.close);
  const unavailable = await off.call('POST', '/subscription/restore', {
    token: 'business:b1', body: { platform: 'google_play', productId: 'zludo_gp', token: 'tok' },
  });
  assert.equal(unavailable.status, 501);
});

// ---- Razorpay (injected HTTP, no network) --------------------------------------------

async function startRazorpay(t, extra = {}) {
  const calls = [];
  const fetch = async (url, init) => {
    calls.push({ url, init, body: init.body ? JSON.parse(init.body) : null });
    if (url.endsWith('/v1/payment_links')) {
      return { ok: true, json: async () => ({ id: 'plink_1', short_url: 'https://rzp.io/i/abc' }) };
    }
    return { ok: false, status: 500, json: async () => ({}) };
  };
  const provider = createRazorpayProvider({
    keyId: 'rzp_test_key', keySecret: 'key-secret', webhookSecret: 'rzp-secret', fetch, ...extra,
  });
  const s = await start({ paymentProviders: [provider] });
  t.after(s.close);
  const hook = (event, { secret = 'rzp-secret', id = `evt-${Math.random()}` } = {}) => {
    const raw = JSON.stringify(event);
    const signature = crypto.createHmac('sha256', secret).update(raw).digest('hex');
    return s.call('POST', '/webhooks/razorpay', {
      raw, headers: { 'x-razorpay-signature': signature, 'x-razorpay-event-id': id },
    });
  };
  const paid = (orderId, paise = 19900) => ({
    event: 'payment_link.paid',
    payload: {
      payment_link: { entity: { id: 'plink_1', reference_id: orderId, amount_paid: paise, currency: 'INR' } },
      payment: { entity: { id: 'pay_1', amount: paise } },
    },
  });
  return { s, calls, hook, paid };
}

test('razorpay: a payment link is created server-side with the plan price', async (t) => {
  const { s, calls } = await startRazorpay(t);
  const order = await s.buy('business:b1', 'monthly');
  assert.equal(order.status, 201);
  assert.equal(order.body.provider, 'razorpay');
  assert.equal(order.body.checkoutUrl, 'https://rzp.io/i/abc');
  assert.equal(calls[0].body.amount, 19900);
  assert.equal(calls[0].body.reference_id, order.body.orderId);
  assert.match(calls[0].init.headers.authorization, /^Basic /);
  assert.equal(JSON.stringify(order.body).includes('key-secret'), false);
});

test('razorpay: only a correctly signed, correctly priced payment activates', async (t) => {
  const { s, hook, paid } = await startRazorpay(t);
  const order = await s.buy('business:b1', 'monthly');
  const id = order.body.orderId;

  assert.equal((await hook(paid(id), { secret: 'wrong' })).status, 401);
  assert.equal((await s.call('POST', '/webhooks/razorpay', { raw: JSON.stringify(paid(id)) })).status, 401);
  assert.equal((await hook(paid(id, 100))).status, 400);
  assert.equal((await state(s, 'business:b1')).state, 'paymentPending');

  assert.equal((await hook(paid(id), { id: 'evt-ok' })).status, 200);
  assert.equal((await state(s, 'business:b1')).state, 'active');
  assert.equal((await hook(paid(id), { id: 'evt-ok' })).body.duplicate, true);
});

test('razorpay: a paid event naming another provider order is rejected', async (t) => {
  const { s, hook, paid } = await startRazorpay(t);
  const order = await s.buy('business:b1', 'monthly');
  const event = paid(order.body.orderId);
  event.payload.payment_link.entity.id = 'plink_other';
  assert.equal((await hook(event)).status, 400);
  assert.equal((await state(s, 'business:b1')).state, 'paymentPending');
});

test('razorpay: a processed refund is matched by payment id', async (t) => {
  const { s, hook, paid } = await startRazorpay(t);
  const order = await s.buy('business:b1', 'monthly');
  await hook(paid(order.body.orderId));
  const refund = (amount, id) => ({
    event: 'refund.processed',
    payload: { refund: { entity: { id, payment_id: 'pay_1', amount } } },
  });
  assert.equal((await hook(refund(5000, 'rfnd_1'))).status, 200);
  assert.equal((await state(s, 'business:b1')).state, 'active');
  assert.equal((await hook(refund(14900, 'rfnd_2'))).status, 200);
  assert.notEqual((await state(s, 'business:b1')).state, 'active');
});

test('razorpay: events it does not use are acknowledged and ignored', async (t) => {
  const { s, hook } = await startRazorpay(t);
  const res = await hook({ event: 'payment.authorized', payload: {} });
  assert.equal(res.status, 200);
  assert.equal(res.body.ignored, true);
});

test('razorpay: an outage creating the link fails the order cleanly', async (t) => {
  const fetch = async () => ({ ok: false, status: 503, json: async () => ({}) });
  const provider = createRazorpayProvider({ keyId: 'rzp_test_k', keySecret: 's', webhookSecret: 'w', fetch });
  const s = await start({ paymentProviders: [provider] });
  t.after(s.close);
  const res = await s.buy('business:b1', 'monthly');
  assert.equal(res.status, 502);
  assert.equal((await state(s, 'business:b1')).state, 'notSubscribed');
});

test('razorpay: a failed attempt keeps the order open and a later payment still activates it', async (t) => {
  const { s, hook, paid } = await startRazorpay(t);
  const order = await s.buy('business:b1', 'monthly');
  const id = order.body.orderId;
  const failed = {
    event: 'payment.failed',
    payload: { payment: { entity: { id: 'pay_bad', notes: { purchase_id: id }, error_code: 'BAD_REQUEST_ERROR' } } },
  };
  assert.equal((await hook(failed, { secret: 'wrong' })).status, 401);
  assert.equal((await hook(failed)).status, 200);
  assert.equal((await state(s, 'business:b1')).state, 'paymentPending');
  const inbox = await s.call('GET', '/notifications', { token: 'business:b1' });
  assert.deepEqual(inbox.body.notifications.map((n) => n.kind), ['payment_failed']);
  assert.equal(inbox.body.notifications[0].data.retry, true);

  assert.equal((await hook(paid(id))).status, 200);
  assert.equal((await state(s, 'business:b1')).state, 'active');
  const after = await s.call('GET', '/notifications', { token: 'business:b1' });
  assert.deepEqual(after.body.notifications.map((n) => n.kind).sort(), ['payment_failed', 'payment_succeeded']);
  assert.ok(s.app.store.billingAudit.some((a) => a.action === 'payment.attempt_failed'));
});

test('razorpay: a failed attempt for an order already paid changes nothing, an unknown order is refused', async (t) => {
  const { s, hook, paid } = await startRazorpay(t);
  const order = await s.buy('business:b1', 'monthly');
  const failed = (purchaseId) => ({
    event: 'payment.failed',
    payload: { payment: { entity: { id: 'pay_x', notes: { purchase_id: purchaseId } } } },
  });
  assert.equal((await hook(failed('nope'))).status, 404);
  await hook(paid(order.body.orderId));
  assert.equal((await hook(failed(order.body.orderId))).status, 200);
  assert.equal((await state(s, 'business:b1')).state, 'active');
  const inbox = await s.call('GET', '/notifications', { token: 'business:b1' });
  assert.deepEqual(inbox.body.notifications.map((n) => n.kind), ['payment_succeeded']);
});

test('razorpay: a failed refund is marked failed and the payment stays paid', async (t) => {
  const { s, hook, paid } = await startRazorpay(t);
  const order = await s.buy('business:b1', 'monthly');
  await hook(paid(order.body.orderId));
  const store = s.app.store;
  const made = await store.createRefund({ purchaseId: order.body.orderId, amountInr: 100, requestedBy: 'a1' });
  await store.updateRefund(made.refund.id, { status: 'processing', providerRefundId: 'rfnd_9' });
  const event = {
    event: 'refund.failed',
    payload: { refund: { entity: { id: 'rfnd_9', payment_id: 'pay_1', amount: 10000 } } },
  };
  assert.equal((await hook(event, { secret: 'wrong' })).status, 401);
  assert.equal((await hook(event)).status, 200);
  assert.equal(store.refunds.get(made.refund.id).status, 'failed');
  assert.equal(store.purchases.get(order.body.orderId).status, 'paid');
  assert.equal((await state(s, 'business:b1')).state, 'active');
  assert.ok(store.billingAudit.some((a) => a.action === 'refund.failed'));

  // A refund made in the Razorpay dashboard is not tracked here; it is still audited.
  const other = { ...event, payload: { refund: { entity: { id: 'rfnd_dash', payment_id: 'pay_1', amount: 100 } } } };
  assert.equal((await hook(other)).status, 200);
  assert.equal(store.billingAudit.filter((a) => a.action === 'refund.failed').length, 2);
});

test('notifications: payment, refund and expiry reach only the business they belong to', async (t) => {
  const { s, hook, paid } = await startRazorpay(t);
  const order = await s.buy('business:b1', 'monthly');
  await hook(paid(order.body.orderId));
  assert.equal((await s.call('GET', '/notifications', { token: 'worker:1' })).status, 403);
  assert.equal((await s.call('GET', '/notifications')).status, 401);
  assert.equal((await s.call('GET', '/notifications', { token: 'business:b2' })).body.notifications.length, 0);

  const first = await s.call('GET', '/notifications', { token: 'business:b1' });
  assert.equal(first.body.unread, 1);
  assert.equal(first.body.notifications[0].kind, 'payment_succeeded');
  assert.equal(first.body.notifications[0].data.amountInr, 199);

  // Reminders appear once, close to the end of the plan.
  s.clock.t += 28 * 24 * 60 * 60 * 1000;
  const soon = await s.call('GET', '/notifications', { token: 'business:b1' });
  await s.call('GET', '/notifications', { token: 'business:b1' });
  const soonKinds = (await s.call('GET', '/notifications', { token: 'business:b1' })).body.notifications.map((n) => n.kind);
  assert.equal(soonKinds.filter((k) => k === 'subscription_expiring').length, 1);
  assert.equal(soon.body.unread, 2);
  s.clock.t += 5 * 24 * 60 * 60 * 1000;
  const later = await s.call('GET', '/notifications', { token: 'business:b1' });
  assert.equal(later.body.notifications.filter((n) => n.kind === 'subscription_expired').length, 1);

  const refund = {
    event: 'refund.processed',
    payload: { refund: { entity: { id: 'rfnd_1', payment_id: 'pay_1', amount: 19900 } } },
  };
  await hook(refund);
  const refunded = (await s.call('GET', '/notifications', { token: 'business:b1' })).body.notifications;
  assert.ok(refunded.some((n) => n.kind === 'payment_refunded' && n.data.ended === true));

  assert.equal((await s.call('POST', '/notifications/read', { token: 'business:b1', body: { ids: [1] } })).status, 400);
  const read = await s.call('POST', '/notifications/read', { token: 'business:b1', body: {} });
  assert.equal(read.body.unread, 0);
  assert.equal((await s.call('POST', '/notifications/read', { token: 'business:b2', body: {} })).body.unread, 0);
});
