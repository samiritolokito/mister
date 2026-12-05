import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:mister/core/api_service.dart';
import 'package:mister/core/ot_api.dart';
import 'package:mister/models/inventario_item.dart';
import 'package:mister/models/orden_trabajo.dart';
import 'package:mister/models/ot_item.dart';
import 'package:mister/models/solicitud_item.dart';
import 'package:mister/models/solicitud_material.dart';

void main() {
  late FakeApi api;
  late OtApi ot;

  setUp(() {
    api = FakeApi();
    ot = OtApi(api);
  });

  test(
    'crearDesdeSolicitud concilia read-only y envía solo disponible',
    () async {
      api.responses['POST /api/ot'] = http.Response(
        jsonEncode(<String, Object?>{
          'id': 'OT-1',
          'folio': 'OT-2026-000001',
          'brigadaId': 'BRG-01',
          'solicitudId': 'SOL-1',
          'estado': 'orden_creada',
          'creadaEn': '2026-01-01T09:00:00Z',
          'hash': 'a' * 64,
          'items': <Object?>[
            <String, Object?>{
              'sku': 'CEM-42',
              'cantidadMilli': 48000,
              'asignadaMilli': 18000,
            },
          ],
        }),
        201,
      );

      final solicitud = SolicitudMaterial(
        id: 'SOL-1',
        brigadaId: 'BRG-01',
        items: const <SolicitudItem>[
          SolicitudItem(sku: 'CEM-42', cantidadMilli: 48000),
        ],
        creadaEn: DateTime.utc(2026, 1, 1),
      );
      final inventario = <InventarioItem>[
        const InventarioItem(
          sku: 'CEM-42',
          isActive: true,
          availableMilli: 18000,
        ),
      ];

      final orden = await ot.crearDesdeSolicitud(solicitud, inventario);

      expect(orden.folio, 'OT-2026-000001');
      final body = api.requests.single.body! as Map<String, Object?>;
      expect(body['brigadaId'], 'BRG-01');
      expect(body['solicitudId'], 'SOL-1');
      expect(body['estado'], 'orden_creada');
      final items = body['items']! as List<Object?>;
      expect((items.first as Map)['asignadaMilli'], 18000);
    },
  );

  test('asignar envía lo acumulado y reporta pendiente', () async {
    api.responses['POST /api/asignaciones'] = http.Response(
      jsonEncode(<String, Object?>{
        'id': 'ASG-1',
        'ordenId': 'OT-1',
        'brigadaId': 'BRG-01',
        'estado': 'enviada',
        'actualizadaEn': '2026-01-02T09:00:00Z',
        'items': <Object?>[
          <String, Object?>{
            'sku': 'CEM-42',
            'cantidadMilli': 48000,
            'asignadaMilli': 28000,
          },
        ],
      }),
      201,
    );

    final orden = OrdenTrabajo(
      id: 'OT-1',
      folio: 'OT-2026-000001',
      brigadaId: 'BRG-01',
      estado: EstadoOrden.ordenCreada,
      creadaEn: DateTime.utc(2026, 1, 1),
      items: const <OtItem>[
        OtItem(sku: 'CEM-42', cantidadMilli: 48000, asignadaMilli: 10000),
      ],
    );
    final inventario = <InventarioItem>[
      const InventarioItem(
        sku: 'CEM-42',
        isActive: true,
        availableMilli: 18000,
      ),
    ];

    final resultado = await ot.asignar(orden: orden, inventario: inventario);

    expect(resultado.totalAsignadoMilli, 18000);
    expect(resultado.totalPendienteMilli, 20000);
    final body = api.requests.single.body! as Map<String, Object?>;
    final item = (body['items']! as List).first as Map<String, Object?>;
    expect(item['asignadaMilli'], 28000);
    expect(body['estado'], 'enviada');
  });

  test(
    'recepción solo envía líneas con cantidad y cierre viaja explícito',
    () async {
      api.responses['POST /api/recepcion'] = http.Response(
        jsonEncode(<String, Object?>{
          'id': 'REC-1',
          'ordenId': 'OT-1',
          'brigadaId': 'BRG-01',
          'recibidoPor': 'Ana',
          'recibidoEn': '2026-01-02T09:00:00Z',
          'items': <Object?>[],
        }),
        201,
      );
      api.responses['POST /api/cierre'] = http.Response(
        jsonEncode(<String, Object?>{
          'id': 'CIE-1',
          'ordenId': 'OT-1',
          'recepcionId': 'REC-1',
          'brigadaId': 'BRG-01',
          'estado': 'PARCIAL',
          'cerradaEn': '2026-01-03T09:00:00Z',
          'totalPendienteMilli': 30000,
          'hash': 'b' * 64,
        }),
        201,
      );

      final orden = OrdenTrabajo(
        id: 'OT-1',
        folio: 'OT-2026-000001',
        brigadaId: 'BRG-01',
        estado: EstadoOrden.asignacionEnviada,
        creadaEn: DateTime.utc(2026, 1, 1),
        items: const <OtItem>[
          OtItem(sku: 'CEM-42', cantidadMilli: 48000, asignadaMilli: 48000),
          OtItem(sku: 'YES-1', cantidadMilli: 1000, asignadaMilli: 1000),
        ],
      );

      await ot.registrarRecepcion(
        orden: orden,
        recibidoPor: 'Ana',
        recibidos: <String, int>{'CEM-42': 18000},
      );
      final recepcion = api.requests.first.body! as Map<String, Object?>;
      expect((recepcion['items']! as List), hasLength(1));

      await ot.cerrar(
        orden: orden,
        recepcionId: 'REC-1',
        parcialExplicito: true,
      );
      final cierre = api.requests.last.body! as Map<String, Object?>;
      expect(cierre['parcialExplicito'], isTrue);
    },
  );
}

class Peticion {
  Peticion(this.method, this.path, this.body);

  final String method;
  final String path;
  final Object? body;
}

class FakeApi extends ApiService {
  FakeApi() : super(baseUrl: 'http://test');

  final List<Peticion> requests = <Peticion>[];
  final Map<String, http.Response> responses = <String, http.Response>{};

  @override
  Future<http.Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    requests.add(Peticion('GET', path, queryParameters));
    return responses['GET $path'] ??
        (throw StateError('Sin respuesta para GET $path'));
  }

  @override
  Future<http.Response> post(
    String path, [
    Object? body,
    Map<String, dynamic>? queryParameters,
  ]) async {
    requests.add(Peticion('POST', path, body));
    return responses['POST $path'] ??
        (throw StateError('Sin respuesta para POST $path'));
  }
}
