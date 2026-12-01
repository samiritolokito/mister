import 'package:flutter_test/flutter_test.dart';
import 'package:mister/models/brigada.dart';

void main() {
  // JSON real emitido por `Brigade.toJson()` de Almacén (`/api/brigades`).
  const brigadeDeAlmacen = <String, Object?>{
    'id': 'brig-0001',
    'name': 'Brigada Norte',
    'supervisorName': 'Juan Pérez',
    'phone': '+34 600 123 456',
    'notes': 'Turno de mañana',
    'isActive': true,
    'createdAt': '2026-11-29T10:15:30.000Z',
  };

  group('Brigada.fromJson real de Brigade (Almacén)', () {
    test('parsea todos los campos de Brigade', () {
      final b = Brigada.fromJson(brigadeDeAlmacen);

      expect(b.id, 'brig-0001');
      expect(b.name, 'Brigada Norte');
      expect(b.supervisorName, 'Juan Pérez');
      expect(b.phone, '+34 600 123 456');
      expect(b.notes, 'Turno de mañana');
      expect(b.isActive, isTrue);
      expect(b.createdAt, DateTime.utc(2026, 11, 29, 10, 15, 30));
      expect(b.createdAt.isUtc, isTrue);
    });

    test('supervisorName/phone null y notes vacío', () {
      final b = Brigada.fromJson(<String, Object?>{
        ...brigadeDeAlmacen,
        'supervisorName': null,
        'phone': null,
        'notes': '',
        'isActive': false,
      });

      expect(b.supervisorName, isNull);
      expect(b.phone, isNull);
      expect(b.notes, '');
      expect(b.isActive, isFalse);
      expect(b.activa, isFalse);
    });

    test('campos extra Mister por defecto en Brigade real', () {
      final b = Brigada.fromJson(brigadeDeAlmacen);

      expect(b.almacenId, isNull);
      expect(b.origen, Brigada.origenMister);
      expect(b.esDeMister, isTrue);
      expect(b.esDeAlmacen, isFalse);
    });
  });

  group('Alias español', () {
    test('nombre/responsable/contacto/activa/notas', () {
      final b = Brigada.fromJson(brigadeDeAlmacen);

      expect(b.nombre, b.name);
      expect(b.responsable, b.supervisorName);
      expect(b.contacto, b.phone);
      expect(b.activa, b.isActive);
      expect(b.notas, b.notes);
    });
  });

  group('Roundtrip toJson/fromJson', () {
    test('construida → toJson → fromJson → igual', () {
      final original = Brigada(
        id: 'b1',
        name: 'Brigada Sur',
        supervisorName: 'Ana Gómez',
        phone: '600 000 000',
        notes: 'Nota interna',
        isActive: false,
        createdAt: DateTime.utc(2026, 11, 29, 10, 15, 30, 123),
        almacenId: 'alm-99',
        origen: Brigada.origenAlmacen,
      );

      final restored = Brigada.fromJson(original.toJson());

      expect(restored, original);
      expect(restored.hashCode, original.hashCode);
      expect(restored.toJson(), original.toJson());
      expect(restored.createdAt.isUtc, isTrue);
      expect(
        restored.createdAt.microsecondsSinceEpoch,
        original.createdAt.microsecondsSinceEpoch,
      );
    });

    test('Brigade real → toJson → fromJson → igual', () {
      final b = Brigada.fromJson(brigadeDeAlmacen);
      expect(Brigada.fromJson(b.toJson()), b);
    });

    test('createdAt normaliza a UTC', () {
      // Mismo instante, distinta zona/offset → igual tras parseo.
      final a = Brigada.fromJson(<String, Object?>{
        ...brigadeDeAlmacen,
        'createdAt': '2026-11-29T12:15:30.000+02:00',
      });
      final b = Brigada.fromJson(brigadeDeAlmacen);

      expect(a.createdAt.isUtc, isTrue);
      expect(a.createdAt, DateTime.utc(2026, 11, 29, 10, 15, 30));
      expect(a.createdAt, b.createdAt);
    });
  });

  group('Campos extra Mister', () {
    test('almacenId nullable + origen mister|almacen', () {
      final local = Brigada(id: 'x', name: 'X', createdAt: DateTime.utc(2026));
      expect(local.almacenId, isNull);
      expect(local.origen, Brigada.origenMister);

      final synced = local.copyWith(
        almacenId: 'alm-1',
        origen: Brigada.origenAlmacen,
      );
      expect(synced.almacenId, 'alm-1');
      expect(synced.origen, 'almacen');
      expect(synced.esDeAlmacen, isTrue);

      final json = synced.toJson();
      expect(json['almacenId'], 'alm-1');
      expect(json['origen'], 'almacen');
      expect(Brigada.fromJson(json), synced);
    });

    test('origen robusto: mayúsculas/acentos/desconocido', () {
      Brigada con(Object? origen) => Brigada.fromJson(<String, Object?>{
        ...brigadeDeAlmacen,
        'origen': origen,
      });

      expect(con('ALMACEN').origen, 'almacen');
      expect(con('almacén').origen, 'almacen');
      expect(con('Mister').origen, 'mister');
      expect(con('otro').origen, 'mister');
      expect(con(null).origen, 'mister');
      expect(con('').origen, 'mister');
    });

    test('almacenId se lee de claves almacenId/almacen_id', () {
      expect(
        Brigada.fromJson(<String, Object?>{
          ...brigadeDeAlmacen,
          'almacenId': 'a1',
        }).almacenId,
        'a1',
      );
      expect(
        Brigada.fromJson(<String, Object?>{
          ...brigadeDeAlmacen,
          'almacen_id': 'a2',
        }).almacenId,
        'a2',
      );
      expect(
        Brigada.fromJson(<String, Object?>{
          ...brigadeDeAlmacen,
          'almacenId': '',
        }).almacenId,
        isNull,
      );
    });
  });

  group('Parsing robusto', () {
    test('JSON mínimo / vacío no lanza', () {
      final minimal = Brigada.fromJson(<String, Object?>{
        'id': 'x',
        'name': 'Solo nombre',
      });
      expect(minimal.id, 'x');
      expect(minimal.name, 'Solo nombre');
      expect(minimal.supervisorName, isNull);
      expect(minimal.phone, isNull);
      expect(minimal.notes, '');
      expect(minimal.isActive, isTrue);
      expect(minimal.almacenId, isNull);
      expect(minimal.origen, Brigada.origenMister);
      expect(
        minimal.createdAt,
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      );

      final empty = Brigada.fromJson(const <String, Object?>{});
      expect(empty.id, '');
      expect(empty.name, '');
      expect(empty.createdAt.isUtc, isTrue);
    });

    test('isActive robusto: bool/num/string', () {
      bool activa(Object? v) => Brigada.fromJson(<String, Object?>{
        ...brigadeDeAlmacen,
        'isActive': v,
      }).isActive;

      expect(activa(true), isTrue);
      expect(activa(false), isFalse);
      expect(activa(1), isTrue);
      expect(activa(0), isFalse);
      expect(activa('1'), isTrue);
      expect(activa('0'), isFalse);
      expect(activa('true'), isTrue);
      expect(activa('false'), isFalse);
      expect(activa('SI'), isTrue);
      expect(activa('no'), isFalse);
      expect(activa('activa'), isTrue);
      expect(activa('inactiva'), isFalse);
      expect(activa(null), isTrue); // ausente/null → por defecto activa
      expect(activa('???'), isTrue); // desconocido → fallback
    });

    test('createdAt robusto: ISO/offset/epoch/inválido', () {
      DateTime creado(Object? v) => Brigada.fromJson(<String, Object?>{
        ...brigadeDeAlmacen,
        'createdAt': v,
      }).createdAt;

      expect(
        creado('2026-11-29T10:15:30Z'),
        DateTime.utc(2026, 11, 29, 10, 15, 30),
      );
      expect(creado('2026-11-29T10:15:30.000Z').isUtc, isTrue);
      expect(creado(0), DateTime.fromMillisecondsSinceEpoch(0, isUtc: true));
      expect(
        creado(1000),
        DateTime.fromMillisecondsSinceEpoch(1000, isUtc: true),
      );
      expect(creado(null), DateTime.fromMillisecondsSinceEpoch(0, isUtc: true));
      expect(creado(''), DateTime.fromMillisecondsSinceEpoch(0, isUtc: true));
      expect(
        creado('no-es-fecha'),
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      );
    });

    test('alias español en claves JSON y snake_case', () {
      final b = Brigada.fromJson(<String, Object?>{
        'id': 'x',
        'nombre': 'Brigada',
        'responsable': 'Luis',
        'contacto': '123',
        'notas': 'nota',
        'activa': false,
        'created_at': '2026-11-29T10:15:30Z',
      });

      expect(b.name, 'Brigada');
      expect(b.nombre, 'Brigada');
      expect(b.supervisorName, 'Luis');
      expect(b.responsable, 'Luis');
      expect(b.phone, '123');
      expect(b.contacto, '123');
      expect(b.notes, 'nota');
      expect(b.notas, 'nota');
      expect(b.isActive, isFalse);
      expect(b.activa, isFalse);
      expect(b.createdAt, DateTime.utc(2026, 11, 29, 10, 15, 30));
    });
  });

  group('Inmutabilidad', () {
    test('copyWith no muta el original', () {
      final original = Brigada(
        id: 'x',
        name: 'X',
        createdAt: DateTime.utc(2026),
      );
      final copia = original.copyWith(name: 'Y', isActive: false);

      expect(original.name, 'X');
      expect(original.isActive, isTrue);
      expect(copia.name, 'Y');
      expect(copia.isActive, isFalse);
      expect(original == copia, isFalse);
    });
  });
}
