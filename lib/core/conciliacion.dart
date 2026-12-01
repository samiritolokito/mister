/// Conciliación **pura** de solicitud vs inventario (Mister).
///
/// Regla propia de Mister: **RESERVA PARCIAL PROPIA**, contra **DISPONIBLE**
/// (`availableMilli`), con inventario **read-only**. No se escribe inventario,
/// no se reserva en Almacén, no se toca red. Cantidades `int` milésimas,
/// **nunca `double`**. Sin Flutter.
library;

import '../models/inventario_item.dart';

/// Item de una solicitud. [cantidadMilli] en milésimas `int`, nunca `double`.
class SolicitudItem {
  /// Crea un item de solicitud.
  const SolicitudItem({
    required this.sku,
    this.nombre = '',
    this.unidad = '',
    required this.cantidadMilli,
    this.notas = '',
  });

  /// SKU a conciliar (match case-insensitive con `trim`).
  final String sku;

  /// Nombre (informativo).
  final String nombre;

  /// Unidad (informativo).
  final String unidad;

  /// Cantidad pedida en milésimas (`int`, nunca `double`). `<=0` → completo sin asignación.
  final int cantidadMilli;

  /// Notas libres (informativo).
  final String notas;

  @override
  String toString() =>
      'SolicitudItem(sku: $sku, nombre: $nombre, unidad: $unidad, '
      'cantidadMilli: $cantidadMilli, notas: $notas)';
}

/// Resultado de conciliar una línea de solicitud. Cantidades `int` milésimas.
class ConciliacionResultado {
  /// Crea un resultado de conciliación.
  const ConciliacionResultado({
    this.ordenId,
    required this.itemSku,
    required this.solicitadoMilli,
    required this.disponibleMilli,
    required this.asignadoMilli,
    required this.pendienteMilli,
    required this.resultado,
  });

  /// Orden asociada (opcional), propagada desde [conciliar].
  final String? ordenId;

  /// SKU del item solicitado (tal como viene en la solicitud).
  final String itemSku;

  /// Cantidad solicitada en milésimas.
  final int solicitadoMilli;

  /// Disponible total en milésimas (suma `disponibleMilli`/`availableMilli`
  /// de productos activos con mismo SKU; match case-insensitive con `trim`).
  final int disponibleMilli;

  /// Asignado en milésimas: `min(solicitadoMilli, disponibleMilli)`.
  final int asignadoMilli;

  /// Pendiente en milésimas: `solicitadoMilli - asignadoMilli`. No se pierde.
  final int pendienteMilli;

  /// Ver [ResultadoConciliacion].
  final ResultadoConciliacion resultado;

  @override
  String toString() =>
      'ConciliacionResultado(ordenId: $ordenId, itemSku: $itemSku, '
      'solicitadoMilli: $solicitadoMilli, disponibleMilli: $disponibleMilli, '
      'asignadoMilli: $asignadoMilli, pendienteMilli: $pendienteMilli, '
      'resultado: $resultado)';
}

/// Resultado de conciliar una línea.
enum ResultadoConciliacion {
  /// `pendienteMilli == 0` (o `solicitadoMilli <= 0`).
  completo,

  /// `0 < asignadoMilli < solicitadoMilli`.
  parcial,

  /// `asignadoMilli == 0`.
  sinStock,
}

