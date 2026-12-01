import 'model_json.dart';

/// Línea de una solicitud de materiales (PLAN §4 `SolicitudItem`).
///
/// Modelo **inmutable**. [cantidadMilli] es `int` en milésimas, **nunca
/// `double`**. Es la misma clase que consume `conciliar()` en
/// `lib/core/conciliacion.dart` (reexportada allí para no duplicarla).
class SolicitudItem {
  /// Crea una línea de solicitud.
  const SolicitudItem({
    required this.sku,
    this.nombre = '',
    this.unidad = '',
    required this.cantidadMilli,
    this.notas = '',
  });

  /// SKU del material.
  final String sku;

  /// Nombre descriptivo (informativo).
  final String nombre;

  /// Unidad de medida (p. ej. `SACO`).
  final String unidad;

  /// Cantidad pedida en milésimas (`int`, nunca `double`).
  final int cantidadMilli;

  /// Notas libres (informativo).
  final String notas;

  /// Construye una línea desde JSON.
  ///
  /// Acepta camelCase y snake_case: `sku`, `nombre`/`name`,
  /// `unidad`/`unit`/`unitCode`, `cantidadMilli`/`cantidad_milli` y
  /// `notas`/`notes`.
  factory SolicitudItem.fromJson(Map<String, Object?> json) {
    return SolicitudItem(
      sku: texto(primerValor(json, const ['sku'])),
      nombre: texto(primerValor(json, const ['nombre', 'name'])),
      unidad: texto(
        primerValor(json, const ['unidad', 'unit', 'unitCode', 'unit_code']),
      ),
      cantidadMilli: cantidadNoNegativa(
        primerValor(json, const [
          'cantidadMilli',
          'cantidad_milli',
          'quantityMilli',
          'cantidad',
        ]),
      ),
      notas: texto(primerValor(json, const ['notas', 'notes'])),
    );
  }

  /// Serializa a JSON (claves del contrato `mister.solicitud`).
  Map<String, Object?> toJson() => <String, Object?>{
    'sku': sku,
    'nombre': nombre,
    'unidad': unidad,
    'cantidadMilli': cantidadMilli,
    'notas': notas,
  };

  /// Copia con campos reemplazados.
  SolicitudItem copyWith({
    String? sku,
    String? nombre,
    String? unidad,
    int? cantidadMilli,
    String? notas,
  }) {
    return SolicitudItem(
      sku: sku ?? this.sku,
      nombre: nombre ?? this.nombre,
      unidad: unidad ?? this.unidad,
      cantidadMilli: cantidadMilli ?? this.cantidadMilli,
      notas: notas ?? this.notas,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SolicitudItem &&
        other.sku == sku &&
        other.nombre == nombre &&
        other.unidad == unidad &&
        other.cantidadMilli == cantidadMilli &&
        other.notas == notas;
  }

  @override
  int get hashCode => Object.hash(sku, nombre, unidad, cantidadMilli, notas);

  @override
  String toString() =>
      'SolicitudItem(sku: $sku, nombre: $nombre, unidad: $unidad, '
      'cantidadMilli: $cantidadMilli, notas: $notas)';
}
