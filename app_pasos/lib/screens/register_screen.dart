import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../config/theme.dart';
import '../providers/auth_provider.dart';
import '../widgets/glass_card.dart';
import '../widgets/neon_button.dart';
import 'coach_entry.dart';

class RegisterScreen extends StatefulWidget {
  /// Registro desde "Soy coach": la cuenta nace como coach (Sprint 10).
  final bool coach;
  const RegisterScreen({super.key, this.coach = false});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _displayNameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  bool _obscurePassword = true;
  String _selectedAvatar = 'runner';

  final List<_AvatarOption> _avatars = const [
    _AvatarOption('runner', Icons.directions_run, 'Runner'),
    _AvatarOption('fire', Icons.local_fire_department, 'Fuego'),
    _AvatarOption('star', Icons.star, 'Estrella'),
    _AvatarOption('crown', Icons.emoji_events, 'Corona'),
  ];

  @override
  void dispose() {
    _usernameController.dispose();
    _displayNameController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _register() async {
    if (!_formKey.currentState!.validate()) return;

    final auth = context.read<AuthProvider>();
    final success = await auth.register(
      _usernameController.text.trim(),
      _passwordController.text,
      _displayNameController.text.trim().isNotEmpty ? _displayNameController.text.trim() : _usernameController.text.trim(),
      accountType: widget.coach ? 'coach' : 'athlete',
    );

    if (!mounted) return;
    if (success) {
      // Ofrece guardar la cuenta nueva en Google Contraseñas / llavero.
      TextInput.finishAutofillContext();
      if (widget.coach) {
        openCoachHome(context);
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
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Form(
              key: _formKey,
              child: Column(
                children: [
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => Navigator.pop(context)),
                      Text(widget.coach ? 'CUENTA DE COACH' : 'CREAR CUENTA', style: AppTheme.headlineMedium),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Text('Elige tu avatar', style: AppTheme.labelLarge),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children:
                        _avatars.map((a) {
                          final isSelected = _selectedAvatar == a.type;
                          return GestureDetector(
                            onTap: () => setState(() => _selectedAvatar = a.type),
                            child: Container(
                              margin: const EdgeInsets.symmetric(horizontal: 6),
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(color: isSelected ? AppTheme.primary : Colors.transparent, width: 2),
                                
                              ),
                              child: CircleAvatar(
                                radius: 24,
                                backgroundColor: isSelected ? AppTheme.primary.withValues(alpha: 0.2) : Colors.white.withValues(alpha: 0.06),
                                child: Icon(a.icon, color: isSelected ? AppTheme.primary : AppTheme.darkGrey, size: 24),
                              ),
                            ),
                          );
                        }).toList(),
                  ),
                  const SizedBox(height: 32),
                  GlassCard(
                    padding: const EdgeInsets.all(24),
                    width: double.infinity,
                    // Cuenta nueva: el gestor de contraseñas (Google, iCloud)
                    // ofrece generar/guardar la contraseña con este usuario.
                    child: AutofillGroup(
                      child: Column(
                        children: [
                          TextFormField(
                            controller: _usernameController,
                            autofillHints: const [AutofillHints.newUsername],
                            textInputAction: TextInputAction.next,
                            autocorrect: false,
                            enableSuggestions: false,
                            decoration: const InputDecoration(labelText: 'Usuario', prefixIcon: Icon(Icons.person_outline)),
                            style: const TextStyle(color: Colors.white),
                            validator: (value) {
                              if (value == null || value.trim().length < 3) return 'Mínimo 3 caracteres';
                              return null;
                            },
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: _displayNameController,
                            autofillHints: const [AutofillHints.name],
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(labelText: 'Nombre (opcional)', prefixIcon: Icon(Icons.badge_outlined)),
                            style: const TextStyle(color: Colors.white),
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: _passwordController,
                            obscureText: _obscurePassword,
                            autofillHints: const [AutofillHints.newPassword],
                            textInputAction: TextInputAction.next,
                            decoration: InputDecoration(
                              labelText: 'Contraseña',
                              prefixIcon: const Icon(Icons.lock_outline),
                              suffixIcon: IconButton(
                                icon: Icon(_obscurePassword ? Icons.visibility_off_outlined : Icons.visibility_outlined, color: AppTheme.darkGrey),
                                onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                              ),
                            ),
                            style: const TextStyle(color: Colors.white),
                            validator: (value) {
                              if (value == null || value.length < 6) return 'Mínimo 6 caracteres';
                              return null;
                            },
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: _confirmPasswordController,
                            obscureText: true,
                            autofillHints: const [AutofillHints.newPassword],
                            textInputAction: TextInputAction.done,
                            onFieldSubmitted: (_) => _register(),
                            decoration: const InputDecoration(labelText: 'Confirmar contraseña', prefixIcon: Icon(Icons.lock_outline)),
                            style: const TextStyle(color: Colors.white),
                            validator: (value) {
                              if (value != _passwordController.text) return 'Las contraseñas no coinciden';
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
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Consumer<AuthProvider>(
                    builder:
                        (context, auth, _) =>
                            NeonButton(label: 'Crear cuenta', icon: Icons.person_add, onPressed: auth.isLoading ? null : _register, isLoading: auth.isLoading),
                  ),
                  const SizedBox(height: 16),
                  TextButton(
                    onPressed: () {
                      context.read<AuthProvider>().clearError();
                      Navigator.pop(context);
                    },
                    child: Text('Ya tengo cuenta - INICIAR SESIÓN', style: TextStyle(color: AppTheme.primary, fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
            ),
          ),
        )),
        ),
      ),
    );
  }
}

class _AvatarOption {
  final String type;
  final IconData icon;
  final String label;

  const _AvatarOption(this.type, this.icon, this.label);
}
