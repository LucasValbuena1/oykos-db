-- =========================================================
--  Base de datos de Oykos (ISIS3710 · Ciclo 2)
--  Se ejecuta automáticamente la PRIMERA vez que se crea el
--  contenedor. Para reiniciar: docker compose down -v
--
--  Usuarios de prueba (contraseña de todos: Oykos-Demo-2026!)
--    admin@oykos.co  · admin
--    lucas@oykos.co  · user  (dueño de "Casa Chapinero" y "Apto Usaquén")
--    gabriela@oykos.co · user (dueña de "Casa Envigado")
-- =========================================================

-- ---------------------------------------------------------
--  Usuarios y autenticación (@nestjs/authentication)
-- ---------------------------------------------------------
CREATE TABLE users (
    id             SERIAL PRIMARY KEY,
    email          VARCHAR(254) NOT NULL UNIQUE,
    name           VARCHAR(100) NOT NULL,
    phone          VARCHAR(20),
    password_hash  VARCHAR(255) NOT NULL,
    role           VARCHAR(10)  NOT NULL DEFAULT 'user' CHECK (role IN ('user', 'admin')),
    -- Una cuenta suspendida no puede iniciar sesión (la suspende un admin)
    status             VARCHAR(10)  NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'suspended')),
    suspended_at       TIMESTAMP,
    suspension_reason  VARCHAR(500),
    created_at     TIMESTAMP NOT NULL DEFAULT NOW(),
    updated_at     TIMESTAMP NOT NULL DEFAULT NOW()
);

-- El id es el SHA-256 del refresh token: la API nunca guarda el token.
CREATE TABLE refresh_tokens (
    id                 VARCHAR(128) PRIMARY KEY,
    family_id          VARCHAR(128) NOT NULL,
    user_id            VARCHAR(64)  NOT NULL,
    created_at         TIMESTAMPTZ  NOT NULL,
    expires_at         TIMESTAMPTZ  NOT NULL,
    family_expires_at  TIMESTAMPTZ  NOT NULL,
    used_at            TIMESTAMPTZ,
    claims             JSONB
);
CREATE INDEX idx_refresh_tokens_family ON refresh_tokens(family_id);
CREATE INDEX idx_refresh_tokens_user   ON refresh_tokens(user_id);

