'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { createGooglePlayVerifier } = require('./mobile/google-play');
const { createAppStoreVerifier } = require('./mobile/app-store');
const { combineStoreBilling } = require('./mobile/store-billing');
const { loadBillingConfig } = require('./billing/config');
const { createServer } = require('./server.js');

// ---- test certificate chains shaped like Apple's (needs the openssl command) ----

function haveOpenssl() {
  try {
    execFileSync('openssl', ['version'], { stdio: 'ignore' });
    return true;
  } catch {
    return false;
  }
}
const SKIP_APPLE = haveOpenssl() ? false : 'openssl is not installed';

// A root, an intermediate carrying Apple's intermediate OID, and a leaf carrying the receipt-signing OID.
function makeChain({ leafOid = '1.2.840.113635.100.6.11.1' } = {}) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'zludo-apple-'));
  const run = (...args) => execFileSync('openssl', args, { cwd: dir, stdio: 'ignore' });
  fs.writeFileSync(
    path.join(dir, 'ext.cnf'),
    `[req]\ndistinguished_name=d\n[d]\n[ca]\nbasicConstraints=critical,CA:TRUE\n1.2.840.113635.100.6.2.1=ASN1:NULL\n[leaf]\n${leafOid}=ASN1:NULL\n[root]\nbasicConstraints=critical,CA:TRUE\n`,
  );
  const key = (name) => run('ecparam', '-name', 'prime256v1', '-genkey', '-noout', '-out', `${name}.key`);
  key('root');
  run('req', '-new', '-x509', '-key', 'root.key', '-subj', '/CN=Test Root', '-days', '30', '-config', 'ext.cnf', '-extensions', 'root', '-out', 'root.pem');
  for (const [name, issuer, ext] of [['mid', 'root', 'ca'], ['leaf', 'mid', 'leaf']]) {
    key(name);
    run('req', '-new', '-key', `${name}.key`, '-subj', `/CN=Test ${name}`, '-out', `${name}.csr`);
    run('x509', '-req', '-in', `${name}.csr`, '-CA', `${issuer}.pem`, '-CAkey', `${issuer}.key`, '-CAcreateserial', '-days', '30', '-extfile', 'ext.cnf', '-extensions', ext, '-out', `${name}.pem`);
  }
  const read = (f) => fs.readFileSync(path.join(dir, f));
  const der = (f) => new crypto.X509Certificate(read(f)).raw.toString('base64');
  const chain = { x5c: [der('leaf.pem'), der('mid.pem'), der('root.pem')], root: read('root.pem'), leafKey: crypto.createPrivateKey(read('leaf.key')) };
  fs.rmSync(dir, { recursive: true, force: true });
  return chain;
}

const b64 = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
function sign(chain, payload, { alg = 'ES256', x5c = chain.x5c } = {}) {
  const head = b64({ alg, x5c });
  const body = b64(payload);
  const sig = crypto.sign('sha256', Buffer.from(`${head}.${body}`), { key: chain.leafKey, dsaEncoding: 'ieee-p1363' });
  return `${head}.${body}.${sig.toString('base64url')}`;
}

const apiKey = crypto.generateKeyPairSync('ec', { namedCurve: 'prime256v1' });
const apiPem = apiKey.privateKey.export({ type: 'pkcs8', format: 'pem' });
const BUNDLE = 'in.zludo.app';

function appleFixture(chain, { environment = 'production', status = 200, tx = {} } = {}) {
  const calls = [];
  const transaction = { transactionId: 'T-1', productId: 'zludo_ap', bundleId: BUNDLE, environment: 'Production', ...tx };
  const fetch = async (url, init) => {
    calls.push({ url, init });
    return { ok: status === 200, status, json: async () => ({ signedTransactionInfo: sign(chain, transaction) }) };
  };
  const verifier = createAppStoreVerifier({
    bundleId: BUNDLE,
    issuerId: 'issuer-1',
    keyId: 'KEY1',
    privateKey: apiPem,
    rootCertificates: [chain.root],
    environment,
    fetch,
  });
  return { verifier, calls, transaction };
}

const askApple = (v, extra = {}) => v.verify({ platform: 'app_store', productId: 'zludo_ap', token: 'T-1', ...extra });

