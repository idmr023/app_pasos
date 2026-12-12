import 'package:flutter/material.dart';

import 'package:app_pasos/config/theme.dart';
import 'package:app_pasos/utils/run_analysis.dart';
import 'package:app_pasos/widgets/route_3d_painter.dart';

/// Botón chico "Color: Uniforme / Ritmo / Pendiente": cada toque pasa al
/// siguiente (sin tiempos se salta Ritmo).
class RouteColorChip extends StatelessWidget {
  final RouteColorMode mode;
  final bool hasPace;
  final ValueChanged<RouteColorMode> onChanged;

  const RouteColorChip({super.key, required this.mode, required this.hasPace, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Color de la ruta',
      child: Material(
        color: AppTheme.surface.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          key: const ValueKey('route-color-chip'),
          borderRadius: BorderRadius.circular(16),
          onTap: () => onChanged(mode.next(hasPace: hasPace)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.palette_outlined, size: 15, color: Colors.white),
                const SizedBox(width: 4),
                Text('Color: ${mode.label}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Leyenda del color elegido (nada en modo uniforme).
class RouteColorLegend extends StatelessWidget {
  final Scene3D scene;
  final RouteColorMode mode;

  const RouteColorLegend({super.key, required this.scene, required this.mode});

  @override
  Widget build(BuildContext context) {
    final items = switch (mode) {
      RouteColorMode.uniform => const <(Color, String)>[],
      RouteColorMode.grade => GradeColors.legend,
      RouteColorMode.pace => _paceLegend(),
    };
    if (items.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.45), borderRadius: BorderRadius.circular(10)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (color, label) in items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 1.5),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(width: 14, height: 4, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
                  const SizedBox(width: 6),
                  Text(label, style: const TextStyle(color: Colors.white70, fontSize: 10)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  List<(Color, String)> _paceLegend() {
    final r = scene.paceRange;
    if (r == null) return GradeColors.legend;
    final (fast, slow) = r;
    final mid = (fast + slow) / 2;
    return [
      (PaceColors.of(0), 'Rápido ${formatPace(fast)}'),
      (PaceColors.of(0.5), 'Medio ${formatPace(mid)}'),
      (PaceColors.of(1), 'Lento ${formatPace(slow)}'),
    ];
  }
}
