// ignore_for_file: prefer_initializing_formals
import 'asignacion_estado.dart';
import 'asignacion_item.dart';
import 'model_json.dart';
import 'origen.dart';

/// Asignación de materiales a una brigada (PLAN §4 `Asignacion`).
///
/// Modelo **inmutable**. Puede originarse en Mister o en Almacén. Las
/// cantidades de [items] son `int` en milésimas. El estado usa
/// [EstadoAsignacion] (mismos valores que `AsignacionEstado`).
class Asignacion {
  /// Crea una asignación.
  const Asignacion({
    required this.id,
    required this.ordenId,
    required this.brigadaId,
    this.estado = EstadoAsignacion.pendiente,
    this.items = const <AsignacionItem>[],
    this.almacenRef,
    required DateTime actualizadaEn,
    this.origen = OrigenRegistro.mister,
  }) : _actualizadaEn = actualizadaEn;

  /// Id de la asignación.
  final String id;

  /// Id de la OT asociada.
  final String ordenId;

  /// Brigada destinataria.
  final String brigadaId;

  /// Estado de la asignación.
  final EstadoAsignacion estado;

  /// Líneas asignadas.
  final List<AsignacionItem> items;

  /// Referencia en Almacén, o `null`.
  final String? almacenRef;

  final DateTime _actualizadaEn;

  /// Fecha de actualización en UTC.
  DateTime get actualizadaEn => _actualizadaEn.toUtc();

  /// Origen del registro.
  final OrigenRegistro origen;

  /// Construye una asignación desde JSON.
  factory Asignacion.fromJson(Map<String, Object?> json) {
    return Asignacion(
      id: texto(
        primerValor(json, const ['id', 'asignacionId', 'asignacion_id']),
      ),
      ordenId: texto(
        primerValor(json, const ['ordenId', 'orden_id', 'orderId']),
      ),
      brigadaId: texto(
        primerValor(json, const ['brigadaId', 'brigada_id', 'brigadeId']),
      ),
      estado: EstadoAsignacion.desde(
        primerValor(json, const ['estado', 'status']),
      ),
      items: listaDeMapas(primerValor(json, const ['items']))
          .map(AsignacionItem.fromJson)
          .toList(growable: false),
      almacenRef: textoOpcional(
        primerValor(json, const ['almacenRef', 'almacen_ref']),
      ),
      actualizadaEn:
          fecha(
            primerValor(json, const [
              'actualizadaEn',
              'actualizada_en',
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

  /// Serializa a JSON (claves del dominio §4).
  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'ordenId': ordenId,
    'brigadaId': brigadaId,
    'estado': estado.wire,
    'items': [for (final item in items) item.toJson()],
    'almacenRef': almacenRef,
    'actualizadaEn': actualizadaEn.toIso8601String(),
    'origen': origen.wire,
  };

  /// Copia con campos reemplazados. [almacenRef] admite `null` explícito.
  Asignacion copyWith({
    String? id,
    String? ordenId,
    String? brigadaId,
    EstadoAsignacion? estado,
    List<AsignacionItem>? items,
    Object? almacenRef = _sinCambio,
    DateTime? actualizadaEn,
    OrigenRegistro? origen,
  }) {
    return Asignacion(
      id: id ?? this.id,
      ordenId: ordenId ?? this.ordenId,
      brigadaId: brigadaId ?? this.brigadaId,
      estado: estado ?? this.estado,
      items: items ?? this.items,
      almacenRef: almacenRef == _sinCambio
          ? this.almacenRef
          : almacenRef as String?,
      actualizadaEn: actualizadaEn ?? this.actualizadaEn,
      origen: origen ?? this.origen,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! Asignacion) return false;
    if (other.id != id ||
        other.ordenId != ordenId ||
        other.brigadaId != brigadaId ||
        other.estado != estado ||
        other.almacenRef != almacenRef ||
        other.actualizadaEn.microsecondsSinceEpoch !=
            actualizadaEn.microsecondsSinceEpoch ||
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
    id,
    ordenId,
    brigadaId,
    estado,
    Object.hashAll(items),
    almacenRef,
    actualizadaEn.microsecondsSinceEpoch,
    origen,
  );

  @override
  String toString() =>
      'Asignacion(id: $id, ordenId: $ordenId, brigadaId: $brigadaId, '
      'estado: $estado, items: $items, almacenRef: $almacenRef, '
      'actualizadaEn: ${actualizadaEn.toIso8601String()}, origen: $origen)';
}

const Object _sinCambio = Object();
