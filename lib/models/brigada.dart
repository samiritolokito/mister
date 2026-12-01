// ignore_for_file: prefer_initializing_formals
/// Brigada de trabajo (PLAN §4 `Brigada`, sync con Almacén).
///
/// Modelo **inmutable**.
///
/// Campos base según `Brigade` de Almacén (`/api/brigades`):
/// `id, name, supervisorName, phone, notes, isActive, createdAt`.
/// Claves JSON idénticas a `Brigade.toJson()` de Almacén; [fromJson] es
/// robusto (acepta `null`, claves ausentes, valores numéricos/string,
/// variantes camelCase/snake_case y alias español).
///
/// Alias español (getters):
/// `nombre`→[name], `responsable`→[supervisorName], `contacto`→[phone],
/// `activa`→[isActive], `notas`→[notes].
///
/// Campos extra de Mister:
/// - [almacenId]: id de la brigada correspondiente en Almacén, o `null`.
/// - [origen]: `mister` (creada localmente) o `almacen` (sync). Por defecto
///   `mister`. Ver [origenMister]/[origenAlmacen].
///
/// [createdAt] siempre es [DateTime] en UTC.
class Brigada {
  /// Origen `mister`: registro creado localmente en Mister.
  static const String origenMister = 'mister';

  /// Origen `almacen`: registro sincronizado desde Almacén.
  static const String origenAlmacen = 'almacen';

  /// Valores permitidos para [origen].
  static const Set<String> origenes = <String>{origenMister, origenAlmacen};

  /// Id interno de la brigada.
  final String id;

  /// Nombre de la brigada. Alias español: [nombre].
  final String name;

  /// Nombre del responsable/supervisor, o `null`. Alias español: [responsable].
  final String? supervisorName;

  /// Teléfono de contacto, o `null`. Alias español: [contacto].
  final String? phone;

  /// Notas. Alias español: [notas].
  final String notes;

  /// Si la brigada está activa. Alias español: [activa].
  final bool isActive;

  final DateTime _createdAt;

  /// Fecha de creación en UTC.
  DateTime get createdAt => _createdAt.toUtc();

  /// Id de la brigada correspondiente en Almacén, o `null`.
  final String? almacenId;

  final String _origen;

  /// Origen del registro: [origenMister] o [origenAlmacen].
  String get origen => _normalizarOrigen(_origen);

  /// `true` si el registro proviene de Almacén.
  bool get esDeAlmacen => origen == origenAlmacen;

  /// `true` si el registro se creó en Mister.
  bool get esDeMister => origen == origenMister;

  const Brigada({
    required this.id,
    required this.name,
    this.supervisorName,
    this.phone,
    this.notes = '',
    this.isActive = true,
    required DateTime createdAt,
    this.almacenId,
    String origen = origenMister,
  }) : _createdAt = createdAt,
       _origen = origen;

  // --- Alias español -------------------------------------------------------

  /// Alias español de [name].
  String get nombre => name;

  /// Alias español de [supervisorName].
  String? get responsable => supervisorName;

  /// Alias español de [phone].
  String? get contacto => phone;

  /// Alias español de [isActive].
  bool get activa => isActive;

  /// Alias español de [notes].
  String get notas => notes;

  // --- Serialización -------------------------------------------------------

  /// Construye una [Brigada] desde JSON.
  ///
  /// Compatible con `Brigade.fromJson` de Almacén. Parsing robusto:
  /// - campos opcionales ausentes/`null` → valores por defecto;
  /// - `supervisorName`/`phone`/`almacenId` vacíos → `null`;
  /// - `notes` ausente/`null` → `''`;
  /// - `isActive` acepta `bool`, `1`/`0`, `'1'`/`'0'`, `'true'`/`'false'`,
  ///   `'si'`/`'no'`, `'activa'`/`'inactiva'`…; por defecto `true`;
  /// - `createdAt` acepta ISO-8601 (con `Z` u offset) o epoch ms numérico;
  ///   inválido/ausente → epoch UTC (`1970-01-01T00:00:00Z`); siempre UTC;
  /// - `origen` acepta `mister`/`almacen` (sin distinguir mayúsculas/acentos);
  ///   desconocido/ausente → [origenMister];
  /// - claves en camelCase o snake_case y alias español.
  factory Brigada.fromJson(Map<String, Object?> json) {
    return Brigada(
      id: _str(_first(json, const ['id'])),
      name: _str(_first(json, const ['name', 'nombre'])),
      supervisorName: _strOrNull(
        _first(json, const [
          'supervisorName',
          'supervisor_name',
          'responsable',
          'supervisor',
        ]),
      ),
      phone: _strOrNull(
        _first(json, const [
          'phone',
          'contacto',
          'telefono',
          'teléfono',
          'tel',
        ]),
      ),
      notes: _str(_first(json, const ['notes', 'notas', 'note'])),
      isActive: _bool(
        _first(json, const ['isActive', 'is_active', 'activa', 'active']),
        fallback: true,
      ),
      createdAt:
          _parseDateTime(
            _first(json, const [
              'createdAt',
              'created_at',
              'creadaEn',
              'creada_en',
            ]),
          ) ??
          _epochUtc,
      almacenId: _strOrNull(_first(json, const ['almacenId', 'almacen_id'])),
      origen: _normalizarOrigen(_first(json, const ['origen', 'origin'])),
    );
  }

