import 'dart:async';
import 'dart:io';

import 'package:mister/server/db.dart';
import 'package:mister/server/mister_server.dart';
import 'package:path/path.dart' as p;

/// Entrypoint del servidor Mister fuera de la app Flutter (supuesto B).
///
/// Uso:
///   dart run bin/mister_server.dart [--port 8788] [--db RUTA] [--schema RUTA]
///
/// Variables de entorno equivalentes: `MISTER_PORT`, `MISTER_DB`,
/// `MISTER_SCHEMA`. No hay secretos hardcodeados.
Future<void> main(List<String> args) async {
  final port =
      _intArg(args, '--port') ??
      int.tryParse(Platform.environment['MISTER_PORT'] ?? '') ??
      8788;
  final dbPath =
      _arg(args, '--db') ??
      Platform.environment['MISTER_DB'] ??
      p.join(_homeDir(), '.mister', 'mister.db');
  final schemaPath =
      _arg(args, '--schema') ??
      Platform.environment['MISTER_SCHEMA'] ??
      misterSchemaAsset;

  final schemaFile = File(schemaPath);
  if (!schemaFile.existsSync()) {
    stderr.writeln('No se encontró el esquema en "$schemaPath".');
    exitCode = 2;
    return;
  }

  final db = MisterDatabase.open(dbPath, schema: schemaFile.readAsStringSync());
  final server = MisterServer(db);
  final info = await server.start(address: InternetAddress.anyIPv4, port: port);

  stdout.writeln('Mister escuchando en ${info.url}');
  stdout.writeln('Base: $dbPath (esquema v${info.schemaVersion})');

  final done = Completer<void>();
  void stop() {
    if (!done.isCompleted) done.complete();
  }

  final subscriptions = <StreamSubscription<ProcessSignal>>[];
  final signals = <ProcessSignal>[ProcessSignal.sigint];
  if (!Platform.isWindows) {
    // En Windows `sigterm.watch()` falla de forma asíncrona (errno 50).
    signals.add(ProcessSignal.sigterm);
  }
  for (final signal in signals) {
    subscriptions.add(
      signal.watch().listen(
        (_) => stop(),
        onError: (_) {
          // Algunas señales no están soportadas en todas las plataformas.
        },
      ),
    );
  }

  await done.future;
  for (final subscription in subscriptions) {
    await subscription.cancel();
  }
  await server.stop();
  db.close();
}

String? _arg(List<String> args, String name) {
  final index = args.indexOf(name);
  if (index < 0 || index + 1 >= args.length) return null;
  final value = args[index + 1].trim();
  return value.isEmpty ? null : value;
}

int? _intArg(List<String> args, String name) =>
    int.tryParse(_arg(args, name) ?? '');

String _homeDir() {
  final env = Platform.environment;
  final home = env['USERPROFILE'] ?? env['HOME'];
  if (home != null && home.trim().isNotEmpty) return home;
  return Directory.current.path;
}
