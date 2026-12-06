import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'package:mister/core/almacen_client.dart';
import 'package:mister/core/api_service.dart';
import 'package:mister/core/conciliacion.dart';
import 'package:mister/core/inventario_repository.dart';
import 'package:mister/core/ot_api.dart';
import 'package:mister/core/outbox.dart';
import 'package:mister/core/outbox_sync.dart';
import 'package:mister/models/asignacion.dart';
import 'package:mister/models/asignacion_estado.dart';
import 'package:mister/models/asignacion_item.dart';
import 'package:mister/models/cierre.dart';
import 'package:mister/models/inventario_item.dart';
import 'package:mister/models/orden_trabajo.dart';
import 'package:mister/models/ot_item.dart';
import 'package:mister/models/recepcion.dart';
import 'package:mister/models/solicitud_material.dart';
import 'package:mister/screens/orden_detalle_screen.dart';
import 'package:mister/screens/ordenes_screen.dart';

void main() {
  late InventarioRepository inventario;

  setUp(() {
    inventario = FakeInventarioRepository();
  });

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: home));
    await tester.pumpAndSettle();
  }

  testWidgets('lista OT y abre el detalle', (tester) async {
    final api = FakeOtApi(ordenes: <OrdenTrabajo>[_ot()]);
    await pump(tester, OrdenesScreen(api: api, inventario: inventario));

    expect(find.text('OT-2026-000001'), findsOneWidget);
    expect(
      find.textContaining('Brigada BRG-01 · Orden creada'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('orden-OT-1')));
    await tester.pumpAndSettle();

    expect(find.byType(OrdenDetalleScreen), findsOneWidget);
    expect(find.text('Materiales'), findsOneWidget);
    expect(find.textContaining('CEM-42 · Cemento gris'), findsOneWidget);
  });

  testWidgets('lista vacía muestra ayuda', (tester) async {
    final api = FakeOtApi(ordenes: <OrdenTrabajo>[]);
    await pump(tester, OrdenesScreen(api: api, inventario: inventario));

    expect(find.text('No hay órdenes de trabajo.'), findsOneWidget);
    expect(
      find.textContaining('Crea una OT desde una solicitud'),
      findsOneWidget,
    );
  });

  testWidgets('abre la pantalla de nueva solicitud desde el FAB', (
    tester,
  ) async {
    final api = FakeOtApi(ordenes: <OrdenTrabajo>[]);
    await pump(tester, OrdenesScreen(api: api, inventario: inventario));

    await tester.tap(find.byKey(const Key('ordenes-nueva-solicitud')));
    await tester.pumpAndSettle();

    expect(find.text('Recepción de solicitud'), findsOneWidget);
  });

  testWidgets('crea una OT desde el id de solicitud', (tester) async {
    final api = FakeOtApi(ordenes: <OrdenTrabajo>[]);
    await pump(tester, OrdenesScreen(api: api, inventario: inventario));

    await tester.tap(find.byKey(const Key('ordenes-crear-ot')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('ot-solicitud-id')), 'SOL-9');
    await tester.tap(find.byKey(const Key('ot-solicitud-confirmar')));
    await tester.pumpAndSettle();

    expect(api.crearLlamadas, 1);
    expect(api.ultimaSolicitudId, 'SOL-9');
    expect(find.textContaining('OT OT-2026-000001 creada'), findsOneWidget);
  });

  testWidgets('detalle asigna y refresca la OT', (tester) async {
    final api = FakeOtApi(ordenes: <OrdenTrabajo>[_ot()]);
    await pump(
      tester,
      OrdenDetalleScreen(api: api, inventario: inventario, ordenId: 'OT-1'),
    );

    await tester.tap(find.byKey(const Key('ot-asignar')));
    await tester.pumpAndSettle();

    expect(api.asignarLlamadas, 1);
    expect(find.textContaining('48.000 asignadas'), findsOneWidget);
    expect(find.textContaining('Asignado 48.000'), findsOneWidget);
  });

  testWidgets('detalle registra recepción con recibo completo', (tester) async {
    final api = FakeOtApi(ordenes: <OrdenTrabajo>[_ot(asignada: 48000)]);
    await pump(
      tester,
      OrdenDetalleScreen(api: api, inventario: inventario, ordenId: 'OT-1'),
    );

    await tester.tap(find.byKey(const Key('ot-recepcion')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('recepcion-por')), 'Ana Pérez');
    await tester.tap(find.text('Recibir todo'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('recepcion-confirmar')));
    await tester.pumpAndSettle();

    expect(api.ultimoRecibidoPor, 'Ana Pérez');
    expect(api.ultimosRecibidos, <String, int>{'CEM-42': 48000});
    expect(find.textContaining('Recepción REC-1 registrada'), findsOneWidget);
    expect(find.text('Recibida'), findsOneWidget);
  });

  testWidgets('detalle exige cierre parcial explícito si falta recibir', (
    tester,
  ) async {
    final api = FakeOtApi(
      ordenes: <OrdenTrabajo>[
        _ot(estado: EstadoOrden.recibida, asignada: 48000, recibida: 18000),
      ],
      recepciones: <Recepcion>[_recepcion(recibido: 18000)],
    );
    await pump(
      tester,
      OrdenDetalleScreen(api: api, inventario: inventario, ordenId: 'OT-1'),
    );

    await tester.tap(find.byKey(const Key('ot-cerrar')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Quedan 30.000'), findsOneWidget);

    await tester.tap(find.byKey(const Key('cierre-parcial')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('cierre-confirmar')));
    await tester.pumpAndSettle();

    expect(api.ultimoParcial, isTrue);
    expect(find.text('Cierre parcial'), findsOneWidget);
  });

  testWidgets('detalle guarda la recepción en la cola si no hay red', (
    tester,
  ) async {
    final outbox = OutboxSync(
      outbox: Outbox(storage: MemoryOutboxStorage()),
      api: FakePostApi(),
    );
    final api = FakeOtApi(ordenes: <OrdenTrabajo>[_ot(asignada: 48000)])
      ..falloRecepcion = const ApiException(
        statusCode: 0,
        code: 'network',
        message: 'sin red',
      );
    await pump(
      tester,
      OrdenDetalleScreen(
        api: api,
        inventario: inventario,
        ordenId: 'OT-1',
        outbox: outbox,
      ),
    );

    await tester.tap(find.byKey(const Key('ot-recepcion')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('recepcion-por')), 'Ana Pérez');
    await tester.tap(find.text('Recibir todo'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('recepcion-confirmar')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Sin conexión'), findsOneWidget);
    expect(outbox.pendientes, 1);
    final entrada = outbox.entradas.single;
    expect(entrada.kind, OutboxKind.recepcion);
    final payload = jsonDecode(entrada.payload) as Map<String, dynamic>;
    expect(payload['ordenId'], 'OT-1');
    expect(payload['recibidoPor'], 'Ana Pérez');
    expect((payload['items']! as List).single['sku'], 'CEM-42');
  });

  testWidgets('muestra los envíos pendientes y los reintenta', (tester) async {
    final postApi = FakePostApi();
    final outbox = OutboxSync(
      outbox: Outbox(storage: MemoryOutboxStorage()),
      api: postApi,
    );
    await outbox.encolarRecepcion(<String, Object?>{
      'id': 'REC-9',
      'ordenId': 'OT-1',
      'brigadaId': 'BRG-01',
      'recibidoPor': 'Ana',
      'recibidoEn': '2026-01-02T09:00:00Z',
      'items': <Object?>[
        <String, Object?>{'sku': 'CEM-42', 'recibidoMilli': 48000},
      ],
    });
    final api = FakeOtApi(ordenes: <OrdenTrabajo>[_ot()]);
    await pump(
      tester,
      OrdenesScreen(api: api, inventario: inventario, outbox: outbox),
    );

    expect(find.byKey(const Key('ordenes-pendientes')), findsOneWidget);
    expect(find.textContaining('1 envío pendiente'), findsOneWidget);

    await tester.tap(find.byKey(const Key('ordenes-reintentar')));
    await tester.pumpAndSettle();

    expect(postApi.paths, <String>['/api/recepcion']);
    expect(outbox.pendientes, 0);
    expect(find.byKey(const Key('ordenes-pendientes')), findsNothing);
  });
}

OrdenTrabajo _ot({
  String id = 'OT-1',
  EstadoOrden estado = EstadoOrden.ordenCreada,
  int asignada = 0,
  int recibida = 0,
}) {
  return OrdenTrabajo(
    id: id,
    folio: 'OT-2026-000001',
    brigadaId: 'BRG-01',
    solicitudId: 'SOL-1',
    descripcion: 'Trabajo de prueba',
    estado: estado,
    creadaEn: DateTime.utc(2026, 1, 1, 9),
    hash: 'a' * 64,
    items: <OtItem>[
      OtItem(
        sku: 'CEM-42',
        nombre: 'Cemento gris',
        unidad: 'SACO',
        cantidadMilli: 48000,
        asignadaMilli: asignada,
        recibidaMilli: recibida,
      ),
    ],
  );
}

Recepcion _recepcion({int recibido = 18000}) => Recepcion(
  id: 'REC-1',
  ordenId: 'OT-1',
  solicitudId: 'SOL-1',
  brigadaId: 'BRG-01',
  recibidoPor: 'Ana Pérez',
  recibidoEn: DateTime.utc(2026, 1, 2, 9),
  items: <RecepcionItem>[
    RecepcionItem(
      sku: 'CEM-42',
      nombre: 'Cemento gris',
      unidad: 'SACO',
      cantidadMilli: 48000,
      recibidoMilli: recibido,
    ),
  ],
);

int _min(int a, int b) => a < b ? a : b;

/// Inventario sin red para los widget tests.
class FakeInventarioRepository extends InventarioRepository {
  FakeInventarioRepository()
    : super(AlmacenClient(ApiService(baseUrl: 'http://test')));

  @override
  List<InventarioItem> get items => const <InventarioItem>[];

  @override
  Future<List<InventarioItem>> load({String? query}) async => items;
}

class FakeOtApi extends OtApi {
  FakeOtApi({required List<OrdenTrabajo> ordenes, List<Recepcion>? recepciones})
    : ordenes = List<OrdenTrabajo>.of(ordenes),
      recepcionesGuardadas = List<Recepcion>.of(
        recepciones ?? const <Recepcion>[],
      ),
      super(ApiService(baseUrl: 'http://test'));

  List<OrdenTrabajo> ordenes;
  List<Recepcion> recepcionesGuardadas;
  int asignarLlamadas = 0;
  int crearLlamadas = 0;
  String? ultimaSolicitudId;
  String? ultimoRecibidoPor;
  Map<String, int>? ultimosRecibidos;
  bool? ultimoParcial;
  ApiException? falloRecepcion;

  @override
  Future<List<OrdenTrabajo>> listar({
    String? estado,
    String? brigadaId,
  }) async => List<OrdenTrabajo>.of(ordenes);

  @override
  Future<OrdenTrabajo> obtener(String id) async =>
      ordenes.firstWhere((orden) => orden.id == id);

  @override
  Future<SolicitudMaterial> obtenerSolicitud(String id) async =>
      SolicitudMaterial(
        id: id,
        brigadaId: 'BRG-01',
        items: const <SolicitudItem>[
          SolicitudItem(sku: 'CEM-42', cantidadMilli: 48000),
        ],
        creadaEn: DateTime.utc(2026, 1, 1),
      );

  @override
  Future<OrdenTrabajo> crearDesdeSolicitud(
    SolicitudMaterial solicitud,
    List<InventarioItem> inventario,
  ) async {
    crearLlamadas++;
    ultimaSolicitudId = solicitud.id;
    final nueva = _ot();
    ordenes = <OrdenTrabajo>[...ordenes, nueva];
    return nueva;
  }

  @override
  Future<List<Recepcion>> recepciones(String ordenId) async =>
      recepcionesGuardadas
          .where((recepcion) => recepcion.ordenId == ordenId)
          .toList(growable: false);

  @override
  Future<AsignacionApiResultado> asignar({
    required OrdenTrabajo orden,
    required List<InventarioItem> inventario,
  }) async {
    asignarLlamadas++;
    final items = <OtItem>[
      for (final item in orden.items)
        item.copyWith(asignadaMilli: item.cantidadMilli),
    ];
    final actualizada = orden.copyWith(
      estado: EstadoOrden.asignacionEnviada,
      items: items,
    );
    ordenes = <OrdenTrabajo>[
      for (final o in ordenes) o.id == orden.id ? actualizada : o,
    ];
    return AsignacionApiResultado(
      asignacion: Asignacion(
        id: 'ASG-1',
        ordenId: orden.id,
        brigadaId: orden.brigadaId,
        estado: EstadoAsignacion.enviada,
        items: <AsignacionItem>[
          AsignacionItem(
            sku: 'CEM-42',
            nombre: 'Cemento gris',
            unidad: 'SACO',
            cantidadMilli: 48000,
            asignadaMilli: 48000,
          ),
        ],
        actualizadaEn: DateTime.utc(2026, 1, 2),
      ),
      conciliacion: const <ConciliacionResultado>[
        ConciliacionResultado(
          itemSku: 'CEM-42',
          solicitadoMilli: 48000,
          disponibleMilli: 48000,
          asignadoMilli: 48000,
          pendienteMilli: 0,
          resultado: ResultadoConciliacion.completo,
        ),
      ],
    );
  }

  @override
  Future<Recepcion> enviarRecepcion(Map<String, Object?> payload) async {
    final fallo = falloRecepcion;
    if (fallo != null) throw fallo;
    final orden = ordenes.firstWhere((o) => o.id == payload['ordenId']);
    final items = (payload['items']! as List).cast<Map<dynamic, dynamic>>();
    final recibidos = <String, int>{
      for (final item in items)
        item['sku']! as String: item['recibidoMilli']! as int,
    };
    return registrarRecepcion(
      orden: orden,
      recibidoPor: payload['recibidoPor']! as String,
      recibidos: recibidos,
    );
  }

  @override
  Future<Recepcion> registrarRecepcion({
    required OrdenTrabajo orden,
    required String recibidoPor,
    required Map<String, int> recibidos,
  }) async {
    ultimoRecibidoPor = recibidoPor;
    ultimosRecibidos = Map<String, int>.of(recibidos);
    final items = <OtItem>[
      for (final item in orden.items)
        item.copyWith(
          recibidaMilli: _min(
            item.cantidadMilli,
            item.recibidaMilli + (recibidos[item.sku] ?? 0),
          ),
        ),
    ];
    final actualizada = orden.copyWith(
      estado: EstadoOrden.recibida,
      items: items,
    );
    ordenes = <OrdenTrabajo>[
      for (final o in ordenes) o.id == orden.id ? actualizada : o,
    ];
    final recepcion = Recepcion(
      id: 'REC-1',
      ordenId: orden.id,
      solicitudId: orden.solicitudId,
      brigadaId: orden.brigadaId,
      recibidoPor: recibidoPor,
      recibidoEn: DateTime.utc(2026, 1, 2, 9),
      items: <RecepcionItem>[
        for (final item in orden.items)
          RecepcionItem(
            sku: item.sku,
            nombre: item.nombre,
            unidad: item.unidad,
            cantidadMilli: item.cantidadMilli,
            recibidoMilli: recibidos[item.sku] ?? 0,
          ),
      ],
    );
    recepcionesGuardadas = <Recepcion>[...recepcionesGuardadas, recepcion];
    return recepcion;
  }

  @override
  Future<Cierre> cerrar({
    required OrdenTrabajo orden,
    required String recepcionId,
    String cerradoPor = '',
    bool parcialExplicito = false,
  }) async {
    ultimoParcial = parcialExplicito;
    final estado = parcialExplicito ? EstadoOrden.parcial : EstadoOrden.cerrada;
    ordenes = <OrdenTrabajo>[
      for (final o in ordenes)
        o.id == orden.id ? o.copyWith(estado: estado) : o,
    ];
    return Cierre(
      id: 'CIE-1',
      ordenId: orden.id,
      recepcionId: recepcionId,
      brigadaId: orden.brigadaId,
      estado: parcialExplicito ? EstadoCierre.parcial : EstadoCierre.cerrada,
      cerradaEn: DateTime.utc(2026, 1, 3, 9),
      cerradoPor: cerradoPor,
      totalPendienteMilli: parcialExplicito ? 30000 : 0,
      hash: 'b' * 64,
    );
  }
}

/// API sin red para probar el reenvío de la cola.
class FakePostApi extends ApiService {
  FakePostApi() : super(baseUrl: 'http://test');

  final List<String> paths = <String>[];

  @override
  Future<http.Response> post(
    String path, [
    Object? body,
    Map<String, dynamic>? queryParameters,
  ]) async {
    paths.add(path);
    return http.Response('{}', 200);
  }
}
