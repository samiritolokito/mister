/// Repositorio **read-only** de inventario (Mister).
///
/// Cache en memoria de [InventarioItem]; sincroniza **solo lectura** vía
/// [AlmacenClient.stock] (`GET /api/inventory/stock`). **No** escribe stock,
/// **no** reserva en Almacén, **no** consume disponible; cantidades `int`
/// milésimas. En [ApiException] no rompe estado previo.
library;

import '../models/inventario_item.dart';
import 'almacen_client.dart';
import 'api_service.dart';

class InventarioRepository {
  /// Crea el repositorio con un [client] read-only.
  InventarioRepository(this.client);

  /// Cliente Almacén (solo `stock`).
  final AlmacenClient client;

  List<InventarioItem> _items = const <InventarioItem>[];
  DateTime? _syncEn;
  String? _lastError;

  /// Cache actual, read-only (no mutable, no afecta al estado interno).
  List<InventarioItem> get items => List<InventarioItem>.unmodifiable(_items);

  /// Última sincronización exitosa; `DateTime` **UTC** o `null`.
  DateTime? get syncEn => _syncEn;

  /// Último error de sincronización; `null` si no hay.
  String? get lastError => _lastError;

  /// `true` si hubo al menos una sincronización exitosa ([syncEn] != null).
  bool get synced => _syncEn != null;

  /// Instante actual; `_syncEn = now().toUtc()`. (Inyectable sobreescribiendo.)
  DateTime now() => DateTime.now();

  /// Sincroniza desde [client.stock].
  ///
  /// En éxito: reemplaza [_items], `_syncEn = now().toUtc()`, limpia
  /// [_lastError]. `query` se pasa a `client.stock(query: query)`.
  ///
  /// En [ApiException]: setea [_lastError] y **re-lanza**; `_items` y `_syncEn`
  /// no se tocan (no rompe estado previo). Read-only; no escribe ni reserva.
  Future<List<InventarioItem>> refresh({String? query}) async {
    try {
      final nuevos = await client.stock(query: query);
      _items = List<InventarioItem>.unmodifiable(nuevos);
      _syncEn = now().toUtc();
      _lastError = null;
      return items;
    } on ApiException catch (e) {
      _lastError = e.message;
      rethrow;
    }
  }

  /// Como [refresh], pero **no lanza**: si falla devuelve cache [_items]
  /// (+ [lastError]). Offline read.
  Future<List<InventarioItem>> load({String? query}) async {
    try {
      return await refresh(query: query);
    } on ApiException {
      return items; // _lastError ya seteado por refresh; cache intacta.
    } catch (e) {
      _lastError = e.toString();
      return items;
    }
  }

  /// Movimientos sincronizados (solo lectura), lista vacía si nunca se sincronizó.
  List<Map<String, dynamic>> _movements = const <Map<String, dynamic>>[];
  DateTime? _movementsSyncEn;
  String? _movementsError;

  /// Últimos movimientos leídos de Almacén (no modificable).
  List<Map<String, dynamic>> get movements =>
      List<Map<String, dynamic>>.unmodifiable(_movements);

  /// Instante UTC del último [syncMovements] correcto, o `null`.
  DateTime? get movementsSyncEn => _movementsSyncEn;

  /// Último error de [syncMovements], o `null`.
  String? get movementsError => _movementsError;

  /// Sincroniza movimientos (`GET /api/inventory/movements`), solo lectura.
  ///
  /// En éxito reemplaza [_movements] y fija [_movementsSyncEn]. En
  /// [ApiException] setea [_movementsError] y **re-lanza** sin perder los
  /// movimientos previos. No escribe inventario.
  Future<List<Map<String, dynamic>>> syncMovements({
    String? productId,
    DateTime? from,
    DateTime? to,
    int? limit,
  }) async {
    try {
      final nuevos = await client.movements(
        productId: productId,
        from: from,
        to: to,
        limit: limit,
      );
      _movements = List<Map<String, dynamic>>.unmodifiable(nuevos);
      _movementsSyncEn = now().toUtc();
      _movementsError = null;
      return movements;
    } on ApiException catch (e) {
      _movementsError = e.message;
      rethrow;
    }
  }

  /// Busca por `sku`, match **case-insensitive** con `trim`. `null` si no hay.
  InventarioItem? porSku(String sku) {
    final clave = _normalizarSku(sku);
    for (final item in _items) {
      if (_normalizarSku(item.sku) == clave) return item;
    }
    return null;
  }

  /// Busca `query` (trim, case-insensitive) en `sku` y `nombre`/`name`.
  /// Query vacía → todos. No muta.
  List<InventarioItem> buscar(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return items;
    return List<InventarioItem>.unmodifiable(
      _items.where((item) {
        final sku = item.sku.trim().toLowerCase();
        final nombre = item.name.trim().toLowerCase();
        return sku.contains(q) || nombre.contains(q);
      }).toList(),
    );
  }

  /// Items **bajo mínimo**: `availableMilli < minStockMilli`. No muta.
  List<InventarioItem> get bajoMinimo => List<InventarioItem>.unmodifiable(
    _items.where((item) => item.bajoMinimo).toList(),
  );

  /// Normaliza SKU: `trim` + minúsculas (case-insensitive).
  static String _normalizarSku(String sku) => sku.trim().toLowerCase();
}
