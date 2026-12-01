import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Excepción tipada para errores de red/HTTP de [ApiService].
///
/// `statusCode == 0` indica error sin respuesta HTTP (timeout, red, URL inválida).
class ApiException implements Exception {
  /// Código HTTP, o `0` si no hubo respuesta (timeout/red/URL inválida).
  final int statusCode;

  /// Código de error de la API (`code` del body JSON), si existe.
  final String? code;

  /// Mensaje legible. Se toma de `message` del body JSON si existe.
  final String message;

  /// Cuerpo crudo de la respuesta, si existe.
  final Object? body;

  /// Campo `details` del body JSON de error, si existe.
  final Object? details;

  const ApiException({
    required this.statusCode,
    this.code,
    required this.message,
    this.body,
    this.details,
  });

  /// Construye una [ApiException] a partir de una [http.Response] no-2xx.
  ///
  /// Parsea `{code, message, details}` del body JSON si está presente.
  factory ApiException.fromResponse(http.Response response) {
    final raw = response.body;
    String? code;
    String? parsedMessage;
    Object? details;
    var isJson = false;

    if (raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        isJson = true;
        if (decoded is Map) {
          final c = decoded['code'];
          if (c != null) code = c.toString();
          final m = decoded['message'];
          if (m != null) parsedMessage = m is String ? m : m.toString();
          if (parsedMessage != null && parsedMessage.isEmpty) {
            parsedMessage = null;
          }
          details = decoded['details'];
        }
      } on FormatException {
        // El body no es JSON; se ignora.
      }
    }

    final String message;
    if (parsedMessage != null) {
      message = parsedMessage;
    } else if (!isJson && raw.isNotEmpty) {
      message = raw;
    } else {
      message = 'Error HTTP ${response.statusCode}';
    }

    return ApiException(
      statusCode: response.statusCode,
      code: code,
      message: message,
      body: raw.isEmpty ? null : raw,
      details: details,
    );
  }

  @override
  String toString() {
    final buffer = StringBuffer('ApiException(statusCode: $statusCode');
    if (code != null) buffer.write(', code: $code');
    buffer.write(', message: $message)');
    return buffer.toString();
  }
}

/// Cliente HTTP tipado contra el backend.
///
/// - `Content-Type: application/json`, `Authorization: Bearer` si hay [token].
/// - `baseUrl` normalizada (trim, sin `/` final); `_u` une paths sin duplicar `/`
///   y soporta `queryParameters`. Tolera `baseUrl` vacío. No usa `Uri.parse` inseguro.
/// - `.timeout` configurable (default ~15 s); lanza [ApiException] en timeout.
/// - Respuestas no-2xx lanzan [ApiException]; `post`/`put` hacen JSON encode.
class ApiService {
  /// Clave en `SharedPreferences` para la URL base.
  static const String baseUrlKey = 'base_url';

  /// Clave en `SharedPreferences` para el token bearer.
  static const String tokenKey = 'token';

  /// URL base. Puede ser `null`/vacía; se normaliza al usarla (trim, sin `/` final).
  String? baseUrl;

  /// Token bearer. Si es `null`/vacío no se envía `Authorization`.
  String? token;

  /// Tiempo máximo por petición. Default ~15 s. Aplicado vía `.timeout`.
  Duration timeout = const Duration(seconds: 15);

  final http.Client _client;

  ApiService({this.baseUrl, this.token, http.Client? client})
    : _client = client ?? http.Client();

  // ---------------------------------------------------------------------------
  // Persistencia (SharedPreferences)
  // ---------------------------------------------------------------------------

