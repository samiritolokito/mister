// ignore_for_file: prefer_initializing_formals
import 'dart:convert';

import '../core/canonical_json.dart';
import 'model_json.dart';

/// Evento de auditoría append-only de Mister (PLAN §4 `AuditEvent`).
///
/// Modelo **inmutable**. [payload] es el mapa original; se persiste como
/// `payload_json` canónico. [prevHash] y [hash] forman la cadena SHA-256:
/// [hash] = [computeAuditHash] de los campos + `payload_json`.
class AuditEvent {
  /// Crea un evento de auditoría.
  const AuditEvent({
    required this.id,
    required this.seq,
    required DateTime occurredAt,
    required this.actorId,
    this.actorName = '',
    required this.action,
    required this.entityType,
    required this.entityId,
    this.payload = const <String, Object?>{},
    this.correlationId,
    required this.prevHash,
    required this.hash,
  }) : _occurredAt = occurredAt;

  /// Id del evento (UUID).
  final String id;

  /// Secuencia monotónica desde 1, sin huecos.
  final int seq;

  final DateTime _occurredAt;

  /// Fecha del evento en UTC.
  DateTime get occurredAt => _occurredAt.toUtc();

  /// Id del actor (foto histórica; no es FK).
  final String actorId;

  /// Nombre del actor (foto histórica; no entra en el hash).
  final String actorName;

  /// Acción (p. ej. `orden.creada`).
  final String action;

  /// Tipo de entidad afectada.
  final String entityType;

  /// Id de la entidad afectada.
  final String entityId;

  /// Carga útil del evento (se serializa con [canonicalJson]).
  final Map<String, Object?> payload;

  /// Id de correlación opcional (no entra en el hash).
  final String? correlationId;

  /// Hash del evento anterior ([genesisHash] en el primero).
  final String prevHash;

  /// SHA-256 hexadecimal del evento.
  final String hash;

  /// Construye un evento desde una fila de `audit_events`.
  factory AuditEvent.fromRow(Map<String, Object?> row) {
    final payloadRaw = texto(
      primerValor(row, const ['payload_json', 'payloadJson']),
    );
    return AuditEvent(
      id: texto(row['id']),
      seq: entero(row['seq']),
      occurredAt: fecha(row['occurred_at']) ?? epochUtc,
      actorId: texto(row['actor_id']),
      actorName: texto(row['actor_name']),
      action: texto(row['action']),
      entityType: texto(row['entity_type']),
      entityId: texto(row['entity_id']),
      payload: payloadRaw.isEmpty
          ? const <String, Object?>{}
          : asJsonMap(jsonDecode(payloadRaw)),
      correlationId: textoOpcional(row['correlation_id']),
      prevHash: texto(row['prev_hash']),
      hash: texto(row['hash']),
    );
  }

  /// Construye un evento desde JSON (acepta `payload` mapa o `payloadJson`).
  factory AuditEvent.fromJson(Map<String, Object?> json) {
    final payloadRaw = primerValor(json, const ['payloadJson', 'payload_json']);
    final payload = json['payload'];
    return AuditEvent(
      id: texto(primerValor(json, const ['id', 'eventId', 'event_id'])),
      seq: entero(primerValor(json, const ['seq', 'sequence'])),
      occurredAt:
          fecha(primerValor(json, const ['occurredAt', 'occurred_at'])) ??
          epochUtc,
      actorId: texto(primerValor(json, const ['actorId', 'actor_id'])),
      actorName: texto(primerValor(json, const ['actorName', 'actor_name'])),
      action: texto(json['action']),
      entityType: texto(primerValor(json, const ['entityType', 'entity_type'])),
      entityId: texto(primerValor(json, const ['entityId', 'entity_id'])),
      payload: payload is Map
          ? mapa(payload)
          : payloadRaw == null
          ? const <String, Object?>{}
          : asJsonMap(jsonDecode(texto(payloadRaw))),
      correlationId: textoOpcional(
        primerValor(json, const ['correlationId', 'correlation_id']),
      ),
      prevHash: texto(primerValor(json, const ['prevHash', 'prev_hash'])),
      hash: texto(json['hash']),
    );
  }

  /// Serializa a JSON con el `payload` como mapa.
  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'seq': seq,
    'occurredAt': occurredAt.toIso8601String(),
    'actorId': actorId,
    'actorName': actorName,
    'action': action,
    'entityType': entityType,
    'entityId': entityId,
    'payload': payload,
    'correlationId': correlationId,
    'prevHash': prevHash,
    'hash': hash,
  };

  /// Serializa a la fila de `audit_events` (`payload_json` canónico).
  Map<String, Object?> toRow() => <String, Object?>{
    'id': id,
    'seq': seq,
    'occurred_at': occurredAt.toIso8601String(),
    'actor_id': actorId,
    'actor_name': actorName,
    'action': action,
    'entity_type': entityType,
    'entity_id': entityId,
    'payload_json': canonicalJson(payload),
    'correlation_id': correlationId,
    'prev_hash': prevHash,
    'hash': hash,
  };

  /// Copia con campos reemplazados.
  ///
  /// [correlationId] admite `null` explícito.
  AuditEvent copyWith({
    String? id,
    int? seq,
    DateTime? occurredAt,
    String? actorId,
    String? actorName,
    String? action,
    String? entityType,
    String? entityId,
    Map<String, Object?>? payload,
    Object? correlationId = _sinCambio,
    String? prevHash,
    String? hash,
  }) {
    return AuditEvent(
      id: id ?? this.id,
      seq: seq ?? this.seq,
      occurredAt: occurredAt ?? this.occurredAt,
      actorId: actorId ?? this.actorId,
      actorName: actorName ?? this.actorName,
      action: action ?? this.action,
      entityType: entityType ?? this.entityType,
      entityId: entityId ?? this.entityId,
      payload: payload ?? this.payload,
      correlationId: correlationId == _sinCambio
          ? this.correlationId
          : correlationId as String?,
      prevHash: prevHash ?? this.prevHash,
      hash: hash ?? this.hash,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AuditEvent &&
        other.id == id &&
        other.seq == seq &&
        other.occurredAt.microsecondsSinceEpoch ==
            occurredAt.microsecondsSinceEpoch &&
        other.actorId == actorId &&
        other.actorName == actorName &&
        other.action == action &&
        other.entityType == entityType &&
        other.entityId == entityId &&
        canonicalJson(other.payload) == canonicalJson(payload) &&
        other.correlationId == correlationId &&
        other.prevHash == prevHash &&
        other.hash == hash;
  }

  @override
  int get hashCode => Object.hash(
    id,
    seq,
    occurredAt.microsecondsSinceEpoch,
    actorId,
    actorName,
    action,
    entityType,
    entityId,
    canonicalJson(payload),
    correlationId,
    prevHash,
    hash,
  );

  @override
  String toString() =>
      'AuditEvent(id: $id, seq: $seq, occurredAt: '
      '${occurredAt.toIso8601String()}, actorId: $actorId, '
      'actorName: $actorName, action: $action, entityType: $entityType, '
      'entityId: $entityId, payload: $payload, correlationId: '
      '$correlationId, prevHash: $prevHash, hash: $hash)';
}

const Object _sinCambio = Object();
