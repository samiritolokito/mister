import 'package:flutter_test/flutter_test.dart';
import 'package:mister/models/inventario_item.dart';

/// JSON real de `StockLevel` de Almacén (`StockLevel.toJson`, camelCase),
/// con `syncEn` opcional de Mister.
const Map<String, dynamic> stockLevelJsonReal = <String, dynamic>{
  'productId': 'prod-123',
  'sku': 'CABLE-UTP-5E',
  'name': 'Cable UTP Cat5e',
  'unitCode': 'm',
  'minStockMilli': 5000,
  'isActive': true,
  'onHandMilli': 12345,
  'reservedMilli': 2345,
  'availableMilli': 10000,
  'baseCostCents': 189,
};

void main() {
  group('InventarioItem.fromJson', () {
    test('StockLevel real de Almacén', () {
      final item = InventarioItem.fromJson(stockLevelJsonReal);

      expect(item.productId, 'prod-123');
      expect(item.sku, 'CABLE-UTP-5E');
      expect(item.name, 'Cable UTP Cat5e');
      expect(item.unitCode, 'm');
      expect(item.minStockMilli, 5000);
      expect(item.isActive, isTrue);
      expect(item.onHandMilli, 12345);
      expect(item.reservedMilli, 2345);
      expect(item.availableMilli, 10000);
      expect(item.baseCostCents, 189);
      expect(item.syncEn, isNull); // StockLevel no trae syncEn

      // Cantidades int, nunca double.
      expect(item.minStockMilli, isA<int>());
      expect(item.onHandMilli, isA<int>());
      expect(item.reservedMilli, isA<int>());
      expect(item.availableMilli, isA<int>());
      expect(item.baseCostCents, isA<int>());
    });

    test('StockLevel real sin baseCostCents + syncEn UTC', () {
      final item = InventarioItem.fromJson(<String, dynamic>{
        ...stockLevelJsonReal,
        'baseCostCents': null,
        'syncEn': '2026-11-29T10:15:30Z',
      });

      expect(item.baseCostCents, 0);
      expect(item.syncEn, DateTime.utc(2026, 11, 29, 10, 15, 30));
      expect(item.syncEn!.isUtc, isTrue);
    });

    test('defaults: mapa vacío y campos ausentes/inválidos', () {
      const vacio = InventarioItem();
      expect(InventarioItem.fromJson(const <String, dynamic>{}), vacio);

      final parcial = InventarioItem.fromJson(<String, dynamic>{
        'sku': 'X',
        'minStockMilli': 'no-es-int',
        'isActive': 'garbage',
        'onHandMilli': null,
        'syncEn': 'no-es-fecha',
        'extraIgnorado': 123,
      });
      expect(parcial.sku, 'X');
      expect(parcial.productId, '');
      expect(parcial.name, '');
      expect(parcial.unitCode, '');
      expect(parcial.minStockMilli, 0);
      expect(parcial.isActive, isFalse);
      expect(parcial.onHandMilli, 0);
      expect(parcial.reservedMilli, 0);
      expect(parcial.availableMilli, 0);
      expect(parcial.baseCostCents, 0);
      expect(parcial.syncEn, isNull);
    });

    test('parsing robusto: int desde num/String, bool, DateTime.tryParse', () {
      final item = InventarioItem.fromJson(<String, dynamic>{
        ...stockLevelJsonReal,
        'minStockMilli': '5000', // int desde String
        'onHandMilli': 12345.0, // num entero-valuado
        'reservedMilli': '2345', // int desde String
        'availableMilli': 10000.0, // num entero-valuado
        'baseCostCents': '189',
        'isActive': 'true', // bool robusto
      });
      expect(item.minStockMilli, 5000);
      expect(item.onHandMilli, 12345);
      expect(item.reservedMilli, 2345);
      expect(item.availableMilli, 10000);
      expect(item.baseCostCents, 189);
      expect(item.isActive, isTrue);

      // bool desde num / String '1'/'0'
      expect(
        InventarioItem.fromJson(<String, dynamic>{'isActive': 1}).isActive,
        isTrue,
      );
      expect(
        InventarioItem.fromJson(<String, dynamic>{'isActive': '1'}).isActive,
        isTrue,
      );
      expect(
        InventarioItem.fromJson(<String, dynamic>{'isActive': 0}).isActive,
        isFalse,
      );
      expect(
        InventarioItem.fromJson(<String, dynamic>{'isActive': 'false'})
            .isActive,
        isFalse,
      );

      // fracciones NO truncan cantidades int → default
      expect(
        InventarioItem.fromJson(<String, dynamic>{'onHandMilli': 1.5})
            .onHandMilli,
        0,
      );
      expect(
        InventarioItem.fromJson(<String, dynamic>{'onHandMilli': '1.5'})
            .onHandMilli,
        0,
      );

      // syncEn con offset se normaliza a UTC
      final conOffset = InventarioItem.fromJson(<String, dynamic>{
        'syncEn': '2026-11-29T12:15:30+02:00',
      });
      expect(conOffset.syncEn, DateTime.utc(2026, 11, 29, 10, 15, 30));
      expect(conOffset.syncEn!.isUtc, isTrue);
    });

    test('aliases PLAN §4 en JSON (nombre/unidad/stockMilli…)', () {
      final item = InventarioItem.fromJson(<String, dynamic>{
        'productId': 'p',
        'sku': 's',
        'nombre': 'Tornillo',
        'unidad': 'pza',
        'stockMilli': 1000,
        'reservadoMilli': 250,
        'disponibleMilli': 750,
        'minStockMilli': 500,
      });
      expect(item.name, 'Tornillo');
      expect(item.unitCode, 'pza');
      expect(item.onHandMilli, 1000);
      expect(item.reservedMilli, 250);
      expect(item.availableMilli, 750);
    });
  });

  group('getters espejo read-only', () {
    const item = InventarioItem(
      productId: 'p',
      sku: 's',
      name: 'Cable UTP Cat5e',
      unitCode: 'm',
      minStockMilli: 5000,
      isActive: true,
      onHandMilli: 12345,
      reservedMilli: 2345,
      availableMilli: 10000,
      baseCostCents: 189,
    );

    test('stockMilli/reservadoMilli/disponibleMilli', () {
      expect(item.stockMilli, item.onHandMilli);
      expect(item.reservadoMilli, item.reservedMilli);
      expect(item.disponibleMilli, item.availableMilli);
    });

    test('nombre/unidad/minStock', () {
      expect(item.nombre, item.name);
      expect(item.unidad, item.unitCode);
      expect(item.minStock, item.minStockMilli);
    });

    test('bajoMinimo == disponibleMilli < minStockMilli', () {
      expect(item.bajoMinimo, isFalse); // 10000 !< 5000
      expect(
        const InventarioItem(
          minStockMilli: 5000,
          availableMilli: 4999,
        ).bajoMinimo,
        isTrue,
      );
      expect(
        const InventarioItem(
          minStockMilli: 5000,
          availableMilli: 5000,
        ).bajoMinimo,
        isFalse,
      );
    });
  });

  group('toJson / roundtrip', () {
    test('roundtrip JSON', () {
      final original = InventarioItem.fromJson(<String, dynamic>{
        ...stockLevelJsonReal,
        'syncEn': '2026-11-29T10:15:30.000Z',
      });

      final json = original.toJson();
      final restored = InventarioItem.fromJson(json);

      expect(restored, original);
      expect(restored.toJson(), json);
      expect(json['syncEn'], '2026-11-29T10:15:30.000Z');
      // No existe unitPriceCents.
      expect(json.containsKey('unitPriceCents'), isFalse);
    });

    test('roundtrip con syncEn null y defaults', () {
      const original = InventarioItem(sku: 'X', availableMilli: 10);
      final restored = InventarioItem.fromJson(original.toJson());
      expect(restored, original);
      expect(restored.syncEn, isNull);
      expect(original.toJson()['syncEn'], isNull);
    });

    test('syncEn se emite UTC ISO-8601', () {
      final item = InventarioItem(
        syncEn: DateTime.parse('2026-11-29T12:15:30+02:00'),
      );
      expect(item.toJson()['syncEn'], '2026-11-29T10:15:30.000Z');
    });
  });

  test('const constructor + inmutable', () {
    const a = InventarioItem(sku: 'X', onHandMilli: 1000);
    const b = InventarioItem(sku: 'X', onHandMilli: 1000);
    expect(a, b);
    expect(a.hashCode, b.hashCode);
  });
}
