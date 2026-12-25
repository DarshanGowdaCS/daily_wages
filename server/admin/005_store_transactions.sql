-- A store transaction (Google Play / App Store) can pay for one purchase only.
ALTER TABLE purchases ADD COLUMN IF NOT EXISTS store_transaction_id text;
CREATE UNIQUE INDEX IF NOT EXISTS purchases_store_transaction_idx
  ON purchases(store_transaction_id) WHERE store_transaction_id IS NOT NULL;
