/// Persistencia de la cola de salida (PL.2) sobre `SharedPreferences`.
library;

import 'package:shared_preferences/shared_preferences.dart';

import 'outbox.dart';

/// Guarda la outbox como un único JSON en [clave].
class SharedPreferencesOutboxStorage implements OutboxStorage {
  /// Crea el almacenamiento; [clave] permite aislar pruebas/entornos.
  SharedPreferencesOutboxStorage({this.clave = 'mister.outbox.v1'});

  /// Clave de `SharedPreferences`.
  final String clave;

  @override
  Future<List<OutboxEntry>> load() async {
    final prefs = await SharedPreferences.getInstance();
    return decodeOutbox(prefs.getString(clave));
  }

  @override
  Future<void> save(List<OutboxEntry> entries) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(clave, encodeOutbox(entries));
  }
}
