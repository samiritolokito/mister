// ignore_for_file: prefer_initializing_formals
import 'dart:math' as math;

import 'model_json.dart';

/// Línea de una recepción notificada por la brigada.
///
/// Cantidades `int` en milésimas, **nunca `double`**. [pendienteMilli] es
/// derivado: `max(0, cantidad - recibido)`.
class RecepcionItem {
  /// Crea una línea de recepción.
  const RecepcionItem({
    required this.sku,
    this.nombre = '',
    this.unidad = '',
    required this.cantidadMilli,
    this.recibidoMilli = 0,
    this.notas = '',
  });

  /// SKU del material.
  final String sku;

  /// Nombre descriptivo.
  final String nombre;

  /// Unidad de medida.
  final String unidad;

  /// Cantidad solicitada/asignada en milésimas.
  final int cantidadMilli;

  /// Cantidad efectivamente recibida en milésimas.
  final int recibidoMilli;

  /// Notas libres.
  final String notas;

  /// Cantidad pendiente de recibir: `max(0, cantidad - recibido)`.
  int get pendienteMilli => math.max(0, cantidadMilli - recibidoMilli);

  /// `true` si la línea se recibió completa.
  bool get completa => pendienteMilli == 0;

  /// Construye una línea desde JSON (`mister.recepcion` v1).
  ///
  /// Acepta camelCase/snake_case. Cantidades negativas → `0`.
  factory RecepcionItem.fromJson(Map<String, Object?> json) {
    return RecepcionItem(
      sku: texto(primerValor(json, const ['sku'])),
      nombre: texto(primerValor(json, const ['nombre', 'name'])),
      unidad: texto(
        primerValor(json, const ['unidad', 'unit', 'unitCode', 'unit_code']),
      ),
      cantidadMilli: cantidadNoNegativa(
        primerValor(json, const [
          'cantidadMilli',
          'cantidad_milli',
          'solicitadoMilli',
        ]),
      ),
      recibidoMilli: cantidadNoNegativa(
        primerValor(json, const ['recibidoMilli', 'recibido_milli']),
      ),
      notas: texto(primerValor(json, const ['notas', 'notes'])),
    );
  }

  /// Serializa a JSON, incluyendo el `pendienteMilli` derivado.
  Map<String, Object?> toJson() => <String, Object?>{
    'sku': sku,
    'nombre': nombre,
    'unidad': unidad,
    'cantidadMilli': cantidadMilli,
    'recibidoMilli': recibidoMilli,
    'pendienteMilli': pendienteMilli,
    'notas': notas,
  };

  /// Copia con campos reemplazados.
  RecepcionItem copyWith({
    String? sku,
    String? nombre,
    String? unidad,
    int? cantidadMilli,
    int? recibidoMilli,
    String? notas,
  }) {
    return RecepcionItem(
      sku: sku ?? this.sku,
      nombre: nombre ?? this.nombre,
      unidad: unidad ?? this.unidad,
      cantidadMilli: cantidadMilli ?? this.cantidadMilli,
      recibidoMilli: recibidoMilli ?? this.recibidoMilli,
      notas: notas ?? this.notas,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is RecepcionItem &&
        other.sku == sku &&
        other.nombre == nombre &&
        other.unidad == unidad &&
        other.cantidadMilli == cantidadMilli &&
        other.recibidoMilli == recibidoMilli &&
        other.notas == notas;
  }

  @override
  int get hashCode =>
      Object.hash(sku, nombre, unidad, cantidadMilli, recibidoMilli, notas);

  @override
  String toString() =>
      'RecepcionItem(sku: $sku, nombre: $nombre, unidad: $unidad, '
      'cantidadMilli: $cantidadMilli, recibidoMilli: $recibidoMilli, '
      'pendienteMilli: $pendienteMilli, notas: $notas)';
}

/// Recepción notificada por la brigada (PLAN §4 `Recepcion`).
///
/// Modelo **inmutable** y **append-only**: se registra un evento nuevo y nunca
/// se edita ni se borra (trigger `APPEND_ONLY` en BE.2). [hash] es el SHA-256
/// (hex de 64) calculado por BE.3; queda vacío hasta entonces.
class Recepcion {
  /// Crea una recepción.
  const Recepcion({
    required this.id,
    required this.ordenId,
    this.solicitudId,
    required this.brigadaId,
    this.recibidoPor = '',
    required DateTime recibidoEn,
    this.items = const <RecepcionItem>[],
    this.hash = '',
  }) : _recibidoEn = recibidoEn;

