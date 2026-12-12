import 'package:flutter/material.dart';

import 'package:app_pasos/config/theme.dart';
import 'package:app_pasos/models/tracking_view_mode.dart';

/// Selector compacto Mapa · Satélite · 3D · Seguir. Con menos de 330 px de
/// ancho muestra solo íconos (con tooltip).
class TrackingViewSwitcher extends StatelessWidget {
  final TrackingViewMode mode;
  final ValueChanged<TrackingViewMode> onChanged;

  const TrackingViewSwitcher({super.key, required this.mode, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final iconsOnly = c.maxWidth < 330;
      return DecoratedBox(
        decoration: BoxDecoration(
          color: AppTheme.surface.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(20),
        ),
        child: SegmentedButton<TrackingViewMode>(
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(
            visualDensity: VisualDensity.compact,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: EdgeInsets.symmetric(horizontal: iconsOnly ? 6 : 10),
            foregroundColor: Colors.white70,
            selectedForegroundColor: Colors.white,
            selectedBackgroundColor: AppTheme.secondary,
            textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
          segments: [
            for (final m in TrackingViewMode.values)
              ButtonSegment(
                value: m,
                icon: Icon(m.icon, size: 16),
                label: iconsOnly ? null : Text(m.label),
                tooltip: iconsOnly ? m.label : null,
              ),
          ],
          selected: {mode},
          onSelectionChanged: (s) => onChanged(s.first),
        ),
      );
    });
  }
}
