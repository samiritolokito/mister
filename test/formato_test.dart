import 'package:flutter_test/flutter_test.dart';
import 'package:mister/core/formato.dart';

void main() {
  group('formatearMilesimas', () {
    test('milésimas a decimal de 3 cifras sin double', () {
      expect(formatearMilesimas(0), '0.000');
      expect(formatearMilesimas(1), '0.001');
      expect(formatearMilesimas(999), '0.999');
      expect(formatearMilesimas(1000), '1.000');
      expect(formatearMilesimas(1500), '1.500');
      expect(formatearMilesimas(48000), '48.000');
      expect(formatearMilesimas(123456789), '123456.789');
    });

    test('negativos', () {
      expect(formatearMilesimas(-1), '-0.001');
      expect(formatearMilesimas(-1500), '-1.500');
    });
  });
}
