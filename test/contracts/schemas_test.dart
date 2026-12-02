import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:mister/models/asignacion_estado.dart';
import 'package:mister/models/origen.dart';
import 'package:mister/models/recepcion.dart';
import 'package:mister/models/solicitud_material.dart';

/// CT.1 — Contratos JSON `mister.*` v1 y `AsignacionEstado`.
///
/// Los modelos DOM.1 son tolerantes a propósito; los contratos se validan aquí
/// con un validador JSON-Schema mínimo (sin dependencias nuevas).
void main() {
  late Map<String, Object?> solicitudSchema;
  late Map<String, Object?> recepcionSchema;
  late Map<String, Object?> asignacionSchema;

  Map<String, Object?> leer(String ruta) {
    final archivo = File(ruta);
    expect(archivo.existsSync(), isTrue, reason: 'Falta $ruta');
    final valor = jsonDecode(archivo.readAsStringSync());
    return valor as Map<String, Object?>;
  }

  Map<String, Object?> ejemplo(String nombre) =>
      leer('docs/schemas/examples/$nombre.json');

  setUpAll(() {
    solicitudSchema = leer('docs/schemas/mister.solicitud.schema.json');
    recepcionSchema = leer('docs/schemas/mister.recepcion.schema.json');
    asignacionSchema = leer('docs/schemas/AsignacionEstado.schema.json');
  });

  group('schemas', () {
    test('son objetos JSON Schema con required', () {
      for (final schema in <Map<String, Object?>>[
        solicitudSchema,
        recepcionSchema,
        asignacionSchema,
      ]) {
        expect(schema[r'$schema'], startsWith('http://json-schema.org/'));
        expect(schema['type'], 'object');
        expect(schema['required'], isA<List<Object?>>());
        expect(schema['required'], isNotEmpty);
      }
    });

    test('fijan format/version exactos en los contratos mister.*', () {
      expect(
        _propiedad(solicitudSchema, 'format')['const'],
        'mister.solicitud',
      );
      expect(_propiedad(solicitudSchema, 'version')['const'], 1);
      expect(
        _propiedad(recepcionSchema, 'format')['const'],
        'mister.recepcion',
      );
      expect(_propiedad(recepcionSchema, 'version')['const'], 1);
    });

    test('todas las cantidades *Milli son integer, nunca number', () {
      final noInteger = <String>[];
      for (final schema in <Map<String, Object?>>[
        solicitudSchema,
        recepcionSchema,
        asignacionSchema,
      ]) {
        _revisarCantidades(schema, noInteger);
      }

      expect(noInteger, isEmpty);
    });
  });

  group('ejemplos válidos', () {
    test('mister.solicitud v1 parsea y hace round-trip', () {
      final json = ejemplo('solicitud_valida');

      expect(validarEsquema(json, solicitudSchema), isEmpty);

      final solicitud = SolicitudMaterial.fromJson(json);
      expect(solicitud.id, 'SOL-2026-0001');
      expect(solicitud.brigadaId, 'BRG-01');
      expect(solicitud.creadaEn, DateTime.parse('2026-01-15T10:30:00.000Z'));
      expect(solicitud.items, hasLength(2));
      expect(solicitud.items.first.sku, 'CEM-42');
      expect(solicitud.items.first.cantidadMilli, 48000);
      expect(solicitud.items.first.cantidadMilli, isA<int>());
      expect(solicitud.items[1].cantidadMilli, 12000);
      expect(SolicitudMaterial.fromJson(solicitud.toJson()), solicitud);
    });

    test('mister.recepcion v1 parsea y hace round-trip', () {
      final json = ejemplo('recepcion_valida');

      expect(validarEsquema(json, recepcionSchema), isEmpty);

      final recepcion = Recepcion.fromJson(json);
      expect(recepcion.ordenId, 'OT-2026-000001');
      expect(recepcion.solicitudId, 'SOL-2026-0001');
      expect(recepcion.recibidoPor, 'Ana Pérez');
      expect(recepcion.items, hasLength(2));
      expect(recepcion.items.first.recibidoMilli, 48000);
      expect(recepcion.items[1].recibidoMilli, 8000);
      expect(recepcion.items[1].pendienteMilli, 4000);
      expect(recepcion.completa, isFalse);
      expect(Recepcion.fromJson(recepcion.toJson()), recepcion);
    });

    test('AsignacionEstado parsea y hace round-trip', () {
      final json = ejemplo('asignacion_estado_valido');

      expect(validarEsquema(json, asignacionSchema), isEmpty);

      final estado = AsignacionEstado.fromJson(json);
      expect(estado.asignacionId, 'ASG-2026-0007');
      expect(estado.ordenId, 'OT-2026-000001');
      expect(estado.origen, OrigenRegistro.almacen);
      expect(estado.ordenOrigen, OrigenRegistro.mister);
      expect(estado.estado, EstadoAsignacion.enPreparacion);
      expect(estado.items, hasLength(2));
      expect(estado.items.first.pendienteMilli, 0);
      expect(estado.items[1].pendienteMilli, 4000);
      expect(AsignacionEstado.fromJson(estado.toJson()), estado);
    });
  });

  group('ejemplos inválidos', () {
    test('solicitud con version distinta de 1', () {
      final errores = validarEsquema(
        ejemplo('solicitud_invalida_version'),
        solicitudSchema,
      );

      expect(errores, isNotEmpty);
      expect(errores.join(' '), contains('version'));
    });

    test('solicitud con cantidad decimal', () {
      final errores = validarEsquema(
        ejemplo('solicitud_invalida_cantidad'),
        solicitudSchema,
      );

      expect(errores, isNotEmpty);
      expect(errores.join(' '), contains('cantidadMilli'));
    });

    test('solicitud sin items', () {
      final errores = validarEsquema(
        ejemplo('solicitud_invalida_sin_items'),
        solicitudSchema,
      );

      expect(errores, isNotEmpty);
      expect(errores.join(' '), contains('items'));
    });

    test('recepción sin recibidoPor', () {
      final errores = validarEsquema(
        ejemplo('recepcion_invalida_faltante'),
        recepcionSchema,
      );

      expect(errores, isNotEmpty);
      expect(errores.join(' '), contains('recibidoPor'));
    });

    test('AsignacionEstado con estado no permitido', () {
      final errores = validarEsquema(
        ejemplo('asignacion_estado_invalido_estado'),
        asignacionSchema,
      );

      expect(errores, isNotEmpty);
      expect(errores.join(' '), contains('estado'));
    });
  });

  group('regresiones de contrato', () {
    test('propiedad extra es rechazada', () {
      final json = <String, Object?>{
        ...ejemplo('solicitud_valida'),
        'extra': 1,
      };

      expect(validarEsquema(json, solicitudSchema), isNotEmpty);
    });

    test('cantidad negativa es rechazada', () {
      final json = ejemplo('solicitud_valida');
      final items = (json['items']! as List<Object?>).toList();
      final primero = Map<String, Object?>.from(items.first! as Map);
      primero['cantidadMilli'] = -1;
      items[0] = primero;

      final errores = validarEsquema(<String, Object?>{
        ...json,
        'items': items,
      }, solicitudSchema);

      expect(errores, isNotEmpty);
    });

    test('sinStock (camelCase) es rechazado por el schema y el parser cae a '
        'pendiente', () {
      final json = <String, Object?>{
        'asignacionId': 'ASG-1',
        'estado': 'sinStock',
        'items': <Object?>[],
        'actualizadoEn': '2026-01-15T12:00:00.000Z',
      };

      expect(validarEsquema(json, asignacionSchema), isNotEmpty);
      expect(
        AsignacionEstado.fromJson(json).estado,
        EstadoAsignacion.pendiente,
      );
    });

    test('format incorrecto es rechazado', () {
      final json = <String, Object?>{
        ...ejemplo('recepcion_valida'),
        'format': 'mister.solicitud',
      };

      expect(validarEsquema(json, recepcionSchema), isNotEmpty);
    });
  });
}

