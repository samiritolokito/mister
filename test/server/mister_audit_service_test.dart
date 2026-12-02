import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:mister/core/canonical_json.dart';
import 'package:mister/core/hashing.dart';
import 'package:mister/models/audit_event.dart';
import 'package:mister/server/db.dart';
import 'package:mister/server/mister_audit_service.dart';

final DateTime _fecha = DateTime.utc(2026, 1, 15, 10, 30);

void main() {
  late Directory tempDir;
  late String dbPath;
  late MisterDatabase db;
  late MisterAuditService audit;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('mister_be3_');
    dbPath = p.join(tempDir.path, 'mister.db');
    db = MisterDatabase.open(dbPath);
    audit = MisterAuditService(db, clock: () => _fecha);
  });

  tearDown(() {
    db.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  AuditEvent agregar({
    String action = 'orden.creada',
    String entityType = 'orden_trabajo',
    String entityId = 'o-1',
    Map<String, Object?> payload = const <String, Object?>{},
    String? correlationId,
  }) {
    return db.tx(
      () => audit.append(
        actorId: 'u-1',
        actorName: 'Ana',
        action: action,
        entityType: entityType,
        entityId: entityId,
        payload: payload,
        correlationId: correlationId,
      ),
    );
  }

  group('append', () {
    test('primer evento: seq 1, génesis y hash válido', () {
      final evento = agregar();

      expect(evento.seq, 1);
      expect(evento.prevHash, genesisHash);
      expect(isSha256Hex(evento.hash), isTrue);
      expect(evento.occurredAt, _fecha);
      expect(evento.actorId, 'u-1');
      expect(evento.actorName, 'Ana');

      final resultado = audit.verifyChain();
      expect(resultado.valid, isTrue);
      expect(resultado.events, 1);
      expect(resultado.firstBrokenSeq, isNull);
    });

    test('segundo evento encadena con el primero', () {
      final primero = agregar();
      final segundo = agregar(entityId: 'o-2');

      expect(segundo.seq, 2);
      expect(segundo.prevHash, primero.hash);
      expect(segundo.hash, isNot(primero.hash));

      final resultado = audit.verifyChain();
      expect(resultado.valid, isTrue);
      expect(resultado.events, 2);
    });

    test('exige estar dentro de una transacción', () {
      expect(
        () => audit.append(
          actorId: 'u-1',
          action: 'x',
          entityType: 'y',
          entityId: 'z',
        ),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'mensaje',
            contains('transacción'),
          ),
        ),
      );
      expect(db.selectMaps('SELECT * FROM audit_events'), isEmpty);
    });

    test('rollback no deja evento y no rompe la secuencia', () {
      expect(
        () => db.tx<void>(() {
          audit.append(
            actorId: 'u-1',
            action: 'falla',
            entityType: 'orden_trabajo',
            entityId: 'o-1',
          );
          throw StateError('falla de negocio');
        }),
        throwsStateError,
      );

      expect(db.selectMaps('SELECT * FROM audit_events'), isEmpty);
      expect(audit.verifyChain().valid, isTrue);

      final siguiente = agregar();
      expect(siguiente.seq, 1);
      expect(siguiente.prevHash, genesisHash);
    });

    test('payload se persiste como JSON canónico', () {
      agregar(
        payload: <String, Object?>{
          'b': 2,
          'a': <String, Object?>{'d': 4, 'c': 3},
        },
      );

      final fila = db.selectOne('SELECT payload_json FROM audit_events');

      expect(fila?['payload_json'], '{"a":{"c":3,"d":4},"b":2}');
    });

    test('el hash no incluye actor_name ni correlation_id', () {
      agregar(correlationId: 'c-1');
      final fila = db.selectOne('SELECT * FROM audit_events')!;

      final recalculado = computeAuditHash(
        prevHash: fila['prev_hash']! as String,
        seq: fila['seq']! as int,
        occurredAt: fila['occurred_at']! as String,
        actorId: fila['actor_id']! as String,
        action: fila['action']! as String,
        entityType: fila['entity_type']! as String,
        entityId: fila['entity_id']! as String,
        payloadJson: fila['payload_json']! as String,
      );

      expect(recalculado, fila['hash']);
    });
  });

  group('verifyChain', () {
    test('cadena vacía es válida', () {
      final resultado = audit.verifyChain();

      expect(resultado.valid, isTrue);
      expect(resultado.events, 0);
      expect(resultado.message, contains('0 eventos'));
    });

    test('detecta contenido alterado', () {
      agregar();
      db.execute('DROP TRIGGER trg_audit_events_no_update');
      db.execute(
        'UPDATE audit_events SET payload_json = ? WHERE seq = 1',
        <Object?>['{"x":1}'],
      );

      final resultado = audit.verifyChain();

      expect(resultado.valid, isFalse);
      expect(resultado.events, 1);
      expect(resultado.firstBrokenSeq, 1);
      expect(resultado.message, contains('alterado'));
    });

    test('detecta huecos en seq', () {
      agregar();
      db.execute(
        'INSERT INTO audit_events '
        '(id, seq, occurred_at, actor_id, action, entity_type, entity_id, '
        'prev_hash, hash) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
        <Object?>[
          'hueco',
          3,
          '2026-01-15T10:30:00.000Z',
          'u-1',
          'x',
          'y',
          'z',
          genesisHash,
          'b' * 64,
        ],
      );

      final resultado = audit.verifyChain();

      expect(resultado.valid, isFalse);
      expect(resultado.firstBrokenSeq, 3);
      expect(resultado.message, contains('Falta el evento 2'));
    });

    test('detecta prev_hash roto', () {
      agregar();
      agregar(entityId: 'o-2');
      db.execute('DROP TRIGGER trg_audit_events_no_update');
      db.execute(
        'UPDATE audit_events SET prev_hash = ? WHERE seq = 2',
        <Object?>['b' * 64],
      );

      final resultado = audit.verifyChain();

      expect(resultado.valid, isFalse);
      expect(resultado.firstBrokenSeq, 2);
      expect(resultado.message, contains('no encadena'));
    });

    test('toJson expone el resultado para la API', () {
      agregar();

      final json = audit.verifyChain().toJson();

      expect(json['valid'], isTrue);
      expect(json['events'], 1);
      expect(json['firstBrokenSeq'], isNull);
      expect(json['message'], isA<String>());
    });
  });

  group('consultas', () {
    test('list filtra y ordena de más reciente a más antiguo', () {
      agregar(action: 'a', entityId: 'o-1');
      agregar(action: 'b', entityId: 'o-1');
      agregar(action: 'a', entityId: 'o-2');

      expect(audit.list().map((evento) => evento.seq).toList(), <int>[3, 2, 1]);
      expect(audit.list(limit: 2).map((evento) => evento.seq), <int>[3, 2]);
      expect(audit.list(action: 'a').map((evento) => evento.seq), <int>[3, 1]);
      expect(
        audit
            .list(entityType: 'orden_trabajo', entityId: 'o-2')
            .map((evento) => evento.seq),
        <int>[3],
      );
      expect(audit.list(limit: 0), hasLength(1));
    });

    test('latestForEntity y forEntity', () {
      agregar(entityId: 'o-1', action: 'primera');
      agregar(entityId: 'o-2', action: 'otra');
      agregar(entityId: 'o-1', action: 'ultima');

      final ultimo = audit.latestForEntity('orden_trabajo', 'o-1');
      expect(ultimo?.seq, 3);
      expect(ultimo?.action, 'ultima');

      final todos = audit.forEntity('orden_trabajo', 'o-1');
      expect(todos.map((evento) => evento.seq), <int>[1, 3]);
      expect(audit.latestForEntity('orden_trabajo', 'no-existe'), isNull);
    });

    test('AuditEvent.fromRow/toRow hace round-trip', () {
      final evento = agregar(
        payload: <String, Object?>{'b': 1, 'a': 2},
        correlationId: 'c-1',
      );
      final fila = db.selectOne('SELECT * FROM audit_events')!;
      final leido = AuditEvent.fromRow(fila);

      expect(leido, evento);
      expect(leido.toRow()['payload_json'], canonicalJson(evento.payload));
      expect(leido.toJson()['payload'], evento.payload);
    });
  });

  test('reabrir la base continúa la cadena', () {
    final primero = agregar();
    db.close();

    db = MisterDatabase.open(dbPath);
    audit = MisterAuditService(db, clock: () => _fecha);
    final segundo = agregar(entityId: 'o-2');

    expect(segundo.seq, 2);
    expect(segundo.prevHash, primero.hash);
    expect(audit.verifyChain().valid, isTrue);
  });
}
