import 'package:flutter_test/flutter_test.dart';

import 'package:mister/core/hashing.dart';
import 'package:mister/core/ot_service.dart';
import 'package:mister/models/asignacion_estado.dart';
import 'package:mister/models/asignacion_item.dart';
import 'package:mister/models/cierre.dart';
import 'package:mister/models/inventario_item.dart';
import 'package:mister/models/orden_trabajo.dart';
import 'package:mister/models/origen.dart';
import 'package:mister/models/ot_item.dart';
import 'package:mister/models/recepcion.dart';
import 'package:mister/models/solicitud_item.dart';
import 'package:mister/models/solicitud_material.dart';

DateTime _reloj() => DateTime.utc(2026, 2, 10, 8);

InventarioItem _stock(String sku, int disponible, {bool activo = true}) {
  return InventarioItem(
    productId: 'P-$sku',
    sku: sku,
    name: 'Material $sku',
    unitCode: 'SACO',
    isActive: activo,
    onHandMilli: disponible,
    reservedMilli: 0,
    availableMilli: disponible,
  );
}

SolicitudMaterial _solicitud({
  String id = 'SOL-1',
  int cantidad = 48000,
  String sku = 'CEM-42',
}) {
  return SolicitudMaterial(
    id: id,
    brigadaId: 'BRG-01',
    estado: 'recibida',
    creadaEn: DateTime.utc(2026, 2, 1, 9),
    items: <SolicitudItem>[
      SolicitudItem(
        sku: sku,
        nombre: 'Cemento gris',
        unidad: 'SACO',
        cantidadMilli: cantidad,
      ),
    ],
  );
}

Map<String, Object?> _otAlmacen({
  String id = 'OT-ALM-1',
  String estado = 'scheduled',
  int cantidad = 10000,
}) => <String, Object?>{
  'id': id,
  'folio': 'ALM-0001',
  'brigadaId': 'BRG-01',
  'descripcion': 'OT desde Almacén',
  'estado': estado,
  'creadaEn': '2026-02-05T10:00:00Z',
  'items': <Object?>[
    <String, Object?>{
      'sku': 'CEM-42',
      'nombre': 'Cemento gris',
      'unidad': 'SACO',
      'cantidadMilli': cantidad,
      'asignadaMilli': cantidad,
      'recibidaMilli': 0,
    },
  ],
};

