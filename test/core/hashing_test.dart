import 'package:flutter_test/flutter_test.dart';

import 'package:mister/core/canonical_json.dart';
import 'package:mister/core/hashing.dart';

void main() {
  group('SHA-256', () {
    test('vector conocido "abc"', () {
      expect(
        sha256Text('abc'),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
    });

    test('vector conocido de cadena vacía', () {
      expect(
        sha256Text(''),
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
    });

    test('sha256Hex equivale a sha256Text en UTF-8', () {
      expect(sha256Hex(<int>[97, 98, 99]), sha256Text('abc'));
      expect(isSha256Hex(sha256Text('Mister')), isTrue);
    });

    test('sha256Json usa el JSON canónico', () {
      final a = sha256Json(<String, Object?>{'b': 1, 'a': 2});
      final b = sha256Json(<String, Object?>{'a': 2, 'b': 1});

      expect(a, b);
      expect(a, sha256Text(canonicalJson(<String, Object?>{'a': 2, 'b': 1})));
    });
  });

  group('computeAuditHash', () {
    String hashFor({
      String prev = genesisHash,
      int seq = 1,
      String occurredAt = '2026-01-01T00:00:00.000Z',
      String actorId = 'user-1',
      String action = 'orden.creada',
      String entityType = 'orden_trabajo',
      String entityId = 'ot-1',
      String payloadJson = '{"a":1}',
    }) {
      return computeAuditHash(
        prevHash: prev,
        seq: seq,
        occurredAt: occurredAt,
        actorId: actorId,
        action: action,
        entityType: entityType,
        entityId: entityId,
        payloadJson: payloadJson,
      );
    }

    test('génesis es SHA-256 hexadecimal de 64 ceros', () {
      expect(genesisHash, '0' * 64);
      expect(isSha256Hex(genesisHash), isTrue);
    });

    test('coincide con la fórmula documentada', () {
      final esperado = sha256Text(
        <String>[
          genesisHash,
          '1',
          '2026-01-01T00:00:00.000Z',
          'user-1',
          'orden.creada',
          'orden_trabajo',
          'ot-1',
          '{"a":1}',
        ].join('\n'),
      );

      expect(hashFor(), esperado);
    });

    test('es reproducible y hexadecimal', () {
      expect(hashFor(), hashFor());
      expect(isSha256Hex(hashFor()), isTrue);
    });

    test('cambia con cada campo del material', () {
      final base = hashFor();
      expect(hashFor(action: 'otra'), isNot(base));
      expect(hashFor(payloadJson: '{"a":2}'), isNot(base));
      expect(hashFor(seq: 2), isNot(base));
      expect(hashFor(actorId: 'user-2'), isNot(base));
      expect(hashFor(entityType: 'otra'), isNot(base));
      expect(hashFor(entityId: 'ot-2'), isNot(base));
      expect(hashFor(occurredAt: '2026-01-01T00:00:01.000Z'), isNot(base));
      expect(hashFor(prev: 'f' * 64), isNot(base));
    });
  });

  group('isSha256Hex', () {
    test('acepta solo 64 hex minúsculas', () {
      expect(isSha256Hex('a' * 64), isTrue);
      expect(isSha256Hex('A' * 64), isFalse);
      expect(isSha256Hex('a' * 63), isFalse);
      expect(isSha256Hex('a' * 65), isFalse);
      expect(isSha256Hex('g' * 64), isFalse);
      expect(isSha256Hex(''), isFalse);
    });
  });

  group('computeDocumentHash', () {
    test('es determinista para mapas con distinto orden', () {
      final a = computeDocumentHash(<String, Object?>{
        'id': 's-1',
        'items': <Object?>[
          <String, Object?>{'sku': 'A', 'cantidadMilli': 1000},
        ],
      });
      final b = computeDocumentHash(<String, Object?>{
        'items': <Object?>[
          <String, Object?>{'cantidadMilli': 1000, 'sku': 'A'},
        ],
        'id': 's-1',
      });

      expect(a, b);
      expect(isSha256Hex(a), isTrue);
    });
  });
}
