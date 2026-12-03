/// Cola de salida (outbox) offline de Mister (PL.2).
///
/// Reglas:
/// - Solo se encola **contenido validado** (SO.1/CL.1) y con su `hash`
///   SHA-256: la evidencia no se recalcula ni se pierde.
/// - La clave de idempotencia es `kind + id`: reencolar el mismo documento no
///   lo duplica ni reemplaza su hash original.
/// - `flush` envía en orden FIFO; un fallo conserva la entrada con su
///   `intentos` y `ultimoError` y se detiene para no romper el orden.
/// - No escribe inventario de Almacén ni muta eventos append-only.
library;

import 'dart:convert';

import 'hashing.dart';

/// Tipo de documento encolado.
enum OutboxKind {
  /// `mister.recepcion` v1 (CL.1).
  recepcion('recepcion'),

  /// `mister.solicitud` v1 (SO.1).
  solicitud('solicitud');

  const OutboxKind(this.wire);

  /// Valor estable en almacenamiento/JSON.
  final String wire;

  /// Convierte un valor de cable; desconocido → `null`.
  static OutboxKind? desde(Object? valor) {
    final texto = valor?.toString().trim().toLowerCase();
    for (final kind in values) {
      if (kind.wire == texto) return kind;
    }
    return null;
  }
}

/// Entrada inmutable de la cola.
class OutboxEntry {
  /// Crea la entrada.
  const OutboxEntry({
    required this.kind,
    required this.id,
    required this.payload,
    required this.hash,
    required this.creadaEn,
    this.intentos = 0,
    this.ultimoError,
  });

  /// Tipo de documento.
  final OutboxKind kind;

  /// Id del documento (idempotencia en el servidor).
  final String id;

  /// Contenido original validado (texto/JSON).
  final String payload;

  /// SHA-256 del contenido original.
  final String hash;

  /// Momento de encolado (UTC).
  final DateTime creadaEn;

  /// Intentos de envío fallidos.
  final int intentos;

  /// Último error legible, si hubo.
  final String? ultimoError;

  /// Clave estable de idempotencia.
  String get clave => '${kind.wire}:$id';

  /// `true` si ya se intentó al menos una vez.
  bool get reintentada => intentos > 0;

  /// Copia con los campos indicados.
  OutboxEntry copyWith({int? intentos, String? ultimoError}) => OutboxEntry(
    kind: kind,
    id: id,
    payload: payload,
    hash: hash,
    creadaEn: creadaEn,
    intentos: intentos ?? this.intentos,
    ultimoError: ultimoError ?? this.ultimoError,
  );

  /// Serializa para el almacenamiento.
  Map<String, Object?> toJson() => <String, Object?>{
    'kind': kind.wire,
    'id': id,
    'payload': payload,
    'hash': hash,
    'creadaEn': creadaEn.toUtc().toIso8601String(),
    'intentos': intentos,
    'ultimoError': ultimoError,
  };

  /// Reconstruye desde almacenamiento; lanza [FormatException] si es inválida.
  factory OutboxEntry.fromJson(Map<String, Object?> json) {
    final kind = OutboxKind.desde(json['kind']);
    final id = json['id'];
    final payload = json['payload'];
    final hash = json['hash'];
    final creadaEn = DateTime.tryParse(json['creadaEn']?.toString() ?? '');
    if (kind == null) {
      throw const FormatException('Entrada de outbox con kind inválido.');
    }
    if (id is! String || id.trim().isEmpty) {
      throw const FormatException('Entrada de outbox sin id.');
    }
    if (payload is! String || payload.isEmpty) {
      throw const FormatException('Entrada de outbox sin payload.');
    }
    if (hash is! String || !isSha256Hex(hash)) {
      throw const FormatException('Entrada de outbox con hash inválido.');
    }
    if (creadaEn == null) {
      throw const FormatException('Entrada de outbox sin fecha válida.');
    }
    final intentos = json['intentos'];
    return OutboxEntry(
      kind: kind,
      id: id.trim(),
      payload: payload,
      hash: hash,
      creadaEn: creadaEn.toUtc(),
      intentos: intentos is int && intentos >= 0 ? intentos : 0,
      ultimoError: json['ultimoError']?.toString(),
    );
  }

  /// Hash del documento a partir de su [payload]; el mismo que SO.1/CL.1.
  static String hashDe(String payload) => sha256Text(payload);
}

/// Almacenamiento de la cola (inyectable; en producción SharedPreferences).
abstract class OutboxStorage {
  /// Carga las entradas persistidas.
  Future<List<OutboxEntry>> load();

  /// Persiste la lista completa (idempotente).
  Future<void> save(List<OutboxEntry> entries);
}

/// Almacenamiento en memoria (tests y fallback).
class MemoryOutboxStorage implements OutboxStorage {
  /// Crea el almacenamiento con [inicial] opcional.
  MemoryOutboxStorage([List<OutboxEntry> inicial = const <OutboxEntry>[]])
    : _entries = List<OutboxEntry>.of(inicial);

  List<OutboxEntry> _entries;

  @override
  Future<List<OutboxEntry>> load() async => List<OutboxEntry>.of(_entries);

  @override
  Future<void> save(List<OutboxEntry> entries) async {
    _entries = List<OutboxEntry>.of(entries);
  }
}

/// Resultado de un `flush`.
class FlushResult {
  /// Crea el resultado.
  const FlushResult({
    required this.enviadas,
    required this.pendientes,
    this.deteneEn,
  });

  /// Cuántas se enviaron y quitaron de la cola.
  final int enviadas;

