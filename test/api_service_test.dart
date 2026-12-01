// dart:async not needed; provided by flutter_test
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mister/core/api_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Normalización de URL (_u vía peticiones)', () {
    test(
      'quita `/` final de baseUrl y respeta path con `/`, sin duplicar',
      () async {
        http.BaseRequest? captured;
        final client = MockClient((req) async {
          captured = req;
          return http.Response('{}', 200);
        });
        final api = ApiService(
          baseUrl: 'http://localhost:8000/', // `/` final
          client: client,
        );

        await api.get('/api/auth/login'); // path con `/` inicial

        expect(
          captured!.url.toString(),
          'http://localhost:8000/api/auth/login',
        );
        expect(captured!.url.toString(), isNot(contains('//api')));
      },
    );

    test(
      'baseUrl con `/` final + path sin `/` inicial se une con `/`',
      () async {
        http.BaseRequest? captured;
        final client = MockClient((req) async {
          captured = req;
          return http.Response('{}', 200);
        });
        final api = ApiService(baseUrl: 'http://x.test/api/', client: client);

        await api.get('users');

        expect(captured!.url.toString(), 'http://x.test/api/users');
      },
    );

    test('normaliza trim y múltiples `/` final', () async {
      http.BaseRequest? captured;
      final client = MockClient((req) async {
        captured = req;
        return http.Response('{}', 200);
      });
      final api = ApiService(
        baseUrl: '  http://x.test/api///  ',
        client: client,
      );

      await api.get('/users');

      expect(captured!.url.toString(), 'http://x.test/api/users');
    });

    test(
      'soporta queryParameters (y merge con query embebida, sin null)',
      () async {
        http.BaseRequest? captured;
        final client = MockClient((req) async {
          captured = req;
          return http.Response('{}', 200);
        });
        final api = ApiService(baseUrl: 'http://x.test', client: client);

        await api.get(
          '/api/items',
          queryParameters: {
            'page': 2,
            'q': 'hola mundo',
            'skip': null,
            'tag': ['a', 'b'],
          },
        );

        final url = captured!.url;
        expect(url.path, '/api/items');
        expect(url.queryParameters['page'], '2');
        expect(url.queryParameters['q'], 'hola mundo');
        expect(url.queryParameters['skip'], isNull);
        expect(url.queryParametersAll['tag'], ['a', 'b']);
      },
    );

    test('maneja baseUrl vacío sin romper', () async {
      http.BaseRequest? captured;
      final client = MockClient((req) async {
        captured = req;
        return http.Response('{}', 200);
      });
      final api = ApiService(baseUrl: '', client: client);

      await api.get('/api/ping'); // no lanza al construir la URI

      expect(captured!.url.path, '/api/ping');
    });
  });

  group('Headers', () {
    test(
      'Content-Type application/json y Authorization Bearer si hay token',
      () async {
        http.BaseRequest? captured;
        final client = MockClient((req) async {
          captured = req;
          return http.Response('{}', 200);
        });
        final api = ApiService(
          baseUrl: 'http://x.test',
          token: 'abc123',
          client: client,
        );

        await api.post('/api/x', {'a': 1});

        expect(captured!.headers['content-type'], 'application/json');
        expect(captured!.headers['authorization'], 'Bearer abc123');
      },
    );

    test('sin token no envía Authorization', () async {
      http.BaseRequest? captured;
      final client = MockClient((req) async {
        captured = req;
        return http.Response('{}', 200);
      });
      final api = ApiService(baseUrl: 'http://x.test', client: client);

      await api.get('/api/x');

      expect(captured!.headers.containsKey('authorization'), isFalse);
      expect(captured!.headers['content-type'], 'application/json');
    });
  });

  group('Body', () {
    test('post hace JSON encode y no envía body null', () async {
      final bodies = <String>[];
      final methods = <String>[];
      final client = MockClient((req) async {
        methods.add(req.method);
        bodies.add(req.body);
        return http.Response('{}', 200);
      });
      final api = ApiService(baseUrl: 'http://x.test', client: client);

      await api.post('/api/x', {'a': 1, 'b': 'dos'});
      await api.post('/api/x'); // sin body
      await api.put('/api/x', {'c': 3});

      expect(methods, ['POST', 'POST', 'PUT']);
      expect(bodies[0], jsonEncode({'a': 1, 'b': 'dos'}));
      expect(bodies[1], ''); // no envía body null
      expect(bodies[2], jsonEncode({'c': 3}));
    });
  });

  group('ApiException', () {
    test('timeout lanza ApiException (statusCode 0, code timeout)', () async {
      final client = MockClient((req) async {
        await Future<void>.delayed(const Duration(seconds: 5));
        return http.Response('ok', 200);
      });
      final api = ApiService(baseUrl: 'http://x.test', client: client)
        ..timeout = const Duration(milliseconds: 10);

      await expectLater(
        api.get('/api/slow'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 0)
              .having((e) => e.code, 'code', 'timeout'),
        ),
      );
    });

    test('non-2xx lanza ApiException con statusCode', () async {
      final client = MockClient((req) async => http.Response('nope', 500));
      final api = ApiService(baseUrl: 'http://x.test', client: client);

      await expectLater(
        api.get('/api/x'),
        throwsA(
          isA<ApiException>().having((e) => e.statusCode, 'statusCode', 500),
        ),
      );
    });

    test('parsea {code, message, details} del body', () async {
      final client = MockClient(
        (req) async => http.Response(
          jsonEncode({
            'code': 'invalid_credentials',
            'message': 'Credenciales inválidas',
            'details': {'field': 'password'},
          }),
          401,
        ),
      );
      final api = ApiService(baseUrl: 'http://x.test', client: client);

      await expectLater(
        api.post('/api/auth/login', {'u': 'x'}),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 401)
              .having((e) => e.code, 'code', 'invalid_credentials')
              .having((e) => e.message, 'message', 'Credenciales inválidas')
              .having(
                (e) => (e.details as Map)['field'],
                'details.field',
                'password',
              )
              .having((e) => e.body, 'body', isNotNull),
        ),
      );
    });

    test('fromResponse funciona directamente', () {
      final e = ApiException.fromResponse(
        http.Response(
          jsonEncode({'code': 'x', 'message': 'm', 'details': 1}),
          422,
        ),
      );
      expect(e.statusCode, 422);
      expect(e.code, 'x');
      expect(e.message, 'm');
      expect(e.details, 1);
    });

    test('no-2xx en 2xx límite: 199 y 300 lanzan, 200/299 no', () async {
      ApiService apiWith(int code) => ApiService(
        baseUrl: 'http://x.test',
        client: MockClient((req) async => http.Response('{}', code)),
      );

      await expectLater(apiWith(199).get('/x'), throwsA(isA<ApiException>()));
      await expectLater(apiWith(300).get('/x'), throwsA(isA<ApiException>()));
      expect((await apiWith(200).get('/x')).statusCode, 200);
      expect((await apiWith(299).get('/x')).statusCode, 299);
    });
  });

  group('delete', () {
    test('envía DELETE y lanza ApiException en non-2xx', () async {
      http.BaseRequest? captured;
      final client = MockClient((req) async {
        captured = req;
        return http.Response('{}', 200);
      });
      final api = ApiService(baseUrl: 'http://x.test/', client: client);

      final res = await api.delete('/api/items/1');

      expect(res.statusCode, 200);
      expect(captured!.method, 'DELETE');
      expect(captured!.url.toString(), 'http://x.test/api/items/1');

      final failing = ApiService(
        baseUrl: 'http://x.test',
        client: MockClient((req) async => http.Response('{}', 404)),
      );
      await expectLater(
        failing.delete('/api/items/9'),
        throwsA(isA<ApiException>()),
      );
    });
  });

  group('Persistencia', () {
    test(
      'clear() borra token Y base_url en memoria y SharedPreferences',
      () async {
        SharedPreferences.setMockInitialValues({
          'token': 'abc',
          'base_url': 'http://x.test',
        });
        final api = ApiService(baseUrl: 'http://x.test', token: 'abc');
        await api.save(); // asegura claves persistidas

        await api.clear();

        expect(api.token, isNull);
        expect(api.baseUrl, isNull);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('token'), isNull);
        expect(prefs.getString('base_url'), isNull);
        expect(prefs.containsKey('token'), isFalse);
        expect(prefs.containsKey('base_url'), isFalse);
      },
    );

    test('save() no persiste nulls ni strings vacíos', () async {
      SharedPreferences.setMockInitialValues({
        'token': 'old',
        'base_url': 'http://old',
      });
      final api = ApiService(baseUrl: null, token: null);

      await api.save();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('base_url'), isFalse);
      expect(prefs.containsKey('token'), isFalse);
      expect(prefs.getString('base_url'), isNull);
      expect(prefs.getString('token'), isNull);
    });

    test(
      'save() con valores persiste normalizado (sin `/` final, trim)',
      () async {
        final api = ApiService(baseUrl: ' http://x.test/api/ ', token: ' tkn ');
        await api.save();

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('base_url'), 'http://x.test/api');
        expect(prefs.getString('token'), 'tkn');
      },
    );

    test('save() con strings vacíos no persiste nada', () async {
      final api = ApiService(baseUrl: '', token: '   ');
      await api.save();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('base_url'), isFalse);
      expect(prefs.containsKey('token'), isFalse);
    });

    test('load() restaura base_url y token', () async {
      SharedPreferences.setMockInitialValues({
        'base_url': 'http://x.test',
        'token': 'zzz',
      });
      final api = ApiService();
      await api.load();
      expect(api.baseUrl, 'http://x.test');
      expect(api.token, 'zzz');
    });
  });

  group('postLogout', () {
    test('POST /api/auth/logout con bearer y luego clear()', () async {
      SharedPreferences.setMockInitialValues({});
      http.BaseRequest? captured;
      final client = MockClient((req) async {
        captured = req;
        return http.Response('{}', 200);
      });
      final api = ApiService(
        baseUrl: 'http://x.test/',
        token: 'abc',
        client: client,
      );
      await api.save();

      await api.postLogout();

      expect(captured!.method, 'POST');
      expect(captured!.url.toString(), 'http://x.test/api/auth/logout');
      expect(captured!.headers['authorization'], 'Bearer abc');
      expect(api.token, isNull);
      expect(api.baseUrl, isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('token'), isFalse);
      expect(prefs.containsKey('base_url'), isFalse);
    });

    test('postLogout es best-effort y limpia aunque el POST falle', () async {
      final client = MockClient((req) async => http.Response('err', 500));
      final api = ApiService(
        baseUrl: 'http://x.test',
        token: 'abc',
        client: client,
      );

      await api.postLogout(); // no rompe

      expect(api.token, isNull);
      expect(api.baseUrl, isNull);
    });
  });
}
