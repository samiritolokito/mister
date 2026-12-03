import 'package:flutter_test/flutter_test.dart';

import 'package:mister/core/outbox.dart';

String _hash(String texto) => OutboxEntry.hashDe(texto);

void main() {
  late MemoryOutboxStorage storage;
  late Outbox outbox;

  setUp(() {
    storage = MemoryOutboxStorage();
    outbox = Outbox(storage: storage);
  });

  group('encolar', () {
    test('guarda payload, hash y fecha UTC', () async {
      final agregada = await outbox.encolarRecepcion(
        id: 'REC-1',
        payload: '{"format":"mister.recepcion"}',
        hash: _hash('{"format":"mister.recepcion"}'),
        creadaEn: DateTime.utc(2026, 2, 10, 9),
      );

      expect(agregada, isTrue);
      final entrada = outbox.entradas.single;
      expect(entrada.kind, OutboxKind.recepcion);
      expect(entrada.id, 'REC-1');
      expect(entrada.creadaEn, DateTime.utc(2026, 2, 10, 9));
      expect(entrada.creadaEn.isUtc, isTrue);
      expect(entrada.intentos, 0);
      expect(entrada.hash, _hash('{"format":"mister.recepcion"}'));
      expect(entrada.clave, 'recepcion:REC-1');
    });

    test('mismo id no duplica y conserva la primera evidencia', () async {
      final primero = '{"v":1}';
      final segundo = '{"v":2}';

      expect(
        await outbox.encolarRecepcion(
          id: 'REC-1',
          payload: primero,
          hash: _hash(primero),
        ),
        isTrue,
      );
      expect(
        await outbox.encolarRecepcion(
          id: ' REC-1 ',
          payload: segundo,
          hash: _hash(segundo),
        ),
        isFalse,
      );

      expect(outbox.entradas, hasLength(1));
      expect(outbox.entradas.single.payload, primero);
      expect(outbox.entradas.single.hash, _hash(primero));
    });

    test('solicitud y recepción con el mismo id conviven', () async {
      await outbox.encolarSolicitud(id: 'X-1', payload: 'a', hash: _hash('a'));
      await outbox.encolarRecepcion(id: 'X-1', payload: 'b', hash: _hash('b'));

      expect(outbox.entradas, hasLength(2));
      expect(
        outbox.entradas.map((e) => e.clave),
        containsAll(<String>['solicitud:X-1', 'recepcion:X-1']),
      );
    });

    test('rechaza id vacío, payload vacío y hash inválido', () async {
      expect(
        () => outbox.encolarRecepcion(id: ' ', payload: 'a', hash: _hash('a')),
        throwsArgumentError,
      );
      expect(
        () => outbox.encolarRecepcion(id: 'R', payload: '', hash: _hash('')),
        throwsArgumentError,
      );
      expect(
        () => outbox.encolarRecepcion(id: 'R', payload: 'a', hash: 'abc'),
        throwsArgumentError,
      );
    });
  });

  group('flush', () {
    test('envía en FIFO y vacía la cola', () async {
      await outbox.encolarRecepcion(id: 'R-1', payload: 'a', hash: _hash('a'));
      await outbox.encolarSolicitud(id: 'S-2', payload: 'b', hash: _hash('b'));

      final enviados = <String>[];
      final resultado = await outbox.flush((entrada) async {
        enviados.add(entrada.clave);
      });

      expect(enviados, <String>['recepcion:R-1', 'solicitud:S-2']);
      expect(resultado.enviadas, 2);
      expect(resultado.pendientes, 0);
      expect(resultado.completo, isTrue);
      expect(resultado.huboFallo, isFalse);
      expect(outbox.hayPendientes, isFalse);
      expect(await storage.load(), isEmpty);
    });

    test(
      'un fallo conserva la entrada, cuenta el intento y se detiene',
      () async {
        await outbox.encolarRecepcion(
          id: 'R-1',
          payload: 'a',
          hash: _hash('a'),
        );
        await outbox.encolarRecepcion(
          id: 'R-2',
          payload: 'b',
          hash: _hash('b'),
        );

        final intentos = <String>[];
        final resultado = await outbox.flush((entrada) async {
          intentos.add(entrada.id);
          if (entrada.id == 'R-1') throw StateError('sin red');
        });

        expect(intentos, <String>['R-1']);
        expect(resultado.enviadas, 0);
        expect(resultado.pendientes, 2);
        expect(resultado.huboFallo, isTrue);
        expect(resultado.deteneEn!.id, 'R-1');
        expect(resultado.deteneEn!.intentos, 1);
        expect(resultado.deteneEn!.ultimoError, contains('sin red'));
        expect(outbox.entradas, hasLength(2));

        // El reintento vuelve a empezar por la primera y limpia el error al ir.
        final segundo = await outbox.flush((entrada) async {});
        expect(segundo.enviadas, 2);
        expect(segundo.pendientes, 0);
      },
    );

    test('reintentos acumulan y el hash no cambia', () async {
      await outbox.encolarRecepcion(id: 'R-1', payload: 'a', hash: _hash('a'));

      for (var i = 0; i < 3; i++) {
        await outbox.flush((_) async => throw StateError('caído'));
      }
      final entrada = outbox.entradas.single;
      expect(entrada.intentos, 3);
      expect(entrada.hash, _hash('a'));
      expect(entrada.reintentada, isTrue);
    });

    test('no reenvía lo ya confirmado', () async {
      await outbox.encolarRecepcion(id: 'R-1', payload: 'a', hash: _hash('a'));
      await outbox.flush((_) async {});

      var llamadas = 0;
      final resultado = await outbox.flush((_) async => llamadas++);
      expect(llamadas, 0);
      expect(resultado.enviadas, 0);
      expect(resultado.completo, isTrue);
    });
  });

  group('persistencia', () {
    test('sobrevive a una nueva instancia y conserva el orden', () async {
      await outbox.encolarRecepcion(id: 'R-1', payload: 'a', hash: _hash('a'));
      await outbox.encolarSolicitud(id: 'S-1', payload: 'b', hash: _hash('b'));

      final otra = Outbox(storage: storage);
      await otra.cargar();

      expect(otra.entradas.map((e) => e.clave), <String>[
        'recepcion:R-1',
        'solicitud:S-1',
      ]);
    });

    test('cargar no pisa lo encolado antes en memoria', () async {
      await outbox.encolarRecepcion(id: 'R-1', payload: 'a', hash: _hash('a'));
      await storage.save(<OutboxEntry>[
        OutboxEntry(
          kind: OutboxKind.recepcion,
          id: 'R-1',
          payload: 'otro',
          hash: _hash('otro'),
          creadaEn: DateTime.utc(2026, 1, 1),
        ),
      ]);

      final otra = Outbox(storage: storage);
      await otra.cargar();

      expect(otra.entradas.single.payload, 'otro');
    });

    test('quitar elimina y persiste', () async {
      await outbox.encolarRecepcion(id: 'R-1', payload: 'a', hash: _hash('a'));
      expect(await outbox.quitar(OutboxKind.recepcion, 'R-1'), isTrue);
      expect(await outbox.quitar(OutboxKind.recepcion, 'R-1'), isFalse);
      expect(outbox.hayPendientes, isFalse);
      expect(await storage.load(), isEmpty);
    });
  });

  group('encode/decode', () {
    test('round-trip completo', () async {
      await outbox.encolarRecepcion(
        id: 'R-1',
        payload: '{"a":1}',
        hash: _hash('{"a":1}'),
        creadaEn: DateTime.utc(2026, 2, 10),
      );
      final texto = encodeOutbox(outbox.entradas);
      final decodificadas = decodeOutbox(texto);

      expect(decodificadas, hasLength(1));
      expect(decodificadas.single.id, 'R-1');
      expect(decodificadas.single.hash, _hash('{"a":1}'));
      expect(decodificadas.single.creadaEn, DateTime.utc(2026, 2, 10));
    });

    test('entradas corruptas se descartan sin perder las válidas', () {
      final valida = OutboxEntry(
        kind: OutboxKind.solicitud,
        id: 'S-1',
        payload: 'a',
        hash: _hash('a'),
        creadaEn: DateTime.utc(2026, 2, 10),
      );
      final texto =
          '[{"kind":"solicitud","id":"S-1","payload":"a","hash":"${_hash('a')}",'
          '"creadaEn":"2026-02-10T00:00:00.000Z","intentos":0},'
          '{"kind":"otro"},'
          '{"kind":"recepcion","id":"R-1","payload":"","hash":"x"}]';

      final decodificadas = decodeOutbox(texto);
      expect(decodificadas, hasLength(1));
      expect(decodificadas.single.id, valida.id);
    });

    test('texto nulo, vacío o roto devuelve lista vacía', () {
      expect(decodeOutbox(null), isEmpty);
      expect(decodeOutbox('   '), isEmpty);
      expect(decodeOutbox('{no'), isEmpty);
      expect(decodeOutbox('{}'), isEmpty);
    });
  });
}
