import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mister/core/api_service.dart';
import 'package:mister/core/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('AppState.init', () {
    test('sin token → ready, no authed, sin error', () async {
      final state = AppState(api: FakeApiService());

      await state.init();

      expect(state.ready, isTrue);
      expect(state.authed, isFalse);
      expect(state.role, isNull);
      expect(state.user, isNull);
      expect(state.lastError, isNull);
    });

    test('token válido → authed, rol y usuario de /api/me', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        ApiService.baseUrlKey: 'http://almacen.test:8787',
        ApiService.tokenKey: 'tok',
      });
      final api = FakeApiService()
        ..jsonBody = jsonEncode(<String, dynamic>{
          'id': 'u1',
          'username': 'ana',
          'role': 'supervisor',
        });
      final state = AppState(api: api);

      await state.init();

      expect(state.ready, isTrue);
      expect(state.authed, isTrue);
      expect(state.role, 'supervisor');
      expect(state.user?['username'], 'ana');
      expect(api.calls, <String>['/api/me']);
    });

    test('token expirado (401) → limpia sesión', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        ApiService.tokenKey: 'expirado',
      });
      final api = FakeApiService()
        ..error = const ApiException(statusCode: 401, message: 'expirado');
      final state = AppState(api: api);

      await state.init();

      expect(state.ready, isTrue);
      expect(state.authed, isFalse);
      expect(state.api.token, isNull);
    });

    test('error inesperado no deja ready en false', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        ApiService.tokenKey: 'tok',
      });
      final api = FakeApiService()..thrown = StateError('boom');
      final state = AppState(api: api);

      await state.init();

      expect(state.ready, isTrue);
      expect(state.authed, isFalse);
      expect(state.lastError, isNotNull);
    });
  });

  group('AppState.login', () {
    test('éxito → authed, rol y notifica', () async {
      final api = FakeApiService()
        ..jsonBody = jsonEncode(<String, dynamic>{
          'token': 'tok',
          'role': 'operador',
        });
      final state = AppState(api: api);
      var notified = 0;
      state.addListener(() => notified++);

      final ok = await state.login('http://x.test', 'u', 'p');

      expect(ok, isTrue);
      expect(state.authed, isTrue);
      expect(state.role, 'operador');
      expect(state.lastError, isNull);
      expect(notified, 1);
    });

    test('fallo → lastError en español, no authed', () async {
      final api = FakeApiService()
        ..error = const ApiException(
          statusCode: 401,
          code: 'unauthorized',
          message: 'Credenciales inválidas',
        );
      final state = AppState(api: api);

      final ok = await state.login('http://x.test', 'u', 'mala');

      expect(ok, isFalse);
      expect(state.authed, isFalse);
      expect(state.lastError, 'Credenciales inválidas');
      expect(state.role, isNull);
    });
  });

  group('AppState.logout/expire', () {
    test('logout limpia sesión y token', () async {
      final api = FakeApiService()
        ..jsonBody = jsonEncode(<String, dynamic>{
          'token': 'tok',
          'role': 'admin',
        });
      final state = AppState(api: api);
      await state.login('http://x.test', 'u', 'p');

      await state.logout();

      expect(state.authed, isFalse);
      expect(state.role, isNull);
      expect(state.user, isNull);
      expect(state.api.token, isNull);
      expect(api.calls, contains('/api/auth/logout'));
    });

    test('expire limpia sesión sin red', () async {
      final api = FakeApiService()..token = 'tok';
      final state = AppState(api: api);
      state.authed = true;
      state.role = 'admin';

      await state.expire();

      expect(state.authed, isFalse);
      expect(state.role, isNull);
      expect(api.token, isNull);
    });
  });
}

/// Fake de [ApiService] sin red: registra llamadas y devuelve [jsonBody].
class FakeApiService extends ApiService {
  FakeApiService() : super(baseUrl: 'http://x.test', token: null);

  final List<String> calls = <String>[];
  String jsonBody = '{}';
  ApiException? error;
  Object? thrown;

  @override
  Future<http.Response> post(
    String path, [
    Object? body,
    Map<String, dynamic>? queryParameters,
  ]) async {
    calls.add(path);
    if (thrown != null) throw thrown!;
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
    if (thrown != null) throw thrown!;
    final err = error;
    if (err != null) throw err;
    return http.Response(jsonBody, 200);
  }
}
