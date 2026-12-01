import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mister/core/almacen_client.dart';
import 'package:mister/core/api_service.dart';
import 'package:mister/models/brigada.dart';

void main() {
  test('stock parsea, fija syncEn UTC, orden estable y envía query', () async {
    final api = FakeApiService()
      ..jsonBody = jsonEncode(<dynamic>[
        <String, dynamic>{
          'productId': 'p1',
          'sku': 'SKU-1',
          'name': 'Tornillo',
          'unitCode': 'ud',
          'minStockMilli': 1000,
          'isActive': true,
          'onHandMilli': 5000,
          'reservedMilli': 1000,
          'availableMilli': 4000,
          'baseCostCents': 25,
          'syncEn': '2020-01-01T00:00:00Z',
        },
        <String, dynamic>{
          'productId': 'p2',
          'sku': 'SKU-2',
          'name': 'Tuerca',
          'unitCode': 'ud',
          'onHandMilli': 2000,
          'availableMilli': 2000,
        },
      ]);
    final client = AlmacenClient(api);

    final before = DateTime.now().toUtc();
    final items = await client.stock(query: 'tornillo');
    final after = DateTime.now().toUtc();

    expect(api.calls.single, '/api/inventory/stock');
    expect(api.queryCalls.single!['query'], 'tornillo');

    expect(items.length, 2);
    expect(items[0].productId, 'p1');
    expect(items[0].sku, 'SKU-1');
    expect(items[0].name, 'Tornillo');
    expect(items[0].unitCode, 'ud');
    expect(items[0].minStockMilli, 1000);
    expect(items[0].isActive, isTrue);
    expect(items[0].onHandMilli, 5000);
    expect(items[0].reservedMilli, 1000);
    expect(items[0].availableMilli, 4000);
    expect(items[0].baseCostCents, 25);
    expect(items[1].productId, 'p2'); // orden estable

    final syncEn = items[0].syncEn;
    expect(syncEn, isNotNull);
    expect(syncEn!.isUtc, isTrue);
    expect(
      syncEn.millisecondsSinceEpoch,
      greaterThanOrEqualTo(before.millisecondsSinceEpoch),
    );
    expect(
      syncEn.millisecondsSinceEpoch,
      lessThanOrEqualTo(after.millisecondsSinceEpoch),
    );
    expect(syncEn, isNot(equals(DateTime.utc(2020, 1, 1))));
    expect(items[1].syncEn!.isUtc, isTrue);
  });

  test('stock maneja lista directa, {items:[]} y {stock:[]}', () async {
    final api = FakeApiService();
    final client = AlmacenClient(api);

    api.jsonBody = jsonEncode(<String, dynamic>{
      'items': <dynamic>[
        <String, dynamic>{'productId': 'p-items', 'name': 'Items'},
      ],
    });
    expect((await client.stock()).single.productId, 'p-items');

    api.jsonBody = jsonEncode(<String, dynamic>{
      'stock': <dynamic>[
        <String, dynamic>{'productId': 'p-stock', 'name': 'Stock'},
      ],
    });
    expect((await client.stock()).single.productId, 'p-stock');

    api.jsonBody = jsonEncode(<dynamic>[
      <String, dynamic>{'productId': 'p-direct', 'name': 'Directo'},
    ]);
    expect((await client.stock()).single.productId, 'p-direct');
  });

  test('brigades parsea, origen=almacen y almacenId=id', () async {
    final api = FakeApiService()
      ..jsonBody = jsonEncode(<dynamic>[
        <String, dynamic>{
          'id': 'b1',
          'name': 'Brigada 1',
          'supervisorName': 'Ana',
          'phone': '123',
          'notes': 'nota',
          'isActive': true,
          'createdAt': '2024-01-01T00:00:00Z',
        },
        <String, dynamic>{'id': 'b2', 'nombre': 'Brigada 2', 'activa': false},
      ]);
    final client = AlmacenClient(api);

    final brigades = await client.brigades();

    expect(api.calls.single, '/api/brigades');
    expect(brigades.length, 2);

    expect(brigades[0].id, 'b1');
    expect(brigades[0].name, 'Brigada 1');
    expect(brigades[0].supervisorName, 'Ana');
    expect(brigades[0].origen, Brigada.origenAlmacen);
    expect(brigades[0].origen, 'almacen');
    expect(brigades[0].almacenId, 'b1');
    expect(brigades[0].esDeAlmacen, isTrue);
    expect(brigades[0].esDeMister, isFalse);

    expect(brigades[1].id, 'b2');
    expect(brigades[1].name, 'Brigada 2');
    expect(brigades[1].isActive, isFalse);
    expect(brigades[1].origen, 'almacen');
    expect(brigades[1].almacenId, 'b2');
  });

  test('movements envía params productId/from/to/limit', () async {
    final api = FakeApiService()
      ..jsonBody = jsonEncode(<dynamic>[
        <String, dynamic>{'id': 'm1', 'productId': 'p1', 'quantityMilli': 100},
      ]);
    final client = AlmacenClient(api);

    final from = DateTime.utc(2024, 1, 1, 12);
    final to = DateTime.utc(2024, 1, 2, 12);

    final movements = await client.movements(
      productId: 'p1',
      from: from,
      to: to,
      limit: 10,
    );

    expect(api.calls.single, '/api/inventory/movements');
    final query = api.queryCalls.single!;
    expect(query['productId'], 'p1');
    expect(query['from'], from.toUtc().toIso8601String());
    expect(query['to'], to.toUtc().toIso8601String());
    expect(query['limit'], 10);

    expect(movements.length, 1);
    expect(movements.single['id'], 'm1');
    expect(movements.single['productId'], 'p1');
  });

  test('movements omite params null', () async {
    final api = FakeApiService()..jsonBody = '[]';
    final client = AlmacenClient(api);

    await client.movements();

    final query = api.queryCalls.single!;
    expect(query.containsKey('productId'), isFalse);
    expect(query.containsKey('from'), isFalse);
    expect(query.containsKey('to'), isFalse);
    expect(query.containsKey('limit'), isFalse);
  });

  test('dashboard GET /api/dashboard', () async {
    final api = FakeApiService()
      ..jsonBody = jsonEncode(<String, dynamic>{'title': 'Dash', 'total': 3});
    final client = AlmacenClient(api);

    final dashboard = await client.dashboard();

    expect(api.calls.single, '/api/dashboard');
    expect(dashboard['title'], 'Dash');
    expect(dashboard['total'], 3);
  });

  test('health GET /api/health → ok', () async {
    final api = FakeApiService()
      ..jsonBody = jsonEncode(<String, dynamic>{'ok': true});
    final client = AlmacenClient(api);

    expect(await client.health(), isTrue);
    expect(api.calls.single, '/api/health');

    api.jsonBody = jsonEncode(<String, dynamic>{'ok': false});
    expect(await client.health(), isFalse);
  });

  test('me GET /api/me', () async {
    final api = FakeApiService()
      ..jsonBody = jsonEncode(<String, dynamic>{
        'id': 'u1',
        'role': 'supervisor',
      });
    final client = AlmacenClient(api);

    final me = await client.me();

    expect(api.calls.single, '/api/me');
    expect(me['id'], 'u1');
    expect(me['role'], 'supervisor');
  });

  test('supervisorRole', () {
    expect(AlmacenClient(FakeApiService()).supervisorRole, 'supervisor');
  });

  test('propaga ApiException sin envolver', () async {
    final api = FakeApiService()
      ..error = const ApiException(statusCode: 500, message: 'boom');
    final client = AlmacenClient(api);

    await expectLater(
      client.stock(),
      throwsA(
        isA<ApiException>()
            .having((e) => e.statusCode, 'statusCode', 500)
            .having((e) => e.message, 'message', 'boom'),
      ),
    );
  });

  test(
    'propaga ApiException también en movements/brigades/dashboard/health/me',
    () async {
      final api = FakeApiService()
        ..error = const ApiException(statusCode: 401, message: 'nope');
      final client = AlmacenClient(api);

      await expectLater(client.movements(), throwsA(isA<ApiException>()));
      await expectLater(client.brigades(), throwsA(isA<ApiException>()));
      await expectLater(client.dashboard(), throwsA(isA<ApiException>()));
      await expectLater(client.health(), throwsA(isA<ApiException>()));
      await expectLater(client.me(), throwsA(isA<ApiException>()));
    },
  );

  group('renovación de token (401)', () {
    test('loginSupervisor con credenciales explícitas guarda token', () async {
      final api = RenewingFakeApiService();
      final client = AlmacenClient(api);

      await client.loginSupervisor(
        credentials: const AlmacenCredentials(
          username: 'mister',
          password: 'p',
        ),
      );

      expect(api.posts, <String>['/api/auth/login']);
      expect(api.token, 'nuevo');
      expect(api.lastLoginBody?['username'], 'mister');
      expect(api.lastLoginBody?['deviceName'], 'Mister');
    });

    test('sin credenciales → no_credentials', () async {
      final client = AlmacenClient(RenewingFakeApiService());
      expect(client.canRenew, isFalse);

      await expectLater(
        client.loginSupervisor(),
        throwsA(
          isA<ApiException>().having((e) => e.code, 'code', 'no_credentials'),
        ),
      );
    });

    test('401 → renueva vía provider y reintenta una sola vez', () async {
      final api = RenewingFakeApiService();
      var provided = 0;
      final client = AlmacenClient(
        api,
        credentialsProvider: () async {
          provided++;
          return const AlmacenCredentials(username: 'mister', password: 'p');
        },
      );

      final items = await client.stock();

      expect(provided, 1);
      expect(api.posts, <String>['/api/auth/login']);
      expect(api.token, 'nuevo');
      expect(api.getCalls, 2);
      expect(items.single.productId, 'p1');
    });

    test('401 sin provider → propaga el 401 y no reintenta', () async {
      final api = RenewingFakeApiService();
      final client = AlmacenClient(api);

      await expectLater(
        client.stock(),
        throwsA(
          isA<ApiException>().having((e) => e.statusCode, 'statusCode', 401),
        ),
      );
      expect(api.getCalls, 1);
      expect(api.posts, isEmpty);
    });

    test('si la renovación falla → propaga el 401 original', () async {
      final api = RenewingFakeApiService(failLogin: true);
      final client = AlmacenClient(
        api,
        credentialsProvider: () async =>
            const AlmacenCredentials(username: 'mister', password: 'mala'),
      );

      await expectLater(
        client.stock(),
        throwsA(
          isA<ApiException>().having((e) => e.statusCode, 'statusCode', 401),
        ),
      );
      expect(api.getCalls, 1);
      expect(api.posts, <String>['/api/auth/login']);
    });

    test('renovaciones concurrentes se serializan en un solo login', () async {
      final api = RenewingFakeApiService();
      var provided = 0;
      final client = AlmacenClient(
        api,
        credentialsProvider: () async {
          provided++;
          await Future<void>.delayed(Duration.zero);
          return const AlmacenCredentials(username: 'mister', password: 'p');
        },
      );

      final results = await Future.wait(<Future<List<Object>>>[
        client.stock(),
        client.movements(),
      ]);

      expect(results.length, 2);
      expect(provided, 1);
      expect(api.posts, <String>['/api/auth/login']);
      expect(api.token, 'nuevo');
    });
  });
}

