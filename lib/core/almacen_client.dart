import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/brigada.dart';
import '../models/inventario_item.dart';
import 'api_service.dart';

/// Credenciales del usuario propio de Mister en Almacén.
///
/// **Nunca** se hardcodean: las provee la app (almacenamiento seguro lo define
/// el senior). Solo se usan para `POST /api/auth/login` y renovar el token.
class AlmacenCredentials {
  /// Crea credenciales de Almacén.
  const AlmacenCredentials({
    required this.username,
    required this.password,
    this.deviceName = 'Mister',
  });

  /// Usuario en Almacén (p. ej. el usuario propio de Mister).
  final String username;

  /// Clave en Almacén. No se persiste aquí.
  final String password;

  /// Nombre de dispositivo enviado en el login.
  final String deviceName;
}

/// Proveedor asíncrono de credenciales de Almacén (sin secretos hardcodeados).
typedef AlmacenCredentialsProvider = Future<AlmacenCredentials?> Function();

/// Cliente **read-only** contra Almacén para conciliar inventario y brigadas.
///
/// Reutiliza [ApiService] (bearer `supervisor`, `baseUrl` Almacén, típico
/// `:8787`). **No** escribe inventario ni OT en Almacén: solo `GET`.
///
/// Si se provee [credentialsProvider], ante un `401` renueva el token
/// (`POST /api/auth/login` con el usuario propio de Mister) y reintenta **una
/// vez**; las renovaciones concurrentes se serializan en una sola petición.
///
/// Los [ApiException] de [ApiService] se propagan sin envolver.
class AlmacenClient {
  /// Crea el cliente. [credentialsProvider] habilita la renovación en 401.
  AlmacenClient(this.api, {this.credentialsProvider});

  final ApiService api;
  final AlmacenCredentialsProvider? credentialsProvider;

  Future<void>? _renewInFlight;

  /// Rol usado para autenticarse contra Almacén.
  String get supervisorRole => 'supervisor';

  /// `true` si hay forma de renovar el token (credenciales configuradas).
  bool get canRenew => credentialsProvider != null;

  /// Login del usuario propio de Mister en Almacén.
  ///
  /// Sin [credentials] usa el [credentialsProvider]. Guarda el token en
  /// [ApiService] y lo persiste. Lanza [ApiException] `no_credentials` si no
  /// hay credenciales configuradas.
  Future<void> loginSupervisor({AlmacenCredentials? credentials}) {
    if (credentials != null) return _doLogin(credentials);
    return _renew();
  }

  /// Renueva el token (serializado: no hay ráfagas concurrentes).
  Future<void> _renew() {
    final pending = _renewInFlight;
    if (pending != null) return pending;

    final future = _doRenew().whenComplete(() {
      _renewInFlight = null;
    });
    _renewInFlight = future;
    return future;
  }

  Future<void> _doRenew() async {
    final provider = credentialsProvider;
    if (provider == null) {
      throw const ApiException(
        statusCode: 401,
        code: 'no_credentials',
        message: 'Faltan credenciales del supervisor de Almacén para renovar la sesión',
      );
    }
    final credentials = await provider();
    if (credentials == null) {
      throw const ApiException(
        statusCode: 401,
        code: 'no_credentials',
        message: 'Faltan credenciales del supervisor de Almacén para renovar la sesión',
      );
    }
    await _doLogin(credentials);
  }

  Future<void> _doLogin(AlmacenCredentials credentials) async {
    final username = credentials.username.trim();
    if (username.isEmpty) {
      throw const ApiException(
        statusCode: 0,
        code: 'no_credentials',
        message: 'El usuario del supervisor de Almacén está vacío',
      );
    }

    final response = await api.post('/api/auth/login', <String, dynamic>{
      'username': username,
      'password': credentials.password,
      'deviceName': credentials.deviceName,
    });

    final decoded = jsonDecode(response.body);
    final token = decoded is Map ? decoded['token'] : null;
    if (token is! String || token.trim().isEmpty) {
      throw const ApiException(
        statusCode: 0,
        code: 'invalid_response',
        message: 'El servidor de Almacén no devolvió un token válido',
      );
    }

    api.token = token.trim();
    await api.save();
  }

