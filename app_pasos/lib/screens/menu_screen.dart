import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../config/api.dart';
import '../config/theme.dart';
import '../providers/auth_provider.dart';
import '../providers/xp_provider.dart';
import '../widgets/league_summary_card.dart';
import '../widgets/player_avatar.dart';
import '../widgets/ui_kit.dart';
import 'analytics_screen.dart';
import 'body/body_screen.dart';
import 'nutrition/nutrition_screen.dart';
import 'games/game_hub_screen.dart';
import 'wallet/wallet_screen.dart';
import 'main_shell.dart';
import 'routes/routes_screen.dart';
import 'profile_screen.dart';
import 'run_features/clubs_screen.dart';
import 'run_features/feed_screen.dart';
import 'run_features/progress_dashboard_screen.dart';

/// Pestaña "Perfil": identidad y nivel, liga, y lo que no es entrenar:
/// actividad, comunidad, recompensas y cuenta. Lo de correr vive en la
/// pestaña Correr y el coach de maratón en Coach.
class MenuScreen extends StatelessWidget {
  const MenuScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final xp = context.watch<XpProvider>();
    final user = auth.user;
    final percent = (((xp.progress['percent'] as num?)?.toDouble() ?? 0).clamp(0, 100) / 100).toDouble();
    final name = user?.displayName ?? 'Atleta';

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          PageHeader(
            title: 'Perfil',
            actions: [
              IconButton(
                tooltip: 'Ajustes',
                icon: const Icon(Icons.settings_outlined),
                onPressed: () => _showSettings(context),
              ),
            ],
          ),
          // Identidad + nivel
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: InkWell(
              borderRadius: AppTheme.corners,
              onTap: () => pushScreen(context, const ProfileScreen()),
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: AppTheme.panel(),
                child: Row(
                  children: [
                    PlayerAvatar(radius: 26, avatarType: user?.avatar, displayName: null),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.titleLarge),
                          const SizedBox(height: 2),
                          Text(
                            'NIVEL ${xp.level}${xp.title.isNotEmpty ? ' · ${xp.title.toUpperCase()}' : ''}',
                            style: AppTheme.labelLarge,
                          ),
                          const SizedBox(height: 10),
                          LinearProgressIndicator(value: percent, minHeight: 3),
                          const SizedBox(height: 6),
                          Text('${(percent * 100).round()}% hacia el nivel ${xp.level + 1}', style: AppTheme.bodySmall),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Icon(Icons.chevron_right, color: AppTheme.darkGrey),
                  ],
                ),
              ),
            ),
          ),
          const Padding(padding: EdgeInsets.fromLTRB(16, 8, 16, 0), child: LeagueSummaryCard()),
          const SectionLabel('Actividad'),
          RowGroup(children: [
            NavRow(icon: Icons.bar_chart, title: 'Estadísticas', subtitle: 'Pasos por semana y mes', onTap: () => pushScreen(context, const AnalyticsScreen())),
            NavRow(icon: Icons.insights_outlined, title: 'Mi progreso', subtitle: 'Récords y riesgo de lesión', onTap: () => pushScreen(context, const ProgressDashboardScreen())),
            NavRow(icon: Icons.monitor_weight_outlined, title: 'Peso y medidas', subtitle: 'Tendencia, objetivo y medidas', onTap: () => pushScreen(context, const BodyScreen())),
            NavRow(icon: Icons.restaurant_outlined, title: 'Nutrición', subtitle: 'Comidas, agua y plan de carrera', onTap: () => pushScreen(context, const NutritionScreen())),
            NavRow(icon: Icons.photo_outlined, title: 'Rutas y portadas', subtitle: 'Strava, diseños y fotos', onTap: () => pushScreen(context, const RoutesScreen())),
          ]),
          const SectionLabel('Comunidad'),
          RowGroup(children: [
            NavRow(icon: Icons.people_outline, title: 'Amigos', subtitle: 'Sus carreras y reacciones', onTap: () => pushScreen(context, const FeedScreen())),
            NavRow(icon: Icons.groups_outlined, title: 'Clubes', subtitle: 'Ranking, salidas y retos solidarios', onTap: () => pushScreen(context, const ClubsScreen())),
            NavRow(icon: Icons.flag_outlined, title: 'Retos de pasos', subtitle: 'Activos y finalizados', onTap: () => MainShellScope.of(context)?.goToTab(MainShell.tabHome)),
          ]),
          const SectionLabel('Recompensas'),
          RowGroup(children: [
            NavRow(icon: Icons.account_balance_wallet_outlined, title: 'Billetera', subtitle: 'Gasta tus pasos en la tienda', onTap: () => pushScreen(context, const WalletScreen())),
            NavRow(icon: Icons.sports_esports_outlined, title: 'Sprint', subtitle: 'Juega con tus pasos', onTap: () => pushScreen(context, const GameHubScreen())),
          ]),
          const SectionLabel('Cuenta'),
          RowGroup(children: [
            NavRow(icon: Icons.person_outline, title: 'Editar perfil', subtitle: 'Nombre, avatar y contraseña', onTap: () => pushScreen(context, const ProfileScreen())),
            if (ApiConfig.webUrl != null) ...[
              NavRow(icon: Icons.help_outline, title: 'Ayuda', subtitle: 'Preguntas frecuentes', onTap: () => _openWeb('#preguntas')),
              NavRow(icon: Icons.privacy_tip_outlined, title: 'Privacidad', subtitle: 'Qué datos usamos y tus derechos', onTap: () => _openWeb('privacidad.html')),
            ],
            NavRow(
              icon: Icons.logout,
              iconColor: AppTheme.error,
              title: 'Cerrar sesión',
              trailing: const SizedBox.shrink(),
              onTap: () => _logout(context),
            ),
          ]),
        ],
      ),
    );
  }

  static Future<void> _openWeb(String path) =>
      launchUrl(Uri.parse('${ApiConfig.webUrl}$path'), mode: LaunchMode.externalApplication);

  static Future<void> _logout(BuildContext context) async {
    final navigator = Navigator.of(context);
    await context.read<AuthProvider>().logout();
    navigator.pushNamedAndRemoveUntil('/login', (_) => false);
  }

  static void _showSettings(BuildContext context) {
    showModalBottomSheet(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: const Text('Editar perfil'),
              onTap: () {
                Navigator.pop(sheetContext);
                pushScreen(context, const ProfileScreen());
              },
            ),
            ListTile(
              leading: const Icon(Icons.logout, color: AppTheme.error),
              title: const Text('Cerrar sesión'),
              onTap: () {
                Navigator.pop(sheetContext);
                _logout(context);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
