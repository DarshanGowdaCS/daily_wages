"use strict";

const fs = require("node:fs/promises");
const path = require("node:path");
const { createAdminPool } = require("./database");

async function migrate(pool) {
  await pool.query(`CREATE TABLE IF NOT EXISTS schema_migrations (
    name text PRIMARY KEY,
    applied_at timestamptz NOT NULL DEFAULT now()
  )`);
  const directory = __dirname;
  const files = (await fs.readdir(directory))
    .filter((name) => /^\d+_[a-z0-9_]+\.sql$/.test(name))
    .sort();
  for (const name of files) {
    const exists = await pool.query(
      "SELECT 1 FROM schema_migrations WHERE name = $1",
      [name],
    );
    if (exists.rowCount) continue;
    const sql = await fs.readFile(path.join(directory, name), "utf8");
    const client = await pool.connect();
    try {
      await client.query("BEGIN");
      await client.query(sql);
      await client.query("INSERT INTO schema_migrations(name) VALUES ($1)", [
        name,
      ]);
      await client.query("COMMIT");
    } catch (error) {
      await client.query("ROLLBACK");
      throw error;
    } finally {
      client.release();
    }
  }
}

if (require.main === module) {
  const pool = createAdminPool();
  if (!pool) {
    console.error("DATABASE_URL is required to run migrations.");
    process.exitCode = 1;
  } else {
    migrate(pool)
      .then(() => console.log("KaamNow database migrations are up to date."))
      .catch((error) => {
        console.error("Database migration failed:", error.message);
        process.exitCode = 1;
      })
      .finally(() => pool.end());
  }
}

module.exports = { migrate };
