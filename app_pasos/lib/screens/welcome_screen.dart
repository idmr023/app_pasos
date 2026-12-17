import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/theme.dart';
import '../providers/auth_provider.dart';
import '../services/run_features_api.dart';
import 'main_shell.dart';

/// Respuestas de la bienvenida.
typedef WelcomeAnswers = ({String focus, String goal, int days});

/// Tres preguntas al crear la cuenta (deporte, objetivo y días). Se puede
/// saltar en cualquier momento. Al terminar abre la pestaña de lo elegido.
class WelcomeScreen extends StatefulWidget {
  /// Solo para tests; por defecto guarda en el celular y en el servidor.
  /// Devuelve false si algo no se pudo guardar.
  final Future<bool> Function(WelcomeAnswers answers)? save;

  /// Solo para tests; por defecto reemplaza todo por [MainShell].
  final void Function(int tab)? onDone;

  const WelcomeScreen({super.key, this.save, this.onDone});

  /// Pestaña donde empieza cada opción.
  static int tabFor(String focus) => switch (focus) {
        'gym' => MainShell.tabGym,
        'steps' => MainShell.tabHome,
        _ => MainShell.tabRun,
      };

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  static const _focusOptions = [
    ('run', 'Correr', Icons.directions_run),
    ('trail', 'Trail', Icons.terrain),
    ('ride', 'Bici', Icons.directions_bike),
    ('swim', 'Natación', Icons.pool),
    ('gym', 'Gimnasio', Icons.fitness_center),
    ('steps', 'Retos de pasos con amigos', Icons.emoji_events_outlined),
  ];
  // Mismos valores que el objetivo de Editar perfil.
  static const _goalOptions = [
    ('endurance', 'Mejorar mi resistencia', Icons.favorite_outline),
    ('lose_weight', 'Bajar de peso', Icons.monitor_weight_outlined),
    ('gain_muscle', 'Ganar músculo', Icons.fitness_center),
    ('maintain', 'Mantenerme en forma', Icons.check_circle_outline),
    ('general', 'Aún no lo sé', Icons.help_outline),
  ];

  int _step = 0;
  String _focus = 'run';
  String _goal = 'general';
  bool _saving = false;

  void _finish(int tab) {
    if (widget.onDone != null) return widget.onDone!(tab);
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => MainShell(initialTab: tab)),
      (_) => false,
    );
  }

  Future<bool> _save(WelcomeAnswers a) async {
    final auth = context.read<AuthProvider>();
    if (a.focus != 'gym' && a.focus != 'steps') {
      // Deporte que abre la pestaña Deportes (ver LiveHubScreen).
      await (await SharedPreferences.getInstance()).setString('sports_hub_sport', a.focus);
    }
    final goalOk = await auth.updateProfile(goal: a.goal);
    try {
      await RunFeaturesApi.instance.put('/training/profile', {'weeklySessions': a.days});
      return goalOk;
    } catch (_) {
      return false;
    }
  }

  Future<void> _complete(int days) async {
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    var ok = false;
    try {
      ok = await (widget.save ?? _save)((focus: _focus, goal: _goal, days: days));
    } catch (_) {
      // Se avisa abajo; no bloquea la entrada.
    }
    if (!mounted) return;
    if (!ok) {
      messenger.showSnackBar(const SnackBar(content: Text('No se guardaron todas tus respuestas. Puedes cambiarlas en tu perfil.')));
    }
    _finish(WelcomeScreen.tabFor(_focus));
  }

  Widget _option(String label, IconData icon, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: OutlinedButton(
          onPressed: _saving ? null : onTap,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          ),
          child: Row(
            children: [
              Icon(icon, size: 22, color: AppTheme.primary),
              const SizedBox(width: 14),
              Expanded(child: Text(label, style: AppTheme.titleMedium)),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final (title, subtitle, options) = switch (_step) {
      0 => (
          '¿Qué quieres hacer primero?',
          'Puedes usar todo lo demás cuando quieras.',
          [
            for (final (id, label, icon) in _focusOptions)
              _option(label, icon, () => setState(() {
                    _focus = id;
                    _step = 1;
                  })),
          ],
        ),
      1 => (
          '¿Cuál es tu objetivo?',
          'Se guarda en tu perfil y puedes cambiarlo luego.',
          [
            for (final (id, label, icon) in _goalOptions)
              _option(label, icon, () => setState(() {
                    _goal = id;
                    _step = 2;
                  })),
          ],
        ),
      _ => (
          '¿Cuántos días por semana puedes entrenar?',
          'Con esto se arma tu semana de entrenamiento.',
          [for (var d = 2; d <= 7; d++) _option('$d días', Icons.event_available_outlined, () => _complete(d))],
        ),
    };

    return PopScope(
      canPop: _step == 0 && !_saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _step > 0 && !_saving) setState(() => _step--);
      },
      child: Scaffold(
        backgroundColor: AppTheme.background,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: _step == 0
              ? null
              : IconButton(
                  tooltip: 'Pregunta anterior',
                  icon: const Icon(Icons.arrow_back),
                  onPressed: _saving ? null : () => setState(() => _step--),
                ),
          actions: [
            TextButton(onPressed: _saving ? null : () => _finish(MainShell.tabHome), child: const Text('Saltar')),
            const SizedBox(width: 8),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: ListView(
                key: ValueKey(_step),
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                children: [
                  Text('Paso ${_step + 1} de 3', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(value: _saving ? null : (_step + 1) / 3, minHeight: 3),
                  const SizedBox(height: 24),
                  Text(title, style: AppTheme.headlineLarge),
                  const SizedBox(height: 6),
                  Text(subtitle, style: AppTheme.bodyMedium),
                  const SizedBox(height: 20),
                  ...options,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
