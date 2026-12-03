import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:mister/core/hashing.dart';
import 'package:mister/core/ot_service.dart';
import 'package:mister/core/outbox.dart';
import 'package:mister/core/recepcion_parser.dart';
import 'package:mister/core/solicitud_parser.dart';
import 'package:mister/models/cierre.dart';
import 'package:mister/models/inventario_item.dart';
import 'package:mister/models/orden_trabajo.dart';
import 'package:mister/models/ot_item.dart';
import 'package:mister/models/recepcion.dart';

/// K.3: flujo de integración SO → OT → AS → CL → outbox (sin red).
void main() {
  test('flujo completo conserva pendientes, hashes y no duplica', () async {
    final solicitud = parseSolicitud(
      File('test/fixtures/mister.solicitud/valid.json').readAsStringSync(),
      archivoOrigen: 'solicitud-2026-0001.json',
    );

    final servicio = OtService(
      clock: () => DateTime.utc(2026, 2, 10, 8),
      folioGenerator: (_, seq) => 'OT-2026-${seq.toString().padLeft(6, '0')}',
    );

    // INV.4: solo hay cemento parcial; la varilla no tiene stock.
    final inventario = <InventarioItem>[
      InventarioItem(
        productId: 'P-CEM',
        sku: 'CEM-42',
        name: 'Cemento gris',
        unitCode: 'SACO',
        isActive: true,
        onHandMilli: 30000,
        availableMilli: 30000,
      ),
    ];

    final orden = servicio.crearDesdeSolicitud(
      solicitud: solicitud,
      inventario: inventario,
      id: 'OT-1',
      scheduledFor: DateTime.utc(2026, 2, 12),
    );

    expect(orden.solicitudId, 'SOL-2026-0001');
    expect(orden.estado, EstadoOrden.ordenCreada);
    expect(orden.items, hasLength(2));
    expect(orden.items[0].asignadaMilli, 30000);
    expect(orden.items[0].pendienteMilli, 18000);
    expect(orden.items[1].asignadaMilli, 0);
    expect(orden.items[1].pendienteMilli, 12000);
    expect(isSha256Hex(orden.hash), isTrue);
    // El inventario es read-only: no se reservó nada en Almacén.
    expect(inventario.single.reservedMilli, 0);
    expect(inventario.single.availableMilli, 30000);

    // OT.2: asignar lo pendiente de la varilla y completar el cemento.
    final asignacion = servicio.asignar(
      orden: orden,
      inventario: <InventarioItem>[
        InventarioItem(
          productId: 'P-CEM',
          sku: 'CEM-42',
          name: 'Cemento gris',
          unitCode: 'SACO',
          isActive: true,
          onHandMilli: 100000,
          availableMilli: 100000,
        ),
        InventarioItem(
          productId: 'P-VAR',
          sku: 'VAR-8',
          name: 'Varilla 3/8',
          unitCode: 'PZA',
          isActive: true,
          onHandMilli: 12000,
          availableMilli: 12000,
        ),
      ],
      id: 'ASG-1',
      almacenRef: 'ALM-ASG-1',
    );

    expect(asignacion.completa, isTrue);
    expect(asignacion.asignacion.estado.wire, 'enviada');
    expect(asignacion.orden.estado, EstadoOrden.asignacionEnviada);
    expect(
      asignacion.orden.items.fold<int>(0, (t, i) => t + i.pendienteMilli),
      0,
    );

    // CL.1: la brigada notifica recepción completa.
    final recepcionJson = File('test/fixtures/mister.recepcion/valid.json')
        .readAsStringSync();
    final recepcionCruda = parseRecepcion(recepcionJson);
    final recepcion = Recepcion(
      id: 'REC-1',
      ordenId: orden.id,
      solicitudId: solicitud.id,
      brigadaId: orden.brigadaId,
      recibidoPor: recepcionCruda.recibidoPor,
      recibidoEn: recepcionCruda.recibidoEn,
      items: <RecepcionItem>[
        // La brigada recibe exactamente lo asignado.
        for (final item in asignacion.orden.items)
          RecepcionItem(
            sku: item.sku,
            nombre: item.nombre,
            unidad: item.unidad,
            cantidadMilli: item.cantidadMilli,
            recibidoMilli: item.asignadaMilli,
          ),
      ],
      hash: recepcionCruda.hash,
    );
    expect(isSha256Hex(recepcion.hash), isTrue);

    final conRecepcion = asignacion.orden.copyWith(
      items: <OtItem>[
        for (final item in asignacion.orden.items)
          item.copyWith(recibidaMilli: item.asignadaMilli),
      ],
    );

    // CL.2: cierre CERRADA inmutable con hash.
    final cierre = servicio.cerrar(
      orden: conRecepcion,
      recepcion: recepcion,
      id: 'CIE-1',
      cerradoPor: 'Supervisor',
    );
    expect(cierre.estado, EstadoCierre.cerrada);
    expect(cierre.totalPendienteMilli, 0);
    expect(isSha256Hex(cierre.hash), isTrue);
    expect(servicio.ordenPorId('OT-1')!.estado, EstadoOrden.cerrada);

    // PL.2: la recepción viaja por la outbox; reencolar no duplica.
    final outbox = Outbox();
    expect(
      await outbox.encolarRecepcion(
        id: recepcion.id,
        payload: recepcionJson,
        hash: recepcion.hash,
      ),
      isTrue,
    );
    expect(
      await outbox.encolarRecepcion(
        id: recepcion.id,
        payload: recepcionJson,
        hash: recepcion.hash,
      ),
      isFalse,
    );
    expect(outbox.entradas.single.hash, recepcion.hash);

    final enviados = <String>[];
    final flush = await outbox.flush((entrada) async {
      enviados.add(entrada.id);
    });
    expect(enviados, <String>['REC-1']);
    expect(flush.completo, isTrue);
    expect(outbox.hayPendientes, isFalse);
  });
}
