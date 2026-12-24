BEGIN;
ALTER TABLE workspace_inventory ADD COLUMN IF NOT EXISTS qty_received_at TIMESTAMPTZ;
ALTER TABLE workspace_inventory ADD COLUMN IF NOT EXISTS market_stock_received_at TIMESTAMPTZ;
ALTER TABLE workspace_inventory ADD COLUMN IF NOT EXISTS monthly_received_at TIMESTAMPTZ;
ALTER TABLE workspace_inventory ADD COLUMN IF NOT EXISTS price_received_at TIMESTAMPTZ;
ALTER TABLE workspace_inventory ADD COLUMN IF NOT EXISTS field_recorded_at JSONB NOT NULL DEFAULT '{}';
-- Backfill only from actual non-null historical submissions, never from row-level updated_at.
UPDATE workspace_inventory i SET qty_received_at=s.qty_at,market_stock_received_at=s.market_at,monthly_received_at=s.monthly_at,price_received_at=s.price_at
FROM (SELECT user_id,part,
 MAX(updated_at) FILTER(WHERE qty IS NOT NULL) qty_at,
 MAX(updated_at) FILTER(WHERE market_stock IS NOT NULL) market_at,
 MAX(updated_at) FILTER(WHERE monthly IS NOT NULL) monthly_at,
 MAX(updated_at) FILTER(WHERE price IS NOT NULL) price_at
 FROM workspace_snapshots GROUP BY user_id,part) s
WHERE i.user_id=s.user_id AND i.part=s.part;
COMMIT;
