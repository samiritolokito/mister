import 'package:flutter_test/flutter_test.dart';
import 'package:mister/core/almacen_client.dart';
import 'package:mister/core/api_service.dart';
import 'package:mister/core/brigada_repository.dart';
import 'package:mister/models/brigada.dart';

void main() {
  final creadaEn = DateTime.utc(2024, 1, 1);

  Brigada brigada(
    String id, {
    String? name,
    bool activa = true,
    String? almacenId,
    String origen = Brigada.origenMister,
    String? responsable,
    String? contacto,
    String notas = '',
  }) => Brigada(
    id: id,
    name: name ?? 'Brigada $id',
    createdAt: creadaEn,
    isActive: activa,
    almacenId: almacenId,
    origen: origen,
    supervisorName: responsable,
    phone: contacto,
    notes: notas,
  );

  // -------------------------------------------------------------------------
  // sync con Almacén
  // -------------------------------------------------------------------------

  test(
    'sync: upsert por id/almacenId + conserva local + origen=almacen',
    () async {
      final fake = FakeAlmacenClient();
      final repo = BrigadaRepository(fake);

      // Brigada local pura (origen mister sin almacenId).
      repo.add(brigada('local-1', name: 'Local', origen: Brigada.origenMister));

      // Remota sin origen=almacen ni almacenId: el repo debe marcarlo.
      fake.brigadesResult = <Brigada>[brigada('a1', name: 'Remota')];

      final before = DateTime.now().toUtc();
      final result = await repo.sync();
      final after = DateTime.now().toUtc();

      // origen=almacen marcado por el repositorio.
      final remota = repo.porId('a1');
      expect(remota, isNotNull);
      expect(remota!.origen, Brigada.origenAlmacen);
      expect(remota.origen, 'almacen');
      expect(remota.esDeAlmacen, isTrue);
      expect(remota.almacenId, 'a1'); // key id
      expect(remota.name, 'Remota');

      // Conserva brigada local (origen mister sin almacenId).
      final local = repo.porId('local-1');
      expect(local, isNotNull);
      expect(local!.name, 'Local');
      expect(local.origen, Brigada.origenMister);
      expect(local.almacenId, isNull);

      expect(result.length, 2);
      expect(repo.items.length, 2);

      // _syncEn fijado UTC.
      expect(repo.syncEn, isNotNull);
      expect(repo.syncEn!.isUtc, isTrue);
      expect(repo.syncEn!.isBefore(before), isFalse);
      expect(repo.syncEn!.isAfter(after), isFalse);
      expect(repo.lastError, isNull);
      expect(fake.llamadasBrigades, 1); // GET /api/brigades
    },
  );

  test('sync: upsert no duplica; actualiza datos; conserva locales', () async {
    final fake = FakeAlmacenClient();
    final repo = BrigadaRepository(fake);
    repo.add(brigada('local-1', name: 'Local'));

    fake.brigadesResult = <Brigada>[brigada('a1', name: 'Antes')];
    await repo.sync();
    expect(repo.items.length, 2);

    // Segundo sync: misma key, datos nuevos → reemplaza, no duplica.
    fake.brigadesResult = <Brigada>[brigada('a1', name: 'Después')];
    await repo.sync();

    expect(repo.items.length, 2); // no duplicó
    expect(repo.porId('a1')!.name, 'Después');
    expect(repo.porId('a1')!.origen, Brigada.origenAlmacen);
    expect(repo.porId('local-1')!.name, 'Local'); // local conservada
  });

  test('sync: upsert por almacenId contra entrada local vinculada', () async {
    final fake = FakeAlmacenClient();
    final repo = BrigadaRepository(fake);

    // Local vinculada a Almacén por almacenId (no es "local pura").
    repo.add(brigada('m1', name: 'Local', almacenId: 'a1'));

    fake.brigadesResult = <Brigada>[
      brigada('a1', name: 'Desde Almacén', almacenId: 'a1'),
    ];
    await repo.sync();

    expect(repo.items.length, 1); // upsert por almacenId
    expect(repo.porId('a1')!.name, 'Desde Almacén');
    expect(repo.porId('a1')!.origen, Brigada.origenAlmacen);
    expect(repo.porId('m1'), isNull);
  });

  test('sync: no borra locales; varias remotas se agregan', () async {
    final fake = FakeAlmacenClient();
    final repo = BrigadaRepository(fake);
    repo.add(brigada('local-1', name: 'Local'));

    fake.brigadesResult = <Brigada>[
      brigada('a1', name: 'A1'),
      brigada('a2', name: 'A2'),
    ];
    await repo.sync();

    expect(repo.items.length, 3);
    expect(repo.porId('local-1'), isNotNull);
    expect(repo.porId('a1'), isNotNull);
    expect(repo.porId('a2'), isNotNull);
  });

  test(
    'sync: ApiException setea lastError + re-lanza; cache intacto',
    () async {
      final fake = FakeAlmacenClient();
      final repo = BrigadaRepository(fake);
      repo.add(brigada('local-1', name: 'Local'));

      const error = ApiException(statusCode: 500, message: 'boom');
      fake.error = error;

      await expectLater(
        repo.sync(),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 500)
              .having((e) => e.message, 'message', 'boom'),
        ),
      );

      // lastError seteado con el ApiException.
      expect(repo.lastError, isNotNull);
      expect(repo.lastError, same(error));
      expect(repo.lastError!.message, 'boom');

      // Cache local intacto; _syncEn no cambió.
      expect(repo.items.length, 1);
      expect(repo.porId('local-1')!.name, 'Local');
      expect(repo.syncEn, isNull);

      // Offline: load() devuelve cache.
      expect(repo.load().single.id, 'local-1');
    },
  );

  test('sync: ApiException no pisa syncEn previo', () async {
    final fake = FakeAlmacenClient();
    final repo = BrigadaRepository(fake);

    fake.brigadesResult = <Brigada>[brigada('a1', name: 'A1')];
    await repo.sync();
    final syncEnOk = repo.syncEn;
    expect(syncEnOk, isNotNull);

    fake.error = const ApiException(statusCode: 0, message: 'sin red');
    await expectLater(repo.sync(), throwsA(isA<ApiException>()));

    expect(repo.syncEn, syncEnOk); // sin cambios
    expect(repo.lastError!.message, 'sin red');
    expect(repo.porId('a1'), isNotNull); // cache conservado
  });

  // -------------------------------------------------------------------------
  // load() offline → cache
  // -------------------------------------------------------------------------

  test('load() offline devuelve cache sin tocar Almacén', () {
    final fake = FakeAlmacenClient()
      ..error = const ApiException(statusCode: 0, message: 'offline');
    final repo = BrigadaRepository(fake);
    repo.add(brigada('local-1', name: 'Local'));

    final items = repo.load();

    expect(items.single.id, 'local-1');
    expect(fake.llamadasBrigades, 0); // no red
  });

  // -------------------------------------------------------------------------
  // CRUD local (sin tocar Almacén)
  // -------------------------------------------------------------------------

  test('CRUD local: add, porId, update, remove; sin tocar Almacén', () async {
    final fake = FakeAlmacenClient();
    final repo = BrigadaRepository(fake);

    // add
    final b = repo.add(
      brigada('b1', name: 'Uno', origen: Brigada.origenMister),
    );
    expect(b.id, 'b1');
    expect(repo.items.length, 1);

    // porId
    expect(repo.porId('b1')!.name, 'Uno');
    expect(repo.porId('nope'), isNull);

    // update
    final okUpdate = repo.update(brigada('b1', name: 'Uno editado'));
    expect(okUpdate, isTrue);
    expect(repo.porId('b1')!.name, 'Uno editado');
    expect(repo.update(brigada('zz', name: 'X')), isFalse); // no existe
    expect(repo.items.length, 1);

    // remove
    expect(repo.remove('b1'), isTrue);
    expect(repo.porId('b1'), isNull);
    expect(repo.remove('b1'), isFalse); // ya no existe
    expect(repo.items, isEmpty);

    // No POST/escritura hacia Almacén; no siquiera GET en CRUD.
    expect(fake.llamadasBrigades, 0);
  });

  // -------------------------------------------------------------------------
  // activas
  // -------------------------------------------------------------------------

  test('activas filtra isActive', () {
    final repo = BrigadaRepository(FakeAlmacenClient());
    repo.add(brigada('a', name: 'Activa', activa: true));
    repo.add(brigada('i', name: 'Inactiva', activa: false));
    repo.add(brigada('b', name: 'Otra activa', activa: true));

    final activas = repo.activas();

    expect(activas.length, 2);
    expect(activas.map((b) => b.id), containsAll(<String>['a', 'b']));
    expect(activas.every((b) => b.isActive), isTrue);
    expect(activas.any((b) => b.id == 'i'), isFalse);
  });

  // -------------------------------------------------------------------------
  // buscar
  // -------------------------------------------------------------------------

  test('buscar: case-insensitive, trim, varios campos; vacío → todas', () {
    final repo = BrigadaRepository(FakeAlmacenClient());
    repo.add(brigada('b1', name: 'Brigada Norte', responsable: 'Ana'));
    repo.add(brigada('b2', name: 'Brigada Sur', contacto: '555-1234'));
    repo.add(brigada('b3', name: 'Otra', notas: 'urgente norte'));

    // por nombre, sin distinguir mayúsculas.
    expect(
      repo.buscar('norte').map((b) => b.id),
      containsAll(<String>['b1', 'b3']),
    );
    expect(repo.buscar('  NORTE  ').length, 2); // trim
    expect(repo.buscar('sur').single.id, 'b2');

    // por responsable.
    expect(repo.buscar('ana').single.id, 'b1');

    // por contacto.
    expect(repo.buscar('555').single.id, 'b2');

    // por notas.
    expect(repo.buscar('urgente').single.id, 'b3');

    // por id.
    expect(repo.buscar('b2').single.id, 'b2');

    // sin match.
    expect(repo.buscar('zzzzz'), isEmpty);

    // query vacía → todas.
    expect(repo.buscar('').length, 3);
    expect(repo.buscar('   ').length, 3);
  });
}

/// Fake [AlmacenClient] **sin red**: `brigades()` devuelve datos o lanza.
class FakeAlmacenClient extends AlmacenClient {
  FakeAlmacenClient()
    : super(ApiService(baseUrl: 'http://fake.test', token: 'fake'));

  List<Brigada> brigadesResult = <Brigada>[];
  ApiException? error;
  int llamadasBrigades = 0;

  @override
  Future<List<Brigada>> brigades() async {
    llamadasBrigades++;
    final err = error;
    if (err != null) throw err;
    return List<Brigada>.from(brigadesResult);
  }
}
