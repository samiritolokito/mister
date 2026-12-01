import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mister/core/almacen_client.dart';
import 'package:mister/core/api_service.dart';
import 'package:mister/core/inventario_repository.dart';
import 'package:mister/models/inventario_item.dart';

/// Construye un [InventarioItem] read-only.
InventarioItem item({
  String productId = '',
  String sku = '',
  String name = '',
  String unitCode = 'ud',
  int minStockMilli = 0,
  bool isActive = true,
  int onHandMilli = 0,
  int reservedMilli = 0,
  int availableMilli = 0,
  int baseCostCents = 0,
}) => InventarioItem(
  productId: productId,
  sku: sku,
  name: name,
  unitCode: unitCode,
  minStockMilli: minStockMilli,
  isActive: isActive,
  onHandMilli: onHandMilli,
  reservedMilli: reservedMilli,
  availableMilli: availableMilli,
  baseCostCents: baseCostCents,
);

void main() {
  group('InventarioRepository', () {
    test('estado inicial: vacío, sin syncEn, sin error, sin synced', () {
      final repo = InventarioRepository(FakeAlmacenClient());

      expect(repo.items, isEmpty);
      expect(repo.syncEn, isNull);
      expect(repo.lastError, isNull);
      expect(repo.synced, isFalse);
    });

    test('refresh reemplaza _items, fija syncEn UTC y limpia error', () async {
      final client = FakeAlmacenClient(
        resultado: <InventarioItem>[
          item(sku: 'A', name: 'Tornillo', availableMilli: 4000),
          item(sku: 'B', name: 'Tuerca', availableMilli: 2000),
        ],
      );
      final repo = InventarioRepository(client);

      // Sembrar un error previo para verificar que se limpia.
      client.error = const ApiException(statusCode: 0, message: 'sin red');
      await expectLater(repo.refresh(), throwsA(isA<ApiException>()));
      expect(repo.lastError, isNotNull);
      client.error = null;

      final before = DateTime.now().toUtc();
      final result = await repo.refresh(query: 'tornillo');
      final after = DateTime.now().toUtc();

      // `query` se pasa a client.stock.
      expect(client.ultimaQuery, 'tornillo');

      // Reemplaza, no acumula.
      expect(result.map((e) => e.sku), <String>['A', 'B']);
      expect(repo.items.map((e) => e.sku), <String>['A', 'B']);

      // syncEn UTC ~now.
      expect(repo.synced, isTrue);
      expect(repo.syncEn, isNotNull);
      expect(repo.syncEn!.isUtc, isTrue);
      expect(
        repo.syncEn!.millisecondsSinceEpoch,
        greaterThanOrEqualTo(before.millisecondsSinceEpoch),
      );
      expect(
        repo.syncEn!.millisecondsSinceEpoch,
        lessThanOrEqualTo(after.millisecondsSinceEpoch),
      );

      // Limpia error.
      expect(repo.lastError, isNull);

      // Segunda refresh reemplaza por completo.
      client.resultado = <InventarioItem>[item(sku: 'C', name: 'Arandela')];
      await repo.refresh();
      expect(repo.items.map((e) => e.sku), <String>['C']);
      expect(repo.items.length, 1);
    });

    test('refresh read-only: no muta disponible ni el input', () async {
      final fuente = <InventarioItem>[
        item(
          sku: 'A',
          availableMilli: 5000,
          reservedMilli: 1000,
          onHandMilli: 6000,
        ),
      ];
      final client = FakeAlmacenClient(resultado: fuente);
      final repo = InventarioRepository(client);

      await repo.refresh();

      final cached = repo.items.single;
      expect(cached.availableMilli, 5000); // no consume disponible
      expect(cached.reservedMilli, 1000); // no reserva
      expect(cached.onHandMilli, 6000); // no escribe stock
      expect(fuente.single.availableMilli, 5000); // input intacto
      // `items` read-only.
      expect(() => repo.items.add(item(sku: 'X')), throwsUnsupportedError);
    });

    test(
      'ApiException: re-lanza, preserva cache + syncEn, setea lastError',
      () async {
        final client = FakeAlmacenClient(
          resultado: <InventarioItem>[item(sku: 'A', name: 'Tornillo')],
        );
        final repo = InventarioRepository(client);

        await repo.refresh(); // sembrar cache
        final itemsPrev = repo.items;
        final syncEnPrev = repo.syncEn;

        client.error = const ApiException(
          statusCode: 0,
          code: 'network',
          message: 'sin red',
        );

        await expectLater(
          repo.refresh(),
          throwsA(
            isA<ApiException>()
                .having((e) => e.statusCode, 'statusCode', 0)
                .having((e) => e.code, 'code', 'network')
                .having((e) => e.message, 'message', 'sin red'),
          ),
        );

        // No rompe estado previo.
        expect(repo.items, itemsPrev);
        expect(repo.items.map((e) => e.sku), <String>['A']);
        expect(repo.syncEn, syncEnPrev);
        expect(repo.synced, isTrue);
        // Setea lastError.
        expect(repo.lastError, 'sin red');

        // Éxito posterior limpia error.
        client.error = null;
        await repo.refresh();
        expect(repo.lastError, isNull);
      },
    );

    test('load offline devuelve cache y no lanza (+ lastError)', () async {
      final client = FakeAlmacenClient(
        resultado: <InventarioItem>[item(sku: 'A', name: 'Tornillo')],
      );
      final repo = InventarioRepository(client);

      await repo.refresh(); // sembrar cache
      client.error = const ApiException(
        statusCode: 0,
        code: 'network',
        message: 'offline',
      );

      final result = await repo.load(); // no lanza

      expect(result.map((e) => e.sku), <String>['A']);
      expect(repo.items.map((e) => e.sku), <String>['A']); // cache intacta
      expect(repo.lastError, 'offline');
    });

    test('load offline sin cache devuelve vacío y no lanza', () async {
      final client = FakeAlmacenClient(
        error: const ApiException(statusCode: 0, message: 'offline'),
      );
      final repo = InventarioRepository(client);

      final result = await repo.load();

      expect(result, isEmpty);
      expect(repo.items, isEmpty);
      expect(repo.lastError, 'offline');
      expect(repo.synced, isFalse);
    });

    test('load propaga query a refresh', () async {
      final client = FakeAlmacenClient(
        resultado: <InventarioItem>[item(sku: 'A')],
      );
      final repo = InventarioRepository(client);

      await repo.load(query: 'filtro');

      expect(client.ultimaQuery, 'filtro');
    });

    test('porSku: match case-insensitive + trim', () async {
      final client = FakeAlmacenClient(
        resultado: <InventarioItem>[
          item(productId: 'p1', sku: 'SKU-1', name: 'Tornillo'),
          item(productId: 'p2', sku: 'sku-2', name: 'Tuerca'),
        ],
      );
      final repo = InventarioRepository(client);
      await repo.refresh();

      expect(repo.porSku('SKU-1')!.productId, 'p1');
      expect(repo.porSku('sku-1')!.productId, 'p1'); // case-insensitive
      expect(repo.porSku('  SKU-1  ')!.productId, 'p1'); // trim
      expect(repo.porSku('SKU-2')!.productId, 'p2');
      expect(repo.porSku('nope'), isNull);
      expect(repo.porSku(''), isNull);
    });

    test(
      'buscar: sku + nombre, case-insensitive, trim; vacío → todos',
      () async {
        final client = FakeAlmacenClient(
          resultado: <InventarioItem>[
            item(productId: 'p1', sku: 'SKU-1', name: 'Tornillo'),
            item(productId: 'p2', sku: 'SKU-2', name: 'Tuerca'),
            item(productId: 'p3', sku: 'OTHER', name: 'Tornillo grande'),
          ],
        );
        final repo = InventarioRepository(client);
        await repo.refresh();

        // por nombre, case-insensitive.
        expect(
          repo.buscar('tornillo').map((e) => e.productId).toSet(),
          <String>{'p1', 'p3'},
        );
        // por sku, case-insensitive + trim.
        expect(repo.buscar('  sku-2 ').map((e) => e.productId), <String>['p2']);
        // substring.
        expect(repo.buscar('TUER').map((e) => e.productId), <String>['p2']);
        // query vacía → todos.
        expect(repo.buscar('').length, 3);
        expect(repo.buscar('   ').length, 3);
        // sin match.
        expect(repo.buscar('zzz'), isEmpty);
        // no muta.
        expect(repo.items.length, 3);
      },
    );

    test('bajoMinimo: availableMilli < minStockMilli', () async {
      final client = FakeAlmacenClient(
        resultado: <InventarioItem>[
          item(sku: 'A', minStockMilli: 1000, availableMilli: 999), // bajo
          item(sku: 'B', minStockMilli: 1000, availableMilli: 1000), // == min
          item(sku: 'C', minStockMilli: 1000, availableMilli: 1001), // sobre
          item(sku: 'D', minStockMilli: 0, availableMilli: 0), // == min (0)
          item(sku: 'E', minStockMilli: 5000, availableMilli: 4999), // bajo
        ],
      );
      final repo = InventarioRepository(client);
      await repo.refresh();

      expect(repo.bajoMinimo.map((e) => e.sku).toSet(), <String>{'A', 'E'});
      // read-only: no consume disponible.
      expect(repo.porSku('A')!.availableMilli, 999);
      expect(repo.items.length, 5);
    });

    test('syncMovements: guarda movimientos, fija syncEn UTC', () async {
      final client = FakeAlmacenClient(
        movimientos: <Map<String, dynamic>>[
          <String, dynamic>{'id': 'm1', 'productId': 'p1'},
        ],
      );
      final repo = InventarioRepository(client);

      expect(repo.movements, isEmpty);
      expect(repo.movementsSyncEn, isNull);

      final before = DateTime.now().toUtc();
      final movimientos = await repo.syncMovements(productId: 'p1', limit: 10);

      expect(movimientos.single['id'], 'm1');
      expect(repo.movementsSyncEn, isNotNull);
      expect(repo.movementsSyncEn!.isUtc, isTrue);
      expect(
        repo.movementsSyncEn!.millisecondsSinceEpoch,
        greaterThanOrEqualTo(before.millisecondsSinceEpoch),
      );
      expect(client.ultimoProductId, 'p1');
      expect(client.ultimoLimit, 10);
      expect(repo.movementsError, isNull);
    });

    test('syncMovements en error: re-lanza, conserva previos', () async {
      final client = FakeAlmacenClient(
        movimientos: <Map<String, dynamic>>[
          <String, dynamic>{'id': 'm1'},
        ],
      );
      final repo = InventarioRepository(client);
      await repo.syncMovements();
      final previo = repo.movementsSyncEn;

      client.error = const ApiException(statusCode: 0, message: 'sin red');
      await expectLater(repo.syncMovements(), throwsA(isA<ApiException>()));

      expect(repo.movementsError, 'sin red');
      expect(repo.movements.single['id'], 'm1');
      expect(repo.movementsSyncEn, previo);
    });
  });
}

