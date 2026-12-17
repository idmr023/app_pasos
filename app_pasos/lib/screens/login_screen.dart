import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../config/theme.dart';
import '../providers/auth_provider.dart';
import '../widgets/glass_card.dart';
import '../widgets/neon_button.dart';
import '../widgets/player_avatar.dart';
import 'coach_entry.dart';
import 'register_screen.dart';

class LoginScreen extends StatefulWidget {
  /// Entrada "Soy coach" (Sprint 10): al entrar marca la cuenta como coach y
  /// abre el Panel del coach. Ver docs/PUBLIC_WEB.md.
  final bool coach;
  const LoginScreen({super.key, this.coach = false});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  late AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(vsync: this, duration: const Duration(milliseconds: 3000))..repeat(reverse: true);
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) return;
    final auth = context.read<AuthProvider>();
    final success = await auth.login(_usernameController.text.trim(), _passwordController.text);
    if (!mounted) return;
    if (success) {
      // Ofrece guardar usuario y contraseña en el gestor (Google Contraseñas,
      // llavero de iCloud). Debe ir antes de salir de la pantalla.
      TextInput.finishAutofillContext();
      if (widget.coach) {
        await auth.becomeCoach();
        if (mounted) openCoachHome(context);
        return;
      }
      Navigator.pushReplacementNamed(context, '/main');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          color: AppTheme.background,
        ),
        child: Center(
          // En escritorio el formulario no se estira de lado a lado.
          child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const PlayerAvatar(radius: 40, avatarType: 'runner', showGlow: true),
                    const SizedBox(height: 16),
                    Text(widget.coach ? 'PANEL DEL COACH' : 'HybridPace', style: AppTheme.headlineLarge.copyWith(letterSpacing: 0.4)),
                    const SizedBox(height: 4),
                    Text(widget.coach ? 'Tus grupos, atletas y planes' : 'Inicia sesión para competir', style: AppTheme.bodyMedium),
                    const SizedBox(height: 40),
                    GlassCard(
                      padding: const EdgeInsets.all(24),
                      width: double.infinity,
                      // AutofillGroup + autofillHints: Android (Google Contraseñas),
                      // iOS (llavero) y el navegador reconocen el formulario de
                      // inicio de sesión, sugieren lo guardado y ofrecen guardar.
                      child: AutofillGroup(
                        child: Column(
                          children: [
                            TextFormField(
                              controller: _usernameController,
                              autofillHints: const [AutofillHints.username],
                              keyboardType: TextInputType.text,
                              textInputAction: TextInputAction.next,
                              autocorrect: false,
                              enableSuggestions: false,
                              decoration: const InputDecoration(labelText: 'Usuario', prefixIcon: Icon(Icons.person_outline)),
                              style: const TextStyle(color: Colors.white),
                              validator: (value) {
                                if (value == null || value.trim().isEmpty) return 'Ingresa tu usuario';
                                return null;
                              },
                            ),
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: _passwordController,
                              obscureText: _obscurePassword,
                              autofillHints: const [AutofillHints.password],
                              textInputAction: TextInputAction.done,
                              onFieldSubmitted: (_) => _login(),
                              decoration: InputDecoration(
                                labelText: 'Contraseña',
                                prefixIcon: const Icon(Icons.lock_outline),
                                suffixIcon: IconButton(tooltip: _obscurePassword ? 'Mostrar contraseña' : 'Ocultar contraseña',
                                  icon: Icon(_obscurePassword ? Icons.visibility_off_outlined : Icons.visibility_outlined, color: AppTheme.darkGrey),
                                  onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                                ),
                              ),
                              style: const TextStyle(color: Colors.white),
                              validator: (value) {
                                if (value == null || value.isEmpty) return 'Ingresa tu contraseña';
                                return null;
                              },
                            ),
                            const SizedBox(height: 8),
                            Consumer<AuthProvider>(
                              builder: (context, auth, _) {
                                if (auth.error != null) {
                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: Text(auth.error!, style: const TextStyle(color: AppTheme.error, fontSize: 13)),
                                  );
                                }
                                return const SizedBox.shrink();
                              },
                            ),
                            const SizedBox(height: 4),
                            GestureDetector(
                              onTap: () => Navigator.pushNamed(context, '/forgot-password'),
                              child: Text('¿Olvidaste tu contraseña?', style: TextStyle(color: AppTheme.primary, fontSize: 12, fontWeight: FontWeight.w600)),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Consumer<AuthProvider>(
                      builder:
                          (context, auth, _) =>
                              NeonButton(label: 'Iniciar sesión', icon: Icons.login, onPressed: auth.isLoading ? null : _login, isLoading: auth.isLoading),
                    ),
                    const SizedBox(height: 16),
                    TextButton(
                      onPressed: () {
                        context.read<AuthProvider>().clearError();
                        if (widget.coach) {
                          Navigator.push(context, MaterialPageRoute(builder: (_) => const RegisterScreen(coach: true)));
                        } else {
                          Navigator.pushNamed(context, '/register');
                        }
                      },
                      child: Text(widget.coach ? '¿Nuevo? CREAR CUENTA DE COACH' : '¿No tienes cuenta? CREAR CUENTA', style: TextStyle(color: AppTheme.primary, fontWeight: FontWeight.w600, fontSize: 14)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        )),
        ),
      ),
    );
  }
}
