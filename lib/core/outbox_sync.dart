/// Integración de la cola offline ([Outbox]) con la API y la UI (PL.2).
///
/// La cola guarda el **contenido validado** con su hash SHA-256 y lo reenvía
/// tal cual, en orden FIFO. El servidor es idempotente por `id`, así que un
/// reintento nunca duplica una recepción/solicitud ya confirmada.
///
/// - `flush` no lanza si falla el envío: la entrada se conserva con su
///   `intentos`/`ultimoError` y se detiene para respetar el orden.
/// - Solo se encola contenido; este servicio no inventa ni recalcula reglas
///   de inventario. El cierre de OT **no** se encola porque depende de una
///   recepción ya confirmada por el servidor.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../models/solicitud_material.dart';
import 'api_service.dart';
import 'outbox.dart';

/// Cola de salida observable para la UI.
class OutboxSync extends ChangeNotifier {
  /// Crea el servicio sobre [outbox] y el cliente [api] de Mister.
  OutboxSync({required this.outbox, required this.api});

  final Outbox outbox;
  final ApiService api;

  bool _cargada = false;
  bool _enviando = false;
  FlushResult? _ultimo;

  /// Entradas actuales en orden FIFO (solo lectura).
  List<OutboxEntry> get entradas => outbox.entradas;

  /// Cuántos envíos quedan pendientes.
  int get pendientes => outbox.entradas.length;

  /// `true` si hay algo por enviar.
  bool get hayPendientes => outbox.hayPendientes;

  /// `true` mientras un `flush` está en curso.
  bool get enviando => _enviando;

  /// Resultado del último `flush`, si hubo.
  FlushResult? get ultimo => _ultimo;

  /// Carga lo persistido (una sola vez; no pisa lo ya encolado en memoria).
  Future<void> cargar() async {
    if (_cargada) return;
    await outbox.cargar();
    _cargada = true;
    notifyListeners();
  }

  /// Encola una recepción con el JSON exacto que se enviará al servidor.
  ///
  /// Devuelve `true` si se agregó; `false` si ya estaba en cola (se conserva
  /// la primera evidencia).
  Future<bool> encolarRecepcion(Map<String, Object?> payload) async {
    final id = _idDe(payload);
    final texto = jsonEncode(payload);
    final agregada = await outbox.encolar(
      kind: OutboxKind.recepcion,
      id: id,
      payload: texto,
      hash: OutboxEntry.hashDe(texto),
    );
    notifyListeners();
    return agregada;
  }

  /// Encola una solicitud validada con su hash de contenido.
  Future<bool> encolarSolicitud(SolicitudMaterial solicitud) async {
    final texto = jsonEncode(solicitud.toJson());
    final agregada = await outbox.encolar(
      kind: OutboxKind.solicitud,
      id: solicitud.id,
      payload: texto,
      hash: OutboxEntry.hashDe(texto),
    );
    notifyListeners();
    return agregada;
  }

  /// Reenvía lo pendiente en FIFO. Nunca lanza por un fallo de red.
  Future<FlushResult> flush() async {
    await cargar();
    if (_enviando) {
      return _ultimo ?? FlushResult(enviadas: 0, pendientes: pendientes);
    }
    _enviando = true;
    notifyListeners();
    try {
      final resultado = await outbox.flush((entrada) async {
        final decoded = jsonDecode(entrada.payload);
        if (decoded is! Map) {
          throw const FormatException(
            'El contenido de la cola no es un objeto JSON.',
          );
        }
        await api.post(_ruta(entrada.kind), decoded);
      });
      _ultimo = resultado;
      return resultado;
    } finally {
      _enviando = false;
      notifyListeners();
    }
  }

  /// Descarta una entrada (p. ej. un rechazo definitivo del servidor).
  Future<bool> descartar(OutboxEntry entrada) async {
    final quitada = await outbox.quitar(entrada.kind, entrada.id);
    if (quitada) notifyListeners();
    return quitada;
  }

  static String _idDe(Map<String, Object?> payload) {
    final id = payload['id']?.toString().trim() ?? '';
    if (id.isEmpty) {
      throw ArgumentError('La recepción a encolar no tiene id.');
    }
    return id;
  }

  static String _ruta(OutboxKind kind) => switch (kind) {
    OutboxKind.recepcion => '/api/recepcion',
    OutboxKind.solicitud => '/api/solicitudes',
  };
}
