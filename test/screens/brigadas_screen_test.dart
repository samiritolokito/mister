import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mister/core/almacen_client.dart';
import 'package:mister/core/api_service.dart';
import 'package:mister/core/brigada_repository.dart';
import 'package:mister/models/brigada.dart';
import 'package:mister/screens/brigadas_screen.dart';

void main() {
  late FakeAlmacenClient client;
  late BrigadaRepository repo;

  Brigada brigada(String id, String nombre, {String? responsable}) => Brigada(
    id: id,
    name: nombre,
    supervisorName: responsable,
    createdAt: DateTime.utc(2024, 1, 1),
  );

  setUp(() {
    client = FakeAlmacenClient(<Brigada>[
      brigada('b1', 'Alfa', responsable: 'Ana'),
      brigada('b2', 'Beta'),
    ]);
    repo = BrigadaRepository(client);
  });

  Future<void> pumpPantalla(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(home: BrigadasScreen(repository: repo)),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('estado inicial vacío y sin sincronizar', (tester) async {
    await pumpPantalla(tester);

    expect(find.text('Sin brigadas que mostrar'), findsOneWidget);
    expect(find.text('Sin sincronizar'), findsOneWidget);
  });

  testWidgets('sincronizar lista brigadas de Almacén', (tester) async {
    await pumpPantalla(tester);

    await tester.tap(find.byKey(const Key('brigadas-sincronizar')));
    await tester.pumpAndSettle();

    expect(find.text('Alfa'), findsOneWidget);
    expect(find.text('Beta'), findsOneWidget);
    expect(find.textContaining('Sincronizado'), findsOneWidget);
    expect(find.text('2 en total'), findsOneWidget);
    expect(client.llamadas, 1);
    expect(repo.items.every((b) => b.esDeAlmacen), isTrue);
  });

  testWidgets('sync fallido muestra aviso y conserva datos locales', (
    tester,
  ) async {
    client.error = const ApiException(
      statusCode: 0,
      code: 'network',
      message: 'Sin red',
    );

    await pumpPantalla(tester);
    await tester.tap(find.byKey(const Key('brigadas-sincronizar')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Sin conexión: Sin red'), findsOneWidget);
    expect(find.text('Sin sincronizar'), findsOneWidget);
  });

  testWidgets('alta local con validación de nombre', (tester) async {
    await pumpPantalla(tester);

    await tester.tap(find.byKey(const Key('brigadas-nueva')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('brigada-guardar')));
    await tester.pumpAndSettle();
    expect(find.text('El nombre es obligatorio'), findsOneWidget);
    expect(repo.items, isEmpty);

    await tester.enterText(find.byKey(const Key('brigada-nombre')), 'Gamma');
    await tester.enterText(
      find.byKey(const Key('brigada-responsable')),
      'Luis',
    );
    await tester.tap(find.byKey(const Key('brigada-guardar')));
    await tester.pumpAndSettle();

    expect(repo.items.single.name, 'Gamma');
    expect(repo.items.single.supervisorName, 'Luis');
    expect(repo.items.single.esDeMister, isTrue);
    expect(find.text('Gamma'), findsOneWidget);
  });

  testWidgets('detalle y desactivar (CRUD local)', (tester) async {
    await pumpPantalla(tester);
    await tester.tap(find.byKey(const Key('brigadas-sincronizar')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Alfa'));
    await tester.pumpAndSettle();

    expect(find.text('Responsable: Ana'), findsOneWidget);
    expect(find.text('Origen: almacen'), findsOneWidget);
    expect(find.text('Estado: Activa'), findsOneWidget);

    await tester.tap(find.text('Desactivar'));
    await tester.pumpAndSettle();

    expect(repo.porId('b1')!.isActive, isFalse);
    expect(find.textContaining('Inactiva'), findsOneWidget);
  });

  testWidgets('búsqueda filtra por nombre', (tester) async {
    await pumpPantalla(tester);
    await tester.tap(find.byKey(const Key('brigadas-sincronizar')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('brigadas-busqueda')), 'beta');
    await tester.pumpAndSettle();

    expect(find.text('Beta'), findsOneWidget);
    expect(find.text('Alfa'), findsNothing);
  });
}

class FakeAlmacenClient extends AlmacenClient {
  FakeAlmacenClient(this.brigadasRemotas) : super(ApiService());

  final List<Brigada> brigadasRemotas;
  ApiException? error;
  int llamadas = 0;

  @override
  Future<List<Brigada>> brigades() async {
    llamadas++;
    final err = error;
    if (err != null) throw err;
    return brigadasRemotas;
  }
}
