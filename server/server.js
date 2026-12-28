"use strict";
// Zludo backend. Without MONGODB_URI it runs entirely in memory, with a dev
// token (`business:<id>[:subscribed]` or `worker:<id>`) standing in for login, for
// local development and end-to-end tests. With MONGODB_URI, workers, plans,
// subscriptions and contact usage live in MongoDB and users sign in with a
// phone one-time code. Subscriptions become active only through a verified payment.
const http = require("node:http");
const crypto = require("node:crypto");
const { createAdminApi } = require("./admin/api");
const { openDatabase, prepareDatabase } = require("./admin/database");
const { createMemoryStore } = require("./mobile/store-memory");
const { createMongoStore } = require("./mobile/store-mongo");
const { createMobileAuth } = require("./mobile/auth");
const { createMobileAccount } = require("./mobile/account");
const { createOtpProvider } = require("./mobile/otp-provider");
const { createDisabledStoreBilling, PLATFORMS } = require("./mobile/store-billing");
const { createBillingService } = require("./billing/service");
const { createReferenceProvider } = require("./billing/providers");
const { loadBillingConfig } = require("./billing/config");

// Sample catalogue; a real deployment loads plans from its own store.
const DEFAULT_PLANS = [
  {
    id: "monthly",
    name: "Monthly",
    priceInr: 199,
    durationDays: 30,
    contactLimit: null,
    benefits: ["Call any available worker"],
    recommended: false,
  },
  {
    id: "quarterly",
    name: "Quarterly",
    priceInr: 499,
    durationDays: 90,
    contactLimit: null,
    benefits: ["Call any available worker", "Save 16%"],
    recommended: true,
  },
  {
    id: "yearly",
    name: "Yearly",
    priceInr: 1499,
    durationDays: 365,
    contactLimit: null,
    benefits: ["Call any available worker", "Best value"],
    recommended: false,
  },
];

const SKILLS = [
  "electrician",
  "plumber",
  "painter",
  "carpenter",
  "mason",
  "constructionWorker",
  "welder",
  "driver",
  "cleaning",
  "gardener",
  "helper",
  "loading",
  "mechanic",
  "farm",
];