test('app store: a verified transaction is confirmed, and the request is signed with the API key', { skip: SKIP_APPLE }, async () => {
  const chain = makeChain();
  const { verifier, calls } = appleFixture(chain);
  assert.deepEqual(await askApple(verifier), { ok: true, transactionId: 'T-1' });
  assert.equal(calls[0].url, 'https://api.storekit.itunes.apple.com/inApps/v1/transactions/T-1');
  const [head, claims, sig] = calls[0].init.headers.authorization.slice('Bearer '.length).split('.');
  assert.deepEqual(JSON.parse(Buffer.from(head, 'base64url')), { alg: 'ES256', kid: 'KEY1', typ: 'JWT' });
  const parsed = JSON.parse(Buffer.from(claims, 'base64url'));
  assert.equal(parsed.iss, 'issuer-1');
  assert.equal(parsed.aud, 'appstoreconnect-v1');
  assert.equal(parsed.bid, BUNDLE);
  assert.ok(
    crypto.verify('sha256', Buffer.from(`${head}.${claims}`), { key: apiKey.publicKey, dsaEncoding: 'ieee-p1363' }, Buffer.from(sig, 'base64url')),
  );
});

test('app store: the sandbox environment uses the sandbox host and only sandbox transactions', { skip: SKIP_APPLE }, async () => {
  const chain = makeChain();
  const sandbox = appleFixture(chain, { environment: 'sandbox', tx: { environment: 'Sandbox' } });
  assert.equal((await askApple(sandbox.verifier)).ok, true);
  assert.match(sandbox.calls[0].url, /^https:\/\/api\.storekit-sandbox\.itunes\.apple\.com\//);
  await assert.rejects(askApple(appleFixture(chain, { environment: 'sandbox' }).verifier));
});

test('app store: wrong product, wrong transaction, revoked and unknown transactions are not confirmed', { skip: SKIP_APPLE }, async () => {
  const chain = makeChain();
  assert.deepEqual(await askApple(appleFixture(chain, { tx: { productId: 'other' } }).verifier), { ok: false, reason: 'product_mismatch' });
  assert.deepEqual(await askApple(appleFixture(chain, { tx: { transactionId: 'T-2' } }).verifier), { ok: false, reason: 'transaction_mismatch' });
  assert.deepEqual(await askApple(appleFixture(chain, { tx: { revocationDate: 1 } }).verifier), { ok: false, reason: 'revoked' });
  assert.deepEqual(await askApple(appleFixture(chain, { status: 404 }).verifier), { ok: false, reason: 'unknown_token' });
  assert.equal((await askApple(appleFixture(chain).verifier, { platform: 'google_play' })).ok, false);
});

test('app store: an outage, a bad API key and a transaction for another app are errors, not receipts', { skip: SKIP_APPLE }, async () => {
  const chain = makeChain();
  await assert.rejects(askApple(appleFixture(chain, { status: 503 }).verifier));
  await assert.rejects(askApple(appleFixture(chain, { status: 401 }).verifier));
  await assert.rejects(askApple(appleFixture(chain, { tx: { bundleId: 'com.other' } }).verifier));
});

test('app store: a transaction signed outside Apple\'s chain is never trusted', { skip: SKIP_APPLE }, async () => {
  const trusted = makeChain();
  const forger = makeChain();
  const { verifier } = appleFixture(trusted);
  const forged = createAppStoreVerifier({
    bundleId: BUNDLE, issuerId: 'i', keyId: 'k', privateKey: apiPem, rootCertificates: [trusted.root],
    fetch: async () => ({ ok: true, status: 200, json: async () => ({ signedTransactionInfo: sign(forger, { transactionId: 'T-1', productId: 'zludo_ap', bundleId: BUNDLE, environment: 'Production' }) }) }),
  });
  assert.equal((await askApple(verifier)).ok, true);
  await assert.rejects(askApple(forged));

  // A leaf without the receipt-signing OID, a tampered payload and a wrong algorithm.
  const noOid = makeChain({ leafOid: '1.2.3.4' });
  await assert.rejects(askApple(createAppStoreVerifier({
    bundleId: BUNDLE, issuerId: 'i', keyId: 'k', privateKey: apiPem, rootCertificates: [noOid.root],
    fetch: async () => ({ ok: true, status: 200, json: async () => ({ signedTransactionInfo: sign(noOid, { transactionId: 'T-1', productId: 'zludo_ap', bundleId: BUNDLE, environment: 'Production' }) }) }),
  })));
  const good = sign(trusted, { transactionId: 'T-1', productId: 'zludo_ap', bundleId: BUNDLE, environment: 'Production' });
  const [h, , s] = good.split('.');
  const tampered = `${h}.${b64({ transactionId: 'T-1', productId: 'zludo_ap', bundleId: BUNDLE, environment: 'Production', extra: 1 })}.${s}`;
  const via = (jws) => createAppStoreVerifier({
    bundleId: BUNDLE, issuerId: 'i', keyId: 'k', privateKey: apiPem, rootCertificates: [trusted.root],
    fetch: async () => ({ ok: true, status: 200, json: async () => ({ signedTransactionInfo: jws }) }),
  });
  await assert.rejects(askApple(via(tampered)));
  await assert.rejects(askApple(via(sign(trusted, { transactionId: 'T-1' }, { alg: 'HS256' }))));
});

test('app store: only REFUND and REVOKE notifications for this app and environment act', { skip: SKIP_APPLE }, async () => {
  const chain = makeChain();
  const { verifier } = appleFixture(chain);
  const note = (type, { data = {}, uuid = 'n-1' } = {}) => Buffer.from(JSON.stringify({
    signedPayload: sign(chain, {
      notificationType: type,
      notificationUUID: uuid,
      data: { bundleId: BUNDLE, environment: 'Production', signedTransactionInfo: sign(chain, { transactionId: 'T-9', productId: 'zludo_ap', bundleId: BUNDLE, environment: 'Production' }), ...data },
    }),
  }));
  assert.deepEqual(await verifier.parseNotification(note('REFUND')), { kind: 'refund', eventId: 'n-1', transactionId: 'T-9' });
  assert.equal((await verifier.parseNotification(note('REVOKE', { uuid: 'n-2' }))).kind, 'refund');
  assert.equal((await verifier.parseNotification(note('DID_RENEW'))).kind, 'ignore');
  assert.equal((await verifier.parseNotification(note('REFUND', { data: { bundleId: 'com.other' } }))).kind, 'ignore');
  assert.equal((await verifier.parseNotification(note('REFUND', { data: { environment: 'Sandbox' } }))).kind, 'ignore');
  await assert.rejects(verifier.parseNotification(Buffer.from(JSON.stringify({ signedPayload: 'a.b.c' }))), { status: 401 });
  await assert.rejects(verifier.parseNotification(Buffer.from('not json')), { status: 400 });
  const forger = makeChain();
  await assert.rejects(
    verifier.parseNotification(Buffer.from(JSON.stringify({ signedPayload: sign(forger, { notificationType: 'REFUND', notificationUUID: 'x', data: {} }) }))),
    { status: 401 },
  );
});

// ---- Google Play real-time notifications --------------------------------------

const { privateKey } = crypto.generateKeyPairSync('rsa', { modulusLength: 2048, privateKeyEncoding: { type: 'pkcs8', format: 'pem' }, publicKeyEncoding: { type: 'spki', format: 'pem' } });
const serviceAccount = { client_email: 'svc@zludo.iam.gserviceaccount.com', private_key: privateKey };
const RTDN_TOKEN = 'rtdn-secret-value';

function googleFetch(orderId = 'GPA.1') {
  return async (url) => {
    if (url === 'https://oauth2.googleapis.com/token') return { ok: true, status: 200, json: async () => ({ access_token: 'at', expires_in: 3600 }) };
    if (url.endsWith(':acknowledge')) return { ok: true, status: 200, json: async () => ({}) };
    return { ok: true, status: 200, json: async () => ({ purchaseState: 0, acknowledgementState: 1, orderId, productId: 'zludo_gp' }) };
  };
}
const google = (extra = {}) => createGooglePlayVerifier({ packageName: 'in.zludo.app', serviceAccount, notificationToken: RTDN_TOKEN, fetch: googleFetch(), ...extra });
const pubsub = (body, messageId = 'm-1') =>
  Buffer.from(JSON.stringify({ message: { data: Buffer.from(JSON.stringify(body)).toString('base64'), messageId } }));
const voided = (orderId = 'GPA.1', extra = {}) => ({ packageName: 'in.zludo.app', voidedPurchaseNotification: { purchaseToken: 't', orderId, productType: 2, refundType: 1, ...extra } });

test('google play notifications: need the shared token, and only a voided one-time purchase acts', async () => {
  const v = google();
  const ok = { query: { token: RTDN_TOKEN } };
  assert.deepEqual(await v.parseNotification(pubsub(voided()), ok), { kind: 'refund', eventId: 'm-1', transactionId: 'GPA.1' });
  await assert.rejects(v.parseNotification(pubsub(voided()), { query: { token: 'wrong' } }), { status: 401 });
  await assert.rejects(v.parseNotification(pubsub(voided())), { status: 401 });
  await assert.rejects(v.parseNotification(Buffer.from('nope'), ok), { status: 400 });
  await assert.rejects(google({ notificationToken: null }).parseNotification(pubsub(voided()), ok), { status: 503 });
  assert.equal((await v.parseNotification(pubsub(voided('GPA.1', { productType: 1 })), ok)).kind, 'ignore');
  assert.equal((await v.parseNotification(pubsub({ packageName: 'in.zludo.app', testNotification: { version: '1.0' } }), ok)).kind, 'ignore');
  assert.equal((await v.parseNotification(pubsub({ ...voided(), packageName: 'com.other' }), ok)).kind, 'ignore');
});

test('store notifications are read from the environment and combined per platform', { skip: SKIP_APPLE }, () => {
  const chain = makeChain();
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'zludo-cfg-'));
  fs.writeFileSync(path.join(dir, 'root.pem'), chain.root);
  const base = { GOOGLE_PLAY_PACKAGE_NAME: 'in.zludo.app', GOOGLE_PLAY_SERVICE_ACCOUNT_JSON: JSON.stringify(serviceAccount) };
  const apple = { APP_STORE_BUNDLE_ID: BUNDLE, APP_STORE_ISSUER_ID: 'i', APP_STORE_KEY_ID: 'k', APP_STORE_PRIVATE_KEY: apiPem, APP_STORE_ROOT_CA_FILES: path.join(dir, 'root.pem') };
  const both = loadBillingConfig({ ...base, ...apple, GOOGLE_PLAY_RTDN_TOKEN: RTDN_TOKEN });
  assert.equal(both.warnings.length, 0);
  assert.equal(both.storeBilling.supports('google_play'), true);
  assert.equal(both.storeBilling.supports('app_store'), true);
  const onlyApple = loadBillingConfig(apple);
  assert.equal(onlyApple.storeBilling.supports('app_store'), true);
  assert.equal(onlyApple.storeBilling.supports('google_play'), false);
  assert.match(loadBillingConfig(base).warnings.join(' '), /GOOGLE_PLAY_RTDN_TOKEN/);
  const partial = loadBillingConfig({ APP_STORE_BUNDLE_ID: BUNDLE });
  assert.equal(partial.storeBilling.enabled, false);
  assert.match(partial.warnings.join(' '), /App Store billing is not enabled/);
  const noRoot = loadBillingConfig({ ...apple, APP_STORE_ROOT_CA_FILES: '' });
  assert.equal(noRoot.storeBilling.enabled, false);
  const { APP_STORE_ROOT_CA_FILES: _unused, ...rest } = apple;
  const viaPem = loadBillingConfig({ ...rest, APP_STORE_ROOT_CA_PEM: chain.root.toString().replace(/\n/g, '\\n') });
  assert.equal(viaPem.storeBilling.enabled, true);
  fs.rmSync(dir, { recursive: true, force: true });
});

