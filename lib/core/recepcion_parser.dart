/// Parser estricto de `mister.recepcion` v1 (CL.1).
///
/// El contenido se trata **como datos**: nunca se ejecutan instrucciones
/// incluidas en el archivo/QR. Las cantidades son enteras en milésimas
/// ([int]) y `recibidoMilli` no puede exceder `cantidadMilli`.
///
/// [Recepcion.hash] es el SHA-256 del contenido original (texto o bytes) para
/// conservar la evidencia.
library;

import 'dart:convert';

import '../models/recepcion.dart';
import 'hashing.dart';

const Set<String> _clavesRaiz = <String>{
  'format',
  'version',
  'ordenId',
  'solicitudId',
  'brigadaId',
  'recibidoPor',
  'recibidoEn',
  'items',
};

const Set<String> _clavesItem = <String>{
  'sku',
  'nombre',
  'unidad',
  'cantidadMilli',
  'recibidoMilli',
  'notas',
};

/// Parsea un texto JSON `mister.recepcion` v1.
///
/// Lanza [FormatException] con mensaje en español si no cumple el contrato.
Recepcion parseRecepcion(String raw) {
  return _parse(raw, hash: sha256Text(raw));
}

/// Como [parseRecepcion], pero con el hash SHA-256 de los bytes originales.
Recepcion parseRecepcionBytes(List<int> bytes) {
  return _parse(utf8.decode(bytes), hash: sha256Hex(bytes));
}

Recepcion _parse(String raw, {required String hash}) {
  if (raw.trim().isEmpty) {
    throw const FormatException('El contenido de la recepción está vacío.');
  }

  final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException {
    throw const FormatException(
      'El contenido de la recepción no es JSON válido.',
    );
  }
  if (decoded is! Map) {
    throw const FormatException(
      'La recepción debe ser un objeto JSON en la raíz.',
    );
  }
  final json = <String, Object?>{
    for (final entrada in decoded.entries)
      entrada.key.toString(): entrada.value,
  };

  _rechazarClaves(json, _clavesRaiz, r'$');

  if (json['format'] != 'mister.recepcion') {
    throw const FormatException(
      'format debe ser exactamente "mister.recepcion".',
    );
  }
  final version = json['version'];
  if (version is! int || version != 1) {
    throw const FormatException('version debe ser exactamente 1.');
  }

  final ordenId = _textoObligatorio(json, 'ordenId');
  final brigadaId = _textoObligatorio(json, 'brigadaId');
  final recibidoPor = _textoObligatorio(json, 'recibidoPor');
  final recibidoEn = _fechaObligatoria(json, 'recibidoEn');
  final solicitudId = _textoOpcional(json, 'solicitudId');

  final itemsRaw = json['items'];
  if (itemsRaw is! List || itemsRaw.isEmpty) {
    throw const FormatException(
      'items debe ser una lista con al menos un elemento.',
    );
  }

  final items = <RecepcionItem>[];
  for (var i = 0; i < itemsRaw.length; i++) {
    final crudo = itemsRaw[i];
    if (crudo is! Map) {
      throw FormatException('items[$i] debe ser un objeto JSON.');
    }
    final mapa = <String, Object?>{
      for (final entrada in crudo.entries)
        entrada.key.toString(): entrada.value,
    };
    _rechazarClaves(mapa, _clavesItem, 'items[$i]');

    final sku = _textoObligatorio(mapa, 'sku', 'items[$i].sku');
    final cantidad = _cantidad(
      mapa,
      'cantidadMilli',
      'items[$i].cantidadMilli',
    );
    final recibido = _cantidad(
      mapa,
      'recibidoMilli',
      'items[$i].recibidoMilli',
    );
    if (recibido > cantidad) {
      throw FormatException(
        'items[$i].recibidoMilli no puede exceder cantidadMilli.',
      );
    }
    items.add(
      RecepcionItem(
        sku: sku,
        nombre: _textoOpcional(mapa, 'nombre') ?? '',
        unidad: _textoOpcional(mapa, 'unidad') ?? '',
        cantidadMilli: cantidad,
        recibidoMilli: recibido,
        notas: _textoOpcional(mapa, 'notas') ?? '',
      ),
    );
  }

  return Recepcion(
    id: '',
    ordenId: ordenId,
    solicitudId: solicitudId,
    brigadaId: brigadaId,
    recibidoPor: recibidoPor,
    recibidoEn: recibidoEn,
    items: items,
    hash: hash,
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
  final texto = valor.trim();
  return texto.isEmpty ? null : texto;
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

int _cantidad(Map<String, Object?> json, String clave, String campo) {
  final valor = json[clave];
  if (valor is! int || valor < 0) {
    throw FormatException(
      '$campo debe ser un entero en milésimas mayor o igual a 0.',
    );
  }
  return valor;
}
