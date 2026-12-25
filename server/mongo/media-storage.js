"use strict";
// Binary files (profile photos, skill images) live in object storage, never in
// ordinary database documents. MongoDB keeps only a reference (media_assets).
//
// This is the local-disk driver: a directory (a Docker volume in compose).
// A production deployment swaps in an S3-compatible driver with the same three
// methods; the rest of the code does not change. That driver is not written yet.
const fs = require("node:fs/promises");
const path = require("node:path");

const KEY = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function createDiskStorage(dir) {
  if (!dir) throw new Error("MEDIA_DIR is required.");
  const root = path.resolve(dir);
  const file = (key) => {
    if (!KEY.test(key)) throw new Error("invalid storage key");
    return path.join(root, key);
  };
  return {
    kind: "disk",
    async put(key, bytes) {
      await fs.mkdir(root, { recursive: true });
      const target = file(key);
      const temp = `${target}.tmp`;
      await fs.writeFile(temp, bytes, { mode: 0o640 });
      await fs.rename(temp, target);
    },
    async get(key) {
      try {
        return await fs.readFile(file(key));
      } catch (error) {
        if (error.code === "ENOENT") return null;
        throw error;
      }
    },
    async remove(key) {
      await fs.rm(file(key), { force: true });
    },
  };
}

module.exports = { createDiskStorage };
