// ignore_for_file: prefer_initializing_formals
import 'model_json.dart';
import 'origen.dart';
import 'ot_item.dart';

/// Estados de una OT de Mister (PLAN §4.1).
///
/// Los valores de cable siguen el `CHECK` del esquema BE.2:
/// snake_case salvo [cerrada] (`CERRADA`) y [parcial] (`PARCIAL`).
enum EstadoOrden {
  /// Solicitud recibida desde la brigada.
  solicitudRecibida('solicitud_recibida'),

  /// Solicitud conciliada contra el inventario read-only.
  conciliada('conciliada'),

  /// OT creada (folio asignado).
  ordenCreada('orden_creada'),

  /// Asignación enviada a la brigada/Almacén.
  asignacionEnviada('asignacion_enviada'),

  /// Asignación recibida/confirmada.
  asignacionRecibida('asignacion_recibida'),

  /// Recepción registrada por la brigada.
  recibida('recibida'),

  /// OT cerrada; **inmutable** (corrección = nuevo evento).
  cerrada('CERRADA'),

  /// Cierre parcial explícito; queda resto pendiente.
  parcial('PARCIAL');

  const EstadoOrden(this.wire);

  /// Valor persistido/transportado.
  final String wire;

  /// `true` si el estado es terminal ([cerrada] o [parcial]).
  bool get esFinal =>
      this == EstadoOrden.cerrada || this == EstadoOrden.parcial;

  /// Parsea un estado tolerante a mayúsculas/acentos/separadores.
  ///
  /// Desconocido/ausente → [porDefecto] ([EstadoOrden.solicitudRecibida]).
  static EstadoOrden desde(
    Object? valor, {
    EstadoOrden porDefecto = EstadoOrden.solicitudRecibida,
  }) {
    switch (normalizar(valor)) {
      case 'solicitudrecibida':
        return EstadoOrden.solicitudRecibida;
      case 'conciliada':
        return EstadoOrden.conciliada;
      case 'ordencreada':
        return EstadoOrden.ordenCreada;
      case 'asignacionenviada':
        return EstadoOrden.asignacionEnviada;
      case 'asignacionrecibida':
        return EstadoOrden.asignacionRecibida;
      case 'recibida':
        return EstadoOrden.recibida;
      case 'cerrada':
        return EstadoOrden.cerrada;
      case 'parcial':
        return EstadoOrden.parcial;
      default:
        return porDefecto;
    }
  }
}

/// Orden de trabajo de Mister (PLAN §4 `OrdenTrabajo`).
///
/// Modelo **inmutable**. Puede originarse en Mister o en Almacén. Las
/// cantidades de [items] son `int` en milésimas. [hash] es el SHA-256 (hex de
/// 64) calculado por BE.3; queda vacío hasta entonces.
class OrdenTrabajo {
  /// Crea una OT.
  const OrdenTrabajo({
    required this.id,
    required this.folio,
    required this.brigadaId,
    this.solicitudId,
    this.descripcion = '',
    this.scheduledFor,
    this.estado = EstadoOrden.solicitudRecibida,
    this.items = const <OtItem>[],
    required DateTime creadaEn,
    this.hash = '',
    this.origen = OrigenRegistro.mister,
    this.almacenRef,
  }) : _creadaEn = creadaEn;

  /// Id interno de la OT.
  final String id;

  /// Folio legible (`OT-AAAA-NNNNNN`).
  final String folio;

  /// Brigada asociada.
  final String brigadaId;

  /// Solicitud de origen, o `null` si no aplica.
  final String? solicitudId;

  /// Descripción libre.
  final String descripcion;

  /// Fecha planificada (UTC), o `null`.
  final DateTime? scheduledFor;

  /// Estado §4.1.
  final EstadoOrden estado;

  /// Líneas de la OT.
  final List<OtItem> items;

  final DateTime _creadaEn;

  /// Fecha de creación en UTC.
  DateTime get creadaEn => _creadaEn.toUtc();

  /// Hash SHA-256 (hex de 64) de la OT; `''` antes de BE.3.
  final String hash;

  /// Origen del registro.
  final OrigenRegistro origen;

  /// Referencia de la OT en Almacén, o `null`.
  final String? almacenRef;

  /// `true` si la OT está cerrada (inmutable).
  bool get estaCerrada => estado == EstadoOrden.cerrada;

