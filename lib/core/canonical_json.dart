import 'dart:convert';

/// Convierte un valor a una estructura JSON determinista:
/// mapas con claves ordenadas y listas en su orden original.
///
/// `DateTime` se normaliza a ISO-8601 UTC. El resultado es la base de todos
/// los hashes de auditoría de Mister.
Object? canonicalize(Object? value) {
  if (value == null) return null;
  if (value is Map) {
    final entries =
        value.entries
            .map((entrada) => MapEntry(entrada.key.toString(), entrada.value))
            .toList(growable: false)
          ..sort((a, b) => a.key.compareTo(b.key));
    final result = <String, Object?>{};
    for (final entrada in entries) {
      result[entrada.key] = canonicalize(entrada.value);
    }
    return result;
  }
  if (value is Iterable) {
    return value.map(canonicalize).toList(growable: false);
  }
  if (value is DateTime) {
    return value.toUtc().toIso8601String();
  }
  return value;
}

/// JSON sin espacios y con claves ordenadas. Base de todos los hashes.
String canonicalJson(Object? value) => jsonEncode(canonicalize(value));

/// Convierte un valor JSON en `Map<String, Object?>`.
///
/// Lanza [FormatException] (mensaje en español) si no es un objeto.
Map<String, Object?> asJsonMap(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) {
    return value.map((key, item) => MapEntry(key.toString(), item));
  }
  throw const FormatException('Se esperaba un objeto JSON');
}