  /// Serializa a JSON (claves de `Brigade` de Almacén + extras Mister).
  ///
  /// `createdAt` se emite como ISO-8601 UTC. Compatible con [fromJson]
  /// (roundtrip): `Brigada.fromJson(toJson()) == this`.
  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'name': name,
    'supervisorName': supervisorName,
    'phone': phone,
    'notes': notes,
    'isActive': isActive,
    'createdAt': createdAt.toIso8601String(),
    'almacenId': almacenId,
    'origen': origen,
  };

  /// Copia con campos reemplazados. `supervisorName`, `phone` y `almacenId`
  /// admiten poner `null` explícitamente.
  Brigada copyWith({
    String? id,
    String? name,
    Object? supervisorName = _unset,
    Object? phone = _unset,
    String? notes,
    bool? isActive,
    DateTime? createdAt,
    Object? almacenId = _unset,
    String? origen,
  }) {
    return Brigada(
      id: id ?? this.id,
      name: name ?? this.name,
      supervisorName: supervisorName == _unset
          ? this.supervisorName
          : supervisorName as String?,
      phone: phone == _unset ? this.phone : phone as String?,
      notes: notes ?? this.notes,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
      almacenId: almacenId == _unset ? this.almacenId : almacenId as String?,
      origen: origen ?? this.origen,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Brigada &&
        other.id == id &&
        other.name == name &&
        other.supervisorName == supervisorName &&
        other.phone == phone &&
        other.notes == notes &&
        other.isActive == isActive &&
        other.createdAt.microsecondsSinceEpoch ==
            createdAt.microsecondsSinceEpoch &&
        other.almacenId == almacenId &&
        other.origen == origen;
  }

  @override
  int get hashCode => Object.hashAll(<Object?>[
    id,
    name,
    supervisorName,
    phone,
    notes,
    isActive,
    createdAt.microsecondsSinceEpoch,
    almacenId,
    origen,
  ]);

  @override
  String toString() =>
      'Brigada(id: $id, name: $name, supervisorName: $supervisorName, '
      'phone: $phone, notes: $notes, isActive: $isActive, '
      'createdAt: ${createdAt.toIso8601String()}, almacenId: $almacenId, '
      'origen: $origen)';

  static const Object _unset = Object();
}

/// Epoch UTC `1970-01-01T00:00:00Z`, fallback de [createdAt].
final DateTime _epochUtc = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

/// Normaliza `origen` a [Brigada.origenMister]/[Brigada.origenAlmacen].
String _normalizarOrigen(Object? value) {
  if (value == null) return Brigada.origenMister;
  var text = value.toString().trim().toLowerCase();
  if (text.isEmpty) return Brigada.origenMister;
  // Quitar acentos típicos ('almacén' → 'almacen').
  text = text
      .replaceAll('á', 'a')
      .replaceAll('é', 'e')
      .replaceAll('í', 'i')
      .replaceAll('ó', 'o')
      .replaceAll('ú', 'u');
  if (text == Brigada.origenAlmacen) return Brigada.origenAlmacen;
  if (text == Brigada.origenMister) return Brigada.origenMister;
  return Brigada.origenMister;
}

/// Primer valor no-`null` entre [keys] presentes en [json], o `null`.
Object? _first(Map<String, Object?> json, List<String> keys) {
  for (final key in keys) {
    if (json.containsKey(key) && json[key] != null) {
      return json[key];
    }
  }
  return null;
}

/// `null` → `''`; cualquier otro valor → `toString()`.
String _str(Object? value) {
  if (value == null) return '';
  if (value is String) return value;
  return value.toString();
}

/// `null`/vacío → `null`; cualquier otro valor → `toString()`.
String? _strOrNull(Object? value) {
  if (value == null) return null;
  final text = value is String ? value : value.toString();
  return text.isEmpty ? null : text;
}

/// Booleano robusto. `bool`, `num`, strings (`'true'/'false'`, `'1'/'0'`,
/// `'si'/'no'`, `'activa'/'inactiva'`, `'on'/'off'`, `'yes'/'no'`…);
/// `null`/vacío/desconocido → [fallback].
bool _bool(Object? value, {bool fallback = true}) {
  if (value == null) return fallback;
  if (value is bool) return value;
  if (value is num) {
    if (value is double && (value.isNaN || value.isInfinite)) return fallback;
    return value != 0;
  }
  final text = value.toString().trim().toLowerCase();
  if (text.isEmpty) return fallback;
  final numeric = num.tryParse(text);
  if (numeric != null) return numeric != 0;
  switch (text) {
    case 'true':
    case 'si':
    case 'sí':
    case 'yes':
    case 'y':
    case 'on':
    case 'activa':
    case 'activo':
    case 'active':
    case 'enabled':
      return true;
    case 'false':
    case 'no':
    case 'n':
    case 'off':
    case 'inactiva':
    case 'inactivo':
    case 'inactive':
    case 'disabled':
      return false;
    default:
      return fallback;
  }
}

/// Fecha robusta → UTC. Acepta `DateTime`, ISO-8601 string (`Z`/offset) o
/// epoch ms numérico; `null`/vacío/inválido → `null`.
DateTime? _parseDateTime(Object? value) {
  if (value == null) return null;
  if (value is DateTime) return value.toUtc();
  if (value is num) {
    if (value is double && (value.isNaN || value.isInfinite)) return null;
    return DateTime.fromMillisecondsSinceEpoch(value.toInt(), isUtc: true);
  }
  final text = value.toString().trim();
  if (text.isEmpty) return null;
  final parsed = DateTime.tryParse(text);
  if (parsed != null) return parsed.toUtc();
  return null;
}