  /// Carga `base_url` y `token` desde `SharedPreferences`.
  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    baseUrl = prefs.getString(baseUrlKey);
    token = prefs.getString(tokenKey);
  }

  /// Guarda `base_url` (normalizada) y `token`.
  ///
  /// No persiste `null` ni strings vacíos: en ese caso borra la clave (`remove`).
  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();

    final normalizedBase = _normalizedBase;
    if (normalizedBase.isNotEmpty) {
      await prefs.setString(baseUrlKey, normalizedBase);
    } else {
      await prefs.remove(baseUrlKey);
    }

    final t = token?.trim();
    if (t != null && t.isNotEmpty) {
      await prefs.setString(tokenKey, t);
    } else {
      await prefs.remove(tokenKey);
    }
  }

  /// Limpia [token] **y** [baseUrl] en memoria y en `SharedPreferences`.
  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(tokenKey);
    await prefs.remove(baseUrlKey);
    token = null;
    baseUrl = null;
  }

  // ---------------------------------------------------------------------------
  // Auth
  // ---------------------------------------------------------------------------

  /// `POST /api/auth/logout` (best-effort) y luego [clear].
  Future<void> postLogout() async {
    try {
      await post('/api/auth/logout');
    } catch (_) {
      // Best-effort: una sesión se cierra localmente aunque el servidor falle.
    } finally {
      await clear();
    }
  }

  // ---------------------------------------------------------------------------
  // HTTP
  // ---------------------------------------------------------------------------

  /// `GET`. Lanza [ApiException] en timeout o non-2xx.
  Future<http.Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) => request('GET', path, queryParameters: queryParameters);

  /// `POST`. `body` no-`null` se envía como JSON. Lanza [ApiException].
  Future<http.Response> post(
    String path, [
    Object? body,
    Map<String, dynamic>? queryParameters,
  ]) => request('POST', path, body: body, queryParameters: queryParameters);

  /// `PUT`. `body` no-`null` se envía como JSON. Lanza [ApiException].
  Future<http.Response> put(
    String path, [
    Object? body,
    Map<String, dynamic>? queryParameters,
  ]) => request('PUT', path, body: body, queryParameters: queryParameters);

  /// `DELETE`. Lanza [ApiException] en timeout o non-2xx.
  Future<http.Response> delete(
    String path, {
    Object? body,
    Map<String, dynamic>? queryParameters,
  }) => request('DELETE', path, body: body, queryParameters: queryParameters);

  /// Petición genérica interna usada por [get]/[post]/[put]/[delete].
  ///
  /// Aplica headers, timeout, JSON encode del body y convierte non-2xx en
  /// [ApiException]. Timeout/red también lanzan [ApiException].
  Future<http.Response> request(
    String method,
    String path, {
    Object? body,
    Map<String, dynamic>? queryParameters,
    Map<String, String>? headers,
  }) async {
    final uri = _u(path, queryParameters: queryParameters);
    final req = http.Request(method.toUpperCase(), uri);
    req.headers.addAll(_headers);
    if (headers != null) req.headers.addAll(headers);
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    }

    http.Response response;
    try {
      response = await (() async {
        final streamed = await _client.send(req);
        return http.Response.fromStream(streamed);
      })().timeout(timeout);
    } on TimeoutException {
      throw ApiException(
        statusCode: 0,
        code: 'timeout',
        message:
            'Se agotó el tiempo de espera (${timeout.inMilliseconds} ms) para ${method.toUpperCase()} $uri',
      );
    } on http.ClientException catch (e) {
      throw ApiException(statusCode: 0, code: 'network', message: e.message);
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException.fromResponse(response);
    }
    return response;
  }

  // ---------------------------------------------------------------------------
  // Internos
  // ---------------------------------------------------------------------------

  /// Base URL normalizada: trim y sin `/` final. Vacío si no hay base.
  String get _normalizedBase {
    var b = (baseUrl ?? '').trim();
    while (b.length > 1 && b.endsWith('/')) {
      b = b.substring(0, b.length - 1);
    }
    return b == '/' ? '' : b;
  }

  /// Headers por defecto.
  Map<String, String> get _headers {
    final t = token?.trim();
    return {
      'Content-Type': 'application/json',
      if (t != null && t.isNotEmpty) 'Authorization': 'Bearer $t',
    };
  }

  /// Construye una [Uri] segura a partir de [baseUrl] + [path].
  ///
  /// - Normaliza `baseUrl` (trim, sin `/` final); tolera `baseUrl` vacío.
  /// - `path` que empieza con `/` no duplica `/`; `path` relativo se une con `/`.
  /// - Soporta `queryParameters` (merge con query embebida en `path`; ignora `null`).
  /// - No usa `Uri.parse` inseguro: `Uri.tryParse` con fallback a [ApiException].
  Uri _u(String path, {Map<String, dynamic>? queryParameters}) {
    final base = _normalizedBase;
    var rawPath = path.trim();

    // Separar fragmento y query embebida.
    var fragment = '';
    final hashIndex = rawPath.indexOf('#');
    if (hashIndex >= 0) {
      fragment = rawPath.substring(hashIndex);
      rawPath = rawPath.substring(0, hashIndex);
    }
    var embeddedQuery = '';
    final queryIndex = rawPath.indexOf('?');
    if (queryIndex >= 0) {
      embeddedQuery = rawPath.substring(queryIndex + 1);
      rawPath = rawPath.substring(0, queryIndex);
    }

    // Colapsar `/` iniciales múltiples en el path.
    rawPath = rawPath.replaceFirst(RegExp(r'^/+'), '/');

    final String combined;
    if (base.isEmpty) {
      combined = rawPath;
    } else if (rawPath.isEmpty) {
      combined = base;
    } else if (rawPath.startsWith('/')) {
      combined = base + rawPath;
    } else {
      combined = '$base/$rawPath';
    }

    // Merge de query params (sin valores `null`).
    final merged = <String, List<String>>{};
    void addParam(String key, String value) =>
        (merged[key] ??= <String>[]).add(value);

    if (embeddedQuery.isNotEmpty) {
      try {
        Uri.splitQueryString(embeddedQuery).forEach(addParam);
      } on FormatException {
        // Query embebida inválida; se ignora.
      }
    }
    if (queryParameters != null) {
      queryParameters.forEach((key, value) {
        if (value == null) return;
        if (value is Iterable) {
          for (final v in value) {
            if (v != null) addParam(key, v.toString());
          }
        } else {
          addParam(key, value.toString());
        }
      });
    }

    final queryParts = <String>[];
    merged.forEach((key, values) {
      for (final v in values) {
        queryParts.add(
          '${Uri.encodeQueryComponent(key)}=${Uri.encodeQueryComponent(v)}',
        );
      }
    });
    final query = queryParts.join('&');

    final full = '$combined${query.isEmpty ? '' : '?$query'}$fragment';
    final uri = Uri.tryParse(full);
    if (uri == null) {
      throw ApiException(
        statusCode: 0,
        code: 'invalid_url',
        message: 'URL inválida: $full',
      );
    }
    return uri;
  }
}
