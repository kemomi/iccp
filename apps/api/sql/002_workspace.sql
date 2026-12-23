BEGIN;
CREATE TABLE IF NOT EXISTS workspace_users (
 id BIGSERIAL PRIMARY KEY,
 username TEXT NOT NULL UNIQUE,
 password_hash TEXT NOT NULL,
 role TEXT NOT NULL DEFAULT 'user' CHECK(role IN ('user','admin')),
 shared BOOLEAN NOT NULL DEFAULT FALSE,
 shared_at TIMESTAMPTZ,
 created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 CHECK(username = lower(username)),
 CHECK(NOT shared OR shared_at IS NOT NULL)
);
CREATE TABLE IF NOT EXISTS workspace_sessions (
 token_hash TEXT PRIMARY KEY,
 user_id BIGINT NOT NULL REFERENCES workspace_users(id) ON DELETE CASCADE,
 csrf TEXT NOT NULL, expires_at TIMESTAMPTZ NOT NULL
);
CREATE INDEX IF NOT EXISTS workspace_sessions_expiry ON workspace_sessions(expires_at);
CREATE TABLE IF NOT EXISTS workspace_inventory (
 user_id BIGINT NOT NULL REFERENCES workspace_users(id) ON DELETE CASCADE,
 part TEXT NOT NULL, brand TEXT NOT NULL DEFAULT '',
 qty BIGINT CHECK(qty>=0), monthly BIGINT CHECK(monthly>=0), price NUMERIC(20,6) CHECK(price>=0),
 updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 PRIMARY KEY(user_id,part)
);
CREATE TABLE IF NOT EXISTS workspace_snapshots (
 id BIGSERIAL PRIMARY KEY, user_id BIGINT NOT NULL REFERENCES workspace_users(id) ON DELETE CASCADE,
 part TEXT NOT NULL, qty BIGINT, monthly BIGINT, price NUMERIC(20,6), updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 FOREIGN KEY(user_id,part) REFERENCES workspace_inventory(user_id,part) ON DELETE CASCADE
);
CREATE INDEX IF NOT EXISTS workspace_snapshots_lookup ON workspace_snapshots(user_id,part,id DESC);
CREATE TABLE IF NOT EXISTS workspace_audit (
 id BIGSERIAL PRIMARY KEY, actor_id BIGINT NOT NULL REFERENCES workspace_users(id) ON DELETE CASCADE,
 action TEXT NOT NULL, detail TEXT NOT NULL DEFAULT '', created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS workspace_audit_actor ON workspace_audit(actor_id,id DESC);
COMMIT;
