"use strict";
// Dependency-free reference backend for the KaamNow app contracts, used for
// local development and end-to-end tests. State is in memory; auth is a dev
// token (`business:<id>[:subscribed]` or `worker:<id>`) standing in for real login.
// Subscriptions become active only through a signed payment webhook.
const http = require("node:http");
const crypto = require("node:crypto");
const { createAdminApi } = require("./admin/api");
const { createAdminPool } = require("./admin/database");
const { migrate } = require("./admin/migrate");

const DAY_MS = 24 * 60 * 60 * 1000;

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
  const checkoutUrl =
    options.checkoutUrl ??
    ((purchase) => `https://pay.example.invalid/checkout/${purchase.id}`);

  const workers = new Map(
    (options.workers ?? []).map((w) => [
      w.id,
      { available: true, allowContact: true, listed: true, ...w },
    ]),
  );
  const requests = new Map();
  const byKey = new Map();
  const createdAt = new Map();
  const watchers = new Map();
  const subscriptions = new Map();
  const purchases = new Map();
  const purchaseKeys = new Map();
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

  function auth(req) {
    if (!allowDevTokens) return null;
    const header = req.headers.authorization ?? "";
    if (!header.startsWith("Bearer ")) return null;
    const [role, id, flag] = header.slice(7).split(":");
    if (role === "business" && id) {
      // Dev shortcut: this token starts the business with an active plan.
      if (flag === "subscribed" && !subscriptions.has(id)) {
        subscriptions.set(id, {
          planId: "dev",
          planName: "Dev plan",
          expiresAt: now() + 30 * DAY_MS,
          limit: null,
          contacted: new Set(),
          cancelled: false,
        });
      }
      return { role, id };
    }
    if (
      role === "worker" &&
      /^\d+$/.test(id ?? "") &&
      workers.has(Number(id))
    ) {
      return { role, id: Number(id) };
    }
    return null;
  }

  function sweep() {
    const t = Date.now();
    for (const r of requests.values()) {
      if (r.status === "pending" && t >= r.expiresAt) settle(r, "expired");
    }
    for (const p of purchases.values()) {
      if (p.status === "pending" && now() - p.createdAt >= pendingPaymentMs)
        p.status = "cancelled";
    }
  }

  function isActive(sub) {
    return Boolean(sub) && !sub.cancelled && sub.expiresAt > now();
  }

  function subscriptionView(businessId) {
    const sub = subscriptions.get(businessId);
    const waiting = [...purchases.values()].some(
      (p) => p.businessId === businessId && p.status === "pending",
    );
    let state = "notSubscribed";
    if (isActive(sub)) state = "active";
    else if (waiting) state = "paymentPending";
    else if (sub?.cancelled) state = "cancelled";
    else if (sub) state = "expired";
    const out = { state };
    if (sub) {
      out.planName = sub.planName;
      out.expiresAt = new Date(sub.expiresAt).toISOString();
      if (state === "active" && sub.limit != null) {
        out.contactsRemaining = Math.max(0, sub.limit - sub.contacted.size);
      }
    }
    return out;
  }

  // Only a verified payment event may call this; extends from the current end.
  function activate(purchase) {
    const plan = plans.find((p) => p.id === purchase.planId);
    const sub = subscriptions.get(purchase.businessId);
    const from = isActive(sub) ? sub.expiresAt : now();
    subscriptions.set(purchase.businessId, {
      planId: plan.id,
      planName: plan.name,
      expiresAt: from + plan.durationDays * DAY_MS,
      limit: plan.contactLimit ?? null,
      contacted: new Set(),
      cancelled: false,
    });
    purchase.status = "paid";
    log(
      JSON.stringify({
        event: "subscription",
        business: purchase.businessId,
        plan: plan.id,
      }),
    );
  }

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

  function distanceKm(a, b) {
    const rad = (d) => (d * Math.PI) / 180;
    const h =
      Math.sin(rad(b.lat - a.lat) / 2) ** 2 +
      Math.cos(rad(a.lat)) *
        Math.cos(rad(b.lat)) *
        Math.sin(rad(b.lng - a.lng) / 2) ** 2;
    return 6371 * 2 * Math.asin(Math.sqrt(h));
  }

  const cell = (n) => Math.round(n * 100) / 100;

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

  function validSignature(raw, header) {
    if (!webhookSecret || typeof header !== "string") return false;
    const expected = crypto
      .createHmac("sha256", webhookSecret)
      .update(raw)
      .digest();
    const given = Buffer.from(header, "hex");
    return (
      given.length === expected.length &&
      crypto.timingSafeEqual(given, expected)
    );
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

    // The payment provider calls this; it carries no user token, only a signature.
    if (req.method === "POST" && path === "/webhooks/payment") {
      const raw = await readRaw(req);
      if (!validSignature(raw, req.headers["x-signature"])) {
        return reply(res, 401, { error: "bad signature" });
      }
      const event = parseJson(raw);
      const purchase = purchases.get(event.orderId);
      if (!purchase) return reply(res, 404, { error: "not found" });
      if (purchase.status !== "pending") return reply(res, 200, { ok: true });
      if (event.status === "paid") {
        if (event.amountInr !== purchase.amountInr)
          return reply(res, 400, { error: "amount" });
        activate(purchase);
      } else if (event.status === "failed" || event.status === "cancelled") {
        purchase.status = event.status;
      } else {
        return reply(res, 400, { error: "status" });
      }
      return reply(res, 200, { ok: true });
    }

    const user = auth(req);
    if (!user) return reply(res, 401, { error: "unauthorized" });

    if (req.method === "GET" && path === "/skills") {
      const catalog = adminApi
        ? await adminApi.publicSkills()
        : { skillIds: SKILLS };
      return reply(res, 200, catalog);
    }

    if (req.method === "POST" && path === "/workers/search") {
      if (user.role !== "business")
        return reply(res, 403, { error: "forbidden" });
      const b = await readJson(req);
      const wanted = Array.isArray(b.skillIds)
        ? b.skillIds.filter((s) => SKILLS.includes(s))
        : [];
      const radius = [5, 10, 20].includes(b.radiusKm) ? b.radiusKm : 5;
      if (wanted.length === 0) return reply(res, 400, { error: "skills" });
      const origin =
        typeof b.latitude === "number" && typeof b.longitude === "number"
          ? { lat: b.latitude, lng: b.longitude }
          : (options.defaultCentre ?? { lat: 12.97, lng: 77.59 });
      const size = Math.min(Math.max(Number(b.pageSize) || 10, 1), 50);
      const offset = /^\d+$/.test(b.cursor ?? "") ? Number(b.cursor) : 0;
      const hits = [...workers.values()]
        .filter(
          (w) =>
            w.listed && w.available && w.skills.some((s) => wanted.includes(s)),
        )
        .map((w) => ({ w, d: distanceKm(origin, w) }))
        .filter(({ d }) => d <= radius)
        .sort((a, c) => a.d - c.d || a.w.id - c.w.id);
      const page = hits.slice(offset, offset + size);
      return reply(res, 200, {
        workers: page.map(({ w, d }) => ({
          id: w.id,
          name: w.name,
          skillIds: w.skills,
          distanceKm: Math.round(d * 10) / 10,
          availableToday: true,
          allowContact: w.allowContact,
          approximatePosition: {
            latitude: cell(w.lat),
            longitude: cell(w.lng),
          },
        })),
        nextCursor: offset + size < hits.length ? String(offset + size) : null,
      });
    }

    if (req.method === "GET" && path === "/subscription") {
      if (user.role !== "business")
        return reply(res, 403, { error: "forbidden" });
      return reply(res, 200, subscriptionView(user.id));
    }

    if (req.method === "GET" && path === "/subscription/plans") {
      if (user.role !== "business")
        return reply(res, 403, { error: "forbidden" });
      return reply(res, 200, { plans });
    }

    if (req.method === "POST" && path === "/subscription/purchases") {
      if (user.role !== "business")
        return reply(res, 403, { error: "forbidden" });
      const key = req.headers["idempotency-key"];
      if (typeof key !== "string" || key.length < 8 || key.length > 100) {
        return reply(res, 400, { error: "idempotency key" });
      }
      const scoped = `${user.id}:${key}`;
      const earlier = purchaseKeys.get(scoped);
      if (earlier) {
        return reply(res, 200, {
          orderId: earlier.id,
          checkoutUrl: checkoutUrl(earlier),
        });
      }
      const b = await readJson(req);
      const plan = plans.find((p) => p.id === b.planId);
      if (!plan) return reply(res, 400, { error: "unknown plan" });
      if (!withinRate(purchaseTimes, user.id, purchaseLimit)) {
        return reply(res, 429, { error: "rate limited" });
      }
      const purchase = {
        id: crypto.randomUUID(),
        businessId: user.id,
        planId: plan.id,
        amountInr: plan.priceInr,
        status: "pending",
        createdAt: now(),
      };
      purchases.set(purchase.id, purchase);
      purchaseKeys.set(scoped, purchase);
      return reply(res, 201, {
        orderId: purchase.id,
        checkoutUrl: checkoutUrl(purchase),
      });
    }

    let m = path.match(/^\/subscription\/purchases\/([\w-]+)$/);
    if (req.method === "GET" && m) {
      const purchase = purchases.get(m[1]);
      if (
        user.role !== "business" ||
        !purchase ||
        purchase.businessId !== user.id
      ) {
        return reply(res, 404, { error: "not found" });
      }
      return reply(res, 200, { status: purchase.status });
    }

    m = path.match(/^\/workers\/(\d+)\/contact$/);
    if (req.method === "POST" && m) {
      if (user.role !== "business")
        return reply(res, 403, { error: "forbidden" });
      // Entitlement first, so a business without a plan learns nothing about worker ids.
      const sub = subscriptions.get(user.id);
      if (!isActive(sub)) return reply(res, 402, { error: "subscribe" });
      const w = workers.get(Number(m[1]));
      if (!w || !w.listed) return reply(res, 404, { error: "not found" });
      if (!w.allowContact) return reply(res, 403, { error: "not sharing" });
      const again = sub.contacted.has(w.id);
      if (!again && sub.limit != null && sub.contacted.size >= sub.limit) {
        return reply(res, 402, { error: "limit_reached" });
      }
      if (!withinRate(contactTimes, user.id, contactRateLimit)) {
        return reply(res, 429, { error: "rate limited" });
      }
      sub.contacted.add(w.id);
      log(
        JSON.stringify({ event: "contact", worker: w.id, business: user.id }),
      );
      return reply(res, 200, { phoneNumber: w.phone });
    }

    if (req.method === "POST" && path === "/workers/me/availability") {
      if (user.role !== "worker")
        return reply(res, 403, { error: "forbidden" });
      const b = await readJson(req);
      workers.get(user.id).available = b.available === true;
      return reply(res, 200, { available: workers.get(user.id).available });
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
      const w = workers.get(b.workerId);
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
      if (res.headersSent) return res.end();
      reply(
        res,
        e.message === "bad json" || e.message === "too large" ? 400 : 500,
        { error: "failed" },
      );
    });
  });

  const timer = setInterval(sweep, 500);
  timer.unref();
  server.on("close", () => clearInterval(timer));
  return { server, workers, requests, subscriptions, purchases };
}

