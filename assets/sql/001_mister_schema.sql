-- ============================================================================
-- Mister — esquema 001 (BE.1)
-- SQLite 3.35+ con WAL, claves foráneas y transacciones BEGIN IMMEDIATE.
--
-- BE.1 crea solo la infraestructura mínima. Las tablas de dominio
-- (brigada, solicitud, OT, asignación, recepción, cierre, audit_events) y
-- sus triggers append-only se añaden en BE.2.
-- ============================================================================

PRAGMA foreign_keys = ON;
PRAGMA journal_mode = WAL;
PRAGMA synchronous = NORMAL;
PRAGMA busy_timeout = 5000;

-- Configuración local del servidor Mister (clave/valor).
CREATE TABLE IF NOT EXISTS settings (
    key        TEXT PRIMARY KEY,
    value      TEXT NOT NULL,
    updated_at TEXT NOT NULL
);
