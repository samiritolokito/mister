-- ============================================================================
-- Mister — esquema 002: dominio + triggers (BE.2)
--
-- Se aplica dentro de BEGIN IMMEDIATE por MisterDatabase._applyMigration.
-- No incluye PRAGMAs: WAL/FK/busy_timeout se configuran en MisterDatabase.open.
--
-- Reglas:
--   - Cantidades enteras en milésimas (`*_milli`), nunca REAL/double.
--   - Fechas TEXT ISO-8601 UTC.
--   - `audit_events`, `recepcion` y `cierre` son append-only.
--   - Una OT en estado CERRADA no se muta; corrección = nuevo evento.
--   - Nada de ON DELETE CASCADE: las FK usan RESTRICT.
-- ============================================================================

CREATE TABLE brigada (
    id          TEXT PRIMARY KEY,
    nombre      TEXT NOT NULL,
    responsable TEXT,
    contacto    TEXT,
    activa      INTEGER NOT NULL DEFAULT 1 CHECK (activa IN (0, 1)),
    almacen_id  TEXT,
    notas       TEXT NOT NULL DEFAULT '',
    creada_en   TEXT NOT NULL,
    origen      TEXT NOT NULL DEFAULT 'mister'
                CHECK (origen IN ('mister', 'almacen')),
    sync_en     TEXT,
    UNIQUE (almacen_id)
);

CREATE TABLE solicitud_material (
    id             TEXT PRIMARY KEY,
    brigada_id     TEXT NOT NULL REFERENCES brigada(id) ON DELETE RESTRICT,
    origen         TEXT NOT NULL
                   CHECK (origen IN ('archivo', 'qr', 'manual', 'api')),
    estado         TEXT NOT NULL,
    notas          TEXT NOT NULL DEFAULT '',
    creada_en      TEXT NOT NULL,
    hash           TEXT NOT NULL CHECK (length(hash) = 64),
    archivo_origen TEXT
);

CREATE INDEX idx_solicitud_brigada
    ON solicitud_material(brigada_id, creada_en);

CREATE TABLE solicitud_item (
    id             INTEGER PRIMARY KEY AUTOINCREMENT,
    solicitud_id   TEXT NOT NULL
                   REFERENCES solicitud_material(id) ON DELETE RESTRICT,
    orden          INTEGER NOT NULL DEFAULT 0,
    sku            TEXT NOT NULL,
    nombre         TEXT NOT NULL DEFAULT '',
    unidad         TEXT NOT NULL DEFAULT '',
    cantidad_milli INTEGER NOT NULL CHECK (cantidad_milli >= 0),
    notas          TEXT NOT NULL DEFAULT '',
    UNIQUE (solicitud_id, orden)
);

CREATE INDEX idx_solicitud_item ON solicitud_item(solicitud_id);

CREATE TABLE orden_trabajo (
    id             TEXT PRIMARY KEY,
    folio          TEXT NOT NULL UNIQUE,
    brigada_id     TEXT NOT NULL REFERENCES brigada(id) ON DELETE RESTRICT,
    solicitud_id   TEXT REFERENCES solicitud_material(id) ON DELETE RESTRICT,
    descripcion    TEXT NOT NULL DEFAULT '',
    scheduled_for  TEXT,
    estado         TEXT NOT NULL CHECK (estado IN (
                       'solicitud_recibida', 'conciliada', 'orden_creada',
                       'asignacion_enviada', 'asignacion_recibida',
                       'recibida', 'CERRADA', 'PARCIAL')),
    creada_en      TEXT NOT NULL,
    actualizada_en TEXT,
    hash           TEXT NOT NULL CHECK (length(hash) = 64),
    origen         TEXT NOT NULL CHECK (origen IN ('mister', 'almacen')),
    almacen_ref    TEXT
);

CREATE INDEX idx_ot_brigada ON orden_trabajo(brigada_id, creada_en);
CREATE INDEX idx_ot_estado ON orden_trabajo(estado, creada_en);

