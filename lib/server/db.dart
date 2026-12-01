import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

/// Versión del esquema de Mister que entiende este código.
///
/// Debe coincidir con la cantidad de migraciones en
/// [misterMigrationAssets]: cada archivo sube `user_version` en 1.
const int misterSchemaVersion = 2;

/// Migraciones ordenadas del esquema (una por versión).
///
/// 001 es infraestructura (BE.1) y 002 el dominio + triggers (BE.2).
const List<String> misterMigrationAssets = <String>[
  'assets/sql/001_mister_schema.sql',
  'assets/sql/002_mister_domain.sql',
];

/// Primera migración (BE.1). Se conserva por compatibilidad de herramientas.
const String misterSchemaAsset = 'assets/sql/001_mister_schema.sql';

/// Envoltorio de SQLite para el backend propio de Mister.
///
/// Garantías:
/// - `PRAGMA foreign_keys = ON`.
/// - `PRAGMA journal_mode = WAL` (lectores concurrentes con un escritor).
/// - `PRAGMA busy_timeout` para tolerar bloqueos breves.
/// - Transacciones de escritura con `BEGIN IMMEDIATE` (un solo escritor).
/// - No se anidan transacciones.
///
/// No conoce ni abre la base de Almacén: cada instancia apunta a su propio
/// archivo. El inventario de Almacén es de solo lectura y no se toca aquí.
class MisterDatabase {
  MisterDatabase._(this.raw);

  /// Conexión nativa de `package:sqlite3`.
  final Database raw;

  bool _inTransaction = false;

  /// Abre (o crea) la base en [path] y aplica las migraciones pendientes.
  ///
  /// [migrations] permite inyectar los SQL en tests o en un entrypoint. Cada
  /// elemento es una versión: el índice `i` deja `user_version = i + 1`. Si es
  /// `null`, se leen [misterMigrationAssets] desde el disco (útil en `bin/` y
  /// tests). La app embebida puede cargar los mismos assets con `rootBundle`.
  ///
  /// La primera migración se ejecuta fuera de transacción porque contiene
  /// PRAGMAs (`journal_mode`); el resto se aplica con `BEGIN IMMEDIATE`.
  ///
  /// Lanza [StateError] con mensaje en español si la base fue creada por una
  /// versión más nueva o si falta una migración.
  static MisterDatabase open(String path, {List<String>? migrations}) {
    final file = File(path);
    final parent = file.parent;
    if (!parent.existsSync()) {
      parent.createSync(recursive: true);
    }

    final db = sqlite3.open(path);
    try {
      db.execute('PRAGMA foreign_keys = ON');
      db.execute('PRAGMA journal_mode = WAL');
      db.execute('PRAGMA synchronous = NORMAL');
      db.execute('PRAGMA busy_timeout = 5000');

      final scripts = migrations ?? _loadDefaultMigrations();
      final target = scripts.length;
      if (target == 0) {
        throw StateError('No hay migraciones de Mister para aplicar.');
      }
      if (migrations == null && target != misterSchemaVersion) {
        throw StateError(
          'Las migraciones de Mister ($target) no coinciden con la versión '
          'esperada ($misterSchemaVersion).',
        );
      }

      final version = _readInt(db, 'PRAGMA user_version');
      if (version > target) {
        throw StateError(
          'La base de Mister fue creada por una versión más nueva '
          '($version > $target). Actualiza la aplicación.',
        );
      }

      for (var i = version; i < target; i++) {
        final sql = scripts[i];
        if (sql.trim().isEmpty) {
          throw StateError('La migración ${i + 1} de Mister está vacía.');
        }
        if (i == 0) {
          // 001 contiene PRAGMAs; no puede ejecutarse dentro de una transacción.
          db.execute(sql);
          db.execute('PRAGMA user_version = 1');
        } else {
          _applyMigration(db, sql, i + 1);
        }
      }

      return MisterDatabase._(db);
    } catch (_) {
      db.dispose();
      rethrow;
    }
  }

