import 'package:uuid/uuid.dart';

import '../core/canonical_json.dart';
import '../core/hashing.dart';
import '../models/audit_event.dart';
import 'db.dart';

/// Resultado de verificar la cadena de auditoría.
class AuditChainResult {
  /// Crea un resultado.
  const AuditChainResult({
    required this.valid,
    required this.events,
    this.firstBrokenSeq,
    required this.message,
  });

  /// `true` si la cadena está íntegra.
  final bool valid;

  /// Cantidad de eventos leídos.
  final int events;

  /// `seq` del primer evento roto, o `null` si es válida.
  final int? firstBrokenSeq;

  /// Mensaje en español (apto para API).
  final String message;

  /// Serializa el resultado para la API (`GET /api/audit/verify`).
  Map<String, Object?> toJson() => <String, Object?>{
    'valid': valid,
    'events': events,
    'firstBrokenSeq': firstBrokenSeq,
    'message': message,
  };

  @override
  String toString() =>
      'AuditChainResult(valid: $valid, events: $events, '
      'firstBrokenSeq: $firstBrokenSeq, message: $message)';
}

/// Reloj por defecto de la auditoría (UTC).
DateTime _ahoraUtc() => DateTime.now().toUtc();

/// Servicio de auditoría append-only con cadena SHA-256 (PLAN §4, BE.3).
///
/// - [append] calcula `seq`, `prevHash`, `payload_json` canónico y `hash`, e
///   inserta en `audit_events`. **Debe llamarse dentro de `db.tx(...)`** para
///   que el evento y la mutación del documento sean atómicos; si no, lanza
///   [StateError].
/// - [verifyChain] detecta huecos, reordenación y contenido alterado.
/// - `audit_events` es append-only por triggers (BE.2): no hay `UPDATE`/`DELETE`.
///
/// La fórmula es la misma que Almacén:
/// `hash = SHA-256(prev + "\n" + seq + "\n" + occurred + "\n" + actor +
/// "\n" + action + "\n" + entityType + "\n" + entityId + "\n" + payloadJson)`.
class MisterAuditService {
  /// Crea el servicio sobre [db].
  ///
  /// [uuid] y [clock] son inyectables para tests deterministas.
  MisterAuditService(this.db, {Uuid? uuid, DateTime Function()? clock})
    : _uuid = uuid ?? const Uuid(),
      _clock = clock ?? _ahoraUtc;

  /// Base de datos de Mister.
  final MisterDatabase db;

  final Uuid _uuid;
  final DateTime Function() _clock;

  /// Agrega un evento al final de la cadena y lo devuelve.
  ///
  /// [payload] se serializa con [canonicalJson] (claves ordenadas, sin
  /// espacios); [occurredAt] por defecto usa el reloj UTC. [actorName] y
  /// [correlationId] se guardan pero **no** entran en el hash.
  ///
  /// Debe ejecutarse dentro de [MisterDatabase.tx]; de lo contrario lanza
  /// [StateError] (la operación debe ser atómica con el documento).
  AuditEvent append({
    required String actorId,
    String actorName = '',
    required String action,
    required String entityType,
    required String entityId,
    Map<String, Object?> payload = const <String, Object?>{},
    String? correlationId,
    DateTime? occurredAt,
  }) {
    if (!db.inTransaction) {
      throw StateError(
        'El evento de auditoría debe escribirse dentro de una transacción '
        'de Mister (db.tx).',
      );
    }

    final last = db.selectOne(
      'SELECT seq, hash FROM audit_events ORDER BY seq DESC LIMIT 1',
    );
    final seq = last == null ? 1 : (last['seq'] as int) + 1;
    final prevHash = last == null ? genesisHash : last['hash']! as String;
    final occurred = (occurredAt ?? _clock()).toUtc().toIso8601String();
    final payloadJson = canonicalJson(payload);
    final hash = computeAuditHash(
      prevHash: prevHash,
      seq: seq,
      occurredAt: occurred,
      actorId: actorId,
      action: action,
      entityType: entityType,
      entityId: entityId,
      payloadJson: payloadJson,
    );
    final id = _uuid.v4();

    db.execute(
      'INSERT INTO audit_events (id, seq, occurred_at, actor_id, actor_name, '
      'action, entity_type, entity_id, payload_json, correlation_id, '
      'prev_hash, hash) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      <Object?>[
        id,
        seq,
        occurred,
        actorId,
        actorName,
        action,
        entityType,
        entityId,
        payloadJson,
        correlationId,
        prevHash,
        hash,
      ],
    );

