import 'dart:math' as math;

import 'model_json.dart';

/// Línea de una OT de Mister (PLAN §4 `OtItem`).
///
/// Modelo **inmutable**. Cantidades `int` en milésimas, **nunca `double`**.
///
/// [pendienteMilli] es **derivado**: `cantidadMilli - asignadaMilli` (nunca
/// negativo). Se ignora el campo `pendienteMilli` de entrada para no aceptar
/// valores incoherentes.
class OtItem {
  /// Crea una línea de OT.
  const OtItem({
    required this.sku,
    this.nombre = '',
    this.unidad = '',
    required this.cantidadMilli,
    this.asignadaMilli = 0,
    this.recibidaMilli = 0,
  });

  /// SKU del material.
  final String sku;

  /// Nombre descriptivo.
  final String nombre;

  /// Unidad de medida.
  final String unidad;

  /// Cantidad pedida en milésimas.
  final int cantidadMilli;

  /// Cantidad asignada por conciliación/reserva parcial en milésimas.
  final int asignadaMilli;

  /// Cantidad recibida por la brigada en milésimas.
  final int recibidaMilli;

  /// Cantidad pendiente de asignar: `max(0, cantidad - asignada)`.
  int get pendienteMilli => math.max(0, cantidadMilli - asignadaMilli);

  /// Cantidad pendiente de recibir: `max(0, cantidad - recibida)`.
  int get pendienteRecibirMilli => math.max(0, cantidadMilli - recibidaMilli);

  /// Construye una línea desde JSON.
  ///
  /// Acepta camelCase/snake_case. Cantidades negativas → `0`.
  factory OtItem.fromJson(Map<String, Object?> json) {
    return OtItem(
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
          'requestedMilli',
        ]),
      ),
      asignadaMilli: cantidadNoNegativa(
        primerValor(json, const [
          'asignadaMilli',
          'asignada_milli',
          'asignadoMilli',
          'assignedMilli',
        ]),
      ),
      recibidaMilli: cantidadNoNegativa(
        primerValor(json, const [
          'recibidaMilli',
          'recibida_milli',
          'recibidoMilli',
          'receivedMilli',
        ]),
      ),
    );
  }

  /// Serializa a JSON, incluyendo el `pendienteMilli` derivado.
  Map<String, Object?> toJson() => <String, Object?>{
    'sku': sku,
    'nombre': nombre,
    'unidad': unidad,
    'cantidadMilli': cantidadMilli,
    'asignadaMilli': asignadaMilli,
    'recibidaMilli': recibidaMilli,
    'pendienteMilli': pendienteMilli,
  };

  /// Copia con campos reemplazados.
  OtItem copyWith({
    String? sku,
    String? nombre,
    String? unidad,
    int? cantidadMilli,
    int? asignadaMilli,
    int? recibidaMilli,
  }) {
    return OtItem(
      sku: sku ?? this.sku,
      nombre: nombre ?? this.nombre,
      unidad: unidad ?? this.unidad,
      cantidadMilli: cantidadMilli ?? this.cantidadMilli,
      asignadaMilli: asignadaMilli ?? this.asignadaMilli,
      recibidaMilli: recibidaMilli ?? this.recibidaMilli,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is OtItem &&
        other.sku == sku &&
        other.nombre == nombre &&
        other.unidad == unidad &&
        other.cantidadMilli == cantidadMilli &&
        other.asignadaMilli == asignadaMilli &&
        other.recibidaMilli == recibidaMilli;
  }

  @override
  int get hashCode => Object.hash(
    sku,
    nombre,
    unidad,
    cantidadMilli,
    asignadaMilli,
    recibidaMilli,
  );

  @override
  String toString() =>
      'OtItem(sku: $sku, nombre: $nombre, unidad: $unidad, '
      'cantidadMilli: $cantidadMilli, asignadaMilli: $asignadaMilli, '
      'recibidaMilli: $recibidaMilli, pendienteMilli: $pendienteMilli)';
}