  /// Id de la recepción.
  final String id;

  /// Id de la OT.
  final String ordenId;

  /// Id de la solicitud asociada, o `null`.
  final String? solicitudId;

  /// Id de la brigada.
  final String brigadaId;

  /// Quién recibió.
  final String recibidoPor;

  final DateTime _recibidoEn;

  /// Fecha de recepción en UTC.
  DateTime get recibidoEn => _recibidoEn.toUtc();

  /// Líneas recibidas.
  final List<RecepcionItem> items;

  /// Hash SHA-256 (hex de 64); `''` antes de BE.3.
  final String hash;

  /// `true` si todas las líneas están completas (`pendienteMilli == 0`).
  bool get completa => items.every((item) => item.completa);

  /// Construye una recepción desde JSON (`mister.recepcion` v1).
  factory Recepcion.fromJson(Map<String, Object?> json) {
    return Recepcion(
      id: texto(primerValor(json, const ['id', 'recepcionId', 'recepcion_id'])),
      ordenId: texto(
        primerValor(json, const ['ordenId', 'orden_id', 'orderId']),
      ),
      solicitudId: textoOpcional(
        primerValor(json, const ['solicitudId', 'solicitud_id']),
      ),
      brigadaId: texto(
        primerValor(json, const ['brigadaId', 'brigada_id', 'brigadeId']),
      ),
      recibidoPor: texto(
        primerValor(json, const ['recibidoPor', 'recibido_por']),
      ),
      recibidoEn:
          fecha(
            primerValor(json, const [
              'recibidoEn',
              'recibido_en',
              'receivedAt',
            ]),
          ) ??
          epochUtc,
      items: listaDeMapas(primerValor(json, const ['items']))
          .map(RecepcionItem.fromJson)
          .toList(growable: false),
      hash: texto(primerValor(json, const ['hash'])),
    );
  }

  /// Serializa a JSON (claves del contrato `mister.recepcion` v1).
  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'ordenId': ordenId,
    'solicitudId': solicitudId,
    'brigadaId': brigadaId,
    'recibidoPor': recibidoPor,
    'recibidoEn': recibidoEn.toIso8601String(),
    'items': [for (final item in items) item.toJson()],
    'hash': hash,
  };

  /// Copia con campos reemplazados. [solicitudId] admite `null` explícito.
  Recepcion copyWith({
    String? id,
    String? ordenId,
    Object? solicitudId = _sinCambio,
    String? brigadaId,
    String? recibidoPor,
    DateTime? recibidoEn,
    List<RecepcionItem>? items,
    String? hash,
  }) {
    return Recepcion(
      id: id ?? this.id,
      ordenId: ordenId ?? this.ordenId,
      solicitudId: solicitudId == _sinCambio
          ? this.solicitudId
          : solicitudId as String?,
      brigadaId: brigadaId ?? this.brigadaId,
      recibidoPor: recibidoPor ?? this.recibidoPor,
      recibidoEn: recibidoEn ?? this.recibidoEn,
      items: items ?? this.items,
      hash: hash ?? this.hash,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! Recepcion) return false;
    if (other.id != id ||
        other.ordenId != ordenId ||
        other.solicitudId != solicitudId ||
        other.brigadaId != brigadaId ||
        other.recibidoPor != recibidoPor ||
        other.recibidoEn.microsecondsSinceEpoch !=
            recibidoEn.microsecondsSinceEpoch ||
        other.hash != hash ||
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
    ordenId,
    solicitudId,
    brigadaId,
    recibidoPor,
    recibidoEn.microsecondsSinceEpoch,
    Object.hashAll(items),
    hash,
  );

  @override
  String toString() =>
      'Recepcion(id: $id, ordenId: $ordenId, solicitudId: $solicitudId, '
      'brigadaId: $brigadaId, recibidoPor: $recibidoPor, recibidoEn: '
      '${recibidoEn.toIso8601String()}, items: $items, hash: $hash)';
}

const Object _sinCambio = Object();
