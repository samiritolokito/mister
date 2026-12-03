import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:mister/core/hashing.dart';
import 'package:mister/server/db.dart';
import 'package:mister/server/mister_server.dart';

/// CL.3: historial de la OT ordenado + verificación de cadena, sin edición.
void main() {
  late Directory tempDir;
  late MisterDatabase db;
  late MisterServer server;
  late MisterServerInfo info;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('mister_cl3_');
    db = MisterDatabase.open(p.join(tempDir.path, 'mister.db'));
    db.execute(
      'INSERT INTO brigada (id, nombre, creada_en) VALUES (?, ?, ?)',
      <Object?>['BRG-01', 'Brigada Uno', '2026-02-01T09:00:00Z'],
    );
    server = MisterServer(db);
    info = await server.start();
  });

  tearDown(() async {
    await server.stop();
    db.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  Future<_Res> send(String method, String path, [Object? body]) async {
    final client = HttpClient();
    try {
      final request = await client.openUrl(
        method,
        Uri.parse('${info.url}$path'),
      );
      request.headers.contentType = ContentType.json;
      request.headers.set('x-mister-actor', 'u-test');
      request.headers.set('x-mister-actor-name', 'Prueba');
      if (body != null) request.write(jsonEncode(body));
      final response = await request.close();
      final texto = await utf8.decoder.bind(response).join();
      return _Res(
        response.statusCode,
        texto.isEmpty ? null : jsonDecode(texto),
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<void> crearFlujo() async {
    expect(
      (await send('POST', '/api/solicitudes', <String, Object?>{
        'solicitudId': 'SOL-1',
        'brigadaId': 'BRG-01',
        'items': <Object?>[
          <String, Object?>{
            'sku': 'CEM-42',
            'nombre': 'Cemento gris',
            'unidad': 'SACO',
            'cantidadMilli': 48000,
          },
        ],
      })).status,
      201,
    );
    expect(
      (await send('POST', '/api/ot', <String, Object?>{
        'id': 'OT-1',
        'brigadaId': 'BRG-01',
        'solicitudId': 'SOL-1',
        'items': <Object?>[
          <String, Object?>{
            'sku': 'CEM-42',
            'unidad': 'SACO',
            'cantidadMilli': 48000,
            'asignadaMilli': 48000,
          },
        ],
      })).status,
      201,
    );
    expect(
      (await send('POST', '/api/recepcion', <String, Object?>{
        'id': 'REC-1',
        'ordenId': 'OT-1',
        'brigadaId': 'BRG-01',
        'recibidoPor': 'Ana Pérez',
        'items': <Object?>[
          <String, Object?>{
            'sku': 'CEM-42',
            'cantidadMilli': 48000,
            'recibidoMilli': 48000,
          },
        ],
      })).status,
      201,
    );
    expect(
      (await send('POST', '/api/cierre', <String, Object?>{
        'id': 'CIE-1',
        'ordenId': 'OT-1',
        'recepcionId': 'REC-1',
        'cerradoPor': 'Supervisor',
      })).status,
      201,
    );
  }

  test('timeline lista eventos en orden seq y la cadena verifica', () async {
    await crearFlujo();

    final timeline = await send('GET', '/api/ot/OT-1/timeline');
    expect(timeline.status, 200);
    final eventos = timeline.body! as List<Object?>;
    expect(eventos, isNotEmpty);

    final seqs = <int>[
      for (final evento in eventos)
        (evento! as Map<String, Object?>)['seq']! as int,
    ];
    final ordenados = List<int>.of(seqs)..sort();
    expect(seqs, ordenados);
    expect(seqs.first, greaterThanOrEqualTo(1));
    expect(seqs.toSet(), hasLength(seqs.length));

    final acciones = <String>[
      for (final evento in eventos)
        (evento! as Map<String, Object?>)['action']! as String,
    ];
    expect(acciones, contains('cierre.registrado'));

    for (final evento in eventos) {
      final mapa = evento! as Map<String, Object?>;
      expect(isSha256Hex(mapa['hash']! as String), isTrue);
      expect(isSha256Hex(mapa['prevHash']! as String), isTrue);
    }
  });

  test(
    'verify es válido y el historial no se puede editar ni borrar',
    () async {
      await crearFlujo();

      final verify = await send('GET', '/api/audit/verify');
      expect(verify.status, 200);
      final cadena = verify.body! as Map<String, Object?>;
      expect(cadena['valid'], isTrue);
      expect(cadena['firstBrokenSeq'], isNull);

      final antes = await send('GET', '/api/ot/OT-1/timeline');
      final editar = await send(
        'PUT',
        '/api/ot/OT-1/timeline',
        <String, Object?>{'action': 'falsa'},
      );
      final borrar = await send('DELETE', '/api/ot/OT-1/timeline');
      expect(editar.status, anyOf(404, 405));
      expect(borrar.status, anyOf(404, 405));

      final despues = await send('GET', '/api/ot/OT-1/timeline');
      expect(despues.body, antes.body);
    },
  );

  test('timeline de OT inexistente → 404 JSON', () async {
    final res = await send('GET', '/api/ot/OT-X/timeline');
    expect(res.status, 404);
    expect((res.body! as Map<String, Object?>)['code'], 'NO_ENCONTRADO');
  });
}

class _Res {
  const _Res(this.status, this.body);

  final int status;
  final Object? body;
}
