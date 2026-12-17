import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import '../config/api.dart';
import '../config/theme.dart';
import '../models/challenge.dart';
import '../providers/challenge_provider.dart';
import '../providers/wallet_provider.dart';
import '../widgets/glass_card.dart';
import '../widgets/loading_states.dart';
import '../widgets/neon_button.dart';
import '../widgets/wallet_widgets.dart';

class ChallengeCreateScreen extends StatefulWidget {
  const ChallengeCreateScreen({super.key});

  @override
  State<ChallengeCreateScreen> createState() => _ChallengeCreateScreenState();
}

class _ChallengeCreateScreenState extends State<ChallengeCreateScreen> {
  int _selectedDuration = 30;
  int _selectedWager = 0;
  static const _wagerOptions = [0, 1000, 5000, 10000, 25000];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ensureWalletLoaded(context);
    });
  }

  Widget _wagerSelector() {
    final wallet = context.watch<WalletProvider>();
    return Column(children: [
      Text('APUESTA DE PASOS (OPCIONAL)', style: AppTheme.labelLarge),
      const SizedBox(height: 6),
      Text(
        wallet.hasLoaded ? 'Tu saldo: ${formatPasos(wallet.balance)} pasos' : 'Cargando saldo...',
        style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
      ),
      const SizedBox(height: 10),
      Wrap(
        alignment: WrapAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: _wagerOptions.map((w) {
          final affordable = w == 0 || !wallet.hasLoaded || wallet.balance >= w;
          return ChoiceChip(
            label: Text(w == 0 ? 'Sin apuesta' : formatPasos(w)),
            selected: _selectedWager == w,
            selectedColor: AppTheme.gold.withValues(alpha: 0.3),
            onSelected: affordable ? (_) => setState(() => _selectedWager = w) : null,
          );
        }).toList(),
      ),
      if (_selectedWager > 0) ...[
        const SizedBox(height: 8),
        Text(
          'Tu amigo también apuesta ${formatPasos(_selectedWager)} pasos. '
          'El ganador se lleva ${formatPasos(_selectedWager * 2)}; si empatan o se borra el reto antes de terminar, se devuelven.',
          textAlign: TextAlign.center,
          style: AppTheme.bodySmall.copyWith(color: AppTheme.gold),
        ),
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          color: AppTheme.background,
        ),
        child: SafeArea(
          child: Consumer<ChallengeProvider>(
            builder: (context, challengeProvider, _) {
              if (challengeProvider.isLoading) {
                return const AppLoading();
              }

              if (challengeProvider.currentChallenge != null) {
                return _buildChallengeCreated(challengeProvider);
              }

              return _buildCreateForm(challengeProvider);
            },
          ),
        ),
      ),
    );
  }

  void _shareInvite(Challenge c) {
    final web = ApiConfig.webUrl;
    Share.share(
      '¡Te reto a caminar más que yo durante ${c.duration} días en HybridPace! 👟\n'
      '${c.hasWager ? 'Apostamos ${formatPasos(c.wager)} pasos cada uno.\n' : ''}'
      'En Inicio toca «Unirme» y escribe este código: ${c.code}'
      '${web != null ? '\n$web' : ''}',
    );
  }

  Widget _buildChallengeCreated(ChallengeProvider challengeProvider) {
    final challenge = challengeProvider.currentChallenge!;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppTheme.gold.withValues(alpha: 0.1),
              ),
              child: const Icon(Icons.emoji_events, size: 64, color: AppTheme.gold),
            ),
            const SizedBox(height: 24),
            Text('RETO CREADO', style: AppTheme.headlineLarge.copyWith(letterSpacing: 0.4)),
            const SizedBox(height: 8),
            Text('Comparte este código con tu amigo', style: AppTheme.bodyMedium),
            if (challenge.hasWager) ...[
              const SizedBox(height: 8),
              Text(
                'Apuesta: ${formatPasos(challenge.wager)} pasos cada uno · bote ${formatPasos(challenge.pot)}',
                textAlign: TextAlign.center,
                style: AppTheme.bodyMedium.copyWith(color: AppTheme.gold),
              ),
            ],
            const SizedBox(height: 32),
            GlassCard(
              width: double.infinity,
              child: Column(
                children: [
                  Text(challenge.code, style: AppTheme.displayMedium.copyWith(color: AppTheme.primary, letterSpacing: 0.4)),
                  const SizedBox(height: 12),
                  TextButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: challenge.code));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Código copiado'), backgroundColor: AppTheme.secondary),
                      );
                    },
                    icon: const Icon(Icons.copy, color: AppTheme.darkGrey),
                    label: const Text('Copiar código', style: TextStyle(color: AppTheme.darkGrey)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 32),
            NeonButton(
              label: 'Invitar a un amigo',
              icon: Icons.share,
              color: AppTheme.primary,
              onPressed: () => _shareInvite(challenge),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => Navigator.pushReplacementNamed(context, '/challenge-room', arguments: challenge.id),
                icon: const Icon(Icons.arrow_forward),
                label: const Text('Ir al reto'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCreateForm(ChallengeProvider challengeProvider) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppTheme.primary.withValues(alpha: 0.1),
              ),
              child: const Icon(Icons.add_circle_outline, size: 64, color: AppTheme.primary),
            ),
            const SizedBox(height: 24),
            Text('Crear un nuevo reto', style: AppTheme.headlineLarge),
            const SizedBox(height: 8),
            Text('Recibirás un código para compartir con tu amigo', style: AppTheme.bodyMedium, textAlign: TextAlign.center),
            const SizedBox(height: 32),
            Text('DURACIÓN DEL RETO', style: AppTheme.labelLarge),
            const SizedBox(height: 12),
            Row(
              children: [7, 14, 30].map((days) {
                final isSelected = _selectedDuration == days;
                return Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() => _selectedDuration = days),
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      decoration: BoxDecoration(
                        color: isSelected ? AppTheme.primary.withValues(alpha: 0.2) : Colors.white.withValues(alpha: 0.04),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: isSelected ? AppTheme.primary : Colors.white.withValues(alpha: 0.08),
                          width: isSelected ? 2 : 1,
                        ),
                      ),
                      child: Column(
                        children: [
                          Text(
                            '$days',
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                              color: isSelected ? AppTheme.primary : AppTheme.grey,
                            ),
                          ),
                          Text(
                            'días',
                            style: TextStyle(
                              fontSize: 11,
                              color: isSelected ? AppTheme.primary : AppTheme.darkGrey,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 28),
            _wagerSelector(),
            const SizedBox(height: 32),
            NeonButton(
              label: _selectedWager > 0 ? 'Crear reto y apostar' : 'Crear reto',
              icon: Icons.emoji_events,
              onPressed: () async {
                final wallet = context.read<WalletProvider>();
                final success =
                    await challengeProvider.createChallenge(duration: _selectedDuration, wager: _selectedWager);
                if (!mounted) return;
                final created = challengeProvider.currentChallenge;
                if (success && created?.balanceAfter != null) {
                  wallet.setBalance(created!.balanceAfter!);
                  wallet.refreshBalance();
                }
                if (!success) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(challengeProvider.error ?? 'Error'), backgroundColor: AppTheme.error),
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}
