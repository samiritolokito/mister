/// Estado global de la app Mister (`ChangeNotifier` + `provider`).
///
/// Contiene la sesión ([AuthService]) y las dependencias de dominio ya
/// cableadas sobre el mismo [ApiService]:
/// - [almacen]: cliente **read-only** de Almacén.
/// - [inventario]: cache read-only + sync.
/// - [brigadas]: store propio + sync.
///
/// `lib/main.dart` solo compone la app; la lógica HTTP vive aquí.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'almacen_client.dart';
import 'api_service.dart';
import 'auth_service.dart';
import 'brigada_repository.dart';
import 'inventario_repository.dart';
import 'outbox.dart';
import 'outbox_prefs.dart';
import 'outbox_sync.dart';

/// Estado global de Mister.
class AppState extends ChangeNotifier {
  /// Crea el estado; [api] inyectable para tests.
  AppState({ApiService? api}) : api = api ?? ApiService() {
    auth = AuthService(this.api);
    almacen = AlmacenClient(this.api);
    inventario = InventarioRepository(almacen);
    brigadas = BrigadaRepository(almacen);
    outbox = OutboxSync(
      outbox: Outbox(storage: SharedPreferencesOutboxStorage()),
      api: this.api,
    );
  }

  /// Cliente HTTP de sesión.
  final ApiService api;

  /// Autenticación/sesión.
  late final AuthService auth;

  /// Cliente read-only de Almacén.
  late final AlmacenClient almacen;

  /// Repositorio read-only de inventario.
  late final InventarioRepository inventario;

  /// Repositorio de brigadas (store propio + sync).
  late final BrigadaRepository brigadas;

  /// Cola de salida offline (PL.2) observable por la UI.
  late final OutboxSync outbox;

  /// `true` cuando [init] terminó (haya o no sesión).
  bool ready = false;

  /// `true` si hay sesión válida.
  bool authed = false;

  /// Rol del usuario (`admin`/`supervisor`/`operador`) o `null`.
  String? role;

  /// Usuario devuelto por `GET /api/me` o por el login.
  Map<String, dynamic>? user;

  /// Último error legible de login/sesión, o `null`.
  String? lastError;

  /// Restaura la sesión persistida. Nunca lanza; deja [ready] en `true`.
  Future<void> init() async {
    try {
      authed = await auth.restoreSession();
    } catch (e) {
      authed = false;
      lastError = e is ApiException ? e.message : e.toString();
    }
    role = auth.role;
    user = auth.user;
    ready = true;
    notifyListeners();

    // Al arrancar con sesión se intenta vaciar la cola (best-effort): si no
    // hay red, las entradas se conservan para un reintento manual.
    try {
      await outbox.cargar();
      if (authed && outbox.hayPendientes) {
        unawaited(outbox.flush());
      }
    } catch (_) {
      // La cola nunca impide arrancar la app.
    }
  }

  /// Login. Devuelve `true` si la sesión quedó establecida.
  ///
  /// En fallo deja [lastError] con un mensaje en español y [authed] en `false`.
  Future<bool> login(String url, String username, String password) async {
    lastError = null;
    try {
      await auth.login(url, username, password);
      authed = true;
      role = auth.role;
      user = auth.user;
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      lastError = e.message;
    } on FormatException {
      lastError = 'Respuesta no válida del servidor';
    }
    authed = false;
    role = null;
    user = null;
    notifyListeners();
    return false;
  }

  /// Cierra sesión (logout best-effort + limpieza local).
  ///
  /// Limpia la sesión local aunque falle el servidor o el almacenamiento.
  Future<void> logout() async {
    try {
      await auth.logout();
    } catch (_) {
      try {
        await auth.expire();
      } catch (_) {
        // Best-effort: la UI se cierra igual.
      }
    }
    _clearSession();
  }

  /// Expira la sesión (p. ej. 401): limpia token y estado.
  Future<void> expire() async {
    await auth.expire();
    _clearSession();
  }

  void _clearSession() {
    authed = false;
    role = null;
    user = null;
    notifyListeners();
  }
}
