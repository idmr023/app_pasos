import 'package:flutter/material.dart';

import '../config/theme.dart';
import '../screens/main_shell.dart';
import '../screens/routes/routes_screen.dart';
import '../screens/run_features/social_runs_screen.dart';
import '../screens/run_features/week_calendar_screen.dart';
import 'ui_kit.dart';

/// Accesos directos de Inicio a lo que no se ve en la barra inferior.
class HomeShortcuts extends StatelessWidget {
  const HomeShortcuts({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        spacing: 8,
        children: [
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                _Shortcut(
                  icon: Icons.directions_run,
                  label: 'Salir a correr',
                  accent: true,
                  onTap: () => MainShellScope.of(context)?.goToTab(MainShell.tabRun),
                ),
                _Shortcut(
                  icon: Icons.groups_outlined,
                  label: 'Social runs cerca',
                  onTap: () => pushScreen(context, const SocialRunsScreen()),
                ),
                _Shortcut(
                  icon: Icons.auto_awesome_outlined,
                  label: 'Crear portada',
                  onTap: () => pushScreen(context, const RoutesScreen()),
                ),
              ],
            ),
          ),
          RowGroup(margin: EdgeInsets.zero, children: [
            NavRow(
              icon: Icons.calendar_today_outlined,
              title: 'Mi semana',
              subtitle: 'Gimnasio y carreras en un calendario',
              onTap: () => pushScreen(context, const WeekCalendarScreen()),
            ),
          ]),
        ],
      ),
    );
  }
}

class _Shortcut extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool accent;
  final VoidCallback onTap;
  const _Shortcut({required this.icon, required this.label, required this.onTap, this.accent = false});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Semantics(
        button: true,
        child: Material(
          color: AppTheme.surface,
          shape: RoundedRectangleBorder(borderRadius: AppTheme.corners, side: const BorderSide(color: AppTheme.border)),
          child: InkWell(
            borderRadius: AppTheme.corners,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, size: 22, color: accent ? AppTheme.primary : AppTheme.white),
                  const SizedBox(height: 10),
                  Text(label, style: AppTheme.bodySmall.copyWith(color: AppTheme.white, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