  /// Versión aplicada del esquema (`PRAGMA user_version`).
  int get schemaVersion => _readInt(raw, 'PRAGMA user_version');

  /// Modo de journal actual (debe ser `wal`).
  String get journalMode {
    final rows = raw.select('PRAGMA journal_mode');
    if (rows.isEmpty) return '';
    return rows.first['journal_mode']?.toString().toLowerCase() ?? '';
  }

  /// `true` si las claves foráneas están activas.
  bool get foreignKeysEnabled => _readInt(raw, 'PRAGMA foreign_keys') == 1;

  /// `busy_timeout` efectivo en milisegundos.
  int get busyTimeoutMs => _readInt(raw, 'PRAGMA busy_timeout');

  /// `true` mientras hay una transacción abierta en esta conexión.
  bool get inTransaction => _inTransaction;

  /// Ejecuta un `SELECT` y devuelve mapas columna → valor.
  List<Map<String, Object?>> selectMaps(
    String sql, [
    List<Object?> params = const [],
  ]) {
    final rows = raw.select(sql, params);
    return rows.map(_rowToMap).toList(growable: false);
  }

  /// Ejecuta un `SELECT` y devuelve la primera fila, o `null`.
  Map<String, Object?>? selectOne(
    String sql, [
    List<Object?> params = const [],
  ]) {
    final rows = selectMaps(sql, params);
    return rows.isEmpty ? null : rows.first;
  }

  /// Ejecuta una sentencia de escritura y devuelve filas afectadas.
  int execute(String sql, [List<Object?> params = const []]) {
    raw.execute(sql, params);
    return raw.updatedRows;
  }

  /// Último `rowid` insertado.
  int get lastInsertRowId => raw.lastInsertRowId;

  /// Ejecuta [body] dentro de `BEGIN IMMEDIATE`.
  ///
  /// Cualquier excepción hace `ROLLBACK` y se propaga. No anida transacciones:
  /// si ya hay una abierta lanza [StateError].
  T tx<T>(T Function() body) {
    if (_inTransaction) {
      throw StateError('No se anidan transacciones en Mister.');
    }
    _inTransaction = true;
    raw.execute('BEGIN IMMEDIATE');
    try {
      final result = body();
      raw.execute('COMMIT');
      return result;
    } catch (_) {
      try {
        raw.execute('ROLLBACK');
      } catch (_) {
        // Si el rollback falla, SQLite ya cerró la transacción.
      }
      rethrow;
    } finally {
      _inTransaction = false;
    }
  }

  /// Cierra la conexión.
  void close() => raw.dispose();

  static List<String> _loadDefaultMigrations() {
    return <String>[
      for (final asset in misterMigrationAssets) _readAsset(asset),
    ];
  }

  static String _readAsset(String asset) {
    final file = File(asset);
    if (!file.existsSync()) {
      throw StateError(
        'No se encontró la migración de Mister en "$asset". '
        'Ejecuta desde la raíz del proyecto o pasa las migraciones '
        'explícitamente.',
      );
    }
    return file.readAsStringSync();
  }

  /// Aplica una migración y actualiza `user_version` de forma atómica.
  static void _applyMigration(Database db, String sql, int version) {
    db.execute('BEGIN IMMEDIATE');
    try {
      db.execute(sql);
      db.execute('PRAGMA user_version = $version');
      db.execute('COMMIT');
    } catch (_) {
      try {
        db.execute('ROLLBACK');
      } catch (_) {
        // Si el rollback falla, SQLite ya cerró la transacción.
      }
      rethrow;
    }
  }

  static int _readInt(Database db, String sql) {
    final rows = db.select(sql);
    if (rows.isEmpty) return 0;
    final value = rows.first.values.first;
    if (value is int) return value;
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  static Map<String, Object?> _rowToMap(Row row) {
    final map = <String, Object?>{};
    for (final key in row.keys) {
      map[key] = row[key];
    }
    return map;
  }
}
