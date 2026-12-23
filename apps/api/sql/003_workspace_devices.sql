BEGIN;
ALTER TABLE workspace_users ADD COLUMN IF NOT EXISTS share_version TEXT NOT NULL DEFAULT 'share-v1';
ALTER TABLE workspace_inventory ADD COLUMN IF NOT EXISTS market_stock BIGINT CHECK(market_stock>=0);
ALTER TABLE workspace_snapshots ADD COLUMN IF NOT EXISTS market_stock BIGINT CHECK(market_stock>=0);
CREATE TABLE IF NOT EXISTS workspace_devices (
  id BIGSERIAL PRIMARY KEY,
  user_id BIGINT NOT NULL REFERENCES workspace_users(id) ON DELETE CASCADE,
  label TEXT NOT NULL,
  token_hash TEXT NOT NULL UNIQUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  expires_at TIMESTAMPTZ NOT NULL,
  last_sync_at TIMESTAMPTZ
);
CREATE INDEX IF NOT EXISTS workspace_devices_user ON workspace_devices(user_id);
CREATE TABLE IF NOT EXISTS workspace_device_batches (
  device_id BIGINT NOT NULL REFERENCES workspace_devices(id) ON DELETE CASCADE,
  batch_id TEXT NOT NULL,
  count INTEGER NOT NULL,
  payload_hash TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY(device_id,batch_id)
);
COMMIT;
