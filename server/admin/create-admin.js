"use strict";

const readline = require("node:readline");
const crypto = require("node:crypto");
const { createAdminPool } = require("./database");
const {
  encryptMfaSecret,
  encryptionKey,
  hashPassword,
  newMfaSecret,
} = require("./security");
const { permissionsFor } = require("./permissions");

function ask(question, { secret = false } = {}) {
  return new Promise((resolve, reject) => {
    const input = process.stdin;
    const output = process.stdout;
    output.write(question);
    if (!secret || !input.isTTY) {
      const reader = readline.createInterface({
        input,
        output,
        terminal: input.isTTY,
      });
      reader.once("line", (line) => {
        reader.close();
        resolve(line);
      });
      reader.once("SIGINT", () => {
        reader.close();
        reject(new Error("Cancelled."));
      });
      return;
    }
    let value = "";
    const onData = (chunk) => {
      const text = chunk.toString("utf8");
      for (const char of text) {
        if (char === "\u0003") {
          input.setRawMode(false);
          input.pause();
          input.removeListener("data", onData);
          output.write("\n");
          reject(new Error("Cancelled."));
          return;
        }
        if (char === "\r" || char === "\n") {
          input.setRawMode(false);
          input.pause();
          input.removeListener("data", onData);
          output.write("\n");
          resolve(value);
          return;
        }
        if (char === "\u007f" || char === "\b") value = value.slice(0, -1);
        else if (char >= " ") value += char;
      }
    };
    input.setRawMode(true);
    input.resume();
    input.on("data", onData);
  });
}

async function main() {
  const pool = createAdminPool();
  if (!pool) throw new Error("DATABASE_URL is required.");
  const key = encryptionKey();
  try {
    const email = (await ask("Administrator email: ")).trim().toLowerCase();
    const displayName = (await ask("Administrator display name: ")).trim();
    const password = await ask("Password (12+ characters): ", { secret: true });
    const confirmation = await ask("Confirm password: ", { secret: true });
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) || email.length > 254)
      throw new Error("A valid email is required.");
    if (!displayName || displayName.length > 120)
      throw new Error("A display name is required.");
    if (password !== confirmation) throw new Error("Passwords do not match.");
    const passwordHash = await hashPassword(password);
    const secret = newMfaSecret();
    const id = crypto.randomUUID();
    const permissions = permissionsFor("super_admin");
    const result = await pool.query(
      `
      INSERT INTO admin_users(id, email, display_name, role, permissions, password_hash, mfa_secret_encrypted)
      VALUES ($1,$2,$3,'super_admin',$4,$5,$6)
      RETURNING id`,
      [
        id,
        email,
        displayName,
        permissions,
        passwordHash,
        encryptMfaSecret(secret, key),
      ],
    );
    const uri = `otpauth://totp/${encodeURIComponent(`KaamNow:${email}`)}?secret=${secret}&issuer=KaamNow&algorithm=SHA1&digits=6&period=30`;
    console.log(`Created super administrator ${result.rows[0].id}.`);
    console.log(
      "Add this one-time authenticator setup URI to an authenticator app now; the secret cannot be viewed again:",
    );
    console.log(uri);
  } finally {
    await pool.end();
  }
}

if (require.main === module) {
  main().catch((error) => {
    console.error(error.message);
    process.exitCode = 1;
  });
}

module.exports = { ask };