void main() {
  late OtService servicio;

  setUp(() => servicio = OtService(clock: _reloj));

  group('OT.1 crearDesdeSolicitud', () {
    test('aplica conciliación parcial y deja el resto pendiente', () {
      final inventario = <InventarioItem>[_stock('CEM-42', 30000)];

      final orden = servicio.crearDesdeSolicitud(
        solicitud: _solicitud(),
        inventario: inventario,
        id: 'OT-1',
        folio: 'OT-2026-000001',
        descripcion: 'Trabajo de prueba',
        scheduledFor: DateTime.utc(2026, 2, 12),
      );

      expect(orden.id, 'OT-1');
      expect(orden.folio, 'OT-2026-000001');
      expect(orden.brigadaId, 'BRG-01');
      expect(orden.solicitudId, 'SOL-1');
      expect(orden.estado, EstadoOrden.ordenCreada);
      expect(orden.origen, OrigenRegistro.mister);
      expect(orden.creadaEn, _reloj());
      expect(isSha256Hex(orden.hash), isTrue);

      final item = orden.items.single;
      expect(item.sku, 'CEM-42');
      expect(item.cantidadMilli, 48000);
      expect(item.asignadaMilli, 30000);
      expect(item.pendienteMilli, 18000);
      expect(item.recibidaMilli, 0);
      expect(item.pendienteMilli, isA<int>());

      // Inventario read-only: no se muta ni se reserva.
      expect(inventario.single.availableMilli, 30000);
      expect(inventario.single.reservedMilli, 0);
      expect(servicio.ordenes, hasLength(1));
    });

    test('con stock completo asigna todo y pendiente queda en 0', () {
      final orden = servicio.crearDesdeSolicitud(
        solicitud: _solicitud(),
        inventario: <InventarioItem>[_stock('cem-42 ', 100000)],
        id: 'OT-1',
        folio: 'F-1',
      );

      expect(orden.items.single.asignadaMilli, 48000);
      expect(orden.items.single.pendienteMilli, 0);
    });

    test('sin stock asigna 0 y conserva el pendiente', () {
      final orden = servicio.crearDesdeSolicitud(
        solicitud: _solicitud(),
        inventario: const <InventarioItem>[],
        id: 'OT-1',
        folio: 'F-1',
      );

      expect(orden.items.single.asignadaMilli, 0);
      expect(orden.items.single.pendienteMilli, 48000);
    });

    test('genera folios únicos y rechaza solicitudes sin items', () {
      final a = servicio.crearDesdeSolicitud(
        solicitud: _solicitud(id: 'SOL-1'),
        inventario: const <InventarioItem>[],
      );
      final b = servicio.crearDesdeSolicitud(
        solicitud: _solicitud(id: 'SOL-2'),
        inventario: const <InventarioItem>[],
      );

      expect(a.folio, 'OT-2026-000001');
      expect(b.folio, 'OT-2026-000002');
      expect(a.folio, isNot(b.folio));

      expect(
        () => servicio.crearDesdeSolicitud(
          solicitud: SolicitudMaterial(
            id: 'SOL-VACIA',
            brigadaId: 'BRG-01',
            creadaEn: DateTime.utc(2026, 2, 1),
          ),
          inventario: const <InventarioItem>[],
        ),
        throwsArgumentError,
      );
    });
  });

  group('OT.1b ingesta desde Almacén', () {
    test('crea con origen almacen, almacenRef y estado normalizado', () {
      final resultado = servicio.ingestarDesdeAlmacen(
        _otAlmacen(),
        almacenRef: 'ALM-REF-1',
      );

      expect(resultado.resultado, ResultadoIngesta.creada);
      expect(resultado.cambio, isTrue);
      final orden = resultado.orden;
      expect(orden.origen, OrigenRegistro.almacen);
      expect(orden.almacenRef, 'ALM-REF-1');
      expect(orden.estado, EstadoOrden.ordenCreada);
      expect(isSha256Hex(orden.hash), isTrue);
      expect(servicio.ordenes, hasLength(1));
    });

    test('repetir la misma OT no duplica ni cambia nada', () {
      servicio.ingestarDesdeAlmacen(_otAlmacen(), almacenRef: 'ALM-REF-1');
      final repetida = servicio.ingestarDesdeAlmacen(
        _otAlmacen(),
        almacenRef: 'ALM-REF-1',
      );

      expect(repetida.resultado, ResultadoIngesta.sinCambios);
      expect(repetida.cambio, isFalse);
      expect(servicio.ordenes, hasLength(1));
    });

    test('contenido nuevo actualiza; una CERRADA local nunca se pisa', () {
      servicio.ingestarDesdeAlmacen(_otAlmacen(), almacenRef: 'ALM-REF-1');

      final actualizada = servicio.ingestarDesdeAlmacen(
        _otAlmacen(cantidad: 20000),
        almacenRef: 'ALM-REF-1',
      );
      expect(actualizada.resultado, ResultadoIngesta.actualizada);
      expect(actualizada.orden.items.single.cantidadMilli, 20000);

      final cerrada = servicio.ingestarDesdeAlmacen(
        _otAlmacen(estado: 'completed', cantidad: 20000),
        almacenRef: 'ALM-REF-1',
      );
      expect(cerrada.orden.estado, EstadoOrden.cerrada);

      final intento = servicio.ingestarDesdeAlmacen(
        _otAlmacen(cantidad: 99999),
        almacenRef: 'ALM-REF-1',
      );
      expect(intento.resultado, ResultadoIngesta.cerradaProtegida);
      expect(intento.orden.estado, EstadoOrden.cerrada);
      expect(intento.orden.items.single.cantidadMilli, 20000);
      expect(servicio.ordenes, hasLength(1));
    });

    test('normaliza cantidades y exige almacenRef', () {
      final resultado = servicio.ingestarDesdeAlmacen(
        _otAlmacen(cantidad: 5000),
        almacenRef: 'ALM-REF-2',
      );
      expect(resultado.orden.items.single.asignadaMilli, 5000);
      expect(resultado.orden.items.single.pendienteMilli, 0);

      expect(
        () => servicio.ingestarDesdeAlmacen(_otAlmacen(), almacenRef: '  '),
        throwsArgumentError,
      );
    });
  });

  group('OT.2 asignar (reserva parcial propia)', () {
    late OrdenTrabajo orden;

    setUp(() {
      orden = servicio.crearDesdeSolicitud(
        solicitud: _solicitud(),
        inventario: const <InventarioItem>[],
        id: 'OT-1',
        folio: 'F-1',
      );
    });

    test('asigna lo disponible, deja pendiente y marca la OT enviada', () {
      final resultado = servicio.asignar(
        orden: orden,
        inventario: <InventarioItem>[_stock('CEM-42', 20000)],
        id: 'ASG-1',
        almacenRef: 'ALM-1',
      );

      expect(resultado.completa, isFalse);
      expect(resultado.asignacion.id, 'ASG-1');
      expect(resultado.asignacion.estado, EstadoAsignacion.enviada);
      expect(resultado.asignacion.almacenRef, 'ALM-1');
      expect(resultado.asignacion.items.single.asignadaMilli, 20000);
      expect(resultado.orden.estado, EstadoOrden.asignacionEnviada);
      expect(resultado.orden.items.single.asignadaMilli, 20000);
      expect(resultado.orden.items.single.pendienteMilli, 28000);
      expect(resultado.conciliacion.single.pendienteMilli, 28000);
      expect(servicio.asignacionPorId('ASG-1'), isNotNull);
      expect(servicio.ordenPorId('OT-1')!.items.single.asignadaMilli, 20000);
    });

    test('reasignar suma sobre el pendiente sin duplicar', () {
      final primera = servicio.asignar(
        orden: orden,
        inventario: <InventarioItem>[_stock('CEM-42', 20000)],
        id: 'ASG-1',
      );
      final segunda = servicio.asignar(
        orden: primera.orden,
        inventario: <InventarioItem>[_stock('CEM-42', 10000)],
        id: 'ASG-2',
      );
      final tercera = servicio.asignar(
        orden: segunda.orden,
        inventario: <InventarioItem>[_stock('CEM-42', 100000)],
        id: 'ASG-3',
      );

      expect(segunda.orden.items.single.asignadaMilli, 30000);
      expect(segunda.orden.items.single.pendienteMilli, 18000);
      expect(tercera.completa, isTrue);
      expect(tercera.orden.items.single.asignadaMilli, 48000);
      expect(tercera.orden.items.single.pendienteMilli, 0);
    });

    test('una OT CERRADA no admite asignación y sin items falla', () {
      final cerrada = orden.copyWith(estado: EstadoOrden.cerrada);
      expect(
        () => servicio.asignar(orden: cerrada, inventario: const []),
        throwsStateError,
      );

      final vacia = orden.copyWith(items: const <OtItem>[]);
      expect(
        () => servicio.asignar(orden: vacia, inventario: const []),
        throwsArgumentError,
      );
    });
  });

  group('OT.3 aplicar AsignacionEstado', () {
    late OrdenTrabajo orden;

    setUp(() {
      orden = servicio.crearDesdeSolicitud(
        solicitud: _solicitud(),
        inventario: const <InventarioItem>[],
        id: 'OT-1',
        folio: 'F-1',
      );
      servicio.asignar(
        orden: orden,
        inventario: <InventarioItem>[_stock('CEM-42', 20000)],
        id: 'ASG-1',
      );
    });

    AsignacionEstado mensaje({
      String id = 'ASG-1',
      EstadoAsignacion estado = EstadoAsignacion.asignada,
      DateTime? actualizadoEn,
      OrigenRegistro origen = OrigenRegistro.almacen,
      List<AsignacionItem> items = const <AsignacionItem>[],
    }) => AsignacionEstado(
      asignacionId: id,
      ordenId: 'OT-1',
      estado: estado,
      items: items,
      actualizadoEn: actualizadoEn ?? DateTime.utc(2026, 2, 10, 9),
      origen: origen,
    );

    test('actualiza el estado y es idempotente por fecha', () {
      final primera = servicio.aplicarEstado(mensaje());
      expect(primera.aplicada, isTrue);
      expect(primera.asignacion.estado, EstadoAsignacion.asignada);
      expect(primera.asignacion.origen, OrigenRegistro.almacen);

      final repetida = servicio.aplicarEstado(mensaje());
      expect(repetida.aplicada, isFalse);
      expect(repetida.asignacion.estado, EstadoAsignacion.asignada);

      final anterior = servicio.aplicarEstado(
        mensaje(
          estado: EstadoAsignacion.pendiente,
          actualizadoEn: DateTime.utc(2026, 2, 10, 8, 59),
        ),
      );
      expect(anterior.aplicada, isFalse);
      expect(anterior.asignacion.estado, EstadoAsignacion.asignada);
    });

    test('no_disponible se normaliza a pendiente y crea espejo si falta', () {
      final noDisponible = servicio.aplicarEstado(
        mensaje(
          estado: EstadoAsignacion.noDisponible,
          actualizadoEn: DateTime.utc(2026, 2, 10, 10),
        ),
      );
      expect(noDisponible.asignacion.estado, EstadoAsignacion.pendiente);

      final espejo = servicio.aplicarEstado(
        mensaje(
          id: 'ASG-EXTERNA',
          estado: EstadoAsignacion.enviada,
          actualizadoEn: DateTime.utc(2026, 2, 10, 11),
        ),
      );
      expect(espejo.aplicada, isTrue);
      expect(espejo.asignacion.id, 'ASG-EXTERNA');
      expect(espejo.asignacion.ordenId, 'OT-1');
      expect(espejo.asignacion.estado, EstadoAsignacion.enviada);
    });

    test('rechaza asignacionId vacío', () {
      expect(
        () => servicio.aplicarEstado(mensaje(id: '  ')),
        throwsArgumentError,
      );
    });
  });

  group('CL.2 cierre inmutable', () {
    late OrdenTrabajo orden;

    setUp(() {
      orden = servicio.crearDesdeSolicitud(
        solicitud: _solicitud(),
        inventario: <InventarioItem>[_stock('CEM-42', 48000)],
        id: 'OT-1',
        folio: 'F-1',
      );
    });

    Recepcion recepcion(
      OrdenTrabajo o, {
      String id = 'REC-1',
      String ordenId = 'OT-1',
      String brigadaId = 'BRG-01',
    }) => Recepcion(
      id: id,
      ordenId: ordenId,
      brigadaId: brigadaId,
      recibidoPor: 'Ana Pérez',
      recibidoEn: DateTime.utc(2026, 2, 10, 9),
      items: <RecepcionItem>[
        for (final item in o.items)
          RecepcionItem(
            sku: item.sku,
            unidad: item.unidad,
            cantidadMilli: item.cantidadMilli,
            recibidoMilli: item.recibidaMilli,
          ),
      ],
    );

    test('con recepción completa cierra CERRADA con hash y total 0', () {
      final recibida = orden.copyWith(
        items: <OtItem>[orden.items.single.copyWith(recibidaMilli: 48000)],
      );
      final cierre = servicio.cerrar(
        orden: recibida,
        recepcion: recepcion(recibida),
        id: 'CIE-1',
        cerradoPor: 'Supervisor',
      );

      expect(cierre.estado, EstadoCierre.cerrada);
      expect(cierre.totalPendienteMilli, 0);
      expect(isSha256Hex(cierre.hash), isTrue);
      expect(cierre.recepcionId, 'REC-1');
      expect(servicio.cierres, hasLength(1));
      expect(servicio.ordenPorId('OT-1')!.estado, EstadoOrden.cerrada);

      expect(
        () => servicio.cerrar(
          orden: servicio.ordenPorId('OT-1')!,
          recepcion: recepcion(recibida, id: 'REC-2'),
        ),
        throwsStateError,
      );
    });

    test('recepción incompleta exige cierre parcial explícito', () {
      final parcial = orden.copyWith(
        items: <OtItem>[orden.items.single.copyWith(recibidaMilli: 30000)],
      );

      expect(
        () => servicio.cerrar(orden: parcial, recepcion: recepcion(parcial)),
        throwsStateError,
      );

      final cierre = servicio.cerrar(
        orden: parcial,
        recepcion: recepcion(parcial),
        id: 'CIE-1',
        parcialExplicito: true,
      );
      expect(cierre.estado, EstadoCierre.parcial);
      expect(cierre.totalPendienteMilli, 18000);
      expect(servicio.ordenPorId('OT-1')!.estado, EstadoOrden.parcial);
    });

    test('rechaza recepción de otra OT o brigada', () {
      expect(
        () => servicio.cerrar(
          orden: orden,
          recepcion: recepcion(orden, ordenId: 'OT-OTRA'),
        ),
        throwsArgumentError,
      );
      expect(
        () => servicio.cerrar(
          orden: orden,
          recepcion: recepcion(orden, brigadaId: 'BRG-99'),
        ),
        throwsArgumentError,
      );
    });
  });
}
