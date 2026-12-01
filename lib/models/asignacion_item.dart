import 'dart:math' as math;

import 'model_json.dart';

/// Línea de una asignación (PLAN §4 `Asignacion.items[]`).
///
/// Modelo **inmutable**. Cantidades `int` en milésimas, **nunca `double`**.
///
/// [pendienteMilli] es derivado (`cantidad - asignada`, nunca negativo). El
/// contrato real de `AsignacionEstado` sigue pendiente de confirmar (§5.2).
class AsignacionItem {
  /// Crea una línea asignada.
  const AsignacionItem({
    required this.sku,
    this.nombre = '',
    this.unidad = '',
    required this.cantidadMilli,
    this.asignadaMilli = 0,
  });

  /// SKU del material.
  final String sku;

  /// Nombre descriptivo.
  final String nombre;

  /// Unidad de medida.
  final String unidad;

  /// Cantidad pedida en milésimas.
  final int cantidadMilli;

  /// Cantidad asignada en milésimas.
  final int asignadaMilli;

  /// Cantidad pendiente de asignar: `max(0, cantidad - asignada)`.
  int get pendienteMilli => math.max(0, cantidadMilli - asignadaMilli);

  /// Construye una línea desde JSON (camelCase/snake_case).
  factory AsignacionItem.fromJson(Map<String, Object?> json) {
    final cantidad = cantidadNoNegativa(
      primerValor(json, const [
        'cantidadMilli',
        'cantidad_milli',
        'solicitadoMilli',
        'requestedMilli',
      ]),
    );
    final asignada = cantidadNoNegativa(
      primerValor(json, const [
        'asignadaMilli',
        'asignada_milli',
        'asignadoMilli',
        'assignedMilli',
      ]),
    );
    return AsignacionItem(
      sku: texto(primerValor(json, const ['sku'])),
      nombre: texto(primerValor(json, const ['nombre', 'name'])),
      unidad: texto(
        primerValor(json, const ['unidad', 'unit', 'unitCode', 'unit_code']),
      ),
      cantidadMilli: cantidad == 0 ? asignada : cantidad,
      asignadaMilli: asignada,
    );
  }

  /// Serializa a JSON, incluyendo el `pendienteMilli` derivado.
  Map<String, Object?> toJson() => <String, Object?>{
    'sku': sku,
    'nombre': nombre,
    'unidad': unidad,
    'cantidadMilli': cantidadMilli,
    'asignadaMilli': asignadaMilli,
    'pendienteMilli': pendienteMilli,
  };

  /// Copia con campos reemplazados.
  AsignacionItem copyWith({
    String? sku,
    String? nombre,
    String? unidad,
    int? cantidadMilli,
    int? asignadaMilli,
  }) {
    return AsignacionItem(
      sku: sku ?? this.sku,
      nombre: nombre ?? this.nombre,
      unidad: unidad ?? this.unidad,
      cantidadMilli: cantidadMilli ?? this.cantidadMilli,
      asignadaMilli: asignadaMilli ?? this.asignadaMilli,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AsignacionItem &&
        other.sku == sku &&
        other.nombre == nombre &&
        other.unidad == unidad &&
        other.cantidadMilli == cantidadMilli &&
        other.asignadaMilli == asignadaMilli;
  }

  @override
  int get hashCode =>
      Object.hash(sku, nombre, unidad, cantidadMilli, asignadaMilli);

  @override
  String toString() =>
      'AsignacionItem(sku: $sku, nombre: $nombre, unidad: $unidad, '
      'cantidadMilli: $cantidadMilli, asignadaMilli: $asignadaMilli, '
      'pendienteMilli: $pendienteMilli)';
}
