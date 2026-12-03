/// Servicio de órdenes de trabajo de Mister (OT.1/OT.1b/OT.2/OT.3).
///
/// Reglas:
/// - La OT nace en **Mister** desde una solicitud conciliada (INV.4) o se
///   **ingiere** desde Almacén (`origen = almacen`, `almacenRef`).
/// - Mister **no crea OT en Almacén** ni escribe su inventario: la conciliación
///   usa una lista [InventarioItem] read-only.
/// - La reserva es **parcial propia**: el resto queda en `pendienteMilli` y no
///   se pierde.
/// - Todo es inmutable: se devuelven copias; una OT `CERRADA` no se modifica.
/// - Cantidades `int` en milésimas, nunca `double`.
library;

import 'package:uuid/uuid.dart';

import '../models/asignacion.dart';
import '../models/asignacion_estado.dart';
import '../models/asignacion_item.dart';
import '../models/cierre.dart';
import '../models/inventario_item.dart';
import '../models/model_json.dart';
import '../models/orden_trabajo.dart';
import '../models/origen.dart';
import '../models/ot_item.dart';
import '../models/recepcion.dart';
import '../models/solicitud_material.dart';
import 'conciliacion.dart';
import 'hashing.dart';

/// Resultado de una ingesta (Almacén → Mister).
enum ResultadoIngesta {
  /// No existía y se creó.
  creada,

  /// Existía y se actualizó con datos más recientes.
  actualizada,

  /// Ya estaba con el mismo hash; no se duplicó.
  sinCambios,

  /// Existía `CERRADA`; se conserva intacta.
  cerradaProtegida,
}

/// OT resultante de una ingesta.
class IngestaOrden {
  /// Crea el resultado.
  const IngestaOrden(this.orden, this.resultado);

  /// OT vigente (nunca mutada si estaba cerrada).
  final OrdenTrabajo orden;

  /// Qué ocurrió.
  final ResultadoIngesta resultado;

  /// `true` si el resultado modificó el store.
  bool get cambio =>
      resultado == ResultadoIngesta.creada ||
      resultado == ResultadoIngesta.actualizada;
}

/// Resultado de asignar recursos.
class ResultadoAsignacion {
  /// Crea el resultado.
  const ResultadoAsignacion(this.asignacion, this.orden, this.conciliacion);

  /// Asignación creada.
  final Asignacion asignacion;

  /// OT actualizada (estado `asignacion_enviada`).
  final OrdenTrabajo orden;

  /// Conciliación usada para decidir el asignado.
  final List<ConciliacionResultado> conciliacion;

  /// `true` si todo lo pendiente quedó asignado.
  bool get completa => conciliacion.every((r) => r.pendienteMilli == 0);
}

/// Resultado de aplicar un `AsignacionEstado`.
class AplicacionAsignacionEstado {
  /// Crea el resultado.
  const AplicacionAsignacionEstado(this.asignacion, this.aplicada);

  /// Asignación vigente.
  final Asignacion asignacion;

  /// `false` si era un mensaje repetido o anterior (idempotencia).
  final bool aplicada;
}

/// Servicio de OT de Mister (memoria; la persistencia es BE.4/BE.2).
class OtService {
  /// Crea el servicio con reloj/UUID/folios inyectables para tests.
  OtService({DateTime Function()? clock, Uuid? uuid, this.folioGenerator})
    : _clock = clock ?? _ahoraUtc,
      _uuid = uuid ?? const Uuid();

  final DateTime Function() _clock;
  final Uuid _uuid;

  /// Generador de folios inyectable (`(ahora, secuencia) → folio`).
  final String Function(DateTime, int)? folioGenerator;

  final Map<String, OrdenTrabajo> _porId = <String, OrdenTrabajo>{};
  final Map<String, OrdenTrabajo> _porAlmacenRef = <String, OrdenTrabajo>{};
  final Map<String, Asignacion> _asignaciones = <String, Asignacion>{};
  final Map<String, DateTime> _ultimoEstado = <String, DateTime>{};
  final Map<String, Cierre> _cierres = <String, Cierre>{};
  int _folioSeq = 0;