/// [AlmacenClient] fake **sin red**: `stock` devuelve [resultado] o lanza
/// [error]. Construido sobre un [FakeApiService]; nunca llama `api.get`.
class FakeAlmacenClient extends AlmacenClient {
  FakeAlmacenClient({
    List<InventarioItem> resultado = const <InventarioItem>[],
    List<Map<String, dynamic>> movimientos = const <Map<String, dynamic>>[],
    this.error,
  }) : resultado = List<InventarioItem>.from(resultado),
       movimientos = List<Map<String, dynamic>>.from(movimientos),
       super(FakeApiService());

  /// Resultado que devuelve `stock`.
  List<InventarioItem> resultado;

  /// Resultado que devuelve `movements`.
  List<Map<String, dynamic>> movimientos;

  /// Si != null, `stock`/`movements` lanzan este [ApiException].
  ApiException? error;

  /// Nº de llamadas a `stock`.
  int llamadas = 0;

  /// Último `query` recibido.
  String? ultimaQuery;

  /// Último `productId`/`limit` recibidos por `movements`.
  String? ultimoProductId;
  int? ultimoLimit;

  @override
  Future<List<InventarioItem>> stock({String? query}) async {
    llamadas++;
    ultimaQuery = query;
    final e = error;
    if (e != null) throw e;
    return List<InventarioItem>.from(resultado);
  }

  @override
  Future<List<Map<String, dynamic>>> movements({
    String? productId,
    DateTime? from,
    DateTime? to,
    int? limit,
  }) async {
    ultimoProductId = productId;
    ultimoLimit = limit;
    final e = error;
    if (e != null) throw e;
    return List<Map<String, dynamic>>.from(movimientos);
  }
}

/// [ApiService] fake **sin red**: `get` devuelve `[]` y nunca hace HTTP.
class FakeApiService extends ApiService {
  FakeApiService()
    : super(baseUrl: 'http://almacen.test:8787', token: 'supervisor');

  @override
  Future<http.Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async => http.Response('[]', 200);
}
