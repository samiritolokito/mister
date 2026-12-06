import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:mister/core/api_service.dart';
import 'package:mister/core/hashing.dart';
import 'package:mister/models/solicitud_material.dart';
import 'package:mister/screens/solicitud_screen.dart';

String _json({
  String id = 'SOL-1',
  String version = '1',
  Object cantidad = 48000,
}) => jsonEncode(<String, Object?>{
  'format': 'mister.solicitud',
  'version': int.tryParse(version) ?? version,
  'solicitudId': id,
  'brigadaId': 'BRG-01',
  'generadoEn': '2026-02-01T09:00:00Z',
  'items': <Object?>[
    <String, Object?>{
      'sku': 'CEM-42',
      'nombre': 'Cemento gris',
      'unidad': 'SACO',
      'cantidadMilli': cantidad,
    },
  ],
});

Future<void> _pump(
  WidgetTester tester, {
  required Future<void> Function(SolicitudMaterial) enviar,
  Future<bool> Function(SolicitudMaterial)? encolar,
  Set<String>? brigadas,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: SolicitudScreen(
        enviar: enviar,
        encolar: encolar,
        brigadasConocidas: brigadas,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _pegar(WidgetTester tester, String contenido) async {
  await tester.enterText(
    find.widgetWithText(TextField, 'Contenido de la solicitud (JSON)'),
    contenido,
  );
}

Future<void> _scrollTo(
  WidgetTester tester,
  Finder finder, {
  double delta = 240,
}) async {
  await tester.scrollUntilVisible(
    finder,
    delta,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('importa JSON, muestra la vista previa y envía', (tester) async {
    SolicitudMaterial? enviada;
    await _pump(tester, enviar: (solicitud) async => enviada = solicitud);

    await _pegar(tester, _json());
    await _scrollTo(tester, find.text('Revisar solicitud'));
    await tester.tap(find.text('Revisar solicitud'));
    await tester.pumpAndSettle();

    expect(find.text('Solicitud SOL-1'), findsOneWidget);
    expect(find.text('Brigada: BRG-01'), findsOneWidget);
    expect(find.text('Origen: archivo'), findsOneWidget);
    expect(find.text('CEM-42 · Cemento gris · 48.000 SACO'), findsOneWidget);

    await _scrollTo(tester, find.text('Enviar solicitud'));
    await tester.tap(find.text('Enviar solicitud'));
    await tester.pumpAndSettle();

    expect(enviada, isNotNull);
    expect(enviada!.id, 'SOL-1');
    expect(enviada!.origen, OrigenSolicitud.archivo);
    expect(isSha256Hex(enviada!.hash), isTrue);
    expect(find.text('Solicitud SOL-1 enviada.'), findsOneWidget);
  });

  testWidgets('sin conexión guarda la solicitud en la cola', (tester) async {
    SolicitudMaterial? encolada;
    await _pump(
      tester,
      enviar: (_) async => throw const ApiException(
        statusCode: 0,
        code: 'network',
        message: 'sin red',
      ),
      encolar: (solicitud) async {
        encolada = solicitud;
        return true;
      },
    );

    await _pegar(tester, _json());
    await _scrollTo(tester, find.text('Revisar solicitud'));
    await tester.tap(find.text('Revisar solicitud'));
    await tester.pumpAndSettle();
    await _scrollTo(tester, find.text('Enviar solicitud'));
    await tester.tap(find.text('Enviar solicitud'));
    await tester.pumpAndSettle();

    expect(encolada, isNotNull);
    expect(encolada!.id, 'SOL-1');
    expect(
      find.textContaining('guardada para envío posterior'),
      findsOneWidget,
    );
  });

  testWidgets('rechaza version incorrecta y no permite enviar', (tester) async {
    await _pump(tester, enviar: (_) async {});

    await _pegar(tester, _json(version: '2'));
    await _scrollTo(tester, find.text('Revisar solicitud'));
    await tester.tap(find.text('Revisar solicitud'));
    await tester.pumpAndSettle();

    expect(find.text('version debe ser exactamente 1.'), findsOneWidget);
    expect(find.text('Enviar solicitud'), findsNothing);
  });

  testWidgets('rechaza cantidades decimales con mensaje de milésimas', (
    tester,
  ) async {
    await _pump(tester, enviar: (_) async {});

    await _pegar(tester, _json(cantidad: 48000.5));
    await _scrollTo(tester, find.text('Revisar solicitud'));
    await tester.tap(find.text('Revisar solicitud'));
    await tester.pumpAndSettle();

    expect(find.textContaining('milésimas'), findsOneWidget);
    expect(find.text('Enviar solicitud'), findsNothing);
  });

  testWidgets('avisa si la brigada no está registrada pero permite enviar', (
    tester,
  ) async {
    await _pump(
      tester,
      enviar: (_) async {},
      brigadas: const <String>{'BRG-02'},
    );

    await _pegar(tester, _json());
    await _scrollTo(tester, find.text('Revisar solicitud'));
    await tester.tap(find.text('Revisar solicitud'));
    await tester.pumpAndSettle();

    expect(
      find.text('La brigada "BRG-01" no está registrada todavía.'),
      findsOneWidget,
    );
    await _scrollTo(tester, find.text('Enviar solicitud'));
    expect(find.text('Enviar solicitud'), findsOneWidget);
  });

  testWidgets('flujo manual construye la solicitud con hash y origen manual', (
    tester,
  ) async {
    SolicitudMaterial? enviada;
    await _pump(tester, enviar: (solicitud) async => enviada = solicitud);

    await tester.tap(find.byType(DropdownButtonFormField<OrigenSolicitud>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manual').last);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Id de la solicitud'),
      'SOL-M',
    );
    await tester.enterText(find.widgetWithText(TextField, 'Brigada'), 'BRG-01');
    await tester.enterText(find.widgetWithText(TextField, 'SKU'), 'CEM-42');
    await tester.enterText(
      find.widgetWithText(TextField, 'Nombre (opcional)'),
      'Cemento gris',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Unidad (opcional)'),
      'SACO',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Cantidad en milésimas'),
      '48000',
    );
    await _scrollTo(tester, find.text('Revisar solicitud'));
    await tester.tap(find.text('Revisar solicitud'));
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.text('Solicitud SOL-M'));
    expect(find.text('Solicitud SOL-M'), findsOneWidget);
    expect(find.text('Origen: manual'), findsOneWidget);

    await _scrollTo(tester, find.text('Enviar solicitud'));
    await _scrollTo(tester, find.text('Enviar solicitud'));
    await tester.tap(find.text('Enviar solicitud'));
    await tester.pumpAndSettle();

    expect(enviada, isNotNull);
    expect(enviada!.origen, OrigenSolicitud.manual);
    expect(enviada!.items.single.cantidadMilli, 48000);
    expect(isSha256Hex(enviada!.hash), isTrue);
  });

  testWidgets('manual rechaza cantidad no entera', (tester) async {
    await _pump(tester, enviar: (_) async {});

    await tester.tap(find.byType(DropdownButtonFormField<OrigenSolicitud>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manual').last);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Id de la solicitud'),
      'SOL-M',
    );
    await tester.enterText(find.widgetWithText(TextField, 'Brigada'), 'BRG-01');
    await tester.enterText(find.widgetWithText(TextField, 'SKU'), 'CEM-42');
    await tester.enterText(
      find.widgetWithText(TextField, 'Cantidad en milésimas'),
      '1.5',
    );
    await _scrollTo(tester, find.text('Revisar solicitud'));
    await tester.tap(find.text('Revisar solicitud'));
    await tester.pumpAndSettle();

    expect(
      find.text('La cantidad debe ser un entero en milésimas (≥ 0).'),
      findsOneWidget,
    );
  });
}
