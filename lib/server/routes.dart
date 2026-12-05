import 'dart:convert';
import 'dart:math' as math;

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:uuid/uuid.dart';

import '../core/canonical_json.dart';
import '../core/hashing.dart';
import '../models/asignacion.dart';
import '../models/asignacion_estado.dart';
import '../models/asignacion_item.dart';
import '../models/cierre.dart';
import '../models/model_json.dart';
import '../models/orden_trabajo.dart';
import '../models/origen.dart';
import '../models/ot_item.dart';
import '../models/recepcion.dart';
import '../models/solicitud_item.dart';
import '../models/solicitud_material.dart';
import 'db.dart';
import 'mister_audit_service.dart';

/// Error de la API con código estable y mensaje en español.
class MisterApiException implements Exception {
  /// Crea un error de API.
  const MisterApiException(this.code, this.message, {this.status = 400});

  /// Código estable (p. ej. `DATOS_INVALIDOS`).
  final String code;

  /// Mensaje legible en español (sin detalles internos).
  final String message;

  /// Código HTTP.
  final int status;

  /// Representación JSON segura para el cliente.
  Map<String, Object?> toJson() => {'code': code, 'message': message};

  @override
  String toString() => 'MisterApiException($status, $code): $message';
}

/// Respuesta JSON con codificación UTF-8.
Response jsonResponse(Object? body, {int status = 200}) {
  return Response(
    status,
    body: jsonEncode(body),
    headers: const {'content-type': 'application/json; charset=utf-8'},
  );
}

/// Rutas HTTP de Mister (BE.4) sobre la base propia y BE.3.
///
/// - Solicitudes, OT, asignaciones y recepción son **crear + leer**; no hay
///   borrado ni edición destructiva. Las correcciones son eventos nuevos.
/// - Cada mutación escribe su evento de auditoría en la misma transacción.
/// - `POST` es idempotente por id: repetir la misma petición devuelve el
///   registro existente sin duplicar ni volver a auditar.
/// - No escribe en Almacén: el inventario sigue siendo de solo lectura.
class MisterApi {
  /// Crea las rutas sobre [db].
  MisterApi(
    this.db, {
    MisterAuditService? audit,
    Uuid? uuid,
    DateTime Function()? clock,
  }) : _uuid = uuid ?? const Uuid(),
       _clock = clock ?? _ahoraUtc,
       audit = audit ?? MisterAuditService(db, uuid: uuid, clock: clock);

  /// Base de datos de Mister.
  final MisterDatabase db;

  /// Servicio de auditoría (BE.3).
  final MisterAuditService audit;

  final Uuid _uuid;
  final DateTime Function() _clock;

  /// Router montado por [MisterServer] bajo `/api`.
  Router get router => _router;
}

DateTime _ahoraUtc() => DateTime.now().toUtc();

extension _MisterApiRoutes on MisterApi {
  Router get _router {
    final router = Router(
      notFoundHandler: (Request request) => jsonResponse(
        const MisterApiException(
          'NO_ENCONTRADO',
          'Recurso no encontrado',
          status: 404,
        ).toJson(),
        status: 404,
      ),
    );
    router
      ..get('/solicitudes', (Request request) => _listSolicitudes(request))
      ..post('/solicitudes', (Request request) => _crearSolicitud(request))
      ..get('/solicitudes/<id>', (Request request, String id) {
        return jsonResponse(_solicitudJson(id));
      })
      ..get('/ot', (Request request) => _listOrdenes(request))
      ..post('/ot', (Request request) => _crearOrden(request))
      ..get('/ot/<id>', (Request request, String id) {
        return jsonResponse(_ordenJson(id));
      })
      ..get('/ot/<id>/timeline', (Request request, String id) {
        return jsonResponse(_timeline(id));
      })
      ..get('/asignaciones', (Request request) => _listAsignaciones(request))
      ..post('/asignaciones', (Request request) => _crearAsignacion(request))
      ..post(
        '/asignaciones/estado',
        (Request request) => _aplicarEstadoAsignacion(request),
      )
      ..get('/asignaciones/<id>', (Request request, String id) {
        return jsonResponse(_asignacionJson(id));
      })
      ..post('/recepcion', (Request request) => _crearRecepcion(request))
      ..get('/recepcion', (Request request) => _listRecepciones(request))
      ..get('/recepcion/<id>', (Request request, String id) {
        return jsonResponse(_recepcionJson(id));
      })
      ..post('/cierre', (Request request) => _crearCierre(request))
      ..get('/cierre', (Request request) => _listCierres(request))
      ..get('/cierre/<id>', (Request request, String id) {
        return jsonResponse(_cierreJson(id));
      })
      ..get('/audit', (Request request) => _listAuditoria(request))
      ..get('/audit/verify', (Request request) {
        return jsonResponse(audit.verifyChain().toJson());
      });
    return router;
  }

  // -------------------------------------------------------------------------
  // Solicitudes
  // -------------------------------------------------------------------------

  Future<Response> _crearSolicitud(Request request) async {
    final json = await _readJson(request);
    final actor = _actor(request, json);

    final id = _idOf(json, const ['id', 'solicitudId', 'solicitud_id']);
    if (_existeSolicitud(id)) {
      return jsonResponse(_solicitudJson(id));
    }

    final brigadaId = _requeridoTexto(json, const [
      'brigadaId',
      'brigada_id',
      'brigadeId',
    ], 'brigadaId');
    _exigirBrigada(brigadaId);

    final origen = _origen(json, const [
      'origen',
      'origin',
    ], porDefecto: OrigenRegistro.mister);
    final origenSolicitud = _origenSolicitud(json);
    final estado =
        _textoOpcional(json, const ['estado', 'status']) ?? 'recibida';
    final notas =
        _textoOpcional(json, const ['notas', 'notes', 'observaciones']) ?? '';
    final archivoOrigen = _textoOpcional(json, const [
      'archivoOrigen',
      'archivo_origen',
      'archivo',
    ]);
    final creadaEn = _fecha(json, const [
      'creadaEn',
      'creada_en',
      'generadoEn',
      'generado_en',
      'createdAt',
    ]);
    final items = _itemsSolicitud(json);

    final hash = computeDocumentHash(<String, Object?>{
      'id': id,
      'brigadaId': brigadaId,
      'origen': origenSolicitud.wire,
      'estado': estado,
      'items': [for (final item in items) item.toJson()],
      'creadaEn': creadaEn.toIso8601String(),
      'archivoOrigen': archivoOrigen,
      'notas': notas,
      'registradoPor': origen.wire,
    });

    db.tx<void>(() {
      db.execute(
        'INSERT INTO solicitud_material '
        '(id, brigada_id, origen, estado, notas, creada_en, hash, '
        'archivo_origen) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        <Object?>[
          id,
          brigadaId,
          origenSolicitud.wire,
          estado,
          notas,
          creadaEn.toIso8601String(),
          hash,
          archivoOrigen,
        ],
      );
      for (var i = 0; i < items.length; i++) {
        final item = items[i];
        db.execute(
          'INSERT INTO solicitud_item '
          '(solicitud_id, orden, sku, nombre, unidad, cantidad_milli, notas) '
          'VALUES (?, ?, ?, ?, ?, ?, ?)',
          <Object?>[
            id,
            i,
            item.sku,
            item.nombre,
            item.unidad,
            item.cantidadMilli,
            item.notas,
          ],
        );
      }
      audit.append(
        actorId: actor.id,
        actorName: actor.name,
        action: 'solicitud.creada',
        entityType: 'solicitud_material',
        entityId: id,
        payload: <String, Object?>{
          'solicitudId': id,
          'brigadaId': brigadaId,
          'origen': origenSolicitud.wire,
          'items': items.length,
          'hash': hash,
        },
        correlationId: _correlationId(request),
      );
    });

