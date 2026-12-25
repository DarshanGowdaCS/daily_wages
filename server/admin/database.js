"use strict";

const { Pool } = require("pg");

function createAdminPool(env = process.env) {
  if (!env.DATABASE_URL) return null;
  if (env.NODE_ENV === "production" && !env.ADMIN_ENCRYPTION_KEY) {
    throw new Error("ADMIN_ENCRYPTION_KEY is required in production.");
  }
  const production = env.NODE_ENV === "production";
  return new Pool({
    connectionString: env.DATABASE_URL,
    max: Number(env.DATABASE_POOL_SIZE ?? 10),
    idleTimeoutMillis: 30000,
    connectionTimeoutMillis: 5000,
    ssl: production ? { rejectUnauthorized: true } : false,
  });
}

module.exports = { createAdminPool };
