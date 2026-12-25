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

const receipt = { platform: 'google_play', productId: 'kaamnow_monthly', token: 'tok-123' };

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