CREATE TABLE ot_item (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    orden_id        TEXT NOT NULL
                    REFERENCES orden_trabajo(id) ON DELETE RESTRICT,
    orden           INTEGER NOT NULL DEFAULT 0,
    sku             TEXT NOT NULL,
    nombre          TEXT NOT NULL DEFAULT '',
    unidad          TEXT NOT NULL DEFAULT '',
    cantidad_milli  INTEGER NOT NULL CHECK (cantidad_milli >= 0),
    asignada_milli  INTEGER NOT NULL DEFAULT 0 CHECK (asignada_milli >= 0),
    recibida_milli  INTEGER NOT NULL DEFAULT 0 CHECK (recibida_milli >= 0),
    pendiente_milli INTEGER NOT NULL DEFAULT 0 CHECK (pendiente_milli >= 0),
    UNIQUE (orden_id, orden)
);

CREATE INDEX idx_ot_item ON ot_item(orden_id);

CREATE TABLE asignacion (
    id             TEXT PRIMARY KEY,
    orden_id       TEXT NOT NULL
                   REFERENCES orden_trabajo(id) ON DELETE RESTRICT,
    brigada_id     TEXT NOT NULL REFERENCES brigada(id) ON DELETE RESTRICT,
    estado         TEXT NOT NULL CHECK (estado IN (
                       'pendiente', 'reservada', 'en_preparacion',
                       'asignada', 'enviada', 'no_disponible')),
    items_json     TEXT NOT NULL DEFAULT '[]',
    almacen_ref    TEXT,
    actualizada_en TEXT NOT NULL,
    origen         TEXT NOT NULL CHECK (origen IN ('mister', 'almacen')),
    creada_en      TEXT NOT NULL
                   DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX idx_asignacion_orden ON asignacion(orden_id);

CREATE TABLE conciliacion (
    id               INTEGER PRIMARY KEY AUTOINCREMENT,
    orden_id         TEXT REFERENCES orden_trabajo(id) ON DELETE RESTRICT,
    item_sku         TEXT NOT NULL,
    solicitado_milli INTEGER NOT NULL CHECK (solicitado_milli >= 0),
    disponible_milli INTEGER NOT NULL CHECK (disponible_milli >= 0),
    asignado_milli   INTEGER NOT NULL CHECK (asignado_milli >= 0),
    pendiente_milli  INTEGER NOT NULL CHECK (pendiente_milli >= 0),
    resultado        TEXT NOT NULL
                     CHECK (resultado IN ('completo', 'parcial', 'sin_stock')),
    creada_en        TEXT NOT NULL,
    CHECK (asignado_milli + pendiente_milli = solicitado_milli)
);

CREATE INDEX idx_conciliacion_orden ON conciliacion(orden_id);

CREATE TABLE recepcion (
    id           TEXT PRIMARY KEY,
    orden_id     TEXT NOT NULL
                 REFERENCES orden_trabajo(id) ON DELETE RESTRICT,
    solicitud_id TEXT REFERENCES solicitud_material(id) ON DELETE RESTRICT,
    brigada_id   TEXT NOT NULL REFERENCES brigada(id) ON DELETE RESTRICT,
    recibido_por TEXT NOT NULL,
    recibido_en  TEXT NOT NULL,
    items_json   TEXT NOT NULL DEFAULT '[]',
    hash         TEXT NOT NULL CHECK (length(hash) = 64)
);

CREATE INDEX idx_recepcion_orden ON recepcion(orden_id);

CREATE TABLE audit_events (
    id             TEXT PRIMARY KEY,
    seq            INTEGER NOT NULL UNIQUE CHECK (seq > 0),
    occurred_at    TEXT NOT NULL,
    actor_id       TEXT NOT NULL,
    actor_name     TEXT NOT NULL DEFAULT '',
    action         TEXT NOT NULL,
    entity_type    TEXT NOT NULL,
    entity_id      TEXT NOT NULL,
    payload_json   TEXT NOT NULL DEFAULT '{}',
    correlation_id TEXT,
    prev_hash      TEXT NOT NULL CHECK (length(prev_hash) = 64),
    hash           TEXT NOT NULL CHECK (length(hash) = 64)
);

CREATE INDEX idx_audit_entity ON audit_events(entity_type, entity_id, seq);
CREATE INDEX idx_audit_action ON audit_events(action, seq);

CREATE TABLE cierre (
    id                    TEXT PRIMARY KEY,
    orden_id              TEXT NOT NULL UNIQUE
                          REFERENCES orden_trabajo(id) ON DELETE RESTRICT,
    recepcion_id          TEXT NOT NULL
                          REFERENCES recepcion(id) ON DELETE RESTRICT,
    brigada_id            TEXT NOT NULL REFERENCES brigada(id) ON DELETE RESTRICT,
    estado                TEXT NOT NULL CHECK (estado IN ('CERRADA', 'PARCIAL')),
    cerrada_en            TEXT NOT NULL,
    cerrado_por           TEXT NOT NULL,
    resumen_json          TEXT NOT NULL DEFAULT '{}',
    total_pendiente_milli INTEGER NOT NULL DEFAULT 0
                          CHECK (total_pendiente_milli >= 0),
    hash                  TEXT NOT NULL CHECK (length(hash) = 64)
);

-- ---------------------------------------------------------------------------
-- Append-only estricto
-- ---------------------------------------------------------------------------

CREATE TRIGGER trg_audit_events_no_update
BEFORE UPDATE ON audit_events
BEGIN
    SELECT RAISE(ABORT, 'APPEND_ONLY');
END;

CREATE TRIGGER trg_audit_events_no_delete
BEFORE DELETE ON audit_events
BEGIN
    SELECT RAISE(ABORT, 'APPEND_ONLY');
END;

CREATE TRIGGER trg_recepcion_no_update
BEFORE UPDATE ON recepcion
BEGIN
    SELECT RAISE(ABORT, 'APPEND_ONLY');
END;

CREATE TRIGGER trg_recepcion_no_delete
BEFORE DELETE ON recepcion
BEGIN
    SELECT RAISE(ABORT, 'APPEND_ONLY');
END;

CREATE TRIGGER trg_cierre_no_update
BEFORE UPDATE ON cierre
BEGIN
    SELECT RAISE(ABORT, 'APPEND_ONLY');
END;

CREATE TRIGGER trg_cierre_no_delete
BEFORE DELETE ON cierre
BEGIN
    SELECT RAISE(ABORT, 'APPEND_ONLY');
END;

-- ---------------------------------------------------------------------------
-- Inmutabilidad de una OT CERRADA (y de sus ítems)
-- ---------------------------------------------------------------------------

CREATE TRIGGER trg_orden_trabajo_cerrada_no_update
BEFORE UPDATE ON orden_trabajo
WHEN OLD.estado = 'CERRADA'
BEGIN
    SELECT RAISE(ABORT, 'ORDEN_CERRADA');
END;

CREATE TRIGGER trg_orden_trabajo_no_delete
BEFORE DELETE ON orden_trabajo
BEGIN
    SELECT RAISE(ABORT, 'APPEND_ONLY');
END;

CREATE TRIGGER trg_orden_trabajo_hash_inmutable
BEFORE UPDATE OF hash ON orden_trabajo
WHEN NEW.hash <> OLD.hash
BEGIN
    SELECT RAISE(ABORT, 'HASH_INMUTABLE');
END;

CREATE TRIGGER trg_solicitud_material_hash_inmutable
BEFORE UPDATE OF hash ON solicitud_material
WHEN NEW.hash <> OLD.hash
BEGIN
    SELECT RAISE(ABORT, 'HASH_INMUTABLE');
END;

CREATE TRIGGER trg_ot_item_no_insert_cerrada
BEFORE INSERT ON ot_item
WHEN (SELECT estado FROM orden_trabajo WHERE id = NEW.orden_id) = 'CERRADA'
BEGIN
    SELECT RAISE(ABORT, 'ORDEN_CERRADA');
END;

CREATE TRIGGER trg_ot_item_no_update_cerrada
BEFORE UPDATE ON ot_item
WHEN (SELECT estado FROM orden_trabajo WHERE id = OLD.orden_id) = 'CERRADA'
BEGIN
    SELECT RAISE(ABORT, 'ORDEN_CERRADA');
END;

CREATE TRIGGER trg_ot_item_no_delete_cerrada
BEFORE DELETE ON ot_item
WHEN (SELECT estado FROM orden_trabajo WHERE id = OLD.orden_id) = 'CERRADA'
BEGIN
    SELECT RAISE(ABORT, 'ORDEN_CERRADA');
END;