function createServer(options = {}) {
  const ttlSeconds = options.ttlSeconds ?? 120;
  const createLimit = options.createLimit ?? 10;
  const log = options.log ?? (() => {});
  const now = options.now ?? Date.now;
  const plans = options.plans ?? DEFAULT_PLANS;
  const purchaseLimit = options.purchaseLimit ?? 5;
  const contactRateLimit = options.contactRateLimit ?? 30;
  const pendingPaymentMs = (options.pendingPaymentSeconds ?? 1800) * 1000;
  const webhookSecret = options.paymentWebhookSecret ?? null;
  const adminApi = options.adminApi ?? null;
  const allowDevTokens = options.allowDevTokens ?? true;
  const mobileAuth = options.mobileAuth ?? null;
  const mobileAccount = options.mobileAccount ?? null;
  const storeBilling = options.storeBilling ?? createDisabledStoreBilling();
  const checkoutUrl =
    options.checkoutUrl ??
    ((purchase) => `https://pay.example.invalid/checkout/${purchase.id}`);

  const store =
    options.store ??
    createMemoryStore({
      workers: options.workers ?? [],
      plans,
      skillIds: SKILLS,
      now,
    });
  // Without an injected service the reference provider is used (development and
  // tests); extra providers can be injected through `paymentProviders`.
  const billing =
    options.billing ??
    createBillingService({
      store,
      providers: [
        createReferenceProvider({ webhookSecret, checkoutUrl }),
        ...(options.paymentProviders ?? []),
      ],
      storeBilling,
      now,
      log,
      pendingPaymentMs,
      reconcileEveryMs: options.reconcileEveryMs,
      externalPlatforms: options.externalPlatforms,
    });
  const requests = new Map();
  const byKey = new Map();
  const createdAt = new Map();
  const watchers = new Map();
  const purchaseTimes = new Map();
  const contactTimes = new Map();
  const incomingWatchers = new Map();

  function audit(event, request) {
    log(
      JSON.stringify({
        event,
        request: request.id,
        status: request.status,
        at: new Date().toISOString(),
      }),
    );
  }

  async function auth(req) {
    const header = req.headers.authorization ?? "";
    if (!header.startsWith("Bearer ")) return null;
    const token = header.slice(7);
    if (mobileAuth) {
      const session = await mobileAuth.authenticate(token);
      if (session) return session;
    }
    if (!allowDevTokens) return null;
    const [role, id, flag] = token.split(":");
    if (role === "business" && id) {
      // Dev shortcut: this token starts the business with an active plan.
      if (flag === "subscribed") await store.devSubscribe?.(id);
      return { role, id };
    }
    if (role === "worker" && /^\d{1,15}$/.test(id ?? "") && (await store.getWorker(Number(id)))) {
      return { role, id: Number(id) };
    }
    return null;
  }

  function sweep() {
    const t = Date.now();
    for (const r of requests.values()) {
      if (r.status === "pending" && t >= r.expiresAt) settle(r, "expired");
    }
  }

  const expirePurchases = billing.expire;
  const isActive = billing.isActive;
  const subscriptionView = billing.subscriptionView;

  function withinRate(map, key, limit) {
    const minute = Date.now() - 60000;
    const recent = (map.get(key) ?? []).filter((t) => t > minute);
    if (recent.length >= limit) {
      map.set(key, recent);
      return false;
    }
    map.set(key, [...recent, Date.now()]);
    return true;
  }

  function view(r, forWorker) {
    const out = {
      id: r.id,
      workerId: r.workerId,
      skillId: r.skillId,
      status: r.status,
      areaName: r.areaName,
    };
    if (forWorker) out.businessName = r.businessName;
    if (r.status === "pending") {
      out.expiresInSeconds = Math.max(
        0,
        Math.ceil((r.expiresAt - Date.now()) / 1000),
      );
    }
    return out;
  }

  function push(r) {
    for (const res of watchers.get(r.id) ?? []) send(res, view(r, false));
    for (const res of incomingWatchers.get(r.workerId) ?? [])
      send(res, view(r, true));
    if (r.status !== "pending") {
      for (const res of watchers.get(r.id) ?? []) res.end();
      watchers.delete(r.id);
    }
  }

  function send(res, payload) {
    res.write(`data: ${JSON.stringify(payload)}\n\n`);
  }

  function settle(r, status) {
    if (r.status !== "pending") return false;
    r.status = status;
    audit(status, r);
    push(r);
    return true;
  }

  const cell = (n) => Math.round(n * 100) / 100;

  const isCoordinate = (lat, lng) =>
    typeof lat === "number" &&
    typeof lng === "number" &&
    lat >= -90 &&
    lat <= 90 &&
    lng >= -180 &&
    lng <= 180;

  const workerSelf = (w) => ({
    id: w.id,
    name: w.name,
    phone: w.phone,
    skillIds: w.skills,
    available: w.available,
    allowContact: w.allowContact,
    latitude: w.lat,
    longitude: w.lng,
    photoUrl: w.photoUrl ?? null,
  });

  function readRaw(req) {
    return new Promise((resolve, reject) => {
      let size = 0;
      const chunks = [];
      req.on("data", (c) => {
        size += c.length;
        if (size > 16 * 1024) {
          reject(new Error("too large"));
          req.destroy();
        } else {
          chunks.push(c);
        }
      });
      req.on("end", () => resolve(Buffer.concat(chunks)));
      req.on("error", reject);
    });
  }

  function readBinary(req, max) {
    return new Promise((resolve, reject) => {
      let size = 0;
      const chunks = [];
      req.on("data", (c) => {
        size += c.length;
        if (size > max) {
          reject(new Error("too large"));
        } else if (size <= max) {
          chunks.push(c);
        }
      });
      req.on("end", () => resolve(Buffer.concat(chunks)));
      req.on("error", reject);
    });
  }

  function parseJson(raw) {
    if (raw.length === 0) return {};
    try {
      return JSON.parse(raw.toString("utf8"));
    } catch {
      throw new Error("bad json");
    }
  }

  async function readJson(req) {
    return parseJson(await readRaw(req));
  }

  function reply(res, status, body) {
    const text = body === undefined ? "" : JSON.stringify(body);
    res.writeHead(status, {
      "Content-Type": "application/json",
      "Cache-Control": "no-store",
    });
    res.end(text);
  }

  function stream(res) {
    res.writeHead(200, {
      "Content-Type": "text/event-stream",
      "Cache-Control": "no-store",
      Connection: "keep-alive",
    });
    res.write(": open\n\n");
    const beat = setInterval(() => res.write(": hb\n\n"), 20000);
    res.on("close", () => clearInterval(beat));
  }

  function remember(map, key, res) {
    if (!map.has(key)) map.set(key, new Set());
    map.get(key).add(res);
    res.on("close", () => map.get(key)?.delete(res));
  }

  async function handle(req, res) {
    const url = new URL(req.url, "http://localhost");
    const path = url.pathname;
    sweep();

    if (req.method === "GET" && path === "/health/live") {
      return reply(res, 200, { status: "ok" });
    }
    if (req.method === "GET" && path === "/health/ready") {
      try {
        await store.ping?.();
        return reply(res, 200, { status: "ready" });
      } catch {
        return reply(res, 503, { status: "unavailable" });
      }
    }

    if (path.startsWith("/api/admin/v1/")) {
      if (!adminApi) {
        return reply(res, 503, {
          error: {
            code: "admin_unavailable",
            message: "Administrator services are not configured.",
          },
        });
      }
      if (await adminApi.handle(req, res, url)) return;
    }

    // Payment providers call these; they carry no user token, only a signature.
    // `/webhooks/payment` is the generic signed-JSON contract kept for the reference provider.
    const hook = path.match(/^\/webhooks\/(payment|razorpay)$/);
    if (req.method === "POST" && hook) {
      const out = await billing.handleWebhook(
        hook[1] === "payment" ? "reference" : hook[1],
        await readRaw(req),
        req.headers,
      );
      return reply(res, out.status, out.body);
    }

    const storeHook = path.match(/^\/webhooks\/(google-play|app-store)$/);
    if (req.method === "POST" && storeHook) {
      let raw;
      try {
        raw = await readBinary(req, 64 * 1024);
      } catch {
        return reply(res, 413, { error: "too large" });
      }
      const out = await billing.handleStoreNotification(
        storeHook[1] === "google-play" ? "google_play" : "app_store",
        raw,
        { query: Object.fromEntries(url.searchParams) },
      );
      return reply(res, out.status, out.body);
    }

    if (mobileAuth && path.startsWith("/auth/")) {
      const routes = {
        "/auth/otp/request": (b) => mobileAuth.requestCode(b),
        "/auth/otp/verify": (b) => mobileAuth.verifyCode(b),
        "/auth/refresh": (b) => mobileAuth.refresh(b),
      };
      if (req.method === "POST" && routes[path]) {
        const out = await routes[path](await readJson(req));
        return reply(res, out.status, out.body);
      }
      if (req.method === "POST" && path === "/auth/logout") {
        const session = await auth(req);
        if (session?.sessionId) await mobileAuth.logout(session);
        return reply(res, 204);
      }
    }

    // Profile pictures are public by an unguessable link so the app can show them
    // like any image; the link changes on every upload.
    if (mobileAccount && req.method === "GET" && path.startsWith("/photos/")) {
      const photo = await mobileAccount.readPhoto(path.slice("/photos/".length));
      if (!photo) return reply(res, 404, { error: "not found" });
      res.writeHead(200, {
        "Content-Type": photo.mime,
        "Content-Length": photo.bytes.length,
        "Cache-Control": "public, max-age=31536000, immutable",
        "X-Content-Type-Options": "nosniff",
        "Content-Security-Policy": "default-src 'none'",
      });
      return res.end(photo.bytes);
    }

    // Skill pictures carry no personal data; the link changes when the image does.
    if (adminApi && req.method === "GET" && path.startsWith("/skill-images/")) {
      const image = await adminApi.publicSkillImage(
        path.slice("/skill-images/".length).split("/")[0],
      );
      if (!image) return reply(res, 404, { error: "not found" });
      res.writeHead(200, {
        "Content-Type": image.mime,
        "Content-Length": image.bytes.length,
        "Cache-Control": "public, max-age=86400",
        "X-Content-Type-Options": "nosniff",
        "Content-Security-Policy": "default-src 'none'",
      });
      return res.end(image.bytes);
    }

    const user = await auth(req);
    if (!user) return reply(res, 401, { error: "unauthorized" });

    if (mobileAccount && path === "/me/photo" && user.userId) {
      if (req.method === "PUT") {
        let bytes;
        try {
          bytes = await readBinary(req, 2 * 1024 * 1024);
        } catch {
          // Answer first, then drop the rest of the upload.
          res.setHeader("Connection", "close");
          res.on("finish", () => req.destroy());
          return reply(res, 413, { error: "invalid_photo" });
        }
        const out = await mobileAccount.putPhoto(user, bytes);
        return reply(res, out.status, out.body);
      }
      if (req.method === "DELETE") {
        const out = await mobileAccount.removePhoto(user);
        return reply(res, out.status, out.body);
      }
    }

    if (mobileAccount && (path === "/me" || path.startsWith("/account/"))) {
      if (!user.userId) return reply(res, 403, { error: "forbidden" });
      let out = null;
      const object = async () => {
        const b = await readJson(req);
        return b && typeof b === "object" && !Array.isArray(b) ? b : {};
      };
      if (req.method === "GET" && path === "/me") out = await mobileAccount.me(user);
      else if (req.method === "PATCH" && path === "/me")
        out = await mobileAccount.updateMe(user, await object());
      else if (req.method === "POST") {
        const routes = {
          "/account/phone-change": mobileAccount.beginPhoneChange,
          "/account/phone-change/verify": mobileAccount.verifyPhoneChange,
          "/account/otp/resend": mobileAccount.resend,
          "/account/deletion/otp": mobileAccount.startDeletion,
          "/account/deletion/verify": mobileAccount.verifyDeletion,
          "/account/deletion": mobileAccount.deleteAccount,
        };
        if (routes[path]) out = await routes[path](user, await object());
      }
      if (out) return reply(res, out.status, out.body);
    }

    if (req.method === "GET" && path === "/skills") {
      const catalog = adminApi
        ? await adminApi.publicSkills()
        : { skillIds: await store.activeSkillIds() };
      return reply(res, 200, catalog);
    }

    if (req.method === "POST" && path === "/workers/search") {
      if (user.role !== "business")
        return reply(res, 403, { error: "forbidden" });
      const b = await readJson(req);
      const known = await store.activeSkillIds();
      const wanted = Array.isArray(b.skillIds)
        ? b.skillIds.filter((s) => known.includes(s))
        : [];
      const radius = [5, 10, 20].includes(b.radiusKm) ? b.radiusKm : 5;
      if (wanted.length === 0) return reply(res, 400, { error: "skills" });
      const origin =
        isCoordinate(b.latitude, b.longitude)
          ? { lat: b.latitude, lng: b.longitude }
          : (options.defaultCentre ?? { lat: 12.97, lng: 77.59 });
      const size = Math.min(Math.max(Number(b.pageSize) || 10, 1), 50);
      const offset = /^\d{1,6}$/.test(b.cursor ?? "") ? Number(b.cursor) : 0;
      const { workers: page, total } = await store.searchWorkers({
        skillIds: wanted,
        origin,
        radiusKm: radius,
        offset,
        limit: size,
      });
      return reply(res, 200, {
        workers: page.map((w) => ({
          id: w.id,
          name: w.name,
          photoUrl: w.photoUrl ?? null,
          skillIds: w.skills,
          distanceKm: Math.round(w.distance * 10) / 10,
          availableToday: true,
          allowContact: w.allowContact,
          approximatePosition: {
            latitude: cell(w.lat),
            longitude: cell(w.lng),
          },
        })),
        nextCursor: offset + size < total ? String(offset + size) : null,
      });
    }

    if (req.method === "GET" && path === "/subscription") {
      if (user.role !== "business")
        return reply(res, 403, { error: "forbidden" });
      return reply(res, 200, await subscriptionView(user.id));
    }

    if (req.method === "GET" && path === "/notifications") {
      if (user.role !== "business")
        return reply(res, 403, { error: "forbidden" });
      return reply(res, 200, await billing.inbox(user.id));
    }

    if (req.method === "POST" && path === "/notifications/read") {
      if (user.role !== "business")
        return reply(res, 403, { error: "forbidden" });
      const b = await readJson(req);
      const ids =
        Array.isArray(b.ids) && b.ids.length <= 100 && b.ids.every((i) => typeof i === "string" && i.length <= 64)
          ? b.ids
          : null;
      if (b.ids !== undefined && !ids) return reply(res, 400, { error: "ids" });
      await billing.markRead(user.id, ids);
      return reply(res, 200, await billing.inbox(user.id));
    }

    if (req.method === "GET" && path === "/subscription/plans") {
      if (user.role !== "business")
        return reply(res, 403, { error: "forbidden" });
      return reply(res, 200, { plans: await store.listPlans() });
    }

    if (req.method === "POST" && path === "/subscription/purchases") {
      if (user.role !== "business")
        return reply(res, 403, { error: "forbidden" });
      const key = req.headers["idempotency-key"];
      if (typeof key !== "string" || key.length < 8 || key.length > 100) {
        return reply(res, 400, { error: "idempotency key" });
      }
      const earlier = await store.findPurchaseByKey(user.id, key);
      if (earlier) return reply(res, 200, await billing.replayView(earlier));
      const b = await readJson(req);
      const plan =
        typeof b.planId === "string" ? await store.getPlan(b.planId) : null;
      if (!plan) return reply(res, 400, { error: "unknown plan" });
      if (!withinRate(purchaseTimes, user.id, purchaseLimit)) {
        return reply(res, 429, { error: "rate limited" });
      }
      const platform = ["android", "ios", "web"].includes(req.headers["x-platform"])
        ? req.headers["x-platform"]
        : "unknown";
      const out = await billing.start({ businessId: user.id, plan, key, platform });
      return reply(res, out.status, out.body);
    }

    if (req.method === "GET" && (path === "/subscription/history" || path === "/payments/history")) {
      if (user.role !== "business")
        return reply(res, 403, { error: "forbidden" });
      const all = await billing.history(user.id);
      return reply(
        res,
        200,
        path === "/payments/history"
          ? { payments: all.payments }
          : { subscriptions: all.subscriptions },
      );
    }

    if (req.method === "POST" && path === "/subscription/restore") {
      if (user.role !== "business")
        return reply(res, 403, { error: "forbidden" });
      const b = await readJson(req);
      const text = (v) => typeof v === "string" && v.length > 0 && v.length <= 8192;
      if (!PLATFORMS.includes(b.platform) || !text(b.productId) || !text(b.token)) {
        return reply(res, 400, { error: "receipt" });
      }
      const out = await billing.restore({
        businessId: user.id,
        platform: b.platform,
        productId: b.productId,
        token: b.token,
      });
      return reply(res, out.status, out.body);
    }

    let m = path.match(/^\/subscription\/purchases\/([\w-]+)$/);
    if (req.method === "GET" && m) {
      await expirePurchases();
      let purchase =
        user.role === "business" ? await store.getPurchase(m[1]) : null;
      if (!purchase || purchase.businessId !== user.id) {
        return reply(res, 404, { error: "not found" });
      }
      purchase = await billing.reconcile(purchase);
      return reply(res, 200, billing.orderView(purchase));
    }

    // The customer abandons an unpaid checkout. A payment confirmed later by the
    // provider still settles the order.
    m = path.match(/^\/subscription\/purchases\/([\w-]+)\/cancel$/);
    if (req.method === "POST" && m) {
      const purchase =
        user.role === "business" ? await store.getPurchase(m[1]) : null;
      if (!purchase || purchase.businessId !== user.id) {
        return reply(res, 404, { error: "not found" });
      }
      const moved = await billing.cancelPending(purchase);
      if (!moved) return reply(res, 409, { error: "not_pending" });
      return reply(res, 200, billing.orderView(moved));
    }

    // Settles a pending purchase from a store receipt, only if the store itself
    // confirms it. The default provider is disabled and confirms nothing.
    m = path.match(/^\/subscription\/purchases\/([\w-]+)\/store-receipt$/);
    if (req.method === "POST" && m) {
      if (user.role !== "business")
        return reply(res, 403, { error: "forbidden" });
      if (!storeBilling.enabled)
        return reply(res, 501, { error: "store_billing_unavailable" });
      await expirePurchases();
      const purchase = await store.getPurchase(m[1]);
      if (!purchase || purchase.businessId !== user.id) {
        return reply(res, 404, { error: "not found" });
      }
      if (!["created", "pending", "processing"].includes(purchase.status))
        return reply(res, 409, { error: "not_pending" });
      const b = await readJson(req);
      const text = (v) => typeof v === "string" && v.length > 0 && v.length <= 8192;
      if (!PLATFORMS.includes(b.platform) || !text(b.productId) || !text(b.token)) {
        return reply(res, 400, { error: "receipt" });
      }
      if (storeBilling.supports && !storeBilling.supports(b.platform))
        return reply(res, 501, { error: "store_billing_unavailable" });
      let verdict;
      try {
        verdict = await storeBilling.verify({
          platform: b.platform,
          productId: b.productId,
          token: b.token,
          planId: purchase.planId,
        });
      } catch {
        return reply(res, 502, { error: "store_unavailable" });
      }
      if (
        verdict?.ok !== true ||
        typeof verdict.transactionId !== "string" ||
        verdict.transactionId.length === 0
      ) {
        return reply(res, 402, { error: "receipt_invalid" });
      }
      const sub = await store.activatePurchase(purchase.id, {
        storeTransactionId: verdict.transactionId,
      });
      if (!sub) return reply(res, 409, { error: "already_used" });
      await billing.notifyPaid(purchase);
      log(
        JSON.stringify({
          event: "subscription",
          business: purchase.businessId,
          plan: purchase.planId,
          via: b.platform,
        }),
      );
      return reply(res, 200, { status: "paid" });
    }

    m = path.match(/^\/workers\/(\d{1,15})\/contact$/);
    if (req.method === "POST" && m) {
      if (user.role !== "business")
        return reply(res, 403, { error: "forbidden" });
      // Entitlement first, so a business without a plan learns nothing about worker ids.
      const sub = await store.currentSubscription(user.id);
      if (!isActive(sub)) return reply(res, 402, { error: "subscribe" });
      const w = await store.getWorker(Number(m[1]));
      if (!w || !w.listed) return reply(res, 404, { error: "not found" });
      if (!w.allowContact) return reply(res, 403, { error: "not sharing" });
      if (!withinRate(contactTimes, user.id, contactRateLimit)) {
        return reply(res, 429, { error: "rate limited" });
      }
      // Repeat contacts are free; a new worker beyond the plan limit is refused.
      if (!(await store.recordContact(sub.id, w.id))) {
        return reply(res, 402, { error: "limit_reached" });
      }
      log(
        JSON.stringify({ event: "contact", worker: w.id, business: user.id }),
      );
      return reply(res, 200, { phoneNumber: w.phone });
    }

    if (path === "/workers/me" || path.startsWith("/workers/me/")) {
      if (user.role !== "worker")
        return reply(res, 403, { error: "forbidden" });

      if (req.method === "GET" && path === "/workers/me") {
        const w = await store.getWorker(user.id);
        return w ? reply(res, 200, workerSelf(w)) : reply(res, 404, { error: "not found" });
      }

      if (req.method === "POST" && path === "/workers/me/availability") {
        const b = await readJson(req);
        const available = await store.setAvailability(user.id, b.available === true);
        return reply(res, 200, { available });
      }

      if (req.method === "PUT" && path === "/workers/me/skills") {
        const b = await readJson(req);
        const known = await store.activeSkillIds();
        const ids = Array.isArray(b.skillIds) ? [...new Set(b.skillIds)] : null;
        if (!ids || ids.length > 20 || !ids.every((s) => known.includes(s))) {
          return reply(res, 400, { error: "skills" });
        }
        await store.setWorkerSkills(user.id, ids);
        return reply(res, 200, { skillIds: ids.sort() });
      }

      if (req.method === "PUT" && path === "/workers/me/profile") {
        const b = await readJson(req);
        const patch = {};
        if (b.name !== undefined) {
          const name = typeof b.name === "string" ? b.name.trim() : "";
          if (name.length < 1 || name.length > 120)
            return reply(res, 400, { error: "name" });
          patch.name = name;
        }
        if (b.allowContact !== undefined) {
          if (typeof b.allowContact !== "boolean")
            return reply(res, 400, { error: "allowContact" });
          patch.allowContact = b.allowContact;
        }
        if (b.latitude !== undefined || b.longitude !== undefined) {
          if (!isCoordinate(b.latitude, b.longitude))
            return reply(res, 400, { error: "location" });
          patch.lat = b.latitude;
          patch.lng = b.longitude;
        }
        const w = await store.updateWorkerProfile(user.id, patch);
        return w ? reply(res, 200, workerSelf(w)) : reply(res, 404, { error: "not found" });
      }
    }

    if (req.method === "POST" && path === "/requests") {
      if (user.role !== "business")
        return reply(res, 403, { error: "forbidden" });
      const key = req.headers["idempotency-key"];
      if (typeof key !== "string" || key.length < 8 || key.length > 100) {
        return reply(res, 400, { error: "idempotency key" });
      }
      const scoped = `${user.id}:${key}`;
      if (byKey.has(scoped))
        return reply(res, 200, view(byKey.get(scoped), false));
      const b = await readJson(req);
      const w =
        Number.isSafeInteger(b.workerId) ? await store.getWorker(b.workerId) : null;
      if (!w || !w.listed || !w.available || !w.skills.includes(b.skillId)) {
        return reply(res, 409, { error: "not available" });
      }
      for (const r of requests.values()) {
        if (
          r.businessId === user.id &&
          r.workerId === w.id &&
          r.status === "pending"
        ) {
          byKey.set(scoped, r);
          return reply(res, 200, view(r, false));
        }
      }
      const minute = Date.now() - 60000;
      const recent = [...(createdAt.get(user.id) ?? [])].filter(
        (t) => t > minute,
      );
      if (recent.length >= createLimit)
        return reply(res, 429, { error: "rate limited" });
      createdAt.set(user.id, [...recent, Date.now()]);
      const r = {
        id: crypto.randomUUID(),
        businessId: user.id,
        businessName: options.businessNames?.[user.id] ?? `Business ${user.id}`,
        workerId: w.id,
        skillId: b.skillId,
        areaName:
          typeof b.areaName === "string" ? b.areaName.slice(0, 80) : null,
        status: "pending",
        expiresAt: Date.now() + ttlSeconds * 1000,
      };
      requests.set(r.id, r);
      byKey.set(scoped, r);
      audit("created", r);
      push(r);
      return reply(res, 201, view(r, false));
    }

    if (req.method === "GET" && path === "/requests/incoming") {
      if (user.role !== "worker")
        return reply(res, 403, { error: "forbidden" });
      const open = [...requests.values()].filter(
        (r) => r.workerId === user.id && r.status === "pending",
      );
      return reply(res, 200, { requests: open.map((r) => view(r, true)) });
    }

    if (req.method === "GET" && path === "/requests/incoming/events") {
      if (user.role !== "worker")
        return reply(res, 403, { error: "forbidden" });
      stream(res);
      // Current open requests first, so nothing sent while connecting is missed.
      for (const r of requests.values()) {
        if (r.workerId === user.id && r.status === "pending")
          send(res, view(r, true));
      }
      remember(incomingWatchers, user.id, res);
      return;
    }

    m = path.match(
      /^\/requests\/([\w-]+)(?:\/(cancel|accept|decline|events))?$/,
    );
    if (m) {
      const r = requests.get(m[1]);
      const owner =
        r &&
        ((user.role === "business" && r.businessId === user.id) ||
          (user.role === "worker" && r.workerId === user.id));
      if (!owner) return reply(res, 404, { error: "not found" });
      const forWorker = user.role === "worker";
      const action = m[2];
      if (req.method === "GET" && !action)
        return reply(res, 200, view(r, forWorker));
      if (req.method === "GET" && action === "events") {
        if (user.role !== "business")
          return reply(res, 403, { error: "forbidden" });
        stream(res);
        send(res, view(r, false));
        if (r.status === "pending") remember(watchers, r.id, res);
        else res.end();
        return;
      }
      if (req.method === "POST" && action) {
        const allowed =
          action === "cancel" ? !forWorker : forWorker && action !== "events";
        if (!allowed) return reply(res, 403, { error: "forbidden" });
        const next = {
          cancel: "cancelled",
          accept: "accepted",
          decline: "declined",
        }[action];
        if (!settle(r, next)) return reply(res, 410, { error: "gone" });
        return reply(res, 200, view(r, forWorker));
      }
    }

    reply(res, 404, { error: "not found" });
  }

  const server = http.createServer((req, res) => {
    handle(req, res).catch((e) => {
      const bad = e.message === "bad json" || e.message === "too large";
      if (!bad) log(JSON.stringify({ event: "error", message: e.message }));
      if (res.headersSent) return res.end();
      reply(res, bad ? 400 : 500, { error: "failed" });
    });
  });

  const timer = setInterval(sweep, 500);
  timer.unref();
  server.on("close", () => clearInterval(timer));
  return {
    server,
    store,
    workers: store.workers,
    requests,
    subscriptions: store.subscriptions,
    purchases: store.purchases,
  };
}

