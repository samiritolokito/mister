/// Espejo read-only de `StockLevel` de Almacén (PLAN §4: `InventarioItem`).
///
/// Cantidades en milésimas **`int`, nunca `double`**.
///
/// Parseo robusto en [InventarioItem.fromJson]:
/// - `int` desde `num`/`String` (solo valores enteros; no trunca fracciones;
///   no-finito o inválido → valor por defecto).
/// - `bool` desde `bool`/`num`/`String` (`true`/`1`/`yes`/`si`/`sí`…).
/// - `syncEn` con [DateTime.tryParse], normalizado a **UTC**; inválido → `null`.
/// - Claves extra ignoradas; campos ausentes/inválidos → valor por defecto.
///
/// `unitPriceCents` **no existe** aquí; costo base = [baseCostCents].
class InventarioItem {
  final String productId;
  final String sku;
  final String name;
  final String unitCode;
  final int minStockMilli;
  final bool isActive;
  final int onHandMilli;
  final int reservedMilli;
  final int availableMilli;
  final int baseCostCents;

  /// Última sincronización; `DateTime` **UTC ISO-8601** opcional. `syncEn`.
  final DateTime? syncEn;

  const InventarioItem({
    this.productId = '',
    this.sku = '',
    this.name = '',
    this.unitCode = '',
    this.minStockMilli = 0,
    this.isActive = false,
    this.onHandMilli = 0,
    this.reservedMilli = 0,
    this.availableMilli = 0,
    this.baseCostCents = 0,
    this.syncEn,
  });

  // --- Alias del espejo read-only (PLAN §4) ---
  /// `stockMilli` == existencia física ([onHandMilli]).
  int get stockMilli => onHandMilli;

  /// `reservadoMilli` == reservado ([reservedMilli]).
  int get reservadoMilli => reservedMilli;

  /// `disponibleMilli` == disponible del server ([availableMilli]).
  int get disponibleMilli => availableMilli;

  /// `nombre` == [name].
  String get nombre => name;

  /// `unidad` == [unitCode].
  String get unidad => unitCode;

  /// `minStock` == [minStockMilli].
  int get minStock => minStockMilli;

  /// `bajoMinimo` == disponible por debajo del mínimo.
  bool get bajoMinimo => availableMilli < minStockMilli;

  factory InventarioItem.fromJson(Map<String, dynamic> json) => InventarioItem(
    productId: _str(json['productId']),
    sku: _str(json['sku']),
    name: _str(json['name'] ?? json['nombre']),
    unitCode: _str(json['unitCode'] ?? json['unidad']),
    minStockMilli: _int(json['minStockMilli'] ?? json['minStock']),
    isActive: _bool(json['isActive']),
    onHandMilli: _int(json['onHandMilli'] ?? json['stockMilli']),
    reservedMilli: _int(json['reservedMilli'] ?? json['reservadoMilli']),
    availableMilli: _int(json['availableMilli'] ?? json['disponibleMilli']),
    baseCostCents: _int(json['baseCostCents']),
    syncEn: _date(json['syncEn']),
  );

  /// Claves espejo de `StockLevel` + `syncEn`. `syncEn` UTC ISO-8601 o `null`.
  Map<String, Object?> toJson() => <String, Object?>{
    'productId': productId,
    'sku': sku,
    'name': name,
    'unitCode': unitCode,
    'minStockMilli': minStockMilli,
    'isActive': isActive,
    'onHandMilli': onHandMilli,
    'reservedMilli': reservedMilli,
    'availableMilli': availableMilli,
    'baseCostCents': baseCostCents,
    'syncEn': syncEn?.toUtc().toIso8601String(),
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is InventarioItem &&
          runtimeType == other.runtimeType &&
          productId == other.productId &&
          sku == other.sku &&
          name == other.name &&
          unitCode == other.unitCode &&
          minStockMilli == other.minStockMilli &&
          isActive == other.isActive &&
          onHandMilli == other.onHandMilli &&
          reservedMilli == other.reservedMilli &&
          availableMilli == other.availableMilli &&
          baseCostCents == other.baseCostCents &&
          syncEn == other.syncEn;

  @override
  int get hashCode => Object.hash(
    productId,
    sku,
    name,
    unitCode,
    minStockMilli,
    isActive,
    onHandMilli,
    reservedMilli,
    availableMilli,
    baseCostCents,
    syncEn,
  );

  @override
  String toString() =>
      'InventarioItem(productId: $productId, sku: $sku, name: $name, '
      'unitCode: $unitCode, minStockMilli: $minStockMilli, '
      'isActive: $isActive, onHandMilli: $onHandMilli, '
      'reservedMilli: $reservedMilli, availableMilli: $availableMilli, '
      'baseCostCents: $baseCostCents, syncEn: $syncEn)';

  // --- Parseo robusto ---

  static String _str(Object? value) => value == null ? '' : value.toString();

  /// `int` estricto: acepta `int`, `num` entero-valuado y `String` con entero
  /// (o decimal entero-valuado); fracción/no-finito/inválido → [fallback].
  static int _int(Object? value, [int fallback = 0]) {
    if (value == null) return fallback;
    if (value is int) return value;
    if (value is num) {
      if (!value.isFinite) return fallback;
      if (value.toDouble() != value.truncateToDouble()) return fallback;
      return value.toInt();
    }
    if (value is String) {
      final s = value.trim();
      if (s.isEmpty) return fallback;
      final i = int.tryParse(s);
      if (i != null) return i;
      final d = double.tryParse(s);
      if (d != null && d.isFinite && d == d.truncateToDouble()) {
        return d.toInt();
      }
      return fallback;
    }
    return fallback;
  }

  static bool _bool(Object? value, [bool fallback = false]) {
    if (value == null) return fallback;
    if (value is bool) return value;
    if (value is num) return value.isFinite && value != 0;
    if (value is String) {
      switch (value.trim().toLowerCase()) {
        case 'true':
        case '1':
        case 'yes':
        case 'si':
        case 'sí':
          return true;
        case 'false':
        case '0':
        case 'no':
        case '':
          return false;
      }
      return fallback;
    }
    return fallback;
  }

  static DateTime? _date(Object? value) {
    if (value == null) return null;
    if (value is DateTime) return value.toUtc();
    if (value is String) {
      final s = value.trim();
      if (s.isEmpty) return null;
      return DateTime.tryParse(s)?.toUtc();
    }
    return null;
  }
}