// ---- through the API: a refund by the store ends the plan -----------------------

const plans = [
  { id: 'gp', name: 'GP', priceInr: 99, durationDays: 30, contactLimit: null, benefits: [], billingProvider: 'google_play', googleProductId: 'zludo_gp' },
  { id: 'ap', name: 'AP', priceInr: 99, durationDays: 30, contactLimit: null, benefits: [], billingProvider: 'app_store', appleProductId: 'zludo_ap' },
];

async function boot(t, storeBilling) {
  const app = createServer({ plans, workers: [], storeBilling });
  await new Promise((r) => app.server.listen(0, '127.0.0.1', r));
  t.after(() => app.server.close());
  const base = `http://127.0.0.1:${app.server.address().port}`;
  const call = async (method, p, body, headers = {}) => {
    const res = await globalThis.fetch(base + p, {
      method,
      headers: { Authorization: 'Bearer business:b1', ...headers },
      body: body && (Buffer.isBuffer(body) ? body : JSON.stringify(body)),
    });
    return { status: res.status, body: await res.json().catch(() => null) };
  };
  const hook = (p, raw) => globalThis.fetch(base + p, { method: 'POST', body: raw }).then(async (r) => ({ status: r.status, body: await r.json() }));
  return { call, hook };
}

async function buy({ call }, planId, platform, receipt) {
  const order = await call('POST', '/subscription/purchases', { planId }, { 'Idempotency-Key': `key-${planId}-000001`, 'x-platform': platform });
  assert.equal(order.status, 201);
  const paid = await call('POST', `/subscription/purchases/${order.body.orderId}/store-receipt`, receipt);
  assert.equal(paid.status, 200);
  assert.equal((await call('GET', '/subscription')).body.state, 'active');
  return order.body.orderId;
}

