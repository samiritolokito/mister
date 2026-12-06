import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:mister/core/api_service.dart';
import 'package:mister/core/app_state.dart';
import 'package:mister/widgets/app_shell.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late AppState estado;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    estado = AppState(api: FakeApiService());
    estado.authed = true;
    estado.role = 'supervisor';
    estado.user = <String, dynamic>{'username': 'ana'};
  });

  Future<void> pumpShell(WidgetTester tester, {Size? tamano}) async {
    if (tamano != null) {
      tester.view.physicalSize = tamano;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }
    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: estado,
        child: const MaterialApp(home: AppShell()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder destino(String etiqueta, Type tipo) =>
      find.descendant(of: find.byType(tipo), matching: find.text(etiqueta));

  testWidgets('móvil: NavigationBar y navegación entre secciones', (
    tester,
  ) async {
    await pumpShell(tester);

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);

    await tester.tap(destino('Inventario', NavigationBar));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('inventario-busqueda')), findsOneWidget);

    await tester.tap(destino('Brigadas', NavigationBar));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('brigadas-nueva')), findsOneWidget);

    await tester.tap(destino('Cuenta', NavigationBar));
    await tester.pumpAndSettle();
    expect(find.text('ana'), findsOneWidget);
    expect(find.text('Rol: supervisor'), findsOneWidget);
    expect(find.byKey(const Key('cuenta-logout')), findsOneWidget);
  });

  testWidgets('escritorio: NavigationRail en pantallas anchas', (tester) async {
    await pumpShell(tester, tamano: const Size(1200, 800));

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);

    await tester.tap(destino('Brigadas', NavigationRail));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('brigadas-nueva')), findsOneWidget);
  });

  testWidgets('logout desde Cuenta limpia la sesión', (tester) async {
    await pumpShell(tester);

    await tester.tap(destino('Cuenta', NavigationBar));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('cuenta-logout')));
    await tester.pumpAndSettle();

    expect(estado.authed, isFalse);
  });

  testWidgets('muestra badge con los envíos offline pendientes', (
    tester,
  ) async {
    await estado.outbox.encolarRecepcion(<String, Object?>{'id': 'REC-1'});

    await pumpShell(tester);

    expect(
      find.descendant(of: find.byType(NavigationBar), matching: find.text('1')),
      findsOneWidget,
    );
  });
}

/// Fake sin red: cualquier `get` devuelve `{}`.
class FakeApiService extends ApiService {
  FakeApiService() : super(baseUrl: 'http://almacen.test:8787', token: 'tok');

  @override
  Future<http.Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async => http.Response(jsonEncode(<String, dynamic>{}), 200);

  @override
  Future<http.Response> post(
    String path, [
    Object? body,
    Map<String, dynamic>? queryParameters,
  ]) async => http.Response(jsonEncode(<String, dynamic>{}), 200);
}
