import 'model_json.dart';

/// Origen de un registro de Mister: creado aquí o sincronizado desde Almacén.
///
/// Valores de cable (`mister`/`almacen`) alineados con el `CHECK` del esquema
/// SQLite (BE.2) y con `Brigada.origen`.
enum OrigenRegistro {
  /// Registro creado localmente en Mister.
  mister,

  /// Registro sincronizado/ingerido desde Almacén.
  almacen;

  /// Valor persistido/transportado (`mister`, `almacen`).
  String get wire => name;

  /// `true` si el registro se creó en Mister.
  bool get esMister => this == OrigenRegistro.mister;

  /// `true` si el registro proviene de Almacén.
  bool get esAlmacen => this == OrigenRegistro.almacen;

  /// Parsea un origen tolerante a mayúsculas/acentos/separadores.
  ///
  /// Desconocido/ausente → [OrigenRegistro.mister] (o [porDefecto]).
  static OrigenRegistro desde(
    Object? valor, {
    OrigenRegistro porDefecto = OrigenRegistro.mister,
  }) {
    switch (normalizar(valor)) {
      case 'mister':
        return OrigenRegistro.mister;
      case 'almacen':
        return OrigenRegistro.almacen;
      default:
        return porDefecto;
    }
  }
}