  /// OT conocidas (solo lectura).
  List<OrdenTrabajo> get ordenes =>
      List<OrdenTrabajo>.unmodifiable(_porId.values);

  /// Asignaciones conocidas (solo lectura).
  List<Asignacion> get asignaciones =>
      List<Asignacion>.unmodifiable(_asignaciones.values);

  /// Cierres conocidos (solo lectura).
  List<Cierre> get cierres => List<Cierre>.unmodifiable(_cierres.values);

  /// OT por [id], o `null`.
  OrdenTrabajo? ordenPorId(String id) => _porId[id];

  /// Asignación por [id], o `null`.
  Asignacion? asignacionPorId(String id) => _asignaciones[id];

  // -------------------------------------------------------------------------
  // OT.1 — crear OT Mister desde una solicitud conciliada
  // -------------------------------------------------------------------------

  /// Crea una OT **en Mister** desde [solicitud].
  ///
  /// Aplica [conciliar] contra [inventario] (read-only) y fija
  /// `asignadaMilli` con el disponible. El resto queda `pendienteMilli`.
  /// Estado final: `orden_creada`. No crea nada en Almacén.
  OrdenTrabajo crearDesdeSolicitud({
    required SolicitudMaterial solicitud,
    required List<InventarioItem> inventario,
    String? id,
    String? folio,
    String? descripcion,
    DateTime? scheduledFor,
  }) {
    if (solicitud.items.isEmpty) {
      throw ArgumentError('La solicitud no tiene items.');
    }
    final ordenId = id ?? _uuid.v4();
    final ahora = _clock().toUtc();
    final folioFinal = folio ?? _siguienteFolio(ahora);

    final resultados = conciliar(solicitud.items, inventario, ordenId: ordenId);
    final items = <OtItem>[
      for (var i = 0; i < solicitud.items.length; i++)
        OtItem(
          sku: solicitud.items[i].sku.trim(),
          nombre: solicitud.items[i].nombre,
          unidad: solicitud.items[i].unidad,
          cantidadMilli: solicitud.items[i].cantidadMilli,
          asignadaMilli: resultados[i].asignadoMilli,
          recibidaMilli: 0,
        ),
    ];

    final orden = _conHash(
      OrdenTrabajo(
        id: ordenId,
        folio: folioFinal,
        brigadaId: solicitud.brigadaId,
        solicitudId: solicitud.id,
        descripcion: descripcion ?? solicitud.notas,
        scheduledFor: scheduledFor,
        estado: EstadoOrden.ordenCreada,
        items: items,
        creadaEn: ahora,
        origen: OrigenRegistro.mister,
      ),
    );
    _guardarOrden(orden);
    return orden;
  }

  // -------------------------------------------------------------------------
  // OT.1b — ingerir OT originada en Almacén
  // -------------------------------------------------------------------------

