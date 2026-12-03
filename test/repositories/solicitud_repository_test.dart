import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:mister/core/hashing.dart';
import 'package:mister/models/solicitud_item.dart';
import 'package:mister/models/solicitud_material.dart';
import 'package:mister/repositories/solicitud_repository.dart';

String _raw({
  String id = 'SOL-1',
  String brigada = 'BRG-01',
  int cantidad = 48000,
  String generadoEn = '2026-02-01T09:00:00Z',
}) => jsonEncode(<String, Object?>{
  'format': 'mister.solicitud',
  'version': 1,
  'solicitudId': id,
  'brigadaId': brigada,
  'generadoEn': generadoEn,
  'items': <Object?>[
    <String, Object?>{
      'sku': 'CEM-42',
      'unidad': 'SACO',
      'cantidadMilli': cantidad,
    },
  ],
});

void main() {
  late SolicitudRepository repo;

  setUp(() => repo = SolicitudRepository());

  test('importar guarda la solicitud con origen, archivo y hash', () {
    final raw = _raw();
    final solicitud = repo.importar(raw, archivoOrigen: 'sol.json');

    expect(repo.items, hasLength(1));
    expect(repo.porId('SOL-1'), same(solicitud));
    expect(solicitud.origen, OrigenSolicitud.archivo);
    expect(solicitud.archivoOrigen, 'sol.json');
    expect(solicitud.hash, sha256Text(raw));
    expect(solicitud.items.single.cantidadMilli, 48000);
  });

  test('importarBytes conserva el hash de los bytes originales', () {
    final bytes = utf8.encode(_raw());
    final solicitud = repo.importarBytes(bytes, origen: OrigenSolicitud.qr);

    expect(solicitud.hash, sha256Hex(bytes));
    expect(solicitud.origen, OrigenSolicitud.qr);
  });

  test('mismo id es idempotente y conserva la primera evidencia', () {
    final primera = repo.importar(
      _raw(cantidad: 1000),
      archivoOrigen: 'primera.json',
    );
    final segunda = repo.importar(
      _raw(cantidad: 2000),
      archivoOrigen: 'segunda.json',
    );

    expect(segunda, same(primera));
    expect(repo.items, hasLength(1));
    expect(repo.porId('SOL-1')!.items.single.cantidadMilli, 1000);
    expect(repo.porId('SOL-1')!.archivoOrigen, 'primera.json');
  });

  test('guardar no muta ni reemplaza una solicitud existente', () {
    final original = SolicitudMaterial(
      id: 'SOL-1',
      brigadaId: 'BRG-01',
      creadaEn: DateTime.utc(2026, 2, 1),
      items: const <SolicitudItem>[
        SolicitudItem(sku: 'CEM-42', unidad: 'SACO', cantidadMilli: 10),
      ],
    );
    final reemplazo = SolicitudMaterial(
      id: 'SOL-1',
      brigadaId: 'BRG-02',
      creadaEn: DateTime.utc(2026, 2, 2),
    );

    expect(repo.guardar(original), same(original));
    expect(repo.guardar(reemplazo), same(original));
    expect(repo.porId('SOL-1')!.brigadaId, 'BRG-01');
  });

  test('porBrigada filtra y ordena por fecha descendente', () {
    repo.importar(_raw(id: 'SOL-1', generadoEn: '2026-02-01T09:00:00Z'));
    repo.importar(_raw(id: 'SOL-2', generadoEn: '2026-02-03T09:00:00Z'));
    repo.importar(
      _raw(id: 'SOL-3', brigada: 'BRG-02', generadoEn: '2026-02-02T09:00:00Z'),
    );

    final deBrigada = repo.porBrigada('BRG-01');

    expect(deBrigada.map((s) => s.id), <String>['SOL-2', 'SOL-1']);
    expect(repo.porBrigada('BRG-02').single.id, 'SOL-3');
    expect(repo.porBrigada('NO-EXISTE'), isEmpty);
    expect(repo.existe('SOL-1'), isTrue);
    expect(repo.existe('SOL-9'), isFalse);
  });

  test('un contenido inválido no modifica el store', () {
    repo.importar(_raw());

    expect(
      () => repo.importar('{"format":"mister.solicitud","version":9}'),
      throwsFormatException,
    );
    expect(repo.items, hasLength(1));
  });

  test('items y exportarJson son inmutables y completos', () {
    repo.importar(_raw());

    expect(() => repo.items.add(repo.items.first), throwsUnsupportedError);

    final exportado = jsonDecode(repo.exportarJson()) as List<Object?>;
    expect(exportado, hasLength(1));
    final solicitud = exportado.first! as Map<String, Object?>;
    expect(solicitud['id'], 'SOL-1');
    expect(solicitud['hash'], isNotEmpty);
  });
}