module.exports = { createServer, SKILLS, DEFAULT_PLANS };

if (require.main === module) {
  const fixtures = require("./dev-workers.json");
  async function start() {
    const database = await openDatabase();
    let adminApi = null;
    let store;
    let billing;
    let billingConfig = null;
    let mobileAuth = null;
    const production = process.env.NODE_ENV === "production";
    if (database) {
      if (production && !process.env.ADMIN_ORIGIN) {
        throw new Error("ADMIN_ORIGIN is required in production.");
      }
      await prepareDatabase(database.db);
      const { client, db, media } = database;
      store = createMongoStore({ client, db });
      const config = loadBillingConfig(process.env);
      billingConfig = config;
      for (const warning of config.warnings) console.warn(warning);
      billing = createBillingService({
        store,
        providers: config.providers,
        storeBilling: config.storeBilling,
        externalPlatforms: config.externalPlatforms,
        production: config.production,
        log: (line) => console.log(line),
      });
      adminApi = createAdminApi({ client, db, media, billing });
      if (process.env.SEED_DEV_WORKERS === "true") {
        if (production) throw new Error("SEED_DEV_WORKERS is not allowed in production.");
        await store.seedDevWorkers(fixtures);
      }
      const secretSource =
        process.env.MOBILE_AUTH_SECRET ?? process.env.ADMIN_ENCRYPTION_KEY;
      const otpProvider = createOtpProvider();
      if (secretSource && otpProvider) {
        const secret = crypto
          .createHmac("sha256", secretSource)
          .update("zludo-mobile-auth-v1")
          .digest();
        mobileAuth = createMobileAuth({
          client,
          db,
          otpProvider,
          secret,
          log: (line) => console.log(line),
        });
      } else {
        console.warn(
          "Mobile sign-in is disabled: set OTP_PROVIDER and MOBILE_AUTH_SECRET (or ADMIN_ENCRYPTION_KEY).",
        );
      }
    }
    const { server } = createServer({
      workers: fixtures,
      store,
      billing,
      storeBilling: billingConfig?.storeBilling,
      mobileAuth,
      mobileAccount: mobileAuth
        ? createMobileAccount({ db: database.db, auth: mobileAuth, media: database.media, log: (line) => console.log(line) })
        : null,
      ttlSeconds: Number(process.env.REQUEST_TTL_SECONDS ?? 120),
      paymentWebhookSecret: process.env.PAYMENT_WEBHOOK_SECRET,
      adminApi,
      // With a database, only real sessions are accepted; dev tokens are for the in-memory mode.
      allowDevTokens: !production && !database,
      log: (line) => console.log(line),
    });
    const port = Number(process.env.PORT ?? 8080);
    const host = process.env.HOST ?? "127.0.0.1";
    server.on("close", () => database?.close());
    server.listen(port, host, () =>
      console.log(
        `Zludo backend listening at http://${host}:${server.address().port}`,
      ),
    );
  }
  start().catch((error) => {
    console.error("Zludo backend startup failed:", error.message);
    process.exitCode = 1;
  });
}
