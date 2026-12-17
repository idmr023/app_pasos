import 'package:flutter/material.dart';
import '../config/theme.dart';

/// Cabecera de pantalla: título grande alineado a la izquierda y una línea
/// fina debajo.
class ScreenTopBar extends StatelessWidget {
  final String title;
  final List<Widget>? actions;
  final VoidCallback? onBack;
  final bool showBack;

  const ScreenTopBar({
    super.key,
    required this.title,
    this.actions,
    this.onBack,
    this.showBack = true,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(showBack ? 4 : 16, 10, 8, 10),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppTheme.border))),
      child: Row(
        children: [
          if (showBack)
            IconButton(tooltip: 'Volver',
              icon: const Icon(Icons.arrow_back),
              onPressed: onBack ?? () => Navigator.pop(context),
            ),
          Expanded(
            child: Text(title, style: AppTheme.headlineMedium, overflow: TextOverflow.ellipsis),
          ),
          if (actions != null) ...actions!,
        ],
      ),
    );
  }
}
