/// Repositorio de brigadas (Mister).
///
/// **Store propio + sync con Almacén.**
///
/// - Store **propio** en memoria ([_items]); CRUD local **sin tocar Almacén**
///   (nunca hace POST/PUT, solo lectura `GET /api/brigades` vía [sync]).
/// - [sync] lee `client.brigades()` (`GET /api/brigades` de Almacén) y hace
///   **upsert** por `almacenId`/`id`, marcando `origen = almacen`.
/// - **Conserva brigadas locales**: los registros `origen = mister` sin
///   `almacenId` nunca se pisan ni se borran por el sync; nada se borra salvo
///   [remove] explícito.
/// - **Offline capaz**: ante [ApiException] en [sync], guarda `lastError`,
///   re-lanza y el cache se mantiene; [load] devuelve el cache local.
/// - [syncEn]: instante UTC del último sync correcto.
library;

import 'almacen_client.dart';
import 'api_service.dart';
import '../models/brigada.dart';

/// Repositorio local de [Brigada] con sync de lectura contra Almacén.
class BrigadaRepository {
  /// Crea el repositorio con el [AlmacenClient] usado para sync (solo lectura).
  BrigadaRepository(this.client);

  /// Cliente de Almacén (read-only). Nunca se usa para escribir.
  final AlmacenClient client;

  /// Store propio en memoria.
  final List<Brigada> _items = <Brigada>[];

  /// Instante UTC del último [sync] correcto, o `null`.
  DateTime? _syncEn;

  /// Último [ApiException] capturado en [sync], o `null`.
  ApiException? _lastError;

  /// Brigadas actuales (store propio + sincronizadas). No modificable.
  List<Brigada> get items => List<Brigada>.unmodifiable(_items);

  /// Instante UTC del último sync correcto, o `null` si nunca sincronizó.
  DateTime? get syncEn => _syncEn;

  /// Último error de sync ([ApiException]), o `null`. Se limpia al re-sync.
  ApiException? get lastError => _lastError;

  // ---------------------------------------------------------------------------
  // Sync con Almacén (solo lectura; **no** se escribe hacia Almacén)
  // ---------------------------------------------------------------------------

  /// Sincroniza desde Almacén: `client.brigades()`.
  ///
  /// **Upsert** por `almacenId`/`id`: si una brigada remota coincide con una
  /// existente (`almacenId == clave` o `id == clave`, donde `clave =
  /// remota.almacenId ?? remota.id`) se reemplaza; si no, se agrega. Se marca
  /// `origen = almacen` y `almacenId`. **Conserva** brigadas locales
  /// (`origen = mister` sin `almacenId`); no se borra nada. Fija [_syncEn].
  ///
  /// Ante [ApiException]: setea [lastError] y **re-lanza**; el cache local
  /// queda intacto y [syncEn] no cambia.
  Future<List<Brigada>> sync() async {
    final List<Brigada> remotas;
    try {
      remotas = await client.brigades();
    } on ApiException catch (e) {
      _lastError = e;
      rethrow;
    }

    for (final remota in remotas) {
      _upsert(remota);
    }

    _syncEn = DateTime.now().toUtc();
    _lastError = null;
    return items;
  }

  /// Carga offline: devuelve el **cache** local ([_items]); no toca red ni
  /// Almacén. Funciona sin conexión.
  List<Brigada> load() => items;

  /// Upsert de una brigada remota por `almacenId`/`id`, `origen = almacen`.
  void _upsert(Brigada remota) {
    final clave = (remota.almacenId != null && remota.almacenId!.isNotEmpty)
        ? remota.almacenId!
        : remota.id;

    final sincronizada = remota.copyWith(
      almacenId: clave,
      origen: Brigada.origenAlmacen,
    );

    final index = _indiceDe(remota);
    if (index >= 0) {
      _items[index] = sincronizada;
    } else {
      _items.add(sincronizada);
    }
  }

  /// Índice en [_items] que coincide con [remota] por `almacenId`/`id`, o `-1`.
  ///
  /// Las brigadas locales puras (`origen = mister` sin `almacenId`) **nunca**
  /// coinciden: se conservan.
  int _indiceDe(Brigada remota) {
    final claves = <String>{
      remota.id,
      if (remota.almacenId != null) remota.almacenId!,
    }.where((k) => k.isNotEmpty).toSet();

    return _items.indexWhere((b) {
      if (_esLocalPura(b)) return false;
      return claves.any((k) => b.almacenId == k || b.id == k);
    });
  }

  /// `true` si es brigada local pura (`origen = mister` sin `almacenId`).
  bool _esLocalPura(Brigada b) =>
      b.origen == Brigada.origenMister &&
      (b.almacenId == null || b.almacenId!.isEmpty);

  // ---------------------------------------------------------------------------
  // CRUD local (store propio; **no toca Almacén**, no POST)
  // ---------------------------------------------------------------------------

  /// Agrega [brigada] al store local. No toca Almacén. Devuelve lo agregado.
  Brigada add(Brigada brigada) {
    _items.add(brigada);
    return brigada;
  }

  /// Actualiza la brigada con el mismo `id`. No toca Almacén.
  ///
  /// Devuelve `true` si existía y se reemplazó; `false` si no se encontró.
  bool update(Brigada brigada) {
    final index = _items.indexWhere((b) => b.id == brigada.id);
    if (index < 0) return false;
    _items[index] = brigada;
    return true;
  }

  /// Elimina la brigada con [id] del store local. No toca Almacén.
  ///
  /// Devuelve `true` si existía y se eliminó.
  bool remove(String id) {
    final index = _items.indexWhere((b) => b.id == id);
    if (index < 0) return false;
    _items.removeAt(index);
    return true;
  }

  /// Brigada por [id], o `null`.
  Brigada? porId(String id) {
    for (final b in _items) {
      if (b.id == id) return b;
    }
    return null;
  }

  /// Brigadas activas (`isActive`). No modificable.
  List<Brigada> activas() =>
      _items.where((b) => b.isActive).toList(growable: false);

  /// Busca brigadas por texto [query] (case-insensitive, `trim`).
  ///
  /// Query vacía devuelve todas. Busca en `id`, `name`, `supervisorName`,
  /// `phone`, `notes` y `almacenId`. No modificable.
  List<Brigada> buscar(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return items;
    return _items.where((b) => _coincideTexto(b, q)).toList(growable: false);
  }

  bool _coincideTexto(Brigada b, String q) {
    bool contiene(String? s) => s != null && s.toLowerCase().contains(q);
    return contiene(b.id) ||
        contiene(b.name) ||
        contiene(b.supervisorName) ||
        contiene(b.phone) ||
        contiene(b.notes) ||
        contiene(b.almacenId);
  }
}
