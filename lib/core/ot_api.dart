/// Cliente HTTP de órdenes de trabajo, recepción y cierre (UI de OT).
///
/// Envuelve [ApiService] para que las pantallas no armen JSON a mano. No
/// decide reglas de inventario: la conciliación usa [conciliar] con el
/// inventario **read-only** y el backend valida y persiste.
///
/// Cantidades siempre `int` en milésimas; nunca `double`.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:uuid/uuid.dart';

import '../models/asignacion.dart';
import '../models/asignacion_estado.dart';
import '../models/audit_event.dart';
import '../models/cierre.dart';
import '../models/inventario_item.dart';
import '../models/orden_trabajo.dart';
import '../models/origen.dart';
import '../models/recepcion.dart';
import '../models/solicitud_material.dart';
import 'api_service.dart';
import 'conciliacion.dart';

/// Resultado de una asignación pedida desde la UI.
class AsignacionApiResultado {
  /// Crea el resultado.
  const AsignacionApiResultado({
    required this.asignacion,
    required this.conciliacion,
  });

  /// Asignación creada/actualizada por el backend.
  final Asignacion asignacion;

  /// Conciliación usada para calcular lo asignado.
  final List<ConciliacionResultado> conciliacion;

  /// Total asignado en esta operación, en milésimas.
  int get totalAsignadoMilli =>
      conciliacion.fold<int>(0, (total, r) => total + r.asignadoMilli);

  /// Total que sigue pendiente, en milésimas.
  int get totalPendienteMilli =>
      conciliacion.fold<int>(0, (total, r) => total + r.pendienteMilli);

  /// `true` si todo lo pendiente quedó asignado.
  bool get completa => totalPendienteMilli == 0;
}

/// Acceso HTTP a las rutas de Mister (`/api/...`).
class OtApi {
  /// Crea el cliente sobre [api] (base URL del servidor Mister).
  OtApi(this.api, {Uuid? uuid, DateTime Function()? clock})
    : _uuid = uuid ?? const Uuid(),
      _clock = clock ?? _ahoraUtc;

  /// Cliente HTTP compartido.
  final ApiService api;

  final Uuid _uuid;
  final DateTime Function() _clock;

  // -------------------------------------------------------------------------
  // Solicitudes
  // -------------------------------------------------------------------------

  /// Envía una solicitud validada (`POST /api/solicitudes`).
  Future<SolicitudMaterial> enviarSolicitud(SolicitudMaterial solicitud) async {
    final response = await api.post('/api/solicitudes', solicitud.toJson());
    return SolicitudMaterial.fromJson(_mapaDe(response.body));
  }

  /// Lee una solicitud por id (`GET /api/solicitudes/:id`).
  Future<SolicitudMaterial> obtenerSolicitud(String id) async {
    final response = await api.get(
      '/api/solicitudes/${Uri.encodeComponent(id)}',
    );
    return SolicitudMaterial.fromJson(_mapaDe(response.body));
  }

  // -------------------------------------------------------------------------
  // Órdenes de trabajo
  // -------------------------------------------------------------------------

  /// Lista las OT (`GET /api/ot`), opcionalmente filtradas.
  Future<List<OrdenTrabajo>> listar({String? estado, String? brigadaId}) async {
    final response = await api.get(
      '/api/ot',
      queryParameters: <String, dynamic>{
        if (estado != null && estado.isNotEmpty) 'estado': estado,
        if (brigadaId != null && brigadaId.isNotEmpty) 'brigadaId': brigadaId,
      },
    );
    return _itemsDe(response.body)
        .map(OrdenTrabajo.fromJson)
        .toList(growable: false);
  }

  /// Lee una OT (`GET /api/ot/:id`).
  Future<OrdenTrabajo> obtener(String id) async {
    final response = await api.get('/api/ot/${Uri.encodeComponent(id)}');
    return OrdenTrabajo.fromJson(_mapaDe(response.body));
  }