test('a Google Play refund notification ends the plan once and tells the business', async (t) => {
  const api = await boot(t, google());
  await buy(api, 'gp', 'android', { platform: 'google_play', productId: 'zludo_gp', token: 'tok-1' });
  const url = `/webhooks/google-play?token=${RTDN_TOKEN}`;

  assert.equal((await api.hook('/webhooks/google-play?token=bad', pubsub(voided()))).status, 401);
  assert.equal((await api.call('GET', '/subscription')).body.state, 'active');

  const done = await api.hook(url, pubsub(voided()));
  assert.equal(done.status, 200);
  const sub = (await api.call('GET', '/subscription')).body;
  assert.notEqual(sub.state, 'active');
  assert.equal(sub.endReason, 'refunded');
  const pay = (await api.call('GET', '/payments/history')).body.payments[0];
  assert.equal(pay.status, 'refunded');
  assert.equal(pay.refundedAmountInr, 99);

  const again = await api.hook(url, pubsub(voided()));
  assert.equal(again.body.duplicate, true);
  const inbox = (await api.call('GET', '/notifications')).body.notifications;
  assert.equal(inbox.filter((n) => n.kind === 'payment_refunded').length, 1);

  // A second message for the same order changes nothing, and an unknown order is acknowledged.
  assert.equal((await api.hook(url, pubsub(voided(), 'm-2'))).status, 200);
  assert.equal((await api.hook(url, pubsub(voided('GPA.unknown'), 'm-3'))).status, 200);
  assert.equal((await api.call('GET', '/notifications')).body.notifications.filter((n) => n.kind === 'payment_refunded').length, 1);
});

