// ignore_for_file: prefer_initializing_formals
import 'model_json.dart';
import 'solicitud_item.dart';

/// Origen de una solicitud de materiales.
enum OrigenSolicitud {
  /// Importada desde archivo (`.mibrigada`/JSON).
  archivo,

  /// Leída desde un código QR.
  qr,

  /// Capturada manualmente.
  manual,

  /// Recibida por API.
  api;

  /// Valor persistido/transportado.
  String get wire => name;

  /// Parsea un origen tolerante a mayúsculas/acentos/separadores.
  ///
  /// Desconocido/ausente → [porDefecto] ([OrigenSolicitud.manual]).
  static OrigenSolicitud desde(
    Object? valor, {
    OrigenSolicitud porDefecto = OrigenSolicitud.manual,
  }) {
    switch (normalizar(valor)) {
      case 'archivo':
        return OrigenSolicitud.archivo;
      case 'qr':
        return OrigenSolicitud.qr;
      case 'manual':
        return OrigenSolicitud.manual;
      case 'api':
        return OrigenSolicitud.api;
      default:
        return porDefecto;
    }
  }
}

/// Solicitud de materiales (PLAN §4 `SolicitudMaterial`).
///
/// Modelo **inmutable**. `items` son [SolicitudItem] con cantidades `int` en
/// milésimas. [estado] es texto libre: el plan §4 no fija sus valores (el
/// esquema BE.2 tampoco impone `CHECK`).
class SolicitudMaterial {
  /// Crea una solicitud.
  const SolicitudMaterial({
    required this.id,
    required this.brigadaId,
    this.origen = OrigenSolicitud.manual,
    this.estado = '',
    this.items = const <SolicitudItem>[],
    required DateTime creadaEn,
    this.hash = '',
    this.archivoOrigen,
    this.notas = '',
  }) : _creadaEn = creadaEn;

  /// Id de la solicitud.
  final String id;

  /// Id de la brigada que solicita.
  final String brigadaId;

  /// Cómo llegó la solicitud.
  final OrigenSolicitud origen;

  /// Estado de la solicitud (texto libre; §4 no define el enum).
  final String estado;

  /// Líneas solicitadas.
  final List<SolicitudItem> items;

  final DateTime _creadaEn;

  /// Fecha de creación en UTC.
  DateTime get creadaEn => _creadaEn.toUtc();

  /// Hash SHA-256 (hex de 64) calculado por BE.3; `''` antes de calcularlo.
  final String hash;

  /// Archivo de origen (si [origen] es [OrigenSolicitud.archivo]).
  final String? archivoOrigen;

  /// Notas libres del contrato `mister.solicitud`.
  final String notas;

  /// Construye una solicitud desde JSON.
  ///
  /// Acepta camelCase/snake_case y alias español; los ítems ausentes o
  /// inválidos se descartan.
  factory SolicitudMaterial.fromJson(Map<String, Object?> json) {
    return SolicitudMaterial(
      id: texto(primerValor(json, const ['id', 'solicitudId', 'solicitud_id'])),
      brigadaId: texto(
        primerValor(json, const ['brigadaId', 'brigada_id', 'brigadeId']),
      ),
      origen: OrigenSolicitud.desde(
        primerValor(json, const ['origen', 'origin']),
      ),
      estado: texto(primerValor(json, const ['estado', 'status'])),
      items: listaDeMapas(primerValor(json, const ['items']))
          .map(SolicitudItem.fromJson)
          .toList(growable: false),
      creadaEn:
          fecha(
            primerValor(json, const [
              'creadaEn',
              'creada_en',
              'generadoEn',
              'generado_en',
              'createdAt',
            ]),
          ) ??
          epochUtc,
      hash: texto(primerValor(json, const ['hash'])),
      archivoOrigen: textoOpcional(
        primerValor(json, const ['archivoOrigen', 'archivo_origen']),
      ),
      notas: texto(primerValor(json, const ['notas', 'notes'])),
    );
  }

  /// Serializa a JSON (claves del contrato `mister.solicitud` v1).
  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'brigadaId': brigadaId,
    'origen': origen.wire,
    'estado': estado,
    'items': [for (final item in items) item.toJson()],
    'creadaEn': creadaEn.toIso8601String(),
    'hash': hash,
    'archivoOrigen': archivoOrigen,
    'notas': notas,
  };

  /// Copia con campos reemplazados. [archivoOrigen] admite `null` explícito.
  SolicitudMaterial copyWith({
    String? id,
    String? brigadaId,
    OrigenSolicitud? origen,
    String? estado,
    List<SolicitudItem>? items,
    DateTime? creadaEn,
    String? hash,
    Object? archivoOrigen = _sinCambio,
    String? notas,
  }) {
    return SolicitudMaterial(
      id: id ?? this.id,
      brigadaId: brigadaId ?? this.brigadaId,
      origen: origen ?? this.origen,
      estado: estado ?? this.estado,
      items: items ?? this.items,
      creadaEn: creadaEn ?? this.creadaEn,
      hash: hash ?? this.hash,
      archivoOrigen: archivoOrigen == _sinCambio
          ? this.archivoOrigen
          : archivoOrigen as String?,
      notas: notas ?? this.notas,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! SolicitudMaterial) return false;
    if (other.id != id ||
        other.brigadaId != brigadaId ||
        other.origen != origen ||
        other.estado != estado ||
        other.creadaEn.microsecondsSinceEpoch !=
            creadaEn.microsecondsSinceEpoch ||
        other.hash != hash ||
        other.archivoOrigen != archivoOrigen ||
        other.notas != notas ||
        other.items.length != items.length) {
      return false;
    }
    for (var i = 0; i < items.length; i++) {
      if (other.items[i] != items[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    id,
    brigadaId,
    origen,
    estado,
    Object.hashAll(items),
    creadaEn.microsecondsSinceEpoch,
    hash,
    archivoOrigen,
    notas,
  );

  @override
  String toString() =>
      'SolicitudMaterial(id: $id, brigadaId: $brigadaId, origen: $origen, '
      'estado: $estado, items: $items, creadaEn: '
      '${creadaEn.toIso8601String()}, hash: $hash, '
      'archivoOrigen: $archivoOrigen, notas: $notas)';
}

const Object _sinCambio = Object();