Map<String, Object?> _propiedad(Map<String, Object?> schema, String clave) {
  final properties = schema['properties']! as Map;
  return Map<String, Object?>.from(properties[clave]! as Map);
}

/// Recorre el schema y añade a [errores] las propiedades `*Milli` cuyo tipo no
/// sea `integer`.
void _revisarCantidades(Object? nodo, List<String> errores) {
  if (nodo is Map) {
    final properties = nodo['properties'];
    if (properties is Map) {
      for (final entrada in properties.entries) {
        final nombre = entrada.key.toString();
        final sub = entrada.value;
        if (nombre.endsWith('Milli') &&
            sub is Map &&
            sub['type'] != 'integer') {
          errores.add('$nombre no es integer');
        }
      }
    }
    for (final valor in nodo.values) {
      _revisarCantidades(valor, errores);
    }
  } else if (nodo is List) {
    for (final valor in nodo) {
      _revisarCantidades(valor, errores);
    }
  }
}

/// Validador JSON-Schema mínimo (subconjunto usado por estos contratos).
List<String> validarEsquema(
  Object? valor,
  Map<String, Object?> schema, {
  String ruta = r'$',
}) {
  final errores = <String>[];
  _validar(valor, schema, ruta, errores);
  return errores;
}

void _validar(
  Object? valor,
  Map<String, Object?> schema,
  String ruta,
  List<String> errores,
) {
  final tipo = schema['type'];
  if (tipo is String && !_tipoCorrecto(valor, tipo)) {
    errores.add('$ruta: se esperaba $tipo');
    return;
  }

  if (schema.containsKey('const') && valor != schema['const']) {
    errores.add('$ruta: se esperaba ${schema['const']}');
  }

  final permitidos = schema['enum'];
  if (permitidos is List && !permitidos.contains(valor)) {
    errores.add('$ruta: valor no permitido ($valor)');
  }

  if (valor is String) {
    final minLength = schema['minLength'];
    if (minLength is int && valor.length < minLength) {
      errores.add('$ruta: longitud mínima $minLength');
    }
    if (schema['format'] == 'date-time' && DateTime.tryParse(valor) == null) {
      errores.add('$ruta: fecha inválida');
    }
  } else if (valor is int) {
    final minimo = schema['minimum'];
    if (minimo is num && valor < minimo) {
      errores.add('$ruta: mínimo $minimo');
    }
  }

  if (valor is List) {
    final minItems = schema['minItems'];
    if (minItems is int && valor.length < minItems) {
      errores.add('$ruta: mínimo $minItems elementos');
    }
    final items = schema['items'];
    if (items is Map) {
      final sub = Map<String, Object?>.from(items);
      for (var i = 0; i < valor.length; i++) {
        _validar(valor[i], sub, '$ruta[$i]', errores);
      }
    }
  }

  if (valor is Map) {
    final properties = schema['properties'];
    final props = properties is Map
        ? Map<String, Object?>.from(properties)
        : const <String, Object?>{};

    final required = schema['required'];
    if (required is List) {
      for (final clave in required) {
        final nombre = clave.toString();
        if (!valor.containsKey(nombre)) {
          errores.add('$ruta: falta $nombre');
        }
      }
    }

    for (final entrada in valor.entries) {
      final nombre = entrada.key.toString();
      final sub = props[nombre];
      if (sub is Map) {
        _validar(
          entrada.value,
          Map<String, Object?>.from(sub),
          '$ruta.$nombre',
          errores,
        );
      } else if (schema['additionalProperties'] == false) {
        errores.add('$ruta: propiedad no permitida "$nombre"');
      }
    }
  }
}

bool _tipoCorrecto(Object? valor, String tipo) {
  switch (tipo) {
    case 'object':
      return valor is Map;
    case 'array':
      return valor is List;
    case 'string':
      return valor is String;
    case 'integer':
      return valor is int;
    case 'number':
      return valor is num;
    case 'boolean':
      return valor is bool;
    case 'null':
      return valor == null;
    default:
      return true;
  }
}