    return jsonResponse(_solicitudJson(id), status: 201);
  }

  Response _listSolicitudes(Request request) {
    final brigadaId = request.url.queryParameters['brigadaId'];
    final where = <String>[];
    final params = <Object?>[];
    if (brigadaId != null && brigadaId.isNotEmpty) {
      where.add('brigada_id = ?');
      params.add(brigadaId);
    }
    final rows = db.selectMaps(
      'SELECT id FROM solicitud_material '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')} '}'
      'ORDER BY creada_en DESC, id DESC LIMIT ?',
      <Object?>[...params, _limite(request)],
    );
    return jsonResponse({
      'items': [for (final row in rows) _solicitudJson(row['id']! as String)],
    });
  }

  Map<String, Object?> _solicitudJson(String id) {
    final row = db.selectOne(
      'SELECT * FROM solicitud_material WHERE id = ?',
      <Object?>[id],
    );
    if (row == null) {
      throw const MisterApiException(
        'NO_ENCONTRADO',
        'Solicitud no encontrada.',
        status: 404,
      );
    }
    final items = db.selectMaps(
      'SELECT * FROM solicitud_item WHERE solicitud_id = ? ORDER BY orden ASC',
      <Object?>[id],
    );
    return <String, Object?>{
      'id': row['id'],
      'brigadaId': row['brigada_id'],
      'origen': row['origen'],
      'estado': row['estado'],
      'items': [
        for (final item in items)
          <String, Object?>{
            'sku': item['sku'],
            'nombre': item['nombre'],
            'unidad': item['unidad'],
            'cantidadMilli': item['cantidad_milli'],
            'notas': item['notas'],
          },
      ],
      'creadaEn': row['creada_en'],
      'hash': row['hash'],
      'archivoOrigen': row['archivo_origen'],
      'notas': row['notas'],
    };
  }

  // -------------------------------------------------------------------------
  // Órdenes de trabajo
  // -------------------------------------------------------------------------

  Future<Response> _crearOrden(Request request) async {
    final json = await _readJson(request);
    final actor = _actor(request, json);

    final id = _idOf(json, const ['id', 'ordenId', 'orden_id']);
    if (_existeOrden(id)) {
      return jsonResponse(_ordenJson(id));
    }

    final brigadaId = _requeridoTexto(json, const [
      'brigadaId',
      'brigada_id',
      'brigadeId',
    ], 'brigadaId');
    _exigirBrigada(brigadaId);

    final solicitudId = _textoOpcional(json, const [
      'solicitudId',
      'solicitud_id',
    ]);
    if (solicitudId != null && !_existeSolicitud(solicitudId)) {
      throw const MisterApiException(
        'SOLICITUD_NO_ENCONTRADA',
        'La solicitud indicada no existe.',
        status: 422,
      );
    }

    final estado = _estadoOrden(json);
    final origen = _origen(json, const [
      'origen',
      'origin',
    ], porDefecto: OrigenRegistro.mister);
    final folio = _textoOpcional(json, const ['folio']) ?? _siguienteFolio();
    final folioRow = db.selectOne(
      'SELECT id FROM orden_trabajo WHERE folio = ?',
      <Object?>[folio],
    );
    if (folioRow != null) {
      throw const MisterApiException(
        'FOLIO_DUPLICADO',
        'Ya existe una OT con ese folio.',
        status: 409,
      );
    }

    final descripcion =
        _textoOpcional(json, const ['descripcion', 'description']) ?? '';
    final scheduledFor = _fechaOpcional(json, const [
      'scheduledFor',
      'scheduled_for',
      'planificadaEn',
    ]);
    final creadaEn = _fecha(json, const ['creadaEn', 'creada_en', 'createdAt']);
    final almacenRef = _textoOpcional(json, const [
      'almacenRef',
      'almacen_ref',
    ]);
    final items = _itemsOrden(json);

    final hash = computeDocumentHash(<String, Object?>{
      'id': id,
      'folio': folio,
      'brigadaId': brigadaId,
      'solicitudId': solicitudId,
      'descripcion': descripcion,
      'scheduledFor': scheduledFor?.toIso8601String(),
      'estado': estado.wire,
      'items': [for (final item in items) _itemOrdenJson(item)],
      'creadaEn': creadaEn.toIso8601String(),
      'origen': origen.wire,
      'almacenRef': almacenRef,
    });

    db.tx<void>(() {
      db.execute(
        'INSERT INTO orden_trabajo '
        '(id, folio, brigada_id, solicitud_id, descripcion, scheduled_for, '
        'estado, creada_en, actualizada_en, hash, origen, almacen_ref) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        <Object?>[
          id,
          folio,
          brigadaId,
          solicitudId,
          descripcion,
          scheduledFor?.toIso8601String(),
          estado.wire,
          creadaEn.toIso8601String(),
          creadaEn.toIso8601String(),
          hash,
          origen.wire,
          almacenRef,
        ],
      );
      _insertarItemsOrden(id, items);
      audit.append(
        actorId: actor.id,
        actorName: actor.name,
        action: 'orden.creada',
        entityType: 'orden_trabajo',
        entityId: id,
        payload: <String, Object?>{
          'ordenId': id,
          'folio': folio,
          'brigadaId': brigadaId,
          'solicitudId': solicitudId,
          'estado': estado.wire,
          'items': items.length,
          'hash': hash,
        },
        correlationId: _correlationId(request),
      );
    });

    return jsonResponse(_ordenJson(id), status: 201);
  }

  Response _listOrdenes(Request request) {
    final estado = request.url.queryParameters['estado'];
    final brigadaId = request.url.queryParameters['brigadaId'];
    final where = <String>[];
    final params = <Object?>[];
    if (estado != null && estado.isNotEmpty) {
      where.add('estado = ?');
      params.add(estado);
    }
    if (brigadaId != null && brigadaId.isNotEmpty) {
      where.add('brigada_id = ?');
      params.add(brigadaId);
    }
    final rows = db.selectMaps(
      'SELECT id FROM orden_trabajo '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')} '}'
      'ORDER BY creada_en DESC, id DESC LIMIT ?',
      <Object?>[...params, _limite(request)],
    );
    return jsonResponse({
      'items': [for (final row in rows) _ordenJson(row['id']! as String)],
    });
  }

  Map<String, Object?> _ordenJson(String id) {
    final row = db.selectOne(
      'SELECT * FROM orden_trabajo WHERE id = ?',
      <Object?>[id],
    );
    if (row == null) {
      throw const MisterApiException(
        'NO_ENCONTRADO',
        'Orden de trabajo no encontrada.',
        status: 404,
      );
    }
    final items = db.selectMaps(
      'SELECT * FROM ot_item WHERE orden_id = ? ORDER BY orden ASC',
      <Object?>[id],
    );
    return <String, Object?>{
      'id': row['id'],
      'folio': row['folio'],
      'brigadaId': row['brigada_id'],
      'solicitudId': row['solicitud_id'],
      'descripcion': row['descripcion'],
      'scheduledFor': row['scheduled_for'],
      'estado': row['estado'],
      'items': [
        for (final item in items)
          <String, Object?>{
            'sku': item['sku'],
            'nombre': item['nombre'],
            'unidad': item['unidad'],
            'cantidadMilli': item['cantidad_milli'],
            'asignadaMilli': item['asignada_milli'],
            'recibidaMilli': item['recibida_milli'],
            'pendienteMilli': math.max(
              0,
              (item['cantidad_milli']! as int) -
                  (item['asignada_milli']! as int),
            ),
            'pendienteRecibirMilli': math.max(
              0,
              (item['cantidad_milli']! as int) -
                  (item['recibida_milli']! as int),
            ),
          },
      ],
      'creadaEn': row['creada_en'],
      'hash': row['hash'],
      'origen': row['origen'],
      'almacenRef': row['almacen_ref'],
    };
  }

  List<Object?> _timeline(String id) {
    _ordenJson(id); // 404 si no existe
    return [
      for (final evento in audit.forEntity('orden_trabajo', id))
        evento.toJson(),
    ];
  }

  // -------------------------------------------------------------------------
  // Asignaciones
  // -------------------------------------------------------------------------

  Future<Response> _crearAsignacion(Request request) async {
    final json = await _readJson(request);
    final actor = _actor(request, json);

    final id = _idOf(json, const ['id', 'asignacionId', 'asignacion_id']);
    if (_existeAsignacion(id)) {
      return jsonResponse(_asignacionJson(id));
    }

    final ordenId = _requeridoTexto(json, const [
      'ordenId',
      'orden_id',
      'orderId',
    ], 'ordenId');
    final brigadaId = _requeridoTexto(json, const [
      'brigadaId',
      'brigada_id',
      'brigadeId',
    ], 'brigadaId');
    _exigirBrigada(brigadaId);
    final orden = _exigirOrden(ordenId);
    if (orden['estado'] == 'CERRADA' || orden['estado'] == 'PARCIAL') {
      throw const MisterApiException(
        'ORDEN_CERRADA',
        'La OT está cerrada y no admite cambios.',
        status: 409,
      );
    }

    final estado = _estadoAsignacion(json);
    final origen = _origen(json, const [
      'origen',
      'origin',
    ], porDefecto: OrigenRegistro.mister);
    final almacenRef = _textoOpcional(json, const [
      'almacenRef',
      'almacen_ref',
    ]);
    final actualizadaEn = _fecha(json, const [
      'actualizadaEn',
      'actualizada_en',
      'actualizadoEn',
      'actualizado_en',
      'updatedAt',
    ]);
    final items = _itemsAsignacion(json);

    final actuales = <String, Map<String, Object?>>{
      for (final row in db.selectMaps(
        'SELECT * FROM ot_item WHERE orden_id = ? ORDER BY orden ASC',
        <Object?>[ordenId],
      ))
        row['sku']! as String: row,
    };

    db.tx<void>(() {
      db.execute(
        'INSERT INTO asignacion '
        '(id, orden_id, brigada_id, estado, items_json, almacen_ref, '
        'actualizada_en, origen, creada_en) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
        <Object?>[
          id,
          ordenId,
          brigadaId,
          estado.wire,
          canonicalJson([for (final item in items) item.toJson()]),
          almacenRef,
          actualizadaEn.toIso8601String(),
          origen.wire,
          actualizadaEn.toIso8601String(),
        ],
      );

      // Refleja la asignación acumulada en la OT. Solo crece: una asignación
      // con datos viejos nunca reduce lo ya asignado.
      for (final item in items) {
        final actual = actuales[item.sku];
        if (actual == null) {
          throw MisterApiException(
            'ITEM_NO_PERTENECE',
            'El SKU ${item.sku} no pertenece a la OT.',
            status: 422,
          );
        }
        final cantidad = actual['cantidad_milli']! as int;
        final asignada = math.max(
          actual['asignada_milli']! as int,
          item.asignadaMilli,
        );
        if (asignada > cantidad) {
          throw MisterApiException(
            'ASIGNADO_EXCEDE_CANTIDAD',
            'La cantidad asignada de ${item.sku} excede lo pedido.',
            status: 422,
          );
        }
        db.execute(
          'UPDATE ot_item SET asignada_milli = ?, pendiente_milli = ? '
          'WHERE orden_id = ? AND sku = ?',
          <Object?>[
            asignada,
            math.max(0, cantidad - asignada),
            ordenId,
            item.sku,
          ],
        );
      }

      db.execute(
        'UPDATE orden_trabajo SET estado = ?, actualizada_en = ? '
        'WHERE id = ? AND estado IN '
        "('solicitud_recibida', 'conciliada', 'orden_creada', "
        "'asignacion_enviada')",
        <Object?>[
          EstadoOrden.asignacionEnviada.wire,
          actualizadaEn.toIso8601String(),
          ordenId,
        ],
      );

      audit.append(
        actorId: actor.id,
        actorName: actor.name,
        action: 'asignacion.creada',
        entityType: 'orden_trabajo',
        entityId: ordenId,
        payload: <String, Object?>{
          'asignacionId': id,
          'ordenId': ordenId,
          'brigadaId': brigadaId,
          'estado': estado.wire,
          'items': items.length,
        },
        correlationId: _correlationId(request),
      );
    });

    return jsonResponse(_asignacionJson(id), status: 201);
  }

  Response _listAsignaciones(Request request) {
    final ordenId = request.url.queryParameters['ordenId'];
    final where = <String>[];
    final params = <Object?>[];
    if (ordenId != null && ordenId.isNotEmpty) {
      where.add('orden_id = ?');
      params.add(ordenId);
    }
    final rows = db.selectMaps(
      'SELECT id FROM asignacion '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')} '}'
      'ORDER BY actualizada_en DESC, id DESC LIMIT ?',
      <Object?>[...params, _limite(request)],
    );
    return jsonResponse({
      'items': [for (final row in rows) _asignacionJson(row['id']! as String)],
    });
  }

  Map<String, Object?> _asignacionJson(String id) {
    final row = db.selectOne('SELECT * FROM asignacion WHERE id = ?', <Object?>[
      id,
    ]);
    if (row == null) {
      throw const MisterApiException(
        'NO_ENCONTRADO',
        'Asignación no encontrada.',
        status: 404,
      );
    }
    final itemsRaw = jsonDecode(row['items_json']! as String);
    final items = itemsRaw is List
        ? <AsignacionItem>[
            for (final item in itemsRaw)
              if (item is Map) AsignacionItem.fromJson(mapa(item)),
          ]
        : const <AsignacionItem>[];
    final asignacion = Asignacion(
      id: row['id']! as String,
      ordenId: row['orden_id']! as String,
      brigadaId: row['brigada_id']! as String,
      estado: EstadoAsignacion.desde(row['estado']),
      items: items,
      almacenRef: row['almacen_ref'] as String?,
      actualizadaEn: fecha(row['actualizada_en']) ?? epochUtc,
      origen: OrigenRegistro.desde(row['origen']),
    );
    return asignacion.toJson();
  }

  /// OT.3: aplica un `AsignacionEstado` (Mister o Almacén) de forma idempotente.
  Future<Response> _aplicarEstadoAsignacion(Request request) async {
    final json = await _readJson(request);
    final actor = _actor(request, json);
    final id = _requeridoTexto(json, const [
      'asignacionId',
      'asignacion_id',
    ], 'asignacionId');
    final existente = db.selectOne(
      'SELECT * FROM asignacion WHERE id = ?',
      <Object?>[id],
    );
    if (existente == null) {
      throw MisterApiException(
        'ASIGNACION_NO_ENCONTRADA',
        'No existe la asignación "$id".',
        status: 422,
      );
    }

    final actualizadoEn = _fecha(json, const [
      'actualizadoEn',
      'actualizado_en',
      'updatedAt',
    ]);
    final previo = fecha(existente['actualizada_en']);
    if (previo != null && !actualizadoEn.isAfter(previo)) {
      return jsonResponse(_asignacionJson(id));
    }

    final estado = _estadoAsignacion(json);
    final estadoAlmacen = estado == EstadoAsignacion.noDisponible
        ? EstadoAsignacion.pendiente
        : estado;
    final items = json['items'] == null ? null : _itemsAsignacion(json);
    final almacenRef =
        _textoOpcional(json, const ['almacenRef', 'almacen_ref']) ??
        existente['almacen_ref'];
    final origen = _origen(json, const [
      'origen',
      'origin',
    ], porDefecto: OrigenRegistro.almacen);

    db.tx<void>(() {
      db.execute(
        'UPDATE asignacion SET estado = ?, items_json = ?, almacen_ref = ?, '
        'actualizada_en = ?, origen = ? WHERE id = ?',
        <Object?>[
          estadoAlmacen.wire,
          items == null
              ? existente['items_json']
              : canonicalJson([for (final item in items) item.toJson()]),
          almacenRef,
          actualizadoEn.toIso8601String(),
          origen.wire,
          id,
        ],
      );
      audit.append(
        actorId: actor.id,
        actorName: actor.name,
        action: 'asignacion.estado',
        entityType: 'asignacion',
        entityId: id,
        payload: <String, Object?>{
          'asignacionId': id,
          'estado': estadoAlmacen.wire,
          'origen': origen.wire,
          'actualizadoEn': actualizadoEn.toIso8601String(),
        },
        correlationId: _correlationId(request),
      );
    });

    return jsonResponse(_asignacionJson(id));
  }

  // -------------------------------------------------------------------------
  // Recepción
  // -------------------------------------------------------------------------
  Future<Response> _crearRecepcion(Request request) async {
    final json = await _readJson(request);
    final actor = _actor(request, json);

    final id = _idOf(json, const ['id', 'recepcionId', 'recepcion_id']);
    if (_existeRecepcion(id)) {
      return jsonResponse(_recepcionJson(id));
    }

    final ordenId = _requeridoTexto(json, const [
      'ordenId',
      'orden_id',
      'orderId',
    ], 'ordenId');
    final brigadaId = _requeridoTexto(json, const [
      'brigadaId',
      'brigada_id',
      'brigadeId',
    ], 'brigadaId');
    final recibidoPor = _requeridoTexto(json, const [
      'recibidoPor',
      'recibido_por',
    ], 'recibidoPor');
    final solicitudId = _textoOpcional(json, const [
      'solicitudId',
      'solicitud_id',
    ]);
    final recibidoEn = _fecha(json, const [
      'recibidoEn',
      'recibido_en',
      'receivedAt',
    ]);

    final orden = _exigirOrden(ordenId);
    if (orden['estado'] == 'CERRADA' || orden['estado'] == 'PARCIAL') {
      throw const MisterApiException(
        'ORDEN_CERRADA',
        'La OT está cerrada y no admite recepciones.',
        status: 409,
      );
    }
    if (orden['brigada_id'] != brigadaId) {
      throw const MisterApiException(
        'BRIGADA_INCORRECTA',
        'La brigada no coincide con la OT.',
        status: 422,
      );
    }

    final items = _itemsRecepcion(json);
    final actuales = <String, Map<String, Object?>>{
      for (final row in db.selectMaps(
        'SELECT * FROM ot_item WHERE orden_id = ? ORDER BY orden ASC',
        <Object?>[ordenId],
      ))
        row['sku']! as String: row,
    };
    for (final item in items) {
      final actual = actuales[item.sku];
      if (actual == null) {
        throw MisterApiException(
          'ITEM_NO_PERTENECE',
          'El SKU ${item.sku} no pertenece a la OT.',
          status: 422,
        );
      }
      final yaRecibido = actual['recibida_milli']! as int;
      final cantidad = actual['cantidad_milli']! as int;
      if (yaRecibido + item.recibidoMilli > cantidad) {
        throw MisterApiException(
          'RECIBIDO_EXCEDE_CANTIDAD',
          'La cantidad recibida de ${item.sku} excede lo pedido.',
          status: 422,
        );
      }
    }

    final hash = computeDocumentHash(<String, Object?>{
      'id': id,
      'ordenId': ordenId,
      'solicitudId': solicitudId,
      'brigadaId': brigadaId,
      'recibidoPor': recibidoPor,
      'recibidoEn': recibidoEn.toIso8601String(),
      'items': [for (final item in items) item.toJson()],
    });

    db.tx<void>(() {
      db.execute(
        'INSERT INTO recepcion '
        '(id, orden_id, solicitud_id, brigada_id, recibido_por, recibido_en, '
        'items_json, hash) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        <Object?>[
          id,
          ordenId,
          solicitudId,
          brigadaId,
          recibidoPor,
          recibidoEn.toIso8601String(),
          canonicalJson([for (final item in items) item.toJson()]),
          hash,
        ],
      );

      for (final item in items) {
        final actual = actuales[item.sku]!;
        final cantidad = actual['cantidad_milli']! as int;
        final nuevaRecibida = math.min(
          cantidad,
          (actual['recibida_milli']! as int) + item.recibidoMilli,
        );
        db.execute(
          'UPDATE ot_item SET recibida_milli = ?, pendiente_milli = ? '
          'WHERE orden_id = ? AND sku = ?',
          <Object?>[
            nuevaRecibida,
            math.max(0, cantidad - nuevaRecibida),
            ordenId,
            item.sku,
          ],
        );
      }

      final pendientes = db.selectMaps(
        'SELECT cantidad_milli, recibida_milli FROM ot_item WHERE orden_id = ?',
        <Object?>[ordenId],
      );
      final completa = pendientes.every(
        (row) =>
            (row['recibida_milli']! as int) >= (row['cantidad_milli']! as int),
      );
      final totalPendiente = pendientes.fold<int>(
        0,
        (total, row) =>
            total +
            math.max(
              0,
              (row['cantidad_milli']! as int) - (row['recibida_milli']! as int),
            ),
      );

      db.execute(
        'UPDATE orden_trabajo SET estado = ?, actualizada_en = ? WHERE id = ?',
        <Object?>['recibida', recibidoEn.toIso8601String(), ordenId],
      );

      audit.append(
        actorId: actor.id,
        actorName: actor.name,
        action: 'recepcion.registrada',
        entityType: 'orden_trabajo',
        entityId: ordenId,
        payload: <String, Object?>{
          'recepcionId': id,
          'ordenId': ordenId,
          'brigadaId': brigadaId,
          'recibidoPor': recibidoPor,
          'completa': completa,
          'totalPendienteMilli': totalPendiente,
          'hash': hash,
        },
        correlationId: _correlationId(request),
      );
    });

    return jsonResponse(_recepcionJson(id), status: 201);
  }

  Response _listRecepciones(Request request) {
    final ordenId = request.url.queryParameters['ordenId'];
    final where = <String>[];
    final params = <Object?>[];
    if (ordenId != null && ordenId.isNotEmpty) {
      where.add('orden_id = ?');
      params.add(ordenId);
    }
    final rows = db.selectMaps(
      'SELECT id FROM recepcion '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')} '}'
      'ORDER BY recibido_en DESC, id DESC LIMIT ?',
      <Object?>[...params, _limite(request)],
    );
    return jsonResponse({
      'items': [for (final row in rows) _recepcionJson(row['id']! as String)],
    });
  }

  Map<String, Object?> _recepcionJson(String id) {
    final row = db.selectOne('SELECT * FROM recepcion WHERE id = ?', <Object?>[
      id,
    ]);
    if (row == null) {
      throw const MisterApiException(
        'NO_ENCONTRADO',
        'Recepción no encontrada.',
        status: 404,
      );
    }
    final itemsRaw = jsonDecode(row['items_json']! as String);
    final items = itemsRaw is List
        ? <RecepcionItem>[
            for (final item in itemsRaw)
              if (item is Map) RecepcionItem.fromJson(mapa(item)),
          ]
        : const <RecepcionItem>[];
    final recepcion = Recepcion(
      id: row['id']! as String,
      ordenId: row['orden_id']! as String,
      solicitudId: row['solicitud_id'] as String?,
      brigadaId: row['brigada_id']! as String,
      recibidoPor: row['recibido_por']! as String,
      recibidoEn: fecha(row['recibido_en']) ?? epochUtc,
      items: items,
      hash: row['hash']! as String,
    );
    return recepcion.toJson();
  }

  // -------------------------------------------------------------------------
  // Cierre inmutable (CL.2)
  // -------------------------------------------------------------------------

  Future<Response> _crearCierre(Request request) async {
    final json = await _readJson(request);
    final actor = _actor(request, json);
    final id = _idOf(json, const ['id', 'cierreId', 'cierre_id']);
    if (_existeCierre(id)) {
      return jsonResponse(_cierreJson(id));
    }

    final ordenId = _requeridoTexto(json, const [
      'ordenId',
      'orden_id',
      'orderId',
    ], 'ordenId');
    final recepcionId = _requeridoTexto(json, const [
      'recepcionId',
      'recepcion_id',
    ], 'recepcionId');
    final parcialExplicito =
        json['parcialExplicito'] == true || json['parcial_explicito'] == true;
    final cerradoPor =
        _textoOpcional(json, const ['cerradoPor', 'cerrado_por']) ??
        (actor.name.isEmpty ? actor.id : actor.name);
    final cerradaEn = _fecha(json, const [
      'cerradaEn',
      'cerrada_en',
      'closedAt',
    ]);

    final orden = _exigirOrden(ordenId);
    if (orden['estado'] == 'CERRADA' || orden['estado'] == 'PARCIAL') {
      throw const MisterApiException(
        'ORDEN_CERRADA',
        'La OT ya está cerrada y no admite cambios.',
        status: 409,
      );
    }
    final recepcion = db.selectOne(
      'SELECT * FROM recepcion WHERE id = ?',
      <Object?>[recepcionId],
    );
    if (recepcion == null) {
      throw MisterApiException(
        'RECEPCION_NO_ENCONTRADA',
        'No existe la recepción "$recepcionId".',
        status: 422,
      );
    }
    if (recepcion['orden_id'] != ordenId) {
      throw const MisterApiException(
        'RECEPCION_NO_PERTENECE',
        'La recepción no pertenece a la OT.',
        status: 422,
      );
    }

    final items = db.selectMaps(
      'SELECT * FROM ot_item WHERE orden_id = ? ORDER BY orden ASC',
      <Object?>[ordenId],
    );
    var totalPendiente = 0;
    for (final item in items) {
      totalPendiente += math.max(
        0,
        (item['cantidad_milli']! as int) - (item['recibida_milli']! as int),
      );
    }
    if (totalPendiente > 0 && !parcialExplicito) {
      throw const MisterApiException(
        'RECEPCION_INCOMPLETA',
        'La recepción está incompleta; use cierre parcial explícito.',
        status: 422,
      );
    }

    final estado = totalPendiente == 0
        ? EstadoCierre.cerrada
        : EstadoCierre.parcial;
    final brigadaId = orden['brigada_id']! as String;
    final resumen = <String, Object?>{
      'items': [
        for (final item in items)
          <String, Object?>{
            'sku': item['sku'],
            'cantidadMilli': item['cantidad_milli'],
            'recibidaMilli': item['recibida_milli'],
            'pendienteMilli': math.max(
              0,
              (item['cantidad_milli']! as int) -
                  (item['recibida_milli']! as int),
            ),
          },
      ],
      'totalPendienteMilli': totalPendiente,
    };
    final hash = computeDocumentHash(<String, Object?>{
      'id': id,
      'ordenId': ordenId,
      'recepcionId': recepcionId,
      'brigadaId': brigadaId,
      'estado': estado.wire,
      'cerradaEn': cerradaEn.toIso8601String(),
      'cerradoPor': cerradoPor,
      'resumen': resumen,
      'totalPendienteMilli': totalPendiente,
    });

    db.tx<void>(() {
      db.execute(
        'INSERT INTO cierre '
        '(id, orden_id, recepcion_id, brigada_id, estado, cerrada_en, '
        'cerrado_por, resumen_json, total_pendiente_milli, hash) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        <Object?>[
          id,
          ordenId,
          recepcionId,
          brigadaId,
          estado.wire,
          cerradaEn.toIso8601String(),
          cerradoPor,
          canonicalJson(resumen),
          totalPendiente,
          hash,
        ],
      );
      db.execute(
        'UPDATE orden_trabajo SET estado = ?, actualizada_en = ? WHERE id = ?',
        <Object?>[estado.wire, cerradaEn.toIso8601String(), ordenId],
      );
      audit.append(
        actorId: actor.id,
        actorName: actor.name,
        action: 'cierre.registrado',
        entityType: 'orden_trabajo',
        entityId: ordenId,
        payload: <String, Object?>{
          'cierreId': id,
          'ordenId': ordenId,
          'recepcionId': recepcionId,
          'estado': estado.wire,
          'totalPendienteMilli': totalPendiente,
          'hash': hash,
        },
        correlationId: _correlationId(request),
      );
    });

    return jsonResponse(_cierreJson(id), status: 201);
  }

  Response _listCierres(Request request) {
    final ordenId = request.url.queryParameters['ordenId'];
    final where = <String>[];
    final params = <Object?>[];
    if (ordenId != null && ordenId.isNotEmpty) {
      where.add('orden_id = ?');
      params.add(ordenId);
    }
    final rows = db.selectMaps(
      'SELECT id FROM cierre '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')} '}'
      'ORDER BY cerrada_en DESC, id DESC LIMIT ?',
      <Object?>[...params, _limite(request)],
    );
    return jsonResponse({
      'items': [for (final row in rows) _cierreJson(row['id']! as String)],
    });
  }

  Map<String, Object?> _cierreJson(String id) {
    final row = db.selectOne('SELECT * FROM cierre WHERE id = ?', <Object?>[
      id,
    ]);
    if (row == null) {
      throw const MisterApiException(
        'NO_ENCONTRADO',
        'Cierre no encontrado.',
        status: 404,
      );
    }
    return Cierre(
      id: row['id']! as String,
      ordenId: row['orden_id']! as String,
      recepcionId: row['recepcion_id']! as String,
      brigadaId: row['brigada_id']! as String,
      estado: EstadoCierre.desde(row['estado']),
      cerradaEn: fecha(row['cerrada_en']) ?? epochUtc,
      cerradoPor: (row['cerrado_por'] as String?) ?? '',
      resumen: mapa(jsonDecode(row['resumen_json']! as String)),
      totalPendienteMilli: (row['total_pendiente_milli'] as int?) ?? 0,
      hash: row['hash']! as String,
    ).toJson();
  }

  bool _existeCierre(String id) =>
      db.selectOne('SELECT id FROM cierre WHERE id = ?', <Object?>[id]) != null;

  // -------------------------------------------------------------------------
  // Auditoría
  // -------------------------------------------------------------------------

  Response _listAuditoria(Request request) {
    final eventos = audit.list(
      entityType: request.url.queryParameters['entityType'],
      entityId: request.url.queryParameters['entityId'],
      action: request.url.queryParameters['action'],
      limit: _limite(request),
    );
    return jsonResponse({
      'items': [for (final evento in eventos) evento.toJson()],
    });
  }

  // -------------------------------------------------------------------------
  // Validación y utilidades
  // -------------------------------------------------------------------------

  Future<Map<String, Object?>> _readJson(Request request) async {
    final raw = await request.readAsString();
    if (raw.trim().isEmpty) {
      throw const MisterApiException(
        'DATOS_INVALIDOS',
        'El cuerpo JSON es obligatorio.',
        status: 422,
      );
    }
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const MisterApiException(
        'DATOS_INVALIDOS',
        'El cuerpo debe ser un objeto JSON.',
        status: 422,
      );
    }
    return <String, Object?>{
      for (final entrada in decoded.entries)
        entrada.key.toString(): entrada.value,
    };
  }

  String _idOf(Map<String, Object?> json, List<String> claves) {
    return _textoOpcional(json, claves) ?? _uuid.v4();
  }

  String _requeridoTexto(
    Map<String, Object?> json,
    List<String> claves,
    String campo,
  ) {
    final valor = _textoOpcional(json, claves);
    if (valor == null) {
      throw MisterApiException(
        'DATOS_INVALIDOS',
        'Falta $campo o está vacío.',
        status: 422,
      );
    }
    return valor;
  }

  String? _textoOpcional(Map<String, Object?> json, List<String> claves) {
    final valor = primerValor(json, claves);
    if (valor == null) return null;
    final textoValor = valor is String ? valor.trim() : valor.toString().trim();
    return textoValor.isEmpty ? null : textoValor;
  }

  DateTime _fecha(Map<String, Object?> json, List<String> claves) {
    return _fechaOpcional(json, claves) ?? _clock().toUtc();
  }

  DateTime? _fechaOpcional(Map<String, Object?> json, List<String> claves) {
    final valor = primerValor(json, claves);
    if (valor == null) return null;
    final fechaValor = fecha(valor);
    if (fechaValor == null) {
      throw MisterApiException(
        'DATOS_INVALIDOS',
        'La fecha ${claves.first} no es válida.',
        status: 422,
      );
    }
    return fechaValor;
  }

  OrigenRegistro _origen(
    Map<String, Object?> json,
    List<String> claves, {
    required OrigenRegistro porDefecto,
  }) {
    final valor = _textoOpcional(json, claves);
    if (valor == null) return porDefecto;
    final normalizado = normalizar(valor);
    if (normalizado != 'mister' && normalizado != 'almacen') {
      throw const MisterApiException(
        'DATOS_INVALIDOS',
        'El origen debe ser "mister" o "almacen".',
        status: 422,
      );
    }
    return OrigenRegistro.desde(valor);
  }

  OrigenSolicitud _origenSolicitud(Map<String, Object?> json) {
    final valor =
        _textoOpcional(json, const ['origenSolicitud', 'origen_solicitud']) ??
        'api';
    final normalizado = normalizar(valor);
    if (!const <String>[
      'archivo',
      'qr',
      'manual',
      'api',
    ].contains(normalizado)) {
      throw const MisterApiException(
        'DATOS_INVALIDOS',
        'El origen de la solicitud debe ser archivo, qr, manual o api.',
        status: 422,
      );
    }
    return OrigenSolicitud.desde(valor, porDefecto: OrigenSolicitud.api);
  }

  EstadoOrden _estadoOrden(Map<String, Object?> json) {
    final valor = _textoOpcional(json, const ['estado', 'status']);
    if (valor == null) return EstadoOrden.ordenCreada;
    for (final estado in EstadoOrden.values) {
      if (estado.wire == valor) return estado;
    }
    throw const MisterApiException(
      'DATOS_INVALIDOS',
      'El estado de la OT no es válido.',
      status: 422,
    );
  }

  EstadoAsignacion _estadoAsignacion(Map<String, Object?> json) {
    final valor = _textoOpcional(json, const ['estado', 'status']);
    if (valor == null) return EstadoAsignacion.pendiente;
    for (final estado in EstadoAsignacion.values) {
      if (estado.wire == valor) return estado;
    }
    throw const MisterApiException(
      'DATOS_INVALIDOS',
      'El estado de la asignación no es válido.',
      status: 422,
    );
  }

  List<Map<String, Object?>> _itemsCrudos(Map<String, Object?> json) {
    final valor = json['items'];
    if (valor is! List || valor.isEmpty) {
      throw const MisterApiException(
        'DATOS_INVALIDOS',
        'La lista items es obligatoria y no puede estar vacía.',
        status: 422,
      );
    }
    return <Map<String, Object?>>[
      for (final item in valor)
        if (item is Map)
          <String, Object?>{
            for (final entrada in item.entries)
              entrada.key.toString(): entrada.value,
          }
        else
          throw const MisterApiException(
            'DATOS_INVALIDOS',
            'Cada item debe ser un objeto JSON.',
            status: 422,
          ),
    ];
  }

  int _cantidad(Map<String, Object?> item, List<String> claves, String campo) {
    final valor = primerValor(item, claves);
    if (valor is! int || valor < 0) {
      throw MisterApiException(
        'DATOS_INVALIDOS',
        '$campo debe ser un entero en milésimas mayor o igual a 0.',
        status: 422,
      );
    }
    return valor;
  }

  List<SolicitudItem> _itemsSolicitud(Map<String, Object?> json) {
    final items = <SolicitudItem>[];
    for (final crudo in _itemsCrudos(json)) {
      final sku = _requeridoTexto(crudo, const ['sku'], 'items[].sku');
      items.add(
        SolicitudItem(
          sku: sku,
          nombre: _textoOpcional(crudo, const ['nombre', 'name']) ?? '',
          unidad:
              _textoOpcional(crudo, const [
                'unidad',
                'unit',
                'unitCode',
                'unit_code',
              ]) ??
              '',
          cantidadMilli: _cantidad(crudo, const [
            'cantidadMilli',
            'cantidad_milli',
            'solicitadoMilli',
            'requestedMilli',
          ], 'cantidadMilli'),
          notas: _textoOpcional(crudo, const ['notas', 'notes']) ?? '',
        ),
      );
    }
    return items;
  }

  List<OtItem> _itemsOrden(Map<String, Object?> json) {
    final items = <OtItem>[];
    for (final crudo in _itemsCrudos(json)) {
      final sku = _requeridoTexto(crudo, const ['sku'], 'items[].sku');
      final cantidad = _cantidad(crudo, const [
        'cantidadMilli',
        'cantidad_milli',
        'solicitadoMilli',
        'requestedMilli',
      ], 'cantidadMilli');
      final asignada = _cantidadOpcional(crudo, const [
        'asignadaMilli',
        'asignada_milli',
        'asignadoMilli',
        'assignedMilli',
      ], 'asignadaMilli');
      final recibida = _cantidadOpcional(crudo, const [
        'recibidaMilli',
        'recibida_milli',
        'recibidoMilli',
        'receivedMilli',
      ], 'recibidaMilli');
      if (asignada > cantidad) {
        throw MisterApiException(
          'DATOS_INVALIDOS',
          'La cantidad asignada de $sku excede lo pedido.',
          status: 422,
        );
      }
      if (recibida > cantidad) {
        throw MisterApiException(
          'DATOS_INVALIDOS',
          'La cantidad recibida de $sku excede lo pedido.',
          status: 422,
        );
      }
      items.add(
        OtItem(
          sku: sku,
          nombre: _textoOpcional(crudo, const ['nombre', 'name']) ?? '',
          unidad:
              _textoOpcional(crudo, const [
                'unidad',
                'unit',
                'unitCode',
                'unit_code',
              ]) ??
              '',
          cantidadMilli: cantidad,
          asignadaMilli: asignada,
          recibidaMilli: recibida,
        ),
      );
    }
    return items;
  }

  List<AsignacionItem> _itemsAsignacion(Map<String, Object?> json) {
    final items = <AsignacionItem>[];
    for (final crudo in _itemsCrudos(json)) {
      final sku = _requeridoTexto(crudo, const ['sku'], 'items[].sku');
      final cantidad = _cantidad(crudo, const [
        'cantidadMilli',
        'cantidad_milli',
        'solicitadoMilli',
        'requestedMilli',
      ], 'cantidadMilli');
      final asignada = _cantidadOpcional(crudo, const [
        'asignadaMilli',
        'asignada_milli',
        'asignadoMilli',
        'assignedMilli',
      ], 'asignadaMilli');
      if (asignada > cantidad) {
        throw MisterApiException(
          'DATOS_INVALIDOS',
          'La cantidad asignada de $sku excede lo pedido.',
          status: 422,
        );
      }
      items.add(
        AsignacionItem(
          sku: sku,
          nombre: _textoOpcional(crudo, const ['nombre', 'name']) ?? '',
          unidad:
              _textoOpcional(crudo, const [
                'unidad',
                'unit',
                'unitCode',
                'unit_code',
              ]) ??
              '',
          cantidadMilli: cantidad,
          asignadaMilli: asignada,
        ),
      );
    }
    return items;
  }

  List<RecepcionItem> _itemsRecepcion(Map<String, Object?> json) {
    final items = <RecepcionItem>[];
    for (final crudo in _itemsCrudos(json)) {
      final sku = _requeridoTexto(crudo, const ['sku'], 'items[].sku');
      final cantidad = _cantidad(crudo, const [
        'cantidadMilli',
        'cantidad_milli',
        'solicitadoMilli',
        'requestedMilli',
      ], 'cantidadMilli');
      final recibido = _cantidad(crudo, const [
        'recibidoMilli',
        'recibido_milli',
      ], 'recibidoMilli');
      if (recibido > cantidad) {
        throw MisterApiException(
          'RECIBIDO_EXCEDE_CANTIDAD',
          'La cantidad recibida de $sku excede lo pedido.',
          status: 422,
        );
      }
      items.add(
        RecepcionItem(
          sku: sku,
          nombre: _textoOpcional(crudo, const ['nombre', 'name']) ?? '',
          unidad:
              _textoOpcional(crudo, const [
                'unidad',
                'unit',
                'unitCode',
                'unit_code',
              ]) ??
              '',
          cantidadMilli: cantidad,
          recibidoMilli: recibido,
          notas: _textoOpcional(crudo, const ['notas', 'notes']) ?? '',
        ),
      );
    }
    return items;
  }

  int _cantidadOpcional(
    Map<String, Object?> item,
    List<String> claves,
    String campo,
  ) {
    final valor = primerValor(item, claves);
    if (valor == null) return 0;
    if (valor is! int || valor < 0) {
      throw MisterApiException(
        'DATOS_INVALIDOS',
        '$campo debe ser un entero en milésimas mayor o igual a 0.',
        status: 422,
      );
    }
    return valor;
  }

  void _insertarItemsOrden(String ordenId, List<OtItem> items) {
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      db.execute(
        'INSERT INTO ot_item '
        '(orden_id, orden, sku, nombre, unidad, cantidad_milli, '
        'asignada_milli, recibida_milli, pendiente_milli) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
        <Object?>[
          ordenId,
          i,
          item.sku,
          item.nombre,
          item.unidad,
          item.cantidadMilli,
          item.asignadaMilli,
          item.recibidaMilli,
          item.pendienteMilli,
        ],
      );
    }
  }

  Map<String, Object?> _itemOrdenJson(OtItem item) => <String, Object?>{
    'sku': item.sku,
    'nombre': item.nombre,
    'unidad': item.unidad,
    'cantidadMilli': item.cantidadMilli,
    'asignadaMilli': item.asignadaMilli,
    'recibidaMilli': item.recibidaMilli,
  };

  String _siguienteFolio() {
    final anio = _clock().toUtc().year;
    final prefijo = 'OT-$anio-';
    int siguiente = 1;
    while (true) {
      final folio = '$prefijo${siguiente.toString().padLeft(6, '0')}';
      final existe = db.selectOne(
        'SELECT id FROM orden_trabajo WHERE folio = ?',
        <Object?>[folio],
      );
      if (existe == null) return folio;
      siguiente++;
    }
  }

  int _limite(Request request) {
    final valor = int.tryParse(request.url.queryParameters['limit'] ?? '');
    return (valor ?? 200).clamp(1, 500);
  }

  String? _correlationId(Request request) {
    final header = request.headers['x-correlation-id']?.trim();
    if (header != null && header.isNotEmpty) return header;
    return null;
  }

  _Actor _actor(Request request, Map<String, Object?> json) {
    final headerId = request.headers['x-mister-actor']?.trim();
    final headerName = request.headers['x-mister-actor-name']?.trim();
    final bodyId = _textoOpcional(json, const ['actorId', 'actor_id']);
    final bodyName = _textoOpcional(json, const ['actorName', 'actor_name']);
    final id = (headerId != null && headerId.isNotEmpty)
        ? headerId
        : bodyId ?? 'sistema';
    final name = (headerName != null && headerName.isNotEmpty)
        ? headerName
        : bodyName ?? '';
    return _Actor(id, name);
  }

  bool _existeSolicitud(String id) =>
      db.selectOne('SELECT id FROM solicitud_material WHERE id = ?', <Object?>[
        id,
      ]) !=
      null;

  bool _existeOrden(String id) =>
      db.selectOne('SELECT id FROM orden_trabajo WHERE id = ?', <Object?>[
        id,
      ]) !=
      null;

  bool _existeAsignacion(String id) =>
      db.selectOne('SELECT id FROM asignacion WHERE id = ?', <Object?>[id]) !=
      null;

  bool _existeRecepcion(String id) =>
      db.selectOne('SELECT id FROM recepcion WHERE id = ?', <Object?>[id]) !=
      null;

  void _exigirBrigada(String id) {
    final fila = db.selectOne('SELECT id FROM brigada WHERE id = ?', <Object?>[
      id,
    ]);
    if (fila == null) {
      throw MisterApiException(
        'BRIGADA_NO_ENCONTRADA',
        'No existe la brigada "$id".',
        status: 422,
      );
    }
  }

  Map<String, Object?> _exigirOrden(String id) {
    final fila = db.selectOne(
      'SELECT * FROM orden_trabajo WHERE id = ?',
      <Object?>[id],
    );
    if (fila == null) {
      throw const MisterApiException(
        'ORDEN_NO_ENCONTRADA',
        'La OT indicada no existe.',
        status: 422,
      );
    }
    return fila;
  }
}

class _Actor {
  const _Actor(this.id, this.name);

  final String id;
  final String name;
}