module.exports = { createServer, SKILLS, DEFAULT_PLANS };

if (require.main === module) {
  const fixtures = require("./dev-workers.json");
  async function start() {
    const pool = createAdminPool();
    let adminApi = null;
    if (pool) {
      if (process.env.NODE_ENV === "production" && !process.env.ADMIN_ORIGIN) {
        throw new Error("ADMIN_ORIGIN is required in production.");
      }
      await migrate(pool);
      adminApi = createAdminApi({ pool });
    }
    const { server } = createServer({
      workers: fixtures,
      ttlSeconds: Number(process.env.REQUEST_TTL_SECONDS ?? 120),
      paymentWebhookSecret: process.env.PAYMENT_WEBHOOK_SECRET,
      adminApi,
      allowDevTokens: process.env.NODE_ENV !== "production",
      log: (line) => console.log(line),
    });
    const port = Number(process.env.PORT ?? 8080);
    const host = process.env.HOST ?? "127.0.0.1";
    server.on("close", () => pool?.end());
    server.listen(port, host, () =>
      console.log(
        `KaamNow backend listening at http://${host}:${server.address().port}`,
      ),
    );
  }
  start().catch((error) => {
    console.error("KaamNow backend startup failed:", error.message);
    process.exitCode = 1;
  });
}