  /// `GET` read-only con **reintento único en 401** tras renovar el token.
  Future<http.Response> _get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    try {
      return await api.get(path, queryParameters: queryParameters);
    } on ApiException catch (e) {
      if (e.statusCode != 401) rethrow;
      final renewed = await _tryRenew();
      if (!renewed) rethrow;
    }
    return api.get(path, queryParameters: queryParameters);
  }

  /// Renueva sin lanzar: `true` si el token quedó renovado.
  Future<bool> _tryRenew() async {
    try {
      await _renew();
      return true;
    } on ApiException {
      return false;
    } on FormatException {
      return false;
    }
  }

  /// `GET /api/inventory/stock?query=`.
  ///
  /// Acepta lista directa o `{items:[]}` / `{stock:[]}`. Devuelve
  /// [InventarioItem] con `syncEn = DateTime.now().toUtc()`, orden estable
  /// (se preserva el orden recibido). `query` opcional filtra en servidor.
  Future<List<InventarioItem>> stock({String? query}) async {
    final response = await _get(
      '/api/inventory/stock',
      queryParameters: <String, dynamic>{'query': query ?? ''},
    );

    final syncEn = DateTime.now().toUtc();
    final rawItems = _listFrom(
      _decodeJson(response.body),
      keys: const <String>['items', 'stock'],
    );

    return rawItems
        .whereType<Map>()
        .map(
          (item) =>
              _withSyncEn(InventarioItem.fromJson(_stringMap(item)), syncEn),
        )
        .toList(growable: false);
  }

  /// `GET /api/inventory/movements`.
  ///
  /// Parámetros opcionales: `productId`, `from`, `to`, `limit`.
  /// Fechas se envían ISO-8601 UTC. Devuelve lista de mapas, orden estable.
  Future<List<Map<String, dynamic>>> movements({
    String? productId,
    DateTime? from,
    DateTime? to,
    int? limit,
  }) async {
    final response = await _get(
      '/api/inventory/movements',
      queryParameters: <String, dynamic>{
        'productId': ?productId,
        if (from != null) 'from': from.toUtc().toIso8601String(),
        if (to != null) 'to': to.toUtc().toIso8601String(),
        'limit': ?limit,
      },
    );

    final rawItems = _listFrom(
      _decodeJson(response.body),
      keys: const <String>['movements', 'items', 'data'],
    );

    return rawItems
        .whereType<Map>()
        .map((item) => _stringMap(item))
        .toList(growable: false);
  }

  /// `GET /api/brigades`.
  ///
  /// [Brigada.fromJson]; `almacenId = id`, `origen = almacen`. Orden estable.
  Future<List<Brigada>> brigades() async {
    final response = await _get('/api/brigades');

    final rawItems = _listFrom(
      _decodeJson(response.body),
      keys: const <String>['brigades', 'items'],
    );

    return rawItems
        .whereType<Map>()
        .map((item) => Brigada.fromJson(_stringMap(item)))
        .map(
          (brigada) => brigada.copyWith(
            almacenId: brigada.id,
            origen: Brigada.origenAlmacen,
          ),
        )
        .toList(growable: false);
  }

  /// `GET /api/dashboard`.
  Future<Map<String, dynamic>> dashboard() async {
    final response = await _get('/api/dashboard');
    return _stringMap(_decodeJson(response.body));
  }

  /// `GET /api/health` → `ok`.
  ///
  /// Non-2xx lanza [ApiException] (lo hace [ApiService]). Con 2xx, devuelve
  /// `ok` si viene (`bool`/`num`/`string`); `status: ok` cuenta como `ok`.
  /// Si no hay campo `ok`, 2xx se considera `ok`.
  Future<bool> health() async {
    final response = await _get('/api/health');
    final decoded = _decodeJson(response.body);

    if (decoded is Map) {
      final ok = decoded['ok'];
      if (ok != null) return _boolOk(ok);

      final status = decoded['status'];
      if (status != null) {
        return status.toString().trim().toLowerCase() == 'ok';
      }
    }

    return true;
  }

  /// `GET /api/me`.
  Future<Map<String, dynamic>> me() async {
    final response = await _get('/api/me');
    return _stringMap(_decodeJson(response.body));
  }

  // ---------------------------------------------------------------------------
  // Internos
  // ---------------------------------------------------------------------------

  static Object? _decodeJson(String body) {
    final trimmed = body.trim();
    if (trimmed.isEmpty) return null;
    return jsonDecode(trimmed);
  }

  static List<Object?> _listFrom(
    Object? decoded, {
    List<String> keys = const <String>[],
  }) {
    if (decoded is List) return List<Object?>.from(decoded);

    if (decoded is Map) {
      for (final key in keys) {
        final value = decoded[key];
        if (value is List) return List<Object?>.from(value);
      }
    }

    return const <Object?>[];
  }

  static Map<String, dynamic> _stringMap(Object? value) {
    if (value is Map) {
      return value.map((key, val) => MapEntry(key.toString(), val));
    }
    return <String, dynamic>{};
  }

  static InventarioItem _withSyncEn(InventarioItem item, DateTime syncEn) =>
      InventarioItem(
        productId: item.productId,
        sku: item.sku,
        name: item.name,
        unitCode: item.unitCode,
        minStockMilli: item.minStockMilli,
        isActive: item.isActive,
        onHandMilli: item.onHandMilli,
        reservedMilli: item.reservedMilli,
        availableMilli: item.availableMilli,
        baseCostCents: item.baseCostCents,
        syncEn: syncEn,
      );

  static bool _boolOk(Object value) {
    if (value is bool) return value;
    if (value is num) return value.isFinite && value != 0;

    final text = value.toString().trim().toLowerCase();
    if (text.isEmpty) return true;
    if (text == 'false' || text == '0' || text == 'no' || text == 'ko') {
      return false;
    }
    if (text == 'true' ||
        text == '1' ||
        text == 'yes' ||
        text == 'ok' ||
        text == 'si' ||
        text == 'sí') {
      return true;
    }

    return true;
  }
}
