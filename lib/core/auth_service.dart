/// Autenticación y sesión de Mister.
///
/// Encapsula el ciclo de vida de la sesión sobre [ApiService]:
/// - [login] `POST /api/auth/login` → guarda `base_url` + `token`.
/// - [me] `GET /api/me` → usuario/rol.
/// - [restoreSession] recarga la sesión persistida y la valida con `GET /api/me`;
///   si el token expiró (401) lo limpia.
/// - [logout] `POST /api/auth/logout` best-effort + limpieza.
///
/// **No** persiste la clave: solo `base_url` + `token` (ver [ApiService.save]).
/// Los roles conocidos de Almacén son `admin/supervisor/operador`.
library;

import 'dart:convert';

import 'api_service.dart';

/// Servicio de autenticación/sesión sobre [ApiService].
class AuthService {
  /// Crea el servicio con el [api] compartido.
  AuthService(this.api);

  /// Cliente HTTP de sesión (token de Mister/Almacén).
  final ApiService api;

  /// Nombre de dispositivo enviado en el login.
  static const String defaultDeviceName = 'Mister mobile';

  /// Roles conocidos del contrato con Almacén.
  static const Set<String> roles = <String>{'admin', 'supervisor', 'operador'};

  Map<String, dynamic>? _user;
  String? _role;

  /// Usuario devuelto por `GET /api/me` (o por el login), si se conoce.
  Map<String, dynamic>? get user => _user;

  /// Rol normalizado (`admin`/`supervisor`/`operador`) o `null`.
  String? get role => _role;

  /// `true` si hay token en memoria.
  bool get isAuthed => (api.token?.trim().isNotEmpty ?? false);

  /// `true` si [role] está entre [roles].
  bool get hasKnownRole => _role != null && roles.contains(_role);

  /// Login contra `POST /api/auth/login`.
  ///
  /// Fija [ApiService.baseUrl] a [url] (normalizada por [ApiService]) y
  /// persiste `base_url` + `token`. Devuelve `true` si el servidor entregó
  /// token. Lanza [ApiException] si el servidor falla o no hay token; en ese
  /// caso **no** deja una sesión a medias.
  Future<bool> login(
    String url,
    String username,
    String password, {
    String deviceName = defaultDeviceName,
  }) async {
    final base = url.trim();
    if (base.isEmpty) {
      throw const ApiException(
        statusCode: 0,
        code: 'invalid_url',
        message: 'Indica la URL del servidor',
      );
    }

    api.baseUrl = base;
    api.token = null;
    _user = null;
    _role = null;

    final response = await api.post('/api/auth/login', <String, dynamic>{
      'username': username,
      'password': password,
      'deviceName': deviceName,
    });

    final decoded = _decodeMap(response.body);
    final token = decoded?['token'];
    if (token is! String || token.trim().isEmpty) {
      throw const ApiException(
        statusCode: 0,
        code: 'invalid_response',
        message: 'El servidor no devolvió un token válido',
      );
    }

    api.token = token.trim();

    final userFromLogin = _userFrom(decoded);
    if (userFromLogin != null) {
      _user = userFromLogin;
      _role = _roleFrom(userFromLogin) ?? _roleFrom(decoded);
    } else {
      _role = _roleFrom(decoded);
    }

    await api.save();
    return true;
  }

  /// `GET /api/me`. Devuelve el mapa del usuario (acepta `{user:{...}}`).
  ///
  /// Lanza [ApiException] en error de red/HTTP o si la respuesta no es JSON.
  Future<Map<String, dynamic>> me() async {
    final response = await api.get('/api/me');
    final Map<String, dynamic>? decoded;
    try {
      decoded = _decodeMap(response.body);
    } on FormatException {
      throw const ApiException(
        statusCode: 0,
        code: 'invalid_response',
        message: 'Respuesta no válida de /api/me',
      );
    }
    if (decoded == null) {
      throw const ApiException(
        statusCode: 0,
        code: 'invalid_response',
        message: 'Respuesta no válida de /api/me',
      );
    }
    final user = _userFrom(decoded) ?? decoded;
    _user = user;
    _role = _roleFrom(user) ?? _roleFrom(decoded);
    return user;
  }

  /// Restaura la sesión persistida y la valida con `GET /api/me`.
  ///
  /// - Sin token → `false`.
  /// - `GET /api/me` OK → `true` (y fija [user]/[role]).
  /// - 401 (token expirado) → limpia la sesión y devuelve `false`.
  /// - Otro error (red/timeout/servidor caído) → conserva el token y devuelve
  ///   `true`: la app funciona offline con la sesión previa.
  Future<bool> restoreSession() async {
    await api.load();
    if (!isAuthed) return false;

    try {
      await me();
      return true;
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        await expire();
        return false;
      }
      return true;
    } on FormatException {
      // Respuesta ilegible: no se puede validar; se conserva la sesión.
      return true;
    }
  }

  /// Invalida la sesión local (token + base URL) sin llamar al servidor.
  Future<void> expire() async {
    _user = null;
    _role = null;
    await api.clear();
  }

  /// Cierra sesión: `POST /api/auth/logout` best-effort y limpia todo.
  Future<void> logout() async {
    _user = null;
    _role = null;
    await api.postLogout();
  }

  // ---------------------------------------------------------------------------
  // Internos
  // ---------------------------------------------------------------------------

  static Map<String, dynamic>? _decodeMap(String body) {
    final trimmed = body.trim();
    if (trimmed.isEmpty) return null;
    final decoded = jsonDecode(trimmed);
    if (decoded is! Map) return null;
    return decoded.map((key, value) => MapEntry(key.toString(), value));
  }

  /// `{user:{...}}` / `{data:{...}}` / mapa directo.
  static Map<String, dynamic>? _userFrom(Map<String, dynamic>? json) {
    if (json == null) return null;
    for (final key in const <String>['user', 'data', 'me']) {
      final value = json[key];
      if (value is Map) {
        return value.map((k, v) => MapEntry(k.toString(), v));
      }
    }
    return null;
  }

  /// Rol desde `role` o `roles[]`, normalizado a minúsculas.
  static String? _roleFrom(Map<String, dynamic>? json) {
    if (json == null) return null;

    final role = json['role'] ?? json['rol'];
    if (role is String && role.trim().isNotEmpty) {
      return role.trim().toLowerCase();
    }

    final roles = json['roles'];
    if (roles is List) {
      for (final value in roles) {
        if (value is String && value.trim().isNotEmpty) {
          return value.trim().toLowerCase();
        }
      }
    }

    return null;
  }
}