  /// Ingiere/actualiza una OT de Almacén de forma **idempotente**.
  ///
  /// - `origen = almacen` y `almacenRef` se fuerzan desde [almacenRef].
  /// - Una OT `CERRADA` local nunca se sobrescribe ([ResultadoIngesta.cerradaProtegida]).
  /// - Mismo contenido (mismo hash) → [ResultadoIngesta.sinCambios].
  IngestaOrden ingestarDesdeAlmacen(
    Map<String, Object?> json, {
    required String almacenRef,
  }) {
    final ref = almacenRef.trim();
    if (ref.isEmpty) {
      throw ArgumentError('almacenRef es obligatorio.');
    }
    final existente = _porAlmacenRef[ref];

    final base = OrdenTrabajo.fromJson(json);
    final items = <OtItem>[
      for (final item in base.items)
        OtItem(
          sku: item.sku,
          nombre: item.nombre,
          unidad: item.unidad,
          cantidadMilli: item.cantidadMilli,
          asignadaMilli: _min(item.asignadaMilli, item.cantidadMilli),
          recibidaMilli: _min(item.recibidaMilli, item.cantidadMilli),
        ),
    ];
    final estado = _estadoDesdeAlmacen(
      json['estado'] ?? json['status'],
      porDefecto: base.estado,
    );
    final candidata = _conHash(
      OrdenTrabajo(
        id: base.id.isEmpty ? ref : base.id,
        folio: base.folio.isEmpty ? ref : base.folio,
        brigadaId: base.brigadaId,
        solicitudId: base.solicitudId,
        descripcion: base.descripcion,
        scheduledFor: base.scheduledFor,
        estado: estado,
        items: items,
        creadaEn: base.creadaEn,
        origen: OrigenRegistro.almacen,
        almacenRef: ref,
      ),
    );

    if (existente != null) {
      if (existente.estaCerrada) {
        return IngestaOrden(existente, ResultadoIngesta.cerradaProtegida);
      }
      if (existente.hash == candidata.hash) {
        return IngestaOrden(existente, ResultadoIngesta.sinCambios);
      }
      _guardarOrden(candidata);
      return IngestaOrden(candidata, ResultadoIngesta.actualizada);
    }

    _guardarOrden(candidata);
    return IngestaOrden(candidata, ResultadoIngesta.creada);
  }

  // -------------------------------------------------------------------------
  // OT.2 — asignar recursos a brigada (reserva parcial propia)
  // -------------------------------------------------------------------------

  /// Asigna recursos de [orden] a su brigada con reserva **parcial propia**.
  ///
  /// Lo ya asignado no se reasigna: se concilia el `pendienteMilli` restante
  /// contra [inventario] read-only. Devuelve la [Asignacion] (`enviada`) y la
  /// OT actualizada. Una OT `CERRADA` no admite asignación.
  ResultadoAsignacion asignar({
    required OrdenTrabajo orden,
    required List<InventarioItem> inventario,
    String? id,
    String? almacenRef,
  }) {
    if (orden.estaCerrada) {
      throw StateError(
        'La OT ${orden.folio} está CERRADA y no admite cambios.',
      );
    }
    if (orden.items.isEmpty) {
      throw ArgumentError('La OT no tiene items.');
    }

    final pendientes = <SolicitudItem>[
      for (final item in orden.items)
        SolicitudItem(
          sku: item.sku,
          nombre: item.nombre,
          unidad: item.unidad,
          cantidadMilli: item.pendienteMilli,
        ),
    ];
    final resultados = conciliar(pendientes, inventario, ordenId: orden.id);
    final nuevos = <OtItem>[
      for (var i = 0; i < orden.items.length; i++)
        orden.items[i].copyWith(
          asignadaMilli: _min(
            orden.items[i].cantidadMilli,
            orden.items[i].asignadaMilli + resultados[i].asignadoMilli,
          ),
        ),
    ];

    final asignacion = Asignacion(
      id: id ?? _uuid.v4(),
      ordenId: orden.id,
      brigadaId: orden.brigadaId,
      estado: EstadoAsignacion.enviada,
      items: <AsignacionItem>[
        for (var i = 0; i < nuevos.length; i++)
          AsignacionItem(
            sku: nuevos[i].sku,
            nombre: nuevos[i].nombre,
            unidad: nuevos[i].unidad,
            cantidadMilli: nuevos[i].cantidadMilli,
            asignadaMilli: nuevos[i].asignadaMilli,
          ),
      ],
      almacenRef: almacenRef,
      actualizadaEn: _clock().toUtc(),
      origen: OrigenRegistro.mister,
    );

    final actualizada = _conHash(
      orden.copyWith(estado: EstadoOrden.asignacionEnviada, items: nuevos),
    );
    _guardarOrden(actualizada);
    _asignaciones[asignacion.id] = asignacion;

    return ResultadoAsignacion(asignacion, actualizada, resultados);
  }

