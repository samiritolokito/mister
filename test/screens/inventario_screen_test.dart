import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mister/core/almacen_client.dart';
import 'package:mister/core/api_service.dart';
import 'package:mister/core/inventario_repository.dart';
import 'package:mister/models/inventario_item.dart';
import 'package:mister/screens/inventario_screen.dart';

void main() {
  late InventarioRepository repo;
  late FakeAlmacenClient client;

  InventarioItem item({
    required String productId,
    required String sku,
    required String nombre,
    required int disponible,
    required int reservado,
    required int minimo,
    required int stock,
  }) => InventarioItem(
    productId: productId,
    sku: sku,
    name: nombre,
    unitCode: 'ud',
    minStockMilli: minimo,
    isActive: true,
    onHandMilli: stock,
    reservedMilli: reservado,
    availableMilli: disponible,
  );

  setUp(() {
    client = FakeAlmacenClient(<InventarioItem>[
      item(
        productId: 'p1',
        sku: 'SKU-1',
        nombre: 'Tornillo',
        disponible: 4000,
        reservado: 1000,
        minimo: 5000,
        stock: 5000,
      ),
      item(
        productId: 'p2',
        sku: 'SKU-2',
        nombre: 'Cemento',
        disponible: 9000,
        reservado: 0,
        minimo: 1000,
        stock: 9000,
      ),
    ]);
    repo = InventarioRepository(client);
  });

  Future<void> pumpPantalla(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(home: InventarioScreen(repository: repo)),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('lista inventario, formato milésimas y alerta bajo mínimo', (
    tester,
  ) async {
    await pumpPantalla(tester);

    expect(find.text('Tornillo'), findsOneWidget);
    expect(find.text('Cemento'), findsOneWidget);
    expect(find.textContaining('SKU SKU-1'), findsOneWidget);
    expect(find.textContaining('Disponible 4.000'), findsOneWidget);
    expect(find.textContaining('Reservado 1.000'), findsOneWidget);
    expect(find.textContaining('Mín 5.000'), findsOneWidget);
    expect(find.textContaining('Stock 5.000'), findsOneWidget);
    expect(find.text('Bajo mínimo'), findsOneWidget);
    expect(find.textContaining('Sincronizado'), findsOneWidget);
  });

  testWidgets('búsqueda por nombre y SKU (case-insensitive)', (tester) async {
    await pumpPantalla(tester);

    await tester.enterText(
      find.byKey(const Key('inventario-busqueda')),
      'cemento',
    );
    await tester.pumpAndSettle();

    expect(find.text('Cemento'), findsOneWidget);
    expect(find.text('Tornillo'), findsNothing);

    await tester.enterText(
      find.byKey(const Key('inventario-busqueda')),
      'sku-1',
    );
    await tester.pumpAndSettle();

    expect(find.text('Tornillo'), findsOneWidget);
    expect(find.text('Cemento'), findsNothing);
  });

  testWidgets('filtro solo alertas', (tester) async {
    await pumpPantalla(tester);

    await tester.tap(find.byKey(const Key('inventario-filtro-alertas')));
    await tester.pumpAndSettle();

    expect(find.text('Tornillo'), findsOneWidget);
    expect(find.text('Cemento'), findsNothing);

    await tester.tap(find.byKey(const Key('inventario-filtro-alertas')));
    await tester.pumpAndSettle();

    expect(find.text('Cemento'), findsOneWidget);
  });

  testWidgets('refrescar vuelve a sincronizar', (tester) async {
    await pumpPantalla(tester);
    expect(client.llamadas, 1);

    await tester.tap(find.byKey(const Key('inventario-refrescar')));
    await tester.pumpAndSettle();

    expect(client.llamadas, 2);
  });

  testWidgets('sin conexión: muestra caché y aviso', (tester) async {
    client.error = const ApiException(
      statusCode: 0,
      code: 'network',
      message: 'Sin red',
    );

    await pumpPantalla(tester);

    expect(find.textContaining('Sin conexión: Sin red'), findsOneWidget);
    expect(find.text('Sin inventario que mostrar'), findsOneWidget);
    expect(find.text('Sin sincronizar'), findsOneWidget);
  });

  testWidgets('sin resultados de búsqueda muestra estado vacío', (
    tester,
  ) async {
    await pumpPantalla(tester);

    await tester.enterText(
      find.byKey(const Key('inventario-busqueda')),
      'no-existe',
    );
    await tester.pumpAndSettle();

    expect(find.text('Sin inventario que mostrar'), findsOneWidget);
  });
}

class FakeAlmacenClient extends AlmacenClient {
  FakeAlmacenClient(this._items) : super(ApiService());

  final List<InventarioItem> _items;
  ApiException? error;
  int llamadas = 0;

  @override
  Future<List<InventarioItem>> stock({String? query}) async {
    llamadas++;
    final err = error;
    if (err != null) throw err;
    return _items;
  }
}
