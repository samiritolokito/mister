// ignore_for_file: prefer_initializing_formals
import 'model_json.dart';

/// Estado de un cierre (PLAN §4.1).
///
/// Ambos valores son **terminales** y se persisten en mayúsculas (mismos
/// valores que el `CHECK` de `cierre.estado` en el esquema BE.2).
enum EstadoCierre {
  /// Cierre completo.
  cerrada('CERRADA'),

  /// Cierre parcial explícito; queda resto pendiente.
  parcial('PARCIAL');

  const EstadoCierre(this.wire);

  /// Valor persistido/transportado.
  final String wire;

  /// Parsea un estado tolerante a mayúsculas/acentos.
  ///
  /// Desconocido/ausente → [porDefecto] ([EstadoCierre.cerrada]).
  static EstadoCierre desde(
    Object? valor, {
    EstadoCierre porDefecto = EstadoCierre.cerrada,
  }) {
    switch (normalizar(valor)) {
      case 'cerrada':
        return EstadoCierre.cerrada;
      case 'parcial':
        return EstadoCierre.parcial;
      default:
        return porDefecto;
    }
  }
}

/// Cierre de una OT (PLAN §4.1 `Cierre`).
///
/// Modelo **inmutable** y **append-only**: una corrección es un evento nuevo,
/// nunca una mutación (triggers `APPEND_ONLY` de BE.2). Una OT cerrada tampoco
/// se edita.
///
/// [resumen] es el mapa que se persiste como `resumen_json`; no debe mutarse
/// después de construir el objeto. Las cantidades son `int` en milésimas.
class Cierre {
  /// Crea un cierre.
  const Cierre({
    required this.id,
    required this.ordenId,
    required this.recepcionId,
    required this.brigadaId,
    this.estado = EstadoCierre.cerrada,
    required DateTime cerradaEn,
    this.cerradoPor = '',
    this.resumen = const <String, Object?>{},
    this.totalPendienteMilli = 0,
    this.hash = '',
  }) : _cerradaEn = cerradaEn;

  /// Id del cierre.
  final String id;

  /// OT cerrada.
  final String ordenId;

  /// Recepción que motivó el cierre.
  final String recepcionId;

  /// Brigada asociada.
  final String brigadaId;

  /// Estado del cierre.
  final EstadoCierre estado;

  final DateTime _cerradaEn;

  /// Fecha del cierre en UTC.
  DateTime get cerradaEn => _cerradaEn.toUtc();

  /// Quién cerró.
  final String cerradoPor;

  /// Resumen libre (se persiste como `resumen_json`).
  final Map<String, Object?> resumen;

  /// Total pendiente al cerrar, en milésimas (`>= 0`).
  final int totalPendienteMilli;

  /// Hash SHA-256 (hex de 64) del cierre; `''` antes de BE.3.
  final String hash;

  /// Construye un cierre desde JSON.
  factory Cierre.fromJson(Map<String, Object?> json) {
    return Cierre(
      id: texto(primerValor(json, const ['id', 'cierreId', 'cierre_id'])),
      ordenId: texto(
        primerValor(json, const ['ordenId', 'orden_id', 'orderId']),
      ),
      recepcionId: texto(
        primerValor(json, const ['recepcionId', 'recepcion_id']),
      ),
      brigadaId: texto(
        primerValor(json, const ['brigadaId', 'brigada_id', 'brigadeId']),
      ),
      estado: EstadoCierre.desde(primerValor(json, const ['estado', 'status'])),
      cerradaEn:
          fecha(
            primerValor(json, const ['cerradaEn', 'cerrada_en', 'closedAt']),
          ) ??
          epochUtc,
      cerradoPor: texto(primerValor(json, const ['cerradoPor', 'cerrado_por'])),
      resumen: mapa(primerValor(json, const ['resumen', 'resumenJson'])),
      totalPendienteMilli: cantidadNoNegativa(
        primerValor(json, const [
          'totalPendienteMilli',
          'total_pendiente_milli',
        ]),
      ),
      hash: texto(primerValor(json, const ['hash'])),
    );
  }

  /// Serializa a JSON (claves del dominio §4.1).
  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'ordenId': ordenId,
    'recepcionId': recepcionId,
    'brigadaId': brigadaId,
    'estado': estado.wire,
    'cerradaEn': cerradaEn.toIso8601String(),
    'cerradoPor': cerradoPor,
    'resumen': resumen,
    'totalPendienteMilli': totalPendienteMilli,
    'hash': hash,
  };

  /// Copia con campos reemplazados.
  Cierre copyWith({
    String? id,
    String? ordenId,
    String? recepcionId,
    String? brigadaId,
    EstadoCierre? estado,
    DateTime? cerradaEn,
    String? cerradoPor,
    Map<String, Object?>? resumen,
    int? totalPendienteMilli,
    String? hash,
  }) {
    return Cierre(
      id: id ?? this.id,
      ordenId: ordenId ?? this.ordenId,
      recepcionId: recepcionId ?? this.recepcionId,
      brigadaId: brigadaId ?? this.brigadaId,
      estado: estado ?? this.estado,
      cerradaEn: cerradaEn ?? this.cerradaEn,
      cerradoPor: cerradoPor ?? this.cerradoPor,
      resumen: resumen ?? this.resumen,
      totalPendienteMilli: totalPendienteMilli ?? this.totalPendienteMilli,
      hash: hash ?? this.hash,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Cierre &&
        other.id == id &&
        other.ordenId == ordenId &&
        other.recepcionId == recepcionId &&
        other.brigadaId == brigadaId &&
        other.estado == estado &&
        other.cerradaEn.microsecondsSinceEpoch ==
            cerradaEn.microsecondsSinceEpoch &&
        other.cerradoPor == cerradoPor &&
        _mismoMapa(other.resumen, resumen) &&
        other.totalPendienteMilli == totalPendienteMilli &&
        other.hash == hash;
  }

  @override
  int get hashCode => Object.hash(
    id,
    ordenId,
    recepcionId,
    brigadaId,
    estado,
    cerradaEn.microsecondsSinceEpoch,
    cerradoPor,
    Object.hashAllUnordered(
      resumen.entries.map((entrada) => Object.hash(entrada.key, entrada.value)),
    ),
    totalPendienteMilli,
    hash,
  );

  @override
  String toString() =>
      'Cierre(id: $id, ordenId: $ordenId, recepcionId: $recepcionId, '
      'brigadaId: $brigadaId, estado: $estado, cerradaEn: '
      '${cerradaEn.toIso8601String()}, cerradoPor: $cerradoPor, '
      'resumen: $resumen, totalPendienteMilli: $totalPendienteMilli, '
      'hash: $hash)';
}

/// Igualdad superficial de mapas JSON (claves y valores por `==`).
bool _mismoMapa(Map<String, Object?> a, Map<String, Object?> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (final entrada in a.entries) {
    if (!b.containsKey(entrada.key) || b[entrada.key] != entrada.value) {
      return false;
    }
  }
  return true;
}