  // -------------------------------------------------------------------------
  // OT.3 — unificar AsignacionEstado de Mister y Almacén
  // -------------------------------------------------------------------------

  /// Aplica un [mensaje] de estado de asignación (idempotente).
  ///
  /// Descarta mensajes con `actualizadoEn` anterior o igual al ya aplicado
  /// para la misma asignación. `no_disponible` se normaliza a `pendiente`.
  AplicacionAsignacionEstado aplicarEstado(AsignacionEstado mensaje) {
    final id = mensaje.asignacionId.trim();
    if (id.isEmpty) {
      throw ArgumentError('asignacionId es obligatorio.');
    }
    final existente = _asignaciones[id];
    final ultimo = _ultimoEstado[id];
    if (ultimo != null && !mensaje.actualizadoEn.isAfter(ultimo)) {
      return AplicacionAsignacionEstado(
        existente ?? _desdeMensaje(mensaje),
        false,
      );
    }

    final estado = mensaje.estado == EstadoAsignacion.noDisponible
        ? EstadoAsignacion.pendiente
        : mensaje.estado;
    final actualizada = existente == null
        ? _desdeMensaje(mensaje, estado: estado)
        : existente.copyWith(
            estado: estado,
            items: mensaje.items.isEmpty ? existente.items : mensaje.items,
            almacenRef: mensaje.ordenId == null
                ? existente.almacenRef
                : existente.almacenRef,
            actualizadaEn: mensaje.actualizadoEn,
            origen: mensaje.origen,
          );

    _asignaciones[id] = actualizada;
    _ultimoEstado[id] = mensaje.actualizadoEn;
    return AplicacionAsignacionEstado(actualizada, true);
  }

  // -------------------------------------------------------------------------
  // CL.2 — cierre inmutable
  // -------------------------------------------------------------------------

  /// Cierra [orden] **solo** si existe una [recepcion] de la brigada.
  ///
  /// - Recepción completa (`pendienteRecibirMilli == 0` en todos los items) o
  ///   `parcialExplicito` → [EstadoCierre.cerrada]; si queda resto sin
  ///   `parcialExplicito`, se rechaza para no cerrar a ciegas.
  /// - El cierre es append-only y con hash propio; la OT pasa a `CERRADA`.
  /// - Una OT ya cerrada no se vuelve a cerrar.
  Cierre cerrar({
    required OrdenTrabajo orden,
    required Recepcion recepcion,
    String? id,
    String cerradoPor = '',
    bool parcialExplicito = false,
  }) {
    if (orden.estaCerrada || orden.estado == EstadoOrden.parcial) {
      throw StateError('La OT ${orden.folio} ya está cerrada.');
    }
    if (recepcion.ordenId != orden.id) {
      throw ArgumentError('La recepción no pertenece a la OT.');
    }
    if (recepcion.brigadaId != orden.brigadaId) {
      throw ArgumentError('La brigada de la recepción no coincide con la OT.');
    }

    final pendiente = orden.items.fold<int>(
      0,
      (total, item) => total + item.pendienteRecibirMilli,
    );
    if (pendiente > 0 && !parcialExplicito) {
      throw StateError(
        'La recepción está incompleta (${pendiente ~/ 1000} pendientes); '
        'use cierre parcial explícito.',
      );
    }

    final ahora = _clock().toUtc();
    final cierreId = id ?? _uuid.v4();
    final estado = pendiente == 0 ? EstadoCierre.cerrada : EstadoCierre.parcial;
    final resumen = <String, Object?>{
      'items': [
        for (final item in orden.items)
          <String, Object?>{
            'sku': item.sku,
            'cantidadMilli': item.cantidadMilli,
            'recibidaMilli': item.recibidaMilli,
            'pendienteMilli': item.pendienteMilli,
          },
      ],
      'totalPendienteMilli': pendiente,
    };

    final cierre = Cierre(
      id: cierreId,
      ordenId: orden.id,
      recepcionId: recepcion.id,
      brigadaId: orden.brigadaId,
      estado: estado,
      cerradaEn: ahora,
      cerradoPor: cerradoPor,
      resumen: resumen,
      totalPendienteMilli: pendiente,
      hash: computeDocumentHash(<String, Object?>{
        'id': cierreId,
        'ordenId': orden.id,
        'recepcionId': recepcion.id,
        'brigadaId': orden.brigadaId,
        'estado': estado.wire,
        'cerradaEn': ahora.toIso8601String(),
        'cerradoPor': cerradoPor,
        'resumen': resumen,
        'totalPendienteMilli': pendiente,
      }),
    );

    _guardarOrden(
      _conHash(
        orden.copyWith(
          estado: estado == EstadoCierre.parcial
              ? EstadoOrden.parcial
              : EstadoOrden.cerrada,
        ),
      ),
    );
    _cierres[cierreId] = cierre;
    return cierre;
  }