test('notification routes answer 404 for a store that is not configured', async (t) => {
  const api = await boot(t, google());
  assert.equal((await api.hook('/webhooks/app-store', Buffer.from('{}'))).status, 404);
  const none = await boot(t, undefined);
  assert.equal((await none.hook('/webhooks/google-play?token=x', pubsub(voided()))).status, 404);
});

test('an App Store refund notification ends the plan', { skip: SKIP_APPLE }, async (t) => {
  const chain = makeChain();
  const { verifier } = appleFixture(chain);
  const api = await boot(t, combineStoreBilling([google(), verifier]));
  await buy(api, 'ap', 'ios', { platform: 'app_store', productId: 'zludo_ap', token: 'T-1' });
  const signed = (type, uuid) => Buffer.from(JSON.stringify({
    signedPayload: sign(chain, {
      notificationType: type,
      notificationUUID: uuid,
      data: { bundleId: BUNDLE, environment: 'Production', signedTransactionInfo: sign(chain, { transactionId: 'T-1', productId: 'zludo_ap', bundleId: BUNDLE, environment: 'Production' }) },
    }),
  }));
  assert.equal((await api.hook('/webhooks/app-store', Buffer.from(JSON.stringify({ signedPayload: 'x.y.z' })))).status, 401);
  assert.equal((await api.hook('/webhooks/app-store', signed('DID_RENEW', 'u-0'))).body.ignored, true);
  assert.equal((await api.call('GET', '/subscription')).body.state, 'active');
  assert.equal((await api.hook('/webhooks/app-store', signed('REFUND', 'u-1'))).status, 200);
  const sub = (await api.call('GET', '/subscription')).body;
  assert.equal(sub.endReason, 'refunded');
  assert.equal((await api.call('GET', '/payments/history')).body.payments[0].status, 'refunded');
});