  /// Crea una OT de Mister a partir de [solicitud], conciliando contra
  /// [inventario] **read-only** (reserva parcial propia).
  ///
  /// Las líneas sin disponible se crean con `asignadaMilli = 0` y quedan
  /// pendientes; nunca se pierde el resto.
  Future<OrdenTrabajo> crearDesdeSolicitud(
    SolicitudMaterial solicitud,
    List<InventarioItem> inventario,
  ) async {
    if (solicitud.items.isEmpty) {
      throw ArgumentError('La solicitud no tiene items.');
    }
    final resultados = conciliar(solicitud.items, inventario);
    final items = <Map<String, Object?>>[
      for (var i = 0; i < solicitud.items.length; i++)
        <String, Object?>{
          'sku': solicitud.items[i].sku,
          'nombre': solicitud.items[i].nombre,
          'unidad': solicitud.items[i].unidad,
          'cantidadMilli': solicitud.items[i].cantidadMilli,
          'asignadaMilli': resultados[i].asignadoMilli,
        },
    ];
    final response = await api.post('/api/ot', <String, Object?>{
      'id': _uuid.v4(),
      'brigadaId': solicitud.brigadaId,
      'solicitudId': solicitud.id,
      'descripcion': solicitud.notas,
      'estado': EstadoOrden.ordenCreada.wire,
      'creadaEn': _ahora().toIso8601String(),
      'origen': OrigenRegistro.mister.wire,
      'items': items,
    });
    return OrdenTrabajo.fromJson(_mapaDe(response.body));
  }

  // -------------------------------------------------------------------------
  // Asignaciones
  // -------------------------------------------------------------------------

  /// Asigna a [orden] lo que quede pendiente según [inventario] read-only.
  ///
  /// La asignación enviada es **acumulada** (`asignadaMilli` total de cada
  /// línea), para que el backend pueda reflejarla sin adivinar deltas.
  Future<AsignacionApiResultado> asignar({
    required OrdenTrabajo orden,
    required List<InventarioItem> inventario,
  }) async {
    if (orden.estaCerrada) {
      throw StateError('La OT ${orden.folio} está cerrada.');
    }

    final pendientes = <SolicitudItem>[];
    final indices = <int>[];
    for (var i = 0; i < orden.items.length; i++) {
      final item = orden.items[i];
      if (item.pendienteMilli <= 0) continue;
      pendientes.add(
        SolicitudItem(
          sku: item.sku,
          nombre: item.nombre,
          unidad: item.unidad,
          cantidadMilli: item.pendienteMilli,
        ),
      );
      indices.add(i);
    }
    if (pendientes.isEmpty) {
      throw StateError('La OT no tiene cantidades pendientes de asignar.');
    }

    final resultados = conciliar(pendientes, inventario, ordenId: orden.id);
    if (resultados.every((r) => r.asignadoMilli == 0)) {
      throw StateError('No hay inventario disponible para asignar.');
    }

    final asignadas = <int, int>{
      for (var k = 0; k < indices.length; k++)
        indices[k]: resultados[k].asignadoMilli,
    };
    final items = <Map<String, Object?>>[
      for (var i = 0; i < orden.items.length; i++)
        <String, Object?>{
          'sku': orden.items[i].sku,
          'nombre': orden.items[i].nombre,
          'unidad': orden.items[i].unidad,
          'cantidadMilli': orden.items[i].cantidadMilli,
          'asignadaMilli': math.min(
            orden.items[i].cantidadMilli,
            orden.items[i].asignadaMilli + (asignadas[i] ?? 0),
          ),
        },
    ];

    final response = await api.post('/api/asignaciones', <String, Object?>{
      'id': _uuid.v4(),
      'ordenId': orden.id,
      'brigadaId': orden.brigadaId,
      'estado': EstadoAsignacion.enviada.wire,
      'items': items,
      'actualizadaEn': _ahora().toIso8601String(),
      'origen': OrigenRegistro.mister.wire,
    });
    return AsignacionApiResultado(
      asignacion: Asignacion.fromJson(_mapaDe(response.body)),
      conciliacion: resultados,
    );
  }

  /// Lista asignaciones de una OT (`GET /api/asignaciones?ordenId=`).
  Future<List<Asignacion>> asignaciones(String ordenId) async {
    final response = await api.get(
      '/api/asignaciones',
      queryParameters: <String, dynamic>{'ordenId': ordenId},
    );
    return _itemsDe(response.body)
        .map(Asignacion.fromJson)
        .toList(growable: false);
  }

  // -------------------------------------------------------------------------
  // Recepción y cierre
  // -------------------------------------------------------------------------

