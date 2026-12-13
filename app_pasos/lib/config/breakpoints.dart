import 'package:flutter/widgets.dart';

/// Puntos de corte del layout (ver docs/PANEL.md).
///
/// - Móvil (< [wide]): barra inferior de 5 pestañas, como siempre.
/// - Escritorio / Panel (≥ [wide]): menú lateral, contenido centrado y
///   pantallas de gestión (clubes, eventos) a dos columnas.
class Breakpoints {
  Breakpoints._();

  /// Desde aquí se usa el layout de escritorio (web en PC, Windows, macOS).
  static const double wide = 900;

  /// Ancho máximo del contenido pensado para móvil dentro del Panel, para
  /// que las pantallas no se estiren de lado a lado en un monitor.
  static const double content = 760;

  /// Ancho del menú lateral.
  static const double sideNav = 232;

  static bool isWide(BuildContext context) => MediaQuery.sizeOf(context).width >= wide;
}