  // -------------------------------------------------------------------------
  // Internos
  // -------------------------------------------------------------------------

  Asignacion _desdeMensaje(
    AsignacionEstado mensaje, {
    EstadoAsignacion? estado,
  }) {
    return Asignacion(
      id: mensaje.asignacionId,
      ordenId: mensaje.ordenId ?? '',
      brigadaId: '',
      estado: estado ?? mensaje.estado,
      items: mensaje.items,
      actualizadaEn: mensaje.actualizadoEn,
      origen: mensaje.origen,
    );
  }

  void _guardarOrden(OrdenTrabajo orden) {
    _porId[orden.id] = orden;
    final ref = orden.almacenRef;
    if (ref != null && ref.isNotEmpty) {
      _porAlmacenRef[ref] = orden;
    }
  }

  OrdenTrabajo _conHash(OrdenTrabajo orden) {
    return orden.copyWith(
      hash: computeDocumentHash(<String, Object?>{
        'id': orden.id,
        'folio': orden.folio,
        'brigadaId': orden.brigadaId,
        'solicitudId': orden.solicitudId,
        'descripcion': orden.descripcion,
        'scheduledFor': orden.scheduledFor?.toUtc().toIso8601String(),
        'estado': orden.estado.wire,
        'items': [for (final item in orden.items) item.toJson()],
        'creadaEn': orden.creadaEn.toIso8601String(),
        'origen': orden.origen.wire,
        'almacenRef': orden.almacenRef,
      }),
    );
  }

  String _siguienteFolio(DateTime ahora) {
    _folioSeq++;
    final generador = folioGenerator;
    if (generador != null) return generador(ahora, _folioSeq);
    return 'OT-${ahora.year}-${_folioSeq.toString().padLeft(6, '0')}';
  }

  EstadoOrden _estadoDesdeAlmacen(
    Object? valor, {
    required EstadoOrden porDefecto,
  }) {
    switch (normalizar(valor)) {
      case 'draft':
      case 'borrador':
      case 'scheduled':
      case 'planificada':
      case 'pending':
        return EstadoOrden.ordenCreada;
      case 'assigned':
      case 'asignada':
      case 'received':
      case 'recibida':
        return EstadoOrden.asignacionRecibida;
      case 'sent':
      case 'enviada':
      case 'in_progress':
      case 'en_progreso':
        return EstadoOrden.asignacionEnviada;
      case 'completed':
      case 'closed':
      case 'cerrada':
      case 'done':
        return EstadoOrden.cerrada;
      case 'partial':
      case 'parcial':
        return EstadoOrden.parcial;
      case 'cancelled':
      case 'cancelada':
        return EstadoOrden.parcial;
      default:
        return porDefecto;
    }
  }

  static int _min(int a, int b) => a < b ? a : b;
}

DateTime _ahoraUtc() => DateTime.now().toUtc();
