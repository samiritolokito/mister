// ignore_for_file: prefer_initializing_formals
import 'model_json.dart';
import 'asignacion_item.dart';
import 'origen.dart';

/// Estados de una asignación (PLAN §3.3/§5.2).
///
/// Valores de cable en snake_case, alineados con el `CHECK` del esquema BE.2.
enum EstadoAsignacion {
  /// Pendiente de reserva.
  pendiente,

  /// Reservada.
  reservada,

  /// En preparación.
  enPreparacion('en_preparacion'),

  /// Asignada.
  asignada,

  /// Enviada a la brigada.
  enviada,

  /// Sin stock disponible.
  noDisponible('no_disponible');

  const EstadoAsignacion([String? wire]) : _wire = wire;

  final String? _wire;

  /// Valor persistido/transportado.
  String get wire => _wire ?? name;

  /// `true` si la asignación ya fue enviada.
  bool get fueEnviada => this == EstadoAsignacion.enviada;

  /// Parsea un estado tolerante a mayúsculas/acentos/separadores.
  ///
  /// Desconocido/ausente → [porDefecto] ([EstadoAsignacion.pendiente]).
  static EstadoAsignacion desde(
    Object? valor, {
    EstadoAsignacion porDefecto = EstadoAsignacion.pendiente,
  }) {
    switch (normalizar(valor)) {
      case 'pendiente':
        return EstadoAsignacion.pendiente;
      case 'reservada':
        return EstadoAsignacion.reservada;
      case 'enpreparacion':
        return EstadoAsignacion.enPreparacion;
      case 'asignada':
        return EstadoAsignacion.asignada;
      case 'enviada':
        return EstadoAsignacion.enviada;
      case 'nodisponible':
        return EstadoAsignacion.noDisponible;
      default:
        return porDefecto;
    }
  }
}

/// Mensaje de estado de asignación intercambiado con Almacén (PLAN §3.3).
///
/// Modelo **inmutable**. Puede originarse en Mister o en Almacén. **El contrato
/// real sigue pendiente de confirmación (§5.2)**: [ordenOrigen] y [origen]
/// existen en §3.3, pero el plan aún no fija canal ni transporte.
class AsignacionEstado {
  /// Crea un estado de asignación.
  const AsignacionEstado({
    required this.asignacionId,
    this.ordenId,
    this.ordenOrigen,
    this.estado = EstadoAsignacion.pendiente,
    this.items = const <AsignacionItem>[],
    required DateTime actualizadoEn,
    this.origen = OrigenRegistro.mister,
  }) : _actualizadoEn = actualizadoEn;

  /// Id de la asignación.
  final String asignacionId;

  /// Id de la OT asociada, o `null`.
  final String? ordenId;

  /// Origen de la OT referenciada, o `null` si no aplica.
  final OrigenRegistro? ordenOrigen;

  /// Estado de la asignación.
  final EstadoAsignacion estado;

  /// Líneas asignadas.
  final List<AsignacionItem> items;

  final DateTime _actualizadoEn;

  /// Fecha de actualización en UTC.
  DateTime get actualizadoEn => _actualizadoEn.toUtc();

  /// Quién emitió el estado.
  final OrigenRegistro origen;

  /// Construye un estado desde JSON (`AsignacionEstado` §3.3).
  factory AsignacionEstado.fromJson(Map<String, Object?> json) {
    final ordenOrigen = textoOpcional(
      primerValor(json, const ['ordenOrigen', 'orden_origen']),
    );
    return AsignacionEstado(
      asignacionId: texto(
        primerValor(json, const ['asignacionId', 'asignacion_id']),
      ),
      ordenId: textoOpcional(primerValor(json, const ['ordenId', 'orden_id'])),
      ordenOrigen: ordenOrigen == null
          ? null
          : OrigenRegistro.desde(ordenOrigen),
      estado: EstadoAsignacion.desde(
        primerValor(json, const ['estado', 'status']),
      ),
      items: listaDeMapas(primerValor(json, const ['items']))
          .map(AsignacionItem.fromJson)
          .toList(growable: false),
      actualizadoEn:
          fecha(
            primerValor(json, const [
              'actualizadoEn',
              'actualizado_en',
              'updatedAt',
            ]),
          ) ??
          epochUtc,
      origen: OrigenRegistro.desde(
        primerValor(json, const ['origen', 'origin']),
      ),
    );
  }

  /// Serializa a JSON (claves del contrato `AsignacionEstado` §3.3).
  Map<String, Object?> toJson() => <String, Object?>{
    'origen': origen.wire,
    'ordenId': ordenId,
    'ordenOrigen': ordenOrigen?.wire,
    'asignacionId': asignacionId,
    'estado': estado.wire,
    'items': [for (final item in items) item.toJson()],
    'actualizadoEn': actualizadoEn.toIso8601String(),
  };

  /// Copia con campos reemplazados.
  ///
  /// [ordenId] y [ordenOrigen] admiten `null` explícito.
  AsignacionEstado copyWith({
    String? asignacionId,
    Object? ordenId = _sinCambio,
    Object? ordenOrigen = _sinCambio,
    EstadoAsignacion? estado,
    List<AsignacionItem>? items,
    DateTime? actualizadoEn,
    OrigenRegistro? origen,
  }) {
    return AsignacionEstado(
      asignacionId: asignacionId ?? this.asignacionId,
      ordenId: ordenId == _sinCambio ? this.ordenId : ordenId as String?,
      ordenOrigen: ordenOrigen == _sinCambio
          ? this.ordenOrigen
          : ordenOrigen as OrigenRegistro?,
      estado: estado ?? this.estado,
      items: items ?? this.items,
      actualizadoEn: actualizadoEn ?? this.actualizadoEn,
      origen: origen ?? this.origen,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! AsignacionEstado) return false;
    if (other.asignacionId != asignacionId ||
        other.ordenId != ordenId ||
        other.ordenOrigen != ordenOrigen ||
        other.estado != estado ||
        other.actualizadoEn.microsecondsSinceEpoch !=
            actualizadoEn.microsecondsSinceEpoch ||
        other.origen != origen ||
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
    asignacionId,
    ordenId,
    ordenOrigen,
    estado,
    Object.hashAll(items),
    actualizadoEn.microsecondsSinceEpoch,
    origen,
  );

  @override
  String toString() =>
      'AsignacionEstado(asignacionId: $asignacionId, ordenId: $ordenId, '
      'ordenOrigen: $ordenOrigen, estado: $estado, items: $items, '
      'actualizadoEn: ${actualizadoEn.toIso8601String()}, origen: $origen)';
}

const Object _sinCambio = Object();
