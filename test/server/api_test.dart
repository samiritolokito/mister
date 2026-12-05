import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:mister/core/hashing.dart';
import 'package:mister/server/db.dart';
import 'package:mister/server/mister_server.dart';

void main() {
  late Directory tempDir;
  late MisterDatabase db;
  late MisterServer server;
  late MisterServerInfo info;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('mister_be4_');
    db = MisterDatabase.open(p.join(tempDir.path, 'mister.db'));
    final ahora = DateTime.utc(2026, 2, 1, 9).toIso8601String();
    db.execute(
      'INSERT INTO brigada (id, nombre, creada_en) VALUES (?, ?, ?)',
      <Object?>['BRG-01', 'Brigada Uno', ahora],
    );
    server = MisterServer(db);
    info = await server.start();
  });

  tearDown(() async {
    await server.stop();
    db.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  Future<_Res> send(
    String method,
    String path, [
    Map<String, Object?>? body,
  ]) async {
    final client = HttpClient();
    try {
      final request = await client.openUrl(
        method,
        Uri.parse('${info.url}$path'),
      );
      request.headers.contentType = ContentType.json;
      request.headers.set('x-mister-actor', 'u-test');
      request.headers.set('x-mister-actor-name', 'Prueba');
      if (body != null) request.write(jsonEncode(body));
      final response = await request.close();
      final texto = await utf8.decoder.bind(response).join();
      return _Res(response.statusCode, jsonDecode(texto));
    } finally {
      client.close(force: true);
    }
  }

  Map<String, Object?> solicitud({
    String id = 'SOL-1',
    String brigada = 'BRG-01',
    int cantidad = 48000,
  }) => <String, Object?>{
    'solicitudId': id,
    'brigadaId': brigada,
    'notas': 'Entrega en almacén',
    'items': <Object?>[
      <String, Object?>{
        'sku': 'CEM-42',
        'nombre': 'Cemento gris',
        'unidad': 'SACO',
        'cantidadMilli': cantidad,
      },
    ],
  };

  Map<String, Object?> orden({
    String id = 'OT-1',
    int cantidad = 48000,
    int asignada = 48000,
  }) => <String, Object?>{
    'id': id,
    'brigadaId': 'BRG-01',
    'solicitudId': 'SOL-1',
    'descripcion': 'Trabajo de prueba',
    'items': <Object?>[
      <String, Object?>{
        'sku': 'CEM-42',
        'nombre': 'Cemento gris',
        'unidad': 'SACO',
        'cantidadMilli': cantidad,
        'asignadaMilli': asignada,
      },
    ],
  };

  Map<String, Object?> asignacion({
    String id = 'ASG-1',
    String estado = 'enviada',
    int asignada = 48000,
  }) => <String, Object?>{
    'id': id,
    'ordenId': 'OT-1',
    'brigadaId': 'BRG-01',
    'estado': estado,
    'items': <Object?>[
      <String, Object?>{
        'sku': 'CEM-42',
        'nombre': 'Cemento gris',
        'unidad': 'SACO',
        'cantidadMilli': 48000,
        'asignadaMilli': asignada,
      },
    ],
  };

  Map<String, Object?> recepcion({String id = 'REC-1', int recibido = 30000}) =>
      <String, Object?>{
        'id': id,
        'ordenId': 'OT-1',
        'solicitudId': 'SOL-1',
        'brigadaId': 'BRG-01',
        'recibidoPor': 'Ana Pérez',
        'items': <Object?>[
          <String, Object?>{
            'sku': 'CEM-42',
            'cantidadMilli': 48000,
            'recibidoMilli': recibido,
          },
        ],
      };

  Future<void> crearSolicitudYOrden() async {
    expect((await send('POST', '/api/solicitudes', solicitud())).status, 201);
    expect((await send('POST', '/api/ot', orden())).status, 201);
  }

  group('solicitudes', () {
    test('POST crea, calcula hash y audita', () async {
      final res = await send('POST', '/api/solicitudes', solicitud());

      expect(res.status, 201);
      final body = res.body as Map<String, Object?>;
      expect(body['id'], 'SOL-1');
      expect(body['brigadaId'], 'BRG-01');
      expect(body['estado'], 'recibida');
      expect(body['origen'], 'api');
      expect(isSha256Hex(body['hash']! as String), isTrue);
      expect(body['items'], hasLength(1));
      final item = (body['items']! as List).first as Map<String, Object?>;
      expect(item['cantidadMilli'], 48000);
      expect(item['cantidadMilli'], isA<int>());

      final audit = db.selectOne(
        'SELECT action, actor_id, actor_name FROM audit_events',
      );
      expect(audit?['action'], 'solicitud.creada');
      expect(audit?['actor_id'], 'u-test');
      expect(audit?['actor_name'], 'Prueba');
    });

    test('repetir el mismo id es idempotente y no duplica auditoría', () async {
      final primero = await send('POST', '/api/solicitudes', solicitud());
      final segundo = await send('POST', '/api/solicitudes', solicitud());

      expect(primero.status, 201);
      expect(segundo.status, 200);
      expect(segundo.body, primero.body);
      expect(
        db.selectOne('SELECT COUNT(*) AS n FROM solicitud_material')?['n'],
        1,
      );
      expect(db.selectOne('SELECT COUNT(*) AS n FROM audit_events')?['n'], 1);
    });

    test('GET lista y obtiene por id', () async {
      await send('POST', '/api/solicitudes', solicitud());

      final lista = await send('GET', '/api/solicitudes');
      expect(lista.status, 200);
      expect((lista.body as Map)['items'], hasLength(1));

      final detalle = await send('GET', '/api/solicitudes/SOL-1');
      expect(detalle.status, 200);
      expect((detalle.body as Map)['id'], 'SOL-1');

      expect((await send('GET', '/api/solicitudes/NO')).status, 404);
    });

    test('valida brigada, items y cantidades enteras', () async {
      final sinBrigada = await send(
        'POST',
        '/api/solicitudes',
        solicitud(brigada: 'BRG-99'),
      );
      expect(sinBrigada.status, 422);
      expect((sinBrigada.body as Map)['code'], 'BRIGADA_NO_ENCONTRADA');

      final decimal = solicitud()
        ..['items'] = <Object?>[
          <String, Object?>{'sku': 'CEM-42', 'cantidadMilli': 48000.5},
        ];
      final resDecimal = await send('POST', '/api/solicitudes', decimal);
      expect(resDecimal.status, 422);
      expect((resDecimal.body as Map)['message'], contains('milésimas'));

      final vacia = solicitud()..['items'] = <Object?>[];
      final resVacia = await send('POST', '/api/solicitudes', vacia);
      expect(resVacia.status, 422);
      expect((resVacia.body as Map)['message'], contains('items'));
    });
  });

  group('órdenes de trabajo', () {
    test('POST crea OT con folio, items y evento', () async {
      await send('POST', '/api/solicitudes', solicitud());
      final res = await send('POST', '/api/ot', orden());

      expect(res.status, 201);
      final body = res.body as Map<String, Object?>;
      expect(body['id'], 'OT-1');
      expect(body['folio'], startsWith('OT-'));
      expect(body['estado'], 'orden_creada');
      expect(isSha256Hex(body['hash']! as String), isTrue);
      final item = (body['items']! as List).first as Map<String, Object?>;
      expect(item['cantidadMilli'], 48000);
      expect(item['asignadaMilli'], 48000);
      expect(item['pendienteMilli'], 0);
      expect(item['pendienteRecibirMilli'], 48000);

      final timeline = await send('GET', '/api/ot/OT-1/timeline');
      expect(timeline.status, 200);
      final eventos = timeline.body as List<Object?>;
      expect(eventos, hasLength(1));
      expect((eventos.first as Map)['action'], 'orden.creada');
    });

    test('folio duplicado se rechaza', () async {
      await send('POST', '/api/solicitudes', solicitud());
      final conFolio = orden()..['folio'] = 'OT-FIJO';
      expect((await send('POST', '/api/ot', conFolio)).status, 201);

      final otra = orden(id: 'OT-2')..['folio'] = 'OT-FIJO';
      final res = await send('POST', '/api/ot', otra);
      expect(res.status, 409);
      expect((res.body as Map)['code'], 'FOLIO_DUPLICADO');
    });

    test('valida estado y brigada', () async {
      final malo = orden()..['estado'] = 'inventado';
      final res = await send('POST', '/api/ot', malo);
      expect(res.status, 422);

      final sinBrigada = orden()..['brigadaId'] = 'NO-EXISTE';
      final resBrigada = await send('POST', '/api/ot', sinBrigada);
      expect(resBrigada.status, 422);
      expect((resBrigada.body as Map)['code'], 'BRIGADA_NO_ENCONTRADA');
    });

    test('GET lista filtra por estado', () async {
      await crearSolicitudYOrden();

      final lista = await send('GET', '/api/ot?estado=orden_creada');
      expect((lista.body as Map)['items'], hasLength(1));

      final vacia = await send('GET', '/api/ot?estado=CERRADA');
      expect((vacia.body as Map)['items'], isEmpty);
    });
  });

  group('asignaciones', () {
    test('POST crea asignación y la audita contra la OT', () async {
      await crearSolicitudYOrden();

      final res = await send('POST', '/api/asignaciones', asignacion());
      expect(res.status, 201);
      final body = res.body as Map<String, Object?>;
      expect(body['id'], 'ASG-1');
      expect(body['estado'], 'enviada');
      expect(body['items'], hasLength(1));

      final lista = await send('GET', '/api/asignaciones?ordenId=OT-1');
      expect((lista.body as Map)['items'], hasLength(1));

      final eventos = db.selectMaps(
        'SELECT action, entity_type, entity_id FROM audit_events '
        'ORDER BY seq ASC',
      );
      expect(eventos.last['action'], 'asignacion.creada');
      expect(eventos.last['entity_type'], 'orden_trabajo');
      expect(eventos.last['entity_id'], 'OT-1');
    });

    test('asignación con OT inexistente → 422', () async {
      final res = await send('POST', '/api/asignaciones', asignacion());
      expect(res.status, 422);
      expect((res.body as Map)['code'], 'ORDEN_NO_ENCONTRADA');
    });

    test(
      'la asignación refleja asignada/pendiente y pasa la OT a enviada',
      () async {
        expect(
          (await send('POST', '/api/solicitudes', solicitud())).status,
          201,
        );
        expect((await send('POST', '/api/ot', orden(asignada: 0))).status, 201);

        final parcial = await send(
          'POST',
          '/api/asignaciones',
          asignacion(asignada: 18000),
        );
        expect(parcial.status, 201);

        var ot =
            (await send('GET', '/api/ot/OT-1')).body as Map<String, Object?>;
        expect(ot['estado'], 'asignacion_enviada');
        var item = (ot['items']! as List).first as Map<String, Object?>;
        expect(item['asignadaMilli'], 18000);
        expect(item['pendienteMilli'], 30000);

        final completa = await send(
          'POST',
          '/api/asignaciones',
          asignacion(id: 'ASG-2', asignada: 48000),
        );
        expect(completa.status, 201);

        ot = (await send('GET', '/api/ot/OT-1')).body as Map<String, Object?>;
        item = (ot['items']! as List).first as Map<String, Object?>;
        expect(item['asignadaMilli'], 48000);
        expect(item['pendienteMilli'], 0);
        expect(ot['estado'], 'asignacion_enviada');
      },
    );

    test('asignación con SKU ajeno a la OT → 422 y no inserta', () async {
      await crearSolicitudYOrden();
      final ajena = asignacion()
        ..['items'] = <Object?>[
          <String, Object?>{
            'sku': 'OTRO',
            'cantidadMilli': 1000,
            'asignadaMilli': 1000,
          },
        ];

      final res = await send('POST', '/api/asignaciones', ajena);
      expect(res.status, 422);
      expect((res.body as Map)['code'], 'ITEM_NO_PERTENECE');
      expect(db.selectOne('SELECT COUNT(*) AS n FROM asignacion')?['n'], 0);
    });

    test('estado inválido → 422', () async {
      await crearSolicitudYOrden();
      final res = await send(
        'POST',
        '/api/asignaciones',
        asignacion(estado: 'sinStock'),
      );
      expect(res.status, 422);
    });
  });

  group('recepción', () {
    test(
      'parcial actualiza recibida y deja pendiente; completa cierra recepción',
      () async {
        await crearSolicitudYOrden();

        final parcial = await send(
          'POST',
          '/api/recepcion',
          recepcion(recibido: 30000),
        );
        expect(parcial.status, 201);

        var ot =
            (await send('GET', '/api/ot/OT-1')).body as Map<String, Object?>;
        expect(ot['estado'], 'recibida');
        var item = (ot['items']! as List).first as Map<String, Object?>;
        expect(item['recibidaMilli'], 30000);
        expect(item['pendienteRecibirMilli'], 18000);

        final final_ = await send(
          'POST',
          '/api/recepcion',
          recepcion(id: 'REC-2', recibido: 18000),
        );
        expect(final_.status, 201);

        ot = (await send('GET', '/api/ot/OT-1')).body as Map<String, Object?>;
        item = (ot['items']! as List).first as Map<String, Object?>;
        expect(item['recibidaMilli'], 48000);
        expect(item['pendienteRecibirMilli'], 0);

        final ultimo = db.selectOne(
          'SELECT payload_json FROM audit_events ORDER BY seq DESC LIMIT 1',
        );
        final payload = jsonDecode(
          ultimo!['payload_json']! as String,
        ) as Map<String, Object?>;
        expect(payload['completa'], isTrue);
        expect(payload['totalPendienteMilli'], 0);
      },
    );

    test(
      'repetir id es idempotente; exceder cantidad y CERRADA fallan',
      () async {
        await crearSolicitudYOrden();

        final primero = await send(
          'POST',
          '/api/recepcion',
          recepcion(recibido: 30000),
        );
        final repetido = await send(
          'POST',
          '/api/recepcion',
          recepcion(recibido: 30000),
        );
        expect(primero.status, 201);
        expect(repetido.status, 200);
        expect(
          db.selectOne('SELECT recibida_milli FROM ot_item')?['recibida_milli'],
          30000,
        );

        final exceso = await send(
          'POST',
          '/api/recepcion',
          recepcion(id: 'REC-2', recibido: 20000),
        );
        expect(exceso.status, 422);
        expect((exceso.body as Map)['code'], 'RECIBIDO_EXCEDE_CANTIDAD');

        db.execute("UPDATE orden_trabajo SET estado = 'CERRADA'");
        final cerrada = await send(
          'POST',
          '/api/recepcion',
          recepcion(id: 'REC-3', recibido: 1000),
        );
        expect(cerrada.status, 409);
        expect((cerrada.body as Map)['code'], 'ORDEN_CERRADA');
      },
    );

    test('brigada distinta a la OT → 422', () async {
      await crearSolicitudYOrden();
      final body = recepcion()..['brigadaId'] = 'OTRA';
      final res = await send('POST', '/api/recepcion', body);
      expect(res.status, 422);
      expect((res.body as Map)['code'], 'BRIGADA_INCORRECTA');
    });
  });

  group('asignación: estado (OT.3)', () {
    Future<void> preparar() async {
      await crearSolicitudYOrden();
      expect(
        (await send('POST', '/api/asignaciones', asignacion())).status,
        201,
      );
    }

    test('aplica estado de Almacén y es idempotente por fecha', () async {
      await preparar();

      final estado = <String, Object?>{
        'asignacionId': 'ASG-1',
        'ordenId': 'OT-1',
        'estado': 'asignada',
        'origen': 'almacen',
        'actualizadoEn': '2030-02-10T10:00:00Z',
      };
      final res = await send('POST', '/api/asignaciones/estado', estado);
      expect(res.status, 200);
      expect((res.body as Map)['estado'], 'asignada');
      expect((res.body as Map)['origen'], 'almacen');

      final auditoria = db.selectOne('SELECT COUNT(*) AS n FROM audit_events');
      final repetido = await send('POST', '/api/asignaciones/estado', estado);
      expect(repetido.status, 200);
      expect(
        db.selectOne('SELECT COUNT(*) AS n FROM audit_events')?['n'],
        auditoria?['n'],
      );
    });

    test(
      'no retrocede con fechas anteriores y no_disponible → pendiente',
      () async {
        await preparar();

        await send('POST', '/api/asignaciones/estado', <String, Object?>{
          'asignacionId': 'ASG-1',
          'estado': 'enviada',
          'actualizadoEn': '2030-02-10T10:00:00Z',
        });
        final atras = await send(
          'POST',
          '/api/asignaciones/estado',
          <String, Object?>{
            'asignacionId': 'ASG-1',
            'estado': 'reservada',
            'actualizadoEn': '2030-02-10T09:00:00Z',
          },
        );
        expect((atras.body as Map)['estado'], 'enviada');

        final sinStock = await send(
          'POST',
          '/api/asignaciones/estado',
          <String, Object?>{
            'asignacionId': 'ASG-1',
            'estado': 'no_disponible',
            'actualizadoEn': '2030-02-10T11:00:00Z',
          },
        );
        expect((sinStock.body as Map)['estado'], 'pendiente');
      },
    );

    test('asignación inexistente → 422', () async {
      final res = await send(
        'POST',
        '/api/asignaciones/estado',
        <String, Object?>{'asignacionId': 'NO-EXISTE', 'estado': 'asignada'},
      );
      expect(res.status, 422);
      expect((res.body as Map)['code'], 'ASIGNACION_NO_ENCONTRADA');
    });
  });

  group('cierre inmutable (CL.2)', () {
    Map<String, Object?> cierre({
      String id = 'CIE-1',
      String ordenId = 'OT-1',
      String? recepcionId,
      bool parcial = false,
    }) => <String, Object?>{
      'id': id,
      'ordenId': ordenId,
      'recepcionId': recepcionId,
      'parcialExplicito': parcial,
      'cerradoPor': 'Supervisor',
      'cerradaEn': '2026-02-10T12:00:00Z',
    };

    test('recepción completa cierra CERRADA con hash y audita', () async {
      await crearSolicitudYOrden();
      expect(
        (await send(
          'POST',
          '/api/recepcion',
          recepcion(recibido: 48000),
        )).status,
        201,
      );

      final res = await send(
        'POST',
        '/api/cierre',
        cierre(recepcionId: 'REC-1'),
      );
      expect(res.status, 201);
      final body = res.body as Map<String, Object?>;
      expect(body['estado'], 'CERRADA');
      expect(body['totalPendienteMilli'], 0);
      expect(isSha256Hex(body['hash']! as String), isTrue);
      expect(body['recepcionId'], 'REC-1');

      final ot =
          (await send('GET', '/api/ot/OT-1')).body as Map<String, Object?>;
      expect(ot['estado'], 'CERRADA');

      final lista = await send('GET', '/api/cierre?ordenId=OT-1');
      expect((lista.body as Map)['items'], hasLength(1));

      final repetido = await send(
        'POST',
        '/api/cierre',
        cierre(recepcionId: 'REC-1'),
      );
      expect(repetido.status, 200);
      expect(repetido.body, res.body);

      final segundo = await send(
        'POST',
        '/api/cierre',
        cierre(id: 'CIE-2', recepcionId: 'REC-1'),
      );
      expect(segundo.status, 409);
      expect((segundo.body as Map)['code'], 'ORDEN_CERRADA');
    });

    test('recepción incompleta exige cierre parcial explícito', () async {
      await crearSolicitudYOrden();
      await send('POST', '/api/recepcion', recepcion(recibido: 30000));

      final sinExplicito = await send(
        'POST',
        '/api/cierre',
        cierre(recepcionId: 'REC-1'),
      );
      expect(sinExplicito.status, 422);
      expect((sinExplicito.body as Map)['code'], 'RECEPCION_INCOMPLETA');

      final parcial = await send(
        'POST',
        '/api/cierre',
        cierre(recepcionId: 'REC-1', parcial: true),
      );
      expect(parcial.status, 201);
      final body = parcial.body as Map<String, Object?>;
      expect(body['estado'], 'PARCIAL');
      expect(body['totalPendienteMilli'], 18000);

      final ot =
          (await send('GET', '/api/ot/OT-1')).body as Map<String, Object?>;
      expect(ot['estado'], 'PARCIAL');
    });

    test(
      'recepción inexistente o de otra OT → 422; verificación rota no aplica',
      () async {
        await crearSolicitudYOrden();
        final sinRecepcion = await send(
          'POST',
          '/api/cierre',
          cierre(recepcionId: 'REC-X'),
        );
        expect(sinRecepcion.status, 422);
        expect((sinRecepcion.body as Map)['code'], 'RECEPCION_NO_ENCONTRADA');

        await send('POST', '/api/recepcion', recepcion(recibido: 48000));
        final otraOt = await send(
          'POST',
          '/api/cierre',
          cierre(ordenId: 'OT-2', recepcionId: 'REC-1'),
        );
        expect(otraOt.status, 422);
        expect((otraOt.body as Map)['code'], 'ORDEN_NO_ENCONTRADA');
      },
    );
  });

  group('auditoría', () {
    test('verify es válido y detecta tamper', () async {
      await crearSolicitudYOrden();

      var verify = await send('GET', '/api/audit/verify');
      expect(verify.status, 200);
      expect((verify.body as Map)['valid'], isTrue);
      expect((verify.body as Map)['events'], 2);

      db.execute('DROP TRIGGER trg_audit_events_no_update');
      db.execute(
        "UPDATE audit_events SET payload_json = '{\"x\":1}' WHERE seq = 1",
      );

      verify = await send('GET', '/api/audit/verify');
      expect((verify.body as Map)['valid'], isFalse);
      expect((verify.body as Map)['firstBrokenSeq'], 1);
    });

    test('GET lista eventos con filtros', () async {
      await crearSolicitudYOrden();

      final porEntidad = await send('GET', '/api/audit?entityId=OT-1');
      expect((porEntidad.body as Map)['items'], hasLength(1));

      final porAccion = await send('GET', '/api/audit?action=solicitud.creada');
      expect((porAccion.body as Map)['items'], hasLength(1));

      final todos = await send('GET', '/api/audit?limit=1');
      expect((todos.body as Map)['items'], hasLength(1));
    });
  });

  test('ruta de API inexistente devuelve 404 JSON', () async {
    final res = await send('GET', '/api/no-existe');
    expect(res.status, 404);
    expect((res.body as Map)['code'], 'NO_ENCONTRADO');
  });
}

class _Res {
  const _Res(this.status, this.body);

  final int status;
  final Object? body;
}
