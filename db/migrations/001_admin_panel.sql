-- =========================================================
--  Migración: panel de administración de cuentas
--  Para una base que YA existe (init.sql solo corre la primera vez):
--    docker exec -i oykos_db psql -U oykos -d oykos_db < db/migrations/001_admin_panel.sql
--  Es idempotente: se puede correr más de una vez.
-- =========================================================
ALTER TABLE users
    ADD COLUMN IF NOT EXISTS status            VARCHAR(10) NOT NULL DEFAULT 'active',
    ADD COLUMN IF NOT EXISTS suspended_at      TIMESTAMP,
    ADD COLUMN IF NOT EXISTS suspension_reason VARCHAR(500);

DO $$ BEGIN
    ALTER TABLE users ADD CONSTRAINT users_status_check CHECK (status IN ('active', 'suspended'));
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

CREATE TABLE IF NOT EXISTS recovery_requests (
    id               SERIAL PRIMARY KEY,
    user_id          INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    email            VARCHAR(254) NOT NULL,
    message          VARCHAR(500) NOT NULL,
    status           VARCHAR(10)  NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected')),
    resolution_note  VARCHAR(500),
    resolved_by      INTEGER REFERENCES users(id) ON DELETE SET NULL,
    resolved_at      TIMESTAMP,
    reset_code_hash  VARCHAR(128),
    reset_expires_at TIMESTAMPTZ,
    reset_used_at    TIMESTAMPTZ,
    created_at       TIMESTAMP NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_recovery_requests_status ON recovery_requests(status);
CREATE UNIQUE INDEX IF NOT EXISTS uq_recovery_pending ON recovery_requests(user_id) WHERE status = 'pending';

CREATE TABLE IF NOT EXISTS admin_audit_log (
    id              SERIAL PRIMARY KEY,
    admin_id        INTEGER REFERENCES users(id) ON DELETE SET NULL,
    admin_email     VARCHAR(254) NOT NULL,
    action          VARCHAR(30)  NOT NULL,
    target_user_id  INTEGER,
    target_email    VARCHAR(254) NOT NULL,
    details         JSONB,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_admin_audit_target ON admin_audit_log(target_user_id);