  /// Construye el JSON de una recepción de la brigada (`mister.recepcion`).
  ///
  /// Se expone para poder **encolarla offline** y reenviarla después sin
  /// cambiar su `id` (idempotencia). Solo incluye líneas con cantidad > 0.
  Map<String, Object?> payloadRecepcion({
    required OrdenTrabajo orden,
    required String recibidoPor,
    required Map<String, int> recibidos,
  }) {
    final items = <Map<String, Object?>>[
      for (final item in orden.items)
        if ((recibidos[item.sku] ?? 0) > 0)
          <String, Object?>{
            'sku': item.sku,
            'nombre': item.nombre,
            'unidad': item.unidad,
            'cantidadMilli': item.cantidadMilli,
            'recibidoMilli': recibidos[item.sku],
          },
    ];
    if (items.isEmpty) {
      throw ArgumentError('Indica al menos una cantidad recibida.');
    }
    return <String, Object?>{
      'id': _uuid.v4(),
      'ordenId': orden.id,
      'solicitudId': orden.solicitudId,
      'brigadaId': orden.brigadaId,
      'recibidoPor': recibidoPor,
      'recibidoEn': _ahora().toIso8601String(),
      'items': items,
    };
  }

  /// Registra la recepción de la brigada (`POST /api/recepcion`).
  ///
  /// [recibidos] mapea `sku → recibidoMilli`. Solo se envían líneas > 0.
  Future<Recepcion> registrarRecepcion({
    required OrdenTrabajo orden,
    required String recibidoPor,
    required Map<String, int> recibidos,
  }) => enviarRecepcion(
    payloadRecepcion(
      orden: orden,
      recibidoPor: recibidoPor,
      recibidos: recibidos,
    ),
  );

  /// Envía un JSON de recepción ya construido (p. ej. reenviado de la cola).
  Future<Recepcion> enviarRecepcion(Map<String, Object?> payload) async {
    final response = await api.post('/api/recepcion', payload);
    return Recepcion.fromJson(_mapaDe(response.body));
  }

  /// Lista recepciones de una OT (`GET /api/recepcion?ordenId=`).
  Future<List<Recepcion>> recepciones(String ordenId) async {
    final response = await api.get(
      '/api/recepcion',
      queryParameters: <String, dynamic>{'ordenId': ordenId},
    );
    return _itemsDe(response.body)
        .map(Recepcion.fromJson)
        .toList(growable: false);
  }

  /// Cierra una OT a partir de su recepción (`POST /api/cierre`).
  Future<Cierre> cerrar({
    required OrdenTrabajo orden,
    required String recepcionId,
    String cerradoPor = '',
    bool parcialExplicito = false,
  }) async {
    final response = await api.post('/api/cierre', <String, Object?>{
      'id': _uuid.v4(),
      'ordenId': orden.id,
      'recepcionId': recepcionId,
      'cerradoPor': cerradoPor,
      'parcialExplicito': parcialExplicito,
      'cerradaEn': _ahora().toIso8601String(),
    });
    return Cierre.fromJson(_mapaDe(response.body));
  }

  // -------------------------------------------------------------------------
  // Historial
  // -------------------------------------------------------------------------

  /// Eventos de auditoría de la OT (`GET /api/ot/:id/timeline`).
  Future<List<AuditEvent>> timeline(String ordenId) async {
    final response = await api.get(
      '/api/ot/${Uri.encodeComponent(ordenId)}/timeline',
    );
    final decoded = jsonDecode(response.body);
    if (decoded is! List) {
      throw const FormatException('El historial no es una lista JSON.');
    }
    return <AuditEvent>[
      for (final raw in decoded)
        if (raw is Map) AuditEvent.fromJson(_mapa(raw)),
    ];
  }

  /// Verifica la cadena de auditoría (`GET /api/audit/verify`).
  Future<Map<String, Object?>> verificarCadena() async {
    final response = await api.get('/api/audit/verify');
    return _mapaDe(response.body);
  }

  // -------------------------------------------------------------------------
  // Internos
  // -------------------------------------------------------------------------

  DateTime _ahora() => _clock().toUtc();

  static Map<String, Object?> _mapaDe(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map) {
      throw const FormatException('La respuesta no es un objeto JSON.');
    }
    return _mapa(decoded);
  }

  static List<Map<String, Object?>> _itemsDe(String body) {
    final decoded = jsonDecode(body);
    if (decoded is Map) {
      final raw = decoded['items'];
      if (raw is List) {
        return <Map<String, Object?>>[
          for (final item in raw)
            if (item is Map) _mapa(item),
        ];
      }
    }
    throw const FormatException('La respuesta no contiene "items".');
  }

  static Map<String, Object?> _mapa(Map<dynamic, dynamic> raw) =>
      <String, Object?>{
        for (final entry in raw.entries) entry.key.toString(): entry.value,
      };
}

DateTime _ahoraUtc() => DateTime.now().toUtc();
