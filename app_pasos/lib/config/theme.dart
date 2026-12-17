import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

/// Sistema de diseño de HybridPace: **duro y minimalista**.
///
/// - Fondo casi negro neutro, superficies planas y bordes de 1 px (sin
///   sombras ni degradados).
/// - Un solo acento (naranja señal) para lo interactivo y lo importante;
///   verde/ámbar/rojo solo con significado (bien / aviso / error).
/// - Esquinas rectas (radio 4; 2 en chips) y tipografía empaquetada:
///   Inter Tight para texto y JetBrains Mono para cifras y etiquetas.
///
/// Usa los tokens de aquí (`AppTheme.surface`, `AppTheme.radius`,
/// `AppTheme.panel()`…) en vez de colores o radios sueltos.
class AppTheme {
  // ── Color ──
  static const Color background = Color(0xFF0B0B0C);
  static const Color surface = Color(0xFF141415);
  static const Color surfaceAlt = Color(0xFF1C1C1E);
  static const Color border = Color(0xFF2A2A2D);
  static const Color borderStrong = Color(0xFF3A3A3E);

  /// Acento único (interactivo, selección, dato clave).
  static const Color primary = Color(0xFFFF5A1F);
  static const Color primaryDark = Color(0xFFD9480F);

  /// Variante clara del acento (marcas del corredor, segundo dato).
  static const Color secondary = Color(0xFFFF8A4C);

  /// Semánticos: solo con significado.
  static const Color tertiary = Color(0xFF2FBF71); // bien / hecho
  static const Color gold = Color(0xFFE8B021); // aviso / logro
  static const Color error = Color(0xFFE5484D);

  static const Color white = Color(0xFFF2F2F2);
  static const Color grey = Color(0xFFA1A1A6);
  static const Color darkGrey = Color(0xFF6B6B70);

  // ── Forma ──
  static const double radius = 4;
  static const double radiusSmall = 2;
  static const BorderRadius corners = BorderRadius.all(Radius.circular(radius));

  // ── Tipografía ──
  static const String fontFamily = 'InterTight';
  static const String monoFamily = 'JetBrainsMono';
  static const List<FontFeature> _tabular = [FontFeature.tabularFigures()];

  static TextStyle get displayLarge => const TextStyle(
        fontFamily: fontFamily,
        fontSize: 40,
        fontWeight: FontWeight.w800,
        height: 1.05,
        letterSpacing: -1.2,
        color: white,
      );

  static TextStyle get displayMedium => const TextStyle(
        fontFamily: fontFamily,
        fontSize: 30,
        fontWeight: FontWeight.w800,
        height: 1.1,
        letterSpacing: -0.8,
        color: white,
      );

  static TextStyle get headlineLarge => const TextStyle(
        fontFamily: fontFamily,
        fontSize: 24,
        fontWeight: FontWeight.w700,
        height: 1.15,
        letterSpacing: -0.5,
        color: white,
      );

  static TextStyle get headlineMedium => const TextStyle(
        fontFamily: fontFamily,
        fontSize: 20,
        fontWeight: FontWeight.w700,
        height: 1.2,
        letterSpacing: -0.3,
        color: white,
      );

  static TextStyle get titleLarge => const TextStyle(
        fontFamily: fontFamily,
        fontSize: 17,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
        color: white,
      );

  static TextStyle get titleMedium => const TextStyle(
        fontFamily: fontFamily,
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: white,
      );

  static TextStyle get bodyLarge => const TextStyle(
        fontFamily: fontFamily,
        fontSize: 15,
        fontWeight: FontWeight.w400,
        height: 1.4,
        color: grey,
      );

  static TextStyle get bodyMedium => const TextStyle(
        fontFamily: fontFamily,
        fontSize: 14,
        fontWeight: FontWeight.w400,
        height: 1.4,
        color: grey,
      );

  static TextStyle get bodySmall => const TextStyle(
        fontFamily: fontFamily,
        fontSize: 12,
        fontWeight: FontWeight.w400,
        height: 1.35,
        color: darkGrey,
      );

  /// Cifras grandes (km, pasos, tiempo): ancho fijo por dígito, no "bailan".
  static TextStyle get counterLarge => const TextStyle(
        fontFamily: fontFamily,
        fontSize: 40,
        fontWeight: FontWeight.w800,
        height: 1.0,
        letterSpacing: -1.5,
        fontFeatures: _tabular,
        color: white,
      );

  static TextStyle get counterMedium => const TextStyle(
        fontFamily: fontFamily,
        fontSize: 26,
        fontWeight: FontWeight.w800,
        height: 1.05,
        letterSpacing: -0.8,
        fontFeatures: _tabular,
        color: white,
      );

  /// Etiqueta técnica (encabezados de sección, unidades): mono, pequeña.
  static TextStyle get labelLarge => const TextStyle(
        fontFamily: monoFamily,
        fontSize: 11,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.6,
        color: grey,
      );

