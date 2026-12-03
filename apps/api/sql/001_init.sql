CREATE TABLE IF NOT EXISTS part (
  id            BIGSERIAL PRIMARY KEY,
  mpn           TEXT UNIQUE NOT NULL,
  manufacturer  TEXT NOT NULL DEFAULT '',
  category      TEXT NOT NULL DEFAULT 'analog',
  specs         JSONB NOT NULL DEFAULT '{}'::jsonb,
  datasheet_url TEXT,
  brand_prior   REAL NOT NULL DEFAULT 0.5,
  enabled       BOOLEAN NOT NULL DEFAULT TRUE,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS part_category_idx ON part(category);

CREATE TABLE IF NOT EXISTS offer_snapshot (
  part_id      BIGINT NOT NULL REFERENCES part(id) ON DELETE CASCADE,
  captured_on  DATE NOT NULL,
  distributor  TEXT NOT NULL,
  stock        INT NOT NULL DEFAULT 0,
  lead_days    INT,
  price_breaks JSONB NOT NULL DEFAULT '[]'::jsonb,
  url          TEXT,
  PRIMARY KEY (part_id, captured_on, distributor)
);

CREATE TABLE IF NOT EXISTS cn_quote (
  part_id       BIGINT NOT NULL REFERENCES part(id) ON DELETE CASCADE,
  captured_on   DATE NOT NULL,
  source        TEXT NOT NULL,
  seller_count  INT NOT NULL DEFAULT 0,
  offer_count   INT NOT NULL DEFAULT 0,
  stock_total   INT NOT NULL DEFAULT 0,
  price_min_cny NUMERIC,
  price_max_cny NUMERIC,
  PRIMARY KEY (part_id, captured_on, source)
);

CREATE TABLE IF NOT EXISTS daily_stat (
  part_id          BIGINT NOT NULL REFERENCES part(id) ON DELETE CASCADE,
  d                DATE NOT NULL,
  lead_weeks       INT,
  auth_stock       INT NOT NULL DEFAULT 0,
  auth_sellers     INT NOT NULL DEFAULT 0,
  min_usd          NUMERIC,
  bulk_usd         NUMERIC,
  top_distributor  TEXT,
  price_change_pct NUMERIC,
  cn_offer_count   INT NOT NULL DEFAULT 0,
  cn_seller_count  INT NOT NULL DEFAULT 0,
  cn_stock         INT NOT NULL DEFAULT 0,
  cn_min_cny       NUMERIC,
  cn_max_cny       NUMERIC,
  cn_source        TEXT,
  search_90d       INT NOT NULL DEFAULT 0,
  hot_score        NUMERIC NOT NULL DEFAULT 0,
  PRIMARY KEY (part_id, d)
);
CREATE INDEX IF NOT EXISTS daily_stat_rank_idx ON daily_stat(d DESC, hot_score DESC);

CREATE TABLE IF NOT EXISTS search_event (
  id      BIGSERIAL PRIMARY KEY,
  ts      TIMESTAMPTZ NOT NULL DEFAULT now(),
  q       TEXT NOT NULL,
  part_id BIGINT REFERENCES part(id) ON DELETE SET NULL,
  ip_hash TEXT
);
CREATE INDEX IF NOT EXISTS search_event_ts_idx ON search_event(ts DESC);

CREATE TABLE IF NOT EXISTS radar_event (
  id      BIGSERIAL PRIMARY KEY,
  part_id BIGINT NOT NULL REFERENCES part(id) ON DELETE CASCADE,
  d       DATE NOT NULL,
  kind    TEXT NOT NULL,
  delta   NUMERIC NOT NULL,
  detail  TEXT NOT NULL,
  UNIQUE (part_id, d, kind)
);

CREATE TABLE IF NOT EXISTS kv (
  k TEXT PRIMARY KEY,
  v JSONB NOT NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
