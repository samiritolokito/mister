import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

/// Versión del esquema de Mister que entiende este código.
const int misterSchemaVersion = 1;

/// Ruta del esquema empaquetado como asset (`pubspec.yaml`).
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

  /// Abre (o crea) la base en [path] y aplica el esquema si es nueva.
  ///
  /// [schema] permite inyectar el SQL en tests o en el entrypoint. Si es
  /// `null`, se lee [misterSchemaAsset] desde el disco (útil en `bin/` y
  /// tests). La app embebida puede cargar el mismo asset con `rootBundle`.
  ///
  /// Lanza [StateError] con mensaje en español si la base fue creada por una
  /// versión más nueva o si falta el esquema de una base nueva.
  static MisterDatabase open(String path, {String? schema}) {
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

      final version = _readInt(db, 'PRAGMA user_version');
      if (version == 0) {
        final sql = schema ?? _loadSchemaFromDisk();
        if (sql.trim().isEmpty) {
          throw StateError('El esquema de Mister está vacío.');
        }
        db.execute(sql);
        db.execute('PRAGMA user_version = $misterSchemaVersion');
      } else if (version > misterSchemaVersion) {
        throw StateError(
          'La base de Mister fue creada por una versión más nueva '
          '($version > $misterSchemaVersion). Actualiza la aplicación.',
        );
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

  static String _loadSchemaFromDisk() {
    final file = File(misterSchemaAsset);
    if (!file.existsSync()) {
      throw StateError(
        'No se encontró el esquema de Mister en "$misterSchemaAsset". '
        'Ejecuta desde la raíz del proyecto o pasa el SQL explícitamente.',
      );
    }
    return file.readAsStringSync();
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