    return AuditEvent(
      id: id,
      seq: seq,
      occurredAt: DateTime.parse(occurred),
      actorId: actorId,
      actorName: actorName,
      action: action,
      entityType: entityType,
      entityId: entityId,
      payload: payload,
      correlationId: correlationId,
      prevHash: prevHash,
      hash: hash,
    );
  }

  /// Verifica la cadena completa en orden de `seq`.
  ///
  /// Detecta:
  /// 1. `seq` que no empieza en 1 o tiene huecos;
  /// 2. `prev_hash` que no coincide con el `hash` anterior;
  /// 3. `hash` recalculado distinto (contenido alterado).
  AuditChainResult verifyChain() {
    final rows = db.selectMaps('SELECT * FROM audit_events ORDER BY seq ASC');
    var expectedPrev = genesisHash;
    var expectedSeq = 1;

    for (final row in rows) {
      final seq = row['seq']! as int;
      if (seq != expectedSeq) {
        return AuditChainResult(
          valid: false,
          events: rows.length,
          firstBrokenSeq: seq,
          message: 'Falta el evento $expectedSeq o el orden está alterado.',
        );
      }

      final prevHash = row['prev_hash']! as String;
      if (prevHash != expectedPrev) {
        return AuditChainResult(
          valid: false,
          events: rows.length,
          firstBrokenSeq: seq,
          message: 'El evento $seq no encadena con el anterior.',
        );
      }

      final recomputed = computeAuditHash(
        prevHash: prevHash,
        seq: seq,
        occurredAt: row['occurred_at']! as String,
        actorId: row['actor_id']! as String,
        action: row['action']! as String,
        entityType: row['entity_type']! as String,
        entityId: row['entity_id']! as String,
        payloadJson: row['payload_json']! as String,
      );
      if (recomputed != row['hash']) {
        return AuditChainResult(
          valid: false,
          events: rows.length,
          firstBrokenSeq: seq,
          message: 'El contenido del evento $seq fue alterado.',
        );
      }

      expectedPrev = row['hash']! as String;
      expectedSeq++;
    }

    return AuditChainResult(
      valid: true,
      events: rows.length,
      message: 'Cadena íntegra: ${rows.length} eventos verificados.',
    );
  }

  /// Lista eventos (más recientes primero) con filtros opcionales.
  List<AuditEvent> list({
    String? entityType,
    String? entityId,
    String? action,
    int limit = 200,
  }) {
    final where = <String>[];
    final params = <Object?>[];
    if (entityType != null && entityType.isNotEmpty) {
      where.add('entity_type = ?');
      params.add(entityType);
    }
    if (entityId != null && entityId.isNotEmpty) {
      where.add('entity_id = ?');
      params.add(entityId);
    }
    if (action != null && action.isNotEmpty) {
      where.add('action = ?');
      params.add(action);
    }
    final sql =
        'SELECT * FROM audit_events '
        '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')} '}'
        'ORDER BY seq DESC LIMIT ?';
    params.add(limit.clamp(1, 1000));
    return db
        .selectMaps(sql, params)
        .map(AuditEvent.fromRow)
        .toList(growable: false);
  }

  /// Último evento de una entidad, o `null`.
  AuditEvent? latestForEntity(String entityType, String entityId) {
    final row = db.selectOne(
      'SELECT * FROM audit_events WHERE entity_type = ? AND entity_id = ? '
      'ORDER BY seq DESC LIMIT 1',
      <Object?>[entityType, entityId],
    );
    return row == null ? null : AuditEvent.fromRow(row);
  }

  /// Todos los eventos de una entidad, en orden cronológico (`seq ASC`).
  List<AuditEvent> forEntity(String entityType, String entityId) {
    return db
        .selectMaps(
          'SELECT * FROM audit_events WHERE entity_type = ? AND entity_id = ? '
          'ORDER BY seq ASC',
          <Object?>[entityType, entityId],
        )
        .map(AuditEvent.fromRow)
        .toList(growable: false);
  }
}
