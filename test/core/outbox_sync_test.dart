import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:mister/core/api_service.dart';
import 'package:mister/core/hashing.dart';
import 'package:mister/core/outbox.dart';
import 'package:mister/core/outbox_sync.dart';
import 'package:mister/models/solicitud_item.dart';
import 'package:mister/models/solicitud_material.dart';

void main() {
  late Outbox outbox;
  late FakeApiService api;
  late OutboxSync sync;

  setUp(() {
    outbox = Outbox(storage: MemoryOutboxStorage());
    api = FakeApiService();
    sync = OutboxSync(outbox: outbox, api: api);
  });

  test(
    'encolarSolicitud conserva el JSON, su hash y se envía a su ruta',
    () async {
      final solicitud = _solicitud();
      final agregada = await sync.encolarSolicitud(solicitud);

      expect(agregada, isTrue);
      expect(sync.pendientes, 1);
      final entrada = sync.entradas.single;
      expect(entrada.kind, OutboxKind.solicitud);
      expect(entrada.id, 'SOL-1');
      expect(entrada.hash, sha256Text(entrada.payload));
      expect(entrada.payload, jsonEncode(solicitud.toJson()));

      final resultado = await sync.flush();

      expect(resultado.enviadas, 1);
      expect(resultado.completo, isTrue);
      expect(sync.pendientes, 0);
      expect(api.posts.single.path, '/api/solicitudes');
      final enviado = api.posts.single.body! as Map<String, dynamic>;
      expect(enviado['id'], 'SOL-1');
      expect(enviado['brigadaId'], 'BRG-01');
      expect((enviado['items']! as List).single['cantidadMilli'], 48000);
    },
  );

  test('encolarRecepcion se envía a /api/recepcion con el mismo id', () async {
    final payload = <String, Object?>{
      'id': 'REC-1',
      'ordenId': 'OT-1',
      'brigadaId': 'BRG-01',
      'recibidoPor': 'Ana',
      'recibidoEn': '2026-01-02T09:00:00Z',
      'items': <Object?>[
        <String, Object?>{'sku': 'CEM-42', 'recibidoMilli': 48000},
      ],
    };

    expect(await sync.encolarRecepcion(payload), isTrue);
    expect(await sync.encolarRecepcion(payload), isFalse);
    expect(sync.pendientes, 1);

    final resultado = await sync.flush();

    expect(resultado.enviadas, 1);
    expect(api.posts.single.path, '/api/recepcion');
    expect((api.posts.single.body! as Map)['id'], 'REC-1');
  });

  test('un fallo conserva la entrada, cuenta el intento y no lanza', () async {
    await sync.encolarRecepcion(<String, Object?>{'id': 'REC-2'});
    api.fallar = true;

    final fallo = await sync.flush();

    expect(fallo.enviadas, 0);
    expect(fallo.pendientes, 1);
    expect(fallo.huboFallo, isTrue);
    expect(fallo.deteneEn!.intentos, 1);
    expect(fallo.deteneEn!.ultimoError, contains('sin red'));
    expect(sync.pendientes, 1);
    expect(api.posts, isEmpty);

    api.fallar = false;
    final exito = await sync.flush();

    expect(exito.completo, isTrue);
    expect(sync.pendientes, 0);
    expect(api.posts.single.path, '/api/recepcion');
  });

  test('descartar quita una entrada y notifica', () async {
    await sync.encolarRecepcion(<String, Object?>{'id': 'REC-3'});
    var notificaciones = 0;
    sync.addListener(() => notificaciones++);

    final quitada = await sync.descartar(sync.entradas.single);

    expect(quitada, isTrue);
    expect(sync.pendientes, 0);
    expect(notificaciones, greaterThan(0));
  });
}

SolicitudMaterial _solicitud() => SolicitudMaterial(
  id: 'SOL-1',
  brigadaId: 'BRG-01',
  origen: OrigenSolicitud.archivo,
  items: const <SolicitudItem>[
    SolicitudItem(
      sku: 'CEM-42',
      nombre: 'Cemento gris',
      unidad: 'SACO',
      cantidadMilli: 48000,
    ),
  ],
  creadaEn: DateTime.utc(2026, 1, 1),
  hash: 'a' * 64,
);

class FakeApiService extends ApiService {
  FakeApiService() : super(baseUrl: 'http://test');

  final List<({String path, Object? body})> posts =
      <({String path, Object? body})>[];
  bool fallar = false;

  @override
  Future<http.Response> post(
    String path, [
    Object? body,
    Map<String, dynamic>? queryParameters,
  ]) async {
    if (fallar) {
      throw const ApiException(
        statusCode: 0,
        code: 'network',
        message: 'sin red',
      );
    }
    posts.add((path: path, body: body));
    return http.Response('{}', 200);
  }
}
