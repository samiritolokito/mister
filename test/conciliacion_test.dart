import 'package:flutter_test/flutter_test.dart';
import 'package:mister/core/conciliacion.dart';
import 'package:mister/models/inventario_item.dart';

/// Helper: construye [InventarioItem] read-only.
InventarioItem inv({
  String sku = 'SKU-1',
  bool isActive = true,
  int onHandMilli = 0,
  int reservedMilli = 0,
  int availableMilli = 0,
}) => InventarioItem(
  sku: sku,
  isActive: isActive,
  onHandMilli: onHandMilli,
  reservedMilli: reservedMilli,
  availableMilli: availableMilli,
);

/// Helper: construye [SolicitudItem].
SolicitudItem sol({
  String sku = 'SKU-1',
  int cantidadMilli = 1000,
  String nombre = '',
  String unidad = '',
  String notas = '',
}) => SolicitudItem(
  sku: sku,
  cantidadMilli: cantidadMilli,
  nombre: nombre,
  unidad: unidad,
  notas: notas,
);

void main() {
  group('conciliar — resultado', () {
    test('completo: disponible cubre todo lo solicitado', () {
      final r = conciliar(
        [sol(cantidadMilli: 2000)],
        [inv(availableMilli: 5000)],
      ).single;

      expect(r.solicitadoMilli, 2000);
      expect(r.disponibleMilli, 5000);
      expect(r.asignadoMilli, 2000);
      expect(r.pendienteMilli, 0);
      expect(r.resultado, ResultadoConciliacion.completo);
    });

    test('parcial: 0 < asignado < solicitado', () {
      final r = conciliar(
        [sol(cantidadMilli: 5000)],
        [inv(availableMilli: 2000)],
      ).single;

      expect(r.solicitadoMilli, 5000);
      expect(r.disponibleMilli, 2000);
      expect(r.asignadoMilli, 2000);
      expect(r.pendienteMilli, 3000);
      expect(r.resultado, ResultadoConciliacion.parcial);
    });

    test('sin_stock: asignado == 0', () {
      final r = conciliar(
        [sol(cantidadMilli: 1000)],
        [inv(availableMilli: 0)],
      ).single;

      expect(r.disponibleMilli, 0);
      expect(r.asignadoMilli, 0);
      expect(r.pendienteMilli, 1000);
      expect(r.resultado, ResultadoConciliacion.sinStock);
    });

    test('sin_stock: sku sin coincidencia en inventario', () {
      final r = conciliar(
        [sol(sku: 'NO-EXISTE', cantidadMilli: 1000)],
        [inv(sku: 'OTRO', availableMilli: 9999)],
      ).single;

      expect(r.disponibleMilli, 0);
      expect(r.asignadoMilli, 0);
      expect(r.pendienteMilli, 1000);
      expect(r.resultado, ResultadoConciliacion.sinStock);
    });

    test('solicitado <= 0 → asignado=0 pendiente=0 completo', () {
      final inventario = [inv(availableMilli: 9999)];

      final cero = conciliar([sol(cantidadMilli: 0)], inventario).single;
      expect(cero.solicitadoMilli, 0);
      expect(cero.asignadoMilli, 0);
      expect(cero.pendienteMilli, 0);
      expect(cero.resultado, ResultadoConciliacion.completo);

      final negativo = conciliar([sol(cantidadMilli: -500)], inventario).single;
      expect(negativo.solicitadoMilli, -500);
      expect(negativo.asignadoMilli, 0);
      expect(negativo.pendienteMilli, 0);
      expect(negativo.resultado, ResultadoConciliacion.completo);
    });
  });

  group('conciliar — match por sku', () {
    test('match case-insensitive', () {
      final r = conciliar(
        [sol(sku: 'cable-utp', cantidadMilli: 1000)],
        [inv(sku: 'CABLE-UTP', availableMilli: 1000)],
      ).single;

      expect(r.asignadoMilli, 1000);
      expect(r.resultado, ResultadoConciliacion.completo);
      expect(r.itemSku, 'cable-utp'); // eco de la solicitud
    });

    test('match con trim en ambos lados', () {
      final r = conciliar(
        [sol(sku: '  SKU-1  ', cantidadMilli: 1000)],
        [inv(sku: '\tSKU-1\n', availableMilli: 1000)],
      ).single;

      expect(r.asignadoMilli, 1000);
      expect(r.resultado, ResultadoConciliacion.completo);
    });

    test('case-insensitive + trim combinado', () {
      final r = conciliar(
        [sol(sku: '  cAbLe-UtP ', cantidadMilli: 1500)],
        [inv(sku: ' CaBlE-uTp', availableMilli: 1500)],
      ).single;

      expect(r.asignadoMilli, 1500);
      expect(r.resultado, ResultadoConciliacion.completo);
    });
  });

  group('conciliar — contra DISPONIBLE', () {
    test('usa availableMilli, NO onHandMilli ni reservedMilli', () {
      // onHand alto y reservado alto; disponible es lo único que cuenta.
      final r = conciliar(
        [sol(cantidadMilli: 5000)],
        [inv(onHandMilli: 100000, reservedMilli: 99000, availableMilli: 1000)],
      ).single;

      expect(r.disponibleMilli, 1000);
      expect(r.asignadoMilli, 1000);
      expect(r.pendienteMilli, 4000);
      expect(r.resultado, ResultadoConciliacion.parcial);
    });

    test('NO recalcula disponible = onHand - reservado', () {
      // availableMilli deliberadamente distinto de onHand-reservado.
      final r = conciliar(
        [sol(cantidadMilli: 100000)],
        [inv(onHandMilli: 10000, reservedMilli: 9000, availableMilli: 50)],
      ).single;

      expect(r.disponibleMilli, 50); // no 1000 (=onHand-reservado)
      expect(r.asignadoMilli, 50);
    });
  });

  group('conciliar — producto inactivo', () {
    test('producto inactivo ignorado', () {
      final r = conciliar(
        [sol(cantidadMilli: 1000)],
        [inv(isActive: false, availableMilli: 9999)],
      ).single;

      expect(r.disponibleMilli, 0);
      expect(r.asignadoMilli, 0);
      expect(r.pendienteMilli, 1000);
      expect(r.resultado, ResultadoConciliacion.sinStock);
    });

    test('inactivo no suma aunque comparta sku con activo', () {
      final r = conciliar(
        [sol(cantidadMilli: 5000)],
        [
          inv(isActive: true, availableMilli: 1000),
          inv(isActive: false, availableMilli: 100000),
        ],
      ).single;

      expect(r.disponibleMilli, 1000);
      expect(r.asignadoMilli, 1000);
    });
  });

  group('conciliar — suma múltiples lotes', () {
    test('suma disponibleMilli de varios lotes con mismo sku', () {
      final r = conciliar(
        [sol(cantidadMilli: 5000)],
        [
          inv(availableMilli: 1000),
          inv(availableMilli: 1500),
          inv(availableMilli: 2500),
        ],
      ).single;

      expect(r.disponibleMilli, 5000);
      expect(r.asignadoMilli, 5000);
      expect(r.pendienteMilli, 0);
      expect(r.resultado, ResultadoConciliacion.completo);
    });

    test('lotes con distinta capitalización/espacios se suman', () {
      final r = conciliar(
        [sol(sku: 'sku-1', cantidadMilli: 3000)],
        [
          inv(sku: 'SKU-1', availableMilli: 1000),
          inv(sku: ' sku-1 ', availableMilli: 1000),
          inv(sku: 'SkU-1', availableMilli: 1000),
        ],
      ).single;

      expect(r.disponibleMilli, 3000);
      expect(r.resultado, ResultadoConciliacion.completo);
    });

    test('lotes de otro sku no contaminan', () {
      final r = conciliar(
        [sol(sku: 'A', cantidadMilli: 1000)],
        [
          inv(sku: 'A', availableMilli: 1000),
          inv(sku: 'B', availableMilli: 99999),
        ],
      ).single;

      expect(r.disponibleMilli, 1000);
    });
  });

  group('conciliar — resto pendiente no se pierde', () {
    test('asignado + pendiente == solicitado', () {
      final r = conciliar(
        [sol(cantidadMilli: 12345)],
        [inv(availableMilli: 6789)],
      ).single;

      expect(r.asignadoMilli, 6789);
      expect(r.pendienteMilli, 12345 - 6789);
      expect(r.asignadoMilli + r.pendienteMilli, r.solicitadoMilli);
    });

    test('pendiente refleja el resto exacto sin truncar', () {
      final r = conciliar(
        [sol(cantidadMilli: 10000)],
        [inv(availableMilli: 1)],
      ).single;

      expect(r.asignadoMilli, 1);
      expect(r.pendienteMilli, 9999);
      expect(r.resultado, ResultadoConciliacion.parcial);
    });

    test('disponible insuficiente: pendiente acumula el faltante', () {
      final r = conciliar(
        [sol(cantidadMilli: 1000), sol(sku: 'OTRO', cantidadMilli: 2000)],
        [inv(availableMilli: 300)],
      );

      expect(r[0].pendienteMilli, 700);
      expect(r[1].pendienteMilli, 2000); // otro sku sin stock
      expect(r[1].resultado, ResultadoConciliacion.sinStock);
    });
  });

  group('conciliar — int milésimas, nunca double', () {
    test('todas las cantidades son int', () {
      final r = conciliar(
        [sol(cantidadMilli: 1500)],
        [inv(availableMilli: 500)],
      ).single;

      expect(r.solicitadoMilli, isA<int>());
      expect(r.disponibleMilli, isA<int>());
      expect(r.asignadoMilli, isA<int>());
      expect(r.pendienteMilli, isA<int>());
    });

    test('milésimas exactas sin coma flotante', () {
      // 1.5 unidades = 1500 milésimas; disponible 0.5 = 500.
      final r = conciliar(
        [sol(cantidadMilli: 1500)],
        [inv(availableMilli: 500)],
      ).single;

      expect(r.asignadoMilli, 500);
      expect(r.pendienteMilli, 1000);
      // Suma exacta en int; si fuera double podría arrastrar error binario.
      expect(r.asignadoMilli + r.pendienteMilli, 1500);
    });

    test('SolicitudItem.cantidadMilli es int', () {
      const item = SolicitudItem(sku: 'X', cantidadMilli: 1234);
      expect(item.cantidadMilli, isA<int>());
      expect(item.cantidadMilli, 1234);
    });
  });

  group('conciliar — ordenId', () {
    test('ordenId propagado a cada resultado', () {
      final r = conciliar(
        [sol(sku: 'A'), sol(sku: 'B')],
        [inv(sku: 'A', availableMilli: 1000)],
        ordenId: 'ORD-42',
      );

      expect(r, hasLength(2));
      expect(r.every((x) => x.ordenId == 'ORD-42'), isTrue);
    });

    test('ordenId null por defecto', () {
      final r = conciliar([sol()], [inv(availableMilli: 1000)]).single;
      expect(r.ordenId, isNull);
    });
  });

  group('conciliar — inventario read-only / no reserva', () {
    test('no muta inventario ni solicitud; no reserva', () {
      final inventario = [
        inv(availableMilli: 1000, reservedMilli: 200, onHandMilli: 1200),
      ];
      final solicitud = [sol(cantidadMilli: 5000)];
      final inventarioAntes = List<InventarioItem>.of(inventario);
      final solicitudAntes = List<SolicitudItem>.of(solicitud);

      conciliar(solicitud, inventario, ordenId: 'X');

      expect(inventario, orderedEquals(inventarioAntes));
      expect(solicitud, orderedEquals(solicitudAntes));
      // disponible/reservado/onHand intactos
      expect(inventario.single.availableMilli, 1000);
      expect(inventario.single.reservedMilli, 200);
      expect(inventario.single.onHandMilli, 1200);
    });

    test('líneas independientes: no se consume disponible entre líneas', () {
      // Dos líneas con mismo sku: cada una ve el disponible total completo.
      final r = conciliar(
        [sol(cantidadMilli: 1000), sol(cantidadMilli: 1000)],
        [inv(availableMilli: 1000)],
      );

      expect(r[0].asignadoMilli, 1000);
      expect(r[1].asignadoMilli, 1000);
      expect(
        r.every((x) => x.resultado == ResultadoConciliacion.completo),
        isTrue,
      );
    });
  });

  group('conciliar — listas vacías', () {
    test('solicitud vacía → lista vacía', () {
      expect(conciliar([], [inv(availableMilli: 1000)]), isEmpty);
    });

    test('inventario vacío → sinStock', () {
      final r = conciliar([sol(cantidadMilli: 1000)], []).single;
      expect(r.disponibleMilli, 0);
      expect(r.resultado, ResultadoConciliacion.sinStock);
    });
  });

  group('resumenConciliacion', () {
    test('lista vacía → resumen en ceros', () {
      final resumen = resumenConciliacion([]);

      expect(resumen.total, 0);
      expect(resumen.totalSolicitadoMilli, 0);
      expect(resumen.totalAsignadoMilli, 0);
      expect(resumen.totalPendienteMilli, 0);
      expect(resumen.completos, 0);
      expect(resumen.parciales, 0);
      expect(resumen.sinStock, 0);
      expect(resumen.todoCompleto, isTrue);
    });

    test('agrega totales int y cuenta resultados; pendiente no se pierde', () {
      final resultados = conciliar(
        [
          sol(sku: 'A', cantidadMilli: 1000), // completo
          sol(sku: 'B', cantidadMilli: 5000), // parcial (2000 disp)
          sol(sku: 'C', cantidadMilli: 1000), // sinStock
        ],
        [
          inv(sku: 'A', availableMilli: 1000),
          inv(sku: 'B', availableMilli: 2000),
        ],
      );

      final resumen = resumenConciliacion(resultados);

      expect(resumen.total, 3);
      expect(resumen.totalSolicitadoMilli, 1000 + 5000 + 1000);
      expect(resumen.totalAsignadoMilli, 1000 + 2000);
      expect(resumen.totalPendienteMilli, 0 + 3000 + 1000);
      // pendiente total == solicitado total - asignado total
      expect(
        resumen.totalPendienteMilli,
        resumen.totalSolicitadoMilli - resumen.totalAsignadoMilli,
      );
      expect(resumen.completos, 1);
      expect(resumen.parciales, 1);
      expect(resumen.sinStock, 1);
      expect(resumen.todoCompleto, isFalse);

      // int, nunca double
      expect(resumen.totalSolicitadoMilli, isA<int>());
      expect(resumen.totalAsignadoMilli, isA<int>());
      expect(resumen.totalPendienteMilli, isA<int>());
    });

    test('todoCompleto true cuando no queda pendiente', () {
      final resultados = conciliar(
        [sol(cantidadMilli: 1000)],
        [inv(availableMilli: 1000)],
      );

      expect(resumenConciliacion(resultados).todoCompleto, isTrue);
    });
  });

  group('SolicitudItem', () {
    test('campos del modelo', () {
      const item = SolicitudItem(
        sku: 'CABLE-UTP-5E',
        nombre: 'Cable UTP Cat5e',
        unidad: 'm',
        cantidadMilli: 2500,
        notas: 'urgente',
      );

      expect(item.sku, 'CABLE-UTP-5E');
      expect(item.nombre, 'Cable UTP Cat5e');
      expect(item.unidad, 'm');
      expect(item.cantidadMilli, 2500);
      expect(item.notas, 'urgente');
    });
  });

  group('ResultadoConciliacion', () {
    test('enum exacto: completo, parcial, sinStock', () {
      expect(ResultadoConciliacion.values, [
        ResultadoConciliacion.completo,
        ResultadoConciliacion.parcial,
        ResultadoConciliacion.sinStock,
      ]);
      expect(ResultadoConciliacion.values, hasLength(3));
    });
  });
}
