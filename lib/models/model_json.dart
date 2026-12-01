/// Utilidades de serialización para los modelos de dominio de Mister.
///
/// Se mantienen deliberadamente tolerantes: aceptan `null`, claves ausentes,
/// números como texto y variantes camelCase/snake_case. Las cantidades se
/// normalizan a `int` (milésimas) y las fechas a [DateTime] **UTC**.
///
/// No dependen de Flutter y no usan `double` para cantidades: un valor
/// fraccionario se rechaza (se usa el valor por defecto) en lugar de truncarse.
library;

/// Primer valor no-`null` entre [claves] presentes en [json], o `null`.
Object? primerValor(Map<String, Object?> json, List<String> claves) {
  for (final clave in claves) {
    if (json.containsKey(clave) && json[clave] != null) {
      return json[clave];
    }
  }
  return null;
}

/// `null` → `''`; cualquier otro valor → `toString()`.
String texto(Object? valor) {
  if (valor == null) return '';
  if (valor is String) return valor;
  return valor.toString();
}

/// `null`/vacío → `null`; cualquier otro valor → `toString()` sin espacios.
String? textoOpcional(Object? valor) {
  if (valor == null) return null;
  final cadena = valor is String ? valor : valor.toString();
  final limpio = cadena.trim();
  return limpio.isEmpty ? null : limpio;
}

/// Entero estricto: acepta `int`, `num` con valor entero y `String` numérica
/// entera. Fracciones, `NaN`/infinito o valores inválidos → [porDefecto].
///
/// Nunca devuelve `double`; las cantidades del dominio son `int` milésimas.
int entero(Object? valor, {int porDefecto = 0}) {
  if (valor == null) return porDefecto;
  if (valor is int) return valor;
  if (valor is num) {
    if (!valor.isFinite) return porDefecto;
    if (valor != valor.truncateToDouble()) return porDefecto;
    return valor.toInt();
  }
  if (valor is String) {
    final cadena = valor.trim();
    if (cadena.isEmpty) return porDefecto;
    final directo = int.tryParse(cadena);
    if (directo != null) return directo;
    final decimal = double.tryParse(cadena);
    if (decimal != null &&
        decimal.isFinite &&
        decimal == decimal.truncateToDouble()) {
      return decimal.toInt();
    }
    return porDefecto;
  }
  return porDefecto;
}

/// Cantidad en milésimas no negativa. Igual que [entero] pero un valor
/// negativo se normaliza a `0` (el esquema BE.2 exige `>= 0`).
int cantidadNoNegativa(Object? valor) {
  final cantidad = entero(valor);
  return cantidad < 0 ? 0 : cantidad;
}

/// Booleano robusto: `bool`, `num` y textos (`true/false`, `1/0`, `si/no`,
/// `activa/inactiva`…). Desconocido → [porDefecto].
bool booleano(Object? valor, {bool porDefecto = false}) {
  if (valor == null) return porDefecto;
  if (valor is bool) return valor;
  if (valor is num) {
    if (valor is double && !valor.isFinite) return porDefecto;
    return valor != 0;
  }
  final cadena = valor.toString().trim().toLowerCase();
  if (cadena.isEmpty) return porDefecto;
  final numero = num.tryParse(cadena);
  if (numero != null) return numero != 0;
  switch (cadena) {
    case 'true':
    case 'si':
    case 'sí':
    case 'yes':
    case 'y':
    case 'on':
    case 'activa':
    case 'activo':
    case 'active':
      return true;
    case 'false':
    case 'no':
    case 'n':
    case 'off':
    case 'inactiva':
    case 'inactivo':
    case 'inactive':
      return false;
    default:
      return porDefecto;
  }
}

/// Fecha robusta → UTC. Acepta [DateTime], ISO-8601 (`Z` u offset) o epoch ms.
/// `null`/vacío/inválido → `null`.
DateTime? fecha(Object? valor) {
  if (valor == null) return null;
  if (valor is DateTime) return valor.toUtc();
  if (valor is num) {
    if (valor is double && !valor.isFinite) return null;
    return DateTime.fromMillisecondsSinceEpoch(valor.toInt(), isUtc: true);
  }
  final cadena = valor.toString().trim();
  if (cadena.isEmpty) return null;
  return DateTime.tryParse(cadena)?.toUtc();
}

/// Epoch UTC `1970-01-01T00:00:00Z`, usado como fallback de fechas requeridas.
final DateTime epochUtc = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

/// Convierte un valor JSON a `Map<String, Object?>` (o `{}` si no es mapa).
Map<String, Object?> mapa(Object? valor) {
  if (valor is Map<String, Object?>) return valor;
  if (valor is Map) {
    return <String, Object?>{
      for (final entrada in valor.entries)
        entrada.key.toString(): entrada.value,
    };
  }
  return const <String, Object?>{};
}

/// Convierte una lista JSON de mapas, descartando elementos que no sean mapas.
List<Map<String, Object?>> listaDeMapas(Object? valor) {
  if (valor is! List) return const <Map<String, Object?>>[];
  return <Map<String, Object?>>[
    for (final elemento in valor)
      if (elemento is Map) mapa(elemento),
  ];
}

/// Normaliza un valor para compararlo con nombres de enum: minúsculas, sin
/// acentos y sin separadores (`_`, `-`, espacios). Así `solicitud_recibida`,
/// `solicitudRecibida` y `Solicitud Recibida` coinciden.
String normalizar(Object? valor) {
  if (valor == null) return '';
  var cadena = valor.toString().trim().toLowerCase();
  if (cadena.isEmpty) return '';
  cadena = cadena
      .replaceAll('á', 'a')
      .replaceAll('é', 'e')
      .replaceAll('í', 'i')
      .replaceAll('ó', 'o')
      .replaceAll('ú', 'u')
      .replaceAll('ü', 'u')
      .replaceAll('ñ', 'n');
  return cadena.replaceAll(RegExp(r'[\s_\-]+'), '');
}