  /// Construye una OT desde JSON.
  ///
  /// Acepta camelCase/snake_case y alias español; los ítems ausentes o
  /// inválidos se descartan.
  factory OrdenTrabajo.fromJson(Map<String, Object?> json) {
    return OrdenTrabajo(
      id: texto(primerValor(json, const ['id', 'ordenId', 'orden_id'])),
      folio: texto(primerValor(json, const ['folio'])),
      brigadaId: texto(
        primerValor(json, const ['brigadaId', 'brigada_id', 'brigadeId']),
      ),
      solicitudId: textoOpcional(
        primerValor(json, const ['solicitudId', 'solicitud_id']),
      ),
      descripcion: texto(
        primerValor(json, const ['descripcion', 'description']),
      ),
      scheduledFor: fecha(
        primerValor(json, const [
          'scheduledFor',
          'scheduled_for',
          'planificadaEn',
        ]),
      ),
      estado: EstadoOrden.desde(primerValor(json, const ['estado', 'status'])),
      items: listaDeMapas(primerValor(json, const ['items']))
          .map(OtItem.fromJson)
          .toList(growable: false),
      creadaEn:
          fecha(
            primerValor(json, const ['creadaEn', 'creada_en', 'createdAt']),
          ) ??
          epochUtc,
      hash: texto(primerValor(json, const ['hash'])),
      origen: OrigenRegistro.desde(
        primerValor(json, const ['origen', 'origin']),
      ),
      almacenRef: textoOpcional(
        primerValor(json, const ['almacenRef', 'almacen_ref']),
      ),
    );
  }

  /// Serializa a JSON (claves del dominio §4).
  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'folio': folio,
    'brigadaId': brigadaId,
    'solicitudId': solicitudId,
    'descripcion': descripcion,
    'scheduledFor': scheduledFor?.toUtc().toIso8601String(),
    'estado': estado.wire,
    'items': [for (final item in items) item.toJson()],
    'creadaEn': creadaEn.toIso8601String(),
    'hash': hash,
    'origen': origen.wire,
    'almacenRef': almacenRef,
  };

  /// Copia con campos reemplazados.
  ///
  /// [solicitudId], [scheduledFor] y [almacenRef] admiten `null` explícito.
  OrdenTrabajo copyWith({
    String? id,
    String? folio,
    String? brigadaId,
    Object? solicitudId = _sinCambio,
    String? descripcion,
    Object? scheduledFor = _sinCambio,
    EstadoOrden? estado,
    List<OtItem>? items,
    DateTime? creadaEn,
    String? hash,
    OrigenRegistro? origen,
    Object? almacenRef = _sinCambio,
  }) {
    return OrdenTrabajo(
      id: id ?? this.id,
      folio: folio ?? this.folio,
      brigadaId: brigadaId ?? this.brigadaId,
      solicitudId: solicitudId == _sinCambio
          ? this.solicitudId
          : solicitudId as String?,
      descripcion: descripcion ?? this.descripcion,
      scheduledFor: scheduledFor == _sinCambio
          ? this.scheduledFor
          : scheduledFor as DateTime?,
      estado: estado ?? this.estado,
      items: items ?? this.items,
      creadaEn: creadaEn ?? this.creadaEn,
      hash: hash ?? this.hash,
      origen: origen ?? this.origen,
      almacenRef: almacenRef == _sinCambio
          ? this.almacenRef
          : almacenRef as String?,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! OrdenTrabajo) return false;
    if (other.id != id ||
        other.folio != folio ||
        other.brigadaId != brigadaId ||
        other.solicitudId != solicitudId ||
        other.descripcion != descripcion ||
        other.scheduledFor?.microsecondsSinceEpoch !=
            scheduledFor?.microsecondsSinceEpoch ||
        other.estado != estado ||
        other.creadaEn.microsecondsSinceEpoch !=
            creadaEn.microsecondsSinceEpoch ||
        other.hash != hash ||
        other.origen != origen ||
        other.almacenRef != almacenRef ||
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
    folio,
    brigadaId,
    solicitudId,
    descripcion,
    scheduledFor?.microsecondsSinceEpoch,
    estado,
    Object.hashAll(items),
    creadaEn.microsecondsSinceEpoch,
    hash,
    origen,
    almacenRef,
  );

  @override
  String toString() =>
      'OrdenTrabajo(id: $id, folio: $folio, brigadaId: $brigadaId, '
      'solicitudId: $solicitudId, descripcion: $descripcion, '
      'scheduledFor: $scheduledFor, estado: $estado, items: $items, '
      'creadaEn: ${creadaEn.toIso8601String()}, hash: $hash, '
      'origen: $origen, almacenRef: $almacenRef)';
}

const Object _sinCambio = Object();