CREATE TABLE revoked_token_families (
    family_id   VARCHAR(128) PRIMARY KEY,
    revoked_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ---------------------------------------------------------
--  Administración de cuentas (panel /admin)
-- ---------------------------------------------------------
-- Solicitud de quien no puede entrar a su cuenta. Si un admin la aprueba se
-- genera un código de un solo uso; aquí solo se guarda su SHA-256.
CREATE TABLE recovery_requests (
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
CREATE INDEX idx_recovery_requests_status ON recovery_requests(status);
CREATE UNIQUE INDEX uq_recovery_pending ON recovery_requests(user_id) WHERE status = 'pending';

-- Bitácora de acciones de los admins. target_user_id NO es FK a propósito:
-- el registro de un borrado debe sobrevivir al usuario borrado.
CREATE TABLE admin_audit_log (
    id              SERIAL PRIMARY KEY,
    admin_id        INTEGER REFERENCES users(id) ON DELETE SET NULL,
    admin_email     VARCHAR(254) NOT NULL,
    action          VARCHAR(30)  NOT NULL,
    target_user_id  INTEGER,
    target_email    VARCHAR(254) NOT NULL,
    details         JSONB,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_admin_audit_target ON admin_audit_log(target_user_id);

-- ---------------------------------------------------------
--  Hogares y servicios públicos
-- ---------------------------------------------------------
CREATE TABLE households (
    id          SERIAL PRIMARY KEY,
    owner_id    INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    name        VARCHAR(80)  NOT NULL,
    type        VARCHAR(20)  NOT NULL CHECK (type IN ('casa', 'apartamento', 'local')),
    address     VARCHAR(150) NOT NULL,
    city        VARCHAR(80)  NOT NULL,
    stratum     INTEGER NOT NULL CHECK (stratum BETWEEN 1 AND 6),
    created_at  TIMESTAMP NOT NULL DEFAULT NOW(),
    updated_at  TIMESTAMP NOT NULL DEFAULT NOW(),
    UNIQUE (owner_id, name)
);

CREATE TABLE services (
    id              SERIAL PRIMARY KEY,
    household_id    INTEGER NOT NULL REFERENCES households(id) ON DELETE CASCADE,
    type            VARCHAR(20)  NOT NULL CHECK (type IN ('agua', 'energia', 'gas', 'internet', 'aseo')),
    provider        VARCHAR(80)  NOT NULL,
    account_number  VARCHAR(40)  NOT NULL,
    cutoff_day      INTEGER NOT NULL CHECK (cutoff_day BETWEEN 1 AND 31),
    created_at      TIMESTAMP NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMP NOT NULL DEFAULT NOW(),
    UNIQUE (household_id, type, provider)
);

-- ---------------------------------------------------------
--  Facturas
-- ---------------------------------------------------------
CREATE TABLE invoices (
    id           SERIAL PRIMARY KEY,
    service_id   INTEGER NOT NULL REFERENCES services(id) ON DELETE CASCADE,
    period       CHAR(7) NOT NULL CHECK (period ~ '^[0-9]{4}-(0[1-9]|1[0-2])$'),
    consumption  NUMERIC(12, 2) NOT NULL CHECK (consumption >= 0),
    amount       NUMERIC(14, 2) NOT NULL CHECK (amount > 0),
    due_date     DATE NOT NULL,
    cutoff_date  DATE,
    reference    VARCHAR(40),
    status       VARCHAR(10) NOT NULL DEFAULT 'pendiente' CHECK (status IN ('pendiente', 'pagada')),
    paid_at      DATE,
    source       VARCHAR(10) NOT NULL DEFAULT 'manual' CHECK (source IN ('manual', 'foto', 'ia')),
    created_at   TIMESTAMP NOT NULL DEFAULT NOW(),
    updated_at   TIMESTAMP NOT NULL DEFAULT NOW(),
    UNIQUE (service_id, period),
    CHECK ((status = 'pagada') = (paid_at IS NOT NULL))
);
CREATE INDEX idx_invoices_due ON invoices(due_date);

-- ---------------------------------------------------------
--  Vehículos y gastos
-- ---------------------------------------------------------
CREATE TABLE vehicles (
    id            SERIAL PRIMARY KEY,
    household_id  INTEGER NOT NULL REFERENCES households(id) ON DELETE CASCADE,
    plate         VARCHAR(10) NOT NULL UNIQUE,
    brand         VARCHAR(40) NOT NULL,
    model         VARCHAR(40) NOT NULL,
    year          INTEGER NOT NULL CHECK (year BETWEEN 1950 AND 2100),
    type          VARCHAR(20) NOT NULL CHECK (type IN ('automovil', 'camioneta', 'moto', 'otro')),
    created_at    TIMESTAMP NOT NULL DEFAULT NOW(),
    updated_at    TIMESTAMP NOT NULL DEFAULT NOW()
);

CREATE TABLE vehicle_expenses (
    id           SERIAL PRIMARY KEY,
    vehicle_id   INTEGER NOT NULL REFERENCES vehicles(id) ON DELETE CASCADE,
    category     VARCHAR(20) NOT NULL CHECK (category IN ('combustible', 'mantenimiento', 'seguro', 'otro')),
    description  VARCHAR(150) NOT NULL,
    amount       NUMERIC(14, 2) NOT NULL CHECK (amount > 0),
    date         DATE NOT NULL,
    created_at   TIMESTAMP NOT NULL DEFAULT NOW()
);

-- ---------------------------------------------------------
--  Impuestos (predial y valorización sobre un hogar; vehicular sobre un vehículo)
-- ---------------------------------------------------------
CREATE TABLE taxes (
    id            SERIAL PRIMARY KEY,
    type          VARCHAR(20) NOT NULL CHECK (type IN ('predial', 'vehicular', 'valorizacion')),
    household_id  INTEGER REFERENCES households(id) ON DELETE CASCADE,
    vehicle_id    INTEGER REFERENCES vehicles(id)   ON DELETE CASCADE,
    year          INTEGER NOT NULL CHECK (year BETWEEN 2000 AND 2100),
    amount        NUMERIC(14, 2) NOT NULL CHECK (amount > 0),
    due_date      DATE NOT NULL,
    status        VARCHAR(10) NOT NULL DEFAULT 'pendiente' CHECK (status IN ('pendiente', 'pagado')),
    paid_at       DATE,
    paid_amount   NUMERIC(14, 2),
    created_at    TIMESTAMP NOT NULL DEFAULT NOW(),
    updated_at    TIMESTAMP NOT NULL DEFAULT NOW(),
    CHECK ((household_id IS NULL) <> (vehicle_id IS NULL)),
    CHECK ((type = 'vehicular') = (vehicle_id IS NOT NULL))
);
CREATE UNIQUE INDEX uq_taxes_household ON taxes(type, household_id, year) WHERE household_id IS NOT NULL;
CREATE UNIQUE INDEX uq_taxes_vehicle   ON taxes(type, vehicle_id, year)   WHERE vehicle_id IS NOT NULL;

-- ---------------------------------------------------------
--  Alertas de consumo y notificaciones
-- ---------------------------------------------------------
CREATE TABLE alert_rules (
    id              SERIAL PRIMARY KEY,
    service_id      INTEGER NOT NULL REFERENCES services(id) ON DELETE CASCADE,
    threshold_type  VARCHAR(10) NOT NULL CHECK (threshold_type IN ('consumo', 'valor')),
    threshold       NUMERIC(14, 2) NOT NULL CHECK (threshold > 0),
    channel         VARCHAR(10) NOT NULL DEFAULT 'app' CHECK (channel IN ('app', 'email', 'ambos')),
    active          BOOLEAN NOT NULL DEFAULT TRUE,
    created_at      TIMESTAMP NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMP NOT NULL DEFAULT NOW(),
    UNIQUE (service_id, threshold_type)
);

CREATE TABLE notifications (
    id          SERIAL PRIMARY KEY,
    rule_id     INTEGER NOT NULL REFERENCES alert_rules(id) ON DELETE CASCADE,
    invoice_id  INTEGER NOT NULL REFERENCES invoices(id)    ON DELETE CASCADE,
    value       NUMERIC(14, 2) NOT NULL,
    read        BOOLEAN NOT NULL DEFAULT FALSE,
    created_at  TIMESTAMP NOT NULL DEFAULT NOW(),
    UNIQUE (rule_id, invoice_id)
);

-- ---------------------------------------------------------
--  Incidentes con las empresas de servicios
-- ---------------------------------------------------------
CREATE TABLE incidents (
    id             SERIAL PRIMARY KEY,
    code           VARCHAR(20) NOT NULL UNIQUE,
    service_id     INTEGER NOT NULL REFERENCES services(id) ON DELETE CASCADE,
    type           VARCHAR(10) NOT NULL CHECK (type IN ('corte', 'falla', 'cobro')),
    started_at     DATE NOT NULL,
    description    VARCHAR(500) NOT NULL,
    filing_number  VARCHAR(40),
    status         VARCHAR(12) NOT NULL DEFAULT 'abierto'
                   CHECK (status IN ('abierto', 'en_gestion', 'resuelto', 'cerrado')),
    created_at     TIMESTAMP NOT NULL DEFAULT NOW(),
    updated_at     TIMESTAMP NOT NULL DEFAULT NOW(),
    closed_at      TIMESTAMP
);

CREATE TABLE incident_logs (
    id           SERIAL PRIMARY KEY,
    incident_id  INTEGER NOT NULL REFERENCES incidents(id) ON DELETE CASCADE,
    status       VARCHAR(12) NOT NULL,
    comment      VARCHAR(500) NOT NULL,
    created_at   TIMESTAMP NOT NULL DEFAULT NOW()
);

-- ---------------------------------------------------------
--  Datos iniciales
-- ---------------------------------------------------------
INSERT INTO users (email, name, phone, password_hash, role) VALUES
('admin@oykos.co',    'Administrador Oykos', NULL,         '$scrypt$ln=17,r=8,p=1$QS9BPH0CTT5H/l3Zas2EEw$qXk3FsaD0ElfmzuqrSLhepRWoKL+qaXWOnKOxXWDXnc', 'admin'),
('lucas@oykos.co',    'Lucas Valbuena',      '3001234567', '$scrypt$ln=17,r=8,p=1$QS9BPH0CTT5H/l3Zas2EEw$qXk3FsaD0ElfmzuqrSLhepRWoKL+qaXWOnKOxXWDXnc', 'user'),
('gabriela@oykos.co', 'Gabriela Campos',     '3109876543', '$scrypt$ln=17,r=8,p=1$QS9BPH0CTT5H/l3Zas2EEw$qXk3FsaD0ElfmzuqrSLhepRWoKL+qaXWOnKOxXWDXnc', 'user');

INSERT INTO households (owner_id, name, type, address, city, stratum) VALUES
(2, 'Casa Chapinero', 'casa',        'Calle 57 # 9-30',      'Bogotá',   4),
(2, 'Apto Usaquén',   'apartamento', 'Carrera 7 # 120-15',   'Bogotá',   5),
(3, 'Casa Envigado',  'casa',        'Calle 38 Sur # 43-20', 'Envigado', 4);

INSERT INTO services (household_id, type, provider, account_number, cutoff_day) VALUES
(1, 'energia',  'Enel Colombia',   '1029384756', 15),
(1, 'agua',     'Acueducto de Bogotá', '55001234', 20),
(1, 'gas',      'Vanti',           '7788990011', 10),
(2, 'internet', 'Claro',           '88776655',    5),
(3, 'energia',  'EPM',             '4455667788', 12);

INSERT INTO invoices (service_id, period, consumption, amount, due_date, cutoff_date, reference, status, paid_at, source) VALUES
(1, '2026-08', 210, 182000, '2026-09-05', '2026-08-15', '900100200', 'pagada',    '2026-09-02', 'manual'),
(1, '2026-09', 225, 195500, '2026-10-05', '2026-09-15', '900100201', 'pagada',    '2026-10-05', 'manual'),
(1, '2026-10', 260, 231000, '2026-11-05', '2026-10-15', '900100202', 'pendiente', NULL,         'ia'),
(2, '2026-09',  18,  96000, '2026-10-12', '2026-09-20', '330044',    'pagada',    '2026-10-08', 'manual'),
(2, '2026-10',  21, 112000, '2026-11-25', '2026-10-20', '330045',    'pendiente', NULL,         'foto'),
(3, '2026-10',  32,  58000, '2026-11-30', '2026-10-10', NULL,        'pendiente', NULL,         'manual'),
(4, '2026-10',   0, 119900, '2026-11-20', NULL,         'CL-7781',   'pendiente', NULL,         'manual'),
(5, '2026-10', 180, 150000, '2026-11-18', '2026-10-12', NULL,        'pendiente', NULL,         'manual');

INSERT INTO vehicles (household_id, plate, brand, model, year, type) VALUES
(1, 'KDT482', 'Mazda',  '3 Touring', 2021, 'automovil'),
(3, 'ZXA91F', 'Yamaha', 'NMAX',      2023, 'moto');

INSERT INTO vehicle_expenses (vehicle_id, category, description, amount, date) VALUES
(1, 'combustible',   'Tanqueada',             180000, '2026-10-03'),
(1, 'mantenimiento', 'Cambio de aceite',      240000, '2026-10-21'),
(1, 'seguro',        'SOAT 2026',             980000, '2026-03-01');

INSERT INTO taxes (type, household_id, vehicle_id, year, amount, due_date, status, paid_at, paid_amount) VALUES
('predial',   1,    NULL, 2026, 2850000, '2026-07-10', 'pagado',    '2026-06-30', 2850000),
('vehicular', NULL, 1,    2026,  910000, '2026-12-11', 'pendiente', NULL,         NULL);

INSERT INTO alert_rules (service_id, threshold_type, threshold, channel) VALUES
(1, 'valor',   220000, 'app'),
(2, 'consumo',     20, 'ambos');

INSERT INTO notifications (rule_id, invoice_id, value) VALUES
(1, 3, 231000),
(2, 5, 21);

INSERT INTO incidents (code, service_id, type, started_at, description, filing_number, status) VALUES
('INC-2026-0001', 1, 'cobro', '2026-10-20', 'La factura de octubre llegó con un consumo mucho mayor al habitual.', 'ENEL-55821', 'en_gestion');

INSERT INTO incident_logs (incident_id, status, comment) VALUES
(1, 'abierto',    'Se registra el incidente.'),
(1, 'en_gestion', 'Enel recibió la reclamación con radicado ENEL-55821.');
