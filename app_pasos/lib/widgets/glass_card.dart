import 'package:flutter/material.dart';
import '../config/theme.dart';

/// Panel plano del sistema de diseño: superficie sólida, borde de 1 px y
/// esquinas rectas (el nombre se conserva por compatibilidad; ya no hay
/// desenfoque ni transparencias).
class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? margin;
  final EdgeInsetsGeometry? padding;
  final double borderRadius;
  final double? width;
  final double? height;
  final VoidCallback? onTap;
  final Color? borderColor;

  const GlassCard({
    super.key,
    required this.child,
    this.margin,
    this.padding,
    this.borderRadius = AppTheme.radius,
    this.width,
    this.height,
    this.onTap,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(borderRadius > AppTheme.radius ? AppTheme.radius : borderRadius);
    // Un color de borde "de marca" se muestra como filo izquierdo de acento.
    final accent = borderColor;
    final decoration = BoxDecoration(
      color: AppTheme.surface,
      borderRadius: r,
      border: Border.all(color: AppTheme.border),
    );
    Widget card = Container(
      width: width,
      height: height,
      padding: padding ?? const EdgeInsets.all(16),
      decoration: decoration,
      child: child,
    );
    if (accent != null) {
      card = Container(
        decoration: BoxDecoration(borderRadius: r),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            card,
            Positioned(left: 0, top: 0, bottom: 0, child: Container(width: 2, color: accent)),
          ],
        ),
      );
    }
    if (onTap != null) {
      card = Material(
        color: Colors.transparent,
        child: InkWell(onTap: onTap, borderRadius: r, child: card),
      );
    }
    return Padding(padding: margin ?? EdgeInsets.zero, child: card);
  }
}
