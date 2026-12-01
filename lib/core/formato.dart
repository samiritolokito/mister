/// Formato de cantidades enteras en **milésimas** para la UI.
///
/// Regla de oro: cantidades `int` milésimas, **nunca `double`**. Por eso el
/// formateo se hace con aritmética entera (no `toStringAsFixed`).
library;

/// Formatea [milli] milésimas como decimal de 3 cifras (p. ej. `1500` → `1.500`).
///
/// Acepta negativos (`-1500` → `-1.500`). No usa `double`.
String formatearMilesimas(int milli) {
  final negativo = milli < 0;
  final absoluto = negativo ? -milli : milli;
  final entero = absoluto ~/ 1000;
  final resto = (absoluto % 1000).toString().padLeft(3, '0');
  return '${negativo ? '-' : ''}$entero.$resto';
}
