import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../config/theme.dart';
import '../config/api.dart';
import '../providers/auth_provider.dart';
import 'tracking/tracking_spectator_screen.dart';
import 'coach_entry.dart';
import 'login_screen.dart';
import 'package:app_pasos/config/http_client.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initApp());
  }

  /// Despierta el backend con reintentos progresivos (cold start de Render).
  Future<void> _wakeBackend() async {
    for (int i = 0; i < 4; i++) {
      try {
        await apiHttp.get(
          Uri.parse('${ApiConfig.baseUrl}/health'),
        ).timeout(const Duration(seconds: 6));
        break;
      } catch (_) {
        if (i >= 3) break;
        await Future.delayed(Duration(seconds: 2 + i)); // 2s, 3s, 4s
      }
    }
  }

  Future<void> _initApp() async {
    final auth = context.read<AuthProvider>();

    // En segundo plano: con sesión guardada se entra de inmediato, aunque el
    // servidor esté dormido o no haya señal.
    final awake = _wakeBackend();
    unawaited(awake);

    await auth.tryAutoLogin();

    if (!mounted) return;

    // Enlace público de seguimiento en vivo: /track/CODE o ?code=CODE
    final uri = Uri.base;
    String? trackCode;
    // Soporte para path-based y hash-based routing
    final candidates = <Uri>[uri];
    if (uri.fragment.isNotEmpty) {
      candidates.add(Uri.parse(uri.fragment.startsWith('/') ? uri.fragment : '/${uri.fragment}'));
    }
    for (final u in candidates) {
      if (u.pathSegments.length >= 2 && u.pathSegments[0] == 'track') {
        trackCode = u.pathSegments[1].toUpperCase();
        break;
      }
      if (u.queryParameters['code'] != null) {
        trackCode = u.queryParameters['code']!.toUpperCase();
        break;
      }
    }
    if (trackCode != null && trackCode.length == 6) {
      // Ver a un corredor en vivo sí necesita al servidor despierto.
      await awake;
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          // Sin nombre: la pantalla lo pide antes de entrar a la sala.
          builder: (_) => TrackingSpectatorScreen(
            roomCode: trackCode!,
            asGuest: !auth.isAuthenticated,
          ),
        ),
      );
      return;
    }

    // Entrada "Soy coach" desde la web pública (/app/?entrada=coach).
    if (isCoachEntry(uri)) {
      if (auth.isAuthenticated) {
        await auth.becomeCoach();
        if (mounted) openCoachHome(context);
      } else {
        Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const LoginScreen(coach: true)));
      }
      return;
    }

    if (auth.isAuthenticated) {
      Navigator.pushReplacementNamed(context, '/main');
    } else {
      Navigator.pushReplacementNamed(context, '/login');
    }
  }

  @override
  Widget build(BuildContext context) {
    // Mismo logo y fondo que la web pública y el splash nativo: sin saltos
    // visibles al pasar de uno a otro.
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.asset('assets/logo_app.png', width: 168, height: 168, filterQuality: FilterQuality.medium),
            const SizedBox(height: 24),
            Text('HybridPace', style: AppTheme.displayMedium),
            const SizedBox(height: 40),
            const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.primary),
            ),
          ],
        ),
      ),
    );
  }
}
