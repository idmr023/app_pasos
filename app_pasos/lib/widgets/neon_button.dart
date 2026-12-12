import 'package:flutter/material.dart';
import '../config/theme.dart';
import 'loading_states.dart';

/// Botón principal: bloque sólido, esquinas rectas, sin brillo.
class NeonButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final Color color;
  final bool isLoading;
  final double width;

  const NeonButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.color = AppTheme.primary,
    this.isLoading = false,
    this.width = double.infinity,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: 50,
      child: ElevatedButton(
        onPressed: isLoading ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          disabledBackgroundColor: isLoading ? color : AppTheme.surfaceAlt,
          foregroundColor: Colors.white,
          disabledForegroundColor: AppTheme.darkGrey,
        ),
        child: isLoading
            ? const InlineSpinner()
            : Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 18),
                    const SizedBox(width: 8),
                  ],
                  Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
                ],
              ),
      ),
    );
  }
}
