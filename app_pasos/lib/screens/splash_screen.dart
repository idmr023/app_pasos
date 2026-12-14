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

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _pulseAnimation;
  late Animation<double> _fadeAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat(reverse: true);
    _pulseAnimation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeInOut,
    );
    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: const Interval(0.0, 0.3, curve: Curves.easeIn)),
    );

    WidgetsBinding.instance.addPostFrameCallback((_) => _initApp());
  }

  Future<void> _initApp() async {
    final auth = context.read<AuthProvider>();

    // Despertar backend con reintentos progresivos (cubre cold start de Render)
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
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          color: AppTheme.background,
        ),
        child: AnimatedBuilder(
          animation: _pulseAnimation,
          builder: (context, child) {
            return Stack(
              children: [
                Positioned(
                  top: -80,
                  right: -80,
                  child: Container(
                    width: 300,
                    height: 300,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      
                    ),
                  ),
                ),
                Positioned(
                  bottom: -60,
                  left: -60,
                  child: Container(
                    width: 200,
                    height: 200,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      
                    ),
                  ),
                ),
                Center(
                  child: AnimatedBuilder(
                    animation: _fadeAnimation,
                    builder: (context, child) {
                      return Opacity(
                        opacity: _fadeAnimation.value,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              width: 120,
                              height: 120,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                
                              ),
                              child: Icon(
                                Icons.directions_run,
                                size: 64,
                                color: AppTheme.primary.withValues(alpha: 0.8 + _pulseAnimation.value * 0.2),
                              ),
                            ),
                            const SizedBox(height: 32),
                            Text(
                              'APP PASOS',
                              style: AppTheme.displayLarge.copyWith(
                                fontSize: 42,
                                letterSpacing: 0.4,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'COMPITE CON AMIGOS',
                              style: AppTheme.labelLarge.copyWith(
                                color: AppTheme.darkGrey,
                                letterSpacing: 0.4,
                              ),
                            ),
                            const SizedBox(height: 64),
                            SizedBox(
                              width: 40,
                              height: 40,
                              child: CircularProgressIndicator(
                                strokeWidth: 3,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  AppTheme.primary.withValues(alpha: 0.6 + _pulseAnimation.value * 0.4),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
