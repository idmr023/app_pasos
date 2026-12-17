import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/theme.dart';
import '../providers/auth_provider.dart';
import '../services/local_data_cleaner.dart';

/// Eliminar la cuenta (Perfil → Cuenta): dice qué se borra y qué no, y pide la
/// contraseña. `POST /api/auth/delete-account`, ver docs/PUBLIC_WEB.md.
class DeleteAccountScreen extends StatefulWidget {
  /// Devuelve null si se eliminó, o el mensaje de error. Inyectable en tests.
  final Future<String?> Function(String password)? delete;
  final Future<void> Function()? cleanDevice;
  const DeleteAccountScreen({super.key, this.delete, this.cleanDevice});

  @override
  State<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends State<DeleteAccountScreen> {
  final _password = TextEditingController();
  bool _busy = false;
  bool _hidden = true;
  String? _error;

  static const _deleted = [
    'Tu perfil, tus pasos, tu nivel y tus recompensas.',
    'Tus carreras con su recorrido GPS, tus entrenamientos y tus récords.',
    'Tus rutinas, planes, peso, medidas, nutrición y conversaciones con el coach.',
    'Tu lugar en clubes, ligas y retos. Si un club queda vacío, se borra con sus eventos.',
  ];

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_password.text.isEmpty) {
      setState(() => _error = 'Escribe tu contraseña para confirmar');
      return;
    }
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final delete = widget.delete ?? context.read<AuthProvider>().deleteAccount;
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await delete(_password.text);
    if (error != null) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = error;
        });
      }
      return;
    }
    await (widget.cleanDevice ?? cleanLocalData)();
    navigator.pushNamedAndRemoveUntil('/login', (_) => false);
    messenger.showSnackBar(const SnackBar(content: Text('Tu cuenta y tus datos se eliminaron')));
  }

  @override
  Widget build(BuildContext context) {
    final grey = AppTheme.bodyMedium.copyWith(color: AppTheme.grey);
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: const Text('Eliminar cuenta')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('Se borra al momento y no se puede recuperar.', style: AppTheme.titleLarge),
            const SizedBox(height: 16),
            Text('Qué se borra', style: AppTheme.titleMedium),
            const SizedBox(height: 8),
            for (final line in _deleted)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 2, right: 10),
                      child: Icon(Icons.remove, size: 16, color: AppTheme.error),
                    ),
                    Expanded(child: Text(line, style: AppTheme.bodyMedium)),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            Text('Qué no se borra', style: AppTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              'Tus inscripciones a eventos quedan con el organizador, sin vínculo con tu cuenta. '
              'Para borrarlas, escríbele. Lo que organizaste en un club con más gente pasa a otro organizador.',
              style: grey,
            ),
            const SizedBox(height: 24),
            TextField(
              controller: _password,
              enabled: !_busy,
              obscureText: _hidden,
              autofillHints: const [AutofillHints.password],
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: 'Tu contraseña',
                errorText: _error,
                errorMaxLines: 4,
                suffixIcon: IconButton(
                  tooltip: _hidden ? 'Mostrar contraseña' : 'Ocultar contraseña',
                  icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                  onPressed: () => setState(() => _hidden = !_hidden),
                ),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.error,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              onPressed: _busy ? null : _submit,
              child: Text(_busy ? 'Eliminando…' : 'Eliminar mi cuenta para siempre', textAlign: TextAlign.center),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _busy ? null : () => Navigator.pop(context),
              child: const Text('Conservar mi cuenta'),
            ),
          ],
        ),
      ),
    );
  }
}
