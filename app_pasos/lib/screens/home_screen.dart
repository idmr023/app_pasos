import 'package:flutter/material.dart';
import '../widgets/auto_steps_card.dart';
import 'package:provider/provider.dart';
import '../config/theme.dart';
import '../providers/auth_provider.dart';
import '../providers/challenge_provider.dart';
import '../providers/step_provider.dart';
import '../providers/xp_provider.dart';
import '../providers/route_provider.dart';
import '../widgets/glass_card.dart';
import '../widgets/empty_state.dart';
import '../widgets/loading_states.dart';
import '../widgets/player_avatar.dart';
import '../widgets/neon_button.dart';
import '../widgets/animated_counter.dart';
import 'main_shell.dart';
import '../widgets/ui_kit.dart';
import '../widgets/coach_companion_card.dart';
import '../widgets/home_shortcuts.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  final _coachKey = GlobalKey<CoachCompanionCardState>();

  void _refreshData() {
    _coachKey.currentState?.reload();
    final auth = context.read<AuthProvider>();
    if (auth.token == null) return;

    final token = auth.token!;
    context.read<ChallengeProvider>().setToken(token);
    context.read<ChallengeProvider>().loadChallenges();
    context.read<ChallengeProvider>().loadFinishedChallenges();
    context.read<StepProvider>().setToken(token);
    context.read<StepProvider>().loadTodaySteps();
    context.read<XpProvider>().setToken(token);
    context.read<XpProvider>().loadXp();
    context.read<RouteProvider>().setToken(token);
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final challengeProvider = context.watch<ChallengeProvider>();
    final stepProv = context.watch<StepProvider>();
    final user = auth.user;
    final hasChallenges = challengeProvider.challenges.isNotEmpty;

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          color: AppTheme.background,
        ),
        child: SafeArea(
          child: RefreshIndicator(
            onRefresh: () async => _refreshData(),
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(child: _buildHeader(user)),
                SliverToBoxAdapter(child: CoachCompanionCard(key: _coachKey)),
                const SliverToBoxAdapter(child: HomeShortcuts()),
                SliverToBoxAdapter(child: _buildTodaySteps(stepProv.todaySteps)),
                const SliverToBoxAdapter(child: AutoStepsCard()),
                SliverToBoxAdapter(child: _buildTabs()),
                SliverToBoxAdapter(child: _buildChallengesSection(challengeProvider, hasChallenges)),
              ],
            ),
          ),
        ),
      ),
      floatingActionButton: hasChallenges
          ? FloatingActionButton(
              onPressed: () => Navigator.pushNamed(context, '/challenge-create'),
              backgroundColor: AppTheme.primary,
              child: const Icon(Icons.add, color: Colors.white),
            )
          : null,
    );
  }

  Widget _buildHeader(user) {
    const days = ['LUNES', 'MARTES', 'MIÉRCOLES', 'JUEVES', 'VIERNES', 'SÁBADO', 'DOMINGO'];
    const months = ['ENE', 'FEB', 'MAR', 'ABR', 'MAY', 'JUN', 'JUL', 'AGO', 'SEP', 'OCT', 'NOV', 'DIC'];
    final now = DateTime.now();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 16, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${days[now.weekday - 1]} ${now.day} ${months[now.month - 1]}', style: AppTheme.labelLarge),
                const SizedBox(height: 4),
                Text('Hola, ${user?.displayName ?? 'atleta'}', style: AppTheme.displayMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          GestureDetector(
            onTap: () => MainShellScope.of(context)?.goToTab(MainShell.tabProfile),
            child: PlayerAvatar(radius: 20, avatarType: user?.avatar ?? 'runner', displayName: null),
          ),
        ],
      ),
    );
  }

  Widget _buildTodaySteps(int steps) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.panel(),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('PASOS DE HOY', style: AppTheme.labelLarge),
                const SizedBox(height: 8),
                AnimatedCounter(value: steps, style: AppTheme.counterLarge),
              ],
            ),
          ),
          Text('registrados', style: AppTheme.bodySmall),
        ],
      ),
    );
  }

  Widget _buildTabs() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionLabel(
          'Retos de pasos',
          trailing: TextButton.icon(
            onPressed: () => Navigator.pushNamed(context, '/challenge-join'),
            icon: const Icon(Icons.login, size: 18),
            label: const Text('Unirme'),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TabBar(
            controller: _tabController,
            onTap: (_) => setState(() {}),
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: const [Tab(text: 'Activos'), Tab(text: 'Finalizados')],
          ),
        ),
      ],
    );
  }

  Widget _buildChallengesSection(ChallengeProvider challengeProv, bool hasChallenges) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          if (challengeProv.isLoading)
            const Padding(
              padding: EdgeInsets.all(32),
              child: AppLoading(),
            )
          else if (!hasChallenges && _tabController.index == 0)
            _buildEmptyState()
          else
            _buildChallengeList(),
        ],
      ),
    );
  }



  Widget _buildChallengeList() {
    final challengeProv = context.watch<ChallengeProvider>();
    final challenges = _tabController.index == 0
        ? challengeProv.challenges
        : challengeProv.finishedChallenges;

    if (challenges.isEmpty && _tabController.index == 1) {
      return const EmptyStateCard(
        icon: Icons.check_circle_outline,
        title: 'No hay retos finalizados',
      );
    }

    if (challenges.isEmpty) return const SizedBox.shrink();

    return Column(
      children: challenges.map((c) => _buildChallengeCard(c)).toList(),
    );
  }

  Widget _buildEmptyState() {
    return EmptyStateCard(
      icon: Icons.emoji_events_outlined,
      title: 'No tienes retos activos',
      subtitle: 'Crea uno o únete a un amigo',
      action: Column(
        children: [
          NeonButton(
            label: 'Crear reto',
            icon: Icons.add,
            onPressed: () => Navigator.pushNamed(context, '/challenge-create'),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => Navigator.pushNamed(context, '/challenge-join'),
              icon: const Icon(Icons.login),
              label: const Text('Unirme con código'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChallengeCard(challenge) {
    final currentUser = context.read<AuthProvider>().user;
    final isCreator = challenge.creator?.id == currentUser?.id;
    final otherUser = isCreator ? challenge.opponent : challenge.creator;
    final isFinished = challenge.status == 'finished';
    final userWon = challenge.winner == currentUser?.id;

    return GlassCard(
      margin: const EdgeInsets.only(bottom: 12),
      onTap: () => Navigator.pushNamed(context, '/challenge-room', arguments: challenge.id),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isFinished
                  ? AppTheme.gold.withValues(alpha: 0.1)
                  : challenge.status == 'active'
                      ? AppTheme.secondary.withValues(alpha: 0.1)
                      : Colors.white.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Icon(
              isFinished ? Icons.emoji_events : Icons.emoji_events,
              color: isFinished ? AppTheme.gold : challenge.status == 'active' ? AppTheme.secondary : AppTheme.darkGrey,
              size: 28,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '${challenge.code}',
                      style: AppTheme.titleMedium,
                    ),
                    if (challenge.duration > 0) ...[
                      const SizedBox(width: 8),
                      Text('${challenge.duration}d', style: TextStyle(color: AppTheme.darkGrey, fontSize: 11)),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  isFinished
                      ? (otherUser != null ? 'vs ${otherUser.displayName}' : 'vs ?')
                      : (otherUser != null ? 'vs ${otherUser.displayName}' : 'Esperando oponente...'),
                  style: AppTheme.bodyMedium,
                ),
              ],
            ),
          ),
          if (isFinished)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: userWon ? AppTheme.gold.withValues(alpha: 0.15) : AppTheme.darkGrey.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: userWon ? AppTheme.gold.withValues(alpha: 0.3) : Colors.white.withValues(alpha: 0.06),
                ),
              ),
              child: Text(
                challenge.winner == null ? 'SIN GANADOR' : (userWon ? 'GANASTE' : 'PERDISTE'),
                style: TextStyle(
                  color: userWon ? AppTheme.gold : AppTheme.darkGrey,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                ),
              ),
            )
          else
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: challenge.status == 'active'
                    ? AppTheme.secondary.withValues(alpha: 0.15)
                    : Colors.white.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: challenge.status == 'active'
                      ? AppTheme.secondary.withValues(alpha: 0.3)
                      : Colors.white.withValues(alpha: 0.06),
                ),
              ),
              child: Text(
                challenge.status == 'active' ? 'ACTIVO' : 'ESPERANDO',
                style: TextStyle(
                  color: challenge.status == 'active' ? AppTheme.secondary : AppTheme.darkGrey,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
