"use strict";
// Media references. The bytes go to object storage; media_assets holds the
// reference (id, owner, type, size). An owner has at most one asset, and the id
// changes on every replacement so clients and caches see the new image.
const crypto = require("node:crypto");
const { withTransaction } = require("./db");

function createMedia({ client, db, storage, now = Date.now }) {
  const assets = db.collection("media_assets");

  // `inside(session, id)` lets the caller update its own document in the same
  // transaction as the reference, so the two can never disagree.
  async function replace(ownerType, ownerId, { mime, bytes }, inside) {
    const id = crypto.randomUUID();
    await storage.put(id, bytes);
    let previous = null;
    try {
      await withTransaction(client, async (session) => {
        previous = await assets.findOneAndDelete(
          { owner_type: ownerType, owner_id: ownerId },
          { session },
        );
        await assets.insertOne(
          {
            _id: id,
            owner_type: ownerType,
            owner_id: ownerId,
            mime,
            size: bytes.length,
            storage_key: id,
            created_at: new Date(now()),
          },
          { session },
        );
        if (inside) await inside(session, id);
      });
    } catch (error) {
      await storage.remove(id).catch(() => {});
      throw error;
    }
    if (previous) await storage.remove(previous.storage_key).catch(() => {});
    return id;
  }

  async function removeFor(ownerType, ownerId, { session } = {}) {
    const gone = await assets.findOneAndDelete(
      { owner_type: ownerType, owner_id: ownerId },
      { session },
    );
    return gone;
  }

  // Call after the transaction that removed the reference has committed.
  async function discard(asset) {
    if (asset) await storage.remove(asset.storage_key).catch(() => {});
  }

  async function read(ownerType, id) {
    if (typeof id !== "string") return null;
    const asset = await assets.findOne({ _id: id, owner_type: ownerType });
    if (!asset) return null;
    const bytes = await storage.get(asset.storage_key);
    return bytes ? { mime: asset.mime, bytes } : null;
  }

  async function currentId(ownerType, ownerId, { session } = {}) {
    const asset = await assets.findOne(
      { owner_type: ownerType, owner_id: ownerId },
      { session, projection: { _id: 1 } },
    );
    return asset?._id ?? null;
  }

  return { replace, removeFor, discard, read, currentId, storage };
}

module.exports = { createMedia };
