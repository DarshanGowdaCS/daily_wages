'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const { createGooglePlayVerifier } = require('./mobile/google-play');
const { loadBillingConfig } = require('./billing/config');
const { createServer } = require('./server.js');

const { privateKey, publicKey } = crypto.generateKeyPairSync('rsa', {
  modulusLength: 2048,
  privateKeyEncoding: { type: 'pkcs8', format: 'pem' },
  publicKeyEncoding: { type: 'spki', format: 'pem' },
});
const serviceAccount = { client_email: 'svc@zludo.iam.gserviceaccount.com', private_key: privateKey };

function fakeGoogle(purchase = {}, { productStatus = 200 } = {}) {
  const calls = [];
  const fetch = async (url, init) => {
    calls.push({ url, init });
    if (url === 'https://oauth2.googleapis.com/token') {
      return { ok: true, status: 200, json: async () => ({ access_token: 'at-1', expires_in: 3600 }) };
    }
    if (url.endsWith(':acknowledge')) return { ok: true, status: 200, json: async () => ({}) };
    return {
      ok: productStatus === 200,
      status: productStatus,
      json: async () => ({ purchaseState: 0, acknowledgementState: 0, orderId: 'GPA.1', productId: 'zludo_gp', ...purchase }),
    };
  };
  return { fetch, calls };
}

const verifier = (fetch) => createGooglePlayVerifier({ packageName: 'in.zludo.app', serviceAccount, fetch });
const ask = (v, extra = {}) => v.verify({ platform: 'google_play', productId: 'zludo_gp', token: 'tok-1', ...extra });

test('google play: a purchased product is confirmed with its order id and acknowledged', async () => {
  const { fetch, calls } = fakeGoogle();
  const out = await ask(verifier(fetch));
  assert.deepEqual(out, { ok: true, transactionId: 'GPA.1' });

  // The token request carries a JWT signed with the service account key.
  const form = new URLSearchParams(calls[0].init.body);
  assert.equal(form.get('grant_type'), 'urn:ietf:params:oauth:grant-type:jwt-bearer');
  const [head, claims, sig] = form.get('assertion').split('.');
  assert.equal(JSON.parse(Buffer.from(head, 'base64url')).alg, 'RS256');
  const parsed = JSON.parse(Buffer.from(claims, 'base64url'));
  assert.equal(parsed.iss, serviceAccount.client_email);
  assert.equal(parsed.scope, 'https://www.googleapis.com/auth/androidpublisher');
  assert.ok(crypto.createVerify('RSA-SHA256').update(`${head}.${claims}`).verify(publicKey, Buffer.from(sig, 'base64url')));

  assert.match(calls[1].url, /\/applications\/in\.zludo\.app\/purchases\/products\/zludo_gp\/tokens\/tok-1$/);
  assert.equal(calls[1].init.headers.authorization, 'Bearer at-1');
  assert.match(calls[2].url, /tokens\/tok-1:acknowledge$/);
});

test('google play: an already acknowledged purchase is not acknowledged again, and the token is reused', async () => {
  const { fetch, calls } = fakeGoogle({ acknowledgementState: 1 });
  const v = verifier(fetch);
  await ask(v);
  await ask(v);
  assert.equal(calls.filter((c) => c.url.endsWith(':acknowledge')).length, 0);
  assert.equal(calls.filter((c) => c.url === 'https://oauth2.googleapis.com/token').length, 1);
});

test('google play: pending, cancelled, wrong-product and unknown purchases are not confirmed', async () => {
  assert.equal((await ask(verifier(fakeGoogle({ purchaseState: 2 }).fetch))).ok, false);
  assert.equal((await ask(verifier(fakeGoogle({ purchaseState: 1 }).fetch))).ok, false);
  assert.equal((await ask(verifier(fakeGoogle({ productId: 'other' }).fetch))).ok, false);
  assert.equal((await ask(verifier(fakeGoogle({ orderId: undefined }).fetch))).ok, false);
  assert.deepEqual(await ask(verifier(fakeGoogle({}, { productStatus: 410 }).fetch)), { ok: false, reason: 'unknown_token' });
  assert.equal((await ask(verifier(fakeGoogle().fetch), { platform: 'app_store' })).ok, false);
});

test('google play: an outage is an error, not an invalid receipt', async () => {
  await assert.rejects(ask(verifier(fakeGoogle({}, { productStatus: 503 }).fetch)));
});

test('google play: an acknowledge failure does not undo a confirmed purchase', async () => {
  const { fetch } = fakeGoogle();
  const flaky = async (url, init) => {
    if (url.endsWith(':acknowledge')) throw new Error('network');
    return fetch(url, init);
  };
  assert.equal((await ask(verifier(flaky))).ok, true);
});

test('google play is enabled from the environment only when fully configured', () => {
  assert.equal(loadBillingConfig({}).storeBilling.enabled, false);
  const partial = loadBillingConfig({ GOOGLE_PLAY_PACKAGE_NAME: 'in.zludo.app' });
  assert.equal(partial.storeBilling.enabled, false);
  assert.match(partial.warnings.join(' '), /Google Play billing is not enabled/);
  const ready = loadBillingConfig({
    GOOGLE_PLAY_PACKAGE_NAME: 'in.zludo.app',
    GOOGLE_PLAY_SERVICE_ACCOUNT_JSON: JSON.stringify(serviceAccount),
  });
  assert.equal(ready.storeBilling.enabled, true);
  assert.equal(ready.storeBilling.supports('app_store'), false);
});

test('a Google Play receipt activates a store plan through the API, and an iOS store plan stays unavailable', async (t) => {
  const { fetch } = fakeGoogle();
  const plans = [
    { id: 'gp', name: 'GP', priceInr: 99, durationDays: 30, contactLimit: null, benefits: [], billingProvider: 'google_play', googleProductId: 'zludo_gp' },
    { id: 'ap', name: 'AP', priceInr: 99, durationDays: 30, contactLimit: null, benefits: [], billingProvider: 'app_store', appleProductId: 'zludo_ap' },
  ];
  const app = createServer({ plans, workers: [], storeBilling: verifier(fetch) });
  await new Promise((r) => app.server.listen(0, '127.0.0.1', r));
  t.after(() => app.server.close());
  const base = `http://127.0.0.1:${app.server.address().port}`;
  const call = async (method, path, body, key) => {
    const res = await globalThis.fetch(base + path, {
      method,
      headers: { Authorization: 'Bearer business:b1', 'Idempotency-Key': key ?? 'key-0000001', 'x-platform': 'android' },
      body: body && JSON.stringify(body),
    });
    return { status: res.status, body: await res.json() };
  };
  assert.equal((await call('POST', '/subscription/purchases', { planId: 'ap' }, 'key-apple-01')).status, 501);
  const order = await call('POST', '/subscription/purchases', { planId: 'gp' });
  assert.equal(order.status, 201);
  const paid = await call('POST', `/subscription/purchases/${order.body.orderId}/store-receipt`, {
    platform: 'google_play', productId: 'zludo_gp', token: 'tok-1',
  });
  assert.equal(paid.status, 200);
  assert.equal((await call('GET', '/subscription')).body.state, 'active');
  const bad = await call('POST', `/subscription/purchases/${order.body.orderId}/store-receipt`, {
    platform: 'app_store', productId: 'zludo_ap', token: 'x',
  });
  assert.equal(bad.status, 409);
});