/// Concilia [solicitud] contra [inventario] (read-only, contra DISPONIBLE).
///
/// Regla propia de Mister — **RESERVA PARCIAL PROPIA**:
/// - match por `sku` case-insensitive con `trim`;
/// - se suman `disponibleMilli` (`availableMilli`) de productos **activos**
///   (`isActive`) con mismo SKU;
/// - `asignadoMilli = min(solicitadoMilli, disponibleMilliTotal)`;
/// - `pendienteMilli = solicitadoMilli - asignadoMilli` (el resto no se pierde);
/// - `resultado`: `completo` si `pendiente==0`; `parcial` si
///   `0 < asignado < solicitado`; `sinStock` si `asignado==0`;
/// - `solicitadoMilli <= 0` → `asignado=0`, `pendiente=0`, `completo`.
///
/// Cada línea se evalúa de forma independiente contra el disponible total;
/// no se muta [inventario], no se reserva nada, no se escribe, no hay red.
/// Cantidades `int` milésimas, nunca `double`. [ordenId] se propaga a cada
/// [ConciliacionResultado].
List<ConciliacionResultado> conciliar(
  List<SolicitudItem> solicitud,
  List<InventarioItem> inventario, {
  String? ordenId,
}) {
  // Disponible total por SKU normalizado; solo productos activos.
  final disponiblePorSku = <String, int>{};
  for (final item in inventario) {
    if (!item.isActive) continue; // productos inactivos ignorados
    final clave = _normalizarSku(item.sku);
    disponiblePorSku[clave] =
        (disponiblePorSku[clave] ?? 0) + item.disponibleMilli; // availableMilli
  }

  final resultados = <ConciliacionResultado>[];
  for (final linea in solicitud) {
    final clave = _normalizarSku(linea.sku);
    final disponibleTotal = disponiblePorSku[clave] ?? 0;

    final solicitado = linea.cantidadMilli; // int, nunca double
    final int asignado;
    final int pendiente;
    final ResultadoConciliacion resultado;

    if (solicitado <= 0) {
      // solicitado<=0 → asignado=0 pendiente=0 completo
      asignado = 0;
      pendiente = 0;
      resultado = ResultadoConciliacion.completo;
    } else {
      asignado = solicitado < disponibleTotal ? solicitado : disponibleTotal;
      pendiente = solicitado - asignado; // el resto pendiente no se pierde
      if (pendiente == 0) {
        resultado = ResultadoConciliacion.completo;
      } else if (asignado > 0 && asignado < solicitado) {
        resultado = ResultadoConciliacion.parcial;
      } else {
        // asignado == 0 → sinStock
        resultado = ResultadoConciliacion.sinStock;
      }
    }

    resultados.add(
      ConciliacionResultado(
        ordenId: ordenId,
        itemSku: linea.sku,
        solicitadoMilli: solicitado,
        disponibleMilli: disponibleTotal,
        asignadoMilli: asignado,
        pendienteMilli: pendiente,
        resultado: resultado,
      ),
    );
  }
  return resultados;
}

/// Resumen agregado de una lista de [ConciliacionResultado]. `int` milésimas.
class ConciliacionResumen {
  /// Crea un resumen.
  const ConciliacionResumen({
    required this.total,
    required this.totalSolicitadoMilli,
    required this.totalAsignadoMilli,
    required this.totalPendienteMilli,
    required this.completos,
    required this.parciales,
    required this.sinStock,
  });

  /// Número de líneas conciliadas.
  final int total;

  /// Suma de `solicitadoMilli`.
  final int totalSolicitadoMilli;

  /// Suma de `asignadoMilli`.
  final int totalAsignadoMilli;

  /// Suma de `pendienteMilli`. El resto pendiente no se pierde.
  final int totalPendienteMilli;

  /// Líneas [ResultadoConciliacion.completo].
  final int completos;

  /// Líneas [ResultadoConciliacion.parcial].
  final int parciales;

  /// Líneas [ResultadoConciliacion.sinStock].
  final int sinStock;

  /// `true` si no queda nada pendiente (`totalPendienteMilli == 0`).
  bool get todoCompleto => totalPendienteMilli == 0;

  @override
  String toString() =>
      'ConciliacionResumen(total: $total, '
      'totalSolicitadoMilli: $totalSolicitadoMilli, '
      'totalAsignadoMilli: $totalAsignadoMilli, '
      'totalPendienteMilli: $totalPendienteMilli, '
      'completos: $completos, parciales: $parciales, sinStock: $sinStock)';
}

/// Helper: resume una lista de [ConciliacionResultado] (o `[]` si vacía).
///
/// `totalPendienteMilli == totalSolicitadoMilli - totalAsignadoMilli`; los
/// pendientes no se pierden. No muta la entrada. `int` milésimas, sin red.
ConciliacionResumen resumenConciliacion(
  List<ConciliacionResultado> resultados,
) {
  var totalSolicitado = 0;
  var totalAsignado = 0;
  var totalPendiente = 0;
  var completos = 0;
  var parciales = 0;
  var sinStock = 0;

  for (final r in resultados) {
    totalSolicitado += r.solicitadoMilli;
    totalAsignado += r.asignadoMilli;
    totalPendiente += r.pendienteMilli;
    switch (r.resultado) {
      case ResultadoConciliacion.completo:
        completos++;
      case ResultadoConciliacion.parcial:
        parciales++;
      case ResultadoConciliacion.sinStock:
        sinStock++;
    }
  }

  return ConciliacionResumen(
    total: resultados.length,
    totalSolicitadoMilli: totalSolicitado,
    totalAsignadoMilli: totalAsignado,
    totalPendienteMilli: totalPendiente,
    completos: completos,
    parciales: parciales,
    sinStock: sinStock,
  );
}

/// Normaliza SKU para match: `trim` + minúsculas (case-insensitive).
String _normalizarSku(String sku) => sku.trim().toLowerCase();
