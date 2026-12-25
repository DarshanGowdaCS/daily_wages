"use strict";

const crypto = require("node:crypto");
const { promisify } = require("node:util");
const scrypt = promisify(crypto.scrypt);

const PASSWORD_COST = 32768;
const PASSWORD_BLOCK_SIZE = 8;
const PASSWORD_PARALLELISM = 1;
const PASSWORD_KEY_LENGTH = 64;
const BASE32 = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";

function token(bytes = 32) {
  return crypto.randomBytes(bytes).toString("base64url");
}

function hashToken(value) {
  return crypto.createHash("sha256").update(value).digest("hex");
}

function safeEqual(left, right) {
  const a = Buffer.from(String(left));
  const b = Buffer.from(String(right));
  return a.length === b.length && crypto.timingSafeEqual(a, b);
}

function encryptionKey(env = process.env) {
  const encoded = env.ADMIN_ENCRYPTION_KEY ?? "";
  if (!/^[a-f\d]{64}$/i.test(encoded)) {
    throw new Error(
      "ADMIN_ENCRYPTION_KEY must be 32 bytes encoded as 64 hexadecimal characters.",
    );
  }
  return Buffer.from(encoded, "hex");
}

function encryptMfaSecret(secret, key) {
  const iv = crypto.randomBytes(12);
  const cipher = crypto.createCipheriv("aes-256-gcm", key, iv);
  const ciphertext = Buffer.concat([
    cipher.update(secret, "utf8"),
    cipher.final(),
  ]);
  return Buffer.concat([Buffer.from([1]), iv, cipher.getAuthTag(), ciphertext]);
}

function decryptMfaSecret(value, key) {
  const data = Buffer.from(value);
  if (data.length < 30 || data[0] !== 1)
    throw new Error("Unsupported encrypted MFA secret.");
  const iv = data.subarray(1, 13);
  const tag = data.subarray(13, 29);
  const decipher = crypto.createDecipheriv("aes-256-gcm", key, iv);
  decipher.setAuthTag(tag);
  return Buffer.concat([
    decipher.update(data.subarray(29)),
    decipher.final(),
  ]).toString("utf8");
}

async function hashPassword(password) {
  if (
    typeof password !== "string" ||
    password.length < 12 ||
    password.length > 256
  ) {
    throw new TypeError("Password must be between 12 and 256 characters.");
  }
  const salt = crypto.randomBytes(16);
  const key = await scrypt(password, salt, PASSWORD_KEY_LENGTH, {
    N: PASSWORD_COST,
    r: PASSWORD_BLOCK_SIZE,
    p: PASSWORD_PARALLELISM,
    maxmem: 64 * 1024 * 1024,
  });
  return `scrypt$${PASSWORD_COST}$${PASSWORD_BLOCK_SIZE}$${PASSWORD_PARALLELISM}$${salt.toString("hex")}$${key.toString("hex")}`;
}

async function verifyPassword(password, encoded) {
  if (typeof password !== "string" || typeof encoded !== "string") return false;
  const [
    algorithm,
    costText,
    blockText,
    parallelText,
    saltText,
    keyText,
    extra,
  ] = encoded.split("$");
  if (
    algorithm !== "scrypt" ||
    extra !== undefined ||
    !/^\d+$/.test(costText ?? "") ||
    !/^\d+$/.test(blockText ?? "") ||
    !/^\d+$/.test(parallelText ?? "") ||
    !/^[a-f\d]{32}$/i.test(saltText ?? "") ||
    !/^[a-f\d]{128}$/i.test(keyText ?? "")
  )
    return false;
  const cost = Number(costText);
  const block = Number(blockText);
  const parallel = Number(parallelText);
  if (
    cost !== PASSWORD_COST ||
    block !== PASSWORD_BLOCK_SIZE ||
    parallel !== PASSWORD_PARALLELISM
  )
    return false;
  const actual = await scrypt(
    password,
    Buffer.from(saltText, "hex"),
    PASSWORD_KEY_LENGTH,
    {
      N: cost,
      r: block,
      p: parallel,
      maxmem: 64 * 1024 * 1024,
    },
  );
  return safeEqual(actual, Buffer.from(keyText, "hex"));
}

function encodeBase32(bytes) {
  let bits = 0;
  let value = 0;
  let output = "";
  for (const byte of bytes) {
    value = (value << 8) | byte;
    bits += 8;
    while (bits >= 5) {
      output += BASE32[(value >>> (bits - 5)) & 31];
      bits -= 5;
    }
  }
  if (bits > 0) output += BASE32[(value << (5 - bits)) & 31];
  return output;
}

function decodeBase32(text) {
  let bits = 0;
  let value = 0;
  const output = [];
  for (const char of text.toUpperCase().replace(/=+$/u, "")) {
    const index = BASE32.indexOf(char);
    if (index < 0) throw new TypeError("Invalid base32 secret.");
    value = (value << 5) | index;
    bits += 5;
    if (bits >= 8) {
      output.push((value >>> (bits - 8)) & 255);
      bits -= 8;
    }
  }
  return Buffer.from(output);
}

function newMfaSecret() {
  return encodeBase32(crypto.randomBytes(20));
}

function totp(secret, timestamp = Date.now()) {
  const counter = Math.floor(timestamp / 30000);
  const message = Buffer.alloc(8);
  message.writeBigUInt64BE(BigInt(counter));
  const digest = crypto
    .createHmac("sha1", decodeBase32(secret))
    .update(message)
    .digest();
  const offset = digest[digest.length - 1] & 15;
  const number = (digest.readUInt32BE(offset) & 0x7fffffff) % 1000000;
  return String(number).padStart(6, "0");
}

function verifyTotp(secret, code, timestamp = Date.now()) {
  if (!/^\d{6}$/.test(String(code ?? ""))) return false;
  const center = Math.floor(timestamp / 30000) * 30000;
  return [-30000, 0, 30000].some((delta) =>
    safeEqual(totp(secret, center + delta), code),
  );
}

function cookieMap(header = "") {
  const result = new Map();
  for (const part of header.split(";")) {
    const separator = part.indexOf("=");
    if (separator > 0)
      result.set(
        part.slice(0, separator).trim(),
        part.slice(separator + 1).trim(),
      );
  }
  return result;
}

module.exports = {
  cookieMap,
  decryptMfaSecret,
  encryptMfaSecret,
  encryptionKey,
  hashPassword,
  hashToken,
  newMfaSecret,
  safeEqual,
  token,
  totp,
  verifyPassword,
  verifyTotp,
};
