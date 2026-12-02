import 'package:flutter_test/flutter_test.dart';

import 'package:mister/core/canonical_json.dart';

void main() {
  group('canonicalJson', () {
    test('ordena claves en todos los niveles', () {
      final a = canonicalJson(<String, Object?>{
        'b': 2,
        'a': <String, Object?>{'d': 4, 'c': 3},
      });
      final b = canonicalJson(<String, Object?>{
        'a': <String, Object?>{'c': 3, 'd': 4},
        'b': 2,
      });

      expect(a, b);
      expect(a, '{"a":{"c":3,"d":4},"b":2}');
    });

    test('mantiene el orden de las listas', () {
      expect(canonicalJson(<Object?>[2, 1]), '[2,1]');
      expect(
        canonicalJson(<String, Object?>{
          'items': <Object?>[
            <String, Object?>{'b': 1, 'a': 2},
            <String, Object?>{'z': 3},
          ],
        }),
        '{"items":[{"a":2,"b":1},{"z":3}]}',
      );
    });

    test('normaliza DateTime a UTC ISO-8601', () {
      final fecha = DateTime.parse('2026-01-01T05:00:00+05:00');

      expect(
        canonicalJson(<String, Object?>{'d': fecha}),
        '{"d":"2026-01-01T00:00:00.000Z"}',
      );
    });

    test('convierte claves no-string a string y las ordena', () {
      expect(
        canonicalJson(<Object?, Object?>{101: 'a', 2: 'b'}),
        '{"101":"a","2":"b"}',
      );
    });

    test('null, booleanos y números se conservan', () {
      expect(
        canonicalJson(<String, Object?>{'n': null, 'b': true, 'i': 48000}),
        '{"b":true,"i":48000,"n":null}',
      );
    });

    test('es estable con distintos órdenes de inserción', () {
      final uno = <String, Object?>{};
      uno['z'] = 1;
      uno['a'] = <String, Object?>{'y': 2, 'b': 3};

      final otro = <String, Object?>{};
      otro['a'] = <String, Object?>{'b': 3, 'y': 2};
      otro['z'] = 1;

      expect(canonicalJson(uno), canonicalJson(otro));
    });
  });

  group('asJsonMap', () {
    test('acepta Map<String, Object?> y Map genérico', () {
      expect(asJsonMap(<String, Object?>{'a': 1}), <String, Object?>{'a': 1});
      expect(asJsonMap(<Object?, Object?>{'a': 1}), <String, Object?>{'a': 1});
    });

    test('lanza FormatException si no es objeto', () {
      expect(() => asJsonMap(<Object?>[1, 2]), throwsFormatException);
      expect(() => asJsonMap('texto'), throwsFormatException);
    });
  });
}
