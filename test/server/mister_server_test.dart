import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import 'package:mister/server/db.dart';
import 'package:mister/server/mister_server.dart';

void main() {
  late Directory tempDir;
  late String dbPath;
  late String schema;
  late MisterDatabase db;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('mister_be1_');
    dbPath = p.join(tempDir.path, 'mister.db');
    schema = File(misterSchemaAsset).readAsStringSync();
    db = MisterDatabase.open(dbPath, schema: schema);
  });

  tearDown(() {
    db.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('MisterDatabase', () {
    test('aplica WAL, claves foráneas y busy_timeout', () {
      expect(db.journalMode, 'wal');
      expect(db.foreignKeysEnabled, isTrue);
      expect(db.busyTimeoutMs, 5000);
      expect(db.schemaVersion, misterSchemaVersion);
    });

    test('tx confirma los cambios', () {
      db.tx(() {
        db.execute(
          'INSERT INTO settings (key, value, updated_at) VALUES (?, ?, ?)',
          ['empresa', 'Mister', DateTime.now().toUtc().toIso8601String()],
        );
      });

      final row = db.selectOne('SELECT value FROM settings WHERE key = ?', [
        'empresa',
      ]);
      expect(row?['value'], 'Mister');
    });

    test('tx revierte todo si el cuerpo lanza', () {
      expect(
        () => db.tx(() {
          db.execute(
            'INSERT INTO settings (key, value, updated_at) VALUES (?, ?, ?)',
            ['fallo', 'x', DateTime.now().toUtc().toIso8601String()],
          );
          throw StateError('fallo simulado');
        }),
        throwsStateError,
      );

      final row = db.selectOne('SELECT value FROM settings WHERE key = ?', [
        'fallo',
      ]);
      expect(row, isNull);
    });

    test('BEGIN IMMEDIATE desactiva autocommit dentro y lo restaura', () {
      late bool inside;
      db.tx(() {
        inside = db.raw.autocommit;
        db.execute(
          'INSERT INTO settings (key, value, updated_at) VALUES (?, ?, ?)',
          ['tx', '1', DateTime.now().toUtc().toIso8601String()],
        );
        expect(db.inTransaction, isTrue);
      });

      expect(inside, isFalse);
      expect(db.raw.autocommit, isTrue);
      expect(db.inTransaction, isFalse);
    });

    test('no anida transacciones', () {
      expect(() => db.tx(() => db.tx(() => 1)), throwsStateError);
      expect(db.inTransaction, isFalse);
    });

    test('las claves foráneas se aplican', () {
      db.execute('CREATE TABLE padre (id TEXT PRIMARY KEY)');
      db.execute(
        'CREATE TABLE hijo ('
        'id TEXT PRIMARY KEY, '
        'padre_id TEXT NOT NULL REFERENCES padre(id)'
        ')',
      );

      expect(
        () => db.execute('INSERT INTO hijo (id, padre_id) VALUES (?, ?)', [
          'h1',
          'no-existe',
        ]),
        throwsA(isA<SqliteException>()),
      );

      db.execute('INSERT INTO padre (id) VALUES (?)', ['p1']);
      db.execute('INSERT INTO hijo (id, padre_id) VALUES (?, ?)', ['h1', 'p1']);
      expect(db.selectMaps('SELECT * FROM hijo'), hasLength(1));
    });

    test('reabrir una base existente conserva el esquema', () {
      db.execute(
        'INSERT INTO settings (key, value, updated_at) VALUES (?, ?, ?)',
        ['persistente', 'sí', DateTime.now().toUtc().toIso8601String()],
      );
      db.close();

      db = MisterDatabase.open(dbPath, schema: schema);
      expect(db.schemaVersion, misterSchemaVersion);
      final row = db.selectOne('SELECT value FROM settings WHERE key = ?', [
        'persistente',
      ]);
      expect(row?['value'], 'sí');
    });
  });

  group('MisterServer', () {
    test('arranca en puerto efímero y /health informa WAL y FK', () async {
      final server = MisterServer(db);
      addTearDown(server.stop);

      final info = await server.start();
      expect(info.port, greaterThan(0));
      expect(info.url, startsWith('http://127.0.0.1:'));
      expect(info.schemaVersion, misterSchemaVersion);

      final result = await _getJson(Uri.parse('${info.url}/health'));
      expect(result.status, 200);

      final body = result.body as Map<String, dynamic>;
      expect(body['ok'], isTrue);
      expect(body['name'], 'Mister');
      expect(body['schemaVersion'], misterSchemaVersion);

      final database = body['database'] as Map<String, dynamic>;
      expect(database['wal'], isTrue);
      expect(database['foreignKeys'], isTrue);
      expect(database['busyTimeoutMs'], 5000);
    });

    test('responde 404 JSON en rutas desconocidas', () async {
      final server = MisterServer(db);
      addTearDown(server.stop);
      final info = await server.start();

      final result = await _getJson(Uri.parse('${info.url}/ruta-inexistente'));
      expect(result.status, 404);
      final body = result.body as Map<String, dynamic>;
      expect(body['code'], 'NO_ENCONTRADO');
      expect(body['message'], isNotEmpty);
    });

    test('start es idempotente y stop libera el puerto', () async {
      final server = MisterServer(db);
      final first = await server.start();
      final second = await server.start();
      expect(second.port, first.port);
      expect(server.running, isTrue);

      await server.stop();
      expect(server.running, isFalse);
      expect(server.info, isNull);
    });
  });
}

Future<_HttpResult> _getJson(Uri uri) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(uri);
    final response = await request.close();
    final body = await utf8.decoder.bind(response).join();
    return _HttpResult(status: response.statusCode, body: jsonDecode(body));
  } finally {
    client.close(force: true);
  }
}

class _HttpResult {
  const _HttpResult({required this.status, required this.body});

  final int status;
  final Object? body;
}
