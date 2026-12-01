import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';
import 'package:sqlite3/sqlite3.dart';

import 'db.dart';

/// Error de la API con código estable y mensaje en español.
class MisterApiException implements Exception {
  const MisterApiException(this.code, this.message, {this.status = 400});

  /// Código estable (p. ej. `NO_ENCONTRADO`).
  final String code;

  /// Mensaje legible en español (sin detalles internos).
  final String message;

  /// Código HTTP.
  final int status;

  /// Representación JSON segura para el cliente.
  Map<String, Object?> toJson() => {'code': code, 'message': message};

  @override
  String toString() => 'MisterApiException($status, $code): $message';
}

/// Datos del servidor ya escuchando.
class MisterServerInfo {
  const MisterServerInfo({
    required this.port,
    required this.address,
    required this.url,
    required this.schemaVersion,
  });

  /// Puerto real (puede ser efímero si se pidió `0`).
  final int port;

  /// Dirección de escucha.
  final String address;

  /// URL base, p. ej. `http://127.0.0.1:8788`.
  final String url;

  /// Versión del esquema de la base.
  final int schemaVersion;

  /// Representación JSON para diagnóstico.
  Map<String, Object?> toJson() => {
    'port': port,
    'address': address,
    'url': url,
    'schemaVersion': schemaVersion,
  };
}

/// Servidor HTTP embebido de Mister (`shelf` + `shelf_router`).
///
/// BE.1 expone únicamente `GET /health` (y su alias `/api/health`). Las rutas
/// de solicitudes, OT, asignaciones, recepción y auditoría llegan en BE.4.
///
/// No escribe en Almacén: este servidor solo atiende su propia base SQLite.
class MisterServer {
  /// Crea el servidor sobre [db].
  MisterServer(this.db, {this.name = 'Mister', this.version = '0.1.0'});

  /// Base propia de Mister.
  final MisterDatabase db;

  /// Nombre expuesto en `/health`.
  final String name;

  /// Versión de la aplicación expuesta en `/health`.
  final String version;

  HttpServer? _http;
  MisterServerInfo? _info;

  /// `true` si el servidor está escuchando.
  bool get running => _http != null;

  /// Información del servidor, o `null` si aún no arrancó.
  MisterServerInfo? get info => _info;

  /// Handler de `shelf` con manejo de errores JSON.
  Handler get handler => const Pipeline()
      .addMiddleware(_errorMiddleware())
      .addHandler(_router.call);

  /// Arranca el servidor.
  ///
  /// [port] `0` pide un puerto efímero (útil en tests). [address] por defecto
  /// es loopback; el entrypoint puede pasar `InternetAddress.anyIPv4` para LAN.
  Future<MisterServerInfo> start({
    InternetAddress? address,
    int port = 0,
  }) async {
    final existing = _http;
    if (existing != null) {
      return _info!;
    }

    final bind = address ?? InternetAddress.loopbackIPv4;
    final http = await shelf_io.serve(handler, bind, port);
    _http = http;

    final host = bind.type == InternetAddressType.IPv6
        ? '[${bind.address}]'
        : bind.address;
    _info = MisterServerInfo(
      port: http.port,
      address: bind.address,
      url: 'http://$host:${http.port}',
      schemaVersion: db.schemaVersion,
    );
    return _info!;
  }

  /// Detiene el servidor. Es idempotente.
  Future<void> stop() async {
    final http = _http;
    _http = null;
    _info = null;
    if (http != null) {
      await http.close(force: true);
    }
  }

  late final Router _router =
      Router(
          notFoundHandler: (Request request) => _json(
            const MisterApiException(
              'NO_ENCONTRADO',
              'Recurso no encontrado',
              status: 404,
            ).toJson(),
            status: 404,
          ),
        )
        ..get('/health', _health)
        ..get('/api/health', _health);

  Response _health(Request request) {
    return _json({
      'ok': true,
      'name': name,
      'version': version,
      'schemaVersion': db.schemaVersion,
      'database': {
        'wal': db.journalMode == 'wal',
        'journalMode': db.journalMode,
        'foreignKeys': db.foreignKeysEnabled,
        'busyTimeoutMs': db.busyTimeoutMs,
      },
    });
  }

  Middleware _errorMiddleware() {
    return (Handler inner) {
      return (Request request) async {
        try {
          return await inner(request);
        } on MisterApiException catch (error) {
          return _json(error.toJson(), status: error.status);
        } on FormatException catch (error) {
          return _json({
            'code': 'DATOS_INVALIDOS',
            'message': error.message,
          }, status: 422);
        } on SqliteException {
          return _json(
            const MisterApiException(
              'ERROR_BASE_DATOS',
              'Error de base de datos.',
              status: 500,
            ).toJson(),
            status: 500,
          );
        } catch (_) {
          return _json(
            const MisterApiException(
              'ERROR_INTERNO',
              'Error interno del servidor.',
              status: 500,
            ).toJson(),
            status: 500,
          );
        }
      };
    };
  }
}

Response _json(Object? body, {int status = 200}) {
  return Response(
    status,
    body: jsonEncode(body),
    headers: const {'content-type': 'application/json; charset=utf-8'},
  );
}
