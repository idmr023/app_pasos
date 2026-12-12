import 'package:flutter/material.dart';

import 'package:app_pasos/config/theme.dart';
import 'package:app_pasos/models/tracking_view_mode.dart';

/// Selector compacto Mapa · Satélite · 3D · Seguir: bloque oscuro con borde
/// fino; la vista activa va en blanco. Con menos de 330 px de ancho muestra
/// solo íconos (con tooltip). El texto no se escala con el sistema para que
/// nunca se deforme ni se salga del control.
class TrackingViewSwitcher extends StatelessWidget {
  final TrackingViewMode mode;
  final ValueChanged<TrackingViewMode> onChanged;

  const TrackingViewSwitcher({super.key, required this.mode, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final iconsOnly = c.maxWidth < 330;
      return MediaQuery.withNoTextScaling(
        child: Container(
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: AppTheme.background.withValues(alpha: 0.92),
            borderRadius: AppTheme.corners,
            border: Border.all(color: AppTheme.borderStrong),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final m in TrackingViewMode.values) _segment(m, iconsOnly),
            ],
          ),
        ),
      );
    });
  }

  Widget _segment(TrackingViewMode m, bool iconsOnly) {
    final on = m == mode;
    final fg = on ? AppTheme.background : AppTheme.grey;
    final child = Material(
      color: on ? AppTheme.white : Colors.transparent,
      borderRadius: const BorderRadius.all(Radius.circular(AppTheme.radiusSmall)),
      child: InkWell(
        borderRadius: const BorderRadius.all(Radius.circular(AppTheme.radiusSmall)),
        onTap: on ? null : () => onChanged(m),
        child: SizedBox(
          height: 32,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: iconsOnly ? 9 : 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(m.icon, size: 16, color: fg),
                if (!iconsOnly) ...[
                  const SizedBox(width: 5),
                  Text(
                    m.label,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      fontFamily: AppTheme.fontFamily,
                      fontSize: 12.5,
                      height: 1.0,
                      letterSpacing: 0,
                      fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                      color: fg,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    return Semantics(
      button: true,
      selected: on,
      label: m.label,
      child: iconsOnly ? Tooltip(message: m.label, child: child) : child,
    );
  }
}
