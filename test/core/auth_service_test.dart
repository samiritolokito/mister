import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mister/core/api_service.dart';
import 'package:mister/core/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('AuthService.login', () {
    test('guarda token + base_url y captura rol', () async {
      final api = FakeApiService()
        ..jsonBody = jsonEncode(<String, dynamic>{
          'token': 'tok-1',
          'role': 'supervisor',
        });
      final auth = AuthService(api);

      final ok = await auth.login(
        'http://almacen.test:8787/',
        'supervisor',
        'secreta',
      );

      expect(ok, isTrue);
      expect(api.calls, <String>['/api/auth/login']);
      expect(api.bodies.single, <String, dynamic>{
        'username': 'supervisor',
        'password': 'secreta',
        'deviceName': AuthService.defaultDeviceName,
      });
      expect(api.token, 'tok-1');
      expect(api.baseUrl, 'http://almacen.test:8787/');
      expect(auth.isAuthed, isTrue);
      expect(auth.role, 'supervisor');
      expect(auth.hasKnownRole, isTrue);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(ApiService.tokenKey), 'tok-1');
      expect(
        prefs.getString(ApiService.baseUrlKey),
        'http://almacen.test:8787',
      );
    });

    test('no persiste la clave', () async {
      final api = FakeApiService()
        ..jsonBody = jsonEncode(<String, dynamic>{'token': 't'});
      final auth = AuthService(api);

      await auth.login('http://x.test', 'u', 'clave-secreta');

      final prefs = await SharedPreferences.getInstance();
      final dump = prefs
          .getKeys()
          .map((k) => prefs.get(k).toString())
          .join('|');
      expect(dump, isNot(contains('clave-secreta')));
    });

    test(
      'URL vacía → ApiException invalid_url sin llamar al servidor',
      () async {
        final api = FakeApiService();
        final auth = AuthService(api);

        await expectLater(
          auth.login('   ', 'u', 'p'),
          throwsA(
            isA<ApiException>().having((e) => e.code, 'code', 'invalid_url'),
          ),
        );
        expect(api.calls, isEmpty);
        expect(auth.isAuthed, isFalse);
      },
    );

    test('respuesta sin token → ApiException invalid_response', () async {
      final api = FakeApiService()..jsonBody = jsonEncode(<String, dynamic>{});
      final auth = AuthService(api);

      await expectLater(
        auth.login('http://x.test', 'u', 'p'),
        throwsA(
          isA<ApiException>().having((e) => e.code, 'code', 'invalid_response'),
        ),
      );
      expect(auth.isAuthed, isFalse);
      expect(api.token, isNull);
    });

    test('401 del servidor se propaga y no deja sesión', () async {
      final api = FakeApiService()
        ..error = const ApiException(
          statusCode: 401,
          code: 'unauthorized',
          message: 'Credenciales inválidas',
        );
      final auth = AuthService(api);

      await expectLater(
        auth.login('http://x.test', 'u', 'p'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 401)
              .having((e) => e.message, 'message', 'Credenciales inválidas'),
        ),
      );
      expect(auth.isAuthed, isFalse);
      expect(auth.user, isNull);
      expect(auth.role, isNull);
    });

    test('usuario anidado {user:{...}} y roles[]', () async {
      final api = FakeApiService()
        ..jsonBody = jsonEncode(<String, dynamic>{
          'token': 't',
          'user': <String, dynamic>{
            'id': 'u1',
            'username': 'ana',
            'roles': <String>['operador'],
          },
        });
      final auth = AuthService(api);

      await auth.login('http://x.test', 'ana', 'p');

      expect(auth.user?['username'], 'ana');
      expect(auth.role, 'operador');
    });
  });

  group('AuthService.me', () {
    test('GET /api/me acepta {user:{...}}', () async {
      final api = FakeApiService()
        ..jsonBody = jsonEncode(<String, dynamic>{
          'user': <String, dynamic>{'id': 'u1', 'role': 'admin'},
        });
      final auth = AuthService(api);

      final me = await auth.me();

      expect(api.calls.single, '/api/me');
      expect(me['id'], 'u1');
      expect(auth.role, 'admin');
      expect(auth.hasKnownRole, isTrue);
    });

    test('respuesta no JSON → ApiException invalid_response', () async {
      final api = FakeApiService()..jsonBody = 'no-json';
      final auth = AuthService(api);

      await expectLater(
        auth.me(),
        throwsA(
          isA<ApiException>().having((e) => e.code, 'code', 'invalid_response'),
        ),
      );
    });
  });

  group('AuthService.restoreSession', () {
    test('sin token → false', () async {
      final auth = AuthService(FakeApiService());
      expect(await auth.restoreSession(), isFalse);
    });

    test('token válido + /api/me ok → true y rol', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        ApiService.baseUrlKey: 'http://almacen.test:8787',
        ApiService.tokenKey: 'tok-guardado',
      });
      final api = FakeApiService()
        ..jsonBody = jsonEncode(<String, dynamic>{
          'id': 'u1',
          'role': 'supervisor',
        });
      final auth = AuthService(api);

      expect(await auth.restoreSession(), isTrue);
      expect(auth.isAuthed, isTrue);
      expect(auth.role, 'supervisor');
      expect(api.token, 'tok-guardado');
      expect(api.calls, <String>['/api/me']);
    });

    test('401 → limpia sesión y devuelve false', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        ApiService.baseUrlKey: 'http://almacen.test:8787',
        ApiService.tokenKey: 'expirado',
      });
      final api = FakeApiService()
        ..error = const ApiException(statusCode: 401, message: 'expirado');
      final auth = AuthService(api);

      expect(await auth.restoreSession(), isFalse);
      expect(auth.isAuthed, isFalse);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(ApiService.tokenKey), isNull);
      expect(prefs.getString(ApiService.baseUrlKey), isNull);
    });

    test('error de red → conserva token (offline) y devuelve true', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        ApiService.tokenKey: 'tok-offline',
      });
      final api = FakeApiService()
        ..error = const ApiException(
          statusCode: 0,
          code: 'network',
          message: 'Sin conexión',
        );
      final auth = AuthService(api);

      expect(await auth.restoreSession(), isTrue);
      expect(auth.isAuthed, isTrue);
      expect(api.token, 'tok-offline');
    });
  });

  group('AuthService.logout/expire', () {
    test('logout llama POST /api/auth/logout y limpia', () async {
      final api = FakeApiService()
        ..token = 'tok'
        ..baseUrl = 'http://x.test';
      final auth = AuthService(api);

      await auth.logout();

      expect(api.calls, <String>['/api/auth/logout']);
      expect(api.token, isNull);
      expect(api.baseUrl, isNull);
      expect(auth.isAuthed, isFalse);
    });

    test('logout best-effort aunque el servidor falle', () async {
      final api = FakeApiService()
        ..token = 'tok'
        ..error = const ApiException(statusCode: 500, message: 'boom');
      final auth = AuthService(api);

      await auth.logout();

      expect(api.token, isNull);
    });

    test('expire limpia token + base_url sin red', () async {
      final api = FakeApiService()
        ..token = 'tok'
        ..baseUrl = 'http://x.test';
      final auth = AuthService(api);

      await auth.expire();

      expect(api.calls, isEmpty);
      expect(api.token, isNull);
      expect(api.baseUrl, isNull);
      expect(auth.user, isNull);
      expect(auth.role, isNull);
    });
  });
}

/// Fake de [ApiService] sin red: registra llamadas y devuelve [jsonBody].
class FakeApiService extends ApiService {
  FakeApiService() : super(baseUrl: 'http://x.test', token: null);

  final List<String> calls = <String>[];
  final List<Object?> bodies = <Object?>[];
  String jsonBody = '{}';
  ApiException? error;

  @override
  Future<http.Response> post(
    String path, [
    Object? body,
    Map<String, dynamic>? queryParameters,
  ]) async {
    calls.add(path);
    bodies.add(body);
    final err = error;
    if (err != null) throw err;
    return http.Response(jsonBody, 200);
  }

  @override
  Future<http.Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    calls.add(path);
    final err = error;
    if (err != null) throw err;
    return http.Response(jsonBody, 200);
  }
}
