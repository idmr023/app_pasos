import 'package:flutter/material.dart';

import '../config/theme.dart';

/// Piezas comunes del sistema de diseño (ver `lib/config/theme.dart`):
/// cabecera de pestaña, etiqueta de sección, filas de navegación agrupadas,
/// cifras y botones de mapa. Úsalas en vez de componer cada pantalla a mano.

/// Abre una pantalla con la transición del tema.
Future<T?> pushScreen<T>(BuildContext context, Widget screen) =>
    Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => screen));

/// Cabecera de una pestaña: título grande, bajada opcional y acciones.
class PageHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final EdgeInsetsGeometry padding;

  const PageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
    this.padding = const EdgeInsets.fromLTRB(20, 20, 12, 12),
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppTheme.displayMedium),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(subtitle!, style: AppTheme.bodyMedium),
                ],
              ],
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}

/// Etiqueta de sección en mono y mayúsculas, con acción opcional a la derecha.
class SectionLabel extends StatelessWidget {
  final String text;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  const SectionLabel(
    this.text, {
    super.key,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(20, 24, 12, 8),
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(child: Text(text.toUpperCase(), style: AppTheme.labelLarge)),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Fila de navegación: ícono, título, bajada y flecha. Va dentro de [RowGroup].
class NavRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final Widget? trailing;
  final Color? iconColor;

  const NavRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    required this.onTap,
    this.trailing,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(icon, size: 20, color: iconColor ?? AppTheme.white),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppTheme.titleMedium),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(subtitle!, style: AppTheme.bodySmall.copyWith(color: AppTheme.grey), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ],
                ],
              ),
            ),
            trailing ?? const Icon(Icons.chevron_right, size: 20, color: AppTheme.darkGrey),
          ],
        ),
      ),
    );
  }
}

/// Grupo de filas en un panel con separadores de 1 px.
class RowGroup extends StatelessWidget {
  final List<Widget> children;
  final EdgeInsetsGeometry margin;

  const RowGroup({super.key, required this.children, this.margin = const EdgeInsets.symmetric(horizontal: 16)});

  @override
  Widget build(BuildContext context) {
    final items = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) items.add(const Divider(height: 1, indent: 50));
      items.add(children[i]);
    }
    return Container(
      margin: margin,
      decoration: AppTheme.panel(),
      clipBehavior: Clip.antiAlias,
      child: Material(color: Colors.transparent, child: Column(children: items)),
    );
  }
}

/// Cifra con unidad y etiqueta (km, ritmo, pasos…).
class StatBlock extends StatelessWidget {
  final String value;
  final String? unit;
  final String label;
  final Color color;
  final bool large;

  const StatBlock({
    super.key,
    required this.value,
    this.unit,
    required this.label,
    this.color = AppTheme.white,
    this.large = false,
  });

  @override
  Widget build(BuildContext context) {
    final base = large ? AppTheme.counterLarge : AppTheme.counterMedium;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label.toUpperCase(), style: AppTheme.labelLarge.copyWith(fontSize: 10)),
        const SizedBox(height: 4),
        Text.rich(
          TextSpan(children: [
            TextSpan(text: value, style: base.copyWith(color: color)),
            if (unit != null) TextSpan(text: ' $unit', style: AppTheme.mono(size: 12, color: AppTheme.grey)),
          ]),
          maxLines: 1,
        ),
      ],
    );
  }
}

/// Botón compacto sobre mapas y vistas 3D: fondo oscuro sólido, borde fino,
/// texto sin espaciado extra y tamaño de letra fijo (no se deforma con el
/// escalado de texto del sistema).
class MapPillButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool accent;

  const MapPillButton({super.key, required this.label, required this.icon, required this.onTap, this.accent = false});

  @override
  Widget build(BuildContext context) {
    final fg = accent ? Colors.white : AppTheme.white;
    return MediaQuery.withNoTextScaling(
      child: Material(
        color: accent ? AppTheme.primary : AppTheme.background.withValues(alpha: 0.9),
        shape: RoundedRectangleBorder(
          borderRadius: AppTheme.corners,
          side: BorderSide(color: accent ? AppTheme.primary : AppTheme.borderStrong),
        ),
        child: InkWell(
          borderRadius: AppTheme.corners,
          onTap: onTap,
          child: SizedBox(
            height: 34,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 16, color: fg),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      fontFamily: AppTheme.fontFamily,
                      fontSize: 13,
                      height: 1.0,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0,
                      color: fg,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