  /// Cuántas siguen pendientes.
  final int pendientes;

  /// Primera entrada que falló, si hubo.
  final OutboxEntry? deteneEn;

  /// `true` si la cola quedó vacía.
  bool get completo => pendientes == 0;

  /// `true` si algo falló y quedó pendiente.
  bool get huboFallo => deteneEn != null;
}

/// Cola de salida offline.
class Outbox {
  /// Crea la cola sobre [storage].
  Outbox({OutboxStorage? storage})
    : _storage = storage ?? MemoryOutboxStorage();

  final OutboxStorage _storage;
  final Map<String, OutboxEntry> _porClave = <String, OutboxEntry>{};
  bool _cargada = false;

  /// Entradas actuales en orden FIFO (solo lectura).
  List<OutboxEntry> get entradas =>
      List<OutboxEntry>.unmodifiable(_porClave.values);

  /// `true` si hay algo por enviar.
  bool get hayPendientes => _porClave.isNotEmpty;

  /// Carga lo persistido (una sola vez; no pisa lo ya encolado en memoria).
  Future<void> cargar() async {
    if (_cargada) return;
    final guardadas = await _storage.load();
    for (final entrada in guardadas) {
      _porClave.putIfAbsent(entrada.clave, () => entrada);
    }
    _cargada = true;
  }

  /// Encola [payload] validado; no duplica por (`kind`, `id`).
  ///
  /// Devuelve `true` si se agregó y `false` si ya existía (se conserva la
  /// primera evidencia/hash).
  Future<bool> encolar({
    required OutboxKind kind,
    required String id,
    required String payload,
    required String hash,
    DateTime? creadaEn,
  }) async {
    final limpio = id.trim();
    if (limpio.isEmpty) {
      throw ArgumentError('El id del documento es obligatorio.');
    }
    if (payload.isEmpty) {
      throw ArgumentError('El payload no puede estar vacío.');
    }
    if (!isSha256Hex(hash)) {
      throw ArgumentError('El hash debe ser SHA-256 hexadecimal.');
    }
    final entrada = OutboxEntry(
      kind: kind,
      id: limpio,
      payload: payload,
      hash: hash,
      creadaEn: (creadaEn ?? DateTime.now()).toUtc(),
    );
    if (_porClave.containsKey(entrada.clave)) return false;
    _porClave[entrada.clave] = entrada;
    await _persistir();
    return true;
  }

  /// Encola una recepción (CL.1) con el hash de su contenido.
  Future<bool> encolarRecepcion({
    required String id,
    required String payload,
    required String hash,
    DateTime? creadaEn,
  }) => encolar(
    kind: OutboxKind.recepcion,
    id: id,
    payload: payload,
    hash: hash,
    creadaEn: creadaEn,
  );

  /// Encola una solicitud (SO.1) con el hash de su contenido.
  Future<bool> encolarSolicitud({
    required String id,
    required String payload,
    required String hash,
    DateTime? creadaEn,
  }) => encolar(
    kind: OutboxKind.solicitud,
    id: id,
    payload: payload,
    hash: hash,
    creadaEn: creadaEn,
  );

  /// Envía en FIFO con [enviar]. Al fallar conserva la entrada y se detiene.
  ///
  /// [enviar] debe ser idempotente por `entry.id` (BE.4); la cola nunca
  /// vuelve a enviar una entrada confirmada.
  Future<FlushResult> flush(
    Future<void> Function(OutboxEntry entry) enviar,
  ) async {
    await cargar();
    var enviadas = 0;
    OutboxEntry? fallo;
    for (final entrada in List<OutboxEntry>.of(_porClave.values)) {
      try {
        await enviar(entrada);
        _porClave.remove(entrada.clave);
        enviadas++;
        await _persistir();
      } catch (error) {
        final actualizada = entrada.copyWith(
          intentos: entrada.intentos + 1,
          ultimoError: error.toString(),
        );
        _porClave[entrada.clave] = actualizada;
        fallo = actualizada;
        await _persistir();
        break;
      }
    }
    return FlushResult(
      enviadas: enviadas,
      pendientes: _porClave.length,
      deteneEn: fallo,
    );
  }

  /// Quita una entrada (p. ej. descartada explícitamente). No se usa para
  /// "reintentar": un fallo se queda en la cola.
  Future<bool> quitar(OutboxKind kind, String id) async {
    final removida = _porClave.remove('${kind.wire}:${id.trim()}');
    if (removida != null) await _persistir();
    return removida != null;
  }

  Future<void> _persistir() => _storage.save(_porClave.values.toList());
}

/// Codifica/decodifica la lista completa para un almacén tipo clave-valor.
String encodeOutbox(List<OutboxEntry> entries) =>
    jsonEncode(<Object?>[for (final entrada in entries) entrada.toJson()]);

/// Decodifica la lista; las entradas corruptas se descartan sin lanzar.
List<OutboxEntry> decodeOutbox(String? raw) {
  if (raw == null || raw.trim().isEmpty) return <OutboxEntry>[];
  final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException {
    return <OutboxEntry>[];
  }
  if (decoded is! List) return <OutboxEntry>[];
  final entradas = <OutboxEntry>[];
  for (final crudo in decoded) {
    if (crudo is! Map) continue;
    try {
      entradas.add(
        OutboxEntry.fromJson(<String, Object?>{
          for (final entrada in crudo.entries)
            entrada.key.toString(): entrada.value,
        }),
      );
    } on FormatException {
      // Entrada corrupta: se descarta para no bloquear la cola.
    }
  }
  return entradas;
}