/// Fake que responde 401 mientras el token sea `viejo` y renueva en login.
class RenewingFakeApiService extends ApiService {
  RenewingFakeApiService({this.failLogin = false})
    : super(baseUrl: 'http://almacen.test:8787', token: 'viejo');

  final bool failLogin;
  final List<String> posts = <String>[];
  int getCalls = 0;
  Map<String, dynamic>? lastLoginBody;

  @override
  Future<void> save() async {
    // Sin persistencia real en el test.
  }

  @override
  Future<http.Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    getCalls++;
    if (token == 'viejo') {
      throw const ApiException(
        statusCode: 401,
        code: 'unauthorized',
        message: 'Token expirado',
      );
    }
    if (path == '/api/inventory/movements') {
      return http.Response(
        jsonEncode(<dynamic>[
          {'id': 'm1'},
        ]),
        200,
      );
    }
    return http.Response(
      jsonEncode(<dynamic>[
        <String, dynamic>{'productId': 'p1', 'sku': 'SKU-1'},
      ]),
      200,
    );
  }

  @override
  Future<http.Response> post(
    String path, [
    Object? body,
    Map<String, dynamic>? queryParameters,
  ]) async {
    posts.add(path);
    lastLoginBody = body is Map
        ? body.map((k, v) => MapEntry(k.toString(), v))
        : null;
    if (failLogin) {
      throw const ApiException(statusCode: 500, message: 'login roto');
    }
    return http.Response(jsonEncode(<String, dynamic>{'token': 'nuevo'}), 200);
  }
}

class FakeApiService extends ApiService {
  FakeApiService()
    : super(baseUrl: 'http://almacen.test:8787', token: 'supervisor');

  final List<String> calls = <String>[];
  final List<Map<String, dynamic>?> queryCalls = <Map<String, dynamic>?>[];
  String jsonBody = '{}';
  ApiException? error;

  @override
  Future<http.Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    calls.add(path);
    queryCalls.add(
      queryParameters == null
          ? null
          : Map<String, dynamic>.from(queryParameters),
    );

    final err = error;
    if (err != null) throw err;

    return http.Response(jsonBody, 200);
  }
}
