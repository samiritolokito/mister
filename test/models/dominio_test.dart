import 'package:flutter_test/flutter_test.dart';

import 'package:mister/core/conciliacion.dart' as conciliacion;
import 'package:mister/models/asignacion.dart';
import 'package:mister/models/asignacion_estado.dart';
import 'package:mister/models/asignacion_item.dart';
import 'package:mister/models/cierre.dart';
import 'package:mister/models/orden_trabajo.dart';
import 'package:mister/models/origen.dart';
import 'package:mister/models/ot_item.dart';
import 'package:mister/models/recepcion.dart';
import 'package:mister/models/solicitud_item.dart';
import 'package:mister/models/solicitud_material.dart';

const String _iso = '2026-01-15T10:30:00.000Z';
final DateTime _fecha = DateTime.parse(_iso);
const String _hash =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

void main() {
  group('SolicitudItem', () {
    test('round-trip JSON', () {
      const item = SolicitudItem(
        sku: 'CEM-42',
        nombre: 'Cemento',
        unidad: 'SACO',
        cantidadMilli: 48000,
        notas: 'urgente',
      );

      final copia = SolicitudItem.fromJson(item.toJson());

      expect(copia, item);
      expect(copia.cantidadMilli, 48000);
      expect(copia.cantidadMilli, isA<int>());
    });

    test('acepta alias y cantidad decimal entera', () {
      final item = SolicitudItem.fromJson(<String, Object?>{
        'sku': 'CEM-42',
        'name': 'Cemento',
        'unitCode': 'SACO',
        'cantidad_milli': '48000.0',
        'notes': 'ok',
      });

      expect(item.nombre, 'Cemento');
      expect(item.unidad, 'SACO');
      expect(item.cantidadMilli, 48000);
      expect(item.notas, 'ok');
    });

    test('fracción y negativos no se truncan', () {
      expect(
        SolicitudItem.fromJson(<String, Object?>{
          'sku': 'X',
          'cantidadMilli': 48000.5,
        }).cantidadMilli,
        0,
      );
      expect(
        SolicitudItem.fromJson(<String, Object?>{
          'sku': 'X',
          'cantidadMilli': -1,
        }).cantidadMilli,
        0,
      );
    });

    test('copyWith y ==', () {
      const item = SolicitudItem(sku: 'A', cantidadMilli: 1000);
      expect(item.copyWith(cantidadMilli: 2000).cantidadMilli, 2000);
      expect(item.copyWith(cantidadMilli: 2000), isNot(item));
      expect(item.copyWith(), item);
    });
  });

  group('SolicitudMaterial', () {
    final solicitud = SolicitudMaterial(
      id: 's-1',
      brigadaId: 'b-1',
      origen: OrigenSolicitud.qr,
      estado: 'recibida',
      items: const <SolicitudItem>[
        SolicitudItem(sku: 'CEM-42', cantidadMilli: 48000),
      ],
      creadaEn: _fecha,
      hash: _hash,
      archivoOrigen: 'solicitud.mibrigada',
      notas: 'nota',
    );

    test('round-trip JSON', () {
      final copia = SolicitudMaterial.fromJson(solicitud.toJson());

      expect(copia, solicitud);
      expect(copia.origen, OrigenSolicitud.qr);
      expect(copia.items.single.cantidadMilli, 48000);
      expect(copia.creadaEn.isUtc, isTrue);
    });

    test('origen tolerante y fallback manual', () {
      expect(
        SolicitudMaterial.fromJson(<String, Object?>{'origen': 'ARCHIVO'})
            .origen,
        OrigenSolicitud.archivo,
      );
      expect(
        SolicitudMaterial.fromJson(<String, Object?>{}).origen,
        OrigenSolicitud.manual,
      );
      expect(
        SolicitudMaterial.fromJson(<String, Object?>{'origen': 'otro'}).origen,
        OrigenSolicitud.manual,
      );
    });

    test('fechas con offset se normalizan a UTC', () {
      final copia = SolicitudMaterial.fromJson(<String, Object?>{
        'id': 's-1',
        'brigadaId': 'b-1',
        'creadaEn': '2026-01-15T05:30:00-05:00',
      });

      expect(copia.creadaEn, _fecha);
      expect(copia.creadaEn.isUtc, isTrue);
    });

    test('estado es texto libre y archivoOrigen admite null', () {
      final copia = SolicitudMaterial.fromJson(<String, Object?>{
        'id': 's-1',
        'brigadaId': 'b-1',
        'estado': 'estado-personalizado',
        'archivoOrigen': '',
      });

      expect(copia.estado, 'estado-personalizado');
      expect(copia.archivoOrigen, isNull);
      expect(solicitud.copyWith(archivoOrigen: null).archivoOrigen, isNull);
    });

    test('items inválidos se descartan', () {
      final copia = SolicitudMaterial.fromJson(<String, Object?>{
        'items': <Object?>[
          'no-es-mapa',
          <String, Object?>{'sku': 'A', 'cantidadMilli': 1000},
        ],
      });

      expect(copia.items, hasLength(1));
      expect(copia.items.single.sku, 'A');
    });
  });

  group('EstadoOrden y OrdenTrabajo', () {
    test('todos los estados tienen el valor de cable del esquema', () {
      expect(EstadoOrden.solicitudRecibida.wire, 'solicitud_recibida');
      expect(EstadoOrden.conciliada.wire, 'conciliada');
      expect(EstadoOrden.ordenCreada.wire, 'orden_creada');
      expect(EstadoOrden.asignacionEnviada.wire, 'asignacion_enviada');
      expect(EstadoOrden.asignacionRecibida.wire, 'asignacion_recibida');
      expect(EstadoOrden.recibida.wire, 'recibida');
      expect(EstadoOrden.cerrada.wire, 'CERRADA');
      expect(EstadoOrden.parcial.wire, 'PARCIAL');
    });

    test('parseo tolerante y fallback', () {
      expect(EstadoOrden.desde('CERRADA'), EstadoOrden.cerrada);
      expect(EstadoOrden.desde('cerrada'), EstadoOrden.cerrada);
      expect(
        EstadoOrden.desde('solicitudRecibida'),
        EstadoOrden.solicitudRecibida,
      );
      expect(
        EstadoOrden.desde('Asignacion Enviada'),
        EstadoOrden.asignacionEnviada,
      );
      expect(EstadoOrden.desde('desconocido'), EstadoOrden.solicitudRecibida);
      expect(EstadoOrden.desde(null), EstadoOrden.solicitudRecibida);
    });

    final orden = OrdenTrabajo(
      id: 'o-1',
      folio: 'OT-2026-000001',
      brigadaId: 'b-1',
      solicitudId: 's-1',
      descripcion: 'Materiales',
      scheduledFor: _fecha,
      estado: EstadoOrden.asignacionEnviada,
      items: const <OtItem>[
        OtItem(sku: 'CEM-42', cantidadMilli: 48000, asignadaMilli: 48000),
      ],
      creadaEn: _fecha,
      hash: _hash,
      origen: OrigenRegistro.almacen,
      almacenRef: 'OT-ALM-1',
    );

    test('round-trip JSON', () {
      final copia = OrdenTrabajo.fromJson(orden.toJson());

      expect(copia, orden);
      expect(copia.origen, OrigenRegistro.almacen);
      expect(copia.scheduledFor, _fecha);
      expect(copia.items.single.pendienteMilli, 0);
      expect(copia.estaCerrada, isFalse);
    });

    test('CERRADA en JSON es inmutable por dominio', () {
      final cerrada = OrdenTrabajo.fromJson(<String, Object?>{
        'id': 'o-1',
        'folio': 'OT-2026-000001',
        'brigadaId': 'b-1',
        'estado': 'CERRADA',
      });

      expect(cerrada.estado, EstadoOrden.cerrada);
      expect(cerrada.estaCerrada, isTrue);
      expect(cerrada.estado.esFinal, isTrue);
      expect(OrdenTrabajo.fromJson(cerrada.toJson()).estado.wire, 'CERRADA');
    });

    test('solicitudId/scheduledFor/almacenRef admiten null', () {
      expect(orden.copyWith(solicitudId: null).solicitudId, isNull);
      expect(orden.copyWith(scheduledFor: null).scheduledFor, isNull);
      expect(orden.copyWith(almacenRef: null).almacenRef, isNull);
    });
  });

  group('OtItem', () {
    test('pendienteMilli es derivado y nunca negativo', () {
      const item = OtItem(sku: 'A', cantidadMilli: 1000, asignadaMilli: 400);
      expect(item.pendienteMilli, 600);
      expect(item.pendienteRecibirMilli, 1000);

      const exceso = OtItem(sku: 'A', cantidadMilli: 1000, asignadaMilli: 1200);
      expect(exceso.pendienteMilli, 0);
    });

    test('round-trip: ignora pendienteMilli de entrada y lo deriva', () {
      final item = OtItem.fromJson(<String, Object?>{
        'sku': 'A',
        'cantidadMilli': 1000,
        'asignadaMilli': 250,
        'recibidaMilli': 100,
        'pendienteMilli': 999999,
      });

      expect(item.pendienteMilli, 750);
      expect(item.pendienteRecibirMilli, 900);
      expect(OtItem.fromJson(item.toJson()), item);
      expect(item.toJson()['pendienteMilli'], 750);
    });

    test('cantidades negativas se normalizan a 0', () {
      final item = OtItem.fromJson(<String, Object?>{
        'sku': 'A',
        'cantidadMilli': -10,
        'asignadaMilli': '-20',
      });

      expect(item.cantidadMilli, 0);
      expect(item.asignadaMilli, 0);
    });
  });

  group('AsignacionItem y EstadoAsignacion', () {
    test('estados de asignación con valores del esquema', () {
      expect(EstadoAsignacion.pendiente.wire, 'pendiente');
      expect(EstadoAsignacion.reservada.wire, 'reservada');
      expect(EstadoAsignacion.enPreparacion.wire, 'en_preparacion');
      expect(EstadoAsignacion.asignada.wire, 'asignada');
      expect(EstadoAsignacion.enviada.wire, 'enviada');
      expect(EstadoAsignacion.noDisponible.wire, 'no_disponible');
    });

    test('parseo tolerante y fallback pendiente', () {
      expect(
        EstadoAsignacion.desde('EN_PREPARACION'),
        EstadoAsignacion.enPreparacion,
      );
      expect(
        EstadoAsignacion.desde('noDisponible'),
        EstadoAsignacion.noDisponible,
      );
      expect(EstadoAsignacion.desde('otro'), EstadoAsignacion.pendiente);
      expect(EstadoAsignacion.desde(null), EstadoAsignacion.pendiente);
    });

    test('AsignacionItem deriva pendiente y round-trip', () {
      const item = AsignacionItem(
        sku: 'A',
        nombre: 'Cemento',
        unidad: 'SACO',
        cantidadMilli: 1000,
        asignadaMilli: 600,
      );

      expect(item.pendienteMilli, 400);
      expect(AsignacionItem.fromJson(item.toJson()), item);
    });

    test('AsignacionItem sin cantidad usa la asignada', () {
      final item = AsignacionItem.fromJson(<String, Object?>{
        'sku': 'A',
        'asignadaMilli': 500,
      });

      expect(item.cantidadMilli, 500);
      expect(item.pendienteMilli, 0);
    });
  });

  group('Asignacion', () {
    final asignacion = Asignacion(
      id: 'as-1',
      ordenId: 'o-1',
      brigadaId: 'b-1',
      estado: EstadoAsignacion.enviada,
      items: const <AsignacionItem>[
        AsignacionItem(sku: 'A', cantidadMilli: 1000, asignadaMilli: 1000),
      ],
      almacenRef: 'ALM-1',
      actualizadaEn: _fecha,
      origen: OrigenRegistro.almacen,
    );

    test('round-trip JSON', () {
      final copia = Asignacion.fromJson(asignacion.toJson());

      expect(copia, asignacion);
      expect(copia.estado, EstadoAsignacion.enviada);
      expect(copia.items.single.pendienteMilli, 0);
      expect(copia.origen, OrigenRegistro.almacen);
      expect(copia.actualizadaEn.isUtc, isTrue);
    });

    test('almacenRef admite null explícito', () {
      expect(asignacion.copyWith(almacenRef: null).almacenRef, isNull);
    });

    test('usa la clave actualizadaEn (no actualizadoEn)', () {
      final copia = Asignacion.fromJson(<String, Object?>{
        'id': 'as-1',
        'actualizadoEn': _iso,
      });

      expect(copia.actualizadaEn, _fecha);
    });
  });

  group('AsignacionEstado', () {
    final estado = AsignacionEstado(
      asignacionId: 'as-1',
      ordenId: 'o-1',
      ordenOrigen: OrigenRegistro.almacen,
      estado: EstadoAsignacion.noDisponible,
      items: const <AsignacionItem>[
        AsignacionItem(sku: 'A', cantidadMilli: 1000),
      ],
      actualizadoEn: _fecha,
      origen: OrigenRegistro.almacen,
    );

    test('round-trip JSON con origen y ordenOrigen', () {
      final copia = AsignacionEstado.fromJson(estado.toJson());

      expect(copia, estado);
      expect(copia.origen, OrigenRegistro.almacen);
      expect(copia.ordenOrigen, OrigenRegistro.almacen);
      expect(copia.estado, EstadoAsignacion.noDisponible);
    });

    test('ordenId y ordenOrigen opcionales', () {
      final copia = AsignacionEstado.fromJson(<String, Object?>{
        'asignacionId': 'as-1',
      });

      expect(copia.ordenId, isNull);
      expect(copia.ordenOrigen, isNull);
      expect(copia.items, isEmpty);
      expect(estado.copyWith(ordenId: null).ordenId, isNull);
      expect(estado.copyWith(ordenOrigen: null).ordenOrigen, isNull);
    });
  });

  group('Recepcion', () {
    test('RecepcionItem deriva pendiente y completa', () {
      const item = RecepcionItem(sku: 'A', cantidadMilli: 1000);
      expect(item.pendienteMilli, 1000);
      expect(item.completa, isFalse);

      final recibido = RecepcionItem.fromJson(<String, Object?>{
        'sku': 'A',
        'cantidadMilli': 1000,
        'recibidoMilli': 1000,
        'pendienteMilli': 999999,
      });
      expect(recibido.pendienteMilli, 0);
      expect(recibido.completa, isTrue);
      expect(RecepcionItem.fromJson(recibido.toJson()), recibido);
    });

    test('round-trip JSON', () {
      final recepcion = Recepcion(
        id: 'r-1',
        ordenId: 'o-1',
        solicitudId: 's-1',
        brigadaId: 'b-1',
        recibidoPor: 'Ana',
        recibidoEn: _fecha,
        items: const <RecepcionItem>[
          RecepcionItem(sku: 'A', cantidadMilli: 1000, recibidoMilli: 1000),
        ],
        hash: _hash,
      );

      final copia = Recepcion.fromJson(recepcion.toJson());

      expect(copia, recepcion);
      expect(copia.completa, isTrue);
      expect(copia.recibidoEn.isUtc, isTrue);
      expect(recepcion.copyWith(solicitudId: null).solicitudId, isNull);
    });

    test('recepción parcial no es completa', () {
      final recepcion = Recepcion(
        id: 'r-1',
        ordenId: 'o-1',
        brigadaId: 'b-1',
        recibidoEn: _fecha,
        items: const <RecepcionItem>[
          RecepcionItem(sku: 'A', cantidadMilli: 1000, recibidoMilli: 400),
        ],
      );

      expect(recepcion.completa, isFalse);
      expect(recepcion.items.single.pendienteMilli, 600);
    });
  });

  group('Cierre', () {
    test('estados se persisten en mayúsculas', () {
      expect(EstadoCierre.cerrada.wire, 'CERRADA');
      expect(EstadoCierre.parcial.wire, 'PARCIAL');
      expect(EstadoCierre.desde('cerrada'), EstadoCierre.cerrada);
      expect(EstadoCierre.desde('PARCIAL'), EstadoCierre.parcial);
      expect(EstadoCierre.desde('otro'), EstadoCierre.cerrada);
    });

    test('round-trip JSON con resumen', () {
      final cierre = Cierre(
        id: 'c-1',
        ordenId: 'o-1',
        recepcionId: 'r-1',
        brigadaId: 'b-1',
        estado: EstadoCierre.parcial,
        cerradaEn: _fecha,
        cerradoPor: 'Ana',
        resumen: const <String, Object?>{'recibidos': 3, 'pendientes': 1},
        totalPendienteMilli: 500,
        hash: _hash,
      );

      final copia = Cierre.fromJson(cierre.toJson());

      expect(copia, cierre);
      expect(copia.estado, EstadoCierre.parcial);
      expect(copia.resumen['pendientes'], 1);
      expect(copia.totalPendienteMilli, 500);
      expect(copia.cerradaEn.isUtc, isTrue);
      expect(copia.hash, _hash);
    });

    test('totalPendienteMilli negativo se normaliza a 0', () {
      final cierre = Cierre.fromJson(<String, Object?>{
        'id': 'c-1',
        'totalPendienteMilli': -1,
      });

      expect(cierre.totalPendienteMilli, 0);
    });
  });

  test('SolicitudItem se reexporta desde conciliacion.dart', () {
    const item = conciliacion.SolicitudItem(sku: 'A', cantidadMilli: 1000);

    expect(item, isA<SolicitudItem>());
    expect(item.cantidadMilli, isA<int>());
  });

  test('ninguna cantidad del dominio es double', () {
    final cantidades = <Object?>[
      SolicitudItem.fromJson(<String, Object?>{
        'sku': 'A',
        'cantidadMilli': 48000,
      }).cantidadMilli,
      OtItem.fromJson(<String, Object?>{'sku': 'A', 'cantidadMilli': 48000})
          .cantidadMilli,
      AsignacionItem.fromJson(<String, Object?>{
        'sku': 'A',
        'cantidadMilli': 48000,
      }).cantidadMilli,
      RecepcionItem.fromJson(<String, Object?>{
        'sku': 'A',
        'cantidadMilli': 48000,
      }).cantidadMilli,
      Cierre.fromJson(<String, Object?>{'totalPendienteMilli': 48000})
          .totalPendienteMilli,
    ];

    final copia = OrdenTrabajo.fromJson(<String, Object?>{
      'id': 'o-1',
      'folio': 'OT-1',
      'brigadaId': 'b-1',
      'creadaEn': _iso,
    });

    expect(copia.creadaEn.isUtc, isTrue);
    for (final cantidad in cantidades) {
      expect(cantidad, isA<int>());
    }
  });
}
