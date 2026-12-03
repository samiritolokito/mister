/// Repositorio local de solicitudes importadas (SO.1).
///
/// Guarda el modelo + sus ítems en un **store propio en memoria** (mismo
/// patrón que [BrigadaRepository] antes de conectar persistencia/PL.2).
/// No escribe en Almacén ni crea OT: solo registra la solicitud y su evidencia.
///
/// La solicitud es inmutable: si llega el mismo `id`, se conserva la primera
/// versión (idempotente) para no perder la evidencia original.
library;

import 'dart:convert';

import '../core/solicitud_parser.dart';
import '../models/solicitud_material.dart';

class SolicitudRepository {
  final List<SolicitudMaterial> _items = <SolicitudMaterial>[];

  /// Solicitudes guardadas (no modificable).
  List<SolicitudMaterial> get items =>
      List<SolicitudMaterial>.unmodifiable(_items);

  /// Importa y guarda un texto `mister.solicitud` v1.
  SolicitudMaterial importar(
    String raw, {
    String? archivoOrigen,
    OrigenSolicitud origen = OrigenSolicitud.archivo,
  }) {
    return guardar(
      parseSolicitud(raw, archivoOrigen: archivoOrigen, origen: origen),
    );
  }

  /// Importa desde bytes conservando el SHA-256 exacto como evidencia.
  SolicitudMaterial importarBytes(
    List<int> bytes, {
    String? archivoOrigen,
    OrigenSolicitud origen = OrigenSolicitud.archivo,
  }) {
    return guardar(
      parseSolicitudBytes(bytes, archivoOrigen: archivoOrigen, origen: origen),
    );
  }

  /// Guarda [solicitud] si su `id` no existe; devuelve la versión guardada.
  SolicitudMaterial guardar(SolicitudMaterial solicitud) {
    final existente = porId(solicitud.id);
    if (existente != null) return existente;
    _items.add(solicitud);
    return solicitud;
  }

  /// Solicitud por [id], o `null`.
  SolicitudMaterial? porId(String id) {
    for (final solicitud in _items) {
      if (solicitud.id == id) return solicitud;
    }
    return null;
  }

  /// Solicitudes de una brigada, más recientes primero.
  List<SolicitudMaterial> porBrigada(String brigadaId) {
    final resultado = _items
        .where((solicitud) => solicitud.brigadaId == brigadaId)
        .toList(growable: false);
    resultado.sort((a, b) => b.creadaEn.compareTo(a.creadaEn));
    return List<SolicitudMaterial>.unmodifiable(resultado);
  }

  /// `true` si existe una solicitud con [id].
  bool existe(String id) => porId(id) != null;

  /// Serializa la lista para diagnóstico/exportación (no es el contrato de
  /// importación; incluye el modelo completo).
  String exportarJson() =>
      jsonEncode([for (final solicitud in _items) solicitud.toJson()]);
}
