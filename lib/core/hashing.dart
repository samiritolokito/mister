import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'canonical_json.dart';

/// Hash inicial de la cadena de auditoría (64 ceros).
const String genesisHash =
    '0000000000000000000000000000000000000000000000000000000000000000';

/// SHA-256 de [bytes] en hexadecimal minúsculas.
String sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();

/// SHA-256 de un texto UTF-8 en hexadecimal minúsculas.
String sha256Text(String text) => sha256Hex(utf8.encode(text));

/// SHA-256 del JSON canónico de [value].
String sha256Json(Object? value) => sha256Text(canonicalJson(value));

/// Hash de un evento de auditoría (fórmula de PLAN §4 / Almacén).
///
/// ```text
/// hash = SHA-256(
///   prevHash + "\n" + seq + "\n" + occurredAt + "\n" + actorId + "\n" +
///   action + "\n" + entityType + "\n" + entityId + "\n" + payloadJson
/// )
/// ```
///
/// [payloadJson] debe ser JSON canónico ([canonicalJson]).
String computeAuditHash({
  required String prevHash,
  required int seq,
  required String occurredAt,
  required String actorId,
  required String action,
  required String entityType,
  required String entityId,
  required String payloadJson,
}) {
  final material = <String>[
    prevHash,
    seq.toString(),
    occurredAt,
    actorId,
    action,
    entityType,
    entityId,
    payloadJson,
  ].join('\n');
  return sha256Text(material);
}

/// Hash de un documento (paquete, solicitud o recepción) a partir de su JSON.
String computeDocumentHash(Object? value) => sha256Json(value);

/// `true` si [value] es un SHA-256 hexadecimal en minúsculas (64 caracteres).
bool isSha256Hex(String value) => RegExp(r'^[a-f0-9]{64}$').hasMatch(value);
