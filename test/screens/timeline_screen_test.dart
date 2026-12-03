import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:mister/models/audit_event.dart';
import 'package:mister/screens/timeline_screen.dart';

AuditEvent _evento(int seq, String action, {String? id}) => AuditEvent(
  id: id ?? 'ev-$seq',
  seq: seq,
  occurredAt: DateTime.utc(2026, 2, 10, 9, seq),
  actorId: 'u-1',
  actorName: 'Supervisor',
  action: action,
  entityType: 'orden_trabajo',
  entityId: 'OT-1',
  prevHash: '0' * 64,
  hash: '$seq' * 1 + 'a' * 63,
);

void main() {
  Future<void> pump(
    WidgetTester tester, {
    required Future<List<AuditEvent>> Function() eventos,
    required Future<Map<String, Object?>> Function() cadena,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: TimelineScreen(
          cargarEventos: eventos,
          verificarCadena: cadena,
          titulo: 'Historial OT-1',
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('ordena por seq y muestra la cadena verificada', (tester) async {
    await pump(
      tester,
      eventos: () async => <AuditEvent>[
        _evento(2, 'recepcion.registrada'),
        _evento(1, 'orden.creada'),
      ],
      cadena: () async => <String, Object?>{
        'valid': true,
        'events': 2,
        'firstBrokenSeq': null,
      },
    );

    expect(find.text('Historial OT-1'), findsOneWidget);
    expect(find.text('Cadena verificada · 2 evento(s)'), findsOneWidget);
    expect(find.text('orden.creada'), findsOneWidget);
    expect(find.text('recepcion.registrada'), findsOneWidget);

    final primero = tester.getTopLeft(find.text('orden.creada')).dy;
    final segundo = tester.getTopLeft(find.text('recepcion.registrada')).dy;
    expect(primero, lessThan(segundo));
  });

  testWidgets('muestra la cadena rota y no ofrece edición', (tester) async {
    await pump(
      tester,
      eventos: () async => <AuditEvent>[_evento(1, 'orden.creada')],
      cadena: () async => <String, Object?>{
        'valid': false,
        'events': 1,
        'firstBrokenSeq': 1,
      },
    );

    expect(find.text('Cadena rota en #1 · no editable'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Reintentar'), findsNothing);
  });

  testWidgets('error de carga y reintento exitoso', (tester) async {
    var intentos = 0;
    await pump(
      tester,
      eventos: () async {
        intentos++;
        if (intentos == 1) throw StateError('sin red');
        return <AuditEvent>[_evento(1, 'orden.creada')];
      },
      cadena: () async => <String, Object?>{'valid': true, 'events': 1},
    );

    expect(
      find.text('No se pudo cargar el historial. Intente de nuevo.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();

    expect(find.text('orden.creada'), findsOneWidget);
    expect(find.text('Cadena verificada · 1 evento(s)'), findsOneWidget);
    expect(intentos, 2);
  });

  testWidgets('lista vacía muestra el estado vacío', (tester) async {
    await pump(
      tester,
      eventos: () async => const <AuditEvent>[],
      cadena: () async => <String, Object?>{'valid': true, 'events': 0},
    );

    expect(find.text('La OT no tiene eventos.'), findsOneWidget);
  });
}
