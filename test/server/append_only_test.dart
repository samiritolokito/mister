import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import 'package:mister/server/db.dart';

void main() {
  late Directory tempDir;
  late MisterDatabase db;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('mister_be2_');
    db = MisterDatabase.open(p.join(tempDir.path, 'mister.db'));
  });

  tearDown(() {
    db.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('la versión del código coincide con las migraciones', () {
    expect(misterSchemaVersion, misterMigrationAssets.length);
    expect(db.schemaVersion, misterSchemaVersion);
  });

  test('las tablas y triggers de BE.2 existen', () {
    final tables = _names(db, 'table');
    expect(
      tables,
      containsAll(<String>[
        'settings',
        'brigada',
        'solicitud_material',
        'solicitud_item',
        'orden_trabajo',
        'ot_item',
        'asignacion',
        'conciliacion',
        'recepcion',
        'audit_events',
        'cierre',
      ]),
    );

    final triggers = _names(db, 'trigger');
    expect(
      triggers,
      containsAll(<String>[
        'trg_audit_events_no_update',
        'trg_audit_events_no_delete',
        'trg_recepcion_no_update',
        'trg_recepcion_no_delete',
        'trg_cierre_no_update',
        'trg_cierre_no_delete',
        'trg_orden_trabajo_cerrada_no_update',
        'trg_orden_trabajo_no_delete',
        'trg_orden_trabajo_hash_inmutable',
        'trg_solicitud_material_hash_inmutable',
        'trg_ot_item_no_insert_cerrada',
        'trg_ot_item_no_update_cerrada',
        'trg_ot_item_no_delete_cerrada',
      ]),
    );
  });

  test('las inserciones base funcionan (FK y defaults)', () {
    _seedAll(db);

    expect(db.selectMaps('SELECT * FROM brigada'), hasLength(1));
    expect(db.selectMaps('SELECT * FROM solicitud_material'), hasLength(1));
    expect(db.selectMaps('SELECT * FROM solicitud_item'), hasLength(1));
    expect(db.selectMaps('SELECT * FROM orden_trabajo'), hasLength(1));
    expect(db.selectMaps('SELECT * FROM ot_item'), hasLength(1));
    expect(db.selectMaps('SELECT * FROM asignacion'), hasLength(1));
    expect(db.selectMaps('SELECT * FROM conciliacion'), hasLength(1));
    expect(db.selectMaps('SELECT * FROM recepcion'), hasLength(1));
    expect(db.selectMaps('SELECT * FROM audit_events'), hasLength(1));
    expect(db.selectMaps('SELECT * FROM cierre'), hasLength(1));
  });

  test('audit_events es append-only: UPDATE y DELETE fallan', () {
    _insertBrigada(db);
    _insertOt(db);
    _insertAudit(db);

    expect(
      () => db.execute(
        'UPDATE audit_events SET payload_json = ? WHERE id = ?',
        ['{"x":1}', 'a1'],
      ),
      _sqliteError('APPEND_ONLY'),
    );
    expect(
      () => db.execute('DELETE FROM audit_events WHERE id = ?', ['a1']),
      _sqliteError('APPEND_ONLY'),
    );
  });

  test('recepcion es append-only: UPDATE y DELETE fallan', () {
    _insertBrigada(db);
    _insertOt(db);
    _insertRecepcion(db);

    expect(
      () => db.execute('UPDATE recepcion SET recibido_por = ? WHERE id = ?', [
        'Otra',
        'r1',
      ]),
      _sqliteError('APPEND_ONLY'),
    );
    expect(
      () => db.execute('DELETE FROM recepcion WHERE id = ?', ['r1']),
      _sqliteError('APPEND_ONLY'),
    );
  });

  test('cierre es append-only: UPDATE y DELETE fallan', () {
    _insertBrigada(db);
    _insertOt(db);
    _insertRecepcion(db);
    _insertCierre(db);

    expect(
      () => db.execute('UPDATE cierre SET estado = ? WHERE id = ?', [
        'PARCIAL',
        'c1',
      ]),
      _sqliteError('APPEND_ONLY'),
    );
    expect(
      () => db.execute('DELETE FROM cierre WHERE id = ?', ['c1']),
      _sqliteError('APPEND_ONLY'),
    );
  });

  test('una OT CERRADA no se modifica ni se borra', () {
    _insertBrigada(db);
    _insertOt(db, estado: 'CERRADA');

    expect(
      () => db.execute(
        'UPDATE orden_trabajo SET descripcion = ? WHERE id = ?',
        ['cambio', 'o1'],
      ),
      _sqliteError('ORDEN_CERRADA'),
    );
    expect(
      () => db.execute('UPDATE orden_trabajo SET estado = ? WHERE id = ?', [
        'recibida',
        'o1',
      ]),
      _sqliteError('ORDEN_CERRADA'),
    );
    expect(
      () => db.execute('DELETE FROM orden_trabajo WHERE id = ?', ['o1']),
      _sqliteError('APPEND_ONLY'),
    );
  });

  test('una OT no cerrada sí se puede actualizar', () {
    _insertBrigada(db);
    _insertOt(db, estado: 'recibida');

    expect(
      () => db.execute(
        'UPDATE orden_trabajo SET descripcion = ?, estado = ? WHERE id = ?',
        ['lista', 'conciliada', 'o1'],
      ),
      returnsNormally,
    );
    final row = db.selectOne(
      'SELECT estado, descripcion FROM orden_trabajo WHERE id = ?',
      ['o1'],
    );
    expect(row?['estado'], 'conciliada');
    expect(row?['descripcion'], 'lista');
  });

  test('el hash de OT y solicitud es inmutable', () {
    _insertBrigada(db);
    _insertSolicitud(db);
    _insertOt(db);

    final otroHash = _hex('b');
    expect(
      () => db.execute('UPDATE orden_trabajo SET hash = ? WHERE id = ?', [
        otroHash,
        'o1',
      ]),
      _sqliteError('HASH_INMUTABLE'),
    );
    expect(
      () => db.execute('UPDATE solicitud_material SET hash = ? WHERE id = ?', [
        otroHash,
        's1',
      ]),
      _sqliteError('HASH_INMUTABLE'),
    );
  });

  test('los ítems de una OT CERRADA no se insertan, actualizan ni borran', () {
    _insertBrigada(db);
    _insertOt(db, estado: 'recibida');
    _insertOtItem(db);
    db.execute('UPDATE orden_trabajo SET estado = ? WHERE id = ?', [
      'CERRADA',
      'o1',
    ]);

    expect(
      () => _insertOtItem(db, orden: 1, sku: 'SKU-2'),
      _sqliteError('ORDEN_CERRADA'),
    );
    expect(
      () => db.execute(
        'UPDATE ot_item SET cantidad_milli = ? WHERE orden_id = ?',
        [2000, 'o1'],
      ),
      _sqliteError('ORDEN_CERRADA'),
    );
    expect(
      () => db.execute('DELETE FROM ot_item WHERE orden_id = ?', ['o1']),
      _sqliteError('ORDEN_CERRADA'),
    );
  });

  test('las FK están activas y usan RESTRICT', () {
    _insertBrigada(db);
    _insertOt(db);

    expect(
      () => db.execute(
        'INSERT INTO orden_trabajo '
        '(id, folio, brigada_id, estado, creada_en, hash, origen) '
        'VALUES (?, ?, ?, ?, ?, ?, ?)',
        ['o2', 'OT-2', 'no-existe', 'recibida', _iso, _hex('a'), 'mister'],
      ),
      throwsA(isA<SqliteException>()),
    );

    expect(
      () => db.execute('DELETE FROM brigada WHERE id = ?', ['b1']),
      throwsA(isA<SqliteException>()),
    );
  });

  test('CHECKs de enums y milésimas', () {
    _insertBrigada(db);

    expect(
      () => db.execute(
        'INSERT INTO orden_trabajo '
        '(id, folio, brigada_id, estado, creada_en, hash, origen) '
        'VALUES (?, ?, ?, ?, ?, ?, ?)',
        ['o2', 'OT-2', 'b1', 'cerrada', _iso, _hex('a'), 'mister'],
      ),
      throwsA(isA<SqliteException>()),
    );

    _insertOt(db);
    expect(
      () => db.execute(
        'INSERT INTO conciliacion '
        '(orden_id, item_sku, solicitado_milli, disponible_milli, '
        'asignado_milli, pendiente_milli, resultado, creada_en) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        ['o1', 'SKU-1', 1000, 500, 500, 400, 'parcial', _iso],
      ),
      throwsA(isA<SqliteException>()),
    );
    expect(
      () => db.execute(
        'INSERT INTO conciliacion '
        '(orden_id, item_sku, solicitado_milli, disponible_milli, '
        'asignado_milli, pendiente_milli, resultado, creada_en) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        ['o1', 'SKU-1', 1000, 500, 500, 500, 'sinStock', _iso],
      ),
      throwsA(isA<SqliteException>()),
    );
  });

  test('migración v1 → v2 conserva settings y crea el dominio', () {
    final migrationDir = Directory.systemTemp.createTempSync('mister_mig_');
    addTearDown(() {
      if (migrationDir.existsSync()) {
        migrationDir.deleteSync(recursive: true);
      }
    });

    final path = p.join(migrationDir.path, 'mister.db');
    final sql1 = File(misterMigrationAssets[0]).readAsStringSync();
    final sql2 = File(misterMigrationAssets[1]).readAsStringSync();

    final v1 = MisterDatabase.open(path, migrations: <String>[sql1]);
    expect(v1.schemaVersion, 1);
    v1.execute(
      'INSERT INTO settings (key, value, updated_at) VALUES (?, ?, ?)',
      ['empresa', 'Mister', _iso],
    );
    expect(
      v1.selectOne('SELECT name FROM sqlite_master WHERE name = ?', [
        'orden_trabajo',
      ]),
      isNull,
    );
    v1.close();

    final v2 = MisterDatabase.open(path, migrations: <String>[sql1, sql2]);
    expect(v2.schemaVersion, 2);
    expect(
      v2.selectOne('SELECT value FROM settings WHERE key = ?', [
        'empresa',
      ])?['value'],
      'Mister',
    );
    expect(
      v2.selectOne('SELECT name FROM sqlite_master WHERE name = ?', [
        'orden_trabajo',
      ])?['name'],
      'orden_trabajo',
    );
    v2.close();
  });

  test('si una migración falla hay rollback y user_version no avanza', () {
    final migrationDir = Directory.systemTemp.createTempSync('mister_mig_');
    addTearDown(() {
      if (migrationDir.existsSync()) {
        migrationDir.deleteSync(recursive: true);
      }
    });

    final path = p.join(migrationDir.path, 'mister.db');
    final sql1 = File(misterMigrationAssets[0]).readAsStringSync();

    expect(
      () => MisterDatabase.open(
        path,
        migrations: <String>[sql1, 'CREATE TABLE rota ('],
      ),
      throwsA(isA<SqliteException>()),
    );

    final db = MisterDatabase.open(path, migrations: <String>[sql1]);
    expect(db.schemaVersion, 1);
    expect(
      db.selectOne('SELECT name FROM sqlite_master WHERE name = ?', [
        'orden_trabajo',
      ]),
      isNull,
    );
    expect(
      db.selectOne('SELECT name FROM sqlite_master WHERE name = ?', ['rota']),
      isNull,
    );
    db.close();
  });
}

Set<String> _names(MisterDatabase db, String type) {
  return db
      .selectMaps(
        "SELECT name FROM sqlite_master WHERE type = ? AND name NOT LIKE 'sqlite_%'",
        [type],
      )
      .map((row) => row['name'].toString())
      .toSet();
}

const String _iso = '2026-01-01T00:00:00.000Z';
const String _genesis =
    '0000000000000000000000000000000000000000000000000000000000000000';

String _hex(String char) => List<String>.filled(64, char).join();

Matcher _sqliteError(String code) => throwsA(
  isA<SqliteException>().having(
    (error) => error.message.toUpperCase(),
    'message',
    contains(code),
  ),
);

void _insertBrigada(MisterDatabase db, {String id = 'b1'}) {
  db.execute('INSERT INTO brigada (id, nombre, creada_en) VALUES (?, ?, ?)', [
    id,
    'Brigada $id',
    _iso,
  ]);
}

void _insertSolicitud(MisterDatabase db, {String id = 's1'}) {
  db.execute(
    'INSERT INTO solicitud_material '
    '(id, brigada_id, origen, estado, creada_en, hash) '
    'VALUES (?, ?, ?, ?, ?, ?)',
    [id, 'b1', 'manual', 'recibida', _iso, _hex('a')],
  );
}

void _insertOt(
  MisterDatabase db, {
  String id = 'o1',
  String folio = 'OT-2026-000001',
  String estado = 'recibida',
  String origen = 'mister',
}) {
  db.execute(
    'INSERT INTO orden_trabajo '
    '(id, folio, brigada_id, descripcion, estado, creada_en, hash, origen) '
    'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
    [id, folio, 'b1', '', estado, _iso, _hex('a'), origen],
  );
}

void _insertOtItem(MisterDatabase db, {int orden = 0, String sku = 'SKU-1'}) {
  db.execute(
    'INSERT INTO ot_item '
    '(orden_id, orden, sku, cantidad_milli, pendiente_milli) '
    'VALUES (?, ?, ?, ?, ?)',
    ['o1', orden, sku, 1000, 1000],
  );
}

void _insertRecepcion(MisterDatabase db, {String id = 'r1'}) {
  db.execute(
    'INSERT INTO recepcion '
    '(id, orden_id, brigada_id, recibido_por, recibido_en, items_json, hash) '
    'VALUES (?, ?, ?, ?, ?, ?, ?)',
    [id, 'o1', 'b1', 'Ana', _iso, '[]', _hex('a')],
  );
}

void _insertAudit(MisterDatabase db, {String id = 'a1', int seq = 1}) {
  db.execute(
    'INSERT INTO audit_events '
    '(id, seq, occurred_at, actor_id, action, entity_type, entity_id, '
    'payload_json, prev_hash, hash) '
    'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
    [
      id,
      seq,
      _iso,
      'u1',
      'crear',
      'orden_trabajo',
      'o1',
      '{}',
      _genesis,
      _hex('a'),
    ],
  );
}

void _insertCierre(MisterDatabase db, {String id = 'c1'}) {
  db.execute(
    'INSERT INTO cierre '
    '(id, orden_id, recepcion_id, brigada_id, estado, cerrada_en, '
    'cerrado_por, hash) '
    'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
    [id, 'o1', 'r1', 'b1', 'CERRADA', _iso, 'Ana', _hex('a')],
  );
}

void _seedAll(MisterDatabase db) {
  _insertBrigada(db);
  _insertSolicitud(db);
  db.execute(
    'INSERT INTO solicitud_item '
    '(solicitud_id, orden, sku, nombre, unidad, cantidad_milli) '
    'VALUES (?, ?, ?, ?, ?, ?)',
    ['s1', 0, 'SKU-1', 'Cemento', 'SACO', 1000],
  );
  _insertOt(db);
  _insertOtItem(db);
  db.execute(
    'INSERT INTO asignacion '
    '(id, orden_id, brigada_id, estado, actualizada_en, origen) '
    'VALUES (?, ?, ?, ?, ?, ?)',
    ['as1', 'o1', 'b1', 'pendiente', _iso, 'mister'],
  );
  db.execute(
    'INSERT INTO conciliacion '
    '(orden_id, item_sku, solicitado_milli, disponible_milli, '
    'asignado_milli, pendiente_milli, resultado, creada_en) '
    'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
    ['o1', 'SKU-1', 1000, 500, 500, 500, 'parcial', _iso],
  );
  _insertRecepcion(db);
  _insertAudit(db);
  _insertCierre(db);
}
