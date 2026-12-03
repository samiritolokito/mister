/// Parser estricto de `mister.solicitud` v1 (SO.1).
///
/// El contenido se trata **como datos**: nunca se ejecuta ni se interpretan
/// instrucciones incluidas en el archivo/QR. Las cantidades deben ser enteras
/// en milésimas ([int]); un decimal se rechaza (no se trunca).
///
/// El [SolicitudMaterial.hash] es el SHA-256 del contenido original (bytes o
/// texto), para conservar la evidencia.
library;

import 'dart:convert';

import '../models/solicitud_item.dart';
import '../models/solicitud_material.dart';
import 'hashing.dart';

/// Raíz permitida del contrato.
const Set<String> _clavesRaiz = <String>{
  'format',
  'version',
  'solicitudId',
  'brigadaId',
  'generadoEn',
  'items',
  'notas',
};

/// Claves permitidas por ítem.
const Set<String> _clavesItem = <String>{
  'sku',
  'nombre',
  'unidad',
  'cantidadMilli',
  'notas',
};

/// Parsea un texto JSON `mister.solicitud` v1.
///
/// [origen] debe ser [OrigenSolicitud.archivo] o [OrigenSolicitud.qr]; el
/// llamador puede usar [OrigenSolicitud.manual] cuando construye el modelo a
/// mano. [archivoOrigen] se conserva como evidencia.
///
/// Lanza [FormatException] con mensaje en español si el contenido no cumple el
/// contrato.
SolicitudMaterial parseSolicitud(
  String raw, {
  String? archivoOrigen,
  OrigenSolicitud origen = OrigenSolicitud.archivo,
}) {
  return _parse(
    raw,
    hash: sha256Text(raw),
    archivoOrigen: archivoOrigen,
    origen: origen,
  );
}

/// Como [parseSolicitud], pero calcula el hash sobre los bytes originales.
///
/// Útil para archivos: el SHA-256 de los bytes es la evidencia exacta aunque
/// el texto tenga otro encoding equivalente.
SolicitudMaterial parseSolicitudBytes(
  List<int> bytes, {
  String? archivoOrigen,
  OrigenSolicitud origen = OrigenSolicitud.archivo,
}) {
  final raw = utf8.decode(bytes);
  return _parse(
    raw,
    hash: sha256Hex(bytes),
    archivoOrigen: archivoOrigen,
    origen: origen,
  );
}

SolicitudMaterial _parse(
  String raw, {
  required String hash,
  required String? archivoOrigen,
  required OrigenSolicitud origen,
}) {
  if (raw.trim().isEmpty) {
    throw const FormatException('El contenido de la solicitud está vacío.');
  }

  final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException {
    throw const FormatException(
      'El contenido de la solicitud no es JSON válido.',
    );
  }
  if (decoded is! Map) {
    throw const FormatException(
      'La solicitud debe ser un objeto JSON en la raíz.',
    );
  }
  final json = <String, Object?>{
    for (final entrada in decoded.entries)
      entrada.key.toString(): entrada.value,
  };

  _rechazarClaves(json, _clavesRaiz, r'$');

  if (json['format'] != 'mister.solicitud') {
    throw const FormatException(
      'format debe ser exactamente "mister.solicitud".',
    );
  }
  final version = json['version'];
  if (version is! int || version != 1) {
    throw const FormatException('version debe ser exactamente 1.');
  }

  final solicitudId = _textoObligatorio(json, 'solicitudId');
  final brigadaId = _textoObligatorio(json, 'brigadaId');
  final generadoEn = _fechaObligatoria(json, 'generadoEn');
  final notas = _textoOpcional(json, 'notas') ?? '';

  final itemsRaw = json['items'];
  if (itemsRaw is! List || itemsRaw.isEmpty) {
    throw const FormatException(
      'items debe ser una lista con al menos un elemento.',
    );
  }

  final items = <SolicitudItem>[];
  for (var i = 0; i < itemsRaw.length; i++) {
    final item = itemsRaw[i];
    if (item is! Map) {
      throw FormatException('items[$i] debe ser un objeto JSON.');
    }
    final mapa = <String, Object?>{
      for (final entrada in item.entries) entrada.key.toString(): entrada.value,
    };
    _rechazarClaves(mapa, _clavesItem, 'items[$i]');

    final sku = _textoObligatorio(mapa, 'sku', 'items[$i].sku');
    final unidad = _textoObligatorio(mapa, 'unidad', 'items[$i].unidad');
    final cantidad = mapa['cantidadMilli'];
    if (cantidad is! int || cantidad < 0) {
      throw FormatException(
        'items[$i].cantidadMilli debe ser un entero en milésimas '
        '(mayor o igual a 0).',
      );
    }
    items.add(
      SolicitudItem(
        sku: sku,
        nombre: _textoOpcional(mapa, 'nombre') ?? '',
        unidad: unidad,
        cantidadMilli: cantidad,
        notas: _textoOpcional(mapa, 'notas') ?? '',
      ),
    );
  }

  return SolicitudMaterial(
    id: solicitudId,
    brigadaId: brigadaId,
    origen: origen,
    estado: 'recibida',
    items: items,
    creadaEn: generadoEn,
    hash: hash,
    archivoOrigen: archivoOrigen,
    notas: notas,
  );
}

void _rechazarClaves(
  Map<String, Object?> json,
  Set<String> permitidas,
  String ruta,
) {
  for (final clave in json.keys) {
    if (!permitidas.contains(clave)) {
      throw FormatException('$ruta: propiedad no permitida "$clave".');
    }
  }
}

String _textoObligatorio(
  Map<String, Object?> json,
  String clave, [
  String? campo,
]) {
  final valor = json[clave];
  if (valor is! String || valor.trim().isEmpty) {
    throw FormatException(
      '${campo ?? clave} es obligatorio y no puede estar vacío.',
    );
  }
  return valor.trim();
}

String? _textoOpcional(Map<String, Object?> json, String clave) {
  final valor = json[clave];
  if (valor == null) return null;
  if (valor is! String) {
    throw FormatException('$clave debe ser texto.');
  }
  return valor;
}

DateTime _fechaObligatoria(Map<String, Object?> json, String clave) {
  final valor = json[clave];
  if (valor is! String) {
    throw FormatException('$clave debe ser una fecha ISO-8601.');
  }
  final fecha = DateTime.tryParse(valor);
  if (fecha == null) {
    throw FormatException('$clave no es una fecha ISO-8601 válida.');
  }
  return fecha.toUtc();
}