  /// Cifra en mono (tablas, ritmos, splits).
  static TextStyle mono({double size = 13, FontWeight weight = FontWeight.w500, Color color = white}) => TextStyle(
        fontFamily: monoFamily,
        fontSize: size,
        fontWeight: weight,
        fontFeatures: _tabular,
        color: color,
      );

  // ── Superficies ──
  /// Panel plano con borde de 1 px (reemplaza tarjetas con sombra/degradado).
  static BoxDecoration panel({Color? color, Color? borderColor, double r = radius}) => BoxDecoration(
        color: color ?? surface,
        borderRadius: BorderRadius.circular(r),
        border: Border.all(color: borderColor ?? border),
      );

  /// Panel destacado: borde izquierdo de acento (sin radio: Flutter no
  /// combina bordes de distinto color con esquinas redondeadas).
  static BoxDecoration accentPanel({Color accent = primary}) => BoxDecoration(
        color: surface,
        border: Border(
          left: BorderSide(color: accent, width: 3),
          top: const BorderSide(color: border),
          right: const BorderSide(color: border),
          bottom: const BorderSide(color: border),
        ),
      );

  static const RoundedRectangleBorder _shape = RoundedRectangleBorder(borderRadius: corners);

  static ThemeData get darkTheme {
    final scheme = const ColorScheme.dark(
      primary: primary,
      onPrimary: Colors.white,
      secondary: secondary,
      onSecondary: Colors.black,
      tertiary: tertiary,
      error: error,
      surface: surface,
      onSurface: white,
      surfaceContainerLowest: background,
      surfaceContainerLow: surface,
      surfaceContainer: surface,
      surfaceContainerHigh: surfaceAlt,
      surfaceContainerHighest: surfaceAlt,
      outline: border,
      outlineVariant: border,
    );

    const buttonText = TextStyle(fontFamily: fontFamily, fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: 0.1);
    const minButton = Size(64, 46);

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: background,
      canvasColor: background,
      colorScheme: scheme,
      fontFamily: fontFamily,
      splashFactory: InkSparkle.constantTurbulenceSeedSplashFactory,
      visualDensity: VisualDensity.standard,
      textTheme: TextTheme(
        displayLarge: displayLarge,
        displayMedium: displayMedium,
        headlineLarge: headlineLarge,
        headlineMedium: headlineMedium,
        titleLarge: titleLarge,
        titleMedium: titleMedium,
        titleSmall: titleMedium.copyWith(fontSize: 13),
        bodyLarge: bodyLarge,
        bodyMedium: bodyMedium,
        bodySmall: bodySmall,
        labelLarge: buttonText,
        labelMedium: labelLarge,
        labelSmall: labelLarge.copyWith(fontSize: 10),
      ),
      iconTheme: const IconThemeData(color: white, size: 22),
      appBarTheme: const AppBarTheme(
        backgroundColor: background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: 16,
        titleTextStyle: TextStyle(fontFamily: fontFamily, fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: -0.3, color: white),
        iconTheme: IconThemeData(color: white),
        shape: Border(bottom: BorderSide(color: border)),
      ),
      cardTheme: const CardThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: corners, side: BorderSide(color: border)),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: Colors.white,
          disabledBackgroundColor: surfaceAlt,
          disabledForegroundColor: darkGrey,
          minimumSize: minButton,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: _shape,
          textStyle: buttonText,
          elevation: 0,
          shadowColor: Colors.transparent,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: Colors.white,
          disabledBackgroundColor: surfaceAlt,
          minimumSize: minButton,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: _shape,
          textStyle: buttonText,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: white,
          minimumSize: minButton,
          side: const BorderSide(color: borderStrong),
          shape: _shape,
          textStyle: buttonText,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primary,
          shape: _shape,
          textStyle: buttonText,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(shape: _shape, foregroundColor: white),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          shape: const WidgetStatePropertyAll(_shape),
          side: const WidgetStatePropertyAll(BorderSide(color: border)),
          textStyle: const WidgetStatePropertyAll(TextStyle(fontFamily: fontFamily, fontSize: 13, fontWeight: FontWeight.w600)),
          backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? white : surface),
          foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? background : grey),
        ),
      ),
      chipTheme: const ChipThemeData(
        backgroundColor: surface,
        selectedColor: white,
        disabledColor: surface,
        side: BorderSide(color: border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(radiusSmall))),
        labelStyle: TextStyle(fontFamily: fontFamily, fontSize: 13, fontWeight: FontWeight.w600, color: white),
        secondaryLabelStyle: TextStyle(fontFamily: fontFamily, fontSize: 13, fontWeight: FontWeight.w600, color: background),
        checkmarkColor: background,
        padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        showCheckmark: false,
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: surface,
        border: OutlineInputBorder(borderRadius: corners, borderSide: BorderSide(color: border)),
        enabledBorder: OutlineInputBorder(borderRadius: corners, borderSide: BorderSide(color: border)),
        focusedBorder: OutlineInputBorder(borderRadius: corners, borderSide: BorderSide(color: white, width: 1.2)),
        errorBorder: OutlineInputBorder(borderRadius: corners, borderSide: BorderSide(color: error)),
        focusedErrorBorder: OutlineInputBorder(borderRadius: corners, borderSide: BorderSide(color: error, width: 1.2)),
        labelStyle: TextStyle(fontFamily: fontFamily, fontSize: 14, color: grey),
        floatingLabelStyle: TextStyle(fontFamily: fontFamily, fontSize: 14, color: white),
        hintStyle: TextStyle(fontFamily: fontFamily, fontSize: 14, color: darkGrey),
        prefixIconColor: grey,
        suffixIconColor: grey,
        contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: primary,
        foregroundColor: Colors.white,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        shape: _shape,
        extendedTextStyle: buttonText,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: background,
        surfaceTintColor: Colors.transparent,
        indicatorColor: Colors.transparent,
        height: 62,
        elevation: 0,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => TextStyle(
            fontFamily: fontFamily,
            fontSize: 11,
            fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
            color: s.contains(WidgetState.selected) ? white : darkGrey,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(size: 22, color: s.contains(WidgetState.selected) ? primary : darkGrey),
        ),
      ),
      tabBarTheme: const TabBarThemeData(
        labelColor: white,
        unselectedLabelColor: darkGrey,
        indicatorColor: primary,
        indicatorSize: TabBarIndicatorSize.label,
        dividerColor: border,
        labelStyle: TextStyle(fontFamily: fontFamily, fontSize: 14, fontWeight: FontWeight.w700),
        unselectedLabelStyle: TextStyle(fontFamily: fontFamily, fontSize: 14, fontWeight: FontWeight.w500),
      ),
      listTileTheme: const ListTileThemeData(
        iconColor: grey,
        textColor: white,
        shape: _shape,
        contentPadding: EdgeInsets.symmetric(horizontal: 16),
        titleTextStyle: TextStyle(fontFamily: fontFamily, fontSize: 15, fontWeight: FontWeight.w600, color: white),
        subtitleTextStyle: TextStyle(fontFamily: fontFamily, fontSize: 13, color: grey),
      ),
      dividerTheme: const DividerThemeData(color: border, thickness: 1, space: 1),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: white,
        contentTextStyle: TextStyle(fontFamily: fontFamily, fontSize: 14, fontWeight: FontWeight.w500, color: background),
        actionTextColor: primaryDark,
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        shape: _shape,
      ),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: background,
        selectedItemColor: white,
        unselectedItemColor: darkGrey,
        type: BottomNavigationBarType.fixed,
        elevation: 0,
        selectedLabelStyle: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
        unselectedLabelStyle: TextStyle(fontSize: 11, fontWeight: FontWeight.w500),
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: corners, side: BorderSide(color: border)),
        titleTextStyle: TextStyle(fontFamily: fontFamily, fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: -0.3, color: white),
        contentTextStyle: TextStyle(fontFamily: fontFamily, fontSize: 14, height: 1.4, color: grey),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: surface,
        elevation: 0,
        modalElevation: 0,
        showDragHandle: true,
        dragHandleColor: borderStrong,
        dragHandleSize: Size(36, 3),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(radius))),
      ),
      popupMenuTheme: const PopupMenuThemeData(
        color: surfaceAlt,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: corners, side: BorderSide(color: border)),
        textStyle: TextStyle(fontFamily: fontFamily, fontSize: 14, color: white),
      ),
      menuTheme: const MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(surfaceAlt),
          surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
          elevation: WidgetStatePropertyAll(0),
          shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: corners, side: BorderSide(color: border))),
        ),
      ),
      tooltipTheme: const TooltipThemeData(
        decoration: BoxDecoration(color: white, borderRadius: BorderRadius.all(Radius.circular(radiusSmall))),
        textStyle: TextStyle(fontFamily: fontFamily, fontSize: 12, fontWeight: FontWeight.w600, color: background),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : grey),
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? primary : surfaceAlt),
        trackOutlineColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? primary : borderStrong),
      ),
      checkboxTheme: CheckboxThemeData(
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(radiusSmall))),
        fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? primary : Colors.transparent),
        side: const BorderSide(color: borderStrong, width: 1.5),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? primary : borderStrong),
      ),
      sliderTheme: const SliderThemeData(
        activeTrackColor: white,
        inactiveTrackColor: border,
        thumbColor: white,
        overlayColor: Color(0x22FFFFFF),
        trackHeight: 2,
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: primary,
        linearTrackColor: border,
        circularTrackColor: Colors.transparent,
        linearMinHeight: 3,
      ),
      dropdownMenuTheme: const DropdownMenuThemeData(
        menuStyle: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(surfaceAlt),
          shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: corners, side: BorderSide(color: border))),
        ),
      ),
      expansionTileTheme: const ExpansionTileThemeData(
        shape: Border(),
        collapsedShape: Border(),
        iconColor: grey,
        collapsedIconColor: darkGrey,
      ),
      badgeTheme: const BadgeThemeData(backgroundColor: primary, textColor: Colors.white),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        },
      ),
    );
  }
}
